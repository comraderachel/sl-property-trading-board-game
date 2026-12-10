
// ============================================================================
// LUSKWOOD BOARD - GAME ENGINE  v0.3.2 DRAFT
// Goes in the ROOT prim of the board linkset.
//
// Linkset expected (3 prims):
//   Root  = board prim (this script, board texture).
//   2 child prims for the card decks, standing on the board for a
//           stacked-cards look. Their NAMES must contain "Chance" and
//           "Chest" (matched case-insensitively at startup). In play
//           they are the physical card-draw buttons: landing on Chance
//           or Community Chest prompts the player to touch that deck
//           prim, and only that prim draws the card. No other buttons
//           exist: every other touch on the linkset opens the menu.
//   The die and player piece are NOT linked: they live in the root
//           inventory as the objects "Die" and "Player Pebble".
//   Dice and pebbles are TEMP-REZZED when the game starts (two dice,
//   one pebble per joined player), so they never count against the
//   parcel prim limit. The region sweeps temp prims roughly a minute
//   after rez, so the board rebuilds them from state every
//   TEMP_REFRESH_S seconds (positions, colors, face values restored).
//
// Inventory needed in the root:
//   Die                     die object, die script inside; its six pip
//                           textures sit on its six faces permanently,
//                           values are shown by rotating the prim
//   Player Pebble           player piece object, token script inside;
//                           a glass half-sphere tinted per player color
//   Marker                  the ONE build marker object (marker script
//                           inside), rezzed for every house and every
//                           hotel; the board tints it HOUSE_COLOR or
//                           HOTEL_COLOR on bind, so the object itself
//                           can stay neutral
//
// Messaging (per design):
//   llWhisper   public table narration
//   llInstantMessage  private messages to one agent (llOwnerSay is owner-only)
//   llDialog    player actions/decisions
//
// LSL constraints respected: no `continue`, no forward references
// (helpers defined before use), no key-cast validation.
// ============================================================================

// ---------- tunables --------------------------------------------------------
integer MIN_PLAYERS   = 2;
integer MAX_PLAYERS   = 4;
integer START_MONEY   = 1500;
integer GO_SALARY     = 200;
integer JAIL_FINE     = 50;
integer JAIL_TURNS    = 3;
integer TURN_TIMEOUT  = 120;     // seconds before a turn auto-passes (0 = off)
integer TEMP_REFRESH_S = 45;     // temp prims die in ~60s; rebuild cycle
float   PEBBLE_DZ     = -0.00012; // pebble flush height: board root z plus
                                  // 0.00488 sits the half-sphere flush on
                                  // the top surface (measured live: board
                                  // at 59.10484, flush pebble 59.10972)
// two dice spots near the board center (0.02 die on the 0.005 surface:
// center z 0.015). Edit x/y to taste if the board art needs them moved.
vector  DICE_OFF1 = <-0.025, 0.0, 0.015>;
vector  DICE_OFF2 = <0.025, 0.0, 0.015>;
// the single Marker object is tinted per assignment. Classic Monopoly
// coloring: houses dark green, hotels dark red. If you meant the
// reverse, swap these two literals.
vector  HOUSE_COLOR = <0.05, 0.3, 0.1>;    // dark green
vector  HOTEL_COLOR = <0.45, 0.05, 0.05>;  // dark red

// space type codes in the deed table below
integer T_PROP    = 0;   // property (color group)
integer T_RAIL    = 1;   // railroad
integer T_UTIL    = 2;   // utility
integer T_CHANCE  = 3;
integer T_CHEST   = 4;
integer T_TAX     = 5;
integer T_GO      = 6;
integer T_JAIL    = 7;   // just visiting / jail
integer T_GOTOJAIL= 8;
integer T_PARK    = 9;   // free camping

// color group codes (VERIFY against the texture)
integer G_NONE = 0;
integer G_GREEN = 1;     // dark green band
integer G_LBLUE = 2;     // light blue band
integer G_DBLUE = 3;     // dark blue band
integer G_PINK  = 4;
integer G_ORANGE= 5;
integer G_YELLOW= 6;
integer G_RED   = 7;
integer G_BROWN = 8;    // brown band (Dance Drink or Die, Morris Sandbox)

// ===========================================================================
// DEED TABLE - 40 spaces, board order, GO first.
// Format per row: name|type|price|group  (then commas between rows)
// VERIFIED 2026-12-10: names/positions from the probe touch capture + her
// corrections + a high-res vision pass over the board art. Structure is
// classic: 22 properties in 8 groups, 4 stations, 2 utilities, 3 Chance,
// 3 Chest, 2 taxes. Remaining VERIFY flags: pink order 11/13/14, utility
// name+price at 12, Linden Bell price at 15, Teleport Stones price at 25.
// Count must stay exactly 40 rows.
// ===========================================================================
string DEED_CSV;   // filled by buildTables() in state_entry. LSL forbids
                   // operators and casts in global initializers, so the
                   // table cannot be concatenated at global scope.
// NOTE: fix the row count, railroads (the art shows at least Linden Bell and a
// second station) and the DBlue group once you verify against the texture.

// Rent model while custom rent ladders are unknown: base rent = price/10,
// full color group doubles base, each house multiplies (1,2,4,8,16),
// hotel = 5 houses. REPLACE with printed rent ladders when you have them.
// Railroads: 25/50/100/200 by count owned. Utilities: 4x/10x dice roll.

// ============================================================================
// CARD DECKS - themed placeholders; edit freely. Format: text|effect
// effect grammar: pay<N>, get<N>, goto<N>, jail, back3, nearest rail (nextrail)
// ============================================================================
string CHANCE_CSV;  // filled by buildTables()
string CHEST_CSV;   // filled by buildTables()

