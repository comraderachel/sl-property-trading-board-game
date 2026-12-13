// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - RENDERER SCRIPT  v0.4.3
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// Root-prim script "Board Renderer": owns everything visual - temp-
// rezzed dice, pebbles, house/hotel markers, coords math, the 45 s
// refresh cycle, object bindings and the floating status line
// (llSetText above the board, one player per line, current player
// marked "(turn)"). Reads the players/houses/dice/cur linkset keys
// itself; temp objects are measured with llGetBoundingBox at bind.
// Engine commands on num 7401: SYNCR, DICEROLL|d1|d2, RSTART, POOFALL,
// RELOAD, CALSHOW. Boot asks the engine on num 7402 (RQ) for a
// re-render. The Die/Pebble/Marker objects take DIE| FACE| MOVE|
// COLOR| POOF on the board dialog channel.
// v0.4.3: the Owner Bar object is found by a tolerant name match (any
// inventory object containing "ownerbar", ignoring case and spaces),
// so a renamed copy still rezzes. v0.4.2: owner bars - one temp
// "Owner Bar" object per owned space,
// rezzed under the price (BAR_OFF) and tinted with the owner's seat
// color, rendered state-driven from the "own" linkset key. v0.4.1:
// renderAll re-sends the seat COLOR| with every MOVE| (bind-time
// COLOR| raced the pebble's listen). v0.4.0: per-die ensure, flush
// re-seat via MOVE| at bind. Full changelog: repo history + canvas.
// ============================================================================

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
// owner bar: offset from the space center, under the price (edit to
// match the art); z is computed from the measured bar like the others
vector  BAR_OFF = <0.0, -0.055, 0.0>;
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
string gBarCsv = "";        // last owner-bar render, cached for refresh
list   gBarKeys;            // live owner-bar keys (POOF targets)
list   gRezQueue;           // bind tags in rez order
list   gRezPos;             // base rez pos (pre-flush-z) per queued tag
integer gTempStamp = 0;     // unix time of the last temp rebuild
integer gRunning = FALSE;   // a game is on: keep the refresh cycle
// measured geometry (llGetBoundingBox at bind time); the defaults are
// the old hand-measured values so nothing changes until a real object
// reports its actual bounding box
float gPbDz = -0.00012;   // pebble origin above the space surface
float gMkDz = 0.05;       // marker origin above the space surface
float gBarDz = 0.01;      // owner-bar origin above the space surface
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
    for (i = 0; i < llGetListLength(gBarKeys); i++)
        sendO(llList2Key(gBarKeys, i), "POOF");
    gTokens = []; gDieK1 = NULL_KEY; gDieK2 = NULL_KEY; gMarkerKeys = [];
    gBarKeys = [];
    gDiceRoll = FALSE;
    gRezQueue = []; gRezPos = [];
}
// sweep the calibration check items (separate from the game objects)
poofTests() {
    sendO(gTestPb, "POOF"); sendO(gTestMk, "POOF"); sendO(gTestDie, "POOF");
    gTestPb = NULL_KEY; gTestMk = NULL_KEY; gTestDie = NULL_KEY;
}
// a die spot: x/y from the tunable, z computed so the MEASURED die
// sits flush on the board top surface (root scale z / 2 minus the
// die bounding-box bottom, which is local to the die root prim)
vector dieBase(float x) {
    vector rsc = llGetScale();
    return llGetRootPosition() +
           <x, 0.0, rsc.z / 2> * llGetRootRotation();
}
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
        gRezPos += [p];
        p.z += gPbDz;
        llRezObject("Player Pebble", p, ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
    if (llGetInventoryType("Marker") == INVENTORY_OBJECT) {
        gRezQueue += ["testmk"];
        vector m = spacePos(1, 0) + <-0.3, 0.25, 0>;
        if (llGetListLength(gCoord) != 40) m.z = top;
        gRezPos += [m];
        m.z += gMkDz;
        llRezObject("Marker", m, ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
    if (llGetInventoryType("Die") == INVENTORY_OBJECT) {
        gRezQueue += ["testdie"];
        gRezPos += [dieBase(DICE_OFF1.x)];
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
    gRezPos += [pos];
    pos.z += gPbDz;              // measured at bind: - bounding-box min z
    llRezObject("Player Pebble", pos, ZERO_VECTOR,
                llGetRootRotation(), gDialogCh);
}
// rez whichever dice are missing; one dead die must not silence the
// other (v0.4.0: was "both or neither")
diceEnsure() {
    if (llGetInventoryType("Die") != INVENTORY_OBJECT) return;
    if (gDieK1 == NULL_KEY) {
        gRezQueue += ["die1"];
        gRezPos += [dieBase(DICE_OFF1.x)];
        llRezObject("Die", dieSpot(DICE_OFF1.x), ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
    if (gDieK2 == NULL_KEY) {
        gRezQueue += ["die2"];
        gRezPos += [dieBase(DICE_OFF2.x)];
        llRezObject("Die", dieSpot(DICE_OFF2.x), ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
    }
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
            vector pos = spacePos(space, 0) + <0.2*(k%4) - 0.3, 0.25, 0>;
            gRezPos += [pos];
            pos.z += gMkDz;
            llRezObject("Marker", pos, ZERO_VECTOR,
                        llGetRootRotation(), gDialogCh);
        }
    }
}
// find the owner-bar object by a tolerant name match: any inventory
// object whose name contains "ownerbar" ignoring case and spaces
string ownerBarName() {
    integer n = llGetInventoryNumber(INVENTORY_OBJECT);
    integer i;
    for (i = 0; i < n; i++) {
        string nm = llGetInventoryName(INVENTORY_OBJECT, i);
        string flat = llReplaceSubString(llToLower(nm), " ", "", 0, -1);
        if (llSubStringIndex(flat, "ownerbar") >= 0)
            return nm;
    }
    return "";
}
// owner bars: one per owned space from the "own" pair key
// (space,flatRow); the bar is tinted with the owner's seat color
renderBarsFrom(string csv) {
    integer i;
    for (i = 0; i < llGetListLength(gBarKeys); i++)
        sendO(llList2Key(gBarKeys, i), "POOF");
    gBarKeys = [];
    gBarCsv = csv;
    string bar = ownerBarName();
    if (bar == "") return;
    list h = llParseString2List(csv, [","], []);
    integer i2;
    for (i2 = 0; i2 + 1 < llGetListLength(h); i2 += 2) {
        integer space = llList2Integer(h, i2);
        integer row = llList2Integer(h, i2 + 1);
        gRezQueue += ["bar|" + (string)row];
        vector pos = spacePos(space, 0) + BAR_OFF;
        gRezPos += [pos];
        pos.z += gBarDz;
        llRezObject(bar, pos, ZERO_VECTOR,
                    llGetRootRotation(), gDialogCh);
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
    if (gBarCsv != "") renderBarsFrom(gBarCsv);
    gTempStamp = llGetUnixTime();
}
clearAll() {
    poofAll();
    poofTests();
    llSetText("", <1.0, 1.0, 1.0>, 0.0);   // game over: clear status
    gPbSeat = []; gPbSpace = []; gPbNudge = [];
    gMarkerCsv = ""; gBarCsv = "";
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
    string ocsv = llDumpList2String(
        llParseString2List(llLinksetDataRead("own"), [";", ","], []),
        ",");
    if (ocsv != gBarCsv) renderBarsFrom(ocsv);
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
                // re-assert the tint every render: the bind-time
                // COLOR| can be lost to the on_rez/object_rez race
                if (i < llGetListLength(gSeatColors))
                    sendO(tok, "COLOR|" +
                        (string)llList2Vector(gSeatColors, i));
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
        diceEnsure();
        if (gDieK1 != NULL_KEY && gDieK2 != NULL_KEY) {
            sendO(gDieK1, "DIE|" + (string)gDie1);
            sendO(gDieK2, "DIE|" + (string)gDie2);
            gDiceRoll = FALSE;
        } else gDiceRoll = TRUE;   // late-bound dice tumble at bind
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
    // bind freshly rezzed temp objects, in rez order (gRezQueue tags).
    // v0.4.0: every bind measures the object's LOCAL bounding-box bottom
    // (llGetBoundingBox is relative to the object root prim) and re-seats
    // it flush with a MOVE|, so even the first placement sits right
    object_rez(key id) {
        string tag = llList2String(gRezQueue, 0);
        gRezQueue = llDeleteSubList(gRezQueue, 0, 0);
        vector rp = ZERO_VECTOR;
        if (llGetListLength(gRezPos) > 0) {
            rp = llList2Vector(gRezPos, 0);
            gRezPos = llDeleteSubList(gRezPos, 0, 0);
        }
        if (tag == "die1" || tag == "die2" || tag == "testdie") {
            float dx = DICE_OFF1.x;
            if (tag == "die2") dx = DICE_OFF2.x;
            if (tag == "die1") gDieK1 = id;
            else if (tag == "die2") gDieK2 = id;
            else gTestDie = id;
            list bb = llGetBoundingBox(id);
            if (llGetListLength(bb) == 2) {
                vector bbMin = llList2Vector(bb, 0);
                gDieMinZ = bbMin.z;
            }
            // re-seat flush with the freshly measured bounding box
            sendO(id, "MOVE|" + (string)dieSpot(dx));
            if (tag == "testdie") { sendO(id, "FACE|6"); return; }
            integer v = gDie1;
            if (tag == "die2") v = gDie2;
            if (v >= 1) {
                // a pending roll tumbles fresh dice instead of snapping
                if (gDiceRoll) sendO(id, "DIE|" + (string)v);
                else sendO(id, "FACE|" + (string)v);
            }
            if (tag == "die2" && gDieK1 != NULL_KEY)
                gDiceRoll = FALSE;   // the fresh pair is fully bound
        } else if (llSubStringIndex(tag, "seat") == 0 || tag == "testpb") {
            integer slot = 0;
            if (tag == "testpb") { gTestPb = id; slot = 0; }
            else {
                slot = (integer)llDeleteSubString(tag, 0, 3);
                while (llGetListLength(gTokens) <= slot)
                    gTokens += [NULL_KEY];
                gTokens = llListReplaceList(gTokens, [id], slot, slot);
            }
            list bb = llGetBoundingBox(id);
            if (llGetListLength(bb) == 2) {
                vector bbMin = llList2Vector(bb, 0);
                gPbDz = -bbMin.z;
            }
            // re-seat flush with the measured pebble
            vector np = rp;
            np.z += gPbDz;
            sendO(id, "MOVE|" + (string)np);
            if (slot < llGetListLength(gSeatColors))
                sendO(id, "COLOR|" + (string)llList2Vector(gSeatColors, slot));
        } else if (llSubStringIndex(tag, "bar|") == 0) {
            // owner bar: measure flush height, re-seat, tint seat color
            integer brow = (integer)llDeleteSubString(tag, 0, 3);
            gBarKeys += [id];
            list bb = llGetBoundingBox(id);
            if (llGetListLength(bb) == 2) {
                vector bbMin = llList2Vector(bb, 0);
                gBarDz = -bbMin.z;
            }
            vector np = rp;
            np.z += gBarDz;
            sendO(id, "MOVE|" + (string)np);
            integer seat = brow / 6;
            if (seat < llGetListLength(gSeatColors))
                sendO(id, "COLOR|" +
                    (string)llList2Vector(gSeatColors, seat));
        } else if (tag == "house" || tag == "hotel" || tag == "testmk") {
            if (tag == "testmk") gTestMk = id;
            else gMarkerKeys += [id];
            list bb = llGetBoundingBox(id);
            if (llGetListLength(bb) == 2) {
                vector bbMin = llList2Vector(bb, 0);
                gMkDz = -bbMin.z;
            }
            vector np = rp;
            np.z += gMkDz;
            sendO(id, "MOVE|" + (string)np);
            if (tag == "hotel") sendO(id, "COLOR|" + (string)HOTEL_COLOR);
            else sendO(id, "COLOR|" + (string)HOUSE_COLOR);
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
