// ============================================================================
// LUSKWOOD BOARD - DATA + UI SCRIPT  v0.2
// Goes in the ROOT prim of the board linkset as a SECOND script next to
// "Board Code" (suggested script name: "Board Data"). This ONE script does
// two jobs, so the whole board stays at THREE scripts:
//   1. DATA: it seeds the game tables into linkset data at every boot.
//   2. UI: it owns every piece of resident-facing input and output.
//
// WHY THE UI LIVES HERE: the engine script kept dying with Stack-Heap
// Collision because its 64 KB Mono budget had to hold the game logic AND
// the whole chat/dialog interaction layer. This script seeds its tables
// in one pass and then has almost its whole budget idle, so the UI layer
// (which needs roughly the same amount of code as the seed) moves in here
// for free:
//   - the dialog channel listen (armed only while a window is open, one
//     press per window) and the owner admin channel (channel 1)
//   - all llDialog windows: it builds the player menus itself from
//     linkset data (deeds, ownership, houses) plus the engine's state
//     mirror, and interprets each press into a semantic event
//   - all narration (whisper, instant message, owner say)
//   - the owner "Dump State" formatting
//   - the touch relay and the whole calibration capture
// The engine keeps every game decision and validates every event.
//
// KEYS WRITTEN by the seed (all idempotent, safe to reset anytime):
//   deed0 .. deed39   "Name|type|price|group"  one key per board space
//   chance            the Chance deck CSV, cards "text|effect" comma-joined
//   chest             the Community Chest deck CSV
//   coords            the 40-space capture blob, ONLY written when the key
//                     is empty, so a live calibration is NEVER clobbered
//
// Commands FROM the engine (llMessageLinked num 7403, pipe-separated):
//   SAY|text                  whisper the text on channel 0
//   TELL|key|text             instant-message one agent
//   OWNSAY|text               llOwnerSay to the owner
//   DLG|ctx|key|text|btn;btn  engine window: join, buy, owner menu
//   MMAIN|key|money|jail      open the player's main or jail window
//   SYNC|players|cur|ingame   state mirror (players CSV, turn, flag)
//   CALSTART                  run the calibration capture
//   DUMP|players|own|houses|cur|ingame|mem
//                             print the owner state summary
//
// Events TO the engine (num 7404):
//   ADM|msg                   owner said a word on the admin channel
//   EV|sem|key|arg            interpreted press: START, ROLL, STATUS,
//                             BUY, PASS, JAILPAY, JAILROLL, BUILD|sp,
//                             OMEM|button-text
//   TOUCH|link|key|<pos>      raw touch (pos text: commas, no pipes)
//   SYNCQ                     engine answers with SYNC
//
// BOOT ORDER: the seed runs first; whichever way the race with the
// engine goes, the state mirror converges. If this script finishes first,
// its SYNCQ is dropped by a not-yet-booted engine and the engine's own
// SYNC push at tryBoot covers it. If the engine boots first, its SYNC is
// missed until this script's listens open, and the SYNCQ sent right after
// seeding asks for it again.
//
// Type codes match the engine: T_PROP 0, T_RAIL 1, T_UTIL 2, T_CHANCE 3,
// T_CHEST 4, T_TAX 5, T_GO 6, T_JAIL 7, T_GOTOJAIL 8, T_PARK 9.
// Group codes match the engine: G_NONE 0, G_GREEN 1, G_LBLUE 2, G_DBLUE 3,
// G_PINK 4, G_ORANGE 5, G_YELLOW 6, G_RED 7, G_BROWN 8.
//
// VERIFY flags still open on the board art (same as the engine had them):
// pink order 11/13/14, Electric Stabilizer name+price at 12, Linden Bell
// price at 15, Teleport Stones price+type at 25, tax amounts at 4 and 38.
// ============================================================================

