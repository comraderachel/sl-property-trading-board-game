// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - DATA + UI SCRIPT  v0.9.6
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// Root-prim script "Board Data" next to "Board Code". Two jobs.
// DATA: reads the "Board Data" notecard (board-data.txt) at every boot
// and seeds linkset keys deed0..deed39, chance, chest, coords.
// Notecard lines: t|title, j|jail name, d|name|type|price|group (40
// deeds in board order), f|text|effect (Fate), u|text|effect
// (Community Fund); # and blank lines ignored, 255-byte line cap.
// UI: every dialog window, narration template (txt() codes) and the
// pending-card interaction (CARDW/TICK on 7403, answers EV|CARD or
// EV|TIMEOUT on 7404); owns the deck prims. Channels: 7401 -> renderer,
// 7403 -> data, 7404 -> engine, 7405 engine -> banker.
// v0.9.6: banker detection is name-tolerant (any script with
// "banker" in its inventory name counts), so a renamed Board Banker
// script still receives DRAW. v0.9.5: buy window's second button
// relabeled Pass -> Auction (it starts an auction). v0.9.4: showWin
// rate-limits llDialog to one window per avatar per 3 s. Full
// changelog: repo commit history and the project canvas.
// ============================================================================

string  NOTE = "Board Data";   // notecard name in the root inventory

// ---------- UI tunables -----------------------------------------------------
integer gAdminCh = 1;   // owner-only admin channel; say "menu"

// ---------- UI runtime state ------------------------------------------------
integer gDialogCh;        // dialog channel from the object key
integer gDlgLsn = -1;      // dialog listen: armed per window, one press
integer gObjCh;           // dice relay channel: dialog channel - 1
key     gLastDlgTo = NULL_KEY;   // throttle guard: last dialog target
integer gLastDlgT = 0;           // throttle guard: last dialog time
integer gAdmLsn = -1;      // admin listen: always on, owner only
string  gCtx = "";         // which window is open (UI-side context)
string  gPlCsv = "";       // players mirror from SYNC
integer gCur = 0;          // current player row mirror
integer gInGame = 0;      // game-running mirror
integer gCardWait = 0;    // pending draw: 1 Fate, 2 Community Fund
key    gCardPid = NULL_KEY; // the player who must draw
integer gFateLink = 0;    // deck prim link numbers (0 = not linked)
integer gFundLink = 0;
integer gCalOn = FALSE;    // calibration capture running
integer gCalIdx = 0;       // calibration points recorded
list    gBuildNames;       // build window buttons (deed names)
list    gBuildIdx;         // matching space numbers

// ---------- notecard read state ---------------------------------------------
integer gNcLine = 0;       // line being read
key     gNcQid = NULL_KEY;  // pending dataserver query
list    gDeedBuf;           // deed rows in notecard order
string  gFate = "";         // Fate deck CSV being built
string  gFund = "";         // Community Fund deck CSV being built
integer gFateN = 0;         // Fate cards seen
integer gFundN = 0;         // Community Fund cards seen

