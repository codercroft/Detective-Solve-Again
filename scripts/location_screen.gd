class_name LocationScreen
extends Control
## What you see after arriving somewhere: the place, the time, and an NPC slot
## (speech bubble + portrait) for each NPC present. Click a portrait to get the
## questions. Greetings and idle mutters are shown here but are NOT notes.
## It only reports clicks; game.gd asks RunState.

signal question_requested(npc_id: String, question_id: String)
signal back_pressed
signal item_pressed(key: String)                          # clicked an object / trace (examine it)
signal search_requested(spot_id: String)                  # clicked a search spot
signal evidence_requested(npc_id: String, key: String)    # "Ask about..." chosen

const SlotScene: PackedScene = preload("res://scenes/npc_slot.tscn")

var _run: RunState
var _selected := ""            # NPC id currently being talked to
var _slots: Dictionary = {}    # npc id -> NpcSlot
var _last_idle: Dictionary = {}  # npc id -> last idle line (to avoid repeats)
var _idle_timer := Timer.new()

@onready var name_label: Label = %NameLabel
@onready var when_label: Label = %WhenLabel
@onready var empty_label: Label = %EmptyLabel
@onready var witness_panel: PanelContainer = %WitnessPanel
@onready var witness_label: Label = %WitnessLabel
@onready var search_box: VBoxContainer = %SearchBox
@onready var search_label: Label = %SearchLabel
@onready var spots_row: HFlowContainer = %SpotsRow
@onready var search_result: Label = %SearchResult
@onready var items_box: VBoxContainer = %ItemsBox
@onready var items_row: HFlowContainer = %ItemsRow
@onready var portraits: HFlowContainer = %Portraits
@onready var talk_panel: PanelContainer = %TalkPanel
@onready var talk_title: Label = %TalkTitle
@onready var questions: HFlowContainer = %Questions
@onready var back_button: Button = %BackButton


func _ready() -> void:
	back_button.pressed.connect(func(): back_pressed.emit())
	_idle_timer.one_shot = true
	_idle_timer.timeout.connect(_on_idle_timeout)
	add_child(_idle_timer)
	visibility_changed.connect(_on_visibility_changed)


## Call right after the player arrives (run.chosen_location is set).
func show_location(run: RunState) -> void:
	_run = run
	_selected = ""
	_slots.clear()
	_last_idle.clear()
	name_label.text = GameData.get_location_name(run.chosen_location)
	when_label.text = run.slot_long() + "  -  click someone to talk"
	witness_panel.visible = not run.witnessed.is_empty()
	witness_label.text = "You witness: " + "  ".join(PackedStringArray(run.witnessed))
	_clear(portraits)
	var present := run.npcs_at(run.chosen_location)
	empty_label.visible = present.is_empty()
	for i in present.size():
		var npc_id := present[i]
		var slot: NpcSlot = SlotScene.instantiate()
		portraits.add_child(slot)
		slot.setup(npc_id, run.npc_name(npc_id), GameData.get_npc_color(npc_id), i)
		slot.clicked.connect(_on_slot_clicked)
		slot.play_arrival(i * 0.15)
		var greeting := run.greeting_for(npc_id)
		if greeting != "":
			slot.say_after(0.7 + i * 0.3, greeting, 5.0)
		_slots[npc_id] = slot
	_refresh_talk()
	_refresh_search()
	_refresh_items()
	_idle_timer.start(randf_range(7.0, 11.0))


## Show an answer in the speaker's bubble.
func show_answer(npc_id: String, text: String) -> void:
	if text != "" and _slots.has(npc_id):
		_slots[npc_id].say(text)


## Redraws the question buttons (greys out the ones already asked).
func refresh() -> void:
	_refresh_talk()
	_refresh_search()
	_refresh_items()


