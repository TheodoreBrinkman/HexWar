class_name FieldEditor
extends Control
## Setup editor for the height-map table, shown over the lobby: pick the surface and seed, then place pieces (hills,
## woods, buildings...) with the mouse. Emits finished(layout, accepted); the layout is FieldMap.layout().
## Left click places the selected piece, right click removes the piece under the cursor, Q/E turn it, wheel zooms,
## middle drag or WASD pans. With "Paint with brush" on, dragging with the left button paints the selected foliage type
## and dragging with the right button rubs paint out. The widgets and the 3D table live in field_editor.tscn; build one with create().

signal finished(layout: Dictionary, accepted: bool)

const SCENE_PATH := "res://game/field/field_editor.tscn"

var _presets: Array = []
var _piece_ids: Array = []
var _yaw := 0.0
var _focus := Vector3(270.0, 0.0, 180.0)
var _distance := 430.0
var _cursor := Vector2(-1.0, -1.0)
var _initial: Dictionary = {}
var _stroke_button := MOUSE_BUTTON_NONE # the button painting right now
var _stroke_from := Vector2.ZERO # where the last stroke ended (x, z)

@onready var map: FieldMap = %Map
@onready var camera: Camera3D = %Camera
@onready var _surface_option: OptionButton = %SurfaceOption
@onready var _seed_spin: SpinBox = %SeedSpin
@onready var _piece_list: ItemList = %PieceList
@onready var _info: Label = %InfoLabel
@onready var _container: SubViewportContainer = %ViewContainer
@onready var _ghost: MeshInstance3D = %Ghost
@onready var _paint_check: CheckBox = %PaintCheck
@onready var _brush_spin: SpinBox = %BrushSpin


static func create() -> FieldEditor:
	return (load(SCENE_PATH) as PackedScene).instantiate() as FieldEditor


## `layout`: the table to start from ({} = a flat table). Call after the editor is in the tree.
func open(layout: Dictionary) -> void:
	_initial = layout.duplicate(true)
	if layout.is_empty():
		map.generate("flat", 1)
	else:
		map.load_layout(layout)
	_surface_option.select(maxi(_presets.find(map.preset), 0))
	_seed_spin.set_value_no_signal(map.seed_number)
	_refresh_info()


func _ready() -> void:
	_brush_spin.suffix = "in"
	_presets = HeightField.PRESETS.keys()
	for preset: String in _presets:
		_surface_option.add_item(preset.capitalize())
	_piece_ids = FieldPieces.ids()
	for id: String in _piece_ids:
		_piece_list.add_item(str(FieldPieces.piece(id)["name"]))
	_piece_list.select(0)
	_paint_check.toggled.connect(_on_paint_toggled)
	_piece_list.item_selected.connect(_on_piece_selected)
	_surface_option.item_selected.connect(func(_i: int) -> void: _regenerate())
	_seed_spin.value_changed.connect(func(_v: float) -> void: _regenerate())
	%ClearButton.pressed.connect(_regenerate)
	%DoneButton.pressed.connect(func() -> void: finished.emit(map.layout(), true))
	%CancelButton.pressed.connect(func() -> void: finished.emit(_initial, false))
	_container.gui_input.connect(_on_view_input)
	_container.mouse_exited.connect(func() -> void: _cursor = Vector2(-1.0, -1.0))
	map.generate("flat", 1)
	_place_camera()
	_refresh_info()


func _regenerate() -> void:
	map.generate(str(_presets[_surface_option.selected]), int(_seed_spin.value))
	_refresh_info()


func _refresh_info() -> void:
	_info.text = "%d pieces on the table" % map.pieces.size()
	if not map.paint.is_empty():
		_info.text += " (plus painted terrain)"


## Turning the brush on picks a paintable type if the selected piece isn't one.
func _on_paint_toggled(on: bool) -> void:
	_end_stroke()
	if not on or FieldMap.can_paint(_selected_id()):
		return
	for i in _piece_ids.size():
		if FieldMap.can_paint(_piece_ids[i]):
			_piece_list.select(i)
			_piece_list.ensure_current_is_visible()
			return


## Picking a building or a hill goes back to placing pieces.
func _on_piece_selected(_index: int) -> void:
	if not FieldMap.can_paint(_selected_id()):
		_paint_check.button_pressed = false


func _selected_id() -> String:
	var selected := _piece_list.get_selected_items()
	return "" if selected.is_empty() else str(_piece_ids[selected[0]])


func _brush_radius() -> float:
	return _brush_spin.value * Rules.METERS_PER_INCH