// Built at runtime because LSL forbids operators in global initializers.
// Called as the first thing in state_entry, before anything reads these.
buildTables() {
    DEED_CSV = "GO|" + (string)T_GO + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Dance Drink or Die|" + (string)T_PROP + "|60|" + (string)G_BROWN + ",";
    DEED_CSV += "Community Chest|" + (string)T_CHEST + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Morris Sandbox|" + (string)T_PROP + "|60|" + (string)G_BROWN + ",";
    DEED_CSV += "Pay Land Tier|" + (string)T_TAX + "|150|" + (string)G_NONE + ","; // VERIFY amount (read L$150)
    DEED_CSV += "Milkyway Stargate|" + (string)T_RAIL + "|200|" + (string)G_NONE + ","; // her correction; stargate icon
    DEED_CSV += "Primtionary|" + (string)T_PROP + "|100|" + (string)G_LBLUE + ",";
    DEED_CSV += "Chance|" + (string)T_CHANCE + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Perry Playground|" + (string)T_PROP + "|100|" + (string)G_LBLUE + ",";
    DEED_CSV += "Zendo Board|" + (string)T_PROP + "|120|" + (string)G_LBLUE + ",";
    DEED_CSV += "Just Visiting|" + (string)T_JAIL + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Perry Arcade|" + (string)T_PROP + "|160|" + (string)G_PINK + ","; // VERIFY order of pinks 11/13/14
    DEED_CSV += "Electric Stabilizer|" + (string)T_UTIL + "|200|" + (string)G_NONE + ","; // VERIFY name ('Electrical Field Stabilizer'?) + price (read 200, classic 150)
    DEED_CSV += "Clara Public Cabins|" + (string)T_PROP + "|140|" + (string)G_PINK + ","; // VERIFY order of pinks 11/13/14
    DEED_CSV += "Forgotten Shack|" + (string)T_PROP + "|140|" + (string)G_PINK + ","; // VERIFY order of pinks 11/13/14
    DEED_CSV += "Linden Bell|" + (string)T_RAIL + "|150|" + (string)G_NONE + ","; // station, bell icon; VERIFY price (read 150 three times, other stations 200)
    DEED_CSV += "Amphitheatre|" + (string)T_PROP + "|180|" + (string)G_ORANGE + ",";
    DEED_CSV += "Community Chest|" + (string)T_CHEST + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Luskwood General Store|" + (string)T_PROP + "|180|" + (string)G_ORANGE + ",";
    DEED_CSV += "Eltee Head Pub|" + (string)T_PROP + "|200|" + (string)G_ORANGE + ",";
    DEED_CSV += "Free Camping|" + (string)T_PARK + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Trotsdale Square|" + (string)T_PROP + "|220|" + (string)G_RED + ",";
    DEED_CSV += "Chance|" + (string)T_CHANCE + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Olive Cabin|" + (string)T_PROP + "|220|" + (string)G_RED + ",";
    DEED_CSV += "H-Bomb Lounge|" + (string)T_PROP + "|240|" + (string)G_RED + ",";
    DEED_CSV += "Teleport Stones|" + (string)T_RAIL + "|200|" + (string)G_NONE + ","; // transit/station space; VERIFY price+type (one read said L$300 property)
    DEED_CSV += "Lusk Estates|" + (string)T_PROP + "|260|" + (string)G_YELLOW + ",";
    DEED_CSV += "Squeegee Park|" + (string)T_PROP + "|260|" + (string)G_YELLOW + ",";
    DEED_CSV += "Lighthouse Service|" + (string)T_UTIL + "|150|" + (string)G_NONE + ","; // utility (Water Works analog), lighthouse icon
    DEED_CSV += "Retro Skunk Cafe|" + (string)T_PROP + "|280|" + (string)G_YELLOW + ",";
    DEED_CSV += "Go To Cornfield|" + (string)T_GOTOJAIL + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Tehama Sands|" + (string)T_PROP + "|300|" + (string)G_GREEN + ",";
    DEED_CSV += "Freelon Wilds|" + (string)T_PROP + "|300|" + (string)G_GREEN + ",";
    DEED_CSV += "Community Chest|" + (string)T_CHEST + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "Tehama Estates|" + (string)T_PROP + "|320|" + (string)G_GREEN + ",";
    DEED_CSV += "Aerodrome|" + (string)T_RAIL + "|200|" + (string)G_NONE + ","; // station
    DEED_CSV += "Chance|" + (string)T_CHANCE + "|0|" + (string)G_NONE + ",";
    DEED_CSV += "The Old Lab|" + (string)T_PROP + "|350|" + (string)G_DBLUE + ",";
    DEED_CSV += "Pay Resident|" + (string)T_TAX + "|150|" + (string)G_NONE + ","; // VERIFY amount (read L$150)
    DEED_CSV += "Tree Platform|" + (string)T_PROP + "|400|" + (string)G_DBLUE;
    CHANCE_CSV = "Pay your tier early. Pay L$150|pay150,";
    CHANCE_CSV += "You found a lucky prim. Collect L$50|get50,";
    CHANCE_CSV += "Teleport error: proceed to Just Visiting|goto20,";
    CHANCE_CSV += "Region restart rolled you back 3 spaces|back3,";
    CHANCE_CSV += "The Cornfield guards arrest you. Go directly|jail,";
    CHANCE_CSV += "Catch the next pod: nearest station|nextrail,";
    CHANCE_CSV += "Your item sold on the marketplace. Collect L$100|get100,";
    CHANCE_CSV += "Sim rollback refund. Collect L$20|get20,";
    CHANCE_CSV += "Premium account bonus. Collect L$150|get150,";
    CHANCE_CSV += "Griefing fine. Pay L$50|pay50";
    CHEST_CSV = "Group gift split. Collect L$50|get50,";
    CHEST_CSV += "Tier refund. Collect L$100|get100,";
    CHEST_CSV += "Pay the region cleanup fee. Pay L$100|pay100,";
    CHEST_CSV += "You won a photo contest. Collect L$120|get120,";
    CHEST_CSV += "Deadhead teleports cost you. Pay L$50|pay50,";
    CHEST_CSV += "Linden Bell dividend. Collect L$25|get25,";
    CHEST_CSV += "Your rental box paid out. Collect L$75|get75,";
    CHEST_CSV += "You mowed the community field. Collect L$30|get30";
}

// ---------- runtime state ----------------------------------------------------
list   gSpaces;        // strided x4: name, type, price, group
list   gPlayers;       // strided x6: key, name, money, space, jailLeft, alive(1/0)
list   gTokens;        // pebble key per seat (0-3), bound in object_rez
integer gCur = 0;      // row index of current player
integer gInGame = FALSE;
integer gListener = -1;
integer gAdminCh = 1;   // owner-only channel; say "menu"
integer gDialogCh;
integer gTurnTick = 0;
key    gDialogTarget = NULL_KEY;   // who the open dialog went to
string gDialogCtx = "";            // "buy"/"jail"/"main"/"build"
list   gOwnership;    // spaceIdx|playerRow pairs
list   gHouses;        // spaceIdx|count pairs
integer gDie1 = -1; integer gDie2 = -1;
key    gDieK1 = NULL_KEY; key gDieK2 = NULL_KEY; // temp-rezzed dice keys
list   gRezQueue;   // bind tags in rez order: "die1","die2","seatN",
                    // "house","hotel"
list   gMarkerKeys; // live house/hotel keys (POOF targets on refresh)
integer gTempStamp = 0;  // unix time of the last temp rebuild
// seat colors for the glass pebbles (seat 0..3), edit to taste
list gSeatColors = [<1.0, 0.25, 0.25>, <0.25, 0.5, 1.0>,
                    <0.3, 0.9, 0.45>, <0.95, 0.8, 0.25>];
integer gDoublesCount = 0;

