class_name FieldMap
extends Node3D

## The height-map battlefield: smooth ground in continuous space (meters; x and z across the table, y up) instead of hexes.
## It starts from a preset surface (HeightField.PRESETS, including a flat table or a height-map image), and players add
## constructed pieces (FieldPieces): hills that reshape the ground, trees and scrub, buildings and walls, which line of
## sight (FieldLOS) and path drawing (FieldPath) take into account.
##
## Foliage-kind pieces can also be painted over the ground with a brush (FieldPaint). Each painted type answers the same
## piece_* queries as a placed piece, at the indices from pieces.size() to piece_count() - 1.
##
## Rendering: the ground is a mesh per 32 x 32 cell chunk (culled separately and rebuilt only where a hill changed);
## cone trees, boxes, cylinders and model parts are drawn with a few MultiMeshes for the whole table.
## The layout (preset, seed, size and the pieces) is a small Dictionary, see layout() / load_layout(), so a host can
## send it to the other players.

signal layout_changed

const FieldPaint = preload("res://game/field/field_paint.gd")
const PAINT_TINT := 0.6 # how strongly painted terrain colours the ground
const PAINT_SCATTER := 0.6 # props per 100 square meters for a painted type whose decor gives no scatter
const CHUNK_CELLS := 32
const DECORATION_RANGE := 400.0 # trees further than this from the camera are not drawn
const NO_HIT := Vector3(INF, INF, INF)
const MAX_PIECES := 400
const DEFAULT_WIDTH := 540.0 # 72 inches of the tabletop game (1 inch = 7.5 m)
const DEFAULT_DEPTH := 360.0 # 48 inches
const DEFAULT_CELL := 2.0

var field: HeightField
var preset := "flat"
var seed_number := 0
var pieces: Array[Dictionary] = [] # {id, data, pos: Vector2 (x, z), yaw}
var paint := FieldPaint.new() # terrain painted with the brush; change it through paint_stroke()

var _chunks: Dictionary = {} # Vector2i -> MeshInstance3D
var _props: Node3D
var _ground_material: StandardMaterial3D
var _prop_material: StandardMaterial3D
var _cone_mesh: CylinderMesh
var _box_mesh: BoxMesh
var _cylinder_mesh: CylinderMesh
var _model_cache: Dictionary = {} # model path -> [{mesh, transform}]


## Builds a new table. `preset_id` is a HeightField preset (or "image:res://picture.png"); the seed picks the noise.
func generate(preset_id: String = "flat", seed_value: int = 0, width_m: float = DEFAULT_WIDTH, depth_m: float = DEFAULT_DEPTH, cell_m: float = DEFAULT_CELL) -> void:
	_clear()
	preset = preset_id
	seed_number = seed_value
	field = HeightField.new(width_m, depth_m, cell_m)
	field.generate_base(preset_id, seed_value)
	pieces.clear()
	paint.clear()
	field.bake(pieces)
	_build_all()
	layout_changed.emit()


# --- Layout (what gets sent to other players) -----------------------------------------------------
## {preset, seed, width, depth, cell, pieces: [{id, x, z, yaw}], paint: [[id, ax, az, bx, bz, radius]]}
## "paint" is only there when something has been painted.
func layout() -> Dictionary:
	var list: Array = []
	for entry in pieces:
		var pos: Vector2 = entry["pos"]
		list.append({"id": entry["id"], "x": pos.x, "z": pos.y, "yaw": entry["yaw"]})
	var out := {"preset": preset, "seed": seed_number, "width": field.width_m, "depth": field.depth_m, "cell": field.cell_m, "pieces": list}
	if not paint.is_empty():
		out["paint"] = paint.rows.duplicate(true)
	return out


