// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - DIE  v0.4.3
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.4.3: KFM prim equivalency setup. The 14:14 field error
// "failed to play animation. Does your linkset exceed the complexity
// limit for keyframing?" means the die's saved physics shape did not
// meet KFM's requirements (Prim Equivalency, physics weight <= 64).
// Game-mode on_rez now applies the wiki-recommended setup: root prim
// to a convex hull, all child prims to no physics shape, which brings
// any die object under the limit with no manual object edit.
// v0.4.2: tumble keyframes are RELATIVE, not absolute. KFM reads
// each keyframe "relative to the previous transform of the object"
// (wiki), so v0.4.1's absolute positions made the simulator treat the
// die's whole region coordinate as a per-frame displacement: velocity
// "required to reach frame 0 is too large. Max value is 250" and the
// tumble died. The keyframes are now DELTAS that sum back to zero
// (hop out, wander, return home), the rotation deltas chain on the
// local frame with a computed final delta that lands exactly on the
// settle rotation, and every duration is a whole number of KFM
// frames (6/45 or 7/45 s; 6/45 is the practical minimum, the old
// 0.12 s steps were under it).
// v0.4.1: tumble fix. The keyframe list was built as [[pos, rot],
// dur, ...]: NESTED lists, which LSL forbids ("Lists may not contain
// lists" at the first DIE| in world, which aborted the handler so the
// die never animated AND never settled its face). The keyframes are
// now FLAT pos, rot, dur tuples, the form llSetKeyframedMotion takes.
// v0.4.0: the die mapper is built in. Rezzed BY THE BOARD (rez param =
// the dialog channel) the die serves the game exactly as before. Rezzed
// BY HAND (param 0) it enters face-mapping mode for the owner: touch the
// six pip faces in the order it asks, with /1 undo, /1 set N, /1 list,
// /1 test N, /1 dump, /1 reset, /1 help. A completed pass stores the
// axes in the OBJECT DESCRIPTION ("dax=012345", one digit per pip value),
// and the description survives take-to-inventory, so the game-mode boot
// reads it and uses the mapped axes with no script edit: swap in any
// die object, map it once, take it back into the board root inventory
// as "Die". The old setup/die-mapper.lsl tool is superseded by this.

// v0.3.0: realistic tumble. The DIE| roll now plays a keyframed motion
// (llSetKeyframedMotion): five frames over ~0.7 s that hop the die a few
// centimeters and twist it through random orientations into the
// face-up landing, instead of eight hard rotation snaps. showFace
// stops any running keyframe motion first so a refresh can never fight
// an animation, and the settle rotation is applied again after the motion
// as a fallback if keyframed motion cannot run. on_rez also forces the
// prim non-physical, since keyframed motion only runs on non-physical
// prims.
//
// v0.2.1: relicensed to MPL-2.0 (was GPL-3.0) and retitled from the
// Luskwood Board instance name to the generic game name. No
// functional changes.

// v0.2.0: clickable. Touching the die sends a roll request
// for the toucher to the board (the engine only rolls if the
// toucher's turn is active).
// Goes inside the "Die" object in the board root inventory. The board
// temp-rezzes two of them (same object, rezzed twice) when the game
// starts, with its dialog channel as the rez param.
//
// The die prim keeps its six pip textures on its six faces permanently;
// a value is shown by ROTATING the prim, never by swapping textures.
// Face axes: a completed mapping pass stores them in the object
// description and the game-mode boot reads them (see v0.4.0 above); the
// compiled default below is the 2026-12-10 dump (index 0 = value 1).
// A die settles with llRotBetween(axis, <0,0,1>).
//
// Protocol with the board (rez param = channel), game mode:
//   DIE|<value>: keyframed tumble, then settle that value face-up.
//   FACE|<value>: settle instantly (board refresh after the ~60s temp
//                 sweep; a tumble every cycle would look wrong).
//   POOF: llDie (board removes the old set before re-rezzing).
//   Touch: ROLLME|<toucher key> goes to the board on the rez-param
//     channel MINUS ONE (a separate relay channel; the board's data
//     script listens there and forwards it as EV|ROLL). The die only
//     sends it; the engine decides whether that player may roll.
//
// The die flags itself temp on rez (PRIM_TEMP_ON_REZ) in game mode.
// No `continue`, no forward references.
// ============================================================================

key     gBoard = NULL_KEY;
integer gCh = 0;
integer gMapper = FALSE;   // hand-rezzed: face-mapping mode, owner only

