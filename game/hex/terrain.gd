extends RefCounted
## Terrain definitions. World units are meters; a hex is 7.5 m (about 1 inch of the tabletop game), so hills and
## mountains are groups of elevated hexes (see the elevation levels below), not terrain types. A terrain Type is the
## SURFACE of a hex: its mobility grade, line-of-sight class, cover and destructibility from the Hardwar Core
## Rulebook (Terrain, pp.66-74). Per-movement-type grades live in res://data/movement_types.json.
##
## Mobility grade (cost): 0 Impassable, 1 Plain, 2 Rough, 3 Difficult. Hazard: "" none, "dangerous" (D12 below the
## distance moved = a hit), "hazardous" (a hit check on a Patrol or faster move), "treacherous" (a failed D12 loses
## an action instead of dealing damage).
## LOS class: "open", "foliage" (see-through, +1 range per inch, 6 inches blocks) or "structure" (open structure:
## partial cover). Ground itself is always solid: any hex higher than the line of sight blocks it.
## armor = destructibility A (0 = not destructible); flammable terrain burns; cover 1 = partial cover/dig in.
##
## The hex and the terrain on it are separate: every hex is the same prism (coloured by its type, shaded by elevation),
## and the things standing on it (trees, rocks, model props) are "decor" listed per type in res://data/terrain.json, so
## a mod can add whole new terrain tiles (rules + look + where the map generator puts them) without touching code.
## The 18 built-in types are the Type enum (ids 0..17, rules in ROWS below); mod tiles get the next ids in mod load
## order, which is identical on every machine in a game (the host's mod list), so maps and rules agree.
## KEEP the built-in rows in sync with game/hex_cs/TerrainCs.cs. The C# map reads everything else (mod tiles, decor,
## placement) from this registry, see TerrainCs.Sync().

enum Type { PLAINS, FOREST, SCRUB, RUBBLE, SHALLOWS, DEEP_WATER, CREEK, RIVER, SWAMP, DESERT, SHIFTING_SAND, BADLANDS, SNOW, ICE, CREVASSE, BEACH, RUINS, CRATER }

const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/terrain.json"
const HAZARDS: Array[String] = ["", "dangerous", "hazardous", "treacherous"]
const LOS_CLASSES: Array[String] = ["open", "foliage", "structure"]

## Elevation: every hex has an integer level from MIN_LEVEL to MAX_LEVEL. Levels 0..MAX_LEVEL are land
## (LEVEL_M meters per level above LAND_BASE); levels -1..MIN_LEVEL are water, -level levels deep.
const MIN_LEVEL := -5
const MAX_LEVEL := 20
const LEVEL_M := 0.5 # meters of height (or depth) per level
const LAND_BASE := 0.3 # height of level 0 land, just above the water surface
const ELEVATION_STEP := 4 # levels of climb that cost one extra point for flyers (see climb())
## A step of this many levels (3.5 m) between neighbouring hexes is a Cliff: Impassable except for units with cliff_ok.
const CLIFF_LEVELS := 7

const WATER_SURFACE := 0.0
const SHALLOWS_DEPTH := 1.1
const DEEP_DEPTH := 3.0
const CREEK_DEPTH := 0.5
const RIVER_DEPTH := 1.0
const NO_WATER := Color(0, 0, 0, 0)

