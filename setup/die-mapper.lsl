// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - DIE FACE MAPPER  v0.2.1
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.2.1: relicensed to MPL-2.0 (was GPL-3.0) and retitled from the
// Luskwood Board instance name to the generic game name. No
// functional changes.

// Drop this in ONE die prim (a cube textured with the six dice-face
// textures, one face per texture). It GUIDES you: it tells you which pip
// face to touch next, assigns that value to the face you touch, saves every
// assignment as it goes (survives reset), and prints the paste-ready dump
// automatically when all six are done.
//
// USAGE (guided)
//   1. Put the six dice textures on the die (one per face), any order.
//   2. It announces:  "NEXT: touch the face showing 1 pip(s)".
//   3. Touch that face. The value is assigned and saved, and it announces
//      the next one: 2, 3, 4, 5, 6.
//   4. Miss a face? /1 undo removes the last assignment and re-announces.
//   5. At 6/6 it dumps the DIE lines automatically. Paste them to the
//      script author.
//   6. /1 test N rotates the die so the N face points up (visual check).
//
// COMMANDS (owner, channel 1)
//   /1 undo    remove the last assignment     /1 next   re-announce the next
//   /1 set N   manual override: assign value N (1-6) to the last touched face
//   /1 list    current assignments           /1 test N rotate value N up
//   /1 dump    paste-ready engine table      /1 reset  clear all
//   /1 help    this list
//
// HOW THE MAPPING WORKS (for the author)
//   The touch position minus the prim center, divided by the prim rotation,
//   gives the touched face's normal in the die's own frame. That axis is
//   stored per pip value. To show value N, the engine computes:
//     L = llRotBetween(axisN, <0,0,1> / llGetRootRotation());
//     local rotation L, i.e. world rotation L * root rotation,
//   which turns the N face up no matter how the board is rotated later.
//   The axis is intrinsic to the die, so it survives linking unchanged.
//
// LSL constraints: no `continue`, helpers defined before first use, typed
// return on every value-returning function, no llGetSign (it does not
// exist), no string-to-key validation tricks.
// ============================================================================

integer CH = 1;
integer gFace = -1;       // last touched face
vector gAxis;             // its intrinsic normal
list   gMap;              // strided: value, axis(vector), face
integer gNext = 1;        // next pip value to capture (0 = all done)

