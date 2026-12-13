// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - PEBBLE MOVER  v0.2.3
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.2.3: relicensed to MPL-2.0 (was GPL-3.0) and retitled from the
// Luskwood Board instance name to the generic game name. No
// functional changes.

// Goes inside the "Player Pebble" object in the board root inventory.
// The board temp-rezzes one pebble per player with its dialog channel as
// the rez param; the pebble then obeys only that board.
//
// Protocol with the board (all messages on the rez-param channel):
//   MOVE|<global position>: llSetPos to it (board adds the flush-height
//     z offset itself, so the position arrives ready to use).
//   COLOR|<vector>: tint the pebble to the player's seat color.
//   POOF: llDie. The board refreshes temp prims about once a minute
//     (the region sweeps temp objects after ~60 seconds) and removes
//     the old set first so nothing doubles up.
// The board's key is learned from the first speaker on the channel (the
// channel is derived from the board's key, and only the board rezzes
// pebbles with it).
//
// The pebble flags itself temp on rez (PRIM_TEMP_ON_REZ), so it never
// counts against the parcel prim limit.
//
// No `continue`, no forward references, no key-cast validation tricks.
// ============================================================================

key     gBoard = NULL_KEY;
integer gCh = 0;

// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM peb " + tag + " " + (string)llGetFreeMemory());
}
default {
    // NO llResetScript here: a reset wipes gCh, and code after llResetScript
    // never runs, so the rez param would be lost forever. Temp-rez objects
    // start with fresh memory anyway, so on_rez can initialize directly.
    on_rez(integer param) {
        if (param == 0) return;   // rezzed by hand, stay inert and quiet
        gCh = param;
        llSetPrimitiveParams([PRIM_TEMP_ON_REZ, TRUE]);
        llListen(gCh, "", NULL_KEY, "");
        memSay("rez");
    }
    listen(integer ch, string name, key id, string msg) {
        if (ch != gCh) return;
        // trust the first speaker as the board, then stay bound to it
        if (gBoard == NULL_KEY) gBoard = id;
        if (id != gBoard) return;
        if (llSubStringIndex(msg, "MOVE|") == 0) {
            vector pos = (vector)llDeleteSubString(msg, 0, 4);
            if (pos != ZERO_VECTOR) {
                llSetPos(pos);
                memSay("move");
            }
        } else if (llSubStringIndex(msg, "COLOR|") == 0) {
            llSetColor((vector)llDeleteSubString(msg, 0, 5), ALL_SIDES);
        } else if (msg == "POOF") llDie();
    }
}
