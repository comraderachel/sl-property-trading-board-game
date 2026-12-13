// ============================================================================
// SECOND LIFE PROPERTY TRADING BOARD GAME - GAME ENGINE  v0.9.8
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
// The script is MPL-2.0 and must remain full permission and source-visible
// if you redistribute it.
// v0.9.8: relicensed to MPL-2.0 (was GPL-3.0) and retitled from the
// Luskwood Board instance name to the generic game name. No
// functional changes.

// v0.9.7: the banker split. Card draws, Status, Deeds, Dump State
// and the new property auctions move to the Board Banker script
// (num 7405); the engine keeps only the rules: passing on or being
// unable to afford an unowned property starts an auction among the
// alive players (L$10 bid steps, 30 s prompt windows, the turn
// timeout pauses while gAuctWait holds), and EV|AUCW / EV|AUCN
// settle the sale. End Game and Reset also send AUCTSTOP.
// v0.9.6: the current player's window pops automatically at
// turn start, touching the board out of turn opens a wait
// window with a Leave option, Leave during a game forfeits
// (deeds and houses return to the bank), joiners are told
// their pebble color, and the dice are clickable (the die
// relays the touch through the data script as EV|ROLL).
// v0.9.5: End Game fully clears the game-state linkset keys
// (players, own, houses, cur, dice, ingame) and the in-memory
// player lists, then sends SYNC so the UI mirror empties; it
// used to leave the seated players in the keys and in RAM, so
// a reset board still acted like the old players were joined.
// End Game and owner Reset share one clearKeys() helper.
// v0.9.4: audit pass. SYNC is now a bare verb (the UI re-reads the
// players/cur/ingame linkset keys itself), the TOUCH relay dropped
// the unused position field, seated players persist at join time and
// the contract comments match the v0.9.3 dialog change.
// v0.9.3: dialog BUTTONS no longer travel over the link message. The
// engine sends only DLG|ctx|id|text and the UI script owns the button
// sets (it already owned the window titles). This removes the button
// transport that failed in world (dialogs rendered with an empty
// button list and the viewer fell back to a single OK button).
// FITS THE 64 KB BUDGET: cards are drawn by the Board UI script (it
// picks the card, whispers it and sends the effect back as EV|CARD),
// and the pending-action pump is gone: the engine calls landOn
// directly. Measured in world: the stripped v0.6-b1 base build booted
// with 8160 bytes free, but the full v0.7.1 build still collided at
// boot, so v0.8.0 slimmed the engine: dumpState, deckNameOf and the
// even-build loop moved out (the UI script already owns all three
// jobs), the CSV pair reader/writer, the full-group rent check, the
// owned-type counts, move-and-land and the MMAIN line are each one
// shared helper now, and startGame re-renders via resendRenders.
// v0.8.0 still collided at boot, so v0.9.0 made the renderer fully
// STATE-DRIVEN: the engine persists players/houses/dice to linkset
// data and just says SYNCR; the renderer reads the keys itself,
// computes the pebble occupancy nudges and builds every display
// command. The engine no longer constructs PEBBLE, MOVE, MARKERS or
// DICESHOW lines at all.
// Goes in the ROOT prim of the board linkset.
//
// Linkset expected (3 prims):
//   Root  = board prim (this script, board texture).
//   2 child prims for the card decks, standing on the board for a
//           stacked-cards look. Their NAMES must contain "Fate" and
//           "Fund" (matched case-insensitively at startup). In play
//           they are the physical card-draw buttons: landing on Fate
//           or Community Fund prompts the player to touch that deck
//           prim, and only that prim draws the card. No other buttons
//           exist: every other touch on the linkset opens the menu.
//   The die, player piece and build markers are NOT linked: they live
//           in the root inventory as the objects "Die", "Player Pebble"
//           and "Marker". All three are TEMP-REZZED while a game runs,
//           so they never count against the parcel prim limit. The
//           region sweeps temp prims roughly a minute after rez, so the
//           renderer rebuilds them from state on a 45 s cycle.
//
// Inventory needed in the root:
//   Die                     die object, die script inside; its six pip
//                           textures sit on its six faces permanently,
//                           values are shown by rotating the prim
//   Player Pebble           player piece object, token script inside;
//                           a glass half-sphere tinted per player color
//   Marker                  the ONE build marker object (marker script
//                           inside), rezzed for every house and every
//                           hotel; the renderer tints it dark green
//                           for a house or dark red for a hotel on bind, so
//                           the object itself can stay neutral
//
// ALSO REQUIRED in this same root prim: the scripts "Board Data" and
// "Board Renderer". Each script gets its own 64 KB Mono budget; this
// engine held all four jobs before and collided at boot.
//   Board Data     seeds the game tables into LINKSET DATA (region-side
//                  storage that does not count against script memory;
//                  keys deed0..deed39, chance, chest, coords, title,
//                  jail) AND owns every listen, dialog window and piece
//                  of chat text, builds the player menus from linkset
//                  data, interprets its own windows into semantic
//                  events, relays touches and runs the calibration.
//   Board Renderer owns all rezzed objects: dice, pebbles, markers,
//                  the 45 s refresh cycle and object binding.
// Message numbers (llMessageLinked in the root prim):
//   num 7401  engine -> renderer  SYNCR (re-read players/houses/dice
//                             keys and re-render), DICEROLL, RSTART,
//                             POOFALL, RELOAD
//   num 7402  renderer -> engine  re-render request after a reset
//   num 7403  engine -> UI  SAYC|code|args, TELLC|key|code|args,
//                             OWNC|code|args (narration by code; the UI
//                             script owns every sentence template),
//                             DLG|ctx|key|data (engine window: join,
//                             buy, seat; the UI owns the title AND the
//                             buttons), MMAIN|key|money|jail (open
//                             player menu), SYNC (UI re-reads the
//                             players/cur/ingame keys for its mirror),
//                             STATUS (UI prints players from its mirror),
//                             DRAW|deck|key (UI draws that deck and
//                             returns the effect as EV|CARD)
//   num 7405  engine -> banker  DRAW|deck|key, STATUS|key,
//                             DEEDS|key, DUMP, AUCT|space, AUCTSTOP
//   num 7404  UI -> engine  EV|sem|key|arg
//                             (interpreted dialog press; sem CARD applies
//                             a drawn card's effect), TOUCH|link|key,
//                             SYNCQ (re-send the mirror)
// The engine reads table rows on demand with llLinksetDataRead and
// waits at boot until the data is present. With the UI script absent
// the engine still runs, prints MEM eng boot/MEM eng ready and plays silently
// (nobody can join); with the renderer absent the display stays dark.
//
// The engine is a CONDUCTOR: it holds state and rules only. Every
// resident-facing sentence, menu title and dialog text lives in the
// Board UI script, which renders it from the message codes below; no
// narration string is compiled into this script.
// Messaging (per design; all of it flows through the Board Data
// script, which owns the UI):
//   llWhisper   public table narration
//   llInstantMessage  private messages to one agent
//   llDialog    player actions/decisions
//
// LSL constraints respected: no `continue`, no forward references
// (helpers defined before use), no key-cast validation.
// ============================================================================

