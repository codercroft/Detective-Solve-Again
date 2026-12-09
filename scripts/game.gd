extends Control
## The main play screen. It owns the top bar and switches between the map,
## the location view and the notebook. It only shows things and passes clicks
## to RunState; all game rules live in run_state.gd.

const AccuseScene: PackedScene = preload("res://scenes/accuse.tscn")
const ExamineScene: PackedScene = preload("res://scenes/examine.tscn")
const EndScene: PackedScene = preload("res://scenes/end_screen.tscn")

var run: RunState
var _notes_seen := 0          # notes the player has already looked at
var _busy := false            # true while the marker is walking
var _overlay: Control = null  # the accuse / end-screen pop-up, if one is open
var _pips: Array[ColorRect] = []

@onready var day_label: Label = %DayLabel
@onready var time_label: Label = %TimeLabel
@onready var pips: HBoxContainer = %Pips
@onready var debug_panel: PanelContainer = %DebugPanel
@onready var debug_label: Label = %DebugLabel
@onready var accuse_button: Button = %AccuseButton
@onready var notebook_button: Button = %NotebookButton
@onready var badge: PanelContainer = %Badge
@onready var badge_count: Label = %BadgeCount
@onready var fade: ColorRect = %Fade
@onready var fade_label: Label = %FadeLabel
@onready var map_screen: MapScreen = %MapScreen
@onready var location_screen: LocationScreen = %LocationScreen
@onready var notebook_screen: NotebookScreen = %NotebookScreen


func _ready() -> void:
	_build_pips()
	accuse_button.pressed.connect(_on_accuse_pressed)
	notebook_button.toggled.connect(_on_notebook_toggled)
	map_screen.location_chosen.connect(_on_location_chosen)
	location_screen.question_requested.connect(_on_question_requested)
	location_screen.back_pressed.connect(_on_back_pressed)
	location_screen.item_pressed.connect(_on_item_pressed)
	location_screen.evidence_requested.connect(_on_evidence_requested)
	location_screen.search_requested.connect(_on_search_requested)
	notebook_screen.examine_requested.connect(_on_examine_requested)
	map_screen.setup()
	_new_run()


# F1 shows/hides the culprits (testing only).
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		debug_panel.visible = not debug_panel.visible


func _new_run() -> void:
	_close_overlay()
	run = RunState.new()
	_busy = false
	_notes_seen = run.notes.size()  # the opening note doesn't count as unread
	fade.visible = false
	fade.modulate.a = 0.0
	map_screen.reset()
	notebook_screen.reset()
	notebook_button.set_pressed_no_signal(false)
	notebook_screen.visible = false
	_show_screen(map_screen)
	_refresh()


# Updates the top bar, the map tint and the notebook badge.
func _refresh() -> void:
	day_label.text = run.day_name() if not run.over else "Case closed"
	time_label.text = run.part_name()
	debug_label.text = "DEBUG (F1)\n" + run.debug_summary()
	map_screen.set_slot(run.current_slot_id())
	_refresh_pips()
	_refresh_badge()


func _show_screen(screen: Control) -> void:
	map_screen.visible = screen == map_screen
	location_screen.visible = screen == location_screen


# ---------- Top bar ----------

# One small square per time slot, with a wider gap between days.
func _build_pips() -> void:
	for i in GameData.SLOT_IDS.size():
		if i > 0 and i % 5 == 0:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(8, 0)
			pips.add_child(gap)
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(12, 20)
		pips.add_child(pip)
		_pips.append(pip)


func _refresh_pips() -> void:
	for i in _pips.size():
		var which := "future"
		if run.over or i < run.slot_index:
			which = "past"
		elif i == run.slot_index:
			which = "current"
		_pips[i].color = get_theme_color(which, "SlotPips")


func _refresh_badge() -> void:
	var unread := run.notes.size() - _notes_seen
	badge.visible = unread > 0
	badge_count.text = str(unread)


