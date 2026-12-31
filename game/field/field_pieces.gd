class_name FieldPieces
extends RefCounted
## The catalogue of constructed terrain pieces for the height-map battlefield (see FieldMap): hills that reshape the ground,
## foliage (trees, scrub) and structures (buildings, walls). Loaded from res://data/field_pieces.json plus every active
## mod's "field_pieces" files. A normalized piece is a Dictionary:
##   {id, name, kind (hill|foliage|structure), footprint (circle|box), radius, size: Vector2, height, edge, los
##    (solid|foliage|structure|open), grade (0..3), cover, bound (bounding circle radius), color, decor, mod}
## and decor entries {shape (cone|box|cylinder|model), fill, scatter, count, radius, height: Vector2, color, model, scale,
## yaw, random_yaw}. See data/field_pieces.json for the meaning of every field. Lengths are meters.

const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/field_pieces.json"
const KINDS: Array[String] = ["hill", "foliage", "structure"]
const LOS_CLASSES: Array[String] = ["solid", "foliage", "structure", "open"]
const FOOTPRINTS: Array[String] = ["circle", "box"]
const SHAPES: Array[String] = ["cone", "box", "cylinder"]
const DEFAULT_COLORS := {"hill": Color(0.4, 0.5, 0.3), "foliage": Color(0.1, 0.3, 0.15), "structure": Color(0.55, 0.53, 0.5)}
const DEFAULT_LOS := {"hill": "solid", "foliage": "foliage", "structure": "solid"}

static var _loaded := false
static var _pieces: Dictionary = {}
static var _order: Array[String] = []


## Forgets the pieces, so the next use reloads (the active mods changed).
static func reset() -> void:
	_loaded = false


## Every piece id, in catalogue order (base game first, then mods in load order).
static func ids() -> Array[String]:
	_ensure_loaded()
	return _order


static func has_piece(id: String) -> bool:
	_ensure_loaded()
	return _pieces.has(id)


## The normalized piece with this id ({} when there is none). Do not modify the result.
static func piece(id: String) -> Dictionary:
	_ensure_loaded()
	return _pieces.get(id, {})


## Footprint area in square meters.
static func area(data: Dictionary) -> float:
	if data["footprint"] == "circle":
		return PI * float(data["radius"]) * float(data["radius"])
	var size: Vector2 = data["size"]
	return size.x * size.y


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_pieces = {}
	_order = []
	var raw: Dictionary = {} # id -> {data, mod}
	var base: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(base) != TYPE_DICTIONARY:
		push_warning("FieldPieces: %s is missing or is not valid JSON; there are no pieces" % PATH)
		base = {}
	var table: Variant = (base as Dictionary).get("pieces", {})
	if table is Dictionary:
		for id: String in table:
			if not id.begins_with("_") and _valid_id(id) and typeof(table[id]) == TYPE_DICTIONARY:
				raw[id] = {"data": table[id], "mod": {}}
	for mod_file in Mods.files("field_pieces"):
		var incoming: Dictionary = Mods.read_json(mod_file["path"])
		var mod_table: Variant = incoming.get("pieces", {})
		if not mod_table is Dictionary:
			continue
		for id: String in mod_table:
			if id.begins_with("_") or typeof(mod_table[id]) != TYPE_DICTIONARY:
				continue
			if not _valid_id(id):
				push_warning("FieldPieces: mod '%s': piece id '%s' must be lower-case letters, digits and underscores; skipped" % [mod_file["mod"], id])
				continue
			Mods.merge(raw, {id: {"data": mod_table[id], "mod": mod_file}}, str(mod_file["mod"]), "field piece", mod_file["overrides"])
	for id: String in raw:
		var entry := _normalize(id, raw[id]["data"], raw[id]["mod"])
		if not entry.is_empty():
			_pieces[id] = entry
			_order.append(id)


