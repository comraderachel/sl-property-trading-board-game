# Luskwood Monopoly

A Monopoly-style board game for Luskwood, built as a single Second Life linkset. Spaces are named after real Luskwood locations (Luskwood General Store, Eltee Head Pub, Tehama Estates, the Cornfield jail, and so on).

One file per script, one script per object slot. Updates are always pushed to the same file path so commit history tracks line changes.

For how the engine works internally (turn flow, the pending-action pump, the four-script split, temp-rez rendering, persistence, the deed table, the memory model, LSL constraints and the roadmap), read [PROJECT.md](PROJECT.md).

## Files

| File | Goes in | What it does |
| --- | --- | --- |
| `lsl/board-code.lsl` | Board root prim, script named "Board Code" | Game engine: turns, dice values, rent, cards, ownership, houses, buying, jail, persistence, deck routing. Sends one-line render commands to the renderer and one-line output commands to the UI |
| `lsl/board-data.lsl` | Board root prim, SECOND script named "Board Data" | Seeds the deed table, both card decks and the coordinate fallback into linkset data at every boot |
| `lsl/board-render.lsl` | Board root prim, THIRD script named "Board Renderer" | Owns everything visual: temp-rezzed dice, pebbles, house/hotel markers, coordinate math, the 45 s refresh cycle, object binding |
| `lsl/board-ui.lsl` | Board root prim, FOURTH script named "Board UI" | Owns everything interactive: dialog and admin listens, all menus and dialogs, narration (whisper / IM / owner say), touch relay, calibration capture, Dump State formatting |
| `lsl/die.lsl` | The "Die" inventory object | Tumbles on DIE, settles instantly on FACE, temp-on-rez, POOF self-destruct |
| `lsl/player-pebble.lsl` | The "Player Pebble" inventory object | Player token: MOVE, COLOR, POOF commands, temp-on-rez |
| `lsl/marker.lsl` | The "Marker" inventory object (2-prim linkset) | House/hotel marker: LINK_SET temp flag and tint, POOF self-destruct |
| `lsl/probe.lsl` | Dev tool, root prim, temporary | 40-space calibration probe: captures board-space centers into linkset data |
| `lsl/die-mapper.lsl` | Dev tool, inside a test die, temporary | Captures the die face-to-pip axis assignment |

## Setup

1. Build the board linkset: root board prim plus two standing card-deck prims whose names contain "Chance" and "Chest". They are the only physical buttons; card draws happen by touching them.
2. Put the objects "Die", "Player Pebble" and "Marker" in the board root's inventory, exact names, each with its script inside.
3. In the root prim contents, create a new script named "Board Data" and paste `lsl/board-data.lsl` into it. Save.
4. Create a third script named "Board Renderer" and paste `lsl/board-render.lsl` into it. Save. It stays silent until the engine sends it commands.
5. Create a fourth script named "Board UI" and paste `lsl/board-ui.lsl` into it. Save. It opens the listens immediately and asks the engine for the current state.
6. Paste `lsl/board-code.lsl` into a root-prim script named "Board Code" and save. It waits at boot until the data script has seeded the tables, then announces ready.
7. Owner controls: say `menu` on channel 1. The dialog offers Free Memory, Dump State, Dice Test, Calibrate, End Game, Reset. Text commands `calibrate` and `reset` also work. Button actions only work through the dialog now, not by typing the button text on channel 1.
8. Players touch the board to join; the first two seated get the Start prompt.

## How it works

- Four root-prim scripts, each with its own 64 KB Mono budget: Board Data (tables), Board Renderer (display), Board UI (all input and output), Board Code (game rules). The engine talks to the renderer with one-line commands over llMessageLinked (num 7401), the renderer asks for a full re-render after its own reset (num 7402), the engine talks to the UI the same way (num 7403) and the UI relays every press, word and touch back (num 7404).
- The UI builds the player menus itself from linkset data plus a state mirror the engine pushes (SYNC) and interprets each press into a semantic event; the engine validates every event against live state and decides.
- The game tables (40 spaces, two card decks, coordinate fallback) live in linkset data: region-side storage that does not count against any script's memory budget. The data script seeds them; the engine and UI read rows on demand.
- Dice and tokens are not linked prims. The renderer temp-rezzes them from inventory and refreshes the set every 45 seconds (the region sweeps temp prims after about a minute), so nothing counts against the parcel prim limit.
- Game state persists in linkset data (players, turn, ownership, houses) and survives script reset and region restart. Board calibration also lives in linkset data and is never clobbered by reseeding.
- No notecard parsing anywhere: notecards cannot even be created inside prim contents on the mobile viewer.

## Status

Engine v0.5.0, UI v0.1, renderer v0.1, data v0.1. The v0.3.x through v0.4.1 engines died at save with Mono Stack-Heap Collisions even after the tables moved to linkset data and the rendering layer got its own script: the compiled game code plus the whole chat/dialog interaction layer still exceeded the 64 KB budget. v0.5.0 splits the UI (listens, menus, dialogs, narration, calibration, dump formatting) into its own script; the engine keeps only game rules and state. The engine prints free-memory checkpoints (MEM boot / MEM ready); read them after the first successful boot. Rent ladders are price/10 placeholders pending real Monopoly-style rent tables.

Contact in world: rachel.possum
