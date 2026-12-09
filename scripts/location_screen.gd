class_name LocationScreen
extends Control
## What you see after arriving somewhere: the place, the time, and an NPC slot
## (speech bubble + portrait) for each NPC present. Click a portrait to get the
## questions. Greetings and idle mutters are shown here but are NOT notes.
## It only reports clicks; game.gd asks RunState.

signal question_requested(npc_id: String, question_id: String)
signal back_pressed

const SlotScene: PackedScene = preload("res://scenes/npc_slot.tscn")

var _run: RunState
var _selected := ""            # NPC id currently being talked to
var _slots: Dictionary = {}    # npc id -> NpcSlot
var _last_idle: Dictionary = {}  # npc id -> last idle line (to avoid repeats)
var _idle_timer := Timer.new()

@onready var name_label: Label = %NameLabel
@onready var when_label: Label = %WhenLabel
@onready var empty_label: Label = %EmptyLabel
@onready var hint_label: Label = %HintLabel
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
	when_label.text = run.slot_long()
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
	_idle_timer.start(randf_range(7.0, 11.0))


## Show an answer in the speaker's bubble.
func show_answer(npc_id: String, text: String) -> void:
	if text != "" and _slots.has(npc_id):
		_slots[npc_id].say(text)


## Redraws the question buttons (greys out the ones already asked).
func refresh() -> void:
	_refresh_talk()


func _refresh_talk() -> void:
	hint_label.visible = _selected == "" and not _slots.is_empty()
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
