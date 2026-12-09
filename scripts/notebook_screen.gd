class_name NotebookScreen
extends Control
## The notebook. Three views of the same notes (RunState.notes):
##   Log    - everything, newest first
##   People - pick an NPC, see only notes involving them
##   Places - pick a location, see only notes from there

var _run: RunState
var _view := "log"          # "log", "people" or "places"
var _filter_id := ""        # the NPC / location picked in People / Places
var _view_group := ButtonGroup.new()
var _filter_group := ButtonGroup.new()

@onready var log_button: Button = %LogButton
@onready var people_button: Button = %PeopleButton
@onready var places_button: Button = %PlacesButton
@onready var filters: HFlowContainer = %Filters
@onready var hint_label: Label = %HintLabel
@onready var notes_list: VBoxContainer = %NotesList


func _ready() -> void:
	var views := {"log": log_button, "people": people_button, "places": places_button}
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
	filters.visible = _view != "log"
	if _view == "people":
		for npc in GameData.get_all_npcs():
			_add_filter(npc["id"], npc["name"])
	elif _view == "places":
		for id in GameData.get_all_location_ids():
			_add_filter(id, GameData.get_location_name(id))

	# The notes, newest first.
	_clear(notes_list)
	hint_label.visible = false
	if _view != "log" and _filter_id == "":
		hint_label.text = "Pick %s above to see only their notes." % ("someone" if _view == "people" else "a place")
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
	label.text = "[color=#9ea8bf]%s[/color]\n%s" % [_esc(when), _esc(note["text"])]
	return label


# Stops "[" in names from being read as formatting.
func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