integer findMap(integer val) {
    integer i;
    for (i = 0; i < llGetListLength(gMap); i += 3)
        if (llList2Integer(gMap, i) == val) return i;
    return -1;
}
// first unassigned value 1-6, or 0 when all six are captured
integer nextValue() {
    integer v;
    for (v = 1; v <= 6; v++)
        if (findMap(v) < 0) return v;
    return 0;
}
saveMap() {
    string s = "";
    integer i;
    for (i = 0; i < llGetListLength(gMap); i += 3) {
        if (i) s += ";";
        s += (string)llList2Integer(gMap, i) + "|" +
             (string)llList2Vector(gMap, i+1) + "|" +
             (string)llList2Integer(gMap, i+2);
    }
    llLinksetDataWrite("dmap", s);
}
// sign helper: LSL has llAbs (integer) and llFabs (float) but NO sign
// function (llGetSign does not exist - field-verified compile error)
integer sgn(float v) {
    if (v < 0.0) return -1;
    return 1;
}
loadMap() {
    gMap = [];
    string s = llLinksetDataRead("dmap");
    if (s == "") return;
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        string r = llList2String(rows, i);
        if (r != "") {
            list f = llParseString2List(r, ["|"], []);
            if (llGetListLength(f) == 3)
                gMap += [llList2Integer(f,0), (vector)llList2String(f,1),
                         llList2Integer(f,2)];
        }
    }
}
printMap() {
    if (llGetListLength(gMap) == 0) { llOwnerSay("No faces assigned yet."); return; }
    integer i;
    for (i = 0; i < llGetListLength(gMap); i += 3)
        llOwnerSay("Value " + (string)llList2Integer(gMap, i) +
                   " = prim face " + (string)llList2Integer(gMap, i+2) +
                   " (axis " + (string)llList2Vector(gMap, i+1) + ")");
}
string axisName(vector a) {
    if (a.x > 0) return "+X";
    if (a.x < 0) return "-X";
    if (a.y > 0) return "+Y";
    if (a.y < 0) return "-Y";
    if (a.z > 0) return "+Z (up)";
    return "-Z (down)";
}
dumpMap() {
    if (llGetListLength(gMap) != 18)
        llOwnerSay("WARNING: only " + (string)(llGetListLength(gMap)/3) +
                   "/6 values assigned. Finish before using this dump.");
    llOwnerSay("DIE DUMP BEGIN");
    integer v;
    for (v = 1; v <= 6; v++) {
        integer row = findMap(v);
        if (row >= 0) {
            vector axis = llList2Vector(gMap, row+1);
            rotation L = llRotBetween(axis, <0,0,1> / llGetRootRotation());
            llOwnerSay("DIE|" + (string)v + "|" + (string)axis +
                       "|" + (string)llList2Integer(gMap, row+2) +
                       "|L=" + (string)L);
        } else {
            llOwnerSay("DIE|" + (string)v + "|UNASSIGNED");
        }
    }
    llOwnerSay("DIE DUMP END rootrot=" + (string)llGetRootRotation());
    llOwnerSay("Paste these DIE lines to the script author. The engine " +
               "recomputes local rotations from the axes at roll time, " +
               "so this works however the board is later placed or linked.");
}
printHelp() {
    llOwnerSay("Guided: touch the face it asks for; it assigns and saves " +
               "each one. Commands: /1 undo, /1 next, /1 set N (manual " +
               "override after a touch), /1 list, /1 test N, /1 dump, " +
               "/1 reset, /1 help.");
}
announceNext() {
    if (gNext == 0) return;
    llOwnerSay("NEXT: touch the face showing " + (string)gNext +
               " pip(s). " + (string)(llGetListLength(gMap)/3) +
               "/6 assigned so far.");
}
// assign pip value val to the current gFace/gAxis, resolving conflicts,
// saving, and announcing the next step (auto-dump at 6/6)
assignValue(integer val) {
    integer row = findMap(val);
    if (row >= 0) {
        if (llList2Integer(gMap, row+2) == gFace &&
            llList2Vector(gMap, row+1) == gAxis) {
            llOwnerSay("Value " + (string)val + " already set to this face.");
            announceNext();
            return;
        }
        llOwnerSay("Value " + (string)val + " moved from face " +
                   (string)llList2Integer(gMap, row+2) + " to face " +
                   (string)gFace + ".");
        gMap = llListReplaceList(gMap, [gAxis, gFace], row+1, row+2);
    } else {
        // clear any other value already claimed by this face
        integer v;
        for (v = 1; v <= 6; v++) {
            integer r2 = findMap(v);
            if (r2 >= 0 && llList2Integer(gMap, r2+2) == gFace) {
                llOwnerSay("Face " + (string)gFace +
                           " previously held value " + (string)v +
                           "; it was cleared.");
                gMap = llDeleteSubList(gMap, r2, r2+2);
                v = 7;   // exit loop without break
            }
        }
        gMap += [val, gAxis, gFace];
    }
    saveMap();
    llOwnerSay("Value " + (string)val + " = face " + (string)gFace +
               " (axis " + (string)gAxis + "). " +
               (string)(llGetListLength(gMap)/3) + "/6 assigned.");
    gNext = nextValue();
    if (gNext == 0) {
        llOwnerSay("All six faces captured. Dump:");
        dumpMap();
    } else announceNext();
}

