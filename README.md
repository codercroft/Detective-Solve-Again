# Detective Solve Again

A roguelite detective game made in Godot 4 (GDScript). A lab director is
murdered on Wednesday night. You have 16 time slots (Thu-Sat: morning, noon,
afternoon, evening, night; Sun: morning only) to watch and question 4 NPCs and
accuse one or two culprits. Culprits are random every run.

## Open and run
1. Install Godot 4.2 or newer (standard version, not .NET).
2. In the Godot Project Manager click **Import**, pick `project.godot` from this folder.
3. Press **Play** (F5). A debug screen lists each NPC, their home and where they are Thursday morning. Data errors show in red.

## Where content lives
All game content is JSON in `res://data/` - no code changes needed to add things.
- `data/locations.json` - every place (id + display name)
- `data/npcs/*.json` - one file per character (routine, alibi, objects, dialogue, ...). Copy one, change the `id`, and the game picks it up.

`scripts/game_data.gd` (autoload `GameData`) loads and checks the data; problems
are reported with the file name instead of crashing.
