// =============================================================================
// Second Life Property Trading Board Game - Board Banker (root prim, 4th script) - v0.1.1
// =============================================================================
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.1.1: relicensed to MPL-2.0 (was GPL-3.0) and retitled from the
// Luskwood Board instance name to the generic game name. No
// functional changes.

// The banker owns everything players ask the bank for: card draws, the
// Status whisper, the Deeds list, the owner Dump State print, and
// property auctions. The engine hands work over num 7405 and the banker
// answers on num 7404 like the UI script does.
//
// Load split from Board Data (v0.8.7): drawing cards and printing state
// cost memory in the UI script, and an auction needs a per-player
// dialog loop that would bloat the engine. Decks live in the "chance"
// and "chest" linkset keys ("text|effect,..." CSVs) exactly as Board
// Data seeded them; the display names are kept here.
//
// Channels:
//   num 7405  engine -> banker
//       DRAW|deck|key   draw a card, whisper it, return EV|CARD
//       STATUS|key      whisper the players and money list
//       DEEDS|key       IM the player's deed list, reopen main window
//       DUMP            the owner Dump State print
//       AUCT|space      auction that space among the alive players
//       AUCTSTOP        abort any running auction
//   num 7404  banker -> engine
//       EV|CARD|key|effect
//       EV|AUCW|key|space|amount   auction sold
//       EV|AUCN||space             auction with no sale
//
// Auction rules: members are the alive players (the one who passed or
// could not pay may bid too); bids rise in L$10 steps; every prompt
// window is 30 s and a timeout counts as a pass; members who cannot
// afford the next bid drop out on sight; the last bidder standing wins,
// and with no bids the space stays with the bank.
//
// Convention note: the "own" linkset CSV stores the engine's player
// LIST INDEX (0, 6, 12, 18), not the CSV row number. The old Board Data
// deedsSay compared against the row number, which missed every player
// but the first; this version compares against row * 6.
// =============================================================================

// ----- tunables ---------------------------------------------------------------
integer BID_STEP = 10;              // auction bid increment in L$
integer PROMPT_S = 30;              // seconds per auction prompt window

// ----- globals ----------------------------------------------------------------
integer gBankCh;                    // dialog channel: UI formula minus two
integer gBankLsn;                   // auction dialog listen handle
integer gAucSpace = -1;             // auctioned space, -1 when idle
integer gAucBid = 0;                // current high bid
integer gAucWho = -1;               // member index of the high bidder
integer gAucPrompt = -1;            // member index being prompted
integer gAucTick = 0;               // seconds left on the prompt window
list gAucKey;                       // member keys (parallel lists)
list gAucName;                      // member display names

// ----- small helpers ----------------------------------------------------------
// memory report tag, same shape as the other scripts
memSay(string tag) {
    llOwnerSay("MEM bank " + tag + " " + (string)llGetFreeMemory());
}
// deed row i from linkset data: [name, type, price, group]
list deedRowB(integer i) {
    return llParseString2List(llLinksetDataRead("deed" + (string)i),
                              ["|"], []);
}
// value of a (space, value) CSV pair list, -1 if the space is absent
integer pairValB(string csv, integer space) {
    list rows = llParseString2List(csv, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 2 && llList2Integer(r, 0) == space)
            return llList2Integer(r, 1);
    }
    return -1;
}
// count non-empty rows in a CSV that the engine wrote
integer nRowsB(string csv) {
    list rows = llParseString2List(csv, [";"], []);
    integer n = 0;
    integer i;
    for (i = 0; i < llGetListLength(rows); i++)
        if (llList2String(rows, i) != "") n++;
    return n;
}
// row index of a player in the players CSV, -1 if absent
integer rowOfKeyB(key id) {
    list rows = llParseString2List(llLinksetDataRead("players"),
                                  [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6 && (key)llList2String(r, 0) == id)
            return i;
    }
    return -1;
}
// field f of player row (by row index) in the players CSV, "" if absent
string plFieldB(integer row, integer f) {
    list rows = llParseString2List(llLinksetDataRead("players"),
                                  [";"], []);
    if (row < 0 || row >= llGetListLength(rows)) return "";
    list r = llParseString2List(llList2String(rows, row), [","], []);
    if (llGetListLength(r) == 6) return llList2String(r, f);
    return "";
}
// a player's current money straight from the players CSV
integer cashOfB(key id) {
    integer row = rowOfKeyB(id);
    if (row < 0) return 0;
    return (integer)plFieldB(row, 2);
}
// deck key to display name
string deckNameB(string dk) {
    if (dk == "chance") return "Fate";
    return "Community Fund";
}