static func _normalize(id: String, d: Dictionary, mod_file: Dictionary) -> Dictionary:
	DataSchema.check("field piece", id, d)
	var kind := str(d.get("kind", "structure"))
	if not KINDS.has(kind):
		push_warning("FieldPieces: piece '%s' has unknown kind '%s'; skipped" % [id, kind])
		return {}
	var footprint := str(d.get("footprint", "box" if kind == "structure" else "circle"))
	if not FOOTPRINTS.has(footprint):
		footprint = "circle"
	var radius := maxf(float(d.get("radius", 10.0)), 0.5)
	var size := _vec2(d.get("size"), Vector2(10.0, 10.0))
	size = Vector2(maxf(size.x, 0.5), maxf(size.y, 0.5))
	var height := float(d.get("height", 5.0))
	var edge := maxf(float(d.get("edge", 0.0)), 0.0)
	var los := str(d.get("los", DEFAULT_LOS[kind]))
	if not LOS_CLASSES.has(los):
		los = DEFAULT_LOS[kind]
	var default_grade := 1
	if kind == "foliage":
		default_grade = 3
	elif kind == "structure":
		default_grade = 0 if los == "solid" else 3
	var bound := radius if footprint == "circle" else size.length() * 0.5
	if kind == "hill":
		bound += edge if footprint == "box" else 0.0
	var data: Dictionary = {
		"id": id, "name": str(d.get("name", id.capitalize())), "kind": kind, "footprint": footprint,
		"radius": radius, "size": size, "height": height, "edge": edge, "los": los,
		"grade": clampi(int(d.get("grade", default_grade)), 0, 3), "cover": maxi(int(d.get("cover", 0)), 0),
		"bound": bound, "color": _color(d.get("color"), DEFAULT_COLORS[kind]), "mod": str(mod_file.get("mod", "")),
	}
	data["decor"] = _normalize_decor(d.get("decor"), data, mod_file)
	return data


static func _normalize_decor(raw_list: Variant, data: Dictionary, mod_file: Dictionary) -> Array:
	var list: Array = raw_list if raw_list is Array else []
	if raw_list == null:
		match str(data["kind"]):
			"foliage":
				list = [{"shape": "cone", "scatter": 0.6, "radius": 1.5, "height": [float(data["height"]) * 0.7, float(data["height"])], "color": [0.1, 0.3, 0.15]}]
			"structure":
				list = [{"shape": "box" if data["footprint"] == "box" else "cylinder", "fill": true}]
	var out: Array = []
	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var decor: Dictionary = {
			"fill": bool(item.get("fill", false)), "scatter": maxf(float(item.get("scatter", 0.0)), 0.0),
			"count": clampi(int(item.get("count", 1)), 1, 500), "color": _color(item.get("color"), data["color"]),
		}
		if item.has("model"):
			var path := str(item["model"])
			if not mod_file.is_empty():
				path = Mods.mod_path(mod_file, path)
			if path == "" or not Mods.is_model_path(path):
				push_warning("FieldPieces: decor model '%s' must be a glTF/FBX model inside the mod; skipped" % item["model"])
				continue
			decor["shape"] = "model"
			decor["model"] = path
			decor["scale"] = float(item.get("scale", 1.0))
			var yaw: Variant = item.get("yaw", 0.0)
			decor["random_yaw"] = typeof(yaw) == TYPE_STRING and str(yaw) == "random"
			decor["yaw"] = 0.0 if decor["random_yaw"] or typeof(yaw) == TYPE_STRING else deg_to_rad(float(yaw))
		else:
			var shape := str(item.get("shape", "cone"))
			if not SHAPES.has(shape):
				continue
			var fallback := Vector2(float(data["height"]), float(data["height"]))
			var height: Vector2 = fallback
			if item.get("height") is Array:
				height = _vec2(item["height"], fallback)
			elif item.has("height"):
				height = Vector2(float(item["height"]), float(item["height"]))
			decor["shape"] = shape
			decor["radius"] = float(item.get("radius", 1.0))
			decor["height"] = height
		out.append(decor)
	return out


static func _valid_id(text: String) -> bool:
	if text == "" or text.length() > 48:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


static func _color(value: Variant, fallback: Color) -> Color:
	if value is Array and (value as Array).size() >= 3:
		var parts: Array = value
		return Color(float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3]) if parts.size() > 3 else 1.0)
	if typeof(value) == TYPE_STRING and Color.html_is_valid(str(value)):
		return Color.html(str(value))
	return fallback


static func _vec2(value: Variant, fallback: Vector2) -> Vector2:
	if value is Array and (value as Array).size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return fallback
