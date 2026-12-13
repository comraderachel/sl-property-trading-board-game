// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - GAME ENGINE  v0.9.15
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// Root-prim script "Board Code": game rules and state machine only.
// Player rows are strided x6 in the "players" linkset key
// (key,name,cash,space,jailLeft,alive); "cur" is a flat base index,
// always a multiple of 6. Deed rows (keys deed0..deed39) are
// name|type|price|group, type 0=prop 1=railroad 2=utility; the
// own/houses CSVs store engine LIST indices. The ordering roll and
// rent pricing live in the banker (memory); this script keeps the
// apply path. Banker results (EV|ORDERED/RENT/AUCW/AUCN on 7404) run
// before the turn gate; gAuctWait/gRentWait kill stale replies.
// Channels: 7401 engine->renderer (SYNCR/DICEROLL/RSTART/POOFALL/
// RELOAD/CALSHOW), 7402 renderer->engine (RQ), 7403 engine->data
// (SAYC/TELLC/OWNC/DLG/MMAIN/SYNC/CARDW/TICK), 7404 ->engine
// (EV|sem|key|arg, TOUCH, SYNCQ), 7405 engine->banker (DRAW/STATUS/
// DEEDS/DUMP/AUCT/AUCTSTOP/ORDER/RENT). Deck prims are the two child
// prims named *Fate* / *Fund*; Die/Pebble/Marker objects temp-rez
// from the root inventory. No `continue`, no forward references.
// v0.9.15: banker detection is name-tolerant (any script with
// "banker" in its inventory name counts), so a renamed Board Banker
// script is still found; BUY and AUCW now syncR() so the renderer
// re-reads the own key and owner bars appear on purchase. v0.9.14:
// header notes summarized, no functional changes. Full changelog:
// repo commit history and the project canvas.
// ============================================================================

integer MIN_PLAYERS   = 2;
integer MAX_PLAYERS   = 4;
integer START_MONEY   = 1500;
integer GO_SALARY     = 200;
integer JAIL_FINE     = 50;
integer JAIL_TURNS    = 3;
integer TURN_TIMEOUT  = 120;     // seconds before a turn auto-passes (0 = off)
// All display tunables (temp refresh cycle, pebble flush height, dice
// spots, house/hotel tints, seat colors) live in the RENDERER script;
// this script only decides WHAT to show, not where or how.

// space type codes in the deed table below
integer T_PROP    = 0;   // property (color group)
integer T_RAIL    = 1;   // railroad
integer T_UTIL    = 2;   // utility
integer T_CHANCE  = 3;
integer T_CHEST   = 4;
integer T_TAX     = 5;
integer T_GO      = 6;
integer T_JAIL    = 7;   // just visiting / jail
integer T_GOTOJAIL= 8;
integer T_PARK    = 9;   // free camping

// ---------- runtime state ----------------------------------------------------
list   gPlayers;       // strided x6: key, name, money, space, jailLeft, alive(1/0)
integer gCur = 0;      // row index of current player
integer gInGame = FALSE;
integer gTurnTick = 0;
list   gOwnership;    // spaceIdx|playerRow pairs
list   gHouses;        // spaceIdx|count pairs
integer gDie1 = -1; integer gDie2 = -1;  // last dice VALUES (objects: renderer)
integer gDoublesCount = 0;
list   gOrder;        // seat numbers in turn order, set by orderRoll

// card draws: the data script owns the whole pending-card
// interaction since v0.9.10 (deck routing, gates, the timeout draw);
// the engine only hands over the landing as CARDW and the timer as
// TICK, and applies the returned effect as EV|CARD.
integer gAuctWait = 0;              // space + 1 while an auction runs
integer gRentWait = 0;               // space + 1 while the banker prices rent