## Rebuilds the table from layout(); pieces that are not in the catalogue (a missing mod) are skipped.
func load_layout(data: Dictionary) -> void:
	_clear()
	preset = str(data.get("preset", "flat"))
	seed_number = int(data.get("seed", 0))
	field = HeightField.new(float(data.get("width", DEFAULT_WIDTH)), float(data.get("depth", DEFAULT_DEPTH)), float(data.get("cell", DEFAULT_CELL)))
	field.generate_base(preset, seed_number)
	pieces.clear()
	var list: Variant = data.get("pieces", [])
	for item: Variant in (list if list is Array else []):
		if typeof(item) != TYPE_DICTIONARY or pieces.size() >= MAX_PIECES:
			continue
		var id := str(item.get("id", ""))
		var pos := Vector2(float(item.get("x", 0.0)), float(item.get("z", 0.0)))
		if FieldPieces.has_piece(id) and field.in_bounds(pos.x, pos.y):
			pieces.append({"id": id, "data": FieldPieces.piece(id), "pos": pos, "yaw": float(item.get("yaw", 0.0))})
		else:
			push_warning("FieldMap: skipped piece '%s' (unknown or off the table)" % id)
	_load_paint(data.get("paint", []))
	field.bake(pieces)
	_build_all()
	layout_changed.emit()


# --- Pieces -------------------------------------------------------------------------------------------
## Puts a piece on the table at `pos` (x, z in meters), turned `yaw` radians. Returns its index, or -1 when it can't be added.
func add_piece(id: String, pos: Vector2, yaw: float = 0.0) -> int:
	if field == null or not FieldPieces.has_piece(id) or pieces.size() >= MAX_PIECES or not field.in_bounds(pos.x, pos.y):
		return -1
	var data := FieldPieces.piece(id)
	pieces.append({"id": id, "data": data, "pos": pos, "yaw": yaw})
	if data["kind"] == "hill":
		_rebuild_chunks(field.apply_piece(data, pos, yaw))
	_rebuild_props()
	layout_changed.emit()
	return pieces.size() - 1


## Takes a piece off the table (the ground it raised goes back down).
func remove_piece(index: int) -> void:
	if index < 0 or index >= pieces.size():
		return
	var entry: Dictionary = pieces[index]
	var data: Dictionary = entry["data"]
	var rect := field.vertex_rect(data, entry["pos"])
	pieces.remove_at(index)
	if data["kind"] == "hill":
		field.bake(pieces)
		_rebuild_chunks(rect)
	_rebuild_props()
	layout_changed.emit()


## Placed pieces plus one entry per painted type.
func piece_count() -> int:
	return pieces.size() + paint.ids().size()


func piece_data(index: int) -> Dictionary:
	if index >= pieces.size():
		return FieldPieces.piece(_painted_id(index))
	return pieces[index]["data"]


func piece_pos(index: int) -> Vector2:
	if index >= pieces.size():
		return paint.bounds(_painted_id(index)).get_center()
	return pieces[index]["pos"]


## Radius of the circle around piece_pos() that holds the whole footprint.
func piece_bound(index: int) -> float:
	if index >= pieces.size():
		return paint.bounds(_painted_id(index)).size.length() * 0.5
	return float(pieces[index]["data"]["bound"])


func _painted_id(index: int) -> String:
	return paint.ids()[index - pieces.size()]


# --- Painted terrain ------------------------------------------------------------------------------
## Can this piece type be painted with the brush?
static func can_paint(id: String) -> bool:
	return FieldPieces.has_piece(id) and FieldPieces.piece(id)["kind"] == "foliage"


## Paints `id` (FieldPaint.ERASE rubs paint out) from a to b and recolours the ground. Call refresh_paint() when the
## brush lifts, to redraw the props. Returns false when the stroke can't be added.
func paint_stroke(id: String, a: Vector2, b: Vector2, radius: float) -> bool:
	if field == null or paint.rows.size() >= FieldLayout.MAX_STROKES or (id != FieldPaint.ERASE and not can_paint(id)):
		return false
	var rect := paint.add(id, a, b, radius)
	var from := Vector2i((rect.position / field.cell_m).floor())
	var to := Vector2i((rect.end / field.cell_m).ceil())
	_rebuild_chunks(Rect2i(from, to - from))
	return true


## Redraws the props once a stroke is finished.
func refresh_paint() -> void:
	_rebuild_props()
	layout_changed.emit()


## The piece type painted at `xz`, or "".
func painted_at(xz: Vector2) -> String:
	return paint.type_at(xz)


func _load_paint(list: Variant) -> void:
	for row: Variant in (list if list is Array else []):
		if paint.rows.size() >= FieldLayout.MAX_STROKES or not (row is Array) or (row as Array).size() != 6:
			continue
		var id := str(row[0])
		if id != FieldPaint.ERASE and not can_paint(id):
			push_warning("FieldMap: skipped paint of unknown type '%s'" % id)
			continue
		paint.add(id, Vector2(float(row[1]), float(row[2])), Vector2(float(row[3]), float(row[4])), float(row[5]))


