class_name LocationScreen
extends Control
## What you see after arriving somewhere: the place, the time, and a portrait
## for each NPC present. Click a portrait to get the two questions.
## It only reports clicks; game.gd asks RunState.

signal question_requested(npc_id: String, question_id: String)
signal back_pressed

var _run: RunState
var _selected := ""            # NPC id currently being talked to
var _answers := {}             # npc id -> last answer shown this visit
var _group := ButtonGroup.new()

@onready var name_label: Label = %NameLabel
@onready var when_label: Label = %WhenLabel
@onready var empty_label: Label = %EmptyLabel
@onready var portraits: HFlowContainer = %Portraits
@onready var talk_panel: PanelContainer = %TalkPanel
@onready var talk_title: Label = %TalkTitle
@onready var questions: HFlowContainer = %Questions
@onready var answer_label: Label = %AnswerLabel
@onready var back_button: Button = %BackButton


func _ready() -> void:
	back_button.pressed.connect(func(): back_pressed.emit())


## Call right after the player arrives (run.chosen_location is set).
func show_location(run: RunState) -> void:
	_run = run
	_selected = ""
	_answers.clear()
	name_label.text = GameData.get_location_name(run.chosen_location)
	when_label.text = run.slot_long()
	_clear(portraits)
	var present := run.npcs_at(run.chosen_location)
	empty_label.visible = present.is_empty()
	for npc_id in present:
		portraits.add_child(_make_portrait(npc_id))
	_refresh_talk()


## Remember what an NPC just said so it stays on screen.
func show_answer(npc_id: String, text: String) -> void:
	_answers[npc_id] = text


## Redraws the question buttons (greys out the ones already asked).
func refresh() -> void:
	_refresh_talk()


func _refresh_talk() -> void:
	talk_panel.visible = _selected != ""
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
	var answer: String = _answers.get(_selected, "")
	answer_label.text = '"%s"' % answer if answer != "" else ""


func _on_portrait_pressed(npc_id: String) -> void:
	_selected = npc_id
	_refresh_talk()


# A coloured rounded rectangle with the NPC's initial and name.
func _make_portrait(npc_id: String) -> Button:
	var color := GameData.get_npc_color(npc_id)
	var button := Button.new()
	button.toggle_mode = true
	button.button_group = _group
	button.custom_minimum_size = Vector2(150, 190)
	button.add_theme_stylebox_override("normal", _portrait_style(color, false))
	button.add_theme_stylebox_override("hover", _portrait_style(color.lightened(0.15), false))
	button.add_theme_stylebox_override("pressed", _portrait_style(color, true))
	button.add_theme_stylebox_override("hover_pressed", _portrait_style(color, true))
	button.pressed.connect(_on_portrait_pressed.bind(npc_id))

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var npc_name := _run.npc_name(npc_id)
	var initial := Label.new()
	initial.text = npc_name.substr(0, 1).to_upper()
	initial.theme_type_variation = &"HugeLabel"
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(initial)

	var name_text := Label.new()
	name_text.text = npc_name
	name_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(name_text)
	for label in [initial, name_text]:
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		label.add_theme_constant_override("outline_size", 4)
	return button


func _portrait_style(color: Color, selected: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(16)
	style.set_border_width_all(4 if selected else 0)
	style.border_color = Color.WHITE
	return style


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
