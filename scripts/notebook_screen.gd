class_name NotebookScreen
extends Control
## The notebook. Three views of the same notes (RunState.notes):
##   Log    - everything, newest first
##   People - suspect board (status per NPC) + notes about the picked NPC
##   Places - pick a location, see only notes from there
##   Evidence - every object / trace / witnessed event found

signal examine_requested(key: String)

var _run: RunState
var _view := "log"          # "log", "people", "places" or "evidence"
var _filter_id := ""        # the NPC / location picked in People / Places
var _view_group := ButtonGroup.new()
var _filter_group := ButtonGroup.new()

@onready var log_button: Button = %LogButton
@onready var people_button: Button = %PeopleButton
@onready var places_button: Button = %PlacesButton
@onready var evidence_button: Button = %EvidenceButton
@onready var filters: HFlowContainer = %Filters
@onready var hint_label: Label = %HintLabel
@onready var notes_list: VBoxContainer = %NotesList


func _ready() -> void:
	var views := {"log": log_button, "people": people_button, "places": places_button, "evidence": evidence_button}
	for view in views:
		var button: Button = views[view]
		button.toggle_mode = true
		button.button_group = _view_group
		button.pressed.connect(_set_view.bind(view))
	log_button.set_pressed_no_signal(true)


## Show (or refresh) the notebook for this run.
func show_notes(run: RunState) -> void:
	_run = run
	_rebuild()


## New run: back to the Log view.
func reset() -> void:
	_view = "log"
	_filter_id = ""
	log_button.set_pressed_no_signal(true)


func _set_view(view: String) -> void:
	_view = view
	_filter_id = ""
	_rebuild()


func _on_filter_pressed(id: String) -> void:
	_filter_id = id
	_rebuild()


func _rebuild() -> void:
	if _run == null:
		return
	# Row of buttons to pick a person / place.
	_clear(filters)
	filters.visible = _view == "places"
	if _view == "places":
		for id in GameData.get_all_location_ids():
			_add_filter(id, GameData.get_location_name(id))

	# The notes, newest first.
	_clear(notes_list)
	hint_label.visible = false
	if _view == "evidence":
		_show_evidence()
		return
	if _view == "people":
		_show_board()
		if _filter_id == "":
			hint_label.text = "Click a name to see only their notes."
			hint_label.visible = true
			return
	elif _view != "log" and _filter_id == "":
		hint_label.text = "Pick a place above to see only its notes."
		hint_label.visible = true
		return
	var shown := 0
	for i in range(_run.notes.size() - 1, -1, -1):
		var note: Dictionary = _run.notes[i]
		if _matches(note):
			notes_list.add_child(_make_note(note))
			notes_list.add_child(HSeparator.new())
			shown += 1
	if shown == 0:
		hint_label.text = "No notes yet."
		hint_label.visible = true


# The suspect board: summary, then one row per NPC with a status the player sets.
func _show_board() -> void:
	var all := GameData.get_all_npcs()
	var summary := Label.new()
	summary.text = "Suspects remaining: %d of %d (anyone not marked Cleared)" % [_run.suspects_remaining(), all.size()]
	summary.theme_type_variation = &"HeadingLabel"
	notes_list.add_child(summary)
	for npc in all:
		var id := str(npc["id"])
		var box := VBoxContainer.new()
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		var name_button := Button.new()
		name_button.text = str(npc["name"])
		name_button.toggle_mode = true
		name_button.button_group = _filter_group
		name_button.set_pressed_no_signal(id == _filter_id)
		name_button.pressed.connect(_on_filter_pressed.bind(id))
		row.add_child(name_button)
		var group := ButtonGroup.new()
		for status in RunState.STATUSES:
			var b := Button.new()
			b.text = str(status).capitalize()
			b.toggle_mode = true
			b.button_group = group
			b.set_pressed_no_signal(_run.get_status(id) == status)
			b.pressed.connect(_on_status_pressed.bind(id, status))
			row.add_child(b)
		box.add_child(row)
		for title in _run.uncovered_secrets(id):
			var tag := Label.new()
			tag.text = "Secret uncovered: %s" % title
			tag.add_theme_color_override("font_color", Color(0.56, 0.75, 0.56))
			tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(tag)
		notes_list.add_child(box)
	notes_list.add_child(HSeparator.new())


