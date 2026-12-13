// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - PROBE  v0.2.4
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// Drop in the board prim (0.6 x 0.6 x 0.01). Captures the click
// position of all 40 spaces into linkset data: touch Start, then
// touch each announced space center in order; Undo re-announces the
// last; at 40/40 it dumps the CAL lines (or menu: Dump/Review/Restart).
// Each announcement carries the expected deed name for that space.
// Channel 1 commands: /1 start cont stop undo dump review status
// reset help names.
// v0.2.4: header notes summarized, no functional changes. Full
// changelog: repo commit history and the project canvas.
// ============================================================================

integer CH      = 1;
integer gActive = FALSE;
integer gIdx    = 0;      // next space index to capture
list   gPts;              // root-relative offsets, in capture order
integer gMenuCh = -1;
integer gMenuListen = -1;

// Expected space names in movement order from GO. Author's best guess from
// the board art; "??" = could not be read from the art, verify by eye.
// A list literal, NOT string concatenation: LSL forbids operators (including
// +) in global variable initializers. Only plain literals are allowed there.
list gNames = [
    "GO",                                              // 0
    "Dance Drink or Die",                              // 1
    "Community Chest",                                 // 2
    "Morris Sandbox",                                  // 3
    "Pay Resident (tax)",                              // 4
    "?? station",                                      // 5
    "?? light blue property",                          // 6
    "Chance",                                          // 7
    "?? light blue property",                          // 8
    "?? light blue property",                          // 9
    "Just Visiting",                                   // 10
    "Perry Arcade (pink)",                             // 11
    "Clara Public Cabins (pink)",                      // 12
    "Forgotten Shack (pink)",                          // 13
    "Electrical Field Stabilizer (utility)",           // 14
    "?? station",                                      // 15
    "Amphitheatre (orange)",                           // 16
    "Community Chest",                                 // 17
    "Luskwood General Store (orange)",                 // 18
    "??",                                              // 19
    "Free Camping",                                    // 20
    "Trotsdale Square (red)",                          // 21
    "Chance",                                          // 22
    "Olive Cabin (red)",                               // 23
    "H-Bomb Lounge (red)",                             // 24
    "Airport Lines (station)",                         // 25
    "Tehama Sands (green)",                            // 26
    "??",                                              // 27
    "Community Chest",                                 // 28
    "Tehama Estates (green)",                          // 29
    "Go To Cornfield",                                 // 30
    "??",                                              // 31
    "??",                                              // 32
    "??",                                              // 33
    "??",                                              // 34
    "Aerodrome (station)",                             // 35
    "Chance",                                          // 36
    "The Old Lab (350)",                               // 37
    "Pay Resident (tax)",                              // 38
    "Tree Platform (400)"                               // 39
];

string nameAt(integer idx) {
    if (idx >= 0 && idx < 40) return llList2String(gNames, idx);
    return "?";
}
savePts() {
    string s = "";
    integer i;
    for (i = 0; i < llGetListLength(gPts); i++) {
        if (i) s += ";";
        s += (string)llList2Vector(gPts, i);
    }
    llLinksetDataWrite("calpts", s);
}
loadPts() {
    gPts = [];
    string s = llLinksetDataRead("calpts");
    if (s == "") return;
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        string r = llList2String(rows, i);
        if (r != "") gPts += (vector)r;
    }
    gIdx = llGetListLength(gPts);
}
statusBoard() {
    vector scale = llGetScale();
    llOwnerSay("Board: size=" + (string)llGetScale() +
               " pos=" + (string)llGetPos() +
               " rot=" + (string)llGetRot());
    llOwnerSay("Top surface is about " + (string)(scale.z / 2.0) +
               " above the prim center in local Z.");
}
printHelp() {
    llOwnerSay("Touch the board for the menu, or use channel 1: " +
               "start cont stop undo dump review status reset names help.");
}
printNames() {
    integer i;
    for (i = 0; i < 40; i++)
        llOwnerSay("SPACE " + (string)i + ": " + nameAt(i));
}
// announce the next space to touch
promptNext() {
    if (gIdx >= 40) return;
    llOwnerSay("NEXT: touch the center of SPACE " + (string)gIdx +
               "/40. Expected there: " + nameAt(gIdx) +
               "   (if the art shows a different name, note the space number)");
}
review() {
    if (gIdx == 0) { llOwnerSay("Nothing captured yet."); return; }
    integer i;
    for (i = 0; i < gIdx; i++)
        llOwnerSay("SPACE " + (string)i + ": " + nameAt(i) +
                   " -> " + (string)llList2Vector(gPts, i));
}
dumpPts() {
    if (gIdx == 0) { llOwnerSay("No points captured yet."); return; }
    llOwnerSay("DUMP BEGIN spaces=" + (string)gIdx);
    integer i = 0;
    while (i < gIdx) {
        integer j = i;
        string line = "CAL";
        while (j < gIdx && j < i + 5) {
            line += " " + (string)llList2Vector(gPts, j) + ";";
            j++;
        }
        llOwnerSay(line);
        i += 5;
    }
    llOwnerSay("DUMP END root=" + (string)llGetPos() +
               " rot=" + (string)llGetRot() + " size=" + (string)llGetScale());
    llOwnerSay("Paste the CAL lines (and any name mismatches) to the author.");
}
showMenu(string title) {
    llDialog(llGetOwner(), title + "  [" + (string)gIdx + "/40 captured]",
             ["Start", "Cont", "Undo", "Dump", "Review", "Reset", "Help"], gMenuCh);
}
doStart() {
    gPts = []; gIdx = 0; gActive = TRUE;
    llLinksetDataWrite("calpts", "");
    statusBoard();
    llOwnerSay("Capture started. Follow the NEXT prompts.");
    promptNext();
}
doCont() {
    if (gIdx >= 40) { llOwnerSay("All 40 already captured."); return; }
    gActive = TRUE;
    llOwnerSay("Resuming.");
    promptNext();
}
doUndo() {
    if (gIdx > 0) {
        gPts = llDeleteSubList(gPts, gIdx - 1, gIdx - 1);
        gIdx--;
        savePts();
        llOwnerSay("Removed last point.");
        promptNext();
    } else llOwnerSay("Nothing to undo.");
}
doReset() {
    gPts = []; gIdx = 0; gActive = FALSE;
    llLinksetDataWrite("calpts", "");
    llOwnerSay("All points cleared.");
}