// Space centers captured 2026-12-10 with the probe script (40 owner
// touches on the live 0.6x0.6 board), then scaled x,y by 5/3 when the
// board prim was resized to 1x1x0.01 (a prim resize moves surface
// points proportionally, so the capture scales exactly). z=0.005 is
// still the top surface (0.01/2). Used when linkset data "coords" is
// empty (owner recalibration via channel 1 still overrides this
// table; run it once if anything sits a hair off). This literal IS the
// live coordinate store: loadCoords() overwrites it in place when
// calibrated linkset data exists, so no second copy is ever held.
list gCoord = [
        <0.41010,-0.40795,0.00500>,
        <0.30917,-0.42068,0.00500>,
        <0.23262,-0.41970,0.00500>,
        <0.15457,-0.42383,0.00500>,
        <0.07660,-0.41357,0.00500>,
        <-0.00158,-0.41685,0.00500>,
        <-0.07722,-0.41918,0.00500>,
        <-0.15488,-0.41738,0.00500>,
        <-0.23488,-0.41905,0.00500>,
        <-0.30480,-0.41862,0.00500>,
        <-0.40028,-0.40135,0.00500>,
        <-0.40743,-0.30815,0.00500>,
        <-0.40970,-0.23107,0.00500>,
        <-0.41812,-0.15353,0.00500>,
        <-0.42015,-0.07848,0.00500>,
        <-0.41802,0.00010,0.00500>,
        <-0.41767,0.07937,0.00500>,
        <-0.41405,0.15317,0.00500>,
        <-0.42005,0.23035,0.00500>,
        <-0.41982,0.30810,0.00500>,
        <-0.41018,0.40833,0.00500>,
        <-0.31283,0.41165,0.00500>,
        <-0.23425,0.41482,0.00500>,
        <-0.15368,0.42018,0.00500>,
        <-0.08075,0.42058,0.00500>,
        <0.00067,0.42038,0.00500>,
        <0.07558,0.42265,0.00500>,
        <0.15402,0.42262,0.00500>,
        <0.23328,0.41895,0.00500>,
        <0.31295,0.42063,0.00500>,
        <0.40927,0.40830,0.00500>,
        <0.42127,0.31162,0.00500>,
        <0.42033,0.23463,0.00500>,
        <0.41598,0.15600,0.00500>,
        <0.42035,0.07995,0.00500>,
        <0.41623,-0.00325,0.00500>,
        <0.41815,-0.07775,0.00500>,
        <0.42243,-0.15437,0.00500>,
        <0.41822,-0.23160,0.00500>,
        <0.42145,-0.30545,0.00500>
];
integer gCalibrating = FALSE; integer gCalIdx = 0;

// pending-action pump: breaks the landOn <-> drawCard <-> applyCard cycle
// that LSL's no-forward-reference rule cannot express directly; the timer
// event dispatches queued landings and card draws
integer PEND_NONE   = 0;
integer PEND_LAND   = 1;
integer PEND_CHANCE = 2;
integer PEND_CHEST  = 3;
integer gPend = 0; integer gPendRow = 0; integer gPendSpace = 0;
// card-draw wait: set when a player lands on a card space; the draw only
// happens when that player touches the matching deck prim. Not part of
// gPend (the pump would auto-dispatch it). If TURN_TIMEOUT is 0 a
// stalling player can hold the table indefinitely, so leave the
// timeout on. Lost on script reset: the resume path skips the card.
integer gCardWait = PEND_NONE; integer gCardRow = 0;
integer gChanceLink = 0;   // deck prim link numbers (0 = not linked)
integer gChestLink  = 0;

// ---------- persistence (linkset data survives reset + region restart) ------
saveState() {
    string s = "";
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        s += llList2String(gPlayers,i) + "," + llList2String(gPlayers,i+1) + "," +
             (string)llList2Integer(gPlayers,i+2) + "," + (string)llList2Integer(gPlayers,i+3) + "," +
             (string)llList2Integer(gPlayers,i+4) + "," + (string)llList2Integer(gPlayers,i+5) + ";";
    }
    llLinksetDataWrite("players", s);
    llLinksetDataWrite("cur", (string)gCur);
    llLinksetDataWrite("ingame", (string)gInGame);
    string o = "";
    for (i = 0; i < llGetListLength(gOwnership); i += 2)
        o += (string)llList2Integer(gOwnership,i) + "," + (string)llList2Integer(gOwnership,i+1) + ";";
    llLinksetDataWrite("own", o);
    string h = "";
    for (i = 0; i < llGetListLength(gHouses); i += 2)
        h += (string)llList2Integer(gHouses,i) + "," + (string)llList2Integer(gHouses,i+1) + ";";
    llLinksetDataWrite("houses", h);
}
loadState() {
    gPlayers = []; gOwnership = []; gHouses = [];
    string s = llLinksetDataRead("players");
    if (s == "") return;
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        string r = llList2String(rows, i);
        if (r != "") {
            list f = llParseString2List(r, [","], []);
            if (llGetListLength(f) == 6)
                gPlayers += [(key)llList2String(f,0), llList2String(f,1),
                             llList2Integer(f,2), llList2Integer(f,3),
                             llList2Integer(f,4), llList2Integer(f,5)];
        }
    }
    gCur = (integer)llLinksetDataRead("cur");
    gInGame = (integer)llLinksetDataRead("ingame");
    string o = llLinksetDataRead("own");
    list orows = llParseString2List(o, [";"], []);
    for (i = 0; i < llGetListLength(orows); i++) {
        string r = llList2String(orows, i);
        if (r != "") {
            list f = llParseString2List(r, [","], []);
            if (llGetListLength(f) == 2)
                gOwnership += [llList2Integer(f,0), llList2Integer(f,1)];
        }
    }
    string h = llLinksetDataRead("houses");
    list hrows = llParseString2List(h, [";"], []);
    for (i = 0; i < llGetListLength(hrows); i++) {
        string r = llList2String(hrows, i);
        if (r != "") {
            list f = llParseString2List(r, [","], []);
            if (llGetListLength(f) == 2)
                gHouses += [llList2Integer(f,0), llList2Integer(f,1)];
        }
    }
}

// ---------- small helpers (defined before first use) ------------------------
integer playerCount() { return llGetListLength(gPlayers) / 6; }

integer findPlayer(key id) {
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Key(gPlayers, i) == id) return i;
    return -1;
}
// per-slot nudge so up to 4 tokens on one space do not overlap
vector seatOffset(integer slot) {
    if (slot == 0) return <0.06, 0.06, 0>;
    if (slot == 1) return <-0.06, 0.06, 0>;
    if (slot == 2) return <0.06, -0.06, 0>;
    return <-0.06, -0.06, 0>;
}
integer slotOnSpace(integer space, key pid) {
    integer slot = 0; integer i;
    integer myRow = findPlayer(pid);
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        if (i != myRow && llList2Integer(gPlayers, i+3) == space) slot++;
    }
    return slot % 4;
}

loadCoords() {
    string s = llLinksetDataRead("coords");
    if (s == "") return;   // keep the baked table below
    gCoord = [];
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < 40; i++) {
        string r = llList2String(rows, i);
        if (r != "") gCoord += (vector)r;
    }
}
vector spacePos(integer space, key pid) {
    if (llGetListLength(gCoord) != 40) return llGetRootPosition(); // uncalibrated
    vector off = llList2Vector(gCoord, space);
    if (pid != NULL_KEY) off += seatOffset(slotOnSpace(space, pid));
    return llGetRootPosition() + off * llGetRootRotation();
}

