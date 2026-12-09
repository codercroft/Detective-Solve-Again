extends Control
## The main play screen. It only draws things and passes clicks to RunState;
## all game rules live in run_state.gd.

const AccuseScene: PackedScene = preload("res://scenes/accuse.tscn")
const EndScene: PackedScene = preload("res://scenes/end_screen.tscn")

var run: RunState
var _log_shown := 0          # how many notebook lines are already on screen
var _overlay: Control = null # the accuse / end-screen pop-up, if one is open

@onready var time_label: Label = %TimeLabel
@onready var debug_label: Label = %DebugLabel
@onready var location_row: HFlowContainer = %LocationRow
@onready var npc_list: VBoxContainer = %NpcList
@onready var status_label: Label = %StatusLabel
@onready var end_slot_button: Button = %EndSlotButton
@onready var accuse_button: Button = %AccuseButton
@onready var notebook: RichTextLabel = %Notebook


func _ready() -> void:
	end_slot_button.pressed.connect(_on_end_slot_pressed)
	accuse_button.pressed.connect(_on_accuse_pressed)
	_new_run()


# F1 shows/hides the culprits (testing only).
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		debug_label.visible = not debug_label.visible


func _new_run() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	run = RunState.new()
	notebook.clear()
	_log_shown = 0
	status_label.text = ""
	_refresh()


# Redraws everything from the current RunState.
func _refresh() -> void:
	time_label.text = run.slot_title()
	debug_label.text = "DEBUG - culprits: " + ", ".join(run.culprit_names())
	end_slot_button.text = "End slot (sleep until noon)" if run.is_night_slot() else "End slot"

	# Location buttons (locked once you've chosen one this slot).
	_clear_children(location_row)
	for loc_id in GameData.get_all_location_ids():
		var button := Button.new()
		button.text = GameData.get_location_name(loc_id)
		if run.chosen_location == loc_id:
			button.text += "  (you are here)"
		button.disabled = run.chosen_location != "" or run.over
		button.pressed.connect(_on_location_pressed.bind(loc_id))
		location_row.add_child(button)

	# Who is here, with their question buttons.
	_clear_children(npc_list)
	if run.chosen_location == "":
		npc_list.add_child(_make_label("Choose a location above to see who is there."))
	else:
		var present: Array = run.npcs_at(run.chosen_location)
		if present.is_empty():
			npc_list.add_child(_make_label("Nobody is here."))
		for npc_id in present:
			npc_list.add_child(_make_npc_row(npc_id))

	# Notebook: only append the new lines (it scrolls to the bottom by itself).
	while _log_shown < run.log_lines.size():
		notebook.add_text(run.log_lines[_log_shown] + "\n")
		_log_shown += 1


func _make_npc_row(npc_id: String) -> Control:
	var box := VBoxContainer.new()
	box.add_child(_make_label(run.npc_name(npc_id)))
	var buttons := HFlowContainer.new()
	for q_id in RunState.QUESTION_IDS:
		var button := Button.new()
		button.text = RunState.QUESTIONS[q_id]
		button.disabled = run.has_asked(npc_id, q_id)  # once per question per run
		button.pressed.connect(_on_question_pressed.bind(npc_id, q_id))
		buttons.add_child(button)
	box.add_child(buttons)
	return box


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


# ---------- Button handlers ----------

func _on_location_pressed(location_id: String) -> void:
	status_label.text = ""
	run.go_to(location_id)
	_refresh()


func _on_question_pressed(npc_id: String, question_id: String) -> void:
	run.ask(npc_id, question_id)
	_refresh()


func _on_end_slot_pressed() -> void:
	status_label.text = run.end_slot()
	_refresh()
	_check_for_end()


func _on_accuse_pressed() -> void:
	if _overlay != null:
		return
	var popup = AccuseScene.instantiate()
	add_child(popup)
	_overlay = popup
	popup.setup(GameData.get_all_npcs())
	popup.accused.connect(_on_accused)
	popup.cancelled.connect(_close_overlay)


func _on_accused(ids: Array) -> void:
	_close_overlay()
	run.accuse(ids)
	_refresh()
	_check_for_end()


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


# If the run just ended (accused, or time ran out) show the end screen.
func _check_for_end() -> void:
	if not run.over:
		return
	var screen = EndScene.instantiate()
	add_child(screen)
	_overlay = screen
	screen.show_result(run.won, run.end_reason, run.culprit_names())
	screen.new_run_requested.connect(_new_run)