// ---------- persistence (linkset data survives reset + region restart) ------
string playersCsv() {
    string s = "";
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6) {
        s += llList2String(gPlayers,i) + "," + llList2String(gPlayers,i+1) + "," +
             (string)llList2Integer(gPlayers,i+2) + "," + (string)llList2Integer(gPlayers,i+3) + "," +
             (string)llList2Integer(gPlayers,i+4) + "," + (string)llList2Integer(gPlayers,i+5) + ";";
    }
    return s;
}
// "a,b;a,b;" text for a flat integer-pairs list (ownership, houses)
string csvPairs(list l) {
    string s = "";
    integer i;
    for (i = 0; i < llGetListLength(l); i += 2)
        s += (string)llList2Integer(l,i) + "," +
             (string)llList2Integer(l,i+1) + ";";
    return s;
}
// "a,b;a,b;" text back into a flat integer-pairs list
list parsePairs(string s) {
    list out = [];
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        list f = llParseString2List(llList2String(rows, i), [","], []);
        if (llGetListLength(f) == 2)
            out += [llList2Integer(f,0), llList2Integer(f,1)];
    }
    return out;
}
saveState() {
    llLinksetDataWrite("players", playersCsv());
    llLinksetDataWrite("cur", (string)gCur);
    llLinksetDataWrite("ingame", (string)gInGame);
    llLinksetDataWrite("own", csvPairs(gOwnership));
    llLinksetDataWrite("houses", csvPairs(gHouses));
    llLinksetDataWrite("dice", (string)gDie1 + "," + (string)gDie2);
    llLinksetDataWrite("order", llDumpList2String(gOrder, ","));
}
// seats csv ("0,2,1,3") -> list of seat numbers; an empty or absent
// csv gives an empty list. Shared by loadState (the persisted
// order) and applyOrder (the banker's ORDERED reply)
list orderFromCsv(string csv) {
    list ord = [];
    list ov = llParseString2List(csv, [","], []);
    integer i;
    for (i = 0; i < llGetListLength(ov); i++)
        ord += [(integer)llList2String(ov, i)];
    return ord;
}
loadState() {
    gPlayers = []; gOwnership = []; gHouses = [];
    string s = llLinksetDataRead("players");
    if (s == "") return;
    list rows = llParseString2List(s, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(rows); i++) {
        string r = llList2String(rows, i);
        if (r != "") {
            list f = llParseString2List(r, [","], []);
            if (llGetListLength(f) == 6)
                gPlayers += [(key)llList2String(f,0), llList2String(f,1),
                             llList2Integer(f,2), llList2Integer(f,3),
                             llList2Integer(f,4), llList2Integer(f,5)];
        }
    }
    gCur = (integer)llLinksetDataRead("cur");
    gInGame = (integer)llLinksetDataRead("ingame");
    gOwnership = parsePairs(llLinksetDataRead("own"));
    gHouses = parsePairs(llLinksetDataRead("houses"));
    list dv = llParseString2List(llLinksetDataRead("dice"), [","], []);
    gDie1 = llList2Integer(dv, 0);
    gDie2 = llList2Integer(dv, 1);
    gOrder = orderFromCsv(llLinksetDataRead("order"));
    if (llGetListLength(gOrder) != llGetListLength(gPlayers) / 6) {
        gOrder = [];   // no order yet or stale: fall back to seat order
        for (i = 0; i < llGetListLength(gPlayers) / 6; i++) gOrder += [i];
    }
}

// ---------- small helpers (defined before first use) ------------------------
integer playerCount() { return llGetListLength(gPlayers) / 6; }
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

integer findPlayer(key id) {
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Key(gPlayers, i) == id) return i;
    return -1;
}
integer ownerOf(integer space) {
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2)
        if (llList2Integer(gOwnership, i) == space) return llList2Integer(gOwnership, i+1);
    return -1;
}
// ---------- deed table readers (data lives in linkset data) -----------------
// The "Board Data" script seeds deed0..deed39 as "name|type|price|group".
// Reading one row on demand keeps the 64 KB script budget free of a
// 160-element parsed table (in Mono every list string costs 18 bytes
// plus 2 per character, so the old flat table was ~7 KB of heap).
string deedRow(integer space) {
    return llLinksetDataRead("deed" + (string)space);
}
string deedName(integer space) {
    return llList2String(llParseString2List(deedRow(space), ["|"], []), 0);
}
integer deedInt(integer space, integer field) {
    // field 1 = type, 2 = price, 3 = group
    return llList2Integer(llParseString2List(deedRow(space), ["|"], []), field);
}
integer housesOn(integer space) {
    integer i;
    for (i = 0; i < llGetListLength(gHouses); i += 2)
        if (llList2Integer(gHouses, i) == space) return llList2Integer(gHouses, i+1);
    return 0;
}
setHouses(integer space, integer n) {
    integer i;
    for (i = 0; i < llGetListLength(gHouses); i += 2) {
        if (llList2Integer(gHouses, i) == space) {
            if (n <= 0) gHouses = llDeleteSubList(gHouses, i, i+1);
            else gHouses = llListReplaceList(gHouses, [n], i+1, i+1);
            return;
        }
    }
    if (n > 0) gHouses += [space, n];
}

