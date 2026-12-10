# Luskwood Monopoly: Project Knowledge

Everything needed to understand, rebuild and extend the board. The README covers setup; this file covers how it actually works.

## Physical structure

The board is a 3-prim linkset:

- Root prim: the board slab (1 x 1 x 0.01 m), carries three scripts: "Board Code" (the engine), "Board Data" (the table seeder AND the whole interaction layer), and "Board Renderer" (the display layer), plus all inventory.
- "Chance Cards" prim: standing card stack on the board. Name must contain "Chance" (case-insensitive).
- "Community Chest Cards" prim: same, name must contain "Chest".

The two deck prims are the only physical buttons. Landing on a card space does not auto-draw: the engine prompts the player and the draw happens when that player touches the matching deck prim. All touches on the linkset pass to the root, where the Board Data script relays them to the engine as TOUCH events; it consumes only calibration touches itself.

Three objects live in the root inventory (names exact): "Die", "Player Pebble", "Marker". None of them are linked prims. The renderer temp-rezzes them while a game runs and rebuilds them on a cycle, so they never count against the parcel prim limit.

## Engine: startup sequence

On state_entry (fresh compile, script reset, or rez):

1. Print MEM boot: the free-memory baseline, the compiled script's budget before any work.
2. If the linkset data key deed39 exists, boot immediately; otherwise print "Waiting for the Board Data script" and poll every 0.5 s (the timer handler retries and boots when the tables appear).
3. tryBoot(): findDecks() locates the two deck prims by name substring (re-runs on CHANGED_LINK), loadState() restores a persisted game, inventory warnings fire if Die / Player Pebble / Marker are missing, a game in progress resumes (resendRenders() tells the renderer to rebuild dice, pebbles and markers; the turn restarts), the state mirror is pushed to the UI (SYNC), the ready whisper prints through the UI, MEM ready prints. The engine never listens: the Board Data script owns both channels.

## The three-script architecture (engine v0.5.0, data+UI v0.2)

Each LSL script gets 64 KB total for bytecode, stack and heap. Three rounds of Stack-Heap Collision forced the splits:

- v0.4.0: the tables moved out. Mono lists charge 18 bytes plus 2 per character for each string element, so the parsed 160-entry deed table alone was roughly 7 KB of heap, and all table literals live in the compiled bytecode forever. The "Board Data" script now seeds the tables into linkset data (region-side key/value store, 128 KiB per linkset, no script memory cost) at every boot, idempotently: deed0 through deed39 ("Name|type|price|group" per space), chance / chest (CSV decks), coords (the 40-vector capture, written ONLY when the key is empty so a live calibration is never clobbered). The engine reads one row on demand through deedRow / deedName / deedInt with llLinksetDataRead, which is synchronous: no request/response protocol, no races.
- v0.4.1: the rendering layer moved out. Even with zero table literals the engine still collided at save (no MEM line ever printed, so the compiled code alone was at the ceiling). The "Board Renderer" script now owns everything visual; the engine keeps every game decision.
- v0.5.0: the UI layer moved out. Even with the renderer gone the engine still collided at save. The interaction layer (both listens, every llDialog window, all narration, the touch relay, the whole calibration capture and the Dump State formatting) moved into the Board Data script: the seed runs in one pass and then has almost its whole 64 KB budget idle, so the UI code fits there for free. The board stays at three root-prim scripts. The engine keeps the game rules, state and validation.

Engine to renderer, one line per command over llMessageLinked num 7401, pipe-separated:

- PEBBLE|seat|space|nudge: rez that player's pebble at the space (nudge = occupancy slot 0..3 so up to 4 tokens on one space do not overlap; the engine computes it from gPlayers)
- MOVE|seat|space|nudge: move a bound pebble (ignored if unbound; PEBBLE first)
- DICEROLL|d1|d2: tumble the bound dice to new values (rezzes them if missing)
- DICESHOW|d1|d2: ensure the dice exist; faces shown instantly (FACE on bind)
- MARKERS|space,count,...: full marker render, replaces all markers (also fixes the old duplicate-marker bug)
- RSTART: game on; arm the renderer's 45 s refresh cycle
- POOFALL: game over; remove everything, stop the cycle
- RELOAD: re-read the coords linkset data (after recalibration; the Board Data script also sends this directly after its calibration capture)