default {
    state_entry() {
        loadMap();
        gNext = nextValue();
        llListen(CH, "", llGetOwner(), "");
        llOwnerSay("Die Mapper v0.2.1 ready. " +
                   (string)(llGetListLength(gMap)/3) +
                   "/6 values assigned. Say /1 help.");
        announceNext();
    }
    on_rez(integer p) { llResetScript(); }
    touch_start(integer n) {
        integer i;
        for (i = 0; i < n; i++) {
            if (llDetectedKey(i) != llGetOwner()) return;
            vector tp = llDetectedTouchPos(i);
            if (tp == ZERO_VECTOR) {
                llOwnerSay("Touch position unavailable. Click action must be Touch.");
                return;
            }
            gFace = llDetectedTouchFace(i);
            // intrinsic normal: from prim center to touch point, unrotated
            vector d = (tp - llGetPos()) / llGetRot();
            float ax = llFabs(d.x);
            float ay = llFabs(d.y);
            float az = llFabs(d.z);
            // snap to the dominant axis (no continue: flag chain)
            if (ax >= ay && ax >= az)      gAxis = <sgn(d.x), 0, 0>;
            else if (ay >= ax && ay >= az) gAxis = <0, sgn(d.y), 0>;
            else                           gAxis = <0, 0, sgn(d.z)>;
            // quality check: dominant axis should dominate clearly
            float mag = ax + ay + az;
            float dom = llListStatistics(LIST_STAT_MAX, [ax, ay, az]);
            string warn = "";
            if (dom < 0.72 * mag) warn = "  (off-center touch; undo and touch the middle of the face again if this is wrong)";
            llOwnerSay("Face " + (string)gFace + " points " + axisName(gAxis) + warn);
            if (gNext == 0) {
                // all done: report what this face holds and how to verify
                integer assigned = -1;
                integer v;
                for (v = 1; v <= 6; v++) {
                    integer row = findMap(v);
                    if (row >= 0 && llList2Integer(gMap, row+2) == gFace)
                        assigned = v;
                }
                llOwnerSay("All 6 values assigned. This face = value " +
                           (string)assigned + ". Say /1 test " +
                           (string)assigned + " to watch it rotate up, " +
                           "/1 set N to fix this face, or /1 dump.");
                return;
            }
            assignValue(gNext);
        }
    }
    listen(integer ch, string name, key id, string msg) {
        if (msg == "help") { printHelp(); return; }
        if (msg == "list") { printMap(); return; }
        if (msg == "next") { announceNext(); return; }
        if (msg == "undo") {
            if (llGetListLength(gMap) == 0) { llOwnerSay("Nothing to undo."); return; }
            integer lastv = llList2Integer(gMap, llGetListLength(gMap)-3);
            gMap = llDeleteSubList(gMap, llGetListLength(gMap)-3, llGetListLength(gMap)-1);
            saveMap();
            gNext = nextValue();
            llOwnerSay("Removed value " + (string)lastv + ".");
            announceNext();
            return;
        }
        if (msg == "reset") {
            gMap = []; llLinksetDataWrite("dmap", ""); gNext = 1;
            llOwnerSay("Die map cleared.");
            announceNext();
            return;
        }
        if (llSubStringIndex(msg, "set ") == 0) {
            integer val = (integer)llDeleteSubString(msg, 0, 3);
            if (gFace < 0) { llOwnerSay("Touch a face first."); return; }
            if (val < 1 || val > 6) { llOwnerSay("Value must be 1-6."); return; }
            assignValue(val);
            return;
        }
        if (llSubStringIndex(msg, "test ") == 0) {
            integer val = (integer)llDeleteSubString(msg, 0, 4);
            integer row = findMap(val);
            if (row < 0) { llOwnerSay("Value " + (string)val + " not assigned yet."); return; }
            vector axis = llList2Vector(gMap, row+1);
            rotation L = llRotBetween(axis, <0,0,1> / llGetRootRotation());
            llSetLocalRot(L * llGetRootRotation());
            llOwnerSay("Rolled " + (string)val + " - the " +
                       (string)val + "-pip face should now point up. " +
                       "Say /1 test <1-6> again to try another.");
            return;
        }
        if (msg == "dump") { dumpMap(); return; }
        llOwnerSay("Unknown command. Say /1 help.");
    }
}
