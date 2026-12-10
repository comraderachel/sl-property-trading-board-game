# Luskwood Monopoly: Project Knowledge

Everything needed to understand, rebuild and extend the board. The README covers setup; this file covers how it actually works.

## Physical structure

The board is a 3-prim linkset:

- Root prim: the board slab (1 x 1 x 0.01 m), carries the "Board Code" engine script and all inventory.
- "Chance Cards" prim: standing card stack on the board. Name must contain "Chance" (case-insensitive).
- "Community Chest Cards" prim: same, name must contain "Chest".

The two deck prims are the only physical buttons. Landing on a card space does not auto-draw: the engine prompts the player and the draw happens when that player touches the matching deck prim. All other touches on the linkset open menus or are informational.

Three objects live in the root inventory (names exact): "Die", "Player Pebble", "Marker". None of them are linked prims. The engine temp-rezzes them at game start and rebuilds them on a cycle, so they never count against the parcel prim limit.

## Engine: startup sequence

On state_entry (fresh compile, script reset, or rez):

1. Print MEM boot (free memory baseline, see Memory model).
2. buildTables() fills DEED_CSV, CHANCE_CSV, CHEST_CSV as one small statement per row (LSL cannot chain one giant concatenation).
3. gSpaces = the deed CSV parsed flat, 160 entries, stride x4: name, type, price, group. A length check warns if the row count is not 40. DEED_CSV is then freed.
4. Dialog channel derived from the object key (masked negative, nonzero). Admin channel is fixed at 1.
5. findDecks() locates the two deck prims by name substring; re-runs on CHANGED_LINK.
6. loadCoords() fills the 40-space coordinate table: calibrated linkset data if present, otherwise the baked capture literal (which is the live store, overwritten in place).
7. loadState() restores a persisted game from linkset data.
8. Inventory warnings if Die / Player Pebble / Marker are missing.
9. Listens open; a game in progress resumes (temps re-rezzed, turn restarted); ready whisper; MEM ready printed.

## Turn flow

- Anyone touches the board while no game runs: seated (up to 4 players, key, name, money, space, jail turns, alive flag). At 2+ seated players the most recent toucher gets a Start/Wait dialog.
- On the player's turn, a board touch opens the main menu: Roll, Build, Status (Jail options replaces Roll while jailed).
- Roll: two dice values, sent to the temp-rezzed die objects as DIE|value (tumble) or FACE|value (instant refresh restore). Three doubles in a row sends the player to the Cornfield. Passing GO pays the salary. The token pebble is told MOVE|position.
- Landing is resolved by type: property/rail/utility purchase dialog or rent payment, tax, cards (deck touch), corners, Go To Cornfield.
- Turns advance automatically after each resolution; TURN_TIMEOUT (120 s) auto-passes a stalled turn. If the stall is on a card draw, the timeout draws the card for the player instead (a staller cannot dodge the card risk).

## The pending-action pump

LSL has no forward references, so the circular chain (landOn to drawCard to applyCard to landOn) cannot be written as direct calls. The engine stores the continuation in globals (gPend, gPendRow, gPendSpace) and fires a 0.05 s timer; the timer() event dispatches the queued landing or draw. Event handlers may call any function defined earlier, so the pump is the only legal way to express the cycle. Card-draw waits (gCardWait) are deliberately not part of the pump: they require the physical deck touch, with the timeout as the anti-stall fallback.

## Cards

Decks are CSV strings, one card per entry, format: text|effect. Effects are three-letter verbs plus argument: pay150, get50, got20 (goto space), jail, bac3 (back 3), nex (nearest station).

Chance: pay tier 150, lucky prim 50, goto Just Visiting, back 3, Cornfield, nearest station, marketplace sale 100, rollback refund 20, premium bonus 150, griefing fine 50.

Chest: group gift 50, tier refund 100, cleanup fee 100, photo contest 120, deadhead teleports 50, Linden Bell dividend 25, rental box 75, field mowing 30.

drawCard picks a random entry, narrates it, applies the effect. If the effect queued a landing (goto, back3, nextrail) the pump continues the turn; otherwise the turn ends inside drawCard. That is why the timeout path does not call endTurn after drawing: the turn is never advanced twice.

## Money, property, building

- START_MONEY 1500, GO_SALARY 200, JAIL_FINE 50, JAIL_TURNS 3.
- spend() refuses on insufficient funds (returns FALSE), earn() adds. Bankruptcy releases all owned spaces (houses cleared, ownership to bank) and eliminates the player; one player left ends the game.
- Rent is currently a PLACEHOLDER model: property base rent = price / 10, doubles with a full color group, multiplies by 2 per house, x25 for a hotel (5 houses). Rail rent steps 25/50/100/200 by count owned. Utility rent = roll x4, x10 with both.
- Houses enforce even building across the color group and cap at 5 (hotel). House cost is price / 2 (PLACEHOLDER).
- The Build menu lists only properties with the full group owned and fewer than 5 houses.

## Temp-rez rendering

The region sweeps temp-on-rez prims roughly 60 s after rez. While a game runs, the engine rebuilds the whole set every TEMP_REFRESH_S = 45 s, wallclock-checked in timer() (1 s heartbeat):

