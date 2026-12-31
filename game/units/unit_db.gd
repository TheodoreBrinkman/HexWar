class_name UnitDB
extends RefCounted
## Unit definitions and squads. The generic units (and the named squads) come from
## res://data/units/generic.json; every faction in res://data/factions.json adds its own units from
## res://data/units/<faction key>.json. Add a unit by adding an entry there - no code changes needed
## (see the _comment in generic.json).

const DataSchema = preload("res://game/data/data_schema.gd")
const GENERIC_PATH := "res://data/units/generic.json"
const MODELS: Array[String] = ["mech", "tank", "artillery", "wheeled", "hover", "vtol", "infantry"]
## Rulebook unit type for each model.
const TYPE_OF_MODEL := {"mech": "walker", "tank": "vehicle", "artillery": "vehicle", "wheeled": "vehicle", "hover": "vehicle", "vtol": "aircraft", "infantry": "trooper"}
## Movement type used when a unit lists none among its abilities.
const MOVEMENT_OF_MODEL := {"mech": "walker", "tank": "tracked", "artillery": "tracked", "wheeled": "wheeled", "hover": "hover", "vtol": "omnidirectional", "infantry": "infantry"}

static var _units: Dictionary = {}
static var _squads: Dictionary = {}


## Every unit id (generic first, then each faction's).
static func ids() -> Array:
	_ensure_loaded()
	return _units.keys()


## The units a player of `faction_key` may field: all generic ones plus that faction's own
## ("" = no faction, generic only).
static func ids_for(faction_key: String) -> Array:
	_ensure_loaded()
	var out: Array = []
	for id: String in _units:
		var owner: String = _units[id]["faction"]
		if owner == "" or owner == faction_key:
			out.append(id)
	return out


static func has_unit(id: String) -> bool:
	_ensure_loaded()
	return _units.has(id)


## A normalized definition: every field present, movement/model validated. "faction" is the key of
## the faction the unit belongs to, or "" for a generic unit.
static func get_def(id: String) -> Dictionary:
	_ensure_loaded()
	if not _units.has(id):
		push_error("UnitDB: unknown unit '%s'" % id)
		return _units.values()[0]
	return _units[id]


## Unit ids of a named squad.
static func squad(squad_name: String) -> Array[String]:
	_ensure_loaded()
	var out: Array[String] = []
	for id: String in _squads.get(squad_name, []):
		if _units.has(id):
			out.append(id)
		else:
			push_error("UnitDB: squad '%s' lists unknown unit '%s'" % [squad_name, id])
	return out


## Forgets everything loaded, so the next use reloads (the active mods changed).
static func reset() -> void:
	_units = {}
	_squads = {}


static func _ensure_loaded() -> void:
	if not _units.is_empty():
		return
	var generic := _read(GENERIC_PATH)
	if not generic.has("units"):
		push_error("UnitDB: could not read %s" % GENERIC_PATH)
		_units = {"fallback": _normalize("fallback", {}, "")}
		return
	_add_units(generic["units"], "")
	_squads = generic.get("squads", {})
	for key: String in Factions.keys():
		var path := Factions.units_path(key)
		if not FileAccess.file_exists(path):
			push_warning("UnitDB: faction '%s' has no unit file (%s)" % [key, path])
			continue
		var faction_units := _read(path)
		if faction_units.has("units"):
			_add_units(faction_units["units"], key)
		for entry in Mods.faction_unit_files(key):
			_add_mod_units(Mods.read_json(entry["path"]), key, entry)
	# Mod units: generic ones (any faction may field them) and mod-defined squads.
	for entry in Mods.files("units"):
		var data := Mods.read_json(entry["path"])
		_add_mod_units(data, str(data.get("faction", "")), entry)
		Mods.merge(_squads, data.get("squads", {}), entry["mod"], "squad", entry["overrides"])


static func _read(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("UnitDB: %s is missing or is not valid JSON" % path)
		return {}
	return parsed


static func _add_units(raw_units: Dictionary, faction_key: String) -> void:
	for id: String in raw_units:
		if _units.has(id):
			push_warning("UnitDB: unit id '%s' is defined twice; keeping the first" % id)
			continue
		_units[id] = _normalize(id, raw_units[id], faction_key)


static func _add_mod_units(data: Dictionary, faction_key: String, entry: Dictionary) -> void:
	if faction_key != "" and not Factions.has_faction(faction_key):
		push_warning("UnitDB: mod '%s' adds units to unknown faction '%s'; skipped" % [entry["mod"], faction_key])
		return
	var raw_units: Dictionary = data.get("units", {})
	for id: String in raw_units:
		if id.begins_with("_"):
			continue
		if _units.has(id) and not entry["overrides"]:
			push_warning("UnitDB: mod '%s' unit '%s' already exists; kept the existing one" % [entry["mod"], id])
			continue
		_units[id] = _normalize(id, raw_units[id], faction_key)


static func _normalize(id: String, raw: Dictionary, faction_key: String) -> Dictionary:
	DataSchema.check("unit", id, raw)
	var model: String = raw.get("model", "mech")
	if not MODELS.has(model):
		push_error("UnitDB: unit '%s' uses unknown model '%s'; using mech" % [id, model])
		model = "mech"
	var abilities: Array[String] = []
	for ability: String in raw.get("abilities", []):
		abilities.append(ability.to_lower().replace("-", "_"))
	# The movement type is the ability named after one of the movement profiles (movement_types.json).
	var movement := ""
	for ability: String in abilities:
		if Movement.has_type(ability):
			if movement != "":
				push_warning("UnitDB: unit '%s' lists several movement types; using '%s'" % [id, movement])
				break
			movement = ability
	if movement == "":
		movement = MOVEMENT_OF_MODEL[model]
		abilities.append(movement)
	# Optional Steelfront asset id (res://data/assets.json); empty or unknown = procedural model.
	var asset: String = str(raw.get("asset", ""))
	if asset != "" and not AssetDB.has_asset(asset):
		push_warning("UnitDB: unit '%s' references unknown asset '%s'; using the procedural model" % [id, asset])
		asset = ""
	# Optional projectile visual (res://data/munitions.json); empty or unknown = the default energy bolt.
	var munition: String = str(raw.get("munition", ""))
	if munition != "" and not MunitionFX.has_munition(munition):
		push_warning("UnitDB: unit '%s' references unknown munition '%s'; using the default" % [id, munition])
		munition = ""
	return {
		"id": id,
		"asset": asset,
		"munition": munition,
		"move_sound": str(raw.get("move_sound", "")), # sounds.json id, "none" = silent, "" = by movement type
		"faction": faction_key,
		"name": raw.get("name", id.capitalize()),
		"movement": movement,
		"model": model,
		"type": TYPE_OF_MODEL[model],
		"c": maxi(int(raw.get("c", 2)), 1),
		"m": maxi(int(raw.get("m", 4)), 0),
		"f": maxi(int(raw.get("f", 3)), 0),
		"a": maxi(int(raw.get("a", 3)), 1),
		"d": maxi(int(raw.get("d", 2)), 1),
		"abilities": abilities,
		"height": float(raw.get("height", 3.0)), # meters
		"squad_size": maxi(int(raw.get("squad_size", 1)), 1),
		"barrel": float(raw.get("barrel", 0.5)),
	}