// ---------- UI bridge (the Board UI script owns all chat/dialog I/O) ---------
// Every piece of player-facing text, every dialog and every touch goes
// through the UI script: it holds the listens (dialog channel + owner
// admin channel), shows the dialogs and relays raw input back as one
// line commands. This script keeps every decision, including WHICH
// dialog to show and what each button means.
// the game title shown in menus and the ready whisper: the "title"
// linkset key (seeded from the notecard) or, before it exists,
// num 7403 = engine to UI, num 7404 = UI to engine.
sendU(string cmd) {
    llMessageLinked(LINK_THIS, 7403, cmd, "");
}
// num 7405 = engine to banker (cards, status, deeds, dump, auctions)
sendB(string cmd) {
    llMessageLinked(LINK_THIS, 7405, cmd, "");
}
// the data script's tail() parser reads fields by index, so a
// trailing empty arg field is identical to no arg field
sayC(string c, string a) {
    sendU("SAYC|" + c + "|" + a);
}
tellC(key id, string c, string a) {
    if (id == NULL_KEY) return;
    sendU("TELLC|" + (string)id + "|" + c + "|" + a);
}
ownC(string c, string a) {
    sendU("OWNC|" + c + "|" + a);
}
// free-memory checkpoint at major state changes (owner-only debug
// aid); same "MEM <tag> <bytes>" format as the boot/ready lines
memSay(string tag) {
    llOwnerSay("MEM eng " + tag + " " + (string)llGetFreeMemory());
}
// show a dialog: the UI arms its dialog listen, shows the buttons and
// interprets the press itself (engine-initiated windows: join, buy,
// seat); ctx tells the UI which window it is
uDialog(string ctx, key id, string text) {
    sendU("DLG|" + ctx + "|" + (string)id + "|" + text);
}
// tell the UI to re-read the state mirror (players, current row,
// in-game flag) from the linkset keys; callers save state first, so
// the keys are current
sendSync() {
    sendU("SYNC");
}
// open a player's main (or jail) window with the live money and jail
// count, so the window is never stale
sendMMain(key id, integer pRow) {
    sendU("MMAIN|" + (string)id + "|" +
          (string)llList2Integer(gPlayers, pRow+2) + "|" +
          (string)llList2Integer(gPlayers, pRow+4));
}

// ---------- renderer commands (the Renderer script owns all display) --------
// One-line commands over llMessageLinked: the renderer rezzes and moves
// the temp dice, pebbles and markers, runs the 45 s refresh cycle and
// binds the objects. num 7401 = renderer commands, num 7402 = the
// renderer asking for a re-render after its own reset.
sendR(string cmd) {
    llMessageLinked(LINK_THIS, 7401, cmd, "");
}
// persist state, then tell the renderer to re-read the linkset keys
// and re-render (the display is fully state-driven since v0.9.0)
syncR() {
    saveState();
    sendR("SYNCR");
}
// re-render a running game: used on resume, on game start and when the
// renderer asks after its own reset
resendRenders() {
    sendR("SYNCR");
    sendR("RSTART");
}
rollDice() {
    gDie1 = 1 + (integer)llFrand(6.0);
    gDie2 = 1 + (integer)llFrand(6.0);
    sendR("DICEROLL|" + (string)gDie1 + "|" + (string)gDie2);
}

integer spend(integer pRow, integer amt) {
    integer cash = llList2Integer(gPlayers, pRow+2);
    if (cash < amt) return FALSE;
    gPlayers = llListReplaceList(gPlayers, [cash - amt], pRow+2, pRow+2);
    return TRUE;
}
earn(integer pRow, integer amt) {
    integer cash = llList2Integer(gPlayers, pRow+2);
    gPlayers = llListReplaceList(gPlayers, [cash + amt], pRow+2, pRow+2);
}