integer ownerOf(integer space) {
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2)
        if (llList2Integer(gOwnership, i) == space) return llList2Integer(gOwnership, i+1);
    return -1;
}
integer playerOwnsInGroup(integer pRow, integer group) {
    integer n = 0; integer i;
    for (i = 0; i < llGetListLength(gSpaces); i += 4) {
        if (llList2Integer(gSpaces, i+1) == T_PROP &&
            llList2Integer(gSpaces, i+3) == group &&
            ownerOf(i/4) == pRow) n++;
    }
    return n;
}
integer groupSize(integer group) {
    integer n = 0; integer i;
    for (i = 0; i < llGetListLength(gSpaces); i += 4)
        if (llList2Integer(gSpaces, i+1) == T_PROP &&
            llList2Integer(gSpaces, i+3) == group) n++;
    return n;
}
integer housesOn(integer space) {
    integer i;
    for (i = 0; i < llGetListLength(gHouses); i += 2)
        if (llList2Integer(gHouses, i) == space) return llList2Integer(gHouses, i+1);
    return 0;
}
setHouses(integer space, integer n) {
    integer i;
    for (i = 0; i < llGetListLength(gHouses); i += 2) {
        if (llList2Integer(gHouses, i) == space) {
            if (n <= 0) gHouses = llDeleteSubList(gHouses, i, i+1);
            else gHouses = llListReplaceList(gHouses, [n], i+1, i+1);
            return;
        }
    }
    if (n > 0) gHouses += [space, n];
}
integer railsOwned(integer pRow) {
    integer n = 0; integer i;
    for (i = 0; i < llGetListLength(gSpaces); i += 4)
        if (llList2Integer(gSpaces, i+1) == T_RAIL && ownerOf(i/4) == pRow) n++;
    return n;
}
integer utilsOwned(integer pRow) {
    integer n = 0; integer i;
    for (i = 0; i < llGetListLength(gSpaces); i += 4)
        if (llList2Integer(gSpaces, i+1) == T_UTIL && ownerOf(i/4) == pRow) n++;
    return n;
}

whisper(string m) { llWhisper(0, m); }
tell(key id, string m) { if (id != NULL_KEY) llInstantMessage(id, m); }

// ---------- dice ------------------------------------------------------------
// Dice are temp-rezzed "Die" objects (die script inside). Each die
// tumbles itself; the engine only picks values and tells each die its
// value on the dialog channel. Values are recorded even when the dice
// objects are missing, so the game still plays.
sendDie(key dk, integer face) {
    if (dk != NULL_KEY) llRegionSayTo(dk, gDialogCh, "DIE|" + (string)face);
}
reDice() {
    if (llGetInventoryType("Die") != INVENTORY_OBJECT) return;
    gRezQueue += ["die1", "die2"];
    llRezObject("Die", llGetRootPosition() + DICE_OFF1 * llGetRootRotation(),
                ZERO_VECTOR, llGetRootRotation(), gDialogCh);
    llRezObject("Die", llGetRootPosition() + DICE_OFF2 * llGetRootRotation(),
                ZERO_VECTOR, llGetRootRotation(), gDialogCh);
}
rollDice() {
    gDie1 = 1 + (integer)llFrand(6.0);
    gDie2 = 1 + (integer)llFrand(6.0);
    sendDie(gDieK1, gDie1);
    sendDie(gDieK2, gDie2);
}

// ---------- token + marker rendering ----------------------------------------
rezPebble(integer pRow) {
    // one "Player Pebble" per living player, rezzed at the player's
    // CURRENT space (GO at game start); object_rez binds it and sends
    // its seat color
    if (llGetInventoryType("Player Pebble") != INVENTORY_OBJECT) return;
    integer slot = pRow / 6;
    key pid = llList2Key(gPlayers, pRow);
    while (llGetListLength(gTokens) <= slot) gTokens += [NULL_KEY];
    gRezQueue += ["seat" + (string)slot];
    vector pos = spacePos(llList2Integer(gPlayers, pRow+3), pid);
    pos.z += PEBBLE_DZ;
    llRezObject("Player Pebble", pos, ZERO_VECTOR,
                llGetRootRotation(), gDialogCh);
}
// move the seated player's pebble; the pebble script only obeys this board
moveToken(key pid, integer space) {
    integer pRow = findPlayer(pid);
    if (pRow < 0) return;
    integer slot = pRow / 6;
    while (llGetListLength(gTokens) <= slot) gTokens += [NULL_KEY];
    key tok = llList2Key(gTokens, slot);
    if (tok == NULL_KEY) return;   // pebble not bound yet (rez pending)
    vector pos = spacePos(space, pid);
    pos.z += PEBBLE_DZ;
    llRegionSayTo(tok, gDialogCh, "MOVE|" + (string)pos);
}
rezMarkers() {
    // render pass: one "Marker" per house (k 0..3) and hotel (k 4) on
    // every space. Same object for both; the tint that says which it is
    // arrives in object_rez at bind time. Markers are temp and listen
    // for POOF (marker script inside).
    integer i;
    for (i = 0; i < 40; i++) {
        integer n = housesOn(i);
        integer k;
        for (k = 0; k < n; k++) {
            if (llGetInventoryType("Marker") != INVENTORY_OBJECT) return;
            vector pos = spacePos(i, NULL_KEY);
            if (k == 4) gRezQueue += ["hotel"];
            else gRezQueue += ["house"];
            llRezObject("Marker", pos + <0.2*(k%4) - 0.3, 0.25, 0.05>,
                        ZERO_VECTOR, llGetRootRotation(), gDialogCh);
        }
    }
}
// temp prims are swept by the region roughly a minute after rez, so while
// a game runs the board rebuilds them from state on a cycle. The old set
// is POOFed first so nothing doubles up.
refreshTemps() {
    integer i;
    for (i = 0; i < llGetListLength(gTokens); i++) {
        key k = llList2Key(gTokens, i);
        if (k != NULL_KEY) llRegionSayTo(k, gDialogCh, "POOF");
    }
    if (gDieK1 != NULL_KEY) llRegionSayTo(gDieK1, gDialogCh, "POOF");
    if (gDieK2 != NULL_KEY) llRegionSayTo(gDieK2, gDialogCh, "POOF");
    for (i = 0; i < llGetListLength(gMarkerKeys); i++)
        llRegionSayTo(llList2Key(gMarkerKeys, i), gDialogCh, "POOF");
    gTokens = []; gDieK1 = NULL_KEY; gDieK2 = NULL_KEY; gMarkerKeys = [];
    gTempStamp = llGetUnixTime();
    rezMarkers();
    reDice();
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) rezPebble(i);
}
clearTemps() {
    // game over: remove every temp object and forget the bindings
    integer i;
    for (i = 0; i < llGetListLength(gTokens); i++) {
        key k = llList2Key(gTokens, i);
        if (k != NULL_KEY) llRegionSayTo(k, gDialogCh, "POOF");
    }
    if (gDieK1 != NULL_KEY) llRegionSayTo(gDieK1, gDialogCh, "POOF");
    if (gDieK2 != NULL_KEY) llRegionSayTo(gDieK2, gDialogCh, "POOF");
    for (i = 0; i < llGetListLength(gMarkerKeys); i++)
        llRegionSayTo(llList2Key(gMarkerKeys, i), gDialogCh, "POOF");
    gTokens = []; gDieK1 = NULL_KEY; gDieK2 = NULL_KEY; gMarkerKeys = [];
}

integer spend(integer pRow, integer amt) {
    integer cash = llList2Integer(gPlayers, pRow+2);
    if (cash < amt) return FALSE;
    gPlayers = llListReplaceList(gPlayers, [cash - amt], pRow+2, pRow+2);
    return TRUE;
}
earn(integer pRow, integer amt) {
    integer cash = llList2Integer(gPlayers, pRow+2);
    gPlayers = llListReplaceList(gPlayers, [cash + amt], pRow+2, pRow+2);
}

