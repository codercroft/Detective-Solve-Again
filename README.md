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

## Evidence (in each NPC file)
- `objects` - things the NPC owns, each with an `id` (unique across ALL NPCs), `name` and `home` location. They show in their home location as small icons; click one to write it down. If a cover-up moves it, it shows (highlighted) at its new place.
- `scene_traces` - 2+ traces `{ "id", "text", "fits": [npc ids] }`. At the start of a run each culprit leaves ONE of theirs at the lab, from Thursday morning until after Friday night. `fits` lists the NPCs the trace could point to (include the owner).
- `cover_ups` - 2+ events `{ "slot", "location", "seen", "trace", "trace_lasts", "fits" (optional), "moves_object": { "object": id, "to": location } (optional) }`. Each culprit does ONE of theirs per run (put them on Thursday/Friday). Being at that place in that slot shows `seen` (a strong note); for the next `trace_lasts` slots the place shows `trace` instead (weak); then nothing. The NPC is at the cover-up location during that slot instead of their routine.
- `about_evidence` - what they say when asked about evidence (lines tagged like dialogue): `object` (their own, in place), `moved` (their own, out of place - they must explain it), `trace` (something that could point to them), `other` (someone else's; use `{owner}`, and `{item}` anywhere).

Everything logged shows in the notebook's **Evidence** view and becomes an "Ask about..." choice for every NPC. Press **F1** in game to see the culprits, their lab traces and their cover-ups.

## Secrets / red herrings (`data/secrets.json`)
Every innocent NPC gets ONE random secret from their own pool each run (a culprit also gets one 30% of the time; it runs alongside their cover-up, and uncovering it never clears them), so innocents do shady, non-murder things too. Each secret:
- `id`, `holder` (NPC id), `title`.
- `overrides` - `[{ "slot", "location" }]`: slots where the holder is somewhere unusual (instead of their routine).
- `suspicious` - written exactly like a cover-up (`slot`, `location`, `seen`, `trace`, `trace_lasts`, optional `fits`, optional `moves_object`). The holder is at that place in that slot; witnessing it, and its fading trace, work like a culprit's cover-up.
- `reveal` - `{ "slot", "location", "seen", "explanation" }`: if the player is there in that slot, they see the innocent explanation. Everything from that secret then shows as "explained" (greyed, struck through) in the notebook. Must be before Sunday morning.
- `scene_trace` (optional) - `{ "id", "text", "fits" }`: a trace at the lab, visible like a culprit's, that really belongs to this innocent.
A secret's own slots (overrides, suspicious, reveal) must all be different. At the start of a run a secret is re-dealt if its suspicious event or reveal would land on the same slot AND place as a culprit's cover-up. When asked about their own secret's evidence, the holder uses the `secret` lines in their `about_evidence` (nervous, evasive). F1 lists each innocent's secret.

## Searching, examining and the suspect board (Milestone 3C)
- **Search spots** - in `data/locations.json` each location may have `"search_spots": [{ "id", "name", "empty": [flavour lines] }]` (2-3 spots). You get 2 searches per visit (shown on screen). A cover-up or secret event with a `"spot": "<spot id>"` keeps its trace (and any object it moves there) hidden until that spot is searched; things without `spot` stay in plain sight. Searching an empty spot just shows one of its `empty` lines and writes nothing down.
- **Details** - any object, scene trace, cover-up/secret event or secret scene_trace may have `"details": [{ "id", "text", "fits": [npc ids] }]` (1-3). Clicking the item (or "Examine" in the notebook's Evidence view) opens the Examine panel; each detail is written down the first time you see it, narrows "could point to" to its `fits` (which MUST include the owner, so it can never mislead), and becomes its own "Ask about..." choice. Examining costs no time.
- **Suspect board** - notebook > People: set each NPC to Unknown / Suspicious / Cleared yourself. A "Secret uncovered" tag appears under an NPC when you see their secret's reveal (their status is left to you). The accusation list shows the statuses; Cleared NPCs are greyed but can still be picked. Nothing in the game ever clears anyone for you.