## One row per built-in Type, in enum order:
## [label, color, grade, defense, water depth (0 = dry), water color, los, foliage_m, flammable, armor, hazard, cover]
const ROWS := [
	["Plains", Color(0.36, 0.55, 0.3), 1, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Forest", Color(0.12, 0.36, 0.2), 3, 1, 0.0, NO_WATER, "foliage", 4.0, true, 0, "", 0],
	["Scrub", Color(0.42, 0.5, 0.27), 2, 0, 0.0, NO_WATER, "foliage", 1.5, true, 0, "", 0],
	["Rocky Ground", Color(0.5, 0.48, 0.44), 2, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Shallows", Color(0.6, 0.54, 0.38), 2, -1, SHALLOWS_DEPTH, Color(0.25, 0.6, 0.8, 0.5), "open", 0.0, false, 0, "", 0],
	["Deep Water", Color(0.14, 0.16, 0.22), 0, 0, DEEP_DEPTH, Color(0.06, 0.22, 0.5, 0.7), "open", 0.0, false, 0, "", 0],
	["Creek", Color(0.58, 0.52, 0.38), 2, -1, CREEK_DEPTH, Color(0.35, 0.68, 0.82, 0.45), "open", 0.0, false, 0, "", 0],
	["River", Color(0.4, 0.38, 0.3), 3, -1, RIVER_DEPTH, Color(0.2, 0.5, 0.78, 0.6), "open", 0.0, false, 0, "", 0],
	["Swamp", Color(0.3, 0.38, 0.24), 3, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "treacherous", 1],
	["Desert Sand", Color(0.82, 0.7, 0.44), 2, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Shifting Sand", Color(0.88, 0.74, 0.46), 3, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "treacherous", 0],
	["Badlands", Color(0.66, 0.38, 0.24), 3, 1, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Snowfield", Color(0.9, 0.94, 0.97), 1, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Glacier Ice", Color(0.72, 0.85, 0.92), 3, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "treacherous", 0],
	["Crevasse", Color(0.1, 0.16, 0.26), 0, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Beach", Color(0.86, 0.8, 0.6), 1, 0, 0.0, NO_WATER, "open", 0.0, false, 0, "", 0],
	["Ruins", Color(0.46, 0.45, 0.47), 3, 1, 0.0, NO_WATER, "structure", 3.0, false, 2, "hazardous", 1],
	["Crater", Color(0.4, 0.34, 0.28), 3, 1, 0.0, NO_WATER, "open", 0.0, false, 0, "", 1],
]

## Type -> data dictionary {type, id, name, color, height, level, cost, defense, water, surface, depth, water_color,
## los, foliage_m, flammable, armor, hazard, cover} (mod tiles may add "fuel": turns they burn). Built-ins at first,
## mod tiles added when the registry loads (see _ensure_loaded).
static var DATA: Dictionary = _build_data()

static var _loaded := false
static var _revision := 0 ## +1 every time the registry is rebuilt; the C# map (TerrainCs) re-reads it when this changes
static var _names: Array[String] = [] ## type -> lower-case id ("plains", "example_crystal_field")
static var _visuals: Dictionary = {} ## type -> Array[Dictionary] of decorations (see _normalize_decor)
static var _like: Dictionary = {} ## mod type -> the type it copies its rules from
static var _move_over: Dictionary = {} ## mod type -> {movement type id: grade}
static var _destroyed: Dictionary = {} ## mod type -> what it turns into when destroyed (type)
static var _placements: Array[Dictionary] = [] ## where the generator puts mod tiles


static func _build_data() -> Dictionary:
	var out: Dictionary = {}
	var keys := Type.keys()
	for type in Type.values():
		var row: Array = ROWS[type]
		var depth: float = row[4]
		var wet := depth > 0.0
		out[type] = {
			"type": type, "id": str(keys[type]).to_lower(), "name": row[0], "color": row[1], "height": WATER_SURFACE - depth if wet else 0.0, "level": 0,
			"cost": row[2], "defense": row[3], "water": wet, "surface": WATER_SURFACE if wet else 0.0, "depth": depth,
			"water_color": row[5], "los": row[6], "foliage_m": row[7], "flammable": row[8], "armor": row[9],
			"hazard": row[10], "cover": row[11],
		}
	return out


# --- Registry ---------------------------------------------------------------------------------------
## Forgets the mod tiles, so the next use reloads (the active mods changed).
static func reset() -> void:
	_loaded = false


## Changes whenever the registry is rebuilt (the active mods changed), so a cache of it can tell it went stale.
static func revision() -> int:
	_ensure_loaded()
	return _revision


## The fuel (turns it burns) of a type: -1 when it has none of its own (see Fire.ignite).
static func fuel_of(type: int) -> int:
	_ensure_loaded()
	return int(DATA[type].get("fuel", -1))


## How many terrain types exist now (the built-ins plus every active mod's tiles).
static func count() -> int:
	_ensure_loaded()
	return _names.size()


static func builtin_count() -> int:
	return Type.size()


## True when an active mod added terrain tiles.
static func has_mod_tiles() -> bool:
	return count() > builtin_count()


## The lower-case id of a type (the key movement_types.json and mod files use).
static func name_of(type: int) -> String:
	_ensure_loaded()
	return _names[type] if type >= 0 and type < _names.size() else ""


## The type with this id, or -1.
static func id_of(type_id: String) -> int:
	_ensure_loaded()
	return _names.find(type_id)


## The type a mod tile copies its rules (and, per movement type, its grades) from; -1 for a built-in.
static func like_of(type: int) -> int:
	_ensure_loaded()
	return int(_like.get(type, -1))


## The grade a mod tile sets for movement type `movement_id`, or -1 for "as the type it is like".
static func movement_override(type: int, movement_id: String) -> int:
	_ensure_loaded()
	return int((_move_over.get(type, {}) as Dictionary).get(movement_id, -1))


## The decorations drawn on a hex of this type: [{kind: "cone"|"model", count, spread: Vector2, lift, radius, height:
## Vector2 (min, max), color, model, scale, yaw, random_yaw}] with lengths as fractions of the hex size.
static func visual(type: int) -> Array:
	_ensure_loaded()
	return _visuals.get(type, [])


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_revision += 1
	DATA = _build_data()
	_names = []
	for key in Type.keys():
		_names.append(str(key).to_lower())
	_visuals = {}
	_like = {}
	_move_over = {}
	_destroyed = {}
	_placements = []

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var base: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	if base.is_empty():
		push_warning("Terrain: %s is missing or is not valid JSON; terrain has no decorations" % PATH)
	# Decorations and tiles, base game first, then each active mod in load order.
	var visuals_raw: Dictionary = {}
	for key: String in base.get("visuals", {}):
		if not key.begins_with("_") and typeof(base["visuals"][key]) == TYPE_DICTIONARY:
			visuals_raw[key] = {"decor": base["visuals"][key].get("decor", []), "mod": {}}
	var tiles_raw: Dictionary = {}
	for tile_id: String in base.get("tiles", {}):
		if _tile_ok(tile_id, base["tiles"][tile_id], "the base game"):
			tiles_raw[tile_id] = {"raw": base["tiles"][tile_id], "mod": {}}
	for mod_file in Mods.files("terrain"):
		var incoming: Dictionary = Mods.read_json(mod_file["path"])
		var mod_id := str(mod_file["mod"])
		for tile_id: String in incoming.get("tiles", {}):
			if _tile_ok(tile_id, incoming["tiles"][tile_id], "mod '%s'" % mod_id):
				Mods.merge(tiles_raw, {tile_id: {"raw": incoming["tiles"][tile_id], "mod": mod_file}}, mod_id, "terrain tile", mod_file["overrides"])
		for key: String in incoming.get("visuals", {}):
			if not key.begins_with("_") and typeof(incoming["visuals"][key]) == TYPE_DICTIONARY:
				Mods.merge(visuals_raw, {key: {"decor": incoming["visuals"][key].get("decor", []), "mod": mod_file}}, mod_id, "terrain visual", mod_file["overrides"])

	for type in Type.size():
		var entry: Dictionary = visuals_raw.get(_names[type], {})
		_visuals[type] = _normalize_decor(entry.get("decor", []), entry.get("mod", {}), _names[type])
	var destroyed_names: Dictionary = {}
	for tile_id: String in tiles_raw:
		_add_tile(tile_id, tiles_raw[tile_id], visuals_raw, destroyed_names)
	for type: int in destroyed_names:
		var target := _names.find(str(destroyed_names[type]))
		if target >= 0:
			_destroyed[type] = target


## Is `tile_id` / `raw` usable as the definition of a new tile? (a warning says why not)
static func _tile_ok(tile_id: String, raw: Variant, source: String) -> bool:
	if tile_id.begins_with("_"):
		return false
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	if not _valid_id(tile_id):
		push_warning("Terrain: %s: tile id '%s' must be lower-case letters, digits and underscores; skipped" % [source, tile_id])
		return false
	if Type.keys().any(func(key: Variant) -> bool: return str(key).to_lower() == tile_id):
		push_warning("Terrain: %s: tile id '%s' is a built-in terrain; skipped" % [source, tile_id])
		return false
	DataSchema.check("terrain tile", tile_id, raw)
	if (raw as Dictionary).get("movement") is Dictionary:
		DataSchema.check_grades(tile_id + " movement", raw["movement"], [])
	return true


static func _valid_id(text: String) -> bool:
	if text == "" or text.length() > 48:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


## Adds one tile: its rules start as a copy of the type it is "like" (default plains) with its own fields on top.
static func _add_tile(tile_id: String, entry: Dictionary, visuals_raw: Dictionary, destroyed_names: Dictionary) -> void:
	var raw: Dictionary = entry["raw"]
	var mod_file: Dictionary = entry["mod"]
	var like_id := str(raw.get("like", "plains"))
	var like_type := _names.find(like_id)
	if like_type < 0:
		push_warning("Terrain: tile '%s' is like '%s', which is not defined before it; skipped" % [tile_id, like_id])
		return
	var type := _names.size()
	var data: Dictionary = (DATA[like_type] as Dictionary).duplicate()
	data["type"] = type
	data["id"] = tile_id
	data["name"] = str(raw.get("name", tile_id.capitalize()))
	data["color"] = _color(raw.get("color"), data["color"])
	data["cost"] = clampi(int(raw.get("grade", data["cost"])), 0, 3)
	data["defense"] = int(raw.get("defense", data["defense"]))
	data["foliage_m"] = float(raw.get("foliage_m", data["foliage_m"]))
	data["flammable"] = bool(raw.get("flammable", data["flammable"]))
	data["armor"] = maxi(int(raw.get("armor", data["armor"])), 0)
	data["cover"] = int(raw.get("cover", data["cover"]))
	var hazard := str(raw.get("hazard", data["hazard"]))
	data["hazard"] = hazard if HAZARDS.has(hazard) else data["hazard"]
	var los := str(raw.get("los", data["los"]))
	data["los"] = los if LOS_CLASSES.has(los) else data["los"]
	if data["water"] and raw.has("water_color"):
		data["water_color"] = _color(raw["water_color"], data["water_color"])
	if raw.has("fuel"):
		data["fuel"] = maxi(int(raw["fuel"]), 1)
	DATA[type] = data
	_names.append(tile_id)
	_like[type] = like_type

	var over: Dictionary = {}
	var raw_move: Variant = raw.get("movement", {})
	if raw_move is Dictionary:
		for movement_id: String in raw_move:
			over[movement_id] = clampi(int(raw_move[movement_id]), 0, 3)
	_move_over[type] = over
	if raw.has("destroyed"):
		destroyed_names[type] = str(raw["destroyed"])

	var visual: Dictionary = visuals_raw.get(tile_id, {})
	if visual.is_empty():
		_visuals[type] = _normalize_decor(raw.get("decor", []), mod_file, tile_id)
	else:
		_visuals[type] = _normalize_decor(visual.get("decor", []), visual.get("mod", {}), tile_id)

	var placements: Variant = raw.get("placement", [])
	for item: Variant in (placements if placements is Array else [placements]):
		DataSchema.check("tile placement", tile_id, item)
		if typeof(item) == TYPE_DICTIONARY:
			_placements.append(_normalize_placement(type, item))


## One placement rule: {type, biomes: Array[String] (empty = any), chance (per 1024), lo, hi (elevation levels),
## on: Array[int] (types it may replace; empty = any), moisture / detail / coast: Vector2 (min, max)}.
static func _normalize_placement(type: int, raw: Dictionary) -> Dictionary:
	var biomes: Array[String] = []
	for item in raw.get("biomes", []):
		biomes.append(str(item))
	var on: Array[int] = []
	for item in raw.get("on", []):
		var target := _names.find(str(item))
		if target >= 0:
			on.append(target)
	var levels := _vec2(raw.get("levels"), Vector2(0, MAX_LEVEL))
	return {
		"type": type, "biomes": biomes, "on": on, "chance": clampi(int(raw.get("chance", 0)), 0, 1024),
		"lo": int(levels.x), "hi": int(levels.y),
		"moisture": _vec2(raw.get("moisture"), Vector2(-2.0, 2.0)),
		"detail": _vec2(raw.get("detail"), Vector2(-2.0, 2.0)),
		"coast": _vec2(raw.get("coast"), Vector2(-2.0, 3.0)),
	}


## The mod tile (if any) that goes on this hex instead of `base`, the terrain the biome chose. Pure integer hash and
## the generator's own noise values, so every machine with the same mods makes the same map.
static func placed(biome: String, level: int, m: float, d: float, coast: float, hex: Vector2i, seed_value: int, base: int) -> int:
	_ensure_loaded()
	for rule in _placements:
		if level < int(rule["lo"]) or level > int(rule["hi"]):
			continue
		var biomes: Array = rule["biomes"]
		if not biomes.is_empty() and not biomes.has(biome):
			continue
		var on: Array = rule["on"]
		if not on.is_empty() and not on.has(base):
			continue
		var moisture: Vector2 = rule["moisture"]
		var detail: Vector2 = rule["detail"]
		var shore: Vector2 = rule["coast"]
		if m < moisture.x or m > moisture.y or d < detail.x or d > detail.y or coast < shore.x or coast > shore.y:
			continue
		var roll := ((hex.x * 73856093) ^ (hex.y * 19349663) ^ (seed_value * 83492791) ^ ((int(rule["type"]) + 1) * 2654435761)) & 1023
		if roll < int(rule["chance"]):
			return int(rule["type"])
	return base


## Decorations as the renderer wants them (see visual()). Model paths of a mod's decor are checked against its folder.
static func _normalize_decor(raw_list: Variant, mod_file: Dictionary, label := "") -> Array:
	var out: Array = []
	if not raw_list is Array:
		return out
	var number := 0
	for item: Variant in raw_list:
		number += 1
		DataSchema.check("terrain decor", "%s, decoration %d" % [label, number], item)
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var decor: Dictionary = {
			"count": maxi(int(item.get("count", 1)), 1),
			"spread": _vec2(item.get("spread"), Vector2.ZERO),
			"lift": float(item.get("lift", 0.0)),
		}
		if item.has("model"):
			var path := str(item["model"])
			if not mod_file.is_empty():
				path = Mods.mod_path(mod_file, path)
			if path == "" or not Mods.is_model_path(path):
				push_warning("Terrain: decor model '%s' must be a glTF/FBX model inside the mod; skipped" % item["model"])
				continue
			decor["kind"] = "model"
			decor["model"] = path
			decor["scale"] = float(item.get("scale", 1.0))
			var yaw: Variant = item.get("yaw", 0.0)
			decor["random_yaw"] = typeof(yaw) == TYPE_STRING and str(yaw) == "random"
			decor["yaw"] = 0.0 if decor["random_yaw"] or typeof(yaw) == TYPE_STRING else deg_to_rad(float(yaw))
		else:
			var height: Vector2 = _vec2(item.get("height"), Vector2.ZERO)
			if not item.get("height") is Array:
				height = Vector2(float(item.get("height", 0.2)), float(item.get("height", 0.2)))
			decor["kind"] = "cone"
			decor["radius"] = float(item.get("radius", 0.2))
			decor["height"] = height
			decor["color"] = _color(item.get("color"), Color(0.5, 0.5, 0.5))
		out.append(decor)
	return out


## [r, g, b(, a)] 0-1 or an html colour string; `fallback` when it is neither.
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


# --- Rules helpers ----------------------------------------------------------------------------------
## Height in meters of the solid ground of a hex at `level` (the seabed for water levels).
static func ground_height(level: int) -> float:
	return LAND_BASE + level * LEVEL_M if level >= 0 else WATER_SURFACE + level * LEVEL_M


## The bare terrain type an elevation level gets before the biome adds surface.
static func type_for_level(level: int) -> int:
	if level >= 0:
		return Type.PLAINS
	return Type.SHALLOWS if level == -1 else Type.DEEP_WATER


## Extra movement points for changing elevation by `level_change` levels (rolling ground is free).
static func climb(level_change: int) -> int:
	return absi(level_change) / ELEVATION_STEP


## True when the step between two neighbouring hexes (signed elevations) is a cliff.
static func is_cliff(from_elevation: int, to_elevation: int) -> bool:
	return absi(to_elevation - from_elevation) >= CLIFF_LEVELS


static func info(type: int) -> Dictionary:
	_ensure_loaded()
	return DATA[type]


static func is_passable(type: int) -> bool:
	_ensure_loaded()
	return DATA[type]["cost"] > 0


## What destroyed terrain turns into (rulebook: A reduced to 0 makes Ruins, then Rubble); -1 = not destructible.
static func destroyed_type(type: int) -> int:
	_ensure_loaded()
	match type:
		Type.RUINS, Type.FOREST, Type.SCRUB:
			return Type.RUBBLE
	return int(_destroyed.get(type, -1))


## Default movement costs indexed by Type (used when no movement profile is given).
static func default_costs() -> Array:
	_ensure_loaded()
	var out: Array = []
	for type in _names.size():
		out.append(DATA[type]["cost"])
	return out