integer rentFor(integer space, integer roll) {
    integer pRow = ownerOf(space);
    if (pRow < 0) return 0;
    integer i = space * 4;
    integer type = llList2Integer(gSpaces, i+1);
    integer price = llList2Integer(gSpaces, i+2);
    integer group = llList2Integer(gSpaces, i+3);
    if (type == T_RAIL) {
        integer n = railsOwned(pRow);
        integer r = 25;
        if (n == 2) r = 50; else if (n == 3) r = 100; else if (n >= 4) r = 200;
        return r;
    }
    if (type == T_UTIL) {
        if (utilsOwned(pRow) >= 2) return roll * 10;
        return roll * 4;
    }
    if (type != T_PROP) return 0;
    integer base = price / 10;              // PLACEHOLDER rent model
    integer h = housesOn(space);
    if (h >= 5) return base * 25;           // hotel
    if (h > 0) {
        integer mult = 1; integer k2;
        for (k2 = 0; k2 < h; k2++) mult *= 2;
        return base * mult;
    }
    if (playerOwnsInGroup(pRow, group) == groupSize(group)) return base * 2;
    return base;
}

// ---------- queued continuations (timer pump) -------------------------------
queueLand(integer pRow, integer space) {
    gPend = PEND_LAND; gPendRow = pRow; gPendSpace = space;
    llSetTimerEvent(0.05);
}

// ---------- card deck buttons (the two standing card prims) ------------------
findDecks() {
    // deck prims by name substring, so any prim naming works as long as
    // it contains "chance" / "chest" (case-insensitive)
    gChanceLink = 0; gChestLink = 0;
    integer i;
    for (i = 2; i <= llGetNumberOfPrims(); i++) {
        string n = llToLower(llGetLinkName(i));
        if (llSubStringIndex(n, "chance") >= 0) gChanceLink = i;
        else if (llSubStringIndex(n, "chest") >= 0) gChestLink = i;
    }
    if (gChanceLink == 0 || gChestLink == 0)
        llOwnerSay("WARNING: no card deck prims found. Link two prims " +
                   "named with \"Chance\" and \"Chest\"; card draws fall " +
                   "back to nothing until then.");
}
string deckNameOf(integer d) {
    if (d == PEND_CHANCE) return "Chance";
    return "Community Chest";
}
string deckCsvOf(integer d) {
    if (d == PEND_CHANCE) return CHANCE_CSV;
    return CHEST_CSV;
}

// ---------- game flow -------------------------------------------------------
beginTurn() {
    integer pRow = gCur;
    key pid = llList2Key(gPlayers, pRow);
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    whisper(llList2String(gPlayers, pRow+1) + "'s turn.");
    if (jailLeft > 0)
        tell(pid, "You are in the Cornfield for " + (string)jailLeft +
             " more turn(s). Touch the board for your options.");
    else
        tell(pid, "Your turn. Touch the board and choose Roll.");
    if (gInGame) {
        if (TURN_TIMEOUT > 0) gTurnTick = TURN_TIMEOUT;
        llSetTimerEvent(1.0);   // heartbeat: drives turn timeout AND the
                                // temp-object refresh clock
    }
    saveState();
}
endTurn() {
    integer pRow = gCur;
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    if (jailLeft > 0)
        gPlayers = llListReplaceList(gPlayers, [jailLeft - 1], pRow+4, pRow+4);
    integer tries = 0;
    do {
        gCur += 6;
        if (gCur >= llGetListLength(gPlayers)) gCur = 0;
        tries++;
    } while (llList2Integer(gPlayers, gCur+5) == 0 && tries <= playerCount());
    gDoublesCount = 0;
    beginTurn();
}

endGame() {
    integer i; integer winner = -1;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) winner = i;
    if (winner >= 0)
        whisper("Game over! " + llList2String(gPlayers, winner+1) + " wins!");
    gInGame = FALSE;
    llLinksetDataWrite("ingame", "0");
    clearTemps();               // sweep dice, pebbles and markers
    llSetTimerEvent(0.0);
    whisper("Touch the board to start a new game.");
}

bankrupt(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    string nm = llList2String(gPlayers, pRow+1);
    whisper(nm + " is bankrupt and leaves the game.");
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2) {
        if (llList2Integer(gOwnership, i+1) == pRow) {
            setHouses(llList2Integer(gOwnership, i), 0);
            gOwnership = llListReplaceList(gOwnership, [-1], i+1, i+1);
        }
    }
    gPlayers = llListReplaceList(gPlayers, [0], pRow+5, pRow+5);
    tell(pid, "Better luck next time.");
    integer alive = 0;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) alive++;
    if (alive <= 1) { endGame(); return; }
    if (gCur == pRow) { endTurn(); return; }
    saveState();
}

// card effects; landing effects queue through the timer pump instead of
// calling landOn directly (no forward references in LSL)
applyCard(integer pRow, string eff) {
    key pid = llList2Key(gPlayers, pRow);
    if (llStringLength(eff) < 3) return;
    string verb = llGetSubString(eff, 0, 2);
    integer arg = (integer)llDeleteSubString(eff, 0, 2);
    if (verb == "pay") {
        if (!spend(pRow, arg)) { bankrupt(pRow); return; }
        whisper(llList2String(gPlayers,pRow+1) + " pays L$" + (string)arg + ".");
    } else if (verb == "get") {
        earn(pRow, arg);
        whisper(llList2String(gPlayers,pRow+1) + " collects L$" + (string)arg + ".");
    } else if (verb == "got") { // goto
        gPlayers = llListReplaceList(gPlayers, [arg], pRow+3, pRow+3);
        moveToken(pid, arg);
        saveState();
        queueLand(pRow, arg);
        return;
    } else if (verb == "jai") {
        gPlayers = llListReplaceList(gPlayers, [20, JAIL_TURNS], pRow+3, pRow+4);
        moveToken(pid, 20);
        whisper("Sent to the Cornfield!");
    } else if (verb == "bac") { // back3
        integer sp = llList2Integer(gPlayers, pRow+3) - 3;
        if (sp < 0) sp += 40;
        gPlayers = llListReplaceList(gPlayers, [sp], pRow+3, pRow+3);
        moveToken(pid, sp);
        saveState();
        queueLand(pRow, sp);
        return;
    } else if (verb == "nex") { // nearest railroad
        integer sp = llList2Integer(gPlayers, pRow+3);
        integer k;
        for (k = 1; k <= 40; k++) {
            integer cand = (sp + k) % 40;
            if (llList2Integer(gSpaces, cand*4+1) == T_RAIL) {
                gPlayers = llListReplaceList(gPlayers, [cand], pRow+3, pRow+3);
                moveToken(pid, cand);
                saveState();
                queueLand(pRow, cand);
                k = 41;
            }
        }
        return;
    }
    saveState();
}

