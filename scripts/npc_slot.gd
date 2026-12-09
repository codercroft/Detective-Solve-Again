class_name NpcSlot
extends VBoxContainer
## One NPC in the location view: a speech bubble above a placeholder portrait.
## Handles the placeholder animations: slide/fade in, idle bob, typewriter
## speech, and a little "talking" bounce while the line types out.

signal clicked(npc_id: String)

const SECONDS_PER_CHAR := 0.025  # typewriter speed

var npc_id := ""
var _index := 0                  # used to keep the bobbing out of sync
var _speech_id := 0              # bumped on every new line
var _speaking := false
var _linger := 0.0               # seconds the bubble stays after typing (0 = stays)
var _type_tween: Tween
var _fade_tween: Tween
var _bounce_tween: Tween
var _bob_tween: Tween
var _color := Color.WHITE        # portrait colour

@onready var bubble: PanelContainer = %Bubble
@onready var bubble_label: Label = %BubbleLabel
@onready var bob: Control = %Bob
@onready var portrait: Button = %Portrait
@onready var initial_label: Label = %Initial
@onready var name_label: Label = %NameLabel


## Call right after adding to the tree.
func setup(id: String, display_name: String, color: Color, index: int) -> void:
	npc_id = id
	_index = index
	initial_label.text = display_name.substr(0, 1).to_upper()
	name_label.text = display_name
	for label in [initial_label, name_label]:
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		label.add_theme_constant_override("outline_size", 4)
	_color = color
	set_selected(false)
	bubble.modulate.a = 0.0  # no line yet
	bubble.gui_input.connect(_on_bubble_input)
	portrait.pressed.connect(func(): clicked.emit(npc_id))
	modulate.a = 0.0         # hidden until play_arrival()
	bob.position.x = 60.0


## Highlights the portrait (white border) while you're talking to this NPC.
func set_selected(selected: bool) -> void:
	portrait.add_theme_stylebox_override("normal", _style(_color, selected))
	portrait.add_theme_stylebox_override("hover", _style(_color.lightened(0.15), selected))
	portrait.add_theme_stylebox_override("pressed", _style(_color, true))


## Slide + fade in, then start the idle bob.
func play_arrival(delay: float) -> void:
	var t := create_tween().set_parallel(true)
	t.tween_property(self, "modulate:a", 1.0, 0.4).set_delay(delay)
	t.tween_property(bob, "position:x", 0.0, 0.45).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	create_tween().tween_callback(_start_bob).set_delay(delay + 0.5 + 0.25 * _index)


func is_speaking() -> bool:
	return _speaking


## Types a line into the bubble. linger > 0 makes the bubble fade out afterwards.
func say(text: String, linger: float = 0.0) -> void:
	_kill_speech()
	_speech_id += 1
	_linger = linger
	_speaking = true
	bubble_label.text = text
	bubble_label.visible_characters = 0
	bubble.modulate.a = 1.0
	_start_bounce()
	_type_tween = create_tween()
	_type_tween.tween_property(bubble_label, "visible_characters", text.length(), maxf(0.3, text.length() * SECONDS_PER_CHAR))
	_type_tween.finished.connect(_after_typing)


## Says a line after a delay, unless something else was said in the meantime.
func say_after(delay: float, text: String, linger: float = 0.0) -> void:
	create_tween().tween_callback(_say_if_unchanged.bind(_speech_id, text, linger)).set_delay(delay)


## Finish the current line instantly (click to skip).
func skip() -> void:
	if not _speaking:
		return
	if _type_tween != null:
		_type_tween.kill()
	bubble_label.visible_ratio = 1.0
	_after_typing()


# ---------- Private ----------

func _say_if_unchanged(token: int, text: String, linger: float) -> void:
	if _speech_id == token:
		say(text, linger)


func _after_typing() -> void:
	_speaking = false
	_stop_bounce()
	if _linger > 0.0:
		_fade_tween = create_tween()
		_fade_tween.tween_interval(_linger)
		_fade_tween.tween_property(bubble, "modulate:a", 0.0, 0.5)


func _kill_speech() -> void:
	for tween in [_type_tween, _fade_tween]:
		if tween != null:
			tween.kill()
	_stop_bounce()


func _on_bubble_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		skip()


# Gentle up/down float. Period differs per slot so they drift out of sync.
func _start_bob() -> void:
	var period := 1.0 + 0.17 * float(_index % 5)
	_bob_tween = create_tween().set_loops()
	_bob_tween.tween_property(bob, "position:y", -4.0, period).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_bob_tween.tween_property(bob, "position:y", 4.0, period).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# Quick hops while the line types out.
func _start_bounce() -> void:
	_stop_bounce()
	_bounce_tween = create_tween().set_loops()
	_bounce_tween.tween_property(portrait, "position:y", -6.0, 0.1).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_bounce_tween.tween_property(portrait, "position:y", 6.0, 0.1).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func _stop_bounce() -> void:
	if _bounce_tween != null:
		_bounce_tween.kill()
	portrait.position.y = 0.0


func _style(color: Color, selected: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(16)
	style.set_border_width_all(4 if selected else 0)
	style.border_color = Color.WHITE
	return style
