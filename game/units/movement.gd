class_name Movement
extends RefCounted
## Movement profiles loaded from res://data/movement_types.json. A profile is:
##   {"label": String,
##    "terrain_grade": [raw grade per Terrain.Type],   # 0 cannot enter, 1 Plain, 2 Rough, 3 Difficult
##    "grades": [effective grade per Terrain.Type],     # raw grade run through grade_map
##    "elevation_cost": int, "hover_height": float}
## Grades are the rulebook's terrain mobility classes (see MoveRules).

const Terrain = preload("res://game/hex/terrain.gd")
const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/movement_types.json"

static var _profiles: Dictionary = {}


## Forgets the profiles, so the next use rebuilds them (the active mods changed, and with them the terrain types).
static func reset() -> void:
	_profiles = {}


static func types() -> Array:
	_ensure_loaded()
	return _profiles.keys()


static func has_type(movement_type: String) -> bool:
	_ensure_loaded()
	return _profiles.has(movement_type)


## The profile for a movement type (falls back to walker rules for unknown names).
static func profile(movement_type: String) -> Dictionary:
	_ensure_loaded()
	if _profiles.has(movement_type):
		return _profiles[movement_type]
	push_error("Movement: unknown movement type '%s'" % movement_type)
	return _profiles.get("walker", _fallback())


## Effective grade (0 = cannot enter, 1 Plain, 2 Rough, 3 Difficult) of a terrain type.
static func grade_for(movement_profile: Dictionary, terrain_type: int) -> int:
	return movement_profile["grades"][terrain_type]


static func grade_name(grade: int) -> String:
	return ["Impassable", "Plain", "Rough", "Difficult"][clampi(grade, 0, 3)]


static func _ensure_loaded() -> void:
	if not _profiles.is_empty():
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("types"):
		push_error("Movement: could not read %s; using built-in walker rules" % PATH)
		_profiles = {"walker": _fallback()}
		return
	var terrain_ids: Array = []
	for type in Terrain.count():
		terrain_ids.append(Terrain.name_of(type))
	for id: String in parsed["types"]:
		if id.begins_with("_"):
			continue
		var raw: Variant = parsed["types"][id]
		DataSchema.check("movement type", id, raw)
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		DataSchema.check_grades(id, (raw as Dictionary).get("terrain_cost", {}), terrain_ids)
		_profiles[id] = _build(id, raw)


static func _build(id: String, raw: Dictionary) -> Dictionary:
	var raw_grades: Array = []
	var by_name: Dictionary = raw.get("terrain_cost", {})
	for type in Terrain.count():
		var key := Terrain.name_of(type)
		if type < Terrain.builtin_count():
			if not by_name.has(key):
				push_warning("Movement: '%s' has no grade for %s; treating as impassable" % [id, key])
			raw_grades.append(clampi(int(by_name.get(key, 0)), 0, 3))
			continue
		# A mod's terrain tile: the grade of the terrain it is like, unless this file or the tile says otherwise.
		var grade := int(raw_grades[Terrain.like_of(type)])
		if by_name.has(key):
			grade = int(by_name[key])
		var override := Terrain.movement_override(type, id)
		if override >= 0:
			grade = override
		raw_grades.append(clampi(grade, 0, 3))
	var grade_map: Array = raw.get("grade_map", [0, 1, 2, 3])
	var grades: Array = []
	for grade: int in raw_grades:
		grades.append(int(grade_map[grade]) if grade < grade_map.size() else grade)
	return {
		"label": raw.get("label", id.capitalize()),
		"terrain_grade": raw_grades,
		"grades": grades,
		"elevation_cost": int(raw.get("elevation_cost", 0)),
		"hover_height": float(raw.get("hover_height", 0.0)),
		"cliff_ok": bool(raw.get("cliff_ok", false)),
	}


static func _fallback() -> Dictionary:
	var grades: Array = []
	for type in Terrain.count():
		grades.append(1 if Terrain.is_passable(type) else 0)
	return {"label": "Walker", "terrain_grade": grades, "grades": grades, "elevation_cost": 0, "hover_height": 0.0, "cliff_ok": false}
