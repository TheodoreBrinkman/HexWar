extends Node3D
## Demo of the height-map battlefield. Keys:
##   1 place | 2 draw a path | 3 line of sight | Tab next piece | Q/E turn piece | P next surface | R new seed
##   Left click: act | Right click: remove the piece under the cursor (place mode) or undo the last point (path mode)
##   Middle drag or WASD: pan | mouse wheel: zoom | Enter: finish the path | C: clear the path

enum Mode { PLACE, PATH, LOS }

var map: FieldMap
var camera: Camera3D
var hud: Label
var overlay: MeshInstance3D
var ghost: MeshInstance3D
var mode := Mode.PLACE
var presets: Array = HeightField.PRESETS.keys()
var preset_index := 0
var seed_value := 1
var piece_ids: Array = []
var piece_index := 0
var yaw := 0.0
var path: FieldPath
var los_points: Array[Vector3] = []
var los_result: Dictionary = {}
var message := ""
var focus := Vector3(270.0, 0.0, 180.0)
var distance := 420.0
var cursor := Vector2(-1.0, -1.0)


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.7, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.75, 0.8)
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	camera = Camera3D.new()
	camera.far = 3000.0
	add_child(camera)
	map = FieldMap.new()
	add_child(map)
	overlay = MeshInstance3D.new()
	overlay.material_override = _line_material()
	add_child(overlay)
	ghost = MeshInstance3D.new()
	ghost.material_override = _line_material()
	add_child(ghost)
	var layer := CanvasLayer.new()
	hud = Label.new()
	hud.position = Vector2(12.0, 8.0)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(hud)
	add_child(layer)
	piece_ids = FieldPieces.ids()
	_new_table()


func _line_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	return material


func _new_table() -> void:
	map.generate(presets[preset_index], seed_value)
	path = FieldPath.new(map)
	los_points.clear()
	los_result = {}
	_refresh()


func _process(delta: float) -> void:
	var move := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	focus += Vector3(move.x, 0.0, move.y) * distance * 0.8 * delta
	focus.x = clampf(focus.x, 0.0, map.field.width_m)
	focus.z = clampf(focus.z, 0.0, map.field.depth_m)
	focus.y = map.ground_height(focus.x, focus.z)
	camera.position = focus + Vector3(0.0, 0.8, 0.6).normalized() * distance
	camera.look_at(focus, Vector3.UP)
	_draw_ghost()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		cursor = event.position
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			focus += Vector3(-event.relative.x, 0.0, -event.relative.y) * distance * 0.0016
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				distance = maxf(distance * 0.9, 60.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = minf(distance * 1.1, 1200.0)
			MOUSE_BUTTON_LEFT:
				_click(event.position)
			MOUSE_BUTTON_RIGHT:
				_right_click(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:
				mode = Mode.PLACE
			KEY_2:
				mode = Mode.PATH
			KEY_3:
				mode = Mode.LOS
				los_points.clear()
			KEY_TAB:
				piece_index = (piece_index + 1) % piece_ids.size()
			KEY_Q:
				yaw -= PI / 12.0
			KEY_E:
				yaw += PI / 12.0
			KEY_P:
				preset_index = (preset_index + 1) % presets.size()
				_new_table()
			KEY_R:
				seed_value += 1
				_new_table()
			KEY_C:
				path.clear()
			KEY_ENTER:
				message = "path finished: %s" % str(path.measure())
		_refresh()


func _click(screen: Vector2) -> void:
	var hit := map.pick(camera, screen)
	if hit == FieldMap.NO_HIT:
		return
	var xz := Vector2(hit.x, hit.z)
	message = ""
	match mode:
		Mode.PLACE:
			map.add_piece(piece_ids[piece_index], xz, yaw)
		Mode.PATH:
			message = path.add_point(xz)
		Mode.LOS:
			if los_points.size() >= 2:
				los_points.clear()
			los_points.append(map.standing_position(xz) + Vector3.UP * 3.0)
			if los_points.size() == 2:
				los_result = FieldLOS.check(map, los_points[0], los_points[1])
	_refresh()


func _right_click(screen: Vector2) -> void:
	if mode == Mode.PATH:
		path.undo()
	elif mode == Mode.PLACE:
		var hit := map.pick(camera, screen)
		if hit != FieldMap.NO_HIT:
			map.remove_piece(map.piece_at(Vector2(hit.x, hit.z)))
	_refresh()


## Draws the ghost of the piece to place as a ring (circle or rotated box) on the ground.
func _draw_ghost() -> void:
	ghost.mesh = null
	if mode != Mode.PLACE:
		return
	var hit := map.pick(camera, cursor)
	if hit == FieldMap.NO_HIT:
		return
	var data := FieldPieces.piece(piece_ids[piece_index])
	var points := PackedVector3Array()
	var xz := Vector2(hit.x, hit.z)
	if data["footprint"] == "circle":
		var r: float = data["radius"]
		for k in 33:
			points.append(_lift(xz + Vector2.from_angle(k * TAU / 32.0) * r))
	else:
		var half: Vector2 = (data["size"] as Vector2) * 0.5
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
			points.append(_lift(xz + (Vector2(half.x, half.y) * corner as Vector2).rotated(-yaw)))
	ghost.mesh = _line_mesh(points, Color(1.0, 0.9, 0.2))


func _lift(xz: Vector2) -> Vector3:
	var p := map.ground_position(xz)
	p.y += 0.6
	return p


func _line_mesh(points: PackedVector3Array, color: Color) -> ArrayMesh:
	var colors := PackedColorArray()
	for i in points.size():
		colors.append(color)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
	return mesh


func _refresh() -> void:
	overlay.mesh = null
	var line := path.polyline()
	if line.size() >= 2:
		overlay.mesh = _line_mesh(line, Color(0.2, 0.9, 1.0))
	var lines := ["Surface: %s (seed %d)   Pieces: %d" % [presets[preset_index], seed_value, map.pieces.size()]]
	lines.append("Mode: %s   [1] place  [2] path  [3] line of sight  [P] surface  [R] seed" % ["place", "path", "line of sight"][mode])
	if mode == Mode.PLACE:
		lines.append("Piece: %s   [Tab] next  [Q/E] turn   left click place, right click remove" % FieldPieces.piece(piece_ids[piece_index])["name"])
	elif mode == Mode.PATH:
		var m := path.measure()
		lines.append("Path: %d points, %d inches, steepest %d degrees   left click add, right click undo, [C] clear" % [path.points.size(), int(m["length_inches"]), int(m["steepest_deg"])])
	else:
		lines.append("Click two spots. %s" % (str(los_result) if not los_result.is_empty() else ""))
		if los_points.size() == 2:
			var clear: bool = los_result["los"]
			overlay.mesh = _line_mesh(PackedVector3Array(los_points), Color(0.3, 1.0, 0.3) if clear else Color(1.0, 0.3, 0.3))
	if message != "":
		lines.append(message)
	hud.text = "\n".join(lines)