## The piece whose footprint is under `xz` (the topmost one added last), or -1. Hills count by their bounding circle.
func piece_at(xz: Vector2) -> int:
	for index in range(pieces.size() - 1, -1, -1):
		if piece_contains(index, xz):
			return index
	return -1


## Is the point inside the piece's footprint?
func piece_contains(index: int, xz: Vector2) -> bool:
	if index >= pieces.size():
		return paint.type_at(xz) == _painted_id(index)
	var entry: Dictionary = pieces[index]
	var data: Dictionary = entry["data"]
	var offset: Vector2 = xz - entry["pos"]
	if data["footprint"] == "circle":
		return offset.length() <= float(data["radius"]) if data["kind"] != "hill" else offset.length() <= float(data["bound"])
	var size: Vector2 = data["size"]
	var local := offset.rotated(float(entry["yaw"]))
	return absf(local.x) <= size.x * 0.5 and absf(local.y) <= size.y * 0.5


## Indices of the pieces that could touch the segment a-b (x, z), within `margin` meters. For line of sight and paths.
func pieces_near(a: Vector2, b: Vector2, margin: float = 0.0) -> Array[int]:
	var out: Array[int] = []
	for index in pieces.size():
		var entry: Dictionary = pieces[index]
		var pos: Vector2 = entry["pos"]
		if Geometry2D.get_closest_point_to_segment(pos, a, b).distance_to(pos) <= float(entry["data"]["bound"]) + margin:
			out.append(index)
	for index in range(pieces.size(), piece_count()):
		var pos := piece_pos(index)
		if Geometry2D.get_closest_point_to_segment(pos, a, b).distance_to(pos) <= piece_bound(index) + margin:
			out.append(index)
	return out


## Lowest ground under a structure's footprint (centre and corners): the bottom of its walls.
func piece_base(index: int) -> float:
	var entry: Dictionary = pieces[index]
	var data: Dictionary = entry["data"]
	var pos: Vector2 = entry["pos"]
	var low := field.height_at(pos.x, pos.y)
	for corner in _corners(data, pos, float(entry["yaw"])):
		low = minf(low, field.height_at(corner.x, corner.y))
	return low


## Roof height of a structure: its height above the ground at its centre.
func piece_top(index: int) -> float:
	var pos: Vector2 = pieces[index]["pos"]
	return field.height_at(pos.x, pos.y) + float(pieces[index]["data"]["height"])