// ---------- game flow -------------------------------------------------------
beginTurn() {
    integer pRow = gCur;
    key pid = llList2Key(gPlayers, pRow);
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    sayC("turn", llList2String(gPlayers, pRow+1));
    if (jailLeft > 0)
        tellC(pid, "injail", (string)jailLeft);
    else
        tellC(pid, "yourturn", "");
    if (gInGame) {
        if (TURN_TIMEOUT > 0) gTurnTick = TURN_TIMEOUT;
        llSetTimerEvent(1.0);   // heartbeat: drives the turn timeout
    }
    saveState();
    sendSync();
    // v0.9.6: the window pops on its own so the player notices their
    // turn even without reading chat; touching the board re-opens it
    sendMMain(pid, pRow);
    memSay("turn");
}
endTurn() {
    // a turn cannot end under a live auction (Leave, bankruptcy):
    // kill it first so its dialogs and its AUCW/AUCN answer arrive dead
    if (gAuctWait > 0) {
        gAuctWait = 0;
        sendB("AUCTSTOP");
    }
    gRentWait = 0;   // a stale rent price dies with the turn
    integer pRow = gCur;
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    if (jailLeft > 0)
        gPlayers = llListReplaceList(gPlayers, [jailLeft - 1], pRow+4, pRow+4);
    // v0.9.12: the turn advances in gOrder (the start-roll order),
    // not plain seat order; loadState and orderRoll always fill it
    integer oi = llListFindList(gOrder, [gCur / 6]);
    integer tries = 0;
    do {
        oi++;
        if (oi >= llGetListLength(gOrder)) oi = 0;
        gCur = llList2Integer(gOrder, oi) * 6;
        tries++;
    } while (llList2Integer(gPlayers, gCur+5) == 0 && tries <= playerCount());
    gDoublesCount = 0;
    beginTurn();
}

// wipe the six game-state linkset keys; the deed/deck/coords table keys
// are not game state and stay. Shared by End Game and owner Reset.
clearKeys() {
    llLinksetDataDelete("players"); llLinksetDataDelete("own");
    llLinksetDataDelete("houses"); llLinksetDataDelete("ingame");
    llLinksetDataDelete("cur"); llLinksetDataDelete("dice");
    llLinksetDataDelete("order");
}

endGame() {
    integer i; integer winner = -1;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) winner = i;
    if (winner >= 0)
        sayC("gameover", llList2String(gPlayers, winner+1));
    // v0.9.5: a finished game leaves NOTHING behind. The player lists
    // are wiped in RAM and every game-state key is deleted, so a fresh
    // board starts empty (v0.9.4 left the seated players in the keys,
    // so a reset board still acted like they were joined).
    gPlayers = []; gOwnership = []; gHouses = [];
    gCur = 0;
    gInGame = FALSE;
    gAuctWait = 0;
    gRentWait = 0;
    sendB("AUCTSTOP");              // kill a running auction
    clearKeys();
    sendSync();                 // UI mirror re-reads the now-empty keys
    sendR("POOFALL");           // renderer sweeps dice, pebbles and markers
    llSetTimerEvent(0.0);
    sayC("newgame", "");
    memSay("end");
}

// how many players are still alive
integer aliveCount() {
    integer n = 0;
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) n++;
    return n;
}
// shared by bankruptcy (a debt could not be paid) and mid-game leave
// (forfeit): the player dies, the deeds go unowned, their houses
// return to the bank, and the game ends or the turn passes
dropPlayer(integer pRow, string code) {
    key pid = llList2Key(gPlayers, pRow);
    sayC(code, llList2String(gPlayers, pRow+1));
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2) {
        if (llList2Integer(gOwnership, i+1) == pRow) {
            setHouses(llList2Integer(gOwnership, i), 0);
            gOwnership = llListReplaceList(gOwnership, [-1], i+1, i+1);
        }
    }
    gPlayers = llListReplaceList(gPlayers, [0], pRow+5, pRow+5);
    tellC(pid, "luck", "");
    syncR();   // persist and re-render the freed houses and pebbles
    if (aliveCount() <= 1) { endGame(); return; }
    if (gCur == pRow) endTurn();
}