Renderer to engine, num 7402: on its own state_entry the renderer asks for a re-render; if a game is running the engine answers with the full command set. That covers any reset order: whichever script resets first, the display rebuilds.

Engine to UI, num 7403, pipe-separated:

- SAY|text: whisper on channel 0
- TELL|key|text: instant-message one agent
- OWNSAY|text: llOwnerSay to the owner
- DLG|ctx|key|text|btn;btn: engine-authored window (contexts: join, buy, owner)
- MMAIN|key|money|jail: open that player's main window (or jail window when jail turns remain)
- SYNC|players|cur|ingame: the state mirror (players CSV, current row, running flag); pushed at boot, at every join and at turn starts
- CALSTART: run the calibration capture
- DUMP|players|own|houses|cur|ingame|mem: print the owner state summary (the UI formats it)

UI to engine, num 7404:

- ADM|msg: the owner said a word on channel 1
- EV|sem|key|arg: an interpreted press. Semantics: START, ROLL, STATUS, BUY, PASS, JAILPAY, JAILROLL, BUILD|space, OMEM|button-text
- TOUCH|link|key|pos: raw touch relay (pos as text; commas, no pipes)
- SYNCQ: the Board Data script booted or reset; the engine answers with SYNC

Boot order between engine and Board Data script is race-free: the seed runs first in its state_entry, then the listens open, then SYNCQ goes out. If the Board Data script wins the race, the engine drops the SYNCQ while unbooted and its own SYNC push at tryBoot covers the mirror. If the engine wins, its SYNC is missed until the listens open and the SYNCQ sent right after seeding asks for it again.

The UI code builds the main, jail and build windows itself: the build scan reads deed0..deed39, "own" and "houses" from linkset data and replicates the engine's rules (properties only, full color group owned, fewer than 5 houses). The engine re-validates every event anyway: a forged or stale press hits the turn gate ("It is not your turn") or the owner check. The dialog channel formula is identical in the Board Data and renderer scripts (object key hash, masked negative and nonzero), so the die, pebble and marker OBJECT scripts are unchanged.

## Turn flow

- Anyone touches the board while no game runs: the Board Data script relays the touch, the engine seats the player (up to 4 players, key, name, money, space, jail turns, alive flag) and pushes SYNC. At 2+ seated players the most recent toucher gets a Start/Wait dialog.
- On the player's turn, a board touch makes the engine send MMAIN; the UI opens the main menu: Roll, Build, Status (jail options replace Roll while jailed).
- Roll: two dice values (engine-side llFrand), sent to the renderer as DICEROLL, which tumbles the temp die objects (DIE|value) or restores a face instantly (FACE|value). Three doubles in a row sends the player to the Cornfield. Passing GO pays the salary. The token move goes out as MOVE.
- Landing is resolved by type: property/rail/utility purchase dialog or rent payment, tax, cards (deck touch), corners, Go To Cornfield.
- Turns advance automatically after each resolution; TURN_TIMEOUT (120 s) auto-passes a stalled turn. If the stall is on a card draw, the timeout draws the card for the player instead (a staller cannot dodge the card risk).

## The pending-action pump

LSL has no forward references, so the circular chain (landOn to drawCard to applyCard to landOn) cannot be written as direct calls. The engine stores the continuation in globals (gPend, gPendRow, gPendSpace) and fires a 0.05 s timer; the timer() event dispatches the queued landing or draw. Event handlers may call any function defined earlier, so the pump is the only legal way to express the cycle. Card-draw waits (gCardWait) are deliberately not part of the pump: they require the physical deck touch, with the timeout as the anti-stall fallback.

## Cards

Decks live in linkset data as CSV strings, one card per entry, format: text|effect. Effects are three-letter verbs plus argument: pay150, get50, got20 (goto space), jail, bac3 (back 3), nex (nearest station).

Chance: pay tier 150, lucky prim 50, goto Just Visiting, back 3, Cornfield, nearest station, marketplace sale 100, rollback refund 20, premium bonus 150, griefing fine 50.