func _corners(data: Dictionary, pos: Vector2, yaw: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if data["footprint"] == "circle":
		for k in 4:
			out.append(pos + Vector2.from_angle(k * PI * 0.5) * float(data["radius"]))
	else:
		var half: Vector2 = (data["size"] as Vector2) * 0.5
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				out.append(pos + Vector2(half.x * sx, half.y * sz).rotated(-yaw))
	return out


# --- Ground queries -------------------------------------------------------------------------------
func ground_height(x: float, z: float) -> float:
	return field.height_at(x, z)


## The point on the ground at (x, z).
func ground_position(xz: Vector2) -> Vector3:
	return Vector3(xz.x, field.height_at(xz.x, xz.y), xz.y)


## Where a unit stands: on the ground, or `hover_height` above it.
func standing_position(xz: Vector2, hover_height: float = 0.0) -> Vector3:
	var p := ground_position(xz)
	p.y += maxf(hover_height, 0.0)
	return p


## The ground point under a screen position, or NO_HIT. Marches the camera ray down to the surface, then bisects.
func pick(camera: Camera3D, screen_pos: Vector2) -> Vector3:
	if field == null:
		return NO_HIT
	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	var t := 0.0
	var previous := 0.0
	while t < 4000.0:
		var p := origin + direction * t
		if field.in_bounds(p.x, p.z):
			var ground := field.height_at(p.x, p.z)
			if p.y <= ground:
				var lo := previous
				var hi := t
				for i in 14:
					var mid := (lo + hi) * 0.5
					var q := origin + direction * mid
					if field.in_bounds(q.x, q.z) and q.y <= field.height_at(q.x, q.z):
						hi = mid
					else:
						lo = mid
				var hit := origin + direction * hi
				hit.y = field.height_at(hit.x, hit.z)
				return hit
			previous = t
			t += clampf((p.y - ground) * 0.5, 0.5, 15.0)
		else:
			previous = t
			t += 4.0
	return NO_HIT


# --- Rendering ------------------------------------------------------------------------------------
func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_chunks.clear()
	_props = null
	_model_cache.clear()


func _ensure_resources() -> void:
	if _ground_material != null:
		return
	_ground_material = _vertex_color_material(0.95)
	_prop_material = _vertex_color_material(0.85)
	_cone_mesh = CylinderMesh.new()
	_cone_mesh.top_radius = 0.0
	_cone_mesh.bottom_radius = 1.0
	_cone_mesh.height = 1.0
	_cone_mesh.radial_segments = 8
	_cone_mesh.rings = 1
	_cone_mesh.cap_bottom = false
	_box_mesh = BoxMesh.new()
	_box_mesh.size = Vector3.ONE
	_cylinder_mesh = CylinderMesh.new()
	_cylinder_mesh.top_radius = 1.0
	_cylinder_mesh.bottom_radius = 1.0
	_cylinder_mesh.height = 1.0
	_cylinder_mesh.radial_segments = 14
	_cylinder_mesh.rings = 1


func _vertex_color_material(roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = roughness
	return material


func _build_all() -> void:
	_ensure_resources()
	var chunks_x := ceili(float(field.nx) / CHUNK_CELLS)
	var chunks_z := ceili(float(field.nz) / CHUNK_CELLS)
	for cz in chunks_z:
		for cx in chunks_x:
			var instance := MeshInstance3D.new()
			instance.material_override = _ground_material
			instance.mesh = _build_chunk_mesh(cx, cz)
			add_child(instance)
			_chunks[Vector2i(cx, cz)] = instance
	_rebuild_props()


## Rebuilds the ground chunks touching a vertex rectangle (and the next vertex, whose normals changed).
func _rebuild_chunks(rect: Rect2i) -> void:
	var cx0 := maxi(floori(float(rect.position.x - 1) / CHUNK_CELLS), 0)
	var cx1 := mini(floori(float(rect.end.x + 1) / CHUNK_CELLS), ceili(float(field.nx) / CHUNK_CELLS) - 1)
	var cz0 := maxi(floori(float(rect.position.y - 1) / CHUNK_CELLS), 0)
	var cz1 := mini(floori(float(rect.end.y + 1) / CHUNK_CELLS), ceili(float(field.nz) / CHUNK_CELLS) - 1)
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			var instance: MeshInstance3D = _chunks.get(Vector2i(cx, cz))
			if instance != null:
				instance.mesh = _build_chunk_mesh(cx, cz)


func _build_chunk_mesh(cx: int, cz: int) -> ArrayMesh:
	var x0 := cx * CHUNK_CELLS
	var z0 := cz * CHUNK_CELLS
	var x1 := mini(x0 + CHUNK_CELLS, field.nx)
	var z1 := mini(z0 + CHUNK_CELLS, field.nz)
	var w := x1 - x0 + 1
	var h := z1 - z0 + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	vertices.resize(w * h)
	normals.resize(w * h)
	colors.resize(w * h)
	var stride := field.nx + 1
	for j in h:
		for i in w:
			var x := (x0 + i) * field.cell_m
			var z := (z0 + j) * field.cell_m
			var y := field.heights[(z0 + j) * stride + x0 + i]
			var normal := field.normal_at(x, z)
			vertices[j * w + i] = Vector3(x, y, z)
			normals[j * w + i] = normal
			colors[j * w + i] = _ground_color(y, normal.y, x, z)
	var indices := PackedInt32Array()
	for j in h - 1:
		for i in w - 1:
			var a := j * w + i
			var b := a + 1
			var c := a + w
			var d := c + 1
			indices.append_array([a, b, c, b, d, c])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _ground_color(y: float, up: float, x: float, z: float) -> Color:
	var grass := Color(0.33, 0.5, 0.24).lerp(Color(0.5, 0.55, 0.3), clampf(y / 30.0, 0.0, 1.0))
	var color := grass.lerp(Color(0.5, 0.46, 0.4), smoothstep(0.86, 0.6, up)) # steep ground shows rock
	if not paint.is_empty():
		var id := paint.type_at(Vector2(x, z))
		if id != FieldPaint.ERASE:
			color = color.lerp(_paint_color(FieldPieces.piece(id)), PAINT_TINT)
	var noise := float(((int(x * 7.0) * 73856093) ^ (int(z * 7.0) * 19349663)) & 255) / 255.0
	return color.lightened((noise - 0.5) * 0.08)


## Redraws every piece's props (trees, buildings, model parts) as a few MultiMeshes.
func _rebuild_props() -> void:
	if _props != null:
		remove_child(_props)
		_props.queue_free()
	_props = Node3D.new()
	_props.name = "Props"
	add_child(_props)
	var cones: Array = [[] as Array[Transform3D], [] as Array[Color]]
	var boxes: Array = [[] as Array[Transform3D], [] as Array[Color]]
	var cylinders: Array = [[] as Array[Transform3D], [] as Array[Color]]
	var models: Dictionary = {} # mesh instance id -> {mesh, transforms}
	for index in pieces.size():
		var entry: Dictionary = pieces[index]
		var data: Dictionary = entry["data"]
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([index, data["id"]])
		for decor: Dictionary in data["decor"]:
			_collect_decor(index, decor, rng, cones, boxes, cylinders, models)
	for id: String in paint.ids():
		_collect_painted(id, cones, boxes, cylinders, models)
	_add_multimesh(_cone_mesh, cones[0], cones[1], DECORATION_RANGE)
	_add_multimesh(_box_mesh, boxes[0], boxes[1], 0.0)
	_add_multimesh(_cylinder_mesh, cylinders[0], cylinders[1], 0.0)
	for part: Dictionary in models.values():
		_add_multimesh(part["mesh"], part["transforms"], [], DECORATION_RANGE)


func _collect_decor(index: int, decor: Dictionary, rng: RandomNumberGenerator, cones: Array, boxes: Array, cylinders: Array, models: Dictionary) -> void:
	var entry: Dictionary = pieces[index]
	var data: Dictionary = entry["data"]
	var pos: Vector2 = entry["pos"]
	var yaw: float = entry["yaw"]
	var shape: String = decor["shape"]
	if decor["fill"]:
		# One solid shape over the whole footprint, from the lowest ground up to the roof.
		var bottom := piece_base(index) - 0.3
		var top := piece_top(index)
		var tall := maxf(top - bottom, 0.1)
		var color: Color = decor["color"]
		if shape == "cylinder":
			var r: float = data["radius"]
			cylinders[0].append(Transform3D(Basis.from_scale(Vector3(r, tall, r)), Vector3(pos.x, bottom + tall * 0.5, pos.y)))
			cylinders[1].append(color)
		else:
			var size: Vector2 = data["size"] if data["footprint"] == "box" else Vector2.ONE * float(data["radius"]) * 2.0
			boxes[0].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(size.x, tall, size.y)), Vector3(pos.x, bottom + tall * 0.5, pos.y)))
			boxes[1].append(color)
		return
	var count: int = decor["count"]
	if float(decor["scatter"]) > 0.0:
		count = clampi(int(round(FieldPieces.area(data) / 100.0 * float(decor["scatter"]))), 1, 3000)
	for i in count:
		_add_prop(decor, _scatter_point(data, pos, yaw, rng), rng, cones, boxes, cylinders, models)