func _refresh_talk() -> void:
	talk_panel.visible = _selected != ""
	for id in _slots:
		_slots[id].set_selected(id == _selected)
	if _selected == "":
		return
	talk_title.text = "Talking to %s" % _run.npc_name(_selected)
	_clear(questions)
	for q_id in RunState.QUESTION_IDS:
		var button := Button.new()
		button.text = RunState.QUESTIONS[q_id]
		button.disabled = _run.has_asked(_selected, q_id)  # once per question per run
		button.pressed.connect(func(): question_requested.emit(_selected, q_id))
		questions.add_child(button)
	questions.add_child(_make_evidence_menu())


# "Ask about..." drop-down: every object/trace the player has logged and not
# yet asked this NPC about.
func _make_evidence_menu() -> MenuButton:
	var options := _run.evidence_options(_selected)
	var menu := MenuButton.new()
	menu.flat = false
	menu.text = "Ask about..."
	menu.disabled = options.is_empty()
	menu.tooltip_text = "Objects and traces you've written down appear here."
	var popup := menu.get_popup()
	for i in options.size():
		popup.add_item(str(options[i]["display_name"]), i)
	popup.id_pressed.connect(func(id: int): evidence_requested.emit(_selected, str(options[id]["key"])))
	return menu


# The search spots of this place and how many searches are left this visit.
func _refresh_search() -> void:
	_clear(spots_row)
	var spots := GameData.get_search_spots(_run.chosen_location)
	search_box.visible = not spots.is_empty()
	search_label.text = "Search a spot (%d of %d searches left):" % [_run.searches_left, RunState.MAX_SEARCHES]
	for spot in spots:
		var spot_id := str(spot["id"])
		var button := Button.new()
		button.theme_type_variation = &"ItemButton"
		button.text = str(spot["name"])
		button.disabled = _run.searches_left <= 0 or _run.has_searched(spot_id)
		button.pressed.connect(func(): search_requested.emit(spot_id))
		spots_row.add_child(button)
	search_result.text = _run.last_search_text
	search_result.visible = _run.last_search_text != ""


# Small clickable icons for the objects and traces at this place.
func _refresh_items() -> void:
	_clear(items_row)
	var items := _run.items_here()
	items_box.visible = not items.is_empty()
	for item in items:
		items_row.add_child(_make_item_button(item))


func _make_item_button(item: Dictionary) -> Button:
	var is_object: bool = item["kind"] == "object"
	var out_of_place: bool = item["out_of_place"]
	var button := Button.new()
	button.theme_type_variation = &"ItemButton"
	button.custom_minimum_size = Vector2(0, 40)
	var text := str(item["name"]) if is_object else "Trace: " + str(item["name"])
	if out_of_place:
		text += "  (out of place!)"
	button.text = text
	var color := GameData.get_npc_color(str(item["owner"])) if is_object else Color(0.36, 0.39, 0.46)
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(8)
	style.set_content_margin_all(8)
	style.set_border_width_all(4 if out_of_place else 0)
	style.border_color = Color(1.0, 0.8, 0.25)  # gold highlight for out-of-place objects
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	if item["known"]:
		button.modulate.a = 0.55  # already in the notebook
		button.tooltip_text = "Already in your notebook. Click to examine it again."
	else:
		button.tooltip_text = "Click to examine it and write it down."
	button.pressed.connect(func(): item_pressed.emit(str(item["key"])))
	return button


func _on_slot_clicked(npc_id: String) -> void:
	var slot: NpcSlot = _slots[npc_id]
	if slot.is_speaking():
		slot.skip()  # click to skip the typewriter
	_selected = npc_id
	_refresh_talk()


# Now and then someone you're not talking to mutters something.
func _on_idle_timeout() -> void:
	if _run != null and is_visible_in_tree():
		var candidates: Array[String] = []
		for id in _slots:
			if id != _selected and not _slots[id].is_speaking():
				candidates.append(id)
		if not candidates.is_empty():
			var id: String = candidates.pick_random()
			var line := _run.idle_line(id, _last_idle.get(id, ""))
			if line != "":
				_slots[id].say(line, 4.0)
				_last_idle[id] = line
	_idle_timer.start(randf_range(7.0, 11.0))


func _on_visibility_changed() -> void:
	if not visible:
		_idle_timer.stop()


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