// hand an unowned space to the banker's auction machine. The banker
// returns EV|AUCW (sold) or EV|AUCN (no sale) and the turn ends there;
// gAuctWait holds the space and pauses the turn timeout meanwhile.
// Without a banker, or with nobody to bid against, the turn just ends.
startAuction(integer space) {
    // the banker script runs the auction; without it (or with nobody
    // to bid against) the turn just ends
    if (!hasBanker() || aliveCount() <= 1) {
        endTurn();
        return;
    }
    gAuctWait = space + 1;
    sendB("AUCT|" + (string)space);
}
// send a player to jail: park them on space 10 with the jail
// counter and re-render
toJail(integer pRow) {
    gPlayers = llListReplaceList(gPlayers, [10, JAIL_TURNS], pRow+3, pRow+4);
    syncR();
}
landOn(integer pRow, integer space, integer roll) {
    key pid = llList2Key(gPlayers, pRow);
    string nm = llList2String(gPlayers, pRow+1);
    string nmS = deedName(space);
    integer type = deedInt(space, 1);
    integer price = deedInt(space, 2);
    sayC("lands", nm + "|" + nmS);
    if (type == T_CHANCE || type == T_CHEST) {
        // the data script owns the pending-card interaction from here
        sendU("CARDW|" + (string)type + "|" + (string)pid);
        return;
    }
    if (type == T_TAX) {
        if (!spend(pRow, price)) { dropPlayer(pRow, "bankrupt"); return; }
        sayC("tax", nm + "|" + (string)price);
        endTurn(); return;
    }
    if (type == T_GOTOJAIL) {
        toJail(pRow);
        sayC("gotojail", "");
        endTurn(); return;
    }
    if (type == T_PARK || type == T_GO || type == T_JAIL) { endTurn(); return; }
    integer owner = ownerOf(space);
    if (owner < 0) {
        if (llList2Integer(gPlayers, pRow+2) >= price) {
            tellC(pid, "forsale", nmS + "|" + (string)price);
            uDialog("buy", pid, nmS + "," + (string)price);
        } else {
            sayC("noafford", nm + "|" + nmS);
            saveState();
            startAuction(space);
        }
        return;
    }
    if (owner == pRow) { endTurn(); return; }
    // the banker prices the rent (v0.9.13 offload; it reads the
    // same deed/own/houses keys). The payer is the current player;
    // the EV|RENT reply charges and ends the turn, and gRentWait
    // kills stale replies after a forfeit or a reset
    gRentWait = space + 1;
    sendB("RENT|" + (string)space + "|" + (string)roll);
}

// set the player's new space, move the pebble, persist, resolve the
// landing (shared by the goto / back-3 / nearest-railroad card effects)
moveLand(integer pRow, integer space) {
    gPlayers = llListReplaceList(gPlayers, [space], pRow+3, pRow+3);
    syncR();
    landOn(pRow, space, 0);
}

// card effects, applied when the Board UI script returns a drawn card
// as EV|CARD; landing effects call landOn directly (defined above),
// every other effect ends the turn here
applyCard(integer pRow, string eff) {
    if (llStringLength(eff) < 3) { endTurn(); return; }
    string verb = llGetSubString(eff, 0, 2);
    integer arg = (integer)llDeleteSubString(eff, 0, 2);
    if (verb == "pay") {
        if (!spend(pRow, arg)) { dropPlayer(pRow, "bankrupt"); return; }
        sayC("pays", llList2String(gPlayers,pRow+1) + "|" + (string)arg);
    } else if (verb == "get") {
        earn(pRow, arg);
        sayC("collects", llList2String(gPlayers,pRow+1) + "|" + (string)arg);
    } else if (verb == "got") { // goto
        moveLand(pRow, arg);
        return;
    } else if (verb == "jai") {
        toJail(pRow);
        sayC("sentjail", "");
    } else if (verb == "bac") { // back3
        integer sp = llList2Integer(gPlayers, pRow+3) - 3;
        if (sp < 0) sp += 40;
        moveLand(pRow, sp);
        return;
    } else if (verb == "nex") { // nearest railroad
        integer sp = llList2Integer(gPlayers, pRow+3);
        integer k;
        integer found = 0;
        for (k = 1; k <= 40 && found == 0; k++) {
            integer cand = (sp + k) % 40;
            if (deedInt(cand, 1) == T_RAIL) {
                found = 1;
                moveLand(pRow, cand);
            }
        }
        if (found == 0) endTurn();
        return;
    }
    endTurn();
}

doRoll(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    if (jailLeft > 0) { tellC(pid, "jailfirst", ""); return; }
    rollDice();
    integer d1 = gDie1;
    integer d2 = gDie2;
    sayC("rolls", llList2String(gPlayers, pRow+1) + "|" +
         (string)d1 + "|" + (string)d2);
    if (d1 == d2) {
        gDoublesCount++;
        if (gDoublesCount >= 3) {
            sayC("doubles", "");
            toJail(pRow);
            gDoublesCount = 0;
            endTurn(); return;
        }
    } else gDoublesCount = 0;
    integer sp = llList2Integer(gPlayers, pRow+3) + d1 + d2;
    if (sp >= 40) {
        sp -= 40;
        earn(pRow, GO_SALARY);
        sayC("go", llList2String(gPlayers, pRow+1) + "|" + (string)GO_SALARY);
    }
    gPlayers = llListReplaceList(gPlayers, [sp], pRow+3, pRow+3);
    syncR();
    landOn(pRow, sp, d1 + d2);
}

