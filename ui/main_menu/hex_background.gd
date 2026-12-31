extends Control
## Animated hex-grid backdrop for menu screens.

const HEX_SIZE := 46.0

var _time := 0.0
var _outline := PackedVector2Array() # one hexagon around the origin, closed; built once and moved with a draw transform


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 7:
		var angle := deg_to_rad(60.0 * i)
		_outline.append(Vector2(cos(angle), sin(angle)) * HEX_SIZE * 0.95)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.03, 0.06))
	var hex_h := sqrt(3.0) * HEX_SIZE
	var cols := int(size.x / (1.5 * HEX_SIZE)) + 2
	var rows := int(size.y / hex_h) + 2
	for c in cols:
		for r in rows:
			var center := Vector2(c * 1.5 * HEX_SIZE, r * hex_h + (hex_h * 0.5 if c % 2 == 1 else 0.0))
			var pulse := 0.5 + 0.5 * sin(_time * 0.6 + c * 0.35 + r * 0.5)
			var color := Color(0.2, 0.8, 1.0, 0.04 + 0.07 * pulse)
			draw_set_transform(center) # the shared outline, moved: no points are built per hexagon per frame
			draw_polyline(_outline, color, 1.5, true)
	draw_set_transform(Vector2.ZERO)
