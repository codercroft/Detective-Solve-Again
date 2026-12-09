extends MarginContainer
## Debug screen: lists every NPC with their home and Thursday-morning
## location, plus any data errors found by GameData (in red).

const SLOT_TO_SHOW := "thu_morning"

@onready var text: RichTextLabel = $Text


func _ready() -> void:
	text.text = _build_text()


func _build_text() -> String:
	var out := "[font_size=28]Detective Solve Again - data check[/font_size]\n\n"

	var errors: Array = GameData.get_errors()
	if errors.size() > 0:
		out += "[color=red][b]%d problem(s) found in data files:[/b][/color]\n" % errors.size()
		for e in errors:
			out += "[color=red]- %s[/color]\n" % _esc(str(e))
		out += "\n"

	var npcs: Array = GameData.get_all_npcs()
	out += "[b]%d NPC(s) loaded[/b] (location shown for %s)\n\n" % [npcs.size(), SLOT_TO_SHOW]
	for npc in npcs:
		var where: String = GameData.where_is(npc["id"], SLOT_TO_SHOW)
		out += "[b]%s[/b]  (id: %s)\n" % [_esc(npc["name"]), _esc(npc["id"])]
		out += "    Home: %s\n" % _esc(GameData.get_location_name(npc["home"]))
		out += "    At %s: %s\n\n" % [SLOT_TO_SHOW, _esc(GameData.get_location_name(where))]
	return out


# Stops "[" in data text from being read as formatting.
func _esc(s: String) -> String:
	return s.replace("[", "[lb]")