// ----- 7405 work handlers -----------------------------------------------------
// DRAW|deck|key: pick a card, whisper it, return the effect to the engine
doDraw(string dk, key who) {
    list deck = llParseString2List(llLinksetDataRead(dk), [","], []);
    if (llGetListLength(deck) == 0) {
        llMessageLinked(LINK_THIS, 7404, "EV|CARD|" + (string)who + "|",
                        "");
        return;
    }
    integer pick = (integer)llFrand((float)llGetListLength(deck));
    list card = llParseString2List(llList2String(deck, pick), ["|"], []);
    llWhisper(0, deckNameB(dk) + ": " + llList2String(card, 0));
    llMessageLinked(LINK_THIS, 7404,
                    "EV|CARD|" + (string)who + "|" +
                    llList2String(card, 1), "");
}
// STATUS|key: whisper the players and money list
doStatus() {
    string s = "Players:";
    list rows = llParseString2List(llLinksetDataRead("players"),
                                  [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6)
            s += " " + llList2String(r, 1) + ": L$" +
                 llList2String(r, 2);
    }
    llWhisper(0, s);
}
// DEEDS|key: IM the player's deed list, then reopen the main window
// over 7403 (the UI script owns the window)
doDeeds(key id) {
    integer row = rowOfKeyB(id);
    if (row < 0) return;
    // the own CSV stores engine list indices (0, 6, 12, 18): row * 6
    integer listIdx = row * 6;
    string ownCsv = llLinksetDataRead("own");
    string hsCsv = llLinksetDataRead("houses");
    string s = "";
    integer i;
    for (i = 0; i < 40; i++) {
        if (pairValB(ownCsv, i) == listIdx) {
            if (s != "") s += ", ";
            s += llList2String(deedRowB(i), 0);
            integer h = pairValB(hsCsv, i);
            if (h >= 5) s += " (hotel)";
            else if (h > 0) s += " (" + (string)h + " houses)";
        }
    }
    if (s == "") llInstantMessage(id, "You own no deeds yet.");
    else llInstantMessage(id, "Your deeds: " + s);
    llMessageLinked(LINK_THIS, 7403,
                    "MMAIN|" + (string)id + "|" +
                    plFieldB(row, 2) + "|" + plFieldB(row, 4), "");
}
// DUMP: the owner Dump State print, straight from the linkset keys.
// "cur" is an engine list index, so the CSV row is cur / 6 (the old
// Board Data print read the raw index and named the wrong player).
doDump() {
    string pl = llLinksetDataRead("players");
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
    if (llLinksetDataRead("ingame") == "1") {
        list r = llParseString2List(
            llList2String(rows, (integer)llLinksetDataRead("cur") / 6),
            [","], []);
        llOwnerSay("In game. Turn: " + llList2String(r, 1) +
                   ". Owned spaces: " +
                   (string)nRowsB(llLinksetDataRead("own")) +
                   ", houses: " +
                   (string)nRowsB(llLinksetDataRead("houses")) + ".");
    } else
        llOwnerSay("No game running. Seated: " + (string)nRowsB(pl) +
                   ".");
    llOwnerSay("Free memory: " + (string)llGetFreeMemory() + " bytes.");
    memSay("dump");
}