seed() {
    // ---- deed table: 40 spaces in board order, GO first -------------------
    llLinksetDataWrite("deed0",  "GO|6|0|0");
    llLinksetDataWrite("deed1",  "Dance Drink or Die|0|60|8");
    llLinksetDataWrite("deed2",  "Community Chest|4|0|0");
    llLinksetDataWrite("deed3",  "Morris Sandbox|0|60|8");
    llLinksetDataWrite("deed4",  "Pay Land Tier|5|150|0");     // VERIFY amount
    llLinksetDataWrite("deed5",  "Milkyway Stargate|1|200|0");
    llLinksetDataWrite("deed6",  "Primtionary|0|100|2");
    llLinksetDataWrite("deed7",  "Chance|3|0|0");
    llLinksetDataWrite("deed8",  "Perry Playground|0|100|2");
    llLinksetDataWrite("deed9",  "Zendo Board|0|120|2");
    llLinksetDataWrite("deed10", "Just Visiting|7|0|0");
    llLinksetDataWrite("deed11", "Perry Arcade|0|160|4");      // VERIFY order 11/13/14
    llLinksetDataWrite("deed12", "Electric Stabilizer|2|200|0"); // VERIFY name+price
    llLinksetDataWrite("deed13", "Clara Public Cabins|0|140|4"); // VERIFY order 11/13/14
    llLinksetDataWrite("deed14", "Forgotten Shack|0|140|4");    // VERIFY order 11/13/14
    llLinksetDataWrite("deed15", "Linden Bell|1|150|0");       // VERIFY price
    llLinksetDataWrite("deed16", "Amphitheatre|0|180|5");
    llLinksetDataWrite("deed17", "Community Chest|4|0|0");
    llLinksetDataWrite("deed18", "Luskwood General Store|0|180|5");
    llLinksetDataWrite("deed19", "Eltee Head Pub|0|200|5");
    llLinksetDataWrite("deed20", "Free Camping|9|0|0");
    llLinksetDataWrite("deed21", "Trotsdale Square|0|220|7");
    llLinksetDataWrite("deed22", "Chance|3|0|0");
    llLinksetDataWrite("deed23", "Olive Cabin|0|220|7");
    llLinksetDataWrite("deed24", "H-Bomb Lounge|0|240|7");
    llLinksetDataWrite("deed25", "Teleport Stones|1|200|0");  // VERIFY price+type
    llLinksetDataWrite("deed26", "Lusk Estates|0|260|6");
    llLinksetDataWrite("deed27", "Squeegee Park|0|260|6");
    llLinksetDataWrite("deed28", "Lighthouse Service|2|150|0");
    llLinksetDataWrite("deed29", "Retro Skunk Cafe|0|280|6");
    llLinksetDataWrite("deed30", "Go To Cornfield|8|0|0");
    llLinksetDataWrite("deed31", "Tehama Sands|0|300|1");
    llLinksetDataWrite("deed32", "Freelon Wilds|0|300|1");
    llLinksetDataWrite("deed33", "Community Chest|4|0|0");
    llLinksetDataWrite("deed34", "Tehama Estates|0|320|1");
    llLinksetDataWrite("deed35", "Aerodrome|1|200|0");
    llLinksetDataWrite("deed36", "Chance|3|0|0");
    llLinksetDataWrite("deed37", "The Old Lab|0|350|3");
    llLinksetDataWrite("deed38", "Pay Resident|5|150|0");     // VERIFY amount
    llLinksetDataWrite("deed39", "Tree Platform|0|400|3");

    // ---- Chance deck: text|effect, comma between cards ---------------------
    string chance = "Pay your tier early. Pay L$150|pay150,";
    chance += "You found a lucky prim. Collect L$50|get50,";
    chance += "Teleport error: proceed to Just Visiting|goto20,";
    chance += "Region restart rolled you back 3 spaces|back3,";
    chance += "The Cornfield guards arrest you. Go directly|jail,";
    chance += "Catch the next pod: nearest station|nextrail,";
    chance += "Your item sold on the marketplace. Collect L$100|get100,";
    chance += "Sim rollback refund. Collect L$20|get20,";
    chance += "Premium account bonus. Collect L$150|get150,";
    chance += "Griefing fine. Pay L$50|pay50";
    llLinksetDataWrite("chance", chance);

    // ---- Community Chest deck ----------------------------------------------
    string chest = "Group gift split. Collect L$50|get50,";
    chest += "Tier refund. Collect L$100|get100,";
    chest += "Pay the region cleanup fee. Pay L$100|pay100,";
    chest += "You won a photo contest. Collect L$120|get120,";
    chest += "Deadhead teleports cost you. Pay L$50|pay50,";
    chest += "Linden Bell dividend. Collect L$25|get25,";
    chest += "Your rental box paid out. Collect L$75|get75,";
    chest += "You mowed the community field. Pay L$30|pay30";
    llLinksetDataWrite("chest", chest);

    // ---- coordinate fallback: only when never calibrated -------------------
    // The 2026-12-10 probe capture (board 0.6x0.6) scaled by 5/3 for the
    // 1x1x0.01 resize. A live calibration in "coords" always wins; this
    // blob is only written when the key is empty. The calibration capture
    // below is the one thing allowed to clear the key first.
    if (llLinksetDataRead("coords") == "") {
        string c = "<0.41010,-0.40795,0.00500>;";
        c += "<0.30917,-0.42068,0.00500>;";
        c += "<0.23262,-0.41970,0.00500>;";
        c += "<0.15457,-0.42383,0.00500>;";
        c += "<0.07660,-0.41357,0.00500>;";
        c += "<-0.00158,-0.41685,0.00500>;";
        c += "<-0.07722,-0.41918,0.00500>;";
        c += "<-0.15488,-0.41738,0.00500>;";
        c += "<-0.23488,-0.41905,0.00500>;";
        c += "<-0.30480,-0.41862,0.00500>;";
        c += "<-0.40028,-0.40135,0.00500>;";
        c += "<-0.40743,-0.30815,0.00500>;";
        c += "<-0.40970,-0.23107,0.00500>;";
        c += "<-0.41812,-0.15353,0.00500>;";
        c += "<-0.42015,-0.07848,0.00500>;";
        c += "<-0.41802,0.00010,0.00500>;";
        c += "<-0.41767,0.07937,0.00500>;";
        c += "<-0.41405,0.15317,0.00500>;";
        c += "<-0.42005,0.23035,0.00500>;";
        c += "<-0.41982,0.30810,0.00500>;";
        c += "<-0.41018,0.40833,0.00500>;";
        c += "<-0.31283,0.41165,0.00500>;";
        c += "<-0.23425,0.41482,0.00500>;";
        c += "<-0.15368,0.42018,0.00500>;";
        c += "<-0.08075,0.42058,0.00500>;";
        c += "<0.00067,0.42038,0.00500>;";
        c += "<0.07558,0.42265,0.00500>;";
        c += "<0.15402,0.42262,0.00500>;";
        c += "<0.23328,0.41895,0.00500>;";
        c += "<0.31295,0.42063,0.00500>;";
        c += "<0.40927,0.40830,0.00500>;";
        c += "<0.42127,0.31162,0.00500>;";
        c += "<0.42033,0.23463,0.00500>;";
        c += "<0.41598,0.15600,0.00500>;";
        c += "<0.42035,0.07995,0.00500>;";
        c += "<0.41623,-0.00325,0.00500>;";
        c += "<0.41815,-0.07775,0.00500>;";
        c += "<0.42243,-0.15437,0.00500>;";
        c += "<0.41822,-0.23160,0.00500>;";
        c += "<0.42145,-0.30545,0.00500>";
        llLinksetDataWrite("coords", c);
        llOwnerSay("Board Data: seeded 40 spaces, 2 decks and the " +
                   "coordinate fallback.");
        return;
    }
    llOwnerSay("Board Data: seeded 40 spaces and 2 decks; existing " +
               "calibration kept.");
}

// ---------- UI tunables -----------------------------------------------------
integer gAdminCh = 1;   // owner-only admin channel; say "menu"

// ---------- UI runtime state ------------------------------------------------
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

// ---------- UI helpers (defined before first use) ---------------------------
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
// ---------- calibration capture ----------------------------------------------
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
        // 1. seed the tables (the engine boots as soon as deed39 exists)
        seed();
        // 2. open the UI: dialog channel from the object key, masked to
        // stay negative and nonzero (same formula as the renderer)
        integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
        gDialogCh = -(h % 1000000000) - 1;
        gDlgLsn = llListen(gDialogCh, "", NULL_KEY, "");
        llListenControl(gDlgLsn, FALSE);
        gAdmLsn = llListen(gAdminCh, "", llGetOwner(), "");
        // 3. ask the engine for the state mirror (covers both boot orders)
        sendE("SYNCQ");
    }
    on_rez(integer p) { llResetScript(); }
    // reseed on every boot: after a wipe, reset this script (or re-rez the
    // board) and the tables come back. The owner Reset command in the
    // engine deletes only the game keys, never these table keys.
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