1. POOF (llDie) is sent to every live die, pebble and marker.
2. Markers are re-rezzed from gHouses, dice from state (last face restored instantly with FACE|), pebbles per living player at their current space.

Binding uses object_rez plus a queue of tags (die1, die2, seatN, house, hotel) popped in rez order; no name lookups. Inventory guards keep the queue in sync when objects are missing. The pebble offset PEBBLE_DZ = -0.00012 sits the half-sphere flush on the board surface (measured: board root z 59.10484, flush pebble 59.10972). Seat colors: red, blue, green, amber. Markers are one 2-prim object for houses and hotels, tinted at bind: HOUSE_COLOR dark green <0.05, 0.3, 0.1>, HOTEL_COLOR dark red <0.45, 0.05, 0.05>. Because the marker is a linkset, its script uses LINK_SET forms (llSetLinkPrimitiveParamsFast, llSetLinkColor) so the child prim is temp-flagged and tinted too.

Message protocol on the dialog channel: DIE|value, FACE|value, MOVE|position, COLOR|vector, POOF. TEXT| is agreed for a future floating-text money display on the pebbles.

## Persistence

Linkset data (region-side, survives reset and restart):

- players: rows of key,name,money,space,jail,alive
- cur: current player row, ingame: flag
- own: space,playerRow pairs; houses: space,count pairs
- coords: 40 calibrated space centers
- Calibration: the owner menu Calibrate (or the text command) records 40 root-relative offsets from owner touches on the board face; they override the baked capture. The probe dev tool can do the same capture.

Owner menu (say "menu" on channel 1): Free Memory, Dump State (players, money, turn, ownership, coords, free memory), Dice Test, Calibrate, End Game, Reset (wipes game linkset data and resets the script).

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

- Every LSL script gets 64 KB total for bytecode, stack and heap. The engine v0.3.1 compiled but died at startup with Stack-Heap Collision, so the script is over or near the budget.
- v0.3.2 prints three free-memory checkpoints: MEM boot (bytecode + globals only, before any table is built), MEM tables (after the deed parse and CSV free), MEM ready (end of startup). Those numbers decide the fix: healthy numbers mean the collision was elsewhere (Mono reset garbage or a game-time path), tight numbers mean the engine must shrink or split.
- Linkset data is region-side storage, up to 128 KiB per linkset, and does not count against any script's memory. It is the designated home for growing data (rent ladders, bigger decks, per-space config) so the script budget only pays for code and small working strings. The mobile workflow cannot create notecards inside prim contents, so one-time data seeding is done by a small temporary seed script instead.
- Fallback if code size is the problem: split engine and UI into two scripts in the root prim (each gets its own 64 KB) talking over llMessageLinked.

## LSL constraints honored (all field-verified in this project)

1. No comma-separated multi-variable declarations.
2. No forward references: helpers defined before use; circular call chains go through the timer pump.
3. Code after llResetScript() never runs; temp-rez objects initialize in on_rez directly.
4. Global initializers are single literals (or lists of literals); no operators, casts or calls at global scope. Tables are built at runtime in buildTables().
5. Typeless functions are void: bare return; is legal, returning a value needs a declared type.
6. LSL has no llGetSign and no llGetListInteger (it is llList2Integer). Absolute values: llAbs, llFabs.
7. "state" is a reserved word; event names (money, timer, listen, touch, sensor, control, changed, ...) are reserved keywords and cannot be used as identifiers. The money local became cash.
8. Adjacent string literals on consecutive lines are not concatenated; every continuation line ends with ` +"`.
9. Oversized single concatenation expressions overflow the compiler and report a bogus syntax error at the next statement; tables are built one row per statement.
10. No continue; no break; (not in LSL). No ternary. Every ll* call in the drafts is audited against the real API.

## Dev tools

- probe.lsl: touch the 40 board spaces in order; records root-relative centers into linkset data "coords". Used for the 2026-12-10 capture (board at 0.6 x 0.6, later scaled by 5/3 after the resize to 1 x 1).
- die-mapper.lsl: touched each die face to capture the face-to-pip axis assignment (2026-12-10 dump, index 0 = value 1): 1 = <-1,0,0>, 2 = <0,-1,0>, 3 = <0,0,-1>, 4 = <1,0,0>, 5 = <0,0,1>, 6 = <0,1,0>. A die settles with llRotBetween(axis, <0,0,1>).

## Version history

- v0.3.2: free-memory checkpoints; coordinate store merged into one list (no duplicate copy at startup).
- v0.3.1: first full compile after fixing three real compile errors (implicit string concatenation, oversized expression, pipe/comma parse mismatch) and the reserved event name money.
- v0.3: deck-prim card buttons with timeout auto-draw; temp-rez architecture for dice, pebbles and markers; per-row table building; owner menu; board resized to 1 x 1 with scaled coordinates.
- Earlier: linked-prims era and calibration tooling (probe, die mapper) replaced by the current design.

## Roadmap

1. MEM boot / MEM tables / MEM ready numbers from the first successful run, then the memory decision (data move to linkset data, or engine/UI split).
2. The five VERIFY cells in the deed table (board art eye-check).
3. Real rent ladders to replace price/10 and price/2 placeholders.
4. Token floating-text money display (TEXT| protocol).
5. Spectator read-only menu.

Contact in world: rachel.possum
