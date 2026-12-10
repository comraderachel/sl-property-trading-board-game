// ============================================================================
// LUSKWOOD BOARD - UI SCRIPT  v0.1
// Goes in the ROOT prim as a FOURTH script next to "Board Code" (engine),
// "Board Data" (tables) and "Board Renderer" (display). Suggested script
// name: "Board UI".
//
// WHY: the engine kept hitting the 64 KB Mono Stack-Heap Collision; its
// game rules plus its whole chat/dialog interaction layer were too much
// bytecode for one script. This script owns EVERY piece of resident-
// facing input and output:
//   - the dialog channel listen (armed only while a window is open,
//     one press per window) and the owner admin channel (channel 1)
//   - all llDialog windows: it builds the player menus itself from
//     linkset data (deeds, ownership, houses) plus the engine's state
//     mirror, and interprets each press into a semantic event
//   - all narration (whisper, instant message, owner say)
//   - the owner "Dump State" formatting
//   - the touch relay and the whole calibration capture
// The engine keeps every game decision and validates every event.
//
// Commands FROM the engine (llMessageLinked num 7403, pipe-separated):
//   SAY|text                  whisper the text on channel 0
//   TELL|key|text             instant-message one agent
//   OWNSAY|text               llOwnerSay to the owner
//   DLG|ctx|key|text|btn;btn  engine window: join, buy, owner menu
//   MMAIN|key|money|jail       open the player's main or jail window
//   SYNC|players|cur|ingame    state mirror (players CSV, turn, flag)
//   CALSTART                   run the calibration capture
//   DUMP|players|own|houses|cur|ingame|mem
//                             print the owner state summary
//
// Events TO the engine (num 7404):
//   ADM|msg                   owner said a word on the admin channel
//   EV|sem|key|arg             interpreted press: START, ROLL, STATUS,
//                             BUY, PASS, JAILPAY, JAILROLL, BUILD|sp,
//                             OMEM|button-text
//   TOUCH|link|key|<pos>       raw touch (pos text: commas, no pipes)
//   SYNCQ                     engine answers with SYNC
//
// Static content comes straight from linkset data (deed0..deed39,
// own, houses), which any script in the linkset can read. The dialog
// channel uses the same object-key formula as the renderer, so the
// rezzed Die / Player Pebble / Marker scripts stay unchanged.
// ============================================================================

// ---------- tunables --------------------------------------------------------
integer gAdminCh = 1;   // owner-only admin channel; say "menu"

// ---------- runtime state ---------------------------------------------------
integer gDialogCh;        // dialog channel from the object key
integer gDlgLsn = -1;      // dialog listen: armed per window, one press
integer gAdmLsn = -1;      // admin listen: always on, owner only
string  gCtx = "";         // which window is open (UI-side context)
string  gPlCsv = "";       // players mirror from SYNC
integer gCur = 0;          // current player row mirror
integer gInGame = 0;      // game-running mirror
integer gCalOn = FALSE;    // calibration capture running
integer gCalIdx = 0;       // calibration points recorded
list    gBuildNames;       // build window buttons (deed names)
list    gBuildIdx;         // matching space numbers