default {
    state_entry() {
        if (llGetListLength(gNames) != 40)
            llOwnerSay("EXPECTED LIST ERROR: got " +
                       (string)llGetListLength(gNames) + " names, need 40.");
        loadPts();
        gMenuCh = -((integer)llFrand(1000000.0)) - 1;
        llListen(CH, "", llGetOwner(), "");
        gMenuListen = llListen(gMenuCh, "", llGetOwner(), "");
        llOwnerSay("Board Probe v0.2.4 ready. " + (string)gIdx +
                   "/40 points stored. Touch the board for the menu.");
    }
    on_rez(integer p) { llResetScript(); }
    touch_start(integer n) {
        integer i;
        for (i = 0; i < n; i++) {
            if (llDetectedKey(i) != llGetOwner()) return;
            if (!gActive) {
                showMenu("Board Probe");
                return;
            }
            vector tp = llDetectedTouchPos(i);
            if (tp == ZERO_VECTOR) {
                llOwnerSay("Touch position unavailable. The click action must " +
                           "be Touch, not Sit or Buy.");
                return;
            }
            integer face = llDetectedTouchFace(i);
            vector off = (tp - llGetRootPosition()) / llGetRootRotation();
            llOwnerSay("SPACE " + (string)gIdx + "/40 recorded: " + nameAt(gIdx) +
                       "  face=" + (string)face + "  off=<" + (string)off + ">");
            gPts += [off];
            gIdx++;
            savePts();
            if (gIdx >= 40) {
                gActive = FALSE;
                llOwnerSay("All 40 points captured.");
                dumpPts();
                review();
                showMenu("Capture complete");
            } else {
                promptNext();
            }
        }
    }
    listen(integer ch, string name, key id, string msg) {
        if (ch == gMenuCh) {
            // menu buttons share the same actions as typed commands
            if (msg == "Start")  { doStart(); return; }
            if (msg == "Cont")   { doCont(); return; }
            if (msg == "Undo")   { doUndo(); return; }
            if (msg == "Dump")   { dumpPts(); showMenu("Board Probe"); return; }
            if (msg == "Review") { review(); showMenu("Board Probe"); return; }
            if (msg == "Reset")  { doReset(); showMenu("Board Probe"); return; }
            if (msg == "Help")   { printHelp(); showMenu("Board Probe"); return; }
            return;
        }
        if (msg == "help")    { printHelp(); return; }
        if (msg == "start")   { doStart(); return; }
        if (msg == "cont")    { doCont(); return; }
        if (msg == "stop")    { gActive = FALSE; llOwnerSay("Capture paused."); return; }
        if (msg == "undo")    { doUndo(); return; }
        if (msg == "dump")    { dumpPts(); return; }
        if (msg == "review")  { review(); return; }
        if (msg == "names")   { printNames(); return; }
        if (msg == "status")  { statusBoard(); return; }
        if (msg == "reset")   { doReset(); return; }
        llOwnerSay("Unknown command. Say /1 help.");
    }
}