func _on_notebook_toggled(open: bool) -> void:
	notebook_screen.visible = open
	if open:
		_notes_seen = run.notes.size()  # opening clears the badge
		notebook_screen.show_notes(run)
	_refresh_badge()


# ---------- Map and location ----------

func _on_location_chosen(location_id: String) -> void:
	if _busy or run.over or _overlay != null:
		return
	_busy = true
	var this_run := run
	map_screen.set_locked(true)
	map_screen.show_message("")
	await map_screen.travel_to(location_id)
	if run != this_run or run.over:
		return  # a new run started (or the game ended) while walking
	_busy = false
	if run.is_sleep_choice(location_id):
		_after_slot_change(run.sleep_at_hotel())
		return
	run.go_to(location_id)
	location_screen.show_location(run)
	_show_screen(location_screen)
	_refresh()


func _on_question_requested(npc_id: String, question_id: String) -> void:
	var answer := run.ask(npc_id, question_id)
	location_screen.show_answer(npc_id, answer)
	location_screen.refresh()
	_refresh()


# Clicked an object or trace: write it down and look at it up close.
func _on_item_pressed(key: String) -> void:
	run.log_item(key)
	run.examine(key)
	location_screen.refresh()
	_refresh()
	_open_examine(key)


# Clicked a search spot.
func _on_search_requested(spot_id: String) -> void:
	run.search_spot(spot_id)
	location_screen.refresh()
	_refresh()


# "Examine" in the notebook: free, works on anything already found.
func _on_examine_requested(key: String) -> void:
	if _overlay != null:
		return
	run.examine(key)
	_refresh()
	if notebook_screen.visible:
		_notes_seen = run.notes.size()
		notebook_screen.show_notes(run)
	_open_examine(key)


func _open_examine(key: String) -> void:
	if _overlay != null:
		return
	var data := run.examine_data(key)
	if data.is_empty():
		return
	var popup = ExamineScene.instantiate()
	add_child(popup)
	_overlay = popup
	popup.show_item(data)
	popup.closed.connect(_on_examine_closed)


func _on_examine_closed() -> void:
	_close_overlay()
	location_screen.refresh()
	_refresh()
	if notebook_screen.visible:
		_notes_seen = run.notes.size()
		notebook_screen.show_notes(run)


# "Ask about..." chosen: ask an NPC about a piece of evidence.
func _on_evidence_requested(npc_id: String, key: String) -> void:
	var answer := run.ask_about(npc_id, key)
	location_screen.show_answer(npc_id, answer)
	location_screen.refresh()
	_refresh()


# "Back to map" = end the time slot.
func _on_back_pressed() -> void:
	_after_slot_change(run.end_slot())


# Time moved on: fade to black (showing the new day/time), go back to the map,
# fade in, then show any wake-up / slept-in message.
func _after_slot_change(message: String) -> void:
	var this_run := run
	_busy = true
	fade_label.text = ""
	fade.visible = true  # the black screen also blocks clicks
	var fade_out := create_tween()
	fade_out.tween_property(fade, "modulate:a", 1.0, 0.35)
	await fade_out.finished
	if run != this_run:
		return
	map_screen.set_locked(false)
	map_screen.show_message(message)
	_show_screen(map_screen)
	_refresh()
	fade_label.text = "Case closed" if run.over else "%s - %s" % [run.day_name(), run.part_name()]
	await get_tree().create_timer(0.7).timeout
	if run != this_run:
		return
	var fade_in := create_tween()
	fade_in.tween_property(fade, "modulate:a", 0.0, 0.35)
	await fade_in.finished
	fade.visible = false
	_busy = false
	_check_for_end()


# ---------- Accusing and ending ----------

func _on_accuse_pressed() -> void:
	if _overlay != null or run.over:
		return
	var popup = AccuseScene.instantiate()
	add_child(popup)
	_overlay = popup
	popup.setup(GameData.get_all_npcs(), run.statuses)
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
