# Detective Solve Again

A roguelite detective game made in Godot 4 (GDScript). A lab director is
murdered on Wednesday night. You have 16 time slots (Thu-Sat: morning, noon,
afternoon, evening, night; Sun: morning only) to watch and question 4 NPCs and
accuse one or two culprits. Culprits are random every run.

## Open and run
1. Install Godot 4.2 or newer (standard version, not .NET).
2. In the Godot Project Manager click **Import**, pick `project.godot` from this folder.
3. Press **Play** (F5) to play a run: visit locations, question NPCs, then **Accuse** before Sunday noon. Press **F1** in-game to show the real culprits (testing).

The older data check screen is still there: open `scenes/main.tscn` and press **Run Current Scene** (F6). It lists each NPC and shows data errors in red.

## Where content lives
All game content is JSON in `res://data/` - no code changes needed to add things.
- `data/locations.json` - every place: `id`, `name`, `x` / `y` (its spot on the map as a percent, 0-100; 0,0 is top-left) and `color` (hex, e.g. `#c0504d`). Edit x/y to move it on the map. The `hotel` is the detective's room (sleep there at night); no NPC may go there.
- `data/npcs/*.json` - one file per character (routine, alibi, objects, dialogue, portrait `color`, ...). Copy one, change the `id`, and the game picks it up.

`ui/main_theme.tres` is the Theme (fonts, button/panel looks, colours) for every screen.
`scripts/run_state.gd` holds the rules of one run; `scripts/game.gd` is the play screen; the map, location view and notebook are `map_screen`, `location_screen` and `notebook_screen` in `scenes/` and `scripts/`.
`scripts/game_data.gd` (autoload `GameData`) loads and checks the data; problems
are reported with the file name instead of crashing.

## Dialogue (in each NPC file)
`"dialogue"` holds the lines an NPC says. Every line is `{ "text": "...", "tag": "innocent" | "guilty" | "both" }`; the game picks a random line whose tag fits (culprits use `guilty` + `both`, everyone else `innocent` + `both`).
- `greetings` - an object keyed `morning`, `noon`, `afternoon`, `evening`, `night`, each a list of lines said on arrival.
- `idle` - things they mutter while you're there.
- `victim` - answers to "What did you think of the victim?"
- `where` - "Where were you Wednesday night?" Must contain `{location}` (becomes e.g. "the bar").
- `where_with` - the same, when two culprits cover for each other. Needs `{location}` and `{names}`.
- `who` - "Who did you see?" Needs `{names}` (e.g. "Rosa and Ivan").
- `nobody` - "Who did you see?" when they saw nobody.

Add a line to any list and it shows up in game. Mistakes (missing tag, missing placeholder, typo'd section name) are reported in red by the data check screen (`scenes/main.tscn`). Only answers go in the notebook; greetings and idle lines don't.
