// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - TEMP MARKER  v0.3.4
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// Goes in the ONE "Marker" object (a TWO-PRIM linkset, so use the
// LINK_* forms: llSetLinkPrimitiveParamsFast(LINK_SET, ...) for the
// temp flag, llSetLinkColor(LINK_SET, ALL_SIDES) for the tint). One
// object is rezzed for every house AND hotel; the board tints it
// HOUSE_COLOR or HOTEL_COLOR right after rez. Protocol (rez param =
// channel): COLOR|<vector>, POOF. Whole linkset temp on rez.
// v0.3.4: commands accepted from any speaker on the channel (avatar
// dialog presses share it and could poison the old first-speaker
// gBoard check). v0.3.3: takes MOVE|<pos> for flush re-seat at bind.
// Full changelog: repo history + canvas.
// ============================================================================

key     gBoard = NULL_KEY;
integer gCh = 0;

default {
    // NO llResetScript: a reset wipes gCh and code after llResetScript
    // never runs; temp-rez objects start fresh anyway.
    on_rez(integer param) {
        if (param == 0) return;   // rezzed by hand, stay inert
        gCh = param;
        // LINK_SET: flag BOTH prims temp, not just the script's prim
        llSetLinkPrimitiveParamsFast(LINK_SET, [PRIM_TEMP_ON_REZ, TRUE]);
        llListen(gCh, "", NULL_KEY, "");
    }
    listen(integer ch, string name, key id, string msg) {
        if (ch != gCh) return;
        // accept from any speaker; learn the board from objects only
        if (gBoard == NULL_KEY && llGetAgentSize(id) == ZERO_VECTOR)
            gBoard = id;
        if (llSubStringIndex(msg, "COLOR|") == 0) {
            llSetLinkColor(LINK_SET,
                           (vector)llDeleteSubString(msg, 0, 5),
                           ALL_SIDES);
        } else if (llSubStringIndex(msg, "MOVE|") == 0) {
            vector p = (vector)llDeleteSubString(msg, 0, 4);
            if (p != ZERO_VECTOR) llSetPos(p);
        } else if (msg == "POOF") llDie();
    }
}
