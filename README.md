# Second Life property trading board game

This instance is branded as the Luskwood Board.

A property-trading board game for Second Life, built as a single linkset. The engine itself is generic: every resident-facing string, including the game title, the jail name, the space names and the card decks, comes from one notecard. This instance is branded for Luskwood, with spaces named after real Luskwood locations (Luskwood General Store, Eltee Head Pub, Tehama Estates, the Cornfield jail, and so on) and two event decks, Fate and the Community Fund.

This is a work in progress, in an alpha state. It compiles, but a full game has not been played end to end yet. Rent ladders are placeholders, several prices are unverified against the board art, and the whole thing may still behave in surprising ways. Expect changes without notice.

One file per script, one script per object slot. Updates are always pushed to the same file path so commit history tracks line changes.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE). Every distributed copy or derivative of these scripts must stay open under the same license.

## Trademarks

- The strings in the provided `board-data.txt` notecard reference places, names and things across Second Life. Some may be trademarks of Luskwood, some of Linden Research, Inc., and some of other parties. Using this code grants no right to any of them. If you redistribute or build your own game from this code, verify every string in the notecard and replace anything you do not have rights to. Every resident-facing string lives in that one notecard: the game title (the t| line, which falls back to the board root prim's name if omitted), the jail place name (the j| line, which falls back to the word "jail"), the 40 space names, and both card decks. Rebranding is a text edit, no LSL changes needed.
- Second Life is a trademark of Linden Research, Inc. This project is not affiliated with or endorsed by Linden Research.
- Names of the classic property-trading board game genre are trademarks of Hasbro. This project deliberately avoids them: the decks are "Fate" and "Community Fund", the jail corner is "Visiting the Cornfield", and no genre trademark words appear in the scripts or the notecard. Keep it that way in any derivative.

## Files

Two folders: `game/` holds the scripts that run the game (the three board scripts plus the scripts inside the Die and Player Pebble objects); `setup/` holds the helper scripts that are not needed for a running game (the Marker object script, the calibration probe that reads and dumps the board touch locations, and the die face mapper).

| File | Goes in | What it does |
| --- | --- | --- |
| `board-data.txt` | A notecard named "Board Data" in the board root's contents | All editable strings: the game title shown in menus, the jail place name, the 40 deed names, prices and groups, and both card decks. Edit this to rebrand the whole game, no LSL code changes needed |
| `game/board-engine.lsl` | Board root prim, script named "Board Code" | Game engine, a conductor: turns, dice values, rent, cards, ownership, houses, buying, jail, persistence, deck routing. Sends one-line render commands to the renderer and narration CODES to the data/UI script; it compiles with no resident-facing strings at all |
| `game/board-data.lsl` | Board root prim, SECOND script named "Board Data" | Two jobs in one script: reads the Board Data notecard at every boot and seeds the title, jail name, deed table and card decks into linkset data, and owns everything resident-facing: dialog and admin listens, all menus and dialogs, every narration sentence template (rendered from the engine's message codes), the touch relay, the calibration capture and the Dump State formatting |
| `game/board-render.lsl` | Board root prim, THIRD script named "Board Renderer" | Owns everything visual: temp-rezzed dice, pebbles, house/hotel markers, coordinate math, the 45 s refresh cycle, object binding |
| `game/die.lsl` | The "Die" inventory object | Tumbles on DIE, settles instantly on FACE, temp-on-rez, POOF self-destruct |
| `game/player-pebble.lsl` | The "Player Pebble" inventory object | Player token: MOVE, COLOR, POOF commands, temp-on-rez |
| `setup/marker.lsl` | The "Marker" inventory object (2-prim linkset) | House/hotel marker: LINK_SET temp flag and tint, POOF self-destruct |
| `setup/probe.lsl` | Dev tool, root prim, temporary | 40-space calibration probe: captures board-space centers into linkset data |
| `setup/die-mapper.lsl` | Dev tool, inside a test die, temporary | Captures the die face-to-pip axis assignment |

## Setup

1. Build the board linkset: root board prim plus two standing card-deck prims whose names contain "Fate" and "Fund" (for example "Fate Cards" and "Community Fund Cards"). They are the only physical buttons; card draws happen by touching them.
2. Put the objects "Die", "Player Pebble" and "Marker" in the board root's inventory, exact names, each with its script inside.
3. In the root prim contents, create a new notecard named "Board Data" and paste `board-data.txt` into it. Save. This holds the game title, the jail place name, every space name, price and card in the game.
4. Create a new script named "Board Data" and paste `game/board-data.lsl` into it. Save. It reads the notecard, seeds the tables and opens the listens, then asks the engine for the current state.
5. Create a third script named "Board Renderer" and paste `game/board-render.lsl` into it. Save. It stays silent until the engine sends it commands.
6. Paste `game/board-engine.lsl` into a root-prim script named "Board Code" and save. It waits at boot until the tables are seeded, then announces ready.
7. Owner controls: say `menu` on channel 1. The dialog offers Free Memory, Dump State, Dice Test, Calibrate, End Game, Reset. Text commands `calibrate` and `reset` also work. Button actions only work through the dialog, not by typing the button text on channel 1.
8. Players touch the board to join; the first two seated get the Start prompt.

## How it works

- Three root-prim scripts, each with its own 64 KB Mono budget: Board Data (tables plus all input and output), Board Renderer (display), Board Code (game rules). The engine talks to the renderer with one-line commands over llMessageLinked (num 7401), the renderer asks for a full re-render after its own reset (num 7402), the engine talks to the data/UI script the same way (num 7403) and it relays every press, word and touch back (num 7404).
- The data/UI script builds the player menus itself from linkset data plus a state mirror the engine pushes (SYNC) and interprets each press into a semantic event; the engine validates every event against live state and decides. Narration travels as short codes (SAYC/TELLC/OWNC): the engine says what happened, the data/UI script owns every sentence. Card drawing also lives in the data/UI script: the engine sends DRAW, the data/UI script picks the card, whispers it and returns the effect as EV|CARD, and the owner Dump State reads the persisted linkset data directly. Measured in world, the engine fits its 64 KB budget with room for play. Menu titles come from the notecard's title line, or the board prim's name if the line is omitted; the jail window and jail narration use the notecard's jail line, or the word "jail" if it is omitted.
- The game tables (title, jail name, 40 spaces, two card decks) are defined in the Board Data notecard and seeded into linkset data: region-side storage that does not count against any script's memory budget. The data script reads the notecard once per boot; the engine and the UI code read rows on demand. Editing the notecard and resetting the Board Data script applies changes without recompiling anything.
- Dice and tokens are not linked prims. The renderer temp-rezzes them from inventory and refreshes the set every 45 seconds (the region sweeps temp prims after about a minute), so nothing counts against the parcel prim limit.
- Game state persists in linkset data (players, turn, ownership, houses) and survives script reset and region restart. Board calibration also lives in linkset data and is never clobbered by reseeding.
- No notecard parsing for game state: only the editable brand strings (title, jail name, deeds and cards) are notecard-driven.

## Status

Alpha, work in progress. Engine v0.7, data+UI v0.7, renderer v0.1. The engine script's memory budget is the reason for the three-script split: it exceeded the 64 KB Mono budget three times at save before the tables, the rendering layer and the interaction layer were each moved out. It now compiles with roughly 9.6 KB free. Rent ladders are price/10 placeholders pending real rent tables, and five deed prices still need verification against the board art.

Contact in world: rachel.possum