landOn(integer pRow, integer space, integer roll) {
    key pid = llList2Key(gPlayers, pRow);
    string nm = llList2String(gPlayers, pRow+1);
    integer i = space * 4;
    string nmS = llList2String(gSpaces, i);
    integer type = llList2Integer(gSpaces, i+1);
    integer price = llList2Integer(gSpaces, i+2);
    whisper(nm + " lands on " + nmS + ".");
    if (type == T_CHANCE) {
        gCardWait = PEND_CHANCE; gCardRow = pRow;
        tell(pid, "Touch the Chance deck to draw your card.");
        return;
    }
    if (type == T_CHEST) {
        gCardWait = PEND_CHEST; gCardRow = pRow;
        tell(pid, "Touch the Community Chest deck to draw your card.");
        return;
    }
    if (type == T_TAX) {
        if (!spend(pRow, price)) { bankrupt(pRow); return; }
        whisper(nm + " pays L$" + (string)price + " tax.");
        saveState(); endTurn(); return;
    }
    if (type == T_GOTOJAIL) {
        gPlayers = llListReplaceList(gPlayers, [20, JAIL_TURNS], pRow+3, pRow+4);
        moveToken(pid, 20);
        whisper("Go directly to the Cornfield!");
        saveState(); endTurn(); return;
    }
    if (type == T_PARK || type == T_GO || type == T_JAIL) { saveState(); endTurn(); return; }
    integer owner = ownerOf(space);
    if (owner < 0) {
        if (llList2Integer(gPlayers, pRow+2) >= price) {
            gDialogCtx = "buy"; gDialogTarget = pid;
            tell(pid, nmS + " is for sale for L$" + (string)price + ".");
            llDialog(pid, "Buy " + nmS + " for L$" + (string)price + "?",
                     ["Buy", "Pass"], gDialogCh);
            llListenControl(gListener, TRUE);
        } else {
            whisper(nm + " cannot afford " + nmS + " and passes.");
            saveState(); endTurn();
        }
        return;
    }
    if (owner == pRow) { saveState(); endTurn(); return; }
    integer rent = rentFor(space, roll);
    if (rent <= 0) { saveState(); endTurn(); return; }
    if (!spend(pRow, rent)) { bankrupt(pRow); return; }
    earn(owner, rent);
    whisper(nm + " pays L$" + (string)rent + " rent to " +
            llList2String(gPlayers, owner+1) + ".");
    saveState();
    endTurn();
}

drawCard(integer pRow, string deckCsv, string deckName) {
    list deck = llParseString2List(deckCsv, [","], []);
    integer pick = (integer)llFrand((float)llGetListLength(deck));
    list card = llParseString2List(llList2String(deck, pick), ["|"], []);
    whisper(deckName + ": " + llList2String(card, 0));
    applyCard(pRow, llList2String(card, 1));
    // if the card queued a landing, the pump continues the turn;
    // otherwise the card ends the turn here
    if (gPend == PEND_NONE) endTurn();
}

doRoll(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    if (jailLeft > 0) { tell(pid, "Use your jail options first."); return; }
    rollDice();
    integer d1 = gDie1;
    integer d2 = gDie2;
    whisper(llList2String(gPlayers, pRow+1) + " rolls " + (string)d1 + " + " +
            (string)d2 + " = " + (string)(d1 + d2) + ".");
    if (d1 == d2) {
        gDoublesCount++;
        if (gDoublesCount >= 3) {
            whisper("Three doubles in a row, straight to the Cornfield!");
            gPlayers = llListReplaceList(gPlayers, [20, JAIL_TURNS], pRow+3, pRow+4);
            moveToken(pid, 20);
            gDoublesCount = 0;
            saveState(); endTurn(); return;
        }
    } else gDoublesCount = 0;
    integer sp = llList2Integer(gPlayers, pRow+3) + d1 + d2;
    integer passedGo = (sp >= 40);
    sp = sp % 40;
    if (passedGo) {
        earn(pRow, GO_SALARY);
        whisper(llList2String(gPlayers, pRow+1) + " passes GO and collects L$" +
                (string)GO_SALARY + ".");
    }
    gPlayers = llListReplaceList(gPlayers, [sp], pRow+3, pRow+3);
    moveToken(pid, sp);
    landOn(pRow, sp, d1 + d2);
    saveState();
}

jailMenu(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    gDialogCtx = "jail"; gDialogTarget = pid;
    integer jl = llList2Integer(gPlayers, pRow+4);
    llDialog(pid, "In the Cornfield (" + (string)jl + " turns left).",
             ["Pay L$50", "Roll for doubles"], gDialogCh);
    llListenControl(gListener, TRUE);
}

mainMenu(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    gDialogCtx = "main"; gDialogTarget = pid;
    list btns = ["Roll", "Build", "Status"];
    if (llList2Integer(gPlayers, pRow+4) > 0) btns = ["Jail options", "Status"];
    llDialog(pid, "Luskwood Board. Money: L$" +
             (string)llList2Integer(gPlayers, pRow+2), btns, gDialogCh);
    llListenControl(gListener, TRUE);
}

buildMenu(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    list opts = [];
    integer i;
    for (i = 0; i < 40; i++) {
        if (ownerOf(i) == pRow && llList2Integer(gSpaces, i*4+1) == T_PROP) {
            integer grp = llList2Integer(gSpaces, i*4+3);
            if (playerOwnsInGroup(pRow, grp) == groupSize(grp) && housesOn(i) < 5)
                opts += [llList2String(gSpaces, i*4)];
        }
    }
    if (llGetListLength(opts) == 0) {
        tell(pid, "You have no eligible spaces to build on.");
        mainMenu(pRow);
        return;
    }
    gDialogCtx = "build"; gDialogTarget = pid;
    llDialog(pid, "Build a house where?", opts, gDialogCh);
    llListenControl(gListener, TRUE);
}

buildHouse(integer pRow, integer space) {
    key pid = llList2Key(gPlayers, pRow);
    integer h = housesOn(space);
    integer cost = llList2Integer(gSpaces, space*4+2) / 2; // PLACEHOLDER house cost
    if (h >= 5) { tell(pid, "That space already has a hotel."); return; }
    integer grp = llList2Integer(gSpaces, space*4+3);
    integer i;
    for (i = 0; i < 40; i++) {
        if (i != space && llList2Integer(gSpaces, i*4+3) == grp &&
            ownerOf(i) == pRow && housesOn(i) < h) {
            tell(pid, "Build evenly: " + llList2String(gSpaces, i*4) +
                 " has fewer houses.");
            return;
        }
    }
    if (!spend(pRow, cost)) { tell(pid, "Not enough money."); return; }
    setHouses(space, h + 1);
    whisper(llList2String(gPlayers, pRow+1) + " builds on " +
            llList2String(gSpaces, space*4) + " for L$" + (string)cost + ".");
    rezMarkers();
    saveState();
}

// start the game: rez one token per seated player, first player's turn
startGame() {
    if (playerCount() < MIN_PLAYERS) {
        whisper("Not enough players yet.");
        return;
    }
    gInGame = TRUE;
    llLinksetDataWrite("ingame", "1");
    whisper("The game begins! Everyone starts on GO with L$" +
            (string)START_MONEY + ".");
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        rezPebble(i);
    reDice();
    gTempStamp = llGetUnixTime();
    gCur = 0;
    beginTurn();
}

