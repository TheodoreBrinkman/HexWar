class_name AssetDB
extends RefCounted
## The 3D model assets units can use (res://data/assets.json, see the _comment there). get_def() returns a
## normalized definition with every field present and the scene / destroyed paths resolved.

const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/assets.json"
const PACK_ROOT := "res://assets/steelfront/Steelfront_%s_v1.0"
const STATES: Array[String] = ["idle", "move", "fire", "fire_alt", "hit_front", "hit_rear", "hit_left", "hit_right", "death"]

static var _assets: Dictionary = {}
static var _defaults: Dictionary = {}
static var _loaded := false


static func has_asset(id: String) -> bool:
	_ensure_loaded()
	return _assets.has(id)


static func ids() -> Array:
	_ensure_loaded()
	return _assets.keys()


## {id, scene, destroyed ("" = none), scale, animations {state: clip or ""}, loop [states], turret, rotors [{part, axis, dps}],
## track_u_per_m, move_ref_mps}. Empty when the id is unknown.
static func get_def(id: String) -> Dictionary:
	_ensure_loaded()
	return _assets.get(id, {})


## Forgets everything loaded, so the next use reloads (the active mods changed).
static func reset() -> void:
	_assets = {}
	_defaults = {}
	_loaded = false


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("AssetDB: %s is missing or is not valid JSON; units keep their procedural models" % PATH)
		return
	_defaults = parsed.get("defaults", {})
	var raw_assets: Dictionary = parsed.get("assets", {})
	for mod_file in Mods.files("assets"):
		var incoming: Dictionary = Mods.read_json(mod_file["path"]).get("assets", {})
		for id: String in incoming:
			if id.begins_with("_") or typeof(incoming[id]) != TYPE_DICTIONARY:
				continue
			var raw: Dictionary = (incoming[id] as Dictionary).duplicate()
			var ok := raw.has("scene")
			for key in ["scene", "destroyed"]:
				if raw.has(key):
					raw[key] = Mods.mod_path(mod_file, str(raw[key]))
					if raw[key] != "" and not Mods.is_model_path(raw[key]):
						push_warning("AssetDB: mod '%s' asset '%s': %s must be a glTF/FBX model" % [mod_file["mod"], id, key])
						raw[key] = ""
			if not ok or raw["scene"] == "":
				push_warning("AssetDB: mod '%s' asset '%s' needs a valid \"scene\" model; skipped" % [mod_file["mod"], id])
				continue
			Mods.merge(raw_assets, {id: raw}, mod_file["mod"], "asset", mod_file["overrides"])
	for id: String in raw_assets:
		var entry := _normalize(id, raw_assets[id])
		if not entry.is_empty():
			_assets[id] = entry


static func _normalize(id: String, raw: Dictionary) -> Dictionary:
	DataSchema.check("asset", id, raw)
	var scene: String = raw.get("scene", "")
	var destroyed: String = raw.get("destroyed", "")
	if scene == "":
		if not raw.has("pack") or not raw.has("file"):
			push_warning("AssetDB: asset '%s' needs either scene or pack + file" % id)
			return {}
		var root: String = PACK_ROOT % str(raw["pack"])
		scene = "%s/Animations/glTF/%s_Anim.gltf" % [root, raw["file"]]
		if destroyed == "":
			destroyed = "%s/glTF/Destroyed/%s_Destroyed.gltf" % [root, raw["file"]]
	var animations: Dictionary = {}
	var default_animations: Dictionary = _defaults.get("animations", {})
	var own_animations: Dictionary = raw.get("animations", {})
	for state in STATES:
		animations[state] = str(own_animations.get(state, default_animations.get(state, "")))
	var loop: Array = raw.get("loop", _defaults.get("loop", ["idle", "move"]))
	return {
		"id": id,
		"scene": scene,
		"destroyed": destroyed,
		"scale": float(raw.get("scale", _defaults.get("scale", 1.0))),
		"animations": animations,
		"loop": loop,
		"turret": str(raw.get("turret", _defaults.get("turret", ""))),
		"rotors": raw.get("rotors", []),
		"track_u_per_m": float(raw.get("track_u_per_m", _defaults.get("track_u_per_m", 0.0))),
		"move_ref_mps": maxf(float(raw.get("move_ref_mps", _defaults.get("move_ref_mps", 1.7))), 0.1),
	}
