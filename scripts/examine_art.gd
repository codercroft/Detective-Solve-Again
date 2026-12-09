class_name ExamineArt
extends Control
## Placeholder "photo" for the Examine panel, drawn from simple shapes.
## Objects are a big coloured shape; traces are a scatter of smudges.

var _kind := "object"
var _color := Color.WHITE
var _seed := 0


func setup(kind: String, color: Color, seed_value: int) -> void:
	_kind = kind
	_color = color
	_seed = seed_value
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.09, 0.13))
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed  # same item = same picture every time
	var mid := size / 2.0
	if _kind == "object":
		draw_rect(Rect2(mid - Vector2(110, 50), Vector2(220, 100)), _color)
		draw_rect(Rect2(mid - Vector2(110, 50), Vector2(220, 14)), _color.lightened(0.15))
		draw_rect(Rect2(mid + Vector2(110, -15), Vector2(60, 30)), _color.darkened(0.25))
		draw_circle(mid + Vector2(-50, 5), 28.0, _color.lightened(0.3))
	else:
		for i in 9:
			var at := Vector2(rng.randf_range(0.1, 0.9) * size.x, rng.randf_range(0.15, 0.85) * size.y)
			draw_circle(at, rng.randf_range(8.0, 30.0), Color(0.6, 0.56, 0.5, 0.55))
		for i in 4:
			var at := Vector2(rng.randf_range(0.1, 0.8) * size.x, rng.randf_range(0.2, 0.8) * size.y)
			draw_rect(Rect2(at, Vector2(rng.randf_range(30.0, 80.0), rng.randf_range(6.0, 14.0))), Color(0.35, 0.33, 0.3, 0.8))