// ---------- calibration mode ------------------------------------------------
startCalibration() {
    gCalibrating = TRUE; gCalIdx = 0;
    llLinksetDataWrite("coords", "");
    llOwnerSay("CALIBRATION: touch each of the 40 spaces in board order, " +
               "starting at GO. 0/40 recorded.");
}
saveCalPoint(vector point) {
    vector off = (point - llGetRootPosition()) / llGetRootRotation();
    string s = llLinksetDataRead("coords");
    if (gCalIdx > 0) s += ";";
    s += (string)off;
    llLinksetDataWrite("coords", s);
    llOwnerSay("Calibrated " + llList2String(gSpaces, gCalIdx*4) +
               " (" + (string)(gCalIdx+1) + "/40).");
    gCalIdx++;
    if (gCalIdx >= 40) {
        gCalibrating = FALSE;
        loadCoords();
        llOwnerSay("Calibration complete. Tokens, houses and hotels now " +
                   "render on the art.");
    }
}

// owner "Dump State" button: one-screen summary of the game state
ownerDump() {
    integer i;
    string s = "Players:";
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        s += " " + llList2String(gPlayers, i+1) + " L$" +
             (string)llList2Integer(gPlayers, i+2);
        if (llList2Integer(gPlayers, i+5) == 0) s += " (out)";
        s += ";";
    }
    llOwnerSay(s);
    if (gInGame)
        llOwnerSay("In game. Turn: " + llList2String(gPlayers, gCur+1) +
                   ". Owned spaces: " +
                   (string)(llGetListLength(gOwnership)/2) + ", houses: " +
                   (string)(llGetListLength(gHouses)/2) + ".");
    else
        llOwnerSay("No game running. Seated: " + (string)playerCount() + ".");
    llOwnerSay("Coords: " + (string)llGetListLength(gCoord) + "/40. " +
               "Free memory: " + (string)llGetFreeMemory() + " bytes.");
}