func _on_status_pressed(id: String, status: String) -> void:
	_run.set_status(id, status)
	_rebuild()


# The Evidence view: everything logged, newest first.
func _show_evidence() -> void:
	if _run.evidence.is_empty():
		hint_label.text = "Nothing yet. Click objects and traces in a location to write them down."
		hint_label.visible = true
		return
	for i in range(_run.evidence.size() - 1, -1, -1):
		notes_list.add_child(_make_evidence(_run.evidence[i]))
		notes_list.add_child(HSeparator.new())


func _make_evidence(ev: Dictionary) -> Control:
	var when := "%s · %s" % [_run.slot_short(ev["slot"]), GameData.get_location_name(ev["location"])]
	var marks := ""
	if ev["strong"]:
		marks += "  [color=#ffd166][b]STRONG[/b][/color]"
	elif ev["kind"] == "trace":
		marks += "  [color=#8e96a8]weak[/color]"
	if ev["out_of_place"]:
		marks += "  [color=#ffcc66][b]OUT OF PLACE[/b][/color]"
	var names := ""
	for i in ev["fits"].size():
		names += (", " if i > 0 else "") + _run.npc_name(str(ev["fits"][i]))
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var reason := _run.explanation_for(str(ev.get("secret", "")))
	if reason != "":
		label.text = "[color=#6b7385][s]%s[/s]  EXPLAINED\n%s\nCould point to: %s[/color]\n[color=#8fbf8f]Explained: %s[/color]" % [_esc(str(ev["display_name"])), _esc(when), _esc(names), _esc(reason)]
	else:
		label.text = "[b]%s[/b]%s\n[color=#9ea8bf]%s[/color]\nCould point to: %s" % [_esc(str(ev["display_name"])), marks, _esc(when), _esc(names)]
	if not _run.can_examine(ev):
		return label
	var box := VBoxContainer.new()
	box.add_child(label)
	var button := Button.new()
	button.text = "Examine"
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(func(): examine_requested.emit(str(ev["key"])))
	box.add_child(button)
	return box


# Does this note belong in the current view?
func _matches(note: Dictionary) -> bool:
	match _view:
		"people":
			return note["npcs"].has(_filter_id)
		"places":
			return note["location"] == _filter_id
	return true


func _add_filter(id: String, text: String) -> void:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = _filter_group
	button.set_pressed_no_signal(id == _filter_id)
	button.pressed.connect(_on_filter_pressed.bind(id))
	filters.add_child(button)


# One note: a small grey "when / where" line, then the text.
func _make_note(note: Dictionary) -> RichTextLabel:
	var when := _run.slot_short(note["slot"])
	if note["location"] != "":
		when += " · " + GameData.get_location_name(note["location"])
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mark := ""
	if note.get("strength", "") == "strong":
		mark = "  [color=#ffd166][b]STRONG[/b][/color]"
	elif note.get("strength", "") == "weak":
		mark = "  [color=#8e96a8]weak[/color]"
	var reason := _run.explanation_for(str(note.get("secret", "")))
	if reason != "":
		# The red herring was explained: grey it out and strike it through.
		label.text = "[color=#6b7385]%s  EXPLAINED\n[s]%s[/s][/color]\n[color=#8fbf8f]Explained: %s[/color]" % [_esc(when), _esc(note["text"]), _esc(reason)]
	else:
		label.text = "[color=#9ea8bf]%s[/color]%s\n%s" % [_esc(when), mark, _esc(note["text"])]
	return label


# Stops "[" in names from being read as formatting.
func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