// ---------- tunables --------------------------------------------------------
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

// card-draw wait: set when a player lands on a card space; the Board UI
// script draws when the player touches the matching deck prim and the
// effect returns as EV|CARD. If TURN_TIMEOUT is 0 a stalling player can
// hold the table indefinitely, so leave the timeout on. Lost on script
// reset: the resume path skips the card.
integer DECK_NONE = 0;
integer DECK_FATE = 1;
integer DECK_FUND = 2;
integer gCardWait = DECK_NONE; integer gCardRow = 0;
integer gAuctWait = 0;              // space + 1 while an auction runs
integer gChanceLink = 0;   // deck prim link numbers (0 = not linked)
integer gChestLink  = 0;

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
}

// ---------- small helpers (defined before first use) ------------------------
integer playerCount() { return llGetListLength(gPlayers) / 6; }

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
// TRUE when pRow owns every space of the color group
integer ownsFullGroup(integer pRow, integer group) {
    integer n = 0; integer i;
    for (i = 0; i < 40; i++) {
        if (deedInt(i, 3) == group) {
            if (ownerOf(i) != pRow) return FALSE;
            n++;
        }
    }
    return n > 0;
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
integer countType(integer pRow, integer type) {
    integer n = 0; integer i;
    for (i = 0; i < 40; i++)
        if (deedInt(i, 1) == type && ownerOf(i) == pRow) n++;
    return n;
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
sayC(string c, string a) {
    if (a == "") sendU("SAYC|" + c);
    else sendU("SAYC|" + c + "|" + a);
}
tellC(key id, string c, string a) {
    if (id == NULL_KEY) return;
    if (a == "") sendU("TELLC|" + (string)id + "|" + c);
    else sendU("TELLC|" + (string)id + "|" + c + "|" + a);
}
ownC(string c, string a) {
    if (a == "") sendU("OWNC|" + c);
    else sendU("OWNC|" + c + "|" + a);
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

integer rentFor(integer space, integer roll) {
    integer pRow = ownerOf(space);
    if (pRow < 0) return 0;
    integer type = deedInt(space, 1);
    integer price = deedInt(space, 2);
    integer group = deedInt(space, 3);
    if (type == T_RAIL) {
        integer n = countType(pRow, T_RAIL);
        integer r = 25;
        if (n == 2) r = 50; else if (n == 3) r = 100; else if (n >= 4) r = 200;
        return r;
    }
    if (type == T_UTIL) {
        if (countType(pRow, T_UTIL) >= 2) return roll * 10;
        return roll * 4;
    }
    if (type != T_PROP) return 0;
    integer base = price / 10;              // PLACEHOLDER rent model
    integer h = housesOn(space);
    if (h >= 5) return base * 25;           // hotel
    if (h > 0) {
        integer mult = 1; integer k2;
        for (k2 = 0; k2 < h; k2++) mult *= 2;
        return base * mult;
    }
    if (ownsFullGroup(pRow, group)) return base * 2;
    return base;
}

// ---------- card deck buttons (the two standing card prims) ------------------
findDecks() {
    // deck prims by name substring, so any prim naming works as long as
    // it contains "fate" / "fund" (case-insensitive)
    gChanceLink = 0; gChestLink = 0;
    integer i;
    for (i = 2; i <= llGetNumberOfPrims(); i++) {
        string n = llToLower(llGetLinkName(i));
        if (llSubStringIndex(n, "fate") >= 0) gChanceLink = i;
        else if (llSubStringIndex(n, "fund") >= 0) gChestLink = i;
    }
    if (gChanceLink == 0 || gChestLink == 0)
        ownC("nodecks", "");
}
string deckKeyOf(integer d) {
    if (d == DECK_FATE) return "chance";
    return "chest";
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
    integer pRow = gCur;
    integer jailLeft = llList2Integer(gPlayers, pRow+4);
    if (jailLeft > 0)
        gPlayers = llListReplaceList(gPlayers, [jailLeft - 1], pRow+4, pRow+4);
    integer tries = 0;
    do {
        gCur += 6;
        if (gCur >= llGetListLength(gPlayers)) gCur = 0;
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
    sendB("AUCTSTOP");              // kill a running auction
    clearKeys();
    sendSync();                 // UI mirror re-reads the now-empty keys
    sendR("POOFALL");           // renderer sweeps dice, pebbles and markers
    llSetTimerEvent(0.0);
    sayC("newgame", "");
    memSay("end");
}

bankrupt(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    string nm = llList2String(gPlayers, pRow+1);
    sayC("bankrupt", nm);
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2) {
        if (llList2Integer(gOwnership, i+1) == pRow) {
            setHouses(llList2Integer(gOwnership, i), 0);
            gOwnership = llListReplaceList(gOwnership, [-1], i+1, i+1);
        }
    }
    gPlayers = llListReplaceList(gPlayers, [0], pRow+5, pRow+5);
    memSay("bankrupt");
    tellC(pid, "luck", "");
    syncR();   // persist and re-render the freed houses and pebbles
    integer alive = 0;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) alive++;
    if (alive <= 1) { endGame(); return; }
    if (gCur == pRow) { endTurn(); return; }
}

// mid-game leave: like bankrupt but nobody collects; the money returns
// to the bank, the deeds go unowned and their houses are cleared
forfeit(integer pRow) {
    key pid = llList2Key(gPlayers, pRow);
    sayC("forfeits", llList2String(gPlayers, pRow+1));
    integer i;
    for (i = 0; i < llGetListLength(gOwnership); i += 2) {
        if (llList2Integer(gOwnership, i+1) == pRow) {
            setHouses(llList2Integer(gOwnership, i), 0);
            gOwnership = llListReplaceList(gOwnership, [-1], i+1, i+1);
        }
    }
    gPlayers = llListReplaceList(gPlayers, [0], pRow+5, pRow+5);
    tellC(pid, "luck", "");
    syncR();
    integer alive = 0;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) alive++;
    if (alive <= 1) { endGame(); return; }
    if (gCur == pRow) { endTurn(); return; }
}

// is the Board Banker script present? Cards and auctions need it.
integer hasBanker() {
    return llGetInventoryType("Board Banker") == INVENTORY_SCRIPT;
}
// how many players are still alive
integer aliveCount() {
    integer n = 0;
    integer i;
    for (i = 0; i < llGetListLength(gPlayers); i += 6)
        if (llList2Integer(gPlayers, i+5) != 0) n++;
    return n;
}
// hand an unowned space to the banker's auction machine. The banker
// returns EV|AUCW (sold) or EV|AUCN (no sale) and the turn ends there;
// gAuctWait holds the space and pauses the turn timeout meanwhile.
// Without a banker, or with nobody to bid against, the turn just ends.
startAuction(integer space) {
    if (!hasBanker() || aliveCount() <= 1) {
        endTurn();
        return;
    }
    gAuctWait = space + 1;
    sendB("AUCT|" + (string)space);
}
landOn(integer pRow, integer space, integer roll) {
    key pid = llList2Key(gPlayers, pRow);
    string nm = llList2String(gPlayers, pRow+1);
    string nmS = deedName(space);
    integer type = deedInt(space, 1);
    integer price = deedInt(space, 2);
    sayC("lands", nm + "|" + nmS);
    if (type == T_CHANCE) {
        gCardWait = DECK_FATE; gCardRow = pRow;
        tellC(pid, "drawfate", "");
        return;
    }
    if (type == T_CHEST) {
        gCardWait = DECK_FUND; gCardRow = pRow;
        tellC(pid, "drawfund", "");
        return;
    }
    if (type == T_TAX) {
        if (!spend(pRow, price)) { bankrupt(pRow); return; }
        sayC("tax", nm + "|" + (string)price);
        saveState(); endTurn(); return;
    }
    if (type == T_GOTOJAIL) {
        gPlayers = llListReplaceList(gPlayers, [10, JAIL_TURNS], pRow+3, pRow+4);
        syncR();
        sayC("gotojail", "");
        endTurn(); return;
    }
    if (type == T_PARK || type == T_GO || type == T_JAIL) { saveState(); endTurn(); return; }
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
    if (owner == pRow) { saveState(); endTurn(); return; }
    integer rent = rentFor(space, roll);
    if (rent <= 0) { saveState(); endTurn(); return; }
    if (!spend(pRow, rent)) { bankrupt(pRow); return; }
    earn(owner, rent);
    sayC("rent", nm + "|" + (string)rent + "|" +
         llList2String(gPlayers, owner+1));
    saveState();
    endTurn();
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
    memSay("card");
    if (verb == "pay") {
        if (!spend(pRow, arg)) { bankrupt(pRow); return; }
        sayC("pays", llList2String(gPlayers,pRow+1) + "|" + (string)arg);
    } else if (verb == "get") {
        earn(pRow, arg);
        sayC("collects", llList2String(gPlayers,pRow+1) + "|" + (string)arg);
    } else if (verb == "got") { // goto
        moveLand(pRow, arg);
        return;
    } else if (verb == "jai") {
        gPlayers = llListReplaceList(gPlayers, [10, JAIL_TURNS], pRow+3, pRow+4);
        syncR();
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
            gPlayers = llListReplaceList(gPlayers, [10, JAIL_TURNS], pRow+3, pRow+4);
            gDoublesCount = 0;
            syncR(); endTurn(); return;
        }
    } else gDoublesCount = 0;
    integer sp = llList2Integer(gPlayers, pRow+3) + d1 + d2;
    integer passedGo = (sp >= 40);
    sp = sp % 40;
    if (passedGo) {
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
    memSay("build");
}

// start the game: rez one token per seated player, first player's turn
startGame() {
    if (gInGame) return;   // a stale Start press cannot re-init a game
    if (playerCount() < MIN_PLAYERS) {
        sayC("needplayers", "");
        return;
    }
    gInGame = TRUE;
    llLinksetDataWrite("ingame", "1");
    memSay("start");
    sayC("begins", (string)START_MONEY);
    resendRenders();   // renderer re-reads state and rezzes pebbles
    gCur = 0;
    beginTurn();
}

// owner "Reset": wipes the game-state keys only; the table keys stay
doReset() {
    sendB("AUCTSTOP");              // kill a running auction
    clearKeys();
    ownC("cleared", "");
    memSay("reset");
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
        if (llList2Integer(gPlayers, r+5) != 0) forfeit(r);
        return;
    }
    integer pRow = findPlayer(id);
    if (pRow < 0 || !gInGame || pRow != gCur) {
        if (pRow >= 0) tellC(id, "notturn", "");
        return;
    }
    if (sem == "ROLL") {
        // a pending card draw is the only way on: the deck prim touch
        // (blocks board touches, dialog Roll and die clicks alike)
        if (gCardWait != DECK_NONE) {
            tellC(id, "touchdeck", deckKeyOf(gCardWait));
            return;
        }
        doRoll(pRow);
    }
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
            saveState(); endTurn();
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
        } else { sayC("nodoubles", ""); saveState(); endTurn(); }
    }
    else if (sem == "BUILD") buildHouse(pRow, (integer)arg);
    // banker auction results; gAuctWait gates stale messages and
    // holds the auctioned space + 1 until the sale settles
    else if (sem == "AUCW") {
        if (gAuctWait == 0) return;
        integer aSpace = gAuctWait - 1;
        list f = llParseString2List(arg, ["|"], []);
        integer aAmt = (integer)llList2String(f, 1);
        integer aRow = findPlayer(id);
        gAuctWait = 0;
        if (aRow < 0 || llList2Integer(gPlayers, aRow+5) == 0 ||
            aAmt < 0 || aAmt > llList2Integer(gPlayers, aRow+2)) {
            sayC("aucnone", deedName(aSpace));
            endTurn();
            return;
        }
        if (aAmt > 0) {
            spend(aRow, aAmt);
            gOwnership += [aSpace, aRow];
            sayC("aucbuys", llList2String(gPlayers, aRow+1) + "|" +
                 deedName(aSpace) + "|" + (string)aAmt);
            saveState();
            sendSync();
        } else sayC("aucnone", deedName(aSpace));
        endTurn();
    }
    else if (sem == "AUCN") {
        if (gAuctWait == 0) return;
        integer aSp2 = (integer)arg;
        gAuctWait = 0;
        sayC("aucnone", deedName(aSp2));
        endTurn();
    }
}
// touch relay: ln = link number (the UI runs calibration itself and
// sends no position, so this is purely game routing)
uTouch(integer ln, key id) {
    if (gInGame) {
        integer pRow = findPlayer(id);
        // the two standing deck prims are the card-draw buttons
        if (ln == gChanceLink || ln == gChestLink) {
            integer deck = DECK_FATE;
            if (ln == gChestLink) deck = DECK_FUND;
            if (gCardWait == DECK_NONE) {
                tellC(id, "nocard", "");
            } else if (deck != gCardWait) {
                tellC(id, "wrongdeck", deckKeyOf(gCardWait));
            } else if (pRow != gCardRow) {
                tellC(id, "otherdraws", llList2String(gPlayers, gCardRow+1));
            } else {
                gCardWait = DECK_NONE;
                sayC("draws", llList2String(gPlayers, pRow+1) + "|" +
                     deckKeyOf(deck));
                if (hasBanker())
                    sendB("DRAW|" + deckKeyOf(deck) + "|" + (string)id);
                else {
                    // a missing banker cannot hang the turn on a card
                    sayC("nobanker", "");
                    endTurn();
                }
            }
            return;
        }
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
        // while a draw is pending, the deck prim is the only way on
        if (gCardWait != DECK_NONE) {
            tellC(id, "touchdeck", deckKeyOf(gCardWait));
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
        // seat index = row / 6, the same index the renderer tints the
        // pebble with; the data script turns it into a color name
        tellC(id, "seatcolor",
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
    findDecks();
    loadState();
    // the game rezzes these from inventory; warn early if missing
    if (llGetInventoryType("Die") != INVENTORY_OBJECT)
        ownC("nodie", "");
    if (llGetInventoryType("Player Pebble") != INVENTORY_OBJECT)
        ownC("nopebble", "");
    if (llGetInventoryType("Marker") != INVENTORY_OBJECT)
        ownC("nomarker", "");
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
    changed(integer c) {
        // re-find the deck buttons if the linkset is edited in place
        if (c & CHANGED_LINK) findDecks();
    }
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
                uTouch((integer)llList2String(f, 1),
                       (key)llList2String(f, 2));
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
            if (gTurnTick == 0) {
                if (gCardWait != DECK_NONE) {
                    // stalling on the deck prim cannot dodge the card:
                    // the timeout draws it for the player instead; the
                    // returning EV|CARD ends the turn
                    integer deck = gCardWait;
                    key who = llList2Key(gPlayers, gCardRow);
                    gCardWait = DECK_NONE;
                    sayC("cardtimeout", llList2String(gPlayers, gCur+1));
                    if (hasBanker())
                        sendB("DRAW|" + deckKeyOf(deck) + "|" +
                              (string)who);
                    else {
                        sayC("nobanker", "");
                        endTurn();
                    }
                } else {
                    sayC("turntimeout", llList2String(gPlayers, gCur+1));
                    endTurn();
                }
            }
        }
    }
}
