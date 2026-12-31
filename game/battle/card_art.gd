class_name CardArt
extends Control
## The picture area of a UnitCard, filling the whole card. For now a placeholder: a dark team-tinted field with a
## faint hex pattern and the faction symbol (or a big hexagon) in the middle. Replace with the unit's picture.

var _tint := Color.WHITE
var _symbol: Texture2D


func show_art(tint: Color, symbol: Texture2D) -> void:
	_tint = tint
	_symbol = symbol
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _tint.darkened(0.7))
	var radius := 20.0
	var step_x := radius * 1.5
	var step_y := radius * sqrt(3.0)
	var col := 0
	var x := 0.0
	while x < size.x + radius:
		var y := (step_y * 0.5) if col % 2 == 1 else 0.0
		while y < size.y + radius:
			var points := PackedVector2Array()
			for i in 7:
				var angle := TAU * i / 6.0
				points.append(Vector2(x, y) + Vector2(cos(angle), sin(angle)) * (radius - 1.0))
			draw_polyline(points, Color(_tint, 0.22), 1.0, true)
			y += step_y
		x += step_x
		col += 1
	var center := size * 0.5 + Vector2(40.0, -4.0)
	if _symbol != null:
		draw_texture_rect(_symbol, Rect2(center - Vector2(70, 70), Vector2(140, 140)), false, Color(1, 1, 1, 0.9))
	else:
		var hex := PackedVector2Array()
		for i in 7:
			var angle := TAU * i / 6.0
			hex.append(center + Vector2(cos(angle), sin(angle)) * 62.0)
		draw_colored_polygon(hex.slice(0, 6), Color(_tint, 0.35))
		draw_polyline(hex, _tint.lightened(0.2), 3.0, true)