## One decor prop standing on the ground at `spot`.
func _add_prop(decor: Dictionary, spot: Vector2, rng: RandomNumberGenerator, cones: Array, boxes: Array, cylinders: Array, models: Dictionary) -> void:
	var shape: String = decor["shape"]
	var ground := field.height_at(spot.x, spot.y)
	if shape == "model":
		var facing := rng.randf_range(0.0, TAU) if decor["random_yaw"] else float(decor["yaw"])
		var placement := Transform3D(Basis(Vector3.UP, facing) * Basis.from_scale(Vector3.ONE * float(decor["scale"])), Vector3(spot.x, ground, spot.y))
		for part: Dictionary in _model_parts(str(decor["model"])):
			var mesh: Mesh = part["mesh"]
			var key := mesh.get_instance_id()
			if not models.has(key):
				models[key] = {"mesh": mesh, "transforms": [] as Array[Transform3D]}
			(models[key]["transforms"] as Array[Transform3D]).append(placement * (part["transform"] as Transform3D))
		return
	var range_h: Vector2 = decor["height"]
	var tall := range_h.x if range_h.x == range_h.y else rng.randf_range(range_h.x, range_h.y)
	var r := float(decor["radius"])
	var tint: Color = (decor["color"] as Color).lightened(rng.randf_range(-0.05, 0.06))
	if shape == "cone":
		cones[0].append(Transform3D(Basis.from_scale(Vector3(r, tall, r)), Vector3(spot.x, ground + tall * 0.5, spot.y)))
		cones[1].append(tint)
	elif shape == "cylinder":
		cylinders[0].append(Transform3D(Basis.from_scale(Vector3(r, tall, r)), Vector3(spot.x, ground + tall * 0.5, spot.y)))
		cylinders[1].append(tint)
	else:
		boxes[0].append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(r * 2.0, tall, r * 2.0)), Vector3(spot.x, ground + tall * 0.5, spot.y)))
		boxes[1].append(tint)