// ---------- UI helpers (defined before first use) ---------------------------
// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM dat " + tag + " " + (string)llGetFreeMemory());
}
sendE(string cmd) {
    llMessageLinked(LINK_THIS, 7404, cmd, "");
}
// rejoin message fields from index a on, restoring any "|" that the
// text itself contained
string tail(list f, integer a) {
    return llDumpList2String(llList2List(f, a, -1), "|");
}
// the game title: the "title" linkset key (seeded from the notecard)
// or the board root prim's own name
string titleName() {
    string t = llLinksetDataRead("title");
    if (t == "") t = llGetObjectName();
    return t;
}
// the jail place name: the "jail" linkset key (seeded from the
// notecard) or the generic word if it is missing
string jailName() {
    string j = llLinksetDataRead("jail");
    if (j == "") j = "jail";
    return j;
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
// a player's engine LIST INDEX in the mirror (row * 6); the own CSV
// the engine writes stores these list indices, not row numbers, so
// pairVal(ownCsv, sp) matches this directly; -1 if absent
integer rowOfKey(key id) {
    list rows = llParseString2List(gPlCsv, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6 && (key)llList2String(r, 0) == id)
            return i * 6;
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
// arm the listen and show a window. v0.9.4: at most one window per
// avatar per 3 s, or the region throttles llDialog; a skipped window
// is re-opened by touching the board (the turn whisper says so)
showWin(key id, string text, list btns) {
    integer now = llGetUnixTime();
    if (id == gLastDlgTo && now - gLastDlgT < 3) return;
    gLastDlgTo = id;
    gLastDlgT = now;
    llListenControl(gDlgLsn, TRUE);
    llDialog(id, text, btns, gDialogCh);
}
// the player's main window; jailed players get the jail window instead
mainWin(key id, integer cash, integer jail) {
    if (jail > 0) {
        gCtx = "jail";
        showWin(id, "In " + jailName() + " (" + (string)jail +
                    " turns left).",
                ["Pay L$50", "Roll for doubles", "Leave"]);
        return;
    }
    gCtx = "main";
    list btns = ["Roll", "Build", "Status", "Deeds", "Leave"];
    if (id == llGetOwner()) btns += ["Owner"];
    showWin(id, titleName() + ". Money: L$" + (string)cash, btns);
}
// the owner menu window, built here since v0.8.1; presses that change
// game state still travel to the engine as EV|OMEM
ownerMenu(key id) {
    gCtx = "owner";
    showWin(id, titleName() + " owner menu",
            ["Free Memory", "Dump State", "Dice Test",
             "Calibrate", "End Game", "Reset"]);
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
                integer minH = 5;
                integer j;
                for (j = 0; j < 40; j++) {
                    list e = deedRow(j);
                    if (llList2String(e, 1) == "0" &&
                        (integer)llList2String(e, 3) == grp) {
                        gsz++;
                        if (pairVal(ownCsv, j) == pRow) pw++;
                        integer hj = pairVal(hsCsv, j);
                        if (hj < minH) minH = hj;
                    }
                }
                // even build: only spaces at the group's house minimum
                if (pw == gsz && minH < 5 && pairVal(hsCsv, i) == minH) {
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
    // v0.8.7: the renderer rezzes one of each item as a visual check
    // (they sit at the board center while the coords are empty, then
    // land on the fresh art when the capture completes)
    llMessageLinked(LINK_THIS, 7401, "CALSHOW", "");
    llOwnerSay("CALIBRATION: touch each of the 40 spaces in board order, " +
               "starting at GO. 0/40 recorded.");
    memSay("calstart");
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
        memSay("calibrated");
    }
}
// deck keys ("chance"/"chest") to display names (engine v0.8 passes
// keys, not names; all display text lives here)
string deckName(string dk) {
    if (dk == "chance") return "Fate";
    return "Community Fund";
}
// narrate a code from the engine: every sentence template lives here,
// args are the pipe-joined values the engine passed with the code
string txt(string code, string args) {
    list a = llParseString2List(args, ["|"], []);
    string a0 = llList2String(a, 0);
    string a1 = llList2String(a, 1);
    string a2 = llList2String(a, 2);
    if (code == "turn") return a0 + "'s turn.";
    if (code == "injail")
        return "You are in " + jailName() + " for " + a0 +
               " more turn(s). Touch the board for your options.";
    if (code == "yourturn")
        return "Your turn. Touch the board and choose Roll.";
    if (code == "gameover") return "Game over! " + a0 + " wins!";
    if (code == "newgame") return "Touch the board to start a new game.";
    if (code == "bankrupt") return a0 + " is bankrupt and leaves the game.";
    if (code == "luck") return "Better luck next time.";
    if (code == "pays") return a0 + " pays L$" + a1 + ".";
    if (code == "collects") return a0 + " collects L$" + a1 + ".";
    if (code == "sentjail") return "Sent to " + jailName() + "!";
    if (code == "lands") return a0 + " lands on " + a1 + ".";
    if (code == "drawfate")
        return "Touch the Fate deck to draw your card.";
    if (code == "drawfund")
        return "Touch the Community Fund deck to draw your card.";
    if (code == "tax") return a0 + " pays L$" + a1 + " tax.";
    if (code == "gotojail") return "Go directly to " + jailName() + "!";
    if (code == "forsale") return a0 + " is for sale for L$" + a1 + ".";
    if (code == "noafford")
        return a0 + " cannot afford " + a1 + " and passes.";
    if (code == "aucbuys")
        return a0 + " wins " + a1 + " at auction for L$" + a2 + "!";
    if (code == "aucnone")
        return "No bids for " + a0 + "; it stays with the bank.";
    if (code == "nobanker")
        return "The Board Banker script is missing from the root " +
               "prim, so cards and auctions are off. Add it and reset.";

    if (code == "rent") return a0 + " pays L$" + a1 + " rent to " + a2 + ".";
    if (code == "jailfirst") return "Use your jail options first.";
    if (code == "rolls")
        return a0 + " rolls " + a1 + " + " + a2 + " = " +
               (string)((integer)a1 + (integer)a2) + ".";
    if (code == "doubles")
        return "Three doubles in a row, straight to " + jailName() + "!";
    if (code == "go") return a0 + " passes GO and collects L$" + a1 + ".";
    if (code == "hashotel") return "That space already has a hotel.";
    if (code == "nomoney") return "Not enough money.";
    if (code == "builds")
        return a0 + " builds on " + a1 + " for L$" + a2 + ".";
    if (code == "needplayers") return "Not enough players yet.";
    if (code == "begins")
        return "The game begins! Everyone starts on GO with L$" + a0 + ".";
    if (code == "cleared") return "Game state cleared. Resetting script.";
    if (code == "freemem") return "Free script memory: " + a0 + " bytes.";
    if (code == "dicetest") return "Dice test: " + a0 + " + " + a1;
    if (code == "orderroll")
        return "Rolling for start order: everyone rolls two dice, " +
               "highest roll goes first.";
    if (code == "ordertie")
        return a0 + " players tied at " + a1 + "; they roll again.";
    if (code == "startorder") return "Start order: " + a0 + ".";
    if (code == "nogame") return "No game running.";
    if (code == "notturn") return "It is not your turn.";
    if (code == "buys") return a0 + " buys " + a1 + "!";
    if (code == "cantafford") return "You cannot afford it.";
    if (code == "leavesjail")
        return a0 + " pays L$50 and leaves " + jailName() + ".";
    if (code == "jailroll") return "Jail roll: " + a0 + " + " + a1;
    if (code == "nodoubles") return "No doubles.";
    if (code == "nocard") return "No card to draw right now.";
    if (code == "wrongdeck")
        return "The card to draw is from the " + deckName(a0) + " deck.";
    if (code == "otherdraws") return a0 + " draws from that deck.";
    if (code == "draws")
        return a0 + " draws from the " + deckName(a1) + " deck.";
    if (code == "inprogress") return "A game is in progress.";
    if (code == "eliminated") return "You were eliminated.";
    if (code == "touchdeck")
        return "Touch the " + deckName(a0) + " deck to draw your card.";
    if (code == "full") return "Table is full.";
    if (code == "joins") return a0 + " joins the game (" + a1 + " seated).";
    if (code == "leaves") return a0 + " leaves the game.";
    if (code == "forfeits")
        return a0 + " leaves the game; their properties return to " +
               "the bank.";
    if (code == "seatcolor") {
        list cn = ["red", "blue", "green", "yellow"];
        integer s = (integer)a1;
        if (s < 0 || s >= llGetListLength(cn))
            return a0 + " has been assigned a pebble.";
        return a0 + " has the " + llList2String(cn, s) + " pebble.";
    }
    if (code == "nodie")
        return "WARNING: inventory object \"Die\" (die script inside) " +
               "is missing; dice will not appear.";
    if (code == "nopebble")
        return "WARNING: inventory object \"Player Pebble\" (token " +
               "script inside) is missing; player pieces will not appear.";
    if (code == "nomarker")
        return "WARNING: inventory object \"Marker\" (marker script " +
               "inside) is missing; builds will not render.";
    if (code == "nodecks")
        return "WARNING: no card deck prims found. Link two prims named " +
               "with \"Fate\" and \"Fund\"; card draws fall back to " +
               "nothing until then.";
    if (code == "resume") return "Resuming game in progress.";
    if (code == "ready")
        return titleName() + " ready. Touch to join. Owner: channel 1, " +
               "say 'menu' for the owner menu.";
    if (code == "cardtimeout")
        return a0 + " ran out of time; the card is drawn for them.";
    if (code == "turntimeout") return a0 + " ran out of time.";
    if (code == "waiting")
        return "Waiting for the Board Data script to seed the tables...";
    return "";
}

// ---------- command parser ---------------------------------------------------
// ---------- pending-card interaction (moved from the engine v0.9.10) ------
// deck prims by name substring ("fate" / "fund"), case-insensitive
findDecks() {
    gFateLink = 0; gFundLink = 0;
    integer i;
    for (i = 2; i <= llGetNumberOfPrims(); i++) {
        string n = llToLower(llGetLinkName(i));
        if (llSubStringIndex(n, "fate") >= 0) gFateLink = i;
        else if (llSubStringIndex(n, "fund") >= 0) gFundLink = i;
    }
    if (gFateLink == 0 || gFundLink == 0)
        llOwnerSay(txt("nodecks", ""));
}
string deckKeyOf(integer d) {
    if (d == 1) return "chance";
    return "chest";
}
// the current player's display name from the mirror (gCur is the
// engine's LIST index, so the row is gCur / 6)
string curName() {
    list r = llParseString2List(llList2String(
        llParseString2List(gPlCsv, [";"], []), gCur / 6), [","], []);
    return llList2String(r, 1);
}
// any script whose inventory name contains "banker" counts as the
// banker, so a renamed copy still works
integer hasBanker() {
    integer n = llGetInventoryNumber(INVENTORY_SCRIPT);
    integer i;
    for (i = 0; i < n; i++) {
        if (llSubStringIndex(llToLower(llGetInventoryName(INVENTORY_SCRIPT, i)),
                            "banker") >= 0)
            return TRUE;
    }
    return FALSE;
}
// hand the pending draw to the banker, or skip the card when the
// banker is absent (the empty effect ends the turn in the engine)
drawCard() {
    key who = gCardPid;
    integer deck = gCardWait;
    gCardWait = 0; gCardPid = NULL_KEY;
    llWhisper(0, txt("draws", plField(who, 1) + "|" + deckKeyOf(deck)));
    if (hasBanker())
        llMessageLinked(LINK_THIS, 7405,
                        "DRAW|" + deckKeyOf(deck) + "|" + (string)who, "");
    else {
        llWhisper(0, txt("nobanker", ""));
        sendE("EV|CARD|" + (string)who + "|");
    }
}
// a deck-prim touch while a game runs
deckTouch(key id, integer ln) {
    integer deck = 1;
    if (ln == gFundLink) deck = 2;
    if (gCardWait == 0)
        llInstantMessage(id, txt("nocard", ""));
    else if (deck != gCardWait)
        llInstantMessage(id, txt("wrongdeck", deckKeyOf(gCardWait)));
    else if (id != gCardPid)
        llInstantMessage(id, txt("otherdraws", plField(gCardPid, 1)));
    else drawCard();
}

handleCmd(string cmd) {
    list f = llParseString2List(cmd, ["|"], []);
    string verb = llList2String(f, 0);
    if (verb == "SAYC") {
        llWhisper(0, txt(llList2String(f, 1), tail(f, 2)));
        return;
    }
    if (verb == "TELLC") {
        key av = (key)llList2String(f, 1);
        if (av != NULL_KEY)
            llInstantMessage(av, txt(llList2String(f, 2), tail(f, 3)));
        return;
    }
    if (verb == "OWNC") {
        llOwnerSay(txt(llList2String(f, 1), tail(f, 2)));
        return;
    }
    if (verb == "DLG") {
        // v0.8.3: this script owns the button sets (the engine
        // sends only DLG|ctx|id|text).
        gCtx = llList2String(f, 1);
        string dt = llList2String(f, 3);
        list b = [];
        if (gCtx == "buy") {
            list p = llParseString2List(dt, [","], []);
            dt = "Buy " + llList2String(p, 0) + " for L$" +
                 llList2String(p, 1) + "?";
            b = ["Buy", "Auction"];
        } else if (gCtx == "owner") {
            dt = titleName() + " owner menu";
        } else if (gCtx == "join") {
            dt = "Start the game?";
            b = ["Start", "Wait"];
        } else if (gCtx == "seat") {
            dt = "Leave the table or start the game?";
            b = ["Leave", "Start"];
        } else if (gCtx == "wait") {
            dt = "It is " + dt + "'s turn.";
            b = ["Leave", "Keep Playing"];
        }
        showWin((key)llList2String(f, 2), dt, b);
        return;
    }
    if (verb == "MMAIN") {
        mainWin((key)llList2String(f, 1),
                (integer)llList2String(f, 2),
                (integer)llList2String(f, 3));
        return;
    }
    if (verb == "CARDW") {
        // engine: the current player landed on a card space; own the
        // pending draw until the deck is touched or the turn ends
        gCardPid = (key)llList2String(f, 2);
        if ((integer)llList2String(f, 1) == 3) {
            gCardWait = 1;
            llInstantMessage(gCardPid, txt("drawfate", ""));
        } else {
            gCardWait = 2;
            llInstantMessage(gCardPid, txt("drawfund", ""));
        }
        return;
    }
    if (verb == "TICK") {
        // the engine's turn timer ran out: a pending card is drawn for
        // the stalling player (its effect ends the turn); otherwise the
        // turn passes
        if (gCardWait != 0) {
            llWhisper(0, txt("cardtimeout", plField(gCardPid, 1)));
            drawCard();
        } else {
            llWhisper(0, txt("turntimeout", curName()));
            sendE("EV|TIMEOUT||");
        }
        return;
    }
    if (verb == "SYNC") {
        gPlCsv = llLinksetDataRead("players");
        gCur = (integer)llLinksetDataRead("cur");
        gInGame = (integer)llLinksetDataRead("ingame");
        // a new turn can never inherit a pending card draw
        gCardWait = 0; gCardPid = NULL_KEY;
        return;
    }
}
// interpret the open window's press into a semantic event
press(key id, string msg) {
    if (gCtx == "main") {
        if (msg == "Roll") {
            // a pending card draw is the only way on
            if (gCardWait != 0)
                llInstantMessage(id, txt("touchdeck", deckKeyOf(gCardWait)));
            else sendE("EV|ROLL|" + (string)id + "|");
        }
        else if (msg == "Leave") sendE("EV|LEAVE|" + (string)id + "|");
        else if (msg == "Build") openBuild(id);
        else if (msg == "Status") sendE("EV|STATUS|" + (string)id + "|");
        else if (msg == "Deeds")
            llMessageLinked(LINK_THIS, 7405, "DEEDS|" + (string)id, "");
        else if (msg == "Owner" && id == llGetOwner()) ownerMenu(id);
    } else if (gCtx == "jail") {
        if (msg == "Pay L$50") sendE("EV|JAILPAY|" + (string)id + "|");
        else if (msg == "Roll for doubles")
            sendE("EV|JAILROLL|" + (string)id + "|");
        else if (msg == "Leave") sendE("EV|LEAVE|" + (string)id + "|");
    } else if (gCtx == "wait") {
        if (msg == "Leave") sendE("EV|LEAVE|" + (string)id + "|");
    } else if (gCtx == "build") {
        integer n = llListFindList(gBuildNames, [msg]);
        if (n >= 0)
            sendE("EV|BUILD|" + (string)id + "|" +
                  (string)llList2Integer(gBuildIdx, n));
        gBuildNames = []; gBuildIdx = [];
    } else if (gCtx == "join") {
        if (msg == "Start") sendE("EV|START|" + (string)id + "|");
    } else if (gCtx == "seat") {
        if (msg == "Leave") sendE("EV|LEAVE|" + (string)id + "|");
        else if (msg == "Start") sendE("EV|START|" + (string)id + "|");
    } else if (gCtx == "buy") {
        if (msg == "Buy") sendE("EV|BUY|" + (string)id + "|");
        else if (msg == "Auction") sendE("EV|PASS|" + (string)id + "|");
    } else if (gCtx == "owner") {
        if (msg == "Dump State") {
            llMessageLinked(LINK_THIS, 7405, "DUMP", "");
            return;
        }
        if (msg == "Calibrate") { calStart(); return; }
        sendE("EV|OMEM|" + (string)id + "|" + msg);
    }
    // no gCtx wipe here: a press may open the next window (Build,
    // Deeds, Owner), and every window sets its own gCtx when it opens;
    // wiping it broke the Build chain before v0.8.1
}

// ---------- notecard reader ---------------------------------------------------
ncStart() {
    if (llGetInventoryType(NOTE) != INVENTORY_NOTECARD) {
        llOwnerSay("Board Data: notecard \"" + NOTE + "\" is missing " +
                   "from the root inventory. Deeds and cards will not " +
                   "seed. Create the notecard and reset this script.");
        return;
    }
    gNcLine = 0;
    gDeedBuf = [];
    gFate = ""; gFund = ""; gFateN = 0; gFundN = 0;
    gNcQid = llGetNotecardLine(NOTE, gNcLine);
}
// one parsed notecard line; comment and blank lines never arrive here
ncLine(string line) {
    list p = llParseString2List(line, ["|"], []);
    string kind = llList2String(p, 0);
    if (kind == "t" && llGetListLength(p) >= 2) {
        llLinksetDataWrite("title", llList2String(p, 1));
    } else if (kind == "j" && llGetListLength(p) >= 2) {
        llLinksetDataWrite("jail", llList2String(p, 1));
    } else if (kind == "d" && llGetListLength(p) >= 5) {
        gDeedBuf += [llDumpList2String(llList2List(p, 1, -1), "|")];
    } else if (kind == "f" && llGetListLength(p) >= 3) {
        if (gFateN > 0) gFate += ",";
        gFate += llList2String(p, 1) + "|" + llList2String(p, 2);
        gFateN++;
    } else if (kind == "u" && llGetListLength(p) >= 3) {
        if (gFundN > 0) gFund += ",";
        gFund += llList2String(p, 1) + "|" + llList2String(p, 2);
        gFundN++;
    }
}
// end of the notecard: write everything, deed39 LAST so a partially
// seeded table can never boot the engine
ncFinish() {
    gNcQid = NULL_KEY;
    integer dn = llGetListLength(gDeedBuf);
    if (dn == 0) {
        llOwnerSay("Board Data: the notecard has no deed lines. Check " +
                   "the d|Name|type|price|group format.");
        return;
    }
    while (dn < 40) {
        gDeedBuf += ["Unnamed|0|0|0"];
        dn++;
    }
    integer i;
    for (i = 0; i < 39; i++)
        llLinksetDataWrite("deed" + (string)i, llList2String(gDeedBuf, i));
    llLinksetDataWrite("deed39", llList2String(gDeedBuf, 39));
    if (gFateN > 0) llLinksetDataWrite("chance", gFate);
    if (gFundN > 0) llLinksetDataWrite("chest", gFund);
    llOwnerSay("Board Data: seeded " + (string)llGetListLength(gDeedBuf) +
               " spaces, " + (string)gFateN + " Fate cards and " +
               (string)gFundN + " Community Fund cards.");
    memSay("seeded");
    // ---- coordinate fallback: only when never calibrated -------------------
    // The 2026-12-10 probe capture (board 0.6x0.6) scaled by 5/3 for the
    // 1x1x0.01 resize. A live calibration in "coords" always wins; this
    // blob is only written when the key is empty. The calibration capture
    // above is the one thing allowed to clear the key first.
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
        llOwnerSay("Board Data: seeded the coordinate fallback.");
    }
}

default {
    state_entry() {
        // 1. open the UI: dialog channel from the object key, masked to
        // stay negative and nonzero (same formula as the renderer)
        integer h = (integer)("0x" + llGetSubString((string)llGetKey(), 0, 6));
        gDialogCh = -(h % 1000000000) - 1;
        gDlgLsn = llListen(gDialogCh, "", NULL_KEY, "");
        llListenControl(gDlgLsn, FALSE);
        gObjCh = gDialogCh - 1;
        llListen(gObjCh, "", NULL_KEY, "");   // dice relay, always on
        gAdmLsn = llListen(gAdminCh, "", llGetOwner(), "");
        // 2. ask the engine for the state mirror
        sendE("SYNCQ");
        // 3. start the notecard read (async; the dataserver event
        // finishes it and seeds the tables)
        ncStart();
        findDecks();
        memSay("boot");
    }
    on_rez(integer p) { llResetScript(); }
    changed(integer c) {
        // re-find the deck buttons if the linkset is edited in place
        if (c & CHANGED_LINK) findDecks();
    }
    // the notecard reader: one line per callback, EOF ends the read
    dataserver(key query_id, string data) {
        if (query_id != gNcQid) return;
        if (data == EOF) { ncFinish(); return; }
        string line = llStringTrim(data, STRING_TRIM);
        if (line != "" && llGetSubString(line, 0, 0) != "#") ncLine(line);
        gNcLine++;
        gNcQid = llGetNotecardLine(NOTE, gNcLine);
    }
    link_message(integer sender, integer num, string str, key id) {
        if (num == 7403) handleCmd(str);
    }
    listen(integer ch, string name, key id, string msg) {
        // dice touch relay: only objects owned by the board owner (the
        // temp-rezzed dice) may speak here; the engine decides whether
        // the toucher's turn is active
        if (ch == gObjCh) {
            if (llSubStringIndex(msg, "ROLLME|") == 0 &&
                llGetAgentSize(id) == ZERO_VECTOR &&
                llGetOwnerKey(id) == llGetOwner()) {
                // a pending card draw is the only way on
                if (gCardWait != 0)
                    llInstantMessage((key)llDeleteSubString(msg, 0, 6),
                                     txt("touchdeck", deckKeyOf(gCardWait)));
                else sendE("EV|ROLL|" + llDeleteSubString(msg, 0, 6) + "|");
            }
            return;
        }
        // owner admin channel: forward every word to the engine
        if (ch == gAdminCh) {
            string m = llToLower(llStringTrim(msg, STRING_TRIM));
            if (m == "menu") ownerMenu(llGetOwner());
            else if (m == "calibrate") calStart();
            else if (m == "reset")
                sendE("EV|OMEM|" + (string)llGetOwner() + "|Reset");
            return;
        }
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
            integer ln = llDetectedLinkNumber(i);
            if (gCalOn && id == llGetOwner()) {
                if (ln == LINK_ROOT) calPoint(llDetectedTouchPos(i));
            } else if (gInGame && (ln == gFateLink || ln == gFundLink)) {
                // the deck prims are the card-draw buttons
                deckTouch(id, ln);
            } else if (gInGame && gCardWait != 0 && id == gCardPid) {
                // a pending draw is the only way on
                llInstantMessage(id, txt("touchdeck", deckKeyOf(gCardWait)));
            } else {
                sendE("TOUCH|" + (string)ln + "|" + (string)id);
            }
        }
    }
}
