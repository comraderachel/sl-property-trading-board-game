// ============================================================================
// LUSKWOOD BOARD - DIE  v0.1.2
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
//   DIE|<value>: tumble, then settle that value face-up.
//   FACE|<value>: settle instantly (board refresh after the ~60s temp
//                 sweep; a tumble every cycle would look wrong).
//   POOF: llDie (board removes the old set before re-rezzing).
//
// The die flags itself temp on rez (PRIM_TEMP_ON_REZ).
// No `continue`, no forward references.
// ============================================================================

key     gBoard = NULL_KEY;
integer gCh = 0;
integer gFrameMs = 80;   // tumble frame delay

// value 1..6 -> local axis of that value's face (2026-12-10 dump)
list gDieAxes = [<-1.0, 0.0, 0.0>, <0.0, -1.0, 0.0>, <0.0, 0.0, -1.0>,
                 <1.0, 0.0, 0.0>, <0.0, 0.0, 1.0>, <0.0, 1.0, 0.0>];

// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM die " + tag + " " + (string)llGetFreeMemory());
}
showFace(integer face) {
    if (face < 1 || face > 6) return;
    vector axis = llList2Vector(gDieAxes, face - 1);
    llSetRot(llRotBetween(axis, <0.0, 0.0, 1.0>));
}

default {
    // NO llResetScript: same reasoning as the pebble script.
    on_rez(integer param) {
        if (param == 0) return;   // rezzed by hand, stay inert and quiet
        gCh = param;
        llSetPrimitiveParams([PRIM_TEMP_ON_REZ, TRUE]);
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
            integer f = 0; integer frames = 8;
            for (f = 0; f < frames; f++) {
                llSetRot(llEuler2Rot(<llFrand(TWO_PI), llFrand(TWO_PI),
                                      llFrand(TWO_PI)>));
                llSleep(gFrameMs / 1000.0);
            }
            showFace(v);
            memSay("roll");
        } else if (llSubStringIndex(msg, "FACE|") == 0) {
            showFace((integer)llDeleteSubString(msg, 0, 4));
        } else if (msg == "POOF") llDie();
    }
}
