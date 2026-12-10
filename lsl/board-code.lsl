// ============================================================================
// LUSKWOOD BOARD - GAME ENGINE  v0.4.1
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
//   The die, player piece and build markers are NOT linked: they live
//           in the root inventory as the objects "Die", "Player Pebble"
//           and "Marker". All three are TEMP-REZZED while a game runs,
//           so they never count against the parcel prim limit. The
//           region sweeps temp prims roughly a minute after rez, so the
//           renderer rebuilds them from state on a 45 s cycle.
//
// Inventory needed in the root:
//   Die                     die object, die script inside; its six pip
//                           textures sit on its six faces permanently,
//                           values are shown by rotating the prim
//   Player Pebble           player piece object, token script inside;
//                           a glass half-sphere tinted per player color
//   Marker                  the ONE build marker object (marker script
//                           inside), rezzed for every house and every
//                           hotel; the renderer tints it dark green
//                           for a house or dark red for a hotel on bind, so
//                           the object itself can stay neutral
//
// ALSO REQUIRED in this same root prim: the scripts "Board Data" and
// "Board Renderer". Board Data seeds the game tables into LINKSET DATA
// (region-side storage that does not count against script memory; the
// 64 KB Mono budget could not hold the tables). Keys: deed0..deed39,
// chance, chest, coords. Board Renderer owns all rezzed objects: dice,
// pebbles, markers, the 45 s refresh cycle and object binding. This
// engine sends it one-line commands over llMessageLinked num 7401
// (PEBBLE, MOVE, DICEROLL, DICESHOW, MARKERS, RSTART, POOFALL, RELOAD)
// and answers its num 7402 re-render request after a renderer reset.
// The engine reads table rows on demand with llLinksetDataRead and
// waits at boot until the data is present.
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
// All display tunables (temp refresh cycle, pebble flush height, dice
// spots, house/hotel tints, seat colors) live in the RENDERER script;
// this script only decides WHAT to show, not where or how.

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

// ---------- runtime state ----------------------------------------------------
list   gPlayers;       // strided x6: key, name, money, space, jailLeft, alive(1/0)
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
integer gDie1 = -1; integer gDie2 = -1;  // last dice VALUES (objects: renderer)
integer gDoublesCount = 0;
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
// occupancy nudge index so up to 4 tokens on one space do not overlap;
// the RENDERER applies the offset, this computes the index from gPlayers
integer slotOnSpace(integer space, key pid) {
    integer slot = 0; integer i;
    integer myRow = findPlayer(pid);
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        if (i != myRow && llList2Integer(gPlayers, i+3) == space) slot++;
    }
    return slot % 4;
}

integer ownerOf(integer space) {
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2)
        if (llList2Integer(gOwnership, i) == space) return llList2Integer(gOwnership, i+1);
    return -1;
}
// ---------- deed table readers (data lives in linkset data) -----------------
// The "Board Data" script seeds deed0..deed39 as "name|type|price|group".
// Reading one row on demand keeps the 64 KB script budget free of a
// 160-element parsed table (in Mono every list string costs 18 bytes
// plus 2 per character, so the old flat table was ~7 KB of heap).
string deedRow(integer space) {
    return llLinksetDataRead("deed" + (string)space);
}
string deedName(integer space) {
    return llList2String(llParseString2List(deedRow(space), ["|"], []), 0);
}
integer deedInt(integer space, integer field) {
    // field 1 = type, 2 = price, 3 = group
    return llList2Integer(llParseString2List(deedRow(space), ["|"], []), field);
}
integer playerOwnsInGroup(integer pRow, integer group) {
    integer n = 0; integer i;
    for (i = 0; i < 40; i++) {
        if (deedInt(i, 1) == T_PROP &&
            deedInt(i, 3) == group &&
            ownerOf(i) == pRow) n++;
    }
    return n;
}
integer groupSize(integer group) {
    integer n = 0; integer i;
    for (i = 0; i < 40; i++)
        if (deedInt(i, 1) == T_PROP && deedInt(i, 3) == group) n++;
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
    for (i = 0; i < 40; i++)
        if (deedInt(i, 1) == T_RAIL && ownerOf(i) == pRow) n++;
    return n;
}
integer utilsOwned(integer pRow) {
    integer n = 0; integer i;
    for (i = 0; i < 40; i++)
        if (deedInt(i, 1) == T_UTIL && ownerOf(i) == pRow) n++;
    return n;
}

