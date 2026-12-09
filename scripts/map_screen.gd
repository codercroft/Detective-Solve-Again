class_name MapScreen
extends Control
## The town map: a drawn block with one clickable tile per location.
## Tile positions (x, y as percent of the map) and colours come from locations.json.
## The little white marker is the player; it tweens to the chosen tile.

signal location_chosen(location_id: String)

# Tint laid over the map for each time of day (colour + strength).
const TINTS := {
	"morning": Color(1.0, 0.8, 0.5, 0.22),
	"noon": Color(1.0, 1.0, 0.9, 0.08),
	"afternoon": Color(1.0, 0.9, 0.6, 0.12),
	"evening": Color(1.0, 0.45, 0.15, 0.32),
	"night": Color(0.03, 0.06, 0.28, 0.62),
}

# The drawn town. Rectangles are (x, y, width, height) in percent of the map.
const GRASS := Color(0.17, 0.27, 0.21)
const STREET := Color(0.31, 0.32, 0.36)
const STREET_MARK := Color(0.55, 0.56, 0.6)
const STREETS := [Rect2(0, 44, 100, 12), Rect2(28, 0, 7, 100), Rect2(66, 0, 7, 100)]
const BLOCKS := [
	Rect2(3, 5, 22, 34), Rect2(38, 5, 25, 34), Rect2(75, 5, 22, 34),
	Rect2(3, 61, 22, 34), Rect2(38, 61, 25, 34), Rect2(75, 61, 22, 34),
]
const BLOCK_COLORS := [Color(0.24, 0.30, 0.27), Color(0.27, 0.27, 0.30)]

const MARKER_SIZE := 24.0

var _tiles: Dictionary = {}     # location id -> Button
var _marker_loc := ""           # location the marker is at (or heading to)
var _part := ""                 # current time of day ("morning", ...)
var _tween: Tween = null
var _tint_tween: Tween = null

@onready var tint: ColorRect = %Tint
@onready var icons: Control = %Icons
@onready var marker: Panel = %Marker
@onready var message_panel: PanelContainer = %MessagePanel
@onready var message_label: Label = %MessageLabel


func _ready() -> void:
	resized.connect(_on_resized)


## Builds one tile per location in locations.json. Call once.
func setup() -> void:
	for id in GameData.get_all_location_ids():
		var tile := _make_tile(id)
		icons.add_child(tile)
		_tiles[id] = tile
	_marker_loc = GameData.HOTEL_LOCATION
	_layout()
	_layout.call_deferred()


## Start of a new run: marker back at the hotel, messages cleared.
func reset() -> void:
	if _tween != null:
		_tween.kill()
	_marker_loc = GameData.HOTEL_LOCATION
	set_locked(false)
	show_message("")
	_layout()


## Sets the time-of-day tint (and the "Hotel (sleep)" label at night).
func set_slot(slot_id: String) -> void:
	var parts := slot_id.split("_")
	if parts.size() < 2 or parts[1] == _part:
		return
	var first := _part == ""
	_part = parts[1]
	var target: Color = TINTS.get(_part, Color(1, 1, 1, 0))
	if _tint_tween != null:
		_tint_tween.kill()
	if first:
		tint.color = target
	else:
		_tint_tween = create_tween()
		_tint_tween.tween_property(tint, "color", target, 0.6)
	for id in _tiles:
		_tiles[id].text = _tile_text(id)
	_layout()


## Greys out the tiles while the marker is walking (or a pop-up is open).
func set_locked(locked: bool) -> void:
	for id in _tiles:
		_tiles[id].disabled = locked


## Moves the marker to a location. Use with await: it finishes when it arrives.
func travel_to(location_id: String) -> void:
	if _tween != null:
		_tween.kill()
	_marker_loc = location_id
	var target := _marker_spot(location_id)
	var seconds := clampf(marker.position.distance_to(target) / 900.0, 0.25, 0.9)
	_tween = create_tween()
	_tween.tween_property(marker, "position", target, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await _tween.finished


## Shows a short message at the top of the map (empty text hides it).
func show_message(text: String) -> void:
	message_label.text = text
	message_panel.visible = text != ""


# ---------- Drawing ----------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), GRASS)
	for i in BLOCKS.size():
		draw_rect(_pct(BLOCKS[i]), BLOCK_COLORS[i % 2])
	for street in STREETS:
		draw_rect(_pct(street), STREET)
	# Dashed centre lines on the streets.
	var y := size.y * 0.5
	var x := 0.0
	while x < size.x:
		draw_rect(Rect2(x, y - 2.0, 22.0, 4.0), STREET_MARK)
		x += 46.0
	for vx in [0.315, 0.695]:
		var yy := 0.0
		while yy < size.y:
			draw_rect(Rect2(size.x * vx - 2.0, yy, 4.0, 22.0), STREET_MARK)
			yy += 46.0


# Converts a percent rectangle to pixels.
func _pct(r: Rect2) -> Rect2:
	return Rect2(r.position.x * size.x / 100.0, r.position.y * size.y / 100.0,
			r.size.x * size.x / 100.0, r.size.y * size.y / 100.0)


# ---------- Tiles & layout ----------

func _make_tile(id: String) -> Button:
	var color := GameData.get_location_color(id)
	var tile := Button.new()
	tile.text = _tile_text(id)
	tile.custom_minimum_size = Vector2(112, 56)
	tile.add_theme_stylebox_override("normal", _tile_style(color))
	tile.add_theme_stylebox_override("hover", _tile_style(color.lightened(0.2)))
	tile.add_theme_stylebox_override("pressed", _tile_style(color.darkened(0.2)))
	tile.add_theme_stylebox_override("disabled", _tile_style(Color(color, 0.6)))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]:
		tile.add_theme_color_override(c, Color.WHITE)
	tile.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	tile.add_theme_constant_override("outline_size", 4)
	tile.pressed.connect(func(): location_chosen.emit(id))
	return tile


func _tile_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(10)
	style.set_border_width_all(2)
	style.border_color = Color(0, 0, 0, 0.4)
	style.set_content_margin_all(10)
	return style


func _tile_text(id: String) -> String:
	var text := GameData.get_location_name(id)
	if id == GameData.HOTEL_LOCATION and _part == "night":
		text += "\n(sleep)"
	return text


# Pixel position of a location's centre on the map.
func _loc_px(id: String) -> Vector2:
	var pct := GameData.get_location_pos(id)
	return Vector2(pct.x * size.x / 100.0, pct.y * size.y / 100.0)


# Where the marker stands for a location: just below the tile's centre.
func _marker_spot(id: String) -> Vector2:
	if not _tiles.has(id):
		return size / 2.0
	var tile: Button = _tiles[id]
	return _loc_px(id) + Vector2(-MARKER_SIZE / 2.0, tile.size.y / 2.0 - 8.0)


func _layout() -> void:
	for id in _tiles:
		var tile: Button = _tiles[id]
		tile.size = tile.get_combined_minimum_size()
		tile.position = _loc_px(id) - tile.size / 2.0
	if _tween == null or not _tween.is_running():
		marker.position = _marker_spot(_marker_loc)


func _on_resized() -> void:
	queue_redraw()
	_layout()