Chest: group gift 50, tier refund 100, cleanup fee 100, photo contest 120, deadhead teleports 50, Linden Bell dividend 25, rental box 75, field mowing 30.

drawCard picks a random entry, narrates it, applies the effect. If the effect queued a landing (goto, back3, nextrail) the pump continues the turn; otherwise the turn ends inside drawCard. That is why the timeout path does not call endTurn after drawing: the turn is never advanced twice.

## Money, property, building

- START_MONEY 1500, GO_SALARY 200, JAIL_FINE 50, JAIL_TURNS 3.
- spend() refuses on insufficient funds (returns FALSE), earn() adds. Bankruptcy releases all owned spaces (houses cleared, ownership to bank) and eliminates the player; one player left ends the game.
- Rent is currently a PLACEHOLDER model: property base rent = price / 10, doubles with a full color group, multiplies by 2 per house, x25 for a hotel (5 houses). Rail rent steps 25/50/100/200 by count owned. Utility rent = roll x4, x10 with both.
- Houses enforce even building across the color group and cap at 5 (hotel). House cost is price / 2 (PLACEHOLDER).
- The Build menu lists only properties with the full group owned and fewer than 5 houses (the UI scans, the engine validates).

## Temp-rez rendering (renderer script)

The region sweeps temp-on-rez prims roughly 60 s after rez. While a game runs (RSTART received) the renderer rebuilds the whole set every TEMP_REFRESH_S = 45 s, wallclock-checked in its own 1 s timer:

1. POOF (llDie) is sent to every live die, pebble and marker.
2. Dice are re-rezzed (last face restored instantly with FACE|), pebbles re-rezzed per living seat from the display cache, markers re-rendered from the cached MARKERS csv.

Binding uses object_rez plus a queue of tags (die1, die2, seatN, house, hotel) popped in rez order; no name lookups. Inventory guards keep the queue in sync when objects are missing. The pebble offset PEBBLE_DZ = -0.00012 sits the half-sphere flush on the board surface (measured: board root z 59.10484, flush pebble 59.10972). Seat colors: red, blue, green, amber. Markers are one 2-prim object for houses and hotels, tinted at bind: HOUSE_COLOR dark green <0.05, 0.3, 0.1>, HOTEL_COLOR dark red <0.45, 0.05, 0.05>. Because the marker is a linkset, its script uses LINK_SET forms (llSetLinkPrimitiveParamsFast, llSetLinkColor) so the child prim is temp-flagged and tinted too.

The renderer computes the same dialog channel as the Board Data script (same object key, same formula), so the die, pebble and marker OBJECT scripts are unchanged. Message protocol on the dialog channel: DIE|value, FACE|value, MOVE|position, COLOR|vector, POOF. TEXT| is agreed for a future floating-text money display on the pebbles.

## Persistence

Linkset data (region-side, survives reset and restart):

- players: rows of key,name,money,space,jail,alive
- cur: current player row, ingame: flag
- own: space,playerRow pairs; houses: space,count pairs
- coords: 40 calibrated space centers
- deed0..deed39, chance, chest: the game tables (owned by the Board Data script)

Calibration: the owner menu Calibrate (or the text command) makes the engine send CALSTART; the Board Data script then records 40 root-relative offsets from owner touches on the board face and writes them straight into the "coords" key; they override the seeded capture. When the 40th point is saved it sends RELOAD to the renderer so it picks up the new coords without a script reset. The probe dev tool can do the same capture.

Owner menu (say "menu" on channel 1): Free Memory, Dump State (players, money, turn, ownership, free memory), Dice Test, Calibrate, End Game, Reset (wipes the game keys only; the table keys stay). Text commands: menu, calibrate, reset. Typing a button's text (like "Dice Test") on channel 1 no longer does anything: button actions arrive only through the dialog now.

## The deed table (40 spaces)

