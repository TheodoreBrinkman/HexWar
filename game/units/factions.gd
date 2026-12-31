class_name Factions
extends RefCounted
## Factions loaded from res://data/factions.json: key, name, description, symbol and colors. A
## faction's own units live in res://data/units/<key>.json (loaded by UnitDB).

const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/factions.json"
const UNITS_DIR := "res://data/units/"

static var _defs: Dictionary = {}
static var _loaded := false


## Faction keys in file order.
static func keys() -> Array:
	_ensure_loaded()
	return _defs.keys()


static func has_faction(key: String) -> bool:
	_ensure_loaded()
	return _defs.has(key)


## {key, name, description, symbol (res:// path), primary (Color), secondary (Color)}.
static func get_def(key: String) -> Dictionary:
	_ensure_loaded()
	return _defs.get(key, {})


## The faction's name, or "" for no faction.
static func display_name(key: String) -> String:
	return str(get_def(key).get("name", ""))


## The symbol image, or null when the faction has none (or it is missing).
static func symbol_texture(key: String) -> Texture2D:
	var path := str(get_def(key).get("symbol", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Where the faction's unit definitions are kept.
static func units_path(key: String) -> String:
	return "%s%s.json" % [UNITS_DIR, key]


## Forgets everything loaded, so the next use reloads (the active mods changed).
static func reset() -> void:
	_defs = {}
	_loaded = false


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("factions"):
		push_warning("Factions: could not read %s; no factions available" % PATH)
		return
	var all: Dictionary = parsed["factions"]
	for entry in Mods.files("factions"):
		var extra := Mods.read_json(entry["path"])
		Mods.merge(all, extra.get("factions", {}), entry["mod"], "faction", entry["overrides"])
	for key: String in all:
		var raw: Dictionary = all[key]
		DataSchema.check("faction", key, raw)
		var colors: Dictionary = raw.get("colors", {})
		var primary := Color.from_string(str(colors.get("primary", "#888888")), Color(0.53, 0.53, 0.53))
		_defs[key] = {
			"key": key,
			"name": raw.get("name", key.capitalize()),
			"description": raw.get("description", ""),
			"symbol": raw.get("symbol", ""),
			"primary": primary,
			"secondary": Color.from_string(str(colors.get("secondary", "#ffffff")), Color.WHITE),
		}