// ---------- helpers (defined before first use) -------------------------------
sendE(string cmd) {
    llMessageLinked(LINK_THIS, 7404, cmd, "");
}
// rejoin message fields from index a on, restoring any "|" that the
// text itself contained
string tail(list f, integer a) {
    return llDumpList2String(llList2List(f, a, -1), "|");
}
// count non-empty rows in a CSV that the engine wrote ("a,b;a,b;")
integer nRows(string csv) {
    list rows = llParseString2List(csv, [";"], []);
    integer n = 0;
    integer i;
    for (i = 0; i < llGetListLength(rows); i++)
        if (llList2String(rows, i) != "") n++;
    return n;
}
// deed row i from linkset data: [name, type, price, group]
list deedRow(integer i) {
    return llParseString2List(llLinksetDataRead("deed" + (string)i),
                               ["|"], []);
}
// a field of one player row in the mirror (by key); "" if absent
string plField(key id, integer f) {
    list rows = llParseString2List(gPlCsv, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6 && (key)llList2String(r, 0) == id)
            return llList2String(r, f);
    }
    return "";
}
// row index of a player in the mirror; -1 if absent
integer rowOfKey(key id) {
    list rows = llParseString2List(gPlCsv, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6 && (key)llList2String(r, 0) == id)
            return i;
    }
    return -1;
}
// value of a (space, value) CSV pair list, -1 if the space is absent
integer pairVal(string csv, integer space) {
    list rows = llParseString2List(csv, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 2 && llList2Integer(r, 0) == space)
            return llList2Integer(r, 1);
    }
    return -1;
}
// arm the listen and show a window
showWin(key id, string text, list btns) {
    llListenControl(gDlgLsn, TRUE);
    llDialog(id, text, btns, gDialogCh);
}
// the player's main window; jailed players get the jail window instead
mainWin(key id, integer money, integer jail) {
    if (jail > 0) {
        gCtx = "jail";
        showWin(id, "In the Cornfield (" + (string)jail +
                    " turns left).",
                ["Pay L$50", "Roll for doubles"]);
        return;
    }
    gCtx = "main";
    showWin(id, "Luskwood Board. Money: L$" + (string)money,
            ["Roll", "Build", "Status"]);
}
// the build window: eligible spaces are full color groups owned by the
// player with fewer than 5 houses (same rules the engine enforced)
openBuild(key id) {
    integer pRow = rowOfKey(id);
    if (pRow < 0) return;
    string ownCsv = llLinksetDataRead("own");
    string hsCsv = llLinksetDataRead("houses");
    gBuildNames = []; gBuildIdx = [];
    integer i;
    for (i = 0; i < 40; i++) {
        list d = deedRow(i);
        if (llList2String(d, 1) == "0") {           // property
            integer grp = (integer)llList2String(d, 3);
            if (pairVal(ownCsv, i) == pRow && pairVal(hsCsv, i) < 5) {
                integer gsz = 0;
                integer pw = 0;
                integer j;
                for (j = 0; j < 40; j++) {
                    list e = deedRow(j);
                    if (llList2String(e, 1) == "0" &&
                        (integer)llList2String(e, 3) == grp) {
                        gsz++;
                        if (pairVal(ownCsv, j) == pRow) pw++;
                    }
                }
                if (pw == gsz) {
                    gBuildNames += [llList2String(d, 0)];
                    gBuildIdx += [i];
                }
            }
        }
    }
    if (llGetListLength(gBuildNames) == 0) {
        llInstantMessage(id, "You have no eligible spaces to build on.");
        mainWin(id, (integer)plField(id, 2), (integer)plField(id, 4));
        return;
    }
    gCtx = "build";
    showWin(id, "Build a house where?", gBuildNames);
}
// ---------- calibration capture (was the engine's) ---------------------------
calStart() {
    gCalOn = TRUE;
    gCalIdx = 0;
    llLinksetDataWrite("coords", "");
    llOwnerSay("CALIBRATION: touch each of the 40 spaces in board order, " +
               "starting at GO. 0/40 recorded.");
}
calPoint(vector point) {
    vector off = (point - llGetRootPosition()) / llGetRootRotation();
    string s = llLinksetDataRead("coords");
    if (gCalIdx > 0) s += ";";
    s += (string)off;
    llLinksetDataWrite("coords", s);
    llOwnerSay("Calibrated " + llList2String(deedRow(gCalIdx), 0) +
               " (" + (string)(gCalIdx+1) + "/40).");
    gCalIdx++;
    if (gCalIdx >= 40) {
        gCalOn = FALSE;
        llMessageLinked(LINK_THIS, 7401, "RELOAD", "");
        llOwnerSay("Calibration complete. Tokens, houses and hotels now " +
                   "render on the art.");
    }
}
// the owner "Dump State" print, formatted here from the raw fields
dumpPrint(string pl, string own, string hs, string cur,
          string ing, string mem) {
    string s = "Players:";
    list rows = llParseString2List(pl, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6) {
            s += " " + llList2String(r, 1) + " L$" + llList2String(r, 2);
            if (llList2String(r, 5) == "0") s += " (out)";
            s += ";";
        }
    }
    llOwnerSay(s);
    if (ing == "1") {
        list r = llParseString2List(
            llList2String(llParseString2List(pl, [";"], []),
                          (integer)cur), [","], []);
        llOwnerSay("In game. Turn: " + llList2String(r, 1) +
                   ". Owned spaces: " + (string)nRows(own) +
                   ", houses: " + (string)nRows(hs) + ".");
    } else
        llOwnerSay("No game running. Seated: " + (string)nRows(pl) + ".");
    llOwnerSay("Free memory: " + mem + " bytes.");
}