// the six canonical face axes, index 0..5: -x +x -y +y -z +z. The
// mapper snaps every touched face normal to one of these; the object
// description stores the INDEX, one digit per pip value
list AXDEF = [<-1.0, 0.0, 0.0>, <1.0, 0.0, 0.0>, <0.0, -1.0, 0.0>,
              <0.0, 1.0, 0.0>, <0.0, 0.0, -1.0>, <0.0, 0.0, 1.0>];

// value 1..6 -> local axis of that value's face. Compiled default =
// the 2026-12-10 dump; a completed mapper pass overrides it from the
// object description at boot
list gDieAxes = [<-1.0, 0.0, 0.0>, <0.0, -1.0, 0.0>, <0.0, 0.0, -1.0>,
                 <1.0, 0.0, 0.0>, <0.0, 0.0, 1.0>, <0.0, 1.0, 0.0>];

// mapper state (hand-rez mode only)
integer gFace = -1;       // last touched face
vector  gAxis;            // its intrinsic normal
list    gMap;             // strided: value, axis(vector), face
integer gNext = 1;        // next pip value to capture (0 = all done)

// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM die " + tag + " " + (string)llGetFreeMemory());
}
// read the face axes from the object description; returns [] when
// absent or malformed, and the caller keeps the compiled default
list axesFromDesc() {
    string d = llGetObjectDesc();
    if (llGetSubString(d, 0, 3) != "dax=") return [];
    if (llStringLength(d) != 10) return [];
    list r = [];
    integer i;
    for (i = 0; i < 6; i++) {
        integer n = (integer)llGetSubString(d, 4 + i, 4 + i);
        if (n < 0 || n > 5) return [];
        r += [llList2Vector(AXDEF, n)];
    }
    return r;
}
// a small random orientation, used by the tumble keyframes
rotation randRot() {
    return llEuler2Rot(<llFrand(TWO_PI), llFrand(TWO_PI),
                        llFrand(TWO_PI)>);
}
showFace(integer face) {
    if (face < 1 || face > 6) return;
    // stop any running keyframe motion so a refresh never fights an
    // animation in progress (harmless when nothing is running)
    llSetKeyframedMotion([], [KFM_COMMAND, KFM_CMD_STOP]);
    vector axis = llList2Vector(gDieAxes, face - 1);
    llSetRot(llRotBetween(axis, <0.0, 0.0, 1.0>));
}

// the roll animation: five keyframes over ~0.73 s. The die hops a few
// centimeters while twisting through random orientations and lands
// face-up back on its exact rezzed spot (the translation deltas sum
// to zero and the final rotation delta lands on the settle rotation;
// showFace after the sleep pins it exactly either way).
tumble(integer v) {
    // KFM keyframes are RELATIVE to the previous transform: the
    // translation entries are deltas that must sum back to zero for
    // the die to land where it started, and each rotation entry is a
    // local-frame delta chained onto the previous orientation
    vector home = llGetPos();
    rotation r0 = llGetRot();
    rotation settle = llRotBetween(llList2Vector(gDieAxes, v - 1),
                                    <0.0, 0.0, 1.0>);
    float hop = 0.05 + llFrand(0.04);
    // hop waypoints (region-absolute, used only to build the deltas)
    vector p1 = home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02,
                        hop * 0.6>;
    vector p2 = home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02,
                        hop>;
    vector p3 = home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02,
                        hop * 0.3>;
    vector p4 = home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02,
                        hop * 0.1>;
    // random tumble twists; the final delta is computed so the chain
    // r0*r1*r2*r3*r4*r5 ends exactly on the settle rotation
    rotation r1 = randRot();
    rotation r2 = randRot();
    rotation r3 = randRot();
    rotation r4 = randRot();
    rotation r5 = (ZERO_ROTATION / (r0 * r1 * r2 * r3 * r4)) * settle;
    // durations are whole KFM frames (multiples of 1/45 s) and never
    // below the 6/45 s practical minimum
    float t1 = 7.0 / 45.0;
    float t2 = 7.0 / 45.0;
    float t3 = 7.0 / 45.0;
    float t4 = 6.0 / 45.0;
    float t5 = 6.0 / 45.0;
    llSetKeyframedMotion([
        p1 - home, r1, t1,
        p2 - p1, r2, t2,
        p3 - p2, r3, t3,
        p4 - p3, r4, t4,
        home - p4, r5, t5],
        [KFM_MODE, KFM_FORWARD]);
    // keyframed motion runs on its own; hold still until it lands,
    // then pin the face exactly (also the fallback path if the motion
    // could not run at all)
    llSleep(0.85);
    showFace(v);
    memSay("roll");
}

