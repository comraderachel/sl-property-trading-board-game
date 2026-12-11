// ============================================================================
// LUSKWOOD BOARD - RENDERER SCRIPT  v0.2.1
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
// refresh cycle and the object bindings. The engine keeps every game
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
//   DICEROLL|d1|d2   tumble the bound dice to new values (animation)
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
float   PEBBLE_DZ     = -0.00012; // pebble flush height: board root z plus
                                  // 0.00488 sits the half-sphere flush on
                                  // the top surface (measured live: board
                                  // at 59.10484, flush pebble 59.10972)
// two dice spots near the board center (0.02 die on the 0.005 surface:
// center z 0.015). Edit x/y to taste if the board art needs them moved.
vector  DICE_OFF1 = <-0.025, 0.0, 0.015>;
vector  DICE_OFF2 = <0.025, 0.0, 0.015>;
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
integer gDie1 = -1; integer gDie2 = -1;   // last shown faces
list   gTokens;             // pebble key per seat, bound in object_rez
list   gPbSeat; list gPbSpace; list gPbNudge;   // display cache for refresh
string gMarkerCsv = "";     // last marker render, cached for refresh
list   gMarkerKeys;         // live house/hotel keys (POOF targets)
list   gRezQueue;           // bind tags in rez order
integer gTempStamp = 0;     // unix time of the last temp rebuild
integer gRunning = FALSE;   // a game is on: keep the refresh cycle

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
    if (slot == 1) return <-0.06, 0.06, 0>;
    if (slot == 2) return <0.06, -0.06, 0>;
    if (slot == 3) return <-0.06, -0.06, 0>;
    return <0.06, 0.06, 0>;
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
    pos.z += PEBBLE_DZ;
    llRezObject("Player Pebble", pos, ZERO_VECTOR,
                llGetRootRotation(), gDialogCh);
}
diceEnsure() {
    if (llGetInventoryType("Die") != INVENTORY_OBJECT) return;
    if (gDieK1 != NULL_KEY || gDieK2 != NULL_KEY) return; // already live
    gRezQueue += ["die1", "die2"];
    llRezObject("Die", llGetRootPosition() + DICE_OFF1 * llGetRootRotation(),
                ZERO_VECTOR, llGetRootRotation(), gDialogCh);
    llRezObject("Die", llGetRootPosition() + DICE_OFF2 * llGetRootRotation(),
                ZERO_VECTOR, llGetRootRotation(), gDialogCh);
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
            vector pos = spacePos(space, 0) + <0.2*(k%4) - 0.3, 0.25, 0.05>;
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
    gPbSeat = []; gPbSpace = []; gPbNudge = [];
    gMarkerCsv = "";
    gRunning = FALSE;
    llSetTimerEvent(0.0);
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
                pos.z += PEBBLE_DZ;
                sendO(tok, "MOVE|" + (string)pos);
            }
        }
    }
}

// ---------- command parser ---------------------------------------------------
handleCmd(string cmd) {
    list f = llParseString2List(cmd, ["|"], []);
    string verb = llList2String(f, 0);
    if (verb == "SYNCR") {
        renderAll();
        memSay("sync");
        return;
    }
    if (verb == "DICEROLL") {
        gDie1 = llList2Integer(f, 1);
        gDie2 = llList2Integer(f, 2);
        diceEnsure();   // no dice yet? rez them; FACE| shows on bind
        sendO(gDieK1, "DIE|" + (string)gDie1);
        sendO(gDieK2, "DIE|" + (string)gDie2);
        memSay("roll");
        return;
    }
    if (verb == "RSTART") {
        gRunning = TRUE;
        gTempStamp = llGetUnixTime();
        llSetTimerEvent(1.0);
        memSay("start");
        return;
    }
    if (verb == "POOFALL") { clearAll(); memSay("poof"); return; }
    if (verb == "RELOAD") { loadCoords(); return; }
}

default {
    state_entry() {
        // same channel formula as the engine: same object key
        integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
        gDialogCh = -(h % 1000000000) - 1;
        loadCoords();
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
    link_message(integer sender, integer num, string str, key id) {
        if (num == 7401) handleCmd(str);
    }
    timer() {
        if (!gRunning) return;
        if (llGetUnixTime() - gTempStamp >= TEMP_REFRESH_S)
            refreshAll();
    }
}
