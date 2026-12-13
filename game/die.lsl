// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - DIE  v0.3.0
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.3.0: realistic tumble. The DIE| roll now plays a keyframed motion
// (llSetKeyframedMotion): five frames over ~0.7 s that hop the die a few
// centimeters and twist it through random orientations into the face-up
// landing, instead of eight hard rotation snaps. showFace stops any
// running keyframe motion first so a refresh can never fight an
// animation, and the settle rotation is applied again after the motion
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
// Face axes captured 2026-12-10 with the die-mapper script (index 0 =
// value 1). A resize does not change face numbering, so the dump stays
// valid.
//
// The die is a standalone object here (not a board child prim), so the
// world rotation that turns a face up is simply
//     llRotBetween(axis, <0,0,1>)
// with no root-rotation compensation.
//
// Protocol with the board (rez param = channel):
//   DIE|<value>: keyframed tumble, then settle that value face-up.
//   FACE|<value>: settle instantly (board refresh after the ~60s temp
//                 sweep; a tumble every cycle would look wrong).
//   POOF: llDie (board removes the old set before re-rezzing).
//   Touch: ROLLME|<toucher key> goes to the board on the rez-param
//     channel MINUS ONE (a separate relay channel; the board's data
//     script listens there and forwards it as EV|ROLL). The die only
//     sends it; the engine decides whether that player may roll.
//
// The die flags itself temp on rez (PRIM_TEMP_ON_REZ).
// No `continue`, no forward references.
// ============================================================================

key     gBoard = NULL_KEY;
integer gCh = 0;

// value 1..6 -> local axis of that value's face (2026-12-10 dump)
list gDieAxes = [<-1.0, 0.0, 0.0>, <0.0, -1.0, 0.0>, <0.0, 0.0, -1.0>,
                 <1.0, 0.0, 0.0>, <0.0, 0.0, 1.0>, <0.0, 1.0, 0.0>];

// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM die " + tag + " " + (string)llGetFreeMemory());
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

// the roll animation: five keyframes over ~0.7 s. The die hops a few
// centimeters while twisting through random orientations and lands
// face-up. Keyframe positions are region-absolute, so the hop always
// returns to the exact rezzed spot; the last keyframe is the settle
// rotation, which is why no separate end pose is needed.
tumble(integer v) {
    vector home = llGetPos();
    rotation settle = llRotBetween(llList2Vector(gDieAxes, v - 1),
                                    <0.0, 0.0, 1.0>);
    float hop = 0.05 + llFrand(0.04);
    llSetKeyframedMotion([
        [home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02, hop * 0.6>,
         randRot()], 0.14,
        [home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02, hop>,
         randRot()], 0.16,
        [home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02, hop * 0.3>,
         randRot()], 0.15,
        [home + <llFrand(0.04) - 0.02, llFrand(0.04) - 0.02, hop * 0.1>,
         randRot()], 0.13,
        [home, settle], 0.12],
        [KFM_MODE, KFM_FORWARD]);
    // keyframed motion runs on its own; hold still until it lands,
    // then pin the face exactly (also the fallback path if the motion
    // could not run at all)
    llSleep(0.75);
    showFace(v);
    memSay("roll");
}

default {
    // NO llResetScript: same reasoning as the pebble script.
    on_rez(integer param) {
        if (param == 0) return;   // rezzed by hand, stay inert and quiet
        gCh = param;
        llSetPrimitiveParams([PRIM_TEMP_ON_REZ, TRUE]);
        // keyframed motion only runs on non-physical prims; a die
        // object saved physical would fall and refuse to animate
        llSetStatus(STATUS_PHYSICS, FALSE);
        llListen(gCh, "", NULL_KEY, "");
        memSay("rez");
    }
    listen(integer ch, string name, key id, string msg) {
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
    // click to roll: the request names the toucher, and only the
    // board's own rezzed dice know the relay channel
    touch_start(integer n) {
        if (gBoard == NULL_KEY) return;   // hand-rezzed copy stays inert
        llRegionSayTo(gBoard, gCh - 1,
                     "ROLLME|" + (string)llDetectedKey(0));
    }
}
