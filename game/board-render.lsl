// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - RENDERER SCRIPT  v0.3.8
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.3.8: status line lists each player on their OWN line (join is
// "\n" instead of " | "), so four players read as a tidy stack above
// the board instead of one long line.
// v0.3.7: lone-pebble centering fix. seatOffset returned a corner
// nudge even for occupancy slot 0, so the FIRST (and usually only)
// pebble on a space sat about 6 cm diagonally off the calibrated
// point on every space. Slot 0 is now exactly the calibrated touch
// point; slots 1-3 keep the distinct corner nudges.
// v0.3.6: floating status line. llSetText above the board shows every
// ALIVE player's name and money, with the current player's entry
// marked "(turn)": "Alice L$1500 | Bob L$1440 (turn) | ...". It is
// rendered from the same players/cur linkset keys the pebbles use,
// so it refreshes on every SYNCR (the engine syncs after every money
// or turn change). Cleared on POOFALL and at boot, because floating
// text survives a script reset; a running game restores it through
// the boot RQ -> SYNCR path.
// v0.3.5: dice fix. After POOFALL the die keys are NULL, so a
// DICEROLL that had to rez fresh dice dropped both DIE| commands on
// the floor (the keys only bind later, in object_rez) and the dice
// just snapped via FACE| at bind; one die did not visibly move at
// all when the stored object already showed the rolled face. A roll
// on fresh dice now queues the intent in gDiceRoll and fires DIE|
// from object_rez at bind, so every roll tumbles. FACE| stays for
// refresh binds.
// v0.3.4: compile fix, same rule as v0.3.3. The object_rez
// measurement lines used llList2Float(bb, 0).z: member access on a
// call result (illegal) AND a type error, since llList2Float returns
// a float. The bounding box list holds vectors; all seven lines now
// read llList2Vector(bb, 0) into a local first.
// v0.3.3: compile fix. LSL forbids component access on a call result
// (llGetScale().z is invalid syntax); dieSpot and calShow now read
// the vector into a local before using .z.
// v0.3.2: compile fix. renderAll's move path still used the old
// PEBBLE_DZ constant, which the v0.3.0 measured-geometry pass
// renamed to gPbDz, so the script could not compile.
// v0.3.1: relicensed to MPL-2.0 (was GPL-3.0) and retitled from the
// Luskwood Board instance name to the generic game name. No
// functional changes.

// v0.3.0: measured geometry. Every temp object is measured with
// llGetBoundingBox at bind time: pebble flush height, marker
// seating and the die's dice-spot z are computed from the real
// object instead of hand-measured constants, so swapped Die /
// Player Pebble / Marker objects seat correctly with no script
// edit (defaults keep the old look until a real object binds).
// New CALSHOW command: on calibration start the Board Data
// script asks for one of each item (test pebble tinted seat 0,
// a house-tinted marker, one die showing a face) rezzed where
// the real ones sit, so the owner can check size, tint and
// seating; RELOAD re-rezzes them on the fresh coords and the
// next game render (SYNCR/DICEROLL/RSTART/POOFALL) sweeps them.
// v0.2.1: audit pass. Co-located pebbles get DISTINCT occupancy
// offsets (the old nudge count gave every shared-space pebble the
// same offset, so they stacked), a dead player's pebble is poofed
// and purged from the refresh cache at the next SYNCR (it used to
// linger and re-rez forever), and loadCoords stops at an empty row
// instead of shifting every following space by one.
// Goes in the ROOT prim as a THIRD script next to "Board Code" (engine)
// and "Board Data" (tables). Suggested script name: "Board Renderer".
//
// WHY: the engine's 64 KB Mono budget was at the ceiling even after the
// tables moved to linkset data; its compiled game code alone collided.
// This script owns everything visual: the temp-rezzed dice, player
// pebbles and house/hotel markers, the coordinate math, the 45 s
// refresh cycle, the object bindings, and the floating status line
// (players, money, whose turn). The engine keeps every game
// decision.
//
// STATE-DRIVEN since v0.2.0: the engine persists its whole state to
// LINKSET DATA (keys "players", "houses", "dice") and the renderer
// reads those keys itself, so the engine no longer builds display
// commands at all (that code was pushing it past its 64 KB budget).
//
// COMMANDS from the engine (num 7401, pipe-separated):
//   SYNCR        re-read the players/houses/dice keys and re-render
//                everything: markers, pebble positions (with the
//                occupancy nudges computed here), dice faces
//   DICEROLL|d1|d2   tumble the dice to new values; dice rezzed by
//                the roll itself tumble at bind, FACE| is for
//                refresh binds
//   RSTART       game on: arm the refresh cycle
//   POOFALL      game over: remove everything, stop the cycle
//   RELOAD       re-read the coords linkset data (sent by the Board
//                Data script when its calibration capture completes)
//
// On its own boot the renderer asks the engine for a re-render (num 7402)
// so a resumed game rebuilds its display no matter which script reset
// first.
//
// The die / pebble / marker OBJECT scripts are unchanged: they still
// listen on the board's dialog channel (same object key, same formula)
// for DIE| FACE| MOVE| COLOR| POOF.
// ============================================================================

// ---------- tunables --------------------------------------------------------
integer TEMP_REFRESH_S = 45;   // temp prims die in ~60s; rebuild cycle
// two dice spots near the board center; x/y only (z is computed from
// the measured die so it always sits flush). Edit x/y to taste.
vector  DICE_OFF1 = <-0.025, 0.0, 0.0>;
vector  DICE_OFF2 = <0.025, 0.0, 0.0>;
// the single Marker object is tinted per assignment. Classic
// coloring: houses dark green, hotels dark red. If you meant the
// reverse, swap these two literals.
vector  HOUSE_COLOR = <0.05, 0.3, 0.1>;    // dark green
vector  HOTEL_COLOR = <0.45, 0.05, 0.05>;  // dark red
// seat colors for the glass pebbles (seat 0..3), edit to taste
list gSeatColors = [<1.0, 0.25, 0.25>, <0.25, 0.5, 1.0>,
                    <0.3, 0.9, 0.45>, <0.95, 0.8, 0.25>];

// ---------- runtime state ----------------------------------------------------
integer gDialogCh;          // same formula as the engine: same object key
list   gCoord;              // 40 root-relative space centers
key    gDieK1 = NULL_KEY; key gDieK2 = NULL_KEY;
integer gDiceRoll = FALSE;  // pending roll: fresh dice tumble at bind
integer gDie1 = -1; integer gDie2 = -1;   // last shown faces
list   gTokens;             // pebble key per seat, bound in object_rez
list   gPbSeat; list gPbSpace; list gPbNudge;   // display cache for refresh
string gMarkerCsv = "";     // last marker render, cached for refresh
list   gMarkerKeys;         // live house/hotel keys (POOF targets)
list   gRezQueue;           // bind tags in rez order
integer gTempStamp = 0;     // unix time of the last temp rebuild
integer gRunning = FALSE;   // a game is on: keep the refresh cycle
// measured geometry (llGetBoundingBox at bind time); the defaults are
// the old hand-measured values so nothing changes until a real object
// reports its actual bounding box
float gPbDz = -0.00012;   // pebble origin above the space surface
float gMkDz = 0.05;       // marker origin above the space surface
float gDieMinZ = -0.01;   // die bounding-box bottom (origin-centered die)
key gTestPb = NULL_KEY; key gTestMk = NULL_KEY; key gTestDie = NULL_KEY;

// ---------- helpers (defined before first use) -------------------------------
loadCoords() {
    gCoord = [];
    string s = llLinksetDataRead("coords");
    if (s == "") return;   // uncalibrated: tokens sit at the board center
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < 40; i++) {
        string r = llList2String(rows, i);
        if (r == "") { gCoord = []; return; }   // partial: none
        gCoord += (vector)r;
    }
}
// per-slot nudge so up to 4 tokens on one space do not overlap; this
// script computes the occupancy index from the players key itself
vector seatOffset(integer slot) {
    if (slot == 0) return ZERO_VECTOR;
    if (slot == 1) return <-0.06, 0.06, 0>;
    if (slot == 2) return <0.06, -0.06, 0>;
    return <-0.06, -0.06, 0>;
}
vector spacePos(integer space, integer nudge) {
    if (llGetListLength(gCoord) != 40) return llGetRootPosition();
    vector off = llList2Vector(gCoord, space) + seatOffset(nudge);
    return llGetRootPosition() + off * llGetRootRotation();
}
// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM rend " + tag + " " + (string)llGetFreeMemory());
}
sendO(key k, string m) {
    if (k != NULL_KEY) llRegionSayTo(k, gDialogCh, m);
}
poofAll() {
    integer i;
    for (i = 0; i < llGetListLength(gTokens); i++)
        sendO(llList2Key(gTokens, i), "POOF");
    sendO(gDieK1, "POOF"); sendO(gDieK2, "POOF");
    for (i = 0; i < llGetListLength(gMarkerKeys); i++)
        sendO(llList2Key(gMarkerKeys, i), "POOF");
    gTokens = []; gDieK1 = NULL_KEY; gDieK2 = NULL_KEY; gMarkerKeys = [];
    gDiceRoll = FALSE;
}
// sweep the calibration check items (separate from the game objects)
poofTests() {
    sendO(gTestPb, "POOF"); sendO(gTestMk, "POOF"); sendO(gTestDie, "POOF");
    gTestPb = NULL_KEY; gTestMk = NULL_KEY; gTestDie = NULL_KEY;
}
// a die spot: x/y from the tunable, z computed so the MEASURED die
// sits flush on the board top surface (root scale z / 2 minus the
// die bounding-box bottom)
vector dieSpot(float x) {
    vector rsc = llGetScale();
    float dz = rsc.z / 2 - gDieMinZ;
    return llGetRootPosition() + <x, 0.0, dz> * llGetRootRotation();
}
// calibration check: one of each temp item, rezzed where the real ones
// sit (board center while uncalibrated, on the art once coords exist).
// The owner sees size, tint and seating; the next game render sweeps
// the items (they also fade on the normal temp sweep)
calShow() {
    vector rp = llGetRootPosition();
    vector rs = llGetScale();
    float top = rp.z + rs.z / 2;
    if (llGetInventoryType("Player Pebble") == INVENTORY_OBJECT) {
        gRezQueue += ["testpb"];
        vector p = spacePos(0, 0);
        if (llGetListLength(gCoord) != 40) p.z = top;
        p.z += gPbDz;
        llRezObject("Player Pebble", p, ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
    if (llGetInventoryType("Marker") == INVENTORY_OBJECT) {
        gRezQueue += ["testmk"];
        vector m = spacePos(1, 0) + <-0.3, 0.25, 0>;
        if (llGetListLength(gCoord) != 40) m.z = top;
        m.z += gMkDz;
        llRezObject("Marker", m, ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
    if (llGetInventoryType("Die") == INVENTORY_OBJECT) {
        gRezQueue += ["testdie"];
        llRezObject("Die", dieSpot(DICE_OFF1.x), ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
}
// update the display cache for a seat (used by PEBBLE and MOVE)
cacheSeat(integer seat, integer space, integer nudge) {
    integer i;
    for (i = 0; i < llGetListLength(gPbSeat); i++) {
        if (llList2Integer(gPbSeat, i) == seat) {
            gPbSpace = llListReplaceList(gPbSpace, [space], i, i);
            gPbNudge = llListReplaceList(gPbNudge, [nudge], i, i);
            return;
        }
    }
    gPbSeat += [seat]; gPbSpace += [space]; gPbNudge += [nudge];
}
rezPebbleAt(integer seat, integer space, integer nudge) {
    if (llGetInventoryType("Player Pebble") != INVENTORY_OBJECT) return;
    while (llGetListLength(gTokens) <= seat) gTokens += [NULL_KEY];
    key old = llList2Key(gTokens, seat);
    if (old != NULL_KEY) sendO(old, "POOF");   // never duplicate a pebble
    gRezQueue += ["seat" + (string)seat];
    vector pos = spacePos(space, nudge);
    pos.z += gPbDz;              // measured at bind: - bounding-box min z
    llRezObject("Player Pebble", pos, ZERO_VECTOR,
                llGetRootRotation(), gDialogCh);
}
diceEnsure() {
    if (llGetInventoryType("Die") != INVENTORY_OBJECT) return;
    if (gDieK1 != NULL_KEY || gDieK2 != NULL_KEY) return; // already live
    gRezQueue += ["die1", "die2"];
    llRezObject("Die", dieSpot(DICE_OFF1.x), ZERO_VECTOR,
                llGetRootRotation(), gDialogCh);
    llRezObject("Die", dieSpot(DICE_OFF2.x), ZERO_VECTOR,
                llGetRootRotation(), gDialogCh);
}
renderMarkersFrom(string csv) {
    integer i;
    for (i = 0; i < llGetListLength(gMarkerKeys); i++)
        sendO(llList2Key(gMarkerKeys, i), "POOF");
    gMarkerKeys = [];
    gMarkerCsv = csv;
    if (llGetInventoryType("Marker") != INVENTORY_OBJECT) return;
    list h = llParseString2List(csv, [","], []);
    integer i2;
    for (i2 = 0; i2 + 1 < llGetListLength(h); i2 += 2) {
        integer space = llList2Integer(h, i2);
        integer n = llList2Integer(h, i2 + 1);
        integer k;
        for (k = 0; k < n; k++) {
            if (k == 4) gRezQueue += ["hotel"];
            else gRezQueue += ["house"];
            vector pos = spacePos(space, 0) +
                         <0.2*(k%4) - 0.3, 0.25, gMkDz>;
            llRezObject("Marker", pos, ZERO_VECTOR,
                        llGetRootRotation(), gDialogCh);
        }
    }
}
// the region sweeps temp prims ~60s after rez: rebuild everything from
// the display cache on a wallclock cycle
refreshAll() {
    poofAll();
    diceEnsure();   // object_rez restores the faces with FACE| on bind
    integer i;
    for (i = 0; i < llGetListLength(gPbSeat); i++)
        rezPebbleAt(llList2Integer(gPbSeat, i),
                    llList2Integer(gPbSpace, i),
                    llList2Integer(gPbNudge, i));
    if (gMarkerCsv != "") renderMarkersFrom(gMarkerCsv);
    gTempStamp = llGetUnixTime();
}
clearAll() {
    poofAll();
    poofTests();
    llSetText("", <1.0, 1.0, 1.0>, 0.0);   // game over: clear status
    gPbSeat = []; gPbSpace = []; gPbNudge = [];
    gMarkerCsv = "";
    gRunning = FALSE;
    llSetTimerEvent(0.0);
}

// the floating status line: every ALIVE player with their money, the
// current player marked "(turn)". Read from the same linkset keys the
// pebbles use, so one SYNCR refreshes both. An empty alive set clears
// the text. Player row fields: 0 key, 1 name, 2 cash, 3 space,
// 4 jail-left, 5 alive; "cur" is the current player's flat base index.
statusShow() {
    list rows = llParseString2List(llLinksetDataRead("players"),
                                   [";"], []);
    integer cur = (integer)llLinksetDataRead("cur");
    integer n = llGetListLength(rows);
    string s = "";
    integer i;
    for (i = 0; i < n; i++) {
        string row = llList2String(rows, i);
        if (row != "") {   // the trailing row separator arrives empty
            list r = llParseString2List(row, [","], []);
            if (llList2Integer(r, 5) == 1) {
                if (s != "") s += "\n";
                s += llList2String(r, 1) + " L$" +
                     (string)llList2Integer(r, 2);
                if (i * 6 == cur) s += " (turn)";
            }
        }
    }
    llSetText(s, <1.0, 1.0, 1.0>, 1.0);
}

// the full state-driven render: markers from the "houses" pairs, dice
// faces from the "dice" pair, one pebble per ALIVE player from the
// "players" rows (seat = row index; a dead player's pebble is poofed
// and dropped from the refresh cache here)
renderAll() {
    // markers only re-render when the houses key actually changed
    // (renderMarkersFrom caches the last csv in gMarkerCsv). The key
    // is pair format "space,count;..." so it is flattened to the
    // comma form the marker renderer takes
    string hcsv = llDumpList2String(
        llParseString2List(llLinksetDataRead("houses"), [";", ","], []),
        ",");
    if (hcsv != gMarkerCsv) renderMarkersFrom(hcsv);
    list dv = llParseString2List(llLinksetDataRead("dice"), [","], []);
    gDie1 = llList2Integer(dv, 0);
    gDie2 = llList2Integer(dv, 1);
    diceEnsure();   // no dice yet? rez them; FACE| shows on bind
    if (gDie1 >= 1) sendO(gDieK1, "FACE|" + (string)gDie1);
    if (gDie2 >= 1) sendO(gDieK2, "FACE|" + (string)gDie2);
    list rows = llParseString2List(llLinksetDataRead("players"), [";"], []);
    integer n = llGetListLength(rows);
    list sp = []; list alive = [];
    integer i;
    for (i = 0; i < n; i++) {
        string row = llList2String(rows, i);
        if (row != "") {   // the trailing row separator arrives empty
            list r = llParseString2List(row, [","], []);
            sp += [llList2Integer(r, 3)];
            alive += [llList2Integer(r, 5)];
        }
    }
    n = llGetListLength(sp);
    // dead seats: poof the pebble and drop the refresh-cache row
    for (i = 0; i < n; i++) {
        if (llList2Integer(alive, i) == 0) {
            key dtok = llList2Key(gTokens, i);
            if (dtok != NULL_KEY) {
                sendO(dtok, "POOF");
                gTokens = llListReplaceList(gTokens, [NULL_KEY], i, i);
            }
            integer c = llListFindList(gPbSeat, [i]);
            if (c >= 0) {
                gPbSeat = llDeleteSubList(gPbSeat, c, c);
                gPbSpace = llDeleteSubList(gPbSpace, c, c);
                gPbNudge = llDeleteSubList(gPbNudge, c, c);
            }
        }
    }
    for (i = 0; i < n; i++) {
        if (llList2Integer(alive, i) == 1) {
            integer space = llList2Integer(sp, i);
            integer nudge = 0; integer j;
            for (j = 0; j < i; j++)
                if (llList2Integer(sp, j) == space) nudge++;
            cacheSeat(i, space, nudge);
            while (llGetListLength(gTokens) <= i) gTokens += [NULL_KEY];
            key tok = llList2Key(gTokens, i);
            if (tok == NULL_KEY) rezPebbleAt(i, space, nudge);
            else {
                vector pos = spacePos(space, nudge);
                pos.z += gPbDz;
                sendO(tok, "MOVE|" + (string)pos);
            }
        }
    }
    statusShow();   // the status line refreshes with the pebbles
}

// ---------- command parser ---------------------------------------------------
handleCmd(string cmd) {
    list f = llParseString2List(cmd, ["|"], []);
    string verb = llList2String(f, 0);
    if (verb == "CALSHOW") { poofTests(); calShow(); return; }
    if (verb == "SYNCR") {
        poofTests();
        renderAll();
        memSay("sync");
        return;
    }
    if (verb == "DICEROLL") {
        poofTests();
        gDie1 = llList2Integer(f, 1);
        gDie2 = llList2Integer(f, 2);
        if (gDieK1 == NULL_KEY) {
            // fresh dice: the keys bind later in object_rez, so the
            // DIE| tumble is queued and fired from there
            gDiceRoll = TRUE;
            diceEnsure();
        } else {
            sendO(gDieK1, "DIE|" + (string)gDie1);
            sendO(gDieK2, "DIE|" + (string)gDie2);
        }
        memSay("roll");
        return;
    }
    if (verb == "RSTART") {
        poofTests();
        gRunning = TRUE;
        gTempStamp = llGetUnixTime();
        llSetTimerEvent(1.0);
        memSay("start");
        return;
    }
    if (verb == "POOFALL") { clearAll(); memSay("poof"); return; }
    if (verb == "RELOAD") {
        loadCoords();
        // calibration finished: re-rez the check items on the fresh
        // coords so the owner verifies the art alignment
        poofTests();
        calShow();
        return;
    }
}

default {
    state_entry() {
        // same channel formula as the engine: same object key
        integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
        gDialogCh = -(h % 1000000000) - 1;
        loadCoords();
        llSetText("", <1.0, 1.0, 1.0>, 0.0);   // wipe stale status text
        // ask the engine to re-send the render commands for a running
        // game; if none is running the engine stays silent
        llMessageLinked(LINK_THIS, 7402, "RQ", "");
        memSay("boot");
    }
    on_rez(integer p) { llResetScript(); }
    // bind freshly rezzed temp objects, in rez order (gRezQueue tags)
    object_rez(key id) {
        string tag = llList2String(gRezQueue, 0);
        gRezQueue = llDeleteSubList(gRezQueue, 0, 0);
        if (tag == "die1") {
            gDieK1 = id;
            // v0.3.0: measure the die so its spot z is real, not assumed
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gDieMinZ = bbMin.z;
            if (gDie1 >= 1) {
                // a pending roll tumbles fresh dice instead of snapping
                if (gDiceRoll) llRegionSayTo(id, gDialogCh,
                    "DIE|" + (string)gDie1);
                else llRegionSayTo(id, gDialogCh,
                    "FACE|" + (string)gDie1);
            }
        } else if (tag == "die2") {
            gDieK2 = id;
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gDieMinZ = bbMin.z;
            if (gDie2 >= 1) {
                if (gDiceRoll) llRegionSayTo(id, gDialogCh,
                    "DIE|" + (string)gDie2);
                else llRegionSayTo(id, gDialogCh,
                    "FACE|" + (string)gDie2);
            }
            gDiceRoll = FALSE;   // the fresh pair is fully bound
        } else if (llSubStringIndex(tag, "seat") == 0) {
            integer slot = (integer)llDeleteSubString(tag, 0, 3);
            while (llGetListLength(gTokens) <= slot) gTokens += [NULL_KEY];
            gTokens = llListReplaceList(gTokens, [id], slot, slot);
            // v0.3.0: measure the pebble's flush height from its real
            // bounding box; the next placement uses it
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gPbDz = -bbMin.z;
            if (slot < llGetListLength(gSeatColors))
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)llList2Vector(gSeatColors, slot));
        } else if (tag == "house" || tag == "hotel") {
            gMarkerKeys += [id];
            // v0.3.0: measure the marker's seating the same way
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gMkDz = -bbMin.z;
            if (tag == "house")
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)HOUSE_COLOR);
            else
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)HOTEL_COLOR);
        } else if (tag == "testpb") {
            // calibration check items: measured and tinted like the real
            // ones, but tracked separately so a game render sweeps them
            gTestPb = id;
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gPbDz = -bbMin.z;
            if (llGetListLength(gSeatColors) > 0)
                llRegionSayTo(id, gDialogCh,
                    "COLOR|" + (string)llList2Vector(gSeatColors, 0));
        } else if (tag == "testmk") {
            gTestMk = id;
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gMkDz = -bbMin.z;
            llRegionSayTo(id, gDialogCh, "COLOR|" + (string)HOUSE_COLOR);
        } else if (tag == "testdie") {
            gTestDie = id;
            list bb = llGetBoundingBox(id);
            vector bbMin = llList2Vector(bb, 0);
            if (llGetListLength(bb) == 2) gDieMinZ = bbMin.z;
            llRegionSayTo(id, gDialogCh, "FACE|6");
        }
    }
    link_message(integer sender, integer num, string str, key id) {
        if (num == 7401) handleCmd(str);
    }
    timer() {
        if (!gRunning) return;
        if (llGetUnixTime() - gTempStamp >= TEMP_REFRESH_S)
            refreshAll();
    }
}