// ---------- command parser ---------------------------------------------------
handleCmd(string cmd) {
    list f = llParseString2List(cmd, ["|"], []);
    string verb = llList2String(f, 0);
    if (verb == "SAY") { llWhisper(0, tail(f, 1)); return; }
    if (verb == "TELL") {
        key av = (key)llList2String(f, 1);
        if (av != NULL_KEY) llInstantMessage(av, tail(f, 2));
        return;
    }
    if (verb == "OWNSAY") { llOwnerSay(tail(f, 1)); return; }
    if (verb == "DLG") {
        gCtx = llList2String(f, 1);
        showWin((key)llList2String(f, 2), llList2String(f, 3),
                llParseString2List(llList2String(f, 4), [";"], []));
        return;
    }
    if (verb == "MMAIN") {
        mainWin((key)llList2String(f, 1),
                (integer)llList2String(f, 2),
                (integer)llList2String(f, 3));
        return;
    }
    if (verb == "SYNC") {
        gPlCsv = llList2String(f, 1);
        gCur = (integer)llList2String(f, 2);
        gInGame = (integer)llList2String(f, 3);
        return;
    }
    if (verb == "CALSTART") { calStart(); return; }
    if (verb == "DUMP")
        dumpPrint(llList2String(f, 1), llList2String(f, 2),
                  llList2String(f, 3), llList2String(f, 4),
                  llList2String(f, 5), llList2String(f, 6));
}
// interpret the open window's press into a semantic event
press(key id, string msg) {
    if (gCtx == "main") {
        if (msg == "Roll") sendE("EV|ROLL|" + (string)id + "|");
        else if (msg == "Build") openBuild(id);
        else if (msg == "Status") sendE("EV|STATUS|" + (string)id + "|");
    } else if (gCtx == "jail") {
        if (msg == "Pay L$50") sendE("EV|JAILPAY|" + (string)id + "|");
        else if (msg == "Roll for doubles")
            sendE("EV|JAILROLL|" + (string)id + "|");
    } else if (gCtx == "build") {
        integer n = llListFindList(gBuildNames, [msg]);
        if (n >= 0)
            sendE("EV|BUILD|" + (string)id + "|" +
                  (string)llList2Integer(gBuildIdx, n));
        gBuildNames = []; gBuildIdx = [];
    } else if (gCtx == "join") {
        if (msg == "Start") sendE("EV|START|" + (string)id + "|");
    } else if (gCtx == "buy") {
        if (msg == "Buy") sendE("EV|BUY|" + (string)id + "|");
        else if (msg == "Pass") sendE("EV|PASS|" + (string)id + "|");
    } else if (gCtx == "owner") {
        sendE("EV|OMEM|" + (string)id + "|" + msg);
    }
    gCtx = "";
}

default {
    state_entry() {
        // dialog channel from the object key; masked to stay negative
        // and nonzero (same formula as the renderer)
        integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
        gDialogCh = -(h % 1000000000) - 1;
        gDlgLsn = llListen(gDialogCh, "", NULL_KEY, "");
        llListenControl(gDlgLsn, FALSE);
        gAdmLsn = llListen(gAdminCh, "", llGetOwner(), "");
        sendE("SYNCQ");   // ask the engine for the state mirror
    }
    on_rez(integer p) { llResetScript(); }
    link_message(integer sender, integer num, string str, key id) {
        if (num == 7403) handleCmd(str);
    }
    listen(integer ch, string name, key id, string msg) {
        // owner admin channel: forward every word to the engine
        if (ch == gAdminCh) { sendE("ADM|" + msg); return; }
        // dialog channel: ignore object chatter, one press per window
        if (llGetAgentSize(id) == ZERO_VECTOR) return;
        llListenControl(gDlgLsn, FALSE);
        press(id, msg);
    }
    // touches pass up to the root from the script-less deck prims;
    // during calibration the owner's board touches ARE the capture
    touch_start(integer n) {
        integer i;
        for (i = 0; i < n; i++) {
            key id = llDetectedKey(i);
            if (gCalOn && id == llGetOwner()) {
                if (llDetectedLinkNumber(i) == LINK_ROOT)
                    calPoint(llDetectedTouchPos(i));
            } else {
                sendE("TOUCH|" + (string)llDetectedLinkNumber(i) + "|" +
                      (string)id + "|" +
                      (string)llDetectedTouchPos(i));
            }
        }
    }
}
