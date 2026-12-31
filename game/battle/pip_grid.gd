class_name PipGrid
extends GridContainer
## A block of small square boxes for a unit card: a stat's pips (double-stacked, lost points in red) or the
## 12-box Total Damage bar. Boxes are Panel nodes; set `rows` (2 for stats, 1 for damage) and `pip_size` in the
## scene, set the gaps with the h/v separation overrides, then call show_stat() or show_damage().

const PAPER := Color(0.97, 0.98, 1.0)
const BLACK := Color(0, 0, 0)
const LOST := Color(0.85, 0.2, 0.2)

@export var pip_size := 9.0
@export var rows := 2
@export var lost_border := BLACK ## the outline of a lost box (stat pips use paper, the damage bar black)

var _full_style: StyleBoxFlat
var _lost_style: StyleBoxFlat


func _ready() -> void:
	_full_style = _box(Color(PAPER, 0.9), BLACK)
	_lost_style = _box(LOST, lost_border)


## `maximum` boxes; the first `value` are full, the rest lost.
func show_stat(value: int, maximum: int) -> void:
	_show(maximum, func(i: int) -> bool: return i >= value)


## `total` boxes; the first `taken` are filled in (damage), the rest empty.
func show_damage(taken: int, total: int) -> void:
	_show(total, func(i: int) -> bool: return i < taken)


func _show(total: int, is_lost: Callable) -> void:
	if get_child_count() != total:
		for child in get_children():
			remove_child(child)
			child.queue_free()
		for k in total:
			var pip := Panel.new()
			pip.custom_minimum_size = Vector2(pip_size, pip_size)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(pip)
	columns = maxi(ceili(total / float(rows)), 1)
	# The grid fills row by row, but pips are numbered down each column (0 above 1, 2 above 3...).
	for k in total:
		var row := k / columns
		var column := k % columns
		var lost: bool = is_lost.call(column * rows + row)
		(get_child(k) as Panel).add_theme_stylebox_override("panel", _lost_style if lost else _full_style)


func _box(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	return style