// the UI's build window already lists only eligible spaces (full
// group owned, even build, under 5 houses); this only guards the two
// money limits and applies the build
buildHouse(integer pRow, integer space) {
    key pid = llList2Key(gPlayers, pRow);
    integer h = housesOn(space);
    integer cost = deedInt(space, 2) / 2; // PLACEHOLDER house cost
    if (h >= 5) { tellC(pid, "hashotel", ""); return; }
    if (!spend(pRow, cost)) { tellC(pid, "nomoney", ""); return; }
    setHouses(space, h + 1);
    sayC("builds", llList2String(gPlayers, pRow+1) + "|" +
         deedName(space) + "|" + (string)cost);
    syncR();
}

// plain seat order csv ("0,1,2"), the no-banker fallback
string seatCsv() {
    string s = "";
    integer i;
    for (i = 0; i < playerCount(); i++) {
        if (i) s += ",";
        s += (string)i;
    }
    return s;
}

// apply the banker's ORDERED reply (arg = csv|lastd1|lastd2): set
// the turn order, persist, render and open the first turn. The
// last dice values keep the "dice" mirror in step with the faces
// the dice are already showing. A malformed csv (wrong count) is
// ignored, so the game waits for a valid reply
applyOrder(string arg) {
    list f = llParseString2List(arg, ["|"], []);
    gOrder = orderFromCsv(llList2String(f, 0));
    if (llGetListLength(gOrder) != playerCount()) return;
    if (llGetListLength(f) >= 3) {
        gDie1 = llList2Integer(f, 1);
        gDie2 = llList2Integer(f, 2);
    }
    saveState();
    resendRenders();   // renderer re-reads state and rezzes pebbles
    gCur = llList2Integer(gOrder, 0) * 6;
    beginTurn();
}

// start the game: the banker rolls for start order (ORDER on 7405,
// its EV|ORDERED reply opens the first turn); with no banker the
// seats play in join order, as before v0.9.12
startGame() {
    if (gInGame) return;   // a stale Start press cannot re-init a game
    if (playerCount() < MIN_PLAYERS) {
        sayC("needplayers", "");
        return;
    }
    gInGame = TRUE;
    llLinksetDataWrite("ingame", "1");
    sayC("begins", (string)START_MONEY);
    saveState();   // the banker reads the names from the players key
    if (!hasBanker())
        applyOrder(seatCsv());
    else sendB("ORDER");
}

// owner "Reset": wipes the game-state keys only; the table keys stay
doReset() {
    sendB("AUCTSTOP");              // kill a running auction
    clearKeys();
    ownC("cleared", "");
    llResetScript();
}

