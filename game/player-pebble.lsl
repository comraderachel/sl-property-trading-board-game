// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - PEBBLE MOVER  v0.2.5
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// Goes in the "Player Pebble" object in the board root inventory; the
// board temp-rezzes one per player with its dialog channel as rez
// param. Protocol on that channel: MOVE|<global pos> (board adds the
// flush-height z), COLOR|<rgb>, POOF. The board key is learned from
// the first speaker on the channel. Temp on rez. No `continue`, no
// forward references.
// v0.2.5: commands accepted from any speaker on the channel (dialog
// button presses from avatars share it and could poison the old
// first-speaker gBoard check, dropping MOVE|). Full changelog: repo
// commit history and the project canvas.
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
        // accept from any speaker: the channel is the secret, and
        // avatar dialog presses share it (they once poisoned gBoard)
        if (gBoard == NULL_KEY && llGetAgentSize(id) == ZERO_VECTOR)
            gBoard = id;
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
