# Second Life property trading board game

This instance is branded as the Luskwood Board.

EARLY ALPHA, NOT FULLY TESTED. This game is incomplete and under active development. A full game has not been played end to end, rent ladders are placeholders, several prices are unverified against the board art, and it may behave in surprising ways. Expect bugs and changes without notice.

A property-trading board game for Second Life, built as a single linkset. The engine itself is generic: every resident-facing string, including the game title, the jail name, the space names and the card decks, comes from one notecard. This instance is branded for Luskwood, with spaces named after real Luskwood locations (Luskwood General Store, Eltee Head Pub, Tehama Estates, the Cornfield jail, and so on) and two event decks, Fate and the Community Fund.

One file per script, one script per object slot. Updates are always pushed to the same file path so commit history tracks line changes.

## License

MPL-2.0. See [LICENSE](LICENSE) for the full Mozilla Public License 2.0 text. Every script file carries the MPL-2.0 header at the top. The script is MPL-2.0 and must remain full permission and source-visible if you redistribute it; in world terms, a redistributed script must stay full permission with its source visible, while anything a builder adds around a script in a larger product carries no such obligation. The `board-data.txt` notecard text (the editable game strings) is documentation and is CC BY 4.0.

## Trademarks

- The strings in the provided `board-data.txt` notecard reference places, names and things across Second Life. Some may be trademarks of Luskwood, some of Linden Research, Inc., and some of other parties. Using this code grants no right to any of them. If you redistribute or build your own game from this code, verify every string in the notecard and replace anything you do not have rights to. Every resident-facing string lives in that one notecard: the game title (the t| line, which falls back to the board root prim's name if omitted), the jail place name (the j| line, which falls back to the word "jail"), the 40 space names, and both card decks. Rebranding is a text edit, no LSL changes needed.
- Second Life is a trademark of Linden Research, Inc. This project is not affiliated with or endorsed by Linden Research.
- Names of the classic property-trading board game genre are trademarks of Hasbro. This project deliberately avoids them: the decks are "Fate" and "Community Fund", the jail corner is "Visiting the Cornfield", and no genre trademark words appear in the scripts or the notecard. Keep it that way in any derivative.

## Files

Two folders: `game/` holds the scripts that run the game (the four board scripts plus the scripts inside the Die, Player Pebble and Marker objects); `setup/` holds the dev tools that are not needed for a running game (the calibration probe that reads and dumps the board touch locations, and the die face mapper).

| File | Goes in | What it does |
| --- | --- | --- |
| `board-data.txt` | A notecard named "Board Data" in the board root's contents | All editable strings: the game title shown in menus, the jail place name, the 40 deed names, prices and groups, and both card decks. Edit this to rebrand the whole game, no LSL code changes needed |
| `game/board-engine.lsl` | Board root prim, script named "Board Code" | Game engine, a conductor: turns, dice values, rent, cards, ownership, houses, buying, auctions, jail, persistence, deck routing. Sends one-line render commands to the renderer, narration codes to the data/UI script, and bank work (draws, auctions, state prints) to the banker; it compiles with no resident-facing strings at all |
| `game/board-data.lsl` | Board root prim, SECOND script named "Board Data" | Two jobs in one script: reads the Board Data notecard at every boot and seeds the title, jail name, deed table and card decks into linkset data, and owns everything resident-facing: dialog and admin listens, all menus and dialogs, every narration sentence template (rendered from the engine's message codes), the touch relay and the calibration capture. Deeds and Dump State presses are forwarded to the banker |
| `game/board-banker.lsl` | Board root prim, THIRD script named "Board Banker" | The bank: draws Fate and Community Fund cards (whispering them and returning the effect to the engine), whispers the Status list, IMs the Deeds list, prints the owner Dump State, and runs the property auctions |
| `game/board-render.lsl` | Board root prim, FOURTH script named "Board Renderer" | Owns everything visual: temp-rezzed dice, pebbles, house/hotel markers, coordinate math, the 45 s refresh cycle, object binding, the floating status line (players, money, whose turn) |
| `game/die.lsl` | The "Die" inventory object | Keyframed tumble on DIE, settles instantly on FACE, temp-on-rez, POOF self-destruct; rezzed by hand it enters owner face-mapping mode (built-in die mapper, mapping stored in the object description) |
| `game/player-pebble.lsl` | The "Player Pebble" inventory object | Player token: MOVE, COLOR, POOF commands, temp-on-rez |
| `game/marker.lsl` | The "Marker" inventory object (2-prim linkset) | House/hotel marker: LINK_SET temp flag and tint, POOF self-destruct |
| `setup/probe.lsl` | Dev tool, root prim, temporary | 40-space calibration probe: captures board-space centers into linkset data |
| `setup/die-mapper.lsl` | Dev tool, inside a test die, temporary | Captures the die face-to-pip axis assignment (superseded by the built-in mapper in die v0.4.0; kept as a standalone tool) |

## Setup

1. Build the board linkset: root board prim plus two standing card-deck prims whose names contain "Fate" and "Fund" (for example "Fate Cards" and "Community Fund Cards"). They are the only physical buttons; card draws happen by touching them.
2. Put the objects "Die", "Player Pebble" and "Marker" in the board root's inventory, exact names, each with its script inside.
3. In the root prim contents, create a new notecard named "Board Data" and paste `board-data.txt` into it. Save. This holds the game title, the jail place name, every space name, price and card in the game.
4. Create a new script named "Board Data" and paste `game/board-data.lsl` into it. Save. It reads the notecard, seeds the tables and opens the listens, then asks the engine for the current state.
5. Create a third script named "Board Banker" and paste `game/board-banker.lsl` into it. Save. It stays silent until the engine or the data script hands it work over the 7405 channel.
6. Create a fourth script named "Board Renderer" and paste `game/board-render.lsl` into it. Save. It stays silent until the engine sends it commands.
7. Paste `game/board-engine.lsl` into a root-prim script named "Board Code" and save. It waits at boot until the tables are seeded, then announces ready.
8. Owner controls: say `menu` on channel 1. The dialog offers Free Memory, Dump State, Dice Test, Calibrate, End Game, Reset. Text commands `calibrate` and `reset` also work. Button actions only work through the dialog, not by typing the button text on channel 1.
9. Players touch the board to join; the first two seated get the Start prompt.

## How it works

- Four root-prim scripts, each with its own 64 KB Mono budget: Board Data (tables plus all input and output), Board Banker (cards, state prints, auctions), Board Renderer (display), Board Code (game rules). The engine talks to the renderer with one-line commands over llMessageLinked (num 7401), the renderer asks for a full re-render after its own reset (num 7402), the engine talks to the data/UI script the same way (num 7403), the data/UI script relays every press, word and touch back (num 7404), and the engine hands bank work to the banker (num 7405).
- The data/UI script builds the player menus itself from linkset data plus a state mirror the engine pushes (SYNC) and interprets each press into a semantic event; the engine validates every event against live state and decides. Narration travels as short codes (SAYC/TELLC/OWNC): the engine says what happened, the data/UI script owns every sentence. Card drawing lives in the banker: the engine sends DRAW, the banker picks the card from the seeded deck, whispers it and returns the effect as EV|CARD; the Status, Deeds and Dump State prints also live in the banker, and the data/UI script forwards those presses to it. Menu titles come from the notecard's title line, or the board prim's name if the line is omitted; the jail window and jail narration use the notecard's jail line, or the word "jail" if it is omitted.
- Auctions: passing on an unowned property, or landing on one you cannot afford, starts an auction among the alive players (the one who passed may bid too). The banker prompts each bidder with a Bid / Pass dialog: L$10 minimum, L$10 bid steps, a 30 second window per prompt where a timeout counts as a pass, and members who cannot afford the next bid drop out automatically. The last bidder standing wins the space (the engine takes the money, records the deed and ends the turn); with no bids the space stays with the bank. The engine's turn timeout pauses while an auction runs.
- The game tables (title, jail name, 40 spaces, two card decks) are defined in the Board Data notecard and seeded into linkset data: region-side storage that does not count against any script's memory budget. The data script reads the notecard once per boot; the engine, UI code and banker read rows on demand. Editing the notecard and resetting the Board Data script applies changes without recompiling anything.
- Dice and tokens are not linked prims. The renderer temp-rezzes them from inventory and refreshes the set every 45 seconds (the region sweeps temp prims after about a minute), so nothing counts against the parcel prim limit.
- Game state persists in linkset data (players, turn, ownership, houses) and survives script reset and region restart. Board calibration also lives in linkset data and is never clobbered by reseeding.
- No notecard parsing for game state: only the editable brand strings (title, jail name, deeds and cards) are notecard-driven.

## Status

Early alpha, not fully tested; see the notice at the top. Engine v0.9.11, data+UI v0.9.1, banker v0.1.1, renderer v0.3.6, die v0.4.0, pebble v0.2.3, marker v0.3.1. Script memory is the reason for the split: the engine exceeded the 64 KB Mono budget three times at save before the tables, the rendering layer and the interaction layer were each moved out; the banker split later took the card draws, state prints and the auction machine off the data/UI script, which was the second-tightest budget. Measured in world the engine boots with roughly 3.5 KB free and sits near 2 KB mid-game; the project watches for it approaching 1500 bytes free before cutting features. Rent ladders are price/10 placeholders pending real rent tables, and five deed prices still need verification against the board art.

Contact in world: rachel.possum

## Credits

Most of this code was written by an AI coding assistant (Vibe, built by Mistral AI) using Mistral Large and GLM models; comraderachel directed the design, review, and field testing.