// ---------- UI input handlers (relay targets for num 7404) -------------------
// The Board UI script forwards every dialog button press and every
// touch here. The owner MENU itself is built by the UI script since
// v0.9.1 (it owns all dialogs); only the actions that change engine
// state arrive here as EV|OMEM.
// semantic events from the UI (EV|sem|key|arg): the UI interpreted its
// own window, the engine validates against live state and decides
uEvent(key id, string sem, string arg) {
    if (sem == "START") {
        if (!gInGame) startGame();
        return;
    }
    // the banker's ordering-roll result (arg = csv|lastd1|lastd2)
    if (sem == "ORDERED") {
        if (gInGame) applyOrder(arg);
        return;
    }
    if (sem == "OMEM") {
        if (id != llGetOwner()) return;
        if (arg == "Free Memory")
            ownC("freemem", (string)llGetFreeMemory());
        else if (arg == "Dice Test") {
            rollDice();
            sayC("dicetest", (string)gDie1 + "|" + (string)gDie2);
        } else if (arg == "End Game") {
            if (gInGame) endGame();
            else ownC("nogame", "");
        } else if (arg == "Reset") doReset();
        return;
    }
    // a drawn card's effect returns from the Board UI script (DRAW)
    if (sem == "CARD") {
        integer r = findPlayer(id);
        if (r >= 0 && gInGame) applyCard(r, arg);
        return;
    }
    // leaving the table: before the game it frees the seat; during a
    // game it is a forfeit (deeds and houses return to the bank)
    if (sem == "LEAVE") {
        integer r = findPlayer(id);
        if (r < 0) return;
        if (!gInGame) {
            sayC("leaves", llList2String(gPlayers, r+1));
            gPlayers = llDeleteSubList(gPlayers, r, r+5);
            saveState();
            sendSync();
            return;
        }
        if (llList2Integer(gPlayers, r+5) != 0) dropPlayer(r, "forfeits");
        return;
    }
    // the data script's turn-timeout answer: no card was pending, so
    // the turn passes (a pending card never reaches here; its draw
    // resolves the turn through EV|CARD instead)
    if (sem == "TIMEOUT") {
        if (gInGame) endTurn();
        return;
    }
    // banker results (auction sale / no sale / rent price). These
    // are not the toucher's actions - the auction winner is often
    // another player - so they run BEFORE the turn gate; the wait
    // flags kill anything stale (forfeit, reset, next turn)
    if (sem == "AUCW") {
        if (gAuctWait == 0) return;
        integer aSpace = gAuctWait - 1;
        integer aAmt = (integer)llList2String(
            llParseString2List(arg, ["|"], []), 1);
        integer aRow = findPlayer(id);
        gAuctWait = 0;
        // spend() re-validates the price, so a stale or forged
        // result just settles as "no sale"
        if (aAmt > 0 && aRow >= 0 && spend(aRow, aAmt)) {
            gOwnership += [aSpace, aRow];
            sayC("aucbuys", llList2String(gPlayers, aRow+1) + "|" +
                 deedName(aSpace) + "|" + (string)aAmt);
            syncR();   // persist own + re-render so the owner bar appears
        } else sayC("aucnone", deedName(aSpace));
        endTurn();
        return;
    }
    if (sem == "AUCN") {
        if (gAuctWait == 0) return;
        integer aSp2 = (integer)arg;
        gAuctWait = 0;
        sayC("aucnone", deedName(aSp2));
        endTurn();
        return;
    }
    // the banker's rent price (arg = amount|ownerRow); the payer is
    // the current player, gRentWait kills stale replies
    if (sem == "RENT") {
        if (gRentWait == 0) return;
        gRentWait = 0;
        list rf = llParseString2List(arg, ["|"], []);
        integer rAmt = llList2Integer(rf, 0);
        integer rOwner = llList2Integer(rf, 1);
        if (rAmt <= 0 || rOwner < 0) { endTurn(); return; }
        if (!spend(gCur, rAmt)) { dropPlayer(gCur, "bankrupt"); return; }
        earn(rOwner, rAmt);
        sayC("rent", llList2String(gPlayers, gCur+1) + "|" +
             (string)rAmt + "|" + llList2String(gPlayers, rOwner+1));
        endTurn();
        return;
    }
    integer pRow = findPlayer(id);
    if (pRow < 0 || !gInGame || pRow != gCur) {
        if (pRow >= 0) tellC(id, "notturn", "");
        return;
    }
    if (sem == "ROLL") doRoll(pRow);
    else if (sem == "STATUS") {
        sendB("STATUS|" + (string)id);
        sendMMain(id, pRow);
    }
    else if (sem == "BUY") {
        integer space = llList2Integer(gPlayers, pRow+3);
        integer price = deedInt(space, 2);
        if (spend(pRow, price)) {
            gOwnership += [space, pRow];
            sayC("buys", llList2String(gPlayers, pRow+1) + "|" +
                 deedName(space));
            syncR();   // persist own + re-render so the owner bar appears
            endTurn();
        } else { tellC(id, "cantafford", ""); endTurn(); }
    }
    else if (sem == "PASS")
        startAuction(llList2Integer(gPlayers, pRow+3));
    else if (sem == "JAILPAY") {
        if (spend(pRow, JAIL_FINE)) {
            gPlayers = llListReplaceList(gPlayers, [0], pRow+4, pRow+4);
            sayC("leavesjail", llList2String(gPlayers, pRow+1));
            saveState(); doRoll(pRow);
        } else tellC(id, "nomoney", "");
    }
    else if (sem == "JAILROLL") {
        rollDice();
        sayC("jailroll", (string)gDie1 + "|" + (string)gDie2);
        if (gDie1 == gDie2) {
            gPlayers = llListReplaceList(gPlayers, [0], pRow+4, pRow+4);
            doRoll(pRow);
        } else { sayC("nodoubles", ""); endTurn(); }
    }
    else if (sem == "BUILD") buildHouse(pRow, (integer)arg);
}
// touch relay (the data script routes the deck prims and the whole
// pending-card interaction since v0.9.10; this is purely game routing)
uTouch(key id) {
    if (gInGame) {
        integer pRow = findPlayer(id);
        if (pRow < 0) { tellC(id, "inprogress", ""); return; }
        if (llList2Integer(gPlayers, pRow+5) == 0) {
            tellC(id, "eliminated", "");
            return;
        }
        if (pRow != gCur) {
            // v0.9.6: out of turn, but the Leave option stays reachable
            uDialog("wait", id, llList2String(gPlayers, gCur+1));
            return;
        }
        sendMMain(id, pRow);
    } else {
        if (findPlayer(id) >= 0) {
            // seated, no game yet: the seat window (Leave / Start, more
            // choices can be added later)
            uDialog("seat", id, "");
            return;
        }
        if (playerCount() >= MAX_PLAYERS) {
            tellC(id, "full", "");
            return;
        }
        gPlayers += [id, llKey2Name(id), START_MONEY, 0, 0, 1];
        sayC("joins", llKey2Name(id) + "|" + (string)playerCount());
        // seat index = row / 6, the same index the renderer tints
        // the pebble with; the data script turns it into a public
        // "<name> has the X pebble." whisper
        sayC("seatcolor", llKey2Name(id) + "|" +
             (string)(llGetListLength(gPlayers) / 6 - 1));
        saveState();   // persist seated players (the UI reads the keys)
        sendSync();
        if (playerCount() >= MIN_PLAYERS)
            uDialog("join", id, "");
    }
}