func _start_stroke(button: MouseButton, screen_pos: Vector2) -> void:
	var hit := map.pick(camera, screen_pos)
	if hit == FieldMap.NO_HIT:
		return
	_stroke_button = button
	_stroke_from = Vector2(hit.x, hit.z).snappedf(0.1)
	_lay_stroke(_stroke_from)


## Lays a stroke once the cursor has moved far enough from the last one.
func _drag_stroke(screen_pos: Vector2) -> void:
	var hit := map.pick(camera, screen_pos)
	if hit == FieldMap.NO_HIT:
		return
	var to := Vector2(hit.x, hit.z).snappedf(0.1)
	if to.distance_to(_stroke_from) < _brush_radius() * 0.5:
		return
	# A jump across the table (the cursor left the ground and came back) starts afresh instead of joining up.
	if to.distance_to(_stroke_from) > FieldLayout.MAX_STROKE_M:
		_stroke_from = to
	_lay_stroke(to)


func _lay_stroke(to: Vector2) -> void:
	var id := _selected_id() if _stroke_button == MOUSE_BUTTON_LEFT else ""
	map.paint_stroke(id, _stroke_from, to, _brush_radius())
	_stroke_from = to


func _end_stroke() -> void:
	if _stroke_button == MOUSE_BUTTON_NONE:
		return
	_stroke_button = MOUSE_BUTTON_NONE
	map.refresh_paint()
	_refresh_info()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or map == null or map.field == null:
		return
	var move := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	_focus += Vector3(move.x, 0.0, move.y) * _distance * 0.8 * delta
	_place_camera()
	_draw_ghost()


func _place_camera() -> void:
	_focus.x = clampf(_focus.x, 0.0, map.field.width_m)
	_focus.z = clampf(_focus.z, 0.0, map.field.depth_m)
	_focus.y = map.ground_height(_focus.x, _focus.z)
	camera.position = _focus + Vector3(0.0, 0.8, 0.6).normalized() * _distance
	camera.look_at(_focus, Vector3.UP)


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_Q:
		_yaw -= PI / 12.0
	elif event.keycode == KEY_E:
		_yaw += PI / 12.0
	elif event.keycode == KEY_ESCAPE:
		finished.emit(_initial, false)
		get_viewport().set_input_as_handled()


func _on_view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_cursor = event.position
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			_focus += Vector3(-event.relative.x, 0.0, -event.relative.y) * _distance * 0.0016
		if _stroke_button != MOUSE_BUTTON_NONE:
			_drag_stroke(event.position)
	elif event is InputEventMouseButton and not event.pressed:
		if event.button_index == _stroke_button:
			_end_stroke()
	elif event is InputEventMouseButton and _paint_check.button_pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if _stroke_button == MOUSE_BUTTON_NONE:
			_start_stroke(event.button_index, event.position)
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_distance = maxf(_distance * 0.9, 60.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				_distance = minf(_distance * 1.1, 1200.0)
			MOUSE_BUTTON_LEFT:
				var hit := map.pick(camera, event.position)
				if hit != FieldMap.NO_HIT and not _piece_list.get_selected_items().is_empty():
					map.add_piece(_piece_ids[_piece_list.get_selected_items()[0]], Vector2(hit.x, hit.z), _yaw)
					_refresh_info()
			MOUSE_BUTTON_RIGHT:
				var spot := map.pick(camera, event.position)
				if spot != FieldMap.NO_HIT:
					map.remove_piece(map.piece_at(Vector2(spot.x, spot.z)))
					_refresh_info()


## The footprint of the selected piece as a yellow ring on the ground under the cursor.
func _draw_ghost() -> void:
	_ghost.mesh = null
	if _cursor.x < 0.0 or _piece_list.get_selected_items().is_empty():
		return
	var hit := map.pick(camera, _cursor)
	if hit == FieldMap.NO_HIT:
		return
	var data := FieldPieces.piece(_piece_ids[_piece_list.get_selected_items()[0]])
	var xz := Vector2(hit.x, hit.z)
	var points := PackedVector3Array()
	if _paint_check.button_pressed or data["footprint"] == "circle":
		var r: float = _brush_radius() if _paint_check.button_pressed else data["radius"]
		for k in 33:
			points.append(_lift(xz + Vector2.from_angle(k * TAU / 32.0) * r))
	else:
		var half: Vector2 = (data["size"] as Vector2) * 0.5
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
			points.append(_lift(xz + (half * corner).rotated(-_yaw)))
	var colors := PackedColorArray()
	for i in points.size():
		colors.append(Color(1.0, 0.9, 0.2))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
	_ghost.mesh = mesh


func _lift(xz: Vector2) -> Vector3:
	var p := map.ground_position(xz)
	p.y += 0.6
	return p