// ---------- built-in face mapper (hand-rez mode) -----------------------------
// logic identical to the old setup/die-mapper.lsl tool: guided
// assignment of pip values to touched faces, saved as it goes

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
// a completed mapping is stored in the object description, which
// survives take-to-inventory: the board rezzes copies of the
// inventory object and the copies inherit the description, so every
// game die boots with the right axes and no script edit
writeDesc() {
    string enc = "dax=";
    integer v;
    for (v = 1; v <= 6; v++) {
        integer row = findMap(v);
        if (row < 0) return;   // incomplete: keep what is stored
        vector a = llList2Vector(gMap, row + 1);
        integer k;
        integer n = 0;
        for (k = 0; k < 6; k++) {
            if (llList2Vector(AXDEF, k) == a) n = k;
        }
        enc += (string)n;
    }
    llSetObjectDesc(enc);
    memSay("mapped");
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
    llOwnerSay("The axes are stored in this object's description. Take " +
               "the die into the board root inventory as \"Die\" and the " +
               "board dice use this mapping automatically.");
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
// saving, and announcing the next step (auto-store and dump at 6/6)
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
        writeDesc();
        llOwnerSay("All six faces captured and stored.");
        dumpMap();
    } else announceNext();
}

default {
    // game mode and mapper mode branch on the rez parameter
    on_rez(integer param) {
        if (param == 0) {
            // hand-rezzed: mapper mode for the owner. No temp flag: a
            // mapping session can outlast the ~60 s temp sweep
            gMapper = TRUE;
            gBoard = NULL_KEY;
            loadMap();
            gNext = nextValue();
            llListen(1, "", llGetOwner(), "");
            llOwnerSay("Die v0.4.0 mapper mode. Touch the six pip faces " +
                       "in the order asked. Say /1 help for commands.");
            announceNext();
            return;
        }
        gCh = param;
        // a mapped die carries its axes in the description: prefer
        // them over the compiled default
        list ax = axesFromDesc();
        if (llGetListLength(ax) == 6) gDieAxes = ax;
        llSetPrimitiveParams([PRIM_TEMP_ON_REZ, TRUE]);
        // keyframed motion only runs on non-physical prims; a die
        // object saved physical would fall and refuse to animate
        llSetStatus(STATUS_PHYSICS, FALSE);
        // keyframed motion also requires a Prim Equivalency linkset
        // with physics weight <= 64; the wiki-recommended setup is a
        // convex-hull root and physics-less children, so whatever the
        // Die object was saved as comes under the limit automatically
        llSetLinkPrimitiveParamsFast(LINK_ROOT, [
            PRIM_PHYSICS_SHAPE_TYPE, PRIM_PHYSICS_SHAPE_CONVEX,
            PRIM_LINK_TARGET, LINK_ALL_CHILDREN,
            PRIM_PHYSICS_SHAPE_TYPE, PRIM_PHYSICS_SHAPE_NONE]);
        llListen(gCh, "", NULL_KEY, "");
        memSay("rez");
    }
    listen(integer ch, string name, key id, string msg) {
        if (gMapper) {
            // owner command channel (listen id is the owner already)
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
            return;
        }
        if (ch != gCh) return;
        if (gBoard == NULL_KEY) gBoard = id;
        if (id != gBoard) return;
        if (llSubStringIndex(msg, "DIE|") == 0) {
            integer v = (integer)llDeleteSubString(msg, 0, 3);
            if (v < 1 || v > 6) return;
            tumble(v);
        } else if (llSubStringIndex(msg, "FACE|") == 0) {
            showFace((integer)llDeleteSubString(msg, 0, 4));
        } else if (msg == "POOF") llDie();
    }
    touch_start(integer n) {
        if (gMapper) {
            // mapper capture: the touched face's intrinsic normal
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
            return;
        }
        // game mode: click to roll. The request names the toucher, and
        // only the board's own rezzed dice know the relay channel
        if (gBoard == NULL_KEY) return;   // hand-rezzed copy stays inert
        llRegionSayTo(gBoard, gCh - 1,
                     "ROLLME|" + (string)llDetectedKey(0));
    }
}