whisper(string m) { llWhisper(0, m); }
tell(key id, string m) { if (id != NULL_KEY) llInstantMessage(id, m); }

// ---------- renderer commands (the Renderer script owns all display) --------
// One-line commands over llMessageLinked: the renderer rezzes and moves
// the temp dice, pebbles and markers, runs the 45 s refresh cycle and
// binds the objects. num 7401 = renderer commands, num 7402 = the
// renderer asking for a re-render after its own reset.
sendR(string cmd) {
    llMessageLinked(LINK_THIS, 7401, cmd, "");
}
// move a player's pebble; the engine computes the occupancy nudge index
// from gPlayers, the renderer applies the offset and the position
moveTokenCmd(integer pRow, integer space) {
    key pid = llList2Key(gPlayers, pRow);
    sendR("MOVE|" + (string)(pRow/6) + "|" + (string)space + "|" +
          (string)slotOnSpace(space, pid));
}
// re-send every render command for a running game: used on resume and
// when the renderer asks after its own reset
resendRenders() {
    sendR("MARKERS|" + llDumpList2String(gHouses, ","));
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        if (llList2Integer(gPlayers, i+5) != 0)
            sendR("PEBBLE|" + (string)(i/6) + "|" +
                  (string)llList2Integer(gPlayers, i+3) + "|" +
                  (string)slotOnSpace(llList2Integer(gPlayers, i+3),
                                      llList2Key(gPlayers, i)));
    }
    sendR("DICESHOW|" + (string)gDie1 + "|" + (string)gDie2);
    sendR("RSTART");
}
rollDice() {
    gDie1 = 1 + (integer)llFrand(6.0);
    gDie2 = 1 + (integer)llFrand(6.0);
    sendR("DICEROLL|" + (string)gDie1 + "|" + (string)gDie2);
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
    integer type = deedInt(space, 1);
    integer price = deedInt(space, 2);
    integer group = deedInt(space, 3);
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
    if (d == PEND_CHANCE) return llLinksetDataRead("chance");
    return llLinksetDataRead("chest");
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
        llSetTimerEvent(1.0);   // heartbeat: drives the turn timeout and
                                // the pending-action pump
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
    sendR("POOFALL");           // renderer sweeps dice, pebbles and markers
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
        moveTokenCmd(pRow, arg);
        saveState();
        queueLand(pRow, arg);
        return;
    } else if (verb == "jai") {
        gPlayers = llListReplaceList(gPlayers, [20, JAIL_TURNS], pRow+3, pRow+4);
        moveTokenCmd(pRow, 20);
        whisper("Sent to the Cornfield!");
    } else if (verb == "bac") { // back3
        integer sp = llList2Integer(gPlayers, pRow+3) - 3;
        if (sp < 0) sp += 40;
        gPlayers = llListReplaceList(gPlayers, [sp], pRow+3, pRow+3);
        moveTokenCmd(pRow, sp);
        saveState();
        queueLand(pRow, sp);
        return;
    } else if (verb == "nex") { // nearest railroad
        integer sp = llList2Integer(gPlayers, pRow+3);
        integer k;
        for (k = 1; k <= 40; k++) {
            integer cand = (sp + k) % 40;
            if (deedInt(cand, 1) == T_RAIL) {
                gPlayers = llListReplaceList(gPlayers, [cand], pRow+3, pRow+3);
                moveTokenCmd(pRow, cand);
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
    string nmS = deedName(space);
    integer type = deedInt(space, 1);
    integer price = deedInt(space, 2);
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
        moveTokenCmd(pRow, 20);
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
            moveTokenCmd(pRow, 20);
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
    moveTokenCmd(pRow, sp);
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
        if (ownerOf(i) == pRow && deedInt(i, 1) == T_PROP) {
            integer grp = deedInt(i, 3);
            if (playerOwnsInGroup(pRow, grp) == groupSize(grp) && housesOn(i) < 5)
                opts += [deedName(i)];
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
    integer cost = deedInt(space, 2) / 2; // PLACEHOLDER house cost
    if (h >= 5) { tell(pid, "That space already has a hotel."); return; }
    integer grp = deedInt(space, 3);
    integer i;
    for (i = 0; i < 40; i++) {
        if (i != space && deedInt(i, 3) == grp &&
            ownerOf(i) == pRow && housesOn(i) < h) {
            tell(pid, "Build evenly: " + deedName(i) +
                 " has fewer houses.");
            return;
        }
    }
    if (!spend(pRow, cost)) { tell(pid, "Not enough money."); return; }
    setHouses(space, h + 1);
    whisper(llList2String(gPlayers, pRow+1) + " builds on " +
            deedName(space) + " for L$" + (string)cost + ".");
    sendR("MARKERS|" + llDumpList2String(gHouses, ","));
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
    integer space;
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        space = llList2Integer(gPlayers, i+3);
        sendR("PEBBLE|" + (string)(i/6) + "|" + (string)space + "|" +
              (string)slotOnSpace(space, llList2Key(gPlayers, i)));
    }
    sendR("DICESHOW|" + (string)gDie1 + "|" + (string)gDie2);
    sendR("RSTART");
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
    llOwnerSay("Calibrated " + deedName(gCalIdx) +
               " (" + (string)(gCalIdx+1) + "/40).");
    gCalIdx++;
    if (gCalIdx >= 40) {
        gCalibrating = FALSE;
        sendR("RELOAD");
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
    llOwnerSay("Free memory: " + (string)llGetFreeMemory() + " bytes.");
}

// ---------- boot (waits for the Board Data script's tables) ------------------
// The tables live in linkset data, seeded by the "Board Data" script.
// This runs once they are present; state_entry and timer() just poll.
integer gBooted = FALSE;
tryBoot() {
    if (gBooted) return;
    gBooted = TRUE;
    // dialog channel from the object key; masked to stay negative and
    // nonzero (a raw 0x8-prefixed hex value can overflow to positive)
    integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
    gDialogCh = -(h % 1000000000) - 1;
    findDecks();
    loadState();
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
    // resume a persisted game: renderer re-renders every temp object
    if (gInGame) {
        whisper("Resuming game in progress.");
        resendRenders();
        beginTurn();
    }
    // the boot poll timer stops here; the game re-arms it when needed
    if (!gInGame) llSetTimerEvent(0.0);
    whisper("Luskwood Board ready. Touch to join. Owner: channel 1, " +
            "say 'menu' for the owner menu.");
    llOwnerSay("MEM ready " + (string)llGetFreeMemory());
}

// ---------- default ---------------------------------------------------------
default {
    state_entry() {
        // free-memory checkpoint right at the start: this number is the
        // compiled script's budget after globals, before any work
        llOwnerSay("MEM boot " + (string)llGetFreeMemory());
        if (deedRow(39) != "") tryBoot();
        else {
            llOwnerSay("Waiting for the \"Board Data\" script to seed " +
                       "the tables...");
            llSetTimerEvent(0.5);
        }
    }
    on_rez(integer p) { llResetScript(); }
    changed(integer c) {
        // re-find the deck buttons if the linkset is edited in place
        if (c & CHANGED_LINK) findDecks();
    }
    // the renderer asks for a full re-render after its own reset
    link_message(integer src, integer num, string str, key id) {
        if (num == 7402 && gBooted && gInGame) resendRenders();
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
        // object chatter is ignored: rezzed objects never speak, the
        // renderer binds them through object_rez in its own script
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
                integer price = deedInt(space, 2);
                if (spend(pRow, price)) {
                    gOwnership += [space, pRow];
                    whisper(llList2String(gPlayers, pRow+1) + " buys " +
                             deedName(space) + "!");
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
                if (deedName(i) == msg) { buildHouse(pRow, i); i = 40; }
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
        // boot poll: waiting for the Board Data script's tables
        if (!gBooted) {
            if (deedRow(39) != "") tryBoot();
            return;
        }
        // pending-action pump: dispatches queued landings and card draws
        if (gPend != PEND_NONE) {
            integer pend = gPend;
            integer row = gPendRow;
            integer space = gPendSpace;
            gPend = PEND_NONE;
            llSetTimerEvent(0.0);
            // keep the 1s heartbeat while the game is running
            // (turn timeout and pump; the renderer keeps its own clock)
            if (gInGame) llSetTimerEvent(1.0);
            if (pend == PEND_LAND) landOn(row, space, 0);
            else if (pend == PEND_CHANCE)
                drawCard(row, deckCsvOf(PEND_CHANCE), "Chance");
            else if (pend == PEND_CHEST)
                drawCard(row, deckCsvOf(PEND_CHEST), "Community Chest");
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
