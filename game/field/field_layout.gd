class_name FieldLayout
extends RefCounted
## The height-map table setup as it travels between machines (FieldMap.layout()): a small Dictionary of plain values.
## sanitize() is pure (no data lookups, no scene tree), so HexWarMatch.step() can call it on untrusted input; whether a
## piece id exists is checked later by FieldMap.load_layout (an unknown id is skipped with a warning).

const MAX_PIECES := 400
const MAX_STROKES := 1000 # brush strokes of painted terrain
const MIN_BRUSH := 1.0
const MAX_BRUSH := 60.0
const MAX_STROKE_M := 100.0 # longer strokes are dropped (the brush lays short ones)
const MIN_SIZE := 90.0
const MAX_SIZE := 1500.0
const MIN_CELL := 1.0
const MAX_CELL := 8.0
const MAX_SEED := 2147483647


## A cleaned copy of `data`, or {} when it isn't a usable layout. Numbers are clamped, odd entries dropped.
static func sanitize(data: Variant) -> Dictionary:
	if not (data is Dictionary):
		return {}
	var d: Dictionary = data
	var preset := str(d.get("preset", "flat"))
	if preset.length() == 0 or preset.length() > 120:
		return {}
	var pieces: Array = []
	var list: Variant = d.get("pieces", [])
	if list is Array:
		for item: Variant in list:
			if pieces.size() >= MAX_PIECES:
				break
			if not (item is Dictionary):
				continue
			var id := str(item.get("id", ""))
			if not HexWarMatch.id_ok(id):
				continue
			var x := _number(item.get("x", 0.0))
			var z := _number(item.get("z", 0.0))
			var yaw := _number(item.get("yaw", 0.0))
			if is_nan(x) or is_nan(z) or is_nan(yaw):
				continue
			pieces.append({"id": id, "x": clampf(x, 0.0, MAX_SIZE), "z": clampf(z, 0.0, MAX_SIZE), "yaw": fposmod(yaw, TAU)})
	var width := _number(d.get("width", 540.0))
	var depth := _number(d.get("depth", 360.0))
	var cell := _number(d.get("cell", 2.0))
	if is_nan(width) or is_nan(depth) or is_nan(cell):
		return {}
	var out := {
		"preset": preset,
		"seed": clampi(int(d.get("seed", 0)), 0, MAX_SEED),
		"width": clampf(width, MIN_SIZE, MAX_SIZE),
		"depth": clampf(depth, MIN_SIZE, MAX_SIZE),
		"cell": clampf(cell, MIN_CELL, MAX_CELL),
		"pieces": pieces,
	}
	var strokes := _strokes(d.get("paint", []))
	if not strokes.is_empty():
		out["paint"] = strokes
	return out


## Cleaned [id, ax, az, bx, bz, radius] rows; an empty id rubs paint out.
static func _strokes(list: Variant) -> Array:
	var out: Array = []
	if not (list is Array):
		return out
	for row: Variant in list:
		if out.size() >= MAX_STROKES:
			break
		if not (row is Array) or (row as Array).size() != 6 or not (row[0] is String):
			continue
		var id: String = row[0]
		if id != "" and not HexWarMatch.id_ok(id):
			continue
		var values: Array[float] = []
		for k in range(1, 6):
			values.append(_number(row[k]))
		if values.any(func(v: float) -> bool: return is_nan(v)):
			continue
		var a := Vector2(clampf(values[0], 0.0, MAX_SIZE), clampf(values[1], 0.0, MAX_SIZE))
		var b := Vector2(clampf(values[2], 0.0, MAX_SIZE), clampf(values[3], 0.0, MAX_SIZE))
		if a.distance_to(b) > MAX_STROKE_M:
			continue
		out.append([id, clampf(values[0], 0.0, MAX_SIZE), clampf(values[1], 0.0, MAX_SIZE),
			clampf(values[2], 0.0, MAX_SIZE), clampf(values[3], 0.0, MAX_SIZE), clampf(values[4], MIN_BRUSH, MAX_BRUSH)])
	return out


## A number from untrusted input, NAN when it isn't a finite number.
static func _number(value: Variant) -> float:
	if value is float or value is int:
		var f := float(value)
		return f if is_finite(f) else NAN
	return NAN