// ---------- default ---------------------------------------------------------
default {
    state_entry() {
        // memory checkpoints: the 2026-12-10 Stack-Heap Collision has to
        // be located before the budget can be fixed. MEM boot prints
        // before any table is built (baseline = bytecode + globals);
        // MEM tables prints after the deed parse + CSV clear.
        llOwnerSay("MEM boot " + (string)llGetFreeMemory());
        buildTables();
        // rows are name|type|price|group, comma between rows: split on
        // BOTH delimiters so gSpaces becomes the flat 160-entry x4 stride
        // the rest of the script indexes into
        gSpaces = llParseString2List(DEED_CSV, ["|", ","], []);
        if (llGetListLength(gSpaces) != 160)
            llOwnerSay("DEED TABLE ERROR: expected 40 rows, got " +
                       (string)(llGetListLength(gSpaces)/4) + ". Fix the CSV.");
        // the table now lives in gSpaces; drop the raw string so the Mono
        // garbage collector reclaims ~1.6 KB. (The decks stay: drawCard
        // rereads them on every draw.)
        DEED_CSV = "";
        llOwnerSay("MEM tables " + (string)llGetFreeMemory());
        // dialog channel from the object key; masked to stay negative and
        // nonzero (a raw 0x8-prefixed hex value can overflow to positive)
        integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
        gDialogCh = -(h % 1000000000) - 1;
        findDecks();
        loadCoords();
        loadState();
        gTempStamp = llGetUnixTime();
        // the game rezzes these from inventory; warn early if missing
        if (llGetInventoryType("Die") != INVENTORY_OBJECT)
            llOwnerSay("WARNING: inventory object \"Die\" (die script " +
                       "inside) is missing; dice will not appear.");
        if (llGetInventoryType("Player Pebble") != INVENTORY_OBJECT)
            llOwnerSay("WARNING: inventory object \"Player Pebble\" " +
                       "(token script inside) is missing; player pieces " +
                       "will not appear.");
        if (llGetInventoryType("Marker") != INVENTORY_OBJECT)
            llOwnerSay("WARNING: inventory object \"Marker\" (marker " +
                       "script inside) is missing; builds will not " +
                       "render.");
        gListener = llListen(gDialogCh, "", NULL_KEY, "");
        llListenControl(gListener, FALSE);
        llListen(gAdminCh, "", llGetOwner(), "");
        // resume a persisted game: re-rez temps for every living player
        if (gInGame) {
            integer i;
            whisper("Resuming game in progress.");
            rezMarkers();
            for (i = 0; i < llGetListLength(gPlayers); i += 6)
                if (llList2Integer(gPlayers, i+5) != 0) rezPebble(i);
            reDice();
            gTempStamp = llGetUnixTime();
            beginTurn();
        }
        whisper("Luskwood Board ready. Touch to join. Owner: channel 1, " +
                "say 'menu' for the owner menu.");
        llOwnerSay("MEM ready " + (string)llGetFreeMemory());
    }
    on_rez(integer p) { llResetScript(); }
    changed(integer c) {
        // re-find the deck buttons if the linkset is edited in place
        if (c & CHANGED_LINK) findDecks();
    }
    // bind freshly rezzed temp objects, in rez order (gRezQueue tags)
    object_rez(key id) {
        string tag = llList2String(gRezQueue, 0);
        gRezQueue = llDeleteSubList(gRezQueue, 0, 0);
        if (tag == "die1") {
            gDieK1 = id;
            // refresh path: restore the last face without a tumble
            if (gDie1 >= 1) llRegionSayTo(id, gDialogCh,
                "FACE|" + (string)gDie1);
        } else if (tag == "die2") {
            gDieK2 = id;
            if (gDie2 >= 1) llRegionSayTo(id, gDialogCh,
                "FACE|" + (string)gDie2);
        } else if (llSubStringIndex(tag, "seat") == 0) {
            integer slot = (integer)llDeleteSubString(tag, 0, 3);
            while (llGetListLength(gTokens) <= slot) gTokens += [NULL_KEY];
            gTokens = llListReplaceList(gTokens, [id], slot, slot);
            if (slot < llGetListLength(gSeatColors))
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)llList2Vector(gSeatColors, slot));
        } else if (tag == "house" || tag == "hotel") {
            gMarkerKeys += [id];
            if (tag == "house")
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)HOUSE_COLOR);
            else
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)HOTEL_COLOR);
        }
    }
    listen(integer ch, string name, key id, string msg) {
        // ---- owner admin channel: say "menu" on channel 1 ----
        if (ch == gAdminCh) {
            if (msg == "menu") {
                llDialog(llGetOwner(), "Luskwood Board owner menu",
                         ["Free Memory", "Dump State", "Dice Test",
                          "Calibrate", "End Game", "Reset"], gAdminCh);
            } else if (msg == "Free Memory") {
                llOwnerSay("Free script memory: " +
                           (string)llGetFreeMemory() + " bytes.");
            } else if (msg == "Dump State") {
                ownerDump();
            } else if (msg == "Dice Test") {
                rollDice();
                whisper("Dice test: " + (string)gDie1 + " + " +
                        (string)gDie2);
            } else if (msg == "Calibrate" || msg == "calibrate") {
                startCalibration();
            } else if (msg == "End Game") {
                if (gInGame) endGame();
                else llOwnerSay("No game running.");
            } else if (msg == "Reset" || msg == "reset") {
                llLinksetDataDelete("players"); llLinksetDataDelete("own");
                llLinksetDataDelete("houses"); llLinksetDataDelete("ingame");
                llLinksetDataDelete("cur");
                llOwnerSay("Game state cleared. Resetting script.");
                llResetScript();
            }
            return;
        }
        // object chatter is ignored: rezzed objects never speak, binding
        // happens in object_rez
        if (llGetAgentSize(id) == ZERO_VECTOR) return;
        // ---- avatar dialogs ----
        integer pRow = findPlayer(id);
        if (gDialogTarget != id || pRow < 0) {
            if (pRow >= 0) tell(id, "It is not your turn.");
            return;
        }
        llListenControl(gListener, FALSE);
        if (gDialogCtx == "join" && msg == "Start") { startGame(); return; }
        if (!gInGame) return;
        if (pRow != gCur) { tell(id, "It is not your turn."); return; }
        if (gDialogCtx == "buy") {
            if (msg == "Buy") {
                integer space = llList2Integer(gPlayers, pRow+3);
                integer price = llList2Integer(gSpaces, space*4+2);
                if (spend(pRow, price)) {
                    gOwnership += [space, pRow];
                    whisper(llList2String(gPlayers, pRow+1) + " buys " +
                             llList2String(gSpaces, space*4) + "!");
                    saveState(); endTurn();
                } else { tell(id, "You cannot afford it."); endTurn(); }
            } else endTurn();
        } else if (gDialogCtx == "jail") {
            if (msg == "Pay L$50") {
                if (spend(pRow, JAIL_FINE)) {
                    gPlayers = llListReplaceList(gPlayers, [0], pRow+4, pRow+4);
                    whisper(llList2String(gPlayers, pRow+1) +
                            " pays L$50 and leaves the Cornfield.");
                    saveState(); doRoll(pRow);
                } else tell(id, "Not enough money.");
            } else if (msg == "Roll for doubles") {
                rollDice();
                whisper("Jail roll: " + (string)gDie1 + " + " + (string)gDie2);
                if (gDie1 == gDie2) {
                    gPlayers = llListReplaceList(gPlayers, [0], pRow+4, pRow+4);
                    doRoll(pRow);
                } else { whisper("No doubles."); saveState(); endTurn(); }
            }
        } else if (gDialogCtx == "main") {
            if (msg == "Roll") doRoll(pRow);
            else if (msg == "Build") buildMenu(pRow);
            else if (msg == "Jail options") jailMenu(pRow);
            else if (msg == "Status") {
                integer i;
                string s = "Players:";
                for (i = 0; i < llGetListLength(gPlayers); i += 6)
                    s += " " + llList2String(gPlayers, i+1) + ": L$" +
                         (string)llList2Integer(gPlayers, i+2);
                whisper(s);
                mainMenu(pRow);
            }
        } else if (gDialogCtx == "build") {
            integer i;
            for (i = 0; i < 40; i++) {
                if (llList2String(gSpaces, i*4) == msg) { buildHouse(pRow, i); i = 40; }
            }
            mainMenu(pRow);
        }
    }
    touch_start(integer n) {
        integer i;
        for (i = 0; i < n; i++) {
            key id = llDetectedKey(i);
            integer ln = llDetectedLinkNumber(i);
            if (gCalibrating && id == llGetOwner()) {
                // calibration points only come from the board prim face
                if (ln == LINK_ROOT) saveCalPoint(llDetectedTouchPos(i));
                return;
            }
            if (gInGame) {
                integer pRow = findPlayer(id);
                // the two standing deck prims are the card-draw buttons
                if (ln == gChanceLink || ln == gChestLink) {
                    integer deck = PEND_CHANCE;
                    if (ln == gChestLink) deck = PEND_CHEST;
                    if (gCardWait == PEND_NONE) {
                        tell(id, "No card to draw right now.");
                    } else if (deck != gCardWait) {
                        tell(id, "The card to draw is from the " +
                             deckNameOf(gCardWait) + " deck.");
                    } else if (pRow != gCardRow) {
                        tell(id, llList2String(gPlayers, gCardRow+1) +
                             " draws from that deck.");
                    } else {
                        gCardWait = PEND_NONE;
                        whisper(llList2String(gPlayers, pRow+1) +
                                " draws from the " + deckNameOf(deck) +
                                " deck.");
                        drawCard(pRow, deckCsvOf(deck), deckNameOf(deck));
                    }
                    return;
                }
                if (pRow < 0) { tell(id, "A game is in progress."); return; }
                if (llList2Integer(gPlayers, pRow+5) == 0) { tell(id, "You were eliminated."); return; }
                if (pRow != gCur) { tell(id, "It is not your turn."); return; }
                // while a draw is pending, the deck prim is the only way on
                if (gCardWait != PEND_NONE) {
                    tell(id, "Touch the " + deckNameOf(gCardWait) +
                         " deck to draw your card.");
                    return;
                }
                mainMenu(pRow);
            } else {
                if (findPlayer(id) >= 0) { tell(id, "You are already seated."); return; }
                if (playerCount() >= MAX_PLAYERS) { tell(id, "Table is full."); return; }
                gPlayers += [id, llKey2Name(id), START_MONEY, 0, 0, 1];
                whisper(llKey2Name(id) + " joins the game (" +
                        (string)playerCount() + " seated).");
                if (playerCount() >= MIN_PLAYERS) {
                    gDialogCtx = "join"; gDialogTarget = id;
                    llDialog(id, "Start the game?", ["Start", "Wait"], gDialogCh);
                    llListenControl(gListener, TRUE);
                }
            }
        }
    }
    timer() {
        // temp objects only live ~60s; rebuild them from state on a cycle
        if (gInGame && llGetUnixTime() - gTempStamp >= TEMP_REFRESH_S)
            refreshTemps();
        // pending-action pump: dispatches queued landings and card draws
        if (gPend != PEND_NONE) {
            integer pend = gPend;
            integer row = gPendRow;
            integer space = gPendSpace;
            gPend = PEND_NONE;
            llSetTimerEvent(0.0);
            // keep the 1s heartbeat while the game is running
            if (gInGame) llSetTimerEvent(1.0);
            if (pend == PEND_LAND) landOn(row, space, 0);
            else if (pend == PEND_CHANCE) drawCard(row, CHANCE_CSV, "Chance");
            else if (pend == PEND_CHEST) drawCard(row, CHEST_CSV, "Community Chest");
            return;
        }
        if (gInGame && TURN_TIMEOUT > 0 && gTurnTick > 0) {
            gTurnTick--;
            if (gTurnTick == 0) {
                if (gCardWait != PEND_NONE) {
                    // stalling on the deck prim cannot dodge the card:
                    // the timeout draws it for the player instead
                    integer deck = gCardWait;
                    gCardWait = PEND_NONE;
                    whisper(llList2String(gPlayers, gCur+1) +
                            " ran out of time; the card is drawn for them.");
                    // drawCard either queued a landing (the pump continues
                    // the turn) or ended the turn itself: no endTurn here,
                    // it would advance twice
                    drawCard(gCardRow, deckCsvOf(deck), deckNameOf(deck));
                } else {
                    whisper(llList2String(gPlayers, gCur+1) +
                            " ran out of time.");
                    endTurn();
                }
            }
        }
    }
}