// ----- auction machine --------------------------------------------------------
// wipe the auction state; timer and listen off
aucAbort() {
    gAucSpace = -1; gAucBid = 0; gAucWho = -1; gAucPrompt = -1;
    gAucKey = []; gAucName = [];
    gAucTick = 0;
    llSetTimerEvent(0.0);
    llListenControl(gBankLsn, FALSE);
}
// sold: report the winner to the engine, then wipe
aucSold() {
    key wk = llList2Key(gAucKey, gAucWho);
    integer amt = gAucBid;
    integer sp = gAucSpace;
    aucAbort();
    llMessageLinked(LINK_THIS, 7404,
                    "EV|AUCW|" + (string)wk + "|" + (string)sp + "|" +
                    (string)amt, "");
}
// no sale: report to the engine, then wipe
aucNone() {
    integer sp = gAucSpace;
    aucAbort();
    llMessageLinked(LINK_THIS, 7404, "EV|AUCN||" + (string)sp, "");
}
// drop member m from the auction
aucDrop(integer m) {
    if (m < 0 || m >= llGetListLength(gAucKey)) return;
    gAucKey = llDeleteSubList(gAucKey, m, m);
    gAucName = llDeleteSubList(gAucName, m, m);
    if (gAucWho > m) gAucWho--;
}
// ask the first eligible member for a bid; members who cannot afford
// the next bid drop out on sight; nobody left ends the auction
aucPromptNext() {
    integer next = gAucBid + BID_STEP;
    integer i;
    for (i = 0; i < llGetListLength(gAucKey); i++) {
        if (i != gAucWho) {
            if (cashOfB(llList2Key(gAucKey, i)) < next) {
                llWhisper(0, llList2String(gAucName, i) +
                          " cannot afford L$" + (string)next +
                          " and is out.");
                aucDrop(i);
                aucPromptNext();
                return;
            }
            gAucPrompt = i;
            gAucTick = PROMPT_S;
            llSetTimerEvent(1.0);
            llListenControl(gBankLsn, TRUE);
            string cur = "no bids yet";
            if (gAucWho >= 0)
                cur = "L$" + (string)gAucBid + " by " +
                      llList2String(gAucName, gAucWho);
            llDialog(llList2Key(gAucKey, i),
                     "Auction: " + llList2String(deedRowB(gAucSpace), 0) +
                     ".\nCurrent bid: " + cur + ".\nYour bid: L$" +
                     (string)next + ".", ["Bid", "Pass"], gBankCh);
            return;
        }
    }
    if (gAucWho >= 0) aucSold();
    else aucNone();
}
// AUCT|space: build the member lists and open the first prompt window
aucStart(integer space) {
    aucAbort();
    gAucSpace = space;
    list rows = llParseString2List(llLinksetDataRead("players"),
                                  [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list r = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(r) == 6 && llList2String(r, 5) != "0") {
            gAucKey += [(key)llList2String(r, 0)];
            gAucName += [llList2String(r, 1)];
        }
    }
    if (llGetListLength(gAucKey) < 2) {
        // nobody to bid against: no sale
        aucNone();
        return;
    }
    llWhisper(0, "Auction: " + llList2String(deedRowB(space), 0) +
              "! Minimum bid L$" + (string)BID_STEP + ".");
    aucPromptNext();
}

default {
    state_entry() {
        integer h = (integer)("0x" +
                              llGetSubString((string)llGetKey(), 0, 6));
        // two under the UI dialog channel, one under the die relay
        gBankCh = -(h % 1000000000) - 3;
        gBankLsn = llListen(gBankCh, "", NULL_KEY, "");
        llListenControl(gBankLsn, FALSE);
        memSay("boot");
    }
    on_rez(integer param) { llResetScript(); }
    // auction dialog presses only; every other window stays silent
    listen(integer ch, string name, key id, string msg) {
        if (gAucSpace < 0 || ch != gBankCh) return;
        integer m = llListFindList(gAucKey, [id]);
        if (m != gAucPrompt) return;
        llListenControl(gBankLsn, FALSE);
        integer next = gAucBid + BID_STEP;
        if (msg == "Bid") {
            if (cashOfB(id) < next) {
                llWhisper(0, llList2String(gAucName, m) +
                          " cannot afford L$" + (string)next +
                          " and passes.");
                aucDrop(m);
            } else {
                gAucBid = next;
                gAucWho = m;
                llWhisper(0, llList2String(gAucName, m) + " bids L$" +
                          (string)next + ".");
            }
        } else if (msg == "Pass") {
            llWhisper(0, llList2String(gAucName, m) + " passes.");
            aucDrop(m);
        } else return;
        gAucPrompt = -1;
        aucPromptNext();
    }
    link_message(integer sender, integer num, string str, key id) {
        if (num != 7405) return;
        list f = llParseString2List(str, ["|"], []);
        string verb = llList2String(f, 0);
        if (verb == "DRAW")
            doDraw(llList2String(f, 1), (key)llList2String(f, 2));
        else if (verb == "STATUS") doStatus();
        else if (verb == "DEEDS") doDeeds((key)llList2String(f, 1));
        else if (verb == "DUMP") doDump();
        else if (verb == "AUCT") aucStart((integer)llList2String(f, 1));
        else if (verb == "AUCTSTOP") aucAbort();
    }
    // auction prompt countdown: zero is a pass
    timer() {
        if (gAucSpace < 0) return;
        if (gAucTick > 0) {
            gAucTick--;
            if (gAucTick == 0) {
                integer m = gAucPrompt;
                if (m >= 0 && m < llGetListLength(gAucKey)) {
                    llWhisper(0, llList2String(gAucName, m) +
                              " ran out of time and passes.");
                    aucDrop(m);
                }
                gAucPrompt = -1;
                aucPromptNext();
            }
        }
    }
}