// ---------- boot (waits for the Board Data script's tables) ------------------
// The tables live in linkset data, seeded by the "Board Data" script.
// This runs once they are present; state_entry and timer() just poll.
integer gBooted = FALSE;
tryBoot() {
    if (gBooted) return;
    gBooted = TRUE;
    // the Board UI script owns the dialog channel (same object-key
    // formula in its own script); the engine never listens
    loadState();
    // the game rezzes these from inventory; warn early if missing
    list inv = ["Die", "nodie", "Player Pebble", "nopebble",
                "Marker", "nomarker"];
    integer i;
    for (i = 0; i < 6; i += 2)
        if (llGetInventoryType(llList2String(inv, i)) != INVENTORY_OBJECT)
            ownC(llList2String(inv, i + 1), "");
    // resume a persisted game: renderer re-renders every temp object
    if (gInGame) {
        sayC("resume", "");
        resendRenders();
        beginTurn();
    }
    // the boot poll timer stops here; the game re-arms it when needed
    if (!gInGame) llSetTimerEvent(0.0);
    sendSync();
    sayC("ready", "");
    memSay("ready");
}

// ---------- default ---------------------------------------------------------
default {
    state_entry() {
        // free-memory checkpoint right at the start: this number is the
        // compiled script's budget after globals, before any work
        memSay("boot");
        if (deedRow(39) != "") tryBoot();
        else {
            ownC("waiting", "");
            llSetTimerEvent(0.5);
        }
    }
    on_rez(integer p) { llResetScript(); }
    // renderer re-render request (num 7402) and UI input relay (7404)
    link_message(integer src, integer num, string str, key id) {
        if (num == 7402 && gBooted && gInGame) {
            resendRenders();
            return;
        }
        if (num == 7404 && gBooted) {
            list f = llParseString2List(str, ["|"], []);
            string verb = llList2String(f, 0);
            if (verb == "EV")
                uEvent((key)llList2String(f, 2), llList2String(f, 1),
                       llList2String(f, 3));
            else if (verb == "TOUCH")
                uTouch((key)llList2String(f, 2));
            else if (verb == "SYNCQ") sendSync();
        }
    }
    timer() {
        // boot poll: waiting for the Board Data script's tables
        if (!gBooted) {
            if (deedRow(39) != "") tryBoot();
            return;
        }
        if (gInGame && TURN_TIMEOUT > 0 && gTurnTick > 0 &&
            gAuctWait == 0) {
            gTurnTick--;
            // the data script owns the pending-card state, so it
            // decides what a timeout means: draw the stalled card
            // (the returning EV|CARD ends the turn) or pass the turn
            if (gTurnTick == 0) sendU("TICK");
        }
    }
}