| # | Space | Type | Price | Group |
| --- | --- | --- | --- | --- |
| 0 | GO | corner | - | - |
| 1 | Dance Drink or Die | prop | 60 | brown |
| 2 | Community Chest | chest | - | - |
| 3 | Morris Sandbox | prop | 60 | brown |
| 4 | Pay Land Tier | tax | 150? | - |
| 5 | Milkyway Stargate | rail | 200 | - |
| 6 | Primtionary | prop | 100 | light blue |
| 7 | Chance | chance | - | - |
| 8 | Perry Playground | prop | 100 | light blue |
| 9 | Zendo Board | prop | 120 | light blue |
| 10 | Just Visiting | corner | - | - |
| 11 | Perry Arcade | prop | 160? | pink |
| 12 | Electric Stabilizer | utility | 200? | - |
| 13 | Clara Public Cabins | prop | 140? | pink |
| 14 | Forgotten Shack | prop | 140? | pink |
| 15 | Linden Bell | rail | 150? | - |
| 16 | Amphitheatre | prop | 180 | orange |
| 17 | Community Chest | chest | - | - |
| 18 | Luskwood General Store | prop | 180 | orange |
| 19 | Eltee Head Pub | prop | 200 | orange |
| 20 | Free Camping | corner | - | - |
| 21 | Trotsdale Square | prop | 220 | red |
| 22 | Chance | chance | - | - |
| 23 | Olive Cabin | prop | 220 | red |
| 24 | H-Bomb Lounge | prop | 240 | red |
| 25 | Teleport Stones | rail | 200? | - |
| 26 | Lusk Estates | prop | 260 | yellow |
| 27 | Squeegee Park | prop | 260 | yellow |
| 28 | Lighthouse Service | utility | 150 | - |
| 29 | Retro Skunk Cafe | prop | 280 | yellow |
| 30 | Go To Cornfield | corner | - | - |
| 31 | Tehama Sands | prop | 300 | green |
| 32 | Freelon Wilds | prop | 300 | green |
| 33 | Community Chest | chest | - | - |
| 34 | Tehama Estates | prop | 320 | green |
| 35 | Aerodrome | rail | 200 | - |
| 36 | Chance | chance | - | - |
| 37 | The Old Lab | prop | 350 | dark blue |
| 38 | Pay Resident | tax | 150? | - |
| 39 | Tree Platform | prop | 400 | dark blue |

Cells marked ? are still awaiting an in-world eye-check on the board art: the pink order (11/13/14), the Electric Stabilizer name and price, Linden Bell price, Teleport Stones price and type, and both tax amounts.

## Memory model and current state

- Every LSL script gets 64 KB total for bytecode, stack and heap. Mono list strings cost 18 bytes plus 2 per character (per the LSL Script Memory wiki page), integer/float elements 16, vectors 24, keys 102.
- v0.3.1 and v0.3.2 died at save with Stack-Heap Collision: the engine over budget with tables compiled in and parsed at boot.
- v0.4.0 moved the tables to linkset data. The engine still collided at save: no MEM boot line ever printed, meaning the compiled code (game logic plus the entire rendering layer) was at the ceiling by itself.
- v0.4.1 moved the rendering layer into the "Board Renderer" script. Still collided at save.
- v0.5.0 moved the whole interaction layer out of the engine. It first lived in a fourth script, then merged into the Board Data script (v0.2), which seeds in one pass and then has nearly its whole budget idle. The engine now compiles with rules and state only. Compiled-input proxy: v0.4.0 ~35 KB, v0.4.1 ~30.6 KB, v0.5.0 ~27.2 KB (code plus string-literal characters, engine only). The merged data+UI script is ~17 KB of the same proxy against its own 64 KB.
- Checkpoints: MEM boot prints in state_entry before anything else; MEM ready prints at the end of tryBoot. Read both after the first successful boot; the owner menu Free Memory button tracks it afterwards.
- Linkset data reads are synchronous (llLinksetDataRead) and fast (reported thousands per second), so on-demand row reads have no protocol cost. The mobile workflow cannot create notecards inside prim contents, which is why the seed is a script and not a notecard.
- The engine is near its architecture floor now: what remains is core rules (turn flow, rent, cards), persistence and the pump. If v0.5.0 still collides, the remaining levers are an async rules-script (engine as state server, decisions computed elsewhere) or feature cuts, not another layer split.

## LSL constraints honored (all field-verified in this project)

