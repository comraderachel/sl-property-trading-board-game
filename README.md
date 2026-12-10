# Luskwood Monopoly

A Monopoly-style board game for Luskwood, built as a single Second Life linkset. Spaces are named after real Luskwood locations (Luskwood General Store, Eltee Head Pub, Tehama Estates, the Cornfield jail, and so on).

One file per script, one script per object slot. Updates are always pushed to the same file path so commit history tracks line changes.

For how the engine works internally (turn flow, the pending-action pump, temp-rez rendering, persistence, the deed table, the memory model, LSL constraints and the roadmap), read [PROJECT.md](PROJECT.md).

## Files

| File | Goes in | What it does |
| --- | --- | --- |
| `lsl/board-code.lsl` | Board root prim, script named "Board Code" | Game engine: turns, dice, rent, cards, ownership, houses, buying, jail, persistence, temp-rez rendering, calibration, owner menu |
| `lsl/die.lsl` | The "Die" inventory object | Tumbles on DIE, settles instantly on FACE, temp-on-rez, POOF self-destruct |
| `lsl/player-pebble.lsl` | The "Player Pebble" inventory object | Player token: MOVE, COLOR, POOF commands, temp-on-rez |
| `lsl/marker.lsl` | The "Marker" inventory object (2-prim linkset) | House/hotel marker: LINK_SET temp flag and tint, POOF self-destruct |
| `lsl/probe.lsl` | Dev tool, root prim, temporary | 40-space calibration probe: captures board-space centers into linkset data |
| `lsl/die-mapper.lsl` | Dev tool, inside a test die, temporary | Captures the die face-to-pip axis assignment |

## Setup

1. Build the board linkset: root board prim plus two standing card-deck prims whose names contain "Chance" and "Chest". They are the only physical buttons; card draws happen by touching them.
2. Put the objects "Die", "Player Pebble" and "Marker" in the board root's inventory, exact names, each with its script inside.
3. Paste `lsl/board-code.lsl` into a root-prim script named "Board Code" and save.
4. Owner controls: say `menu` on channel 1. The dialog offers Free Memory, Dump State, Dice Test, Calibrate, End Game, Reset. Text commands `calibrate` and `reset` also work.
5. Players touch the board to join; the first two seated get the Start prompt.

## How it works

- Dice and tokens are not linked prims. The board temp-rezzes them from inventory and refreshes the set every 45 seconds (the region sweeps temp prims after about a minute), so nothing counts against the parcel prim limit.
- Game state persists in linkset data (players, turn, ownership, houses) and survives script reset and region restart. Board calibration also lives in linkset data.
- No notecard parsing: tables are built at runtime and one-shot strings are freed after startup.

## Status

Engine v0.3.2. The first in-world run hit a Mono Stack-Heap Collision (64 KB script budget); the script now prints free-memory checkpoints at boot (MEM boot / MEM tables / MEM ready) to size the fix. Rent ladders are price/10 placeholders pending real Monopoly-style rent tables.

Contact in world: rachel.possum
