
// ============================================================================
// LUSKWOOD BOARD - TEMP MARKER  v0.3
// Goes inside the ONE "Marker" object in the board root inventory. The
// marker is a TWO-PRIM LINKSET, so every prim-wide operation must use
// the LINK_* form or it would only touch the root prim:
//   - the temp flag is set with llSetLinkPrimitiveParamsFast(LINK_SET),
//     because PRIM_TEMP_ON_REZ would otherwise leave the child prim
//     non-temp: it would count against the parcel prim limit and
//     survive the region's temp sweep as an orphan.
//   - the tint is set with llSetLinkColor(LINK_SET, ALL_SIDES),
//     because llSetColor would only tint the root prim.
//
// The same object is rezzed for every house AND every hotel; the board
// tints it HOUSE_COLOR (dark green) or HOTEL_COLOR (dark red) right
// after rez, so the object itself can stay neutral.
//
// Protocol (rez param = channel):
//   COLOR|<vector>: tint the whole linkset to the assigned kind.
//   POOF: llDie (llDie removes the whole object, both prims). Temp
//     prims are swept by the region after ~60 seconds, so the board
//     rebuilds markers from state about once a minute and POOFs the
//     old set first; POOF also sweeps them at game over.
//
// The marker flags the whole linkset temp on rez (PRIM_TEMP_ON_REZ),
// so builds never count against the parcel prim limit.
// No `continue`, no forward references.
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
        if (gBoard == NULL_KEY) gBoard = id;
        if (id != gBoard) return;
        if (llSubStringIndex(msg, "COLOR|") == 0) {
            llSetLinkColor(LINK_SET,
                           (vector)llDeleteSubString(msg, 0, 5),
                           ALL_SIDES);
        } else if (msg == "POOF") llDie();
    }
}