## Props for one painted type: a jittered grid fixed to the table, so more paint never moves what is already there.
func _collect_painted(id: String, cones: Array, boxes: Array, cylinders: Array, models: Dictionary) -> void:
	var data := FieldPieces.piece(id)
	var area := paint.bounds(id).intersection(Rect2(0.0, 0.0, field.width_m, field.depth_m))
	var decor_list: Array = data["decor"]
	for d in decor_list.size():
		var decor: Dictionary = decor_list[d]
		if decor["fill"]:
			continue
		var scatter := float(decor["scatter"]) if float(decor["scatter"]) > 0.0 else PAINT_SCATTER
		var spacing := sqrt(100.0 / scatter)
		var rng := RandomNumberGenerator.new()
		for j in range(floori(area.position.y / spacing), ceili(area.end.y / spacing)):
			for i in range(floori(area.position.x / spacing), ceili(area.end.x / spacing)):
				rng.seed = hash([id, d, i, j])
				var spot := Vector2(i + rng.randf(), j + rng.randf()) * spacing
				if field.in_bounds(spot.x, spot.y) and paint.type_at(spot) == id and not _in_structure(spot):
					_add_prop(decor, spot, rng, cones, boxes, cylinders, models)


func _in_structure(xz: Vector2) -> bool:
	for index in pieces.size():
		if pieces[index]["data"]["kind"] == "structure" and piece_contains(index, xz):
			return true
	return false


func _paint_color(data: Dictionary) -> Color:
	var decor: Array = data["decor"]
	return data["color"] if decor.is_empty() else decor[0]["color"]


func _scatter_point(data: Dictionary, pos: Vector2, yaw: float, rng: RandomNumberGenerator) -> Vector2:
	if data["footprint"] == "circle":
		var angle := rng.randf_range(0.0, TAU)
		var distance := sqrt(rng.randf()) * float(data["radius"]) * 0.95
		return pos + Vector2.from_angle(angle) * distance
	var size: Vector2 = data["size"]
	var local := Vector2(rng.randf_range(-0.5, 0.5) * size.x, rng.randf_range(-0.5, 0.5) * size.y)
	return pos + local.rotated(-yaw)


func _add_multimesh(mesh: Mesh, transforms: Array, colors: Array, range_end: float) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = not colors.is_empty()
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		if not colors.is_empty():
			multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	if not colors.is_empty():
		instance.material_override = _prop_material
	if range_end > 0.0:
		instance.visibility_range_end = range_end
	_props.add_child(instance)


## The meshes of a decoration model with their transform inside the model. Loaded once; empty (with a warning) when the
## model can't be loaded, so a bad mod piece just has no props.
func _model_parts(path: String) -> Array:
	if _model_cache.has(path):
		return _model_cache[path]
	var parts: Array = []
	var scene := ResourceLoader.load(path) as PackedScene if ResourceLoader.exists(path) else null
	if scene == null:
		push_warning("FieldMap: decor model '%s' could not be loaded" % path)
	else:
		var root := scene.instantiate()
		_gather_meshes(root, Transform3D.IDENTITY, parts)
		root.free()
	_model_cache[path] = parts
	return parts


func _gather_meshes(node: Node, xform: Transform3D, parts: Array) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		parts.append({"mesh": (node as MeshInstance3D).mesh, "transform": xform})
	for child in node.get_children():
		if child is Node3D:
			_gather_meshes(child, xform * (child as Node3D).transform, parts)
