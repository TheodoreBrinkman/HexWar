extends Node3D
## What the height-map battle draws over the table besides the units: the shaded ground an armed move can reach
## (FieldReach) and the line overlay (the path being drawn, or the lines to targets in sight). The battle decides what
## to show; this node owns the meshes, the reach grid and the cache that keeps the shading from being rebuilt for
## nothing.

const MoveRules = preload("res://game/rules/move_rules.gd")
const FieldMoveRules = preload("res://game/field/field_move_rules.gd")

const LINE_LIFT := 0.7 # metres above the ground, so the path line doesn't sink into slopes
const LABEL_LIFT := 3.0 # metres: segment length labels float above the line
const LABEL_PIXEL_SIZE := 0.0012 # fixed size: screen-sized text whatever the zoom
const LABEL_FONT_SIZE := 28
const LABEL_OUTLINE := 8

var reach: FieldReach = null # the ground grid for the move-limit shading (rebuilt with the table)
var reach_key := ""

var _map: FieldMap
var _lines: MeshInstance3D
var _labels: Node3D # the segment length labels of the path
var _shade: MeshInstance3D


func _init(for_map: FieldMap) -> void:
	_map = for_map
	_lines = MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	_lines.material_override = material
	add_child(_lines)
	_labels = Node3D.new()
	add_child(_labels)
	_shade = MeshInstance3D.new()
	var shade_material := StandardMaterial3D.new()
	shade_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade_material.vertex_color_use_as_albedo = true
	shade_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shade.material_override = shade_material
	_shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shade)


## Takes the line overlay down (the shading stays).
func clear_lines() -> void:
	_lines.mesh = null
	_clear_labels()


## Takes the shading down and forgets what it showed.
func clear_reach() -> void:
	_shade.mesh = null
	reach_key = ""


func clear() -> void:
	clear_lines()
	clear_reach()


## A new table: the reach grid belongs to the old one.
func forget_table() -> void:
	reach = null
	reach_key = ""


## Draws a polyline (or, with PRIMITIVE_LINES, pairs of points) in the given colours.
func show_lines(points: PackedVector3Array, colors: PackedColorArray, primitive: Mesh.PrimitiveType) -> void:
	_lines.mesh = null
	if points.size() < 2:
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(primitive, arrays)
	_lines.mesh = mesh


## The path line, coloured by what each stretch costs: `palette` has "ok" (plain ground within `budget_m`), "rough" and
## "difficult" (going that shortens the move; ignored when `by_going` is false, as for a jump) and "far" (beyond the
## budget). A label at the middle of each segment gives its length in inches along the ground.
func show_path(path: FieldPath, budget_m: float, palette: Dictionary, by_going := true) -> void:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var line := path.polyline()
	var travelled := 0.0
	for i in line.size():
		if i > 0:
			travelled += line[i - 1].distance_to(line[i])
		points.append(line[i] + Vector3.UP * LINE_LIFT)
		var color: Color = palette["far"]
		if travelled <= budget_m:
			var grade := path.grade_at(Vector2(line[i].x, line[i].z)) if by_going else 1
			color = palette["difficult"] if grade >= 3 else (palette["rough"] if grade == 2 else palette["ok"])
		colors.append(color)
	show_lines(points, colors, Mesh.PRIMITIVE_LINE_STRIP)
	_show_segment_labels(path)


func _show_segment_labels(path: FieldPath) -> void:
	_clear_labels()
	var lengths := path.segment_inches()
	for k in lengths.size():
		var a := path.points[k]
		var b := path.points[k + 1]
		var label := Label3D.new()
		label.text = "%d\"" % lengths[k]
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.pixel_size = LABEL_PIXEL_SIZE
		label.font_size = LABEL_FONT_SIZE
		label.outline_size = LABEL_OUTLINE
		label.position = _map.ground_position(a.lerp(b, 0.5)) + Vector3.UP * LABEL_LIFT
		_labels.add_child(label)


func _clear_labels() -> void:
	for child in _labels.get_children():
		_labels.remove_child(child)
		child.queue_free()


## Shades the ground `unit` can reach with the armed `action` along `path`: recomputed only when the element, move or
## place changes. A walked move shrinks as the path grows: the area is what can still be reached from the last point,
## with the allowance left after what the path has used (and at the going it has met so far).
func show_reach(unit, action: String, path: FieldPath, units: Array, unit_id: int) -> void:
	var walking := action != "rapid" and action != "jump"
	var origin := FieldMoveRules.xz_of(unit)
	var used := 0.0
	var floor_layer := 0
	if walking and path.points.size() >= 2:
		origin = path.points[path.points.size() - 1]
		var info := path.measure()
		used = float(info["length_m"])
		floor_layer = FieldMoveRules.layer_of(unit, action, info)
	var key := "%d|%s|%v|%d|%v" % [unit_id, action, unit.position, path.points.size(), origin]
	if key == reach_key:
		return
	reach_key = key
	if reach == null:
		reach = FieldReach.new(_map)
	var mode := FieldMoveRules.move_mode(action)
	var budgets := PackedFloat32Array([0.0, 0.0, 0.0])
	for layer in range(floor_layer, 3):
		budgets[layer] = maxf(float(MoveRules.allowance(unit.m, mode, layer)) * Rules.METERS_PER_INCH - used, 0.0)
	if action == "jump":
		budgets[1] = 0.0 # jump jets clear the going: only the plain allowance counts
		budgets[2] = 0.0
	elif action == "move_shoot":
		budgets[2] = 0.0 # no Move & Shoot through difficult terrain
	var blockers: Array = []
	var no_stop: Array = []
	for other in units:
		if other == unit or other.is_destroyed():
			continue
		var at := FieldMoveRules.xz_of(other)
		if other.team != unit.team:
			blockers.append(Vector3(at.x, at.y, FieldMoveRules.MIN_GAP * 0.8))
			no_stop.append(Vector3(at.x, at.y, maxf(FieldMoveRules.MIN_GAP, Rules.METERS_PER_INCH)))
		else:
			no_stop.append(Vector3(at.x, at.y, FieldMoveRules.MIN_GAP))
	var kind := FieldReach.Kind.WALK
	if action == "rapid":
		kind = FieldReach.Kind.LINE
	elif action == "jump":
		kind = FieldReach.Kind.JUMP
	var flyer := FieldMoveRules.is_flyer(unit)
	reach.compute(origin, budgets, FieldMoveRules.max_slope_for(unit), flyer, blockers, no_stop, kind)
	_shade.mesh = reach.build_mesh()
