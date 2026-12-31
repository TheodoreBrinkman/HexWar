class_name FieldPath
extends RefCounted

## A unit's path across the height-map battlefield, drawn by clicking a series of points (a polyline on the ground). Each
## new point is checked against the ground (too steep?) and the pieces (a solid building, an impassable piece), and the
## path is measured along the actual ground surface, so a route over a hill is longer than the same line on a flat table.

const SAMPLE_M := 1.0 # meters between samples along a segment
const DEFAULT_MAX_SLOPE := 40.0 # degrees

var map: FieldMap
var points: Array[Vector2] = [] # x, z of every clicked point
var max_slope_deg := DEFAULT_MAX_SLOPE


func _init(field_map: FieldMap, slope_limit: float = DEFAULT_MAX_SLOPE) -> void:
	map = field_map
	max_slope_deg = slope_limit


## Adds the next point. Returns "" when added, otherwise why not ("off the table", "too steep", "blocked by House").
func add_point(xz: Vector2) -> String:
	if not map.field.in_bounds(xz.x, xz.y):
		return "off the table"
	if not points.is_empty():
		var check := check_segment(points[points.size() - 1], xz)
		if not check["ok"]:
			return str(check["reason"])
	elif _blocking_piece(xz) != "":
		return "blocked by %s" % _blocking_piece(xz)
	points.append(xz)
	return ""


## Takes the last point off.
func undo() -> void:
	if not points.is_empty():
		points.remove_at(points.size() - 1)


func clear() -> void:
	points.clear()


## Can a unit travel straight from a to b? {ok: bool, reason: String, at: Vector3 (where it fails)}.
func check_segment(a: Vector2, b: Vector2) -> Dictionary:
	var length := a.distance_to(b)
	var steps := maxi(int(ceil(length / SAMPLE_M)), 1)
	var near := map.pieces_near(a, b)
	for i in range(1, steps + 1):
		var xz := a.lerp(b, float(i) / steps)
		if not map.field.in_bounds(xz.x, xz.y):
			return {"ok": false, "reason": "off the table", "at": map.ground_position(xz)}
		var slope := map.field.slope_deg_at(xz.x, xz.y)
		if slope > max_slope_deg:
			return {"ok": false, "reason": "too steep (%d degrees)" % int(round(slope)), "at": map.ground_position(xz)}
		for index in near:
			var data: Dictionary = map.piece_data(index)
			if data["kind"] != "hill" and int(data["grade"]) == 0 and map.piece_contains(index, xz):
				return {"ok": false, "reason": "blocked by %s" % data["name"], "at": map.ground_position(xz)}
	return {"ok": true, "reason": "", "at": Vector3.ZERO}


## The name of the impassable piece at `xz`, or "" (for deployment and move checks).
func blocked_by(xz: Vector2) -> String:
	return _blocking_piece(xz)


func _blocking_piece(xz: Vector2) -> String:
	for index in map.pieces_near(xz, xz):
		var data: Dictionary = map.piece_data(index)
		if data["kind"] != "hill" and int(data["grade"]) == 0 and map.piece_contains(index, xz):
			return str(data["name"])
	return ""


## The path as points lying on the ground, `step` meters apart (and at every clicked point).
func polyline(step: float = SAMPLE_M) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k in points.size():
		if k == 0:
			out.append(map.ground_position(points[0]))
			continue
		var a := points[k - 1]
		var b := points[k]
		var steps := maxi(int(ceil(a.distance_to(b) / step)), 1)
		for i in range(1, steps + 1):
			out.append(map.ground_position(a.lerp(b, float(i) / steps)))
	return out


## The grade of the ground at `xz`: 1 plain .. 3 difficult (the hardest foliage or structure piece covering it).
func grade_at(xz: Vector2) -> int:
	var grade := 1
	for index in map.pieces_near(xz, xz):
		var data: Dictionary = map.piece_data(index)
		if data["kind"] != "hill" and map.piece_contains(index, xz):
			grade = maxi(grade, int(data["grade"]))
	return grade


## The length in inches of each segment between clicked points, along the ground (one entry per segment).
func segment_inches() -> Array[int]:
	var out: Array[int] = []
	for k in range(1, points.size()):
		var a := points[k - 1]
		var b := points[k]
		var steps := maxi(int(ceil(a.distance_to(b) / SAMPLE_M)), 1)
		var length := 0.0
		var prev := map.ground_position(a)
		for i in range(1, steps + 1):
			var here := map.ground_position(a.lerp(b, float(i) / steps))
			length += prev.distance_to(here)
			prev = here
		out.append(Rules.meters_to_inches(length))
	return out


## Length along the ground and the worst terrain met: {length_m, length_inches, max_grade, steepest_deg}. max_grade is
## the hardest grade (1 plain .. 3 difficult) of the foliage or structure pieces the path crosses.
func measure() -> Dictionary:
	var line := polyline()
	var length := 0.0
	for i in range(1, line.size()):
		length += line[i - 1].distance_to(line[i])
	var grade := 1
	var steepest := 0.0
	for p in line:
		steepest = maxf(steepest, map.field.slope_deg_at(p.x, p.z))
		grade = maxi(grade, grade_at(Vector2(p.x, p.z)))
	return {"length_m": length, "length_inches": Rules.meters_to_inches(length), "max_grade": grade, "steepest_deg": steepest}


## How far along the path a unit with `max_inches` of movement gets: {points: PackedVector3Array (the path up to there),
## end: Vector3, complete: bool (it reaches the last point), used_inches}.
func truncate(max_inches: float) -> Dictionary:
	var line := polyline()
	var budget: float = max_inches * Rules.METERS_PER_INCH
	var out := PackedVector3Array()
	if line.is_empty():
		return {"points": out, "end": Vector3.ZERO, "complete": true, "used_inches": 0.0}
	out.append(line[0])
	var used := 0.0
	for i in range(1, line.size()):
		var segment := line[i - 1].distance_to(line[i])
		if used + segment > budget:
			var end := line[i - 1].lerp(line[i], (budget - used) / segment)
			out.append(end)
			return {"points": out, "end": end, "complete": false, "used_inches": max_inches}
		used += segment
		out.append(line[i])
	return {"points": out, "end": line[line.size() - 1], "complete": true, "used_inches": used / Rules.METERS_PER_INCH}