1. No comma-separated multi-variable declarations.
2. No forward references: helpers defined before use; circular call chains go through the timer pump.
3. Code after llResetScript() never runs; temp-rez objects initialize in on_rez directly.
4. Global initializers are single literals (or lists of literals); no operators, casts or calls at global scope. The data script builds its CSVs at runtime inside seed().
5. Typeless functions are void: bare return; is legal, returning a value needs a declared type.
6. LSL has no llGetSign and no llGetListInteger (it is llList2Integer). Absolute values: llAbs, llFabs.
7. "state" is a reserved word; event names (money, timer, listen, touch, sensor, control, changed, ...) are reserved keywords and cannot be used as identifiers. The money local became cash.
8. Adjacent string literals on consecutive lines are not concatenated; every continuation line ends with ` +"`.
9. Oversized single concatenation expressions overflow the compiler and report a bogus syntax error at the next statement; tables are built one row per statement.
10. No continue; no break; (not in LSL). No ternary. Every ll* call in the drafts is audited against the real API.
11. link_message's real signature is (integer sender_num, integer num, string str, key id): a draft that dropped sender_num would not compile.

## Dev tools

- probe.lsl: touch the 40 board spaces in order; records root-relative centers into linkset data "coords". Used for the 2026-12-10 capture (board at 0.6 x 0.6, later scaled by 5/3 after the resize to 1 x 1).
- die-mapper.lsl: touched each die face to capture the face-to-pip axis assignment (2026-12-10 dump, index 0 = value 1): 1 = <-1,0,0>, 2 = <0,-1,0>, 3 = <0,0,-1>, 4 = <1,0,0>, 5 = <0,0,1>, 6 = <0,1,0>. A die settles with llRotBetween(axis, <0,0,1>).

## Version history

- Board Data v0.2: the UI layer (written in engine v0.5.0) merged into the Board Data script, restoring the three-script layout. One script now seeds the tables and owns both listens, every dialog window, all narration, the touch relay, the calibration capture and the Dump State formatting. state_entry order: seed, open listens, SYNCQ. The engine is unchanged (v0.5.0), protocol 7403/7404 unchanged.
- v0.5.0: UI layer split out of the engine. The UI owns both listens, every dialog window, all narration, the touch relay, the calibration capture and the Dump State formatting; it builds menus from linkset data plus the engine's SYNC mirror and sends semantic events back (EV|START / ROLL / STATUS / BUY / PASS / JAILPAY / JAILROLL / BUILD / OMEM). The engine validates every event; startGame gained a stale-press guard. Typed owner-menu button text on channel 1 no longer triggers actions (dialog presses only).
- v0.4.1: rendering layer split into the new "Board Renderer" script (own 64 KB budget). Engine keeps game logic and sends PEBBLE / MOVE / DICEROLL / DICESHOW / MARKERS / RSTART / POOFALL / RELOAD commands (num 7401); the renderer re-renders on request (num 7402). Coordinate math, rez queues, binding, refresh cycle and all display tunables (seat colors, dice offsets, PEBBLE_DZ, house/hotel colors) moved with it. MARKERS full-replace also fixed the duplicate-marker bug.
- v0.4.0: the tables moved to linkset data; new "Board Data" seed script; deed readers (deedRow/deedName/deedInt); boot waits for the seed; coordinate literal removed from the engine (the data script seeds the capture into "coords" only when empty); MEM checkpoints kept (boot + ready).
- v0.3.2: free-memory checkpoints; coordinate store merged into one list (no duplicate copy at startup).
- v0.3.1: first full compile after fixing three real compile errors (implicit string concatenation, oversized expression, pipe/comma parse mismatch) and the reserved event name money.
- v0.3: deck-prim card buttons with timeout auto-draw; temp-rez architecture for dice, pebbles and markers; per-row table building; owner menu; board resized to 1 x 1 with scaled coordinates.
- Earlier: linked-prims era and calibration tooling (probe, die mapper) replaced by the current design.

## Roadmap

1. First successful boot: read MEM boot / MEM ready, confirm the budget is healthy.
2. The five VERIFY cells in the deed table (board art eye-check).
3. Real rent ladders to replace price/10 and price/2 placeholders (they become linkset data keys, not engine code).
4. Token floating-text money display (TEXT| protocol, renderer-side).
5. Spectator read-only menu.

Contact in world: rachel.possum
