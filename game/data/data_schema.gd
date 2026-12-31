extends RefCounted
## Describes the shape of every kind of data entry (units, munitions, assets, factions, field pieces) and checks entries
## against it when they are loaded, so a typo in a JSON file (a misspelt key, text where a number belongs, a value out
## of range, an unknown choice) is reported with the entry it is in instead of being silently ignored or coerced.
##
## Checking never changes what the game loads: the databases still normalize and fall back as before. Problems go to the
## log as warnings and are kept in problems() for tests and a log screen. Mods are checked the same way as the base game.
##
## A field is described as [type, a, b]:
##   ["string"], ["bool"], ["dict"], ["color"]       (color: [r, g, b(, a)] numbers, or an HTML colour string)
##   ["int", min, max], ["number", min, max]         (min / max may be null; an int must have no fraction)
##   ["enum", [allowed strings]]
##   ["list", item type]                             (a list of "string", "number" or "dict")
##   ["pair"]                                        (two numbers)
## Keys starting with "_" are comments and are ignored.

const UNIT := {
	"name": ["string"],
	"model": ["enum", ["mech", "tank", "artillery", "wheeled", "hover", "vtol", "infantry"]],
	"c": ["int", 1, null], "m": ["int", 0, null], "f": ["int", 0, null], "a": ["int", 1, null], "d": ["int", 1, null],
	"abilities": ["list", "string"],
	"height": ["number", 0.01, null],
	"squad_size": ["int", 1, null],
	"barrel": ["number", 0.0, null],
	"asset": ["string"], "munition": ["string"], "move_sound": ["string"],
}

const MUNITION := {
	"kind": ["enum", ["bolt", "tracer", "model"]],
	"file": ["string"],
	"length_m": ["number", 0.0, null], "size": ["number", 0.0, null], "speed": ["number", 0.01, null],
	"flip": ["bool"],
	"arc": ["number", 0.0, null], "arc_min": ["number", 0.0, null],
	"trail": ["enum", ["none", "smoke", "fire", "tracer"]],
	"color": ["string"],
	"impact": ["number", 0.0, null],
	"salvo": ["int", 1, null], "salvo_gap": ["number", 0.0, null], "spread": ["number", 0.0, null],
	"fire_sound": ["string"], "impact_sound": ["string"],
}

const ASSET := {
	"scene": ["string"], "destroyed": ["string"], "pack": ["string"], "file": ["string"],
	"scale": ["number", 0.0001, null],
	"animations": ["dict"], "loop": ["list", "string"], "turret": ["string"], "rotors": ["list", "dict"],
	"track_u_per_m": ["number", 0.0, null], "move_ref_mps": ["number", 0.0, null],
}

const FACTION := {
	"name": ["string"], "description": ["string"], "symbol": ["string"], "colors": ["dict"],
}

const FIELD_PIECE := {
	"name": ["string"],
	"kind": ["enum", ["hill", "foliage", "structure"]],
	"footprint": ["enum", ["circle", "box"]],
	"radius": ["number", 0.0, null], "size": ["pair"],
	"height": ["number", null, null], "edge": ["number", 0.0, null],
	"los": ["enum", ["solid", "foliage", "structure", "open"]],
	"grade": ["int", 0, 3], "cover": ["int", 0, null],
	"color": ["color"], "decor": ["list", "dict"],
}

## One sound of sounds.json (a recording "file" and / or a "synth" recipe).
const SOUND := {
	"file": ["string"], "bus": ["string"], "loop": ["bool"],
	"volume_db": ["number", null, null], "idle_db": ["number", null, null], "pitch_var": ["number", 0.0, null],
	"max_distance": ["number", 0.01, null], "unit_size": ["number", 0.01, null],
	"synth": ["dict"],
}

const SOUND_SYNTH := {
	"length": ["number", 0.01, null], "loop": ["bool"], "layers": ["list", "dict"],
}

const SOUND_LAYER := {
	"type": ["enum", ["sine", "square", "saw", "noise"]],
	"f0": ["number", 0.0, null], "f1": ["number", 0.0, null], "sweep": ["number", 0.0, null],
	"lp": ["number", 0.0, null], "lp0": ["number", 0.0, null], "lp1": ["number", 0.0, null],
	"gain": ["number", 0.0, null], "attack": ["number", 0.0, null], "decay": ["number", 0.0, null],
	"delay": ["number", 0.0, null], "repeat": ["number", 0.0, null],
	"am_hz": ["number", 0.0, null], "am_depth": ["number", 0.0, 1.0],
}

## An entry of the "munitions" table of sounds.json (which sounds a munition makes).
const MUNITION_SOUND := {"fire": ["string"], "impact": ["string"]}

## One decoration on a terrain tile: a coloured cone ("shape") or a 3D "model".
const TERRAIN_DECOR := {
	"shape": ["enum", ["cone"]], "model": ["string"],
	"count": ["int", 1, null], "spread": ["pair"],
	"radius": ["number", 0.0, null], "height": ["range"], "lift": ["number", null, null],
	"color": ["color"], "scale": ["number", 0.0001, null], "yaw": ["number or", "random"],
}

## A terrain tile a mod adds (see MODDING.md).
const TERRAIN_TILE := {
	"name": ["string"], "like": ["string"], "color": ["color"], "water_color": ["color"],
	"grade": ["int", 0, 3], "defense": ["int", null, null], "cover": ["int", null, null],
	"foliage_m": ["number", 0.0, null], "flammable": ["bool"], "armor": ["int", 0, null], "fuel": ["int", 1, null],
	"hazard": ["enum", ["", "dangerous", "hazardous", "treacherous"]],
	"los": ["enum", ["open", "foliage", "structure"]],
	"movement": ["dict"], "destroyed": ["string"],
	"decor": ["list", "dict"], "placement": ["any"],
}

## Where the map generator puts a mod tile.
const TERRAIN_PLACEMENT := {
	"biomes": ["list", "string"], "on": ["list", "string"], "chance": ["int", 0, 1024], "levels": ["pair"],
	"moisture": ["pair"], "detail": ["pair"], "coast": ["pair"],
}

## One movement type of movement_types.json (its "terrain_cost" is checked by check_grades()).
const MOVEMENT_TYPE := {
	"label": ["string"], "terrain_cost": ["dict"], "grade_map": ["list", "number"],
	"elevation_cost": ["int", 0, null], "hover_height": ["number", 0.0, null], "cliff_ok": ["bool"],
}

## A mod's mod.json. The keys that name data files hold one file name or a list of them.
const MOD := {
	"id": ["string"], "name": ["string"], "version": ["string"], "author": ["string"], "description": ["string"],
	"min_game_version": ["string"], "priority": ["int", null, null], "overrides": ["bool"],
	"dependencies": ["any"], "load_after": ["list", "string"],
	"factions": ["text or list"], "units": ["text or list"], "assets": ["text or list"], "munitions": ["text or list"],
	"sounds": ["text or list"], "terrain": ["text or list"], "field_pieces": ["text or list"],
	"faction_units": ["dict"],
}

## kind name -> field table. Kinds are the names the loaders pass to check().
const SCHEMAS := {
	"unit": UNIT, "munition": MUNITION, "asset": ASSET, "faction": FACTION, "field piece": FIELD_PIECE,
	"sound": SOUND, "sound synth": SOUND_SYNTH, "sound layer": SOUND_LAYER, "munition sound": MUNITION_SOUND,
	"terrain decor": TERRAIN_DECOR, "terrain tile": TERRAIN_TILE, "tile placement": TERRAIN_PLACEMENT,
	"movement type": MOVEMENT_TYPE, "mod": MOD,
}

static var _problems: PackedStringArray = []


## Problems found by check() since the last reset (for tests and a log screen).
static func problems() -> PackedStringArray:
	return _problems


## Forgets the recorded problems (the databases are about to reload).
static func reset() -> void:
	_problems = []


## Validates one entry and logs and records each problem. `kind` is a key of SCHEMAS, `id` the entry's id. Returns the
## number of problems.
static func check(kind: String, id: String, entry: Variant) -> int:
	var found := validate(kind, id, entry)
	for text in found:
		push_warning("Data: " + text)
		_problems.append(text)
	return found.size()


## The problems of one entry, without logging them. Empty when the entry is valid.
static func validate(kind: String, id: String, entry: Variant) -> PackedStringArray:
	var out: PackedStringArray = []
	var where := "%s '%s'" % [kind, id]
	if typeof(entry) != TYPE_DICTIONARY:
		out.append("%s is not an object" % where)
		return out
	var table: Dictionary = SCHEMAS.get(kind, {})
	var data: Dictionary = entry
	for key: String in data:
		if key.begins_with("_"):
			continue
		if not table.has(key):
			out.append("%s: unknown field '%s'%s" % [where, key, _suggest(key, table)])
			continue
		var problem := _check_value(table[key], data[key])
		if problem != "":
			out.append("%s: field '%s' %s" % [where, key, problem])
	if kind == "asset" and not data.has("scene") and not (data.has("pack") and data.has("file")):
		out.append("%s: needs a \"scene\" or a \"pack\" and \"file\"" % where)
	if kind == "terrain decor" and not data.has("shape") and not data.has("model"):
		out.append("%s: needs a \"shape\" or a \"model\"" % where)
	if kind == "movement type" and data.get("grade_map") is Array and (data["grade_map"] as Array).size() != 4:
		out.append("%s: field 'grade_map' must have four numbers, one per grade 0 to 3" % where)
	if kind == "sound" and not data.has("file") and not data.has("synth"):
		out.append("%s: needs a \"file\" or a \"synth\" recipe" % where)
	return out


## Checks the grades of a "terrain_cost" style table ({terrain id: 0 to 3}) and logs each problem. `known` lists the
## terrain ids that exist (empty = do not check the names). Returns the number of problems.
static func check_grades(id: String, grades: Variant, known: Array) -> int:
	var found: PackedStringArray = []
	var where := "'%s'" % id
	if typeof(grades) != TYPE_DICTIONARY:
		found.append("%s: grades must be an object" % where)
	else:
		for key: String in grades:
			if key.begins_with("_"):
				continue
			if not known.is_empty() and not known.has(key):
				found.append("%s: grade for unknown terrain '%s'%s" % [where, key, _suggest_in(key, known)])
				continue
			var problem := _check_value(["int", 0, 3], grades[key])
			if problem != "":
				found.append("%s: grade for '%s' %s" % [where, key, problem])
	for text in found:
		push_warning("Data: " + text)
		_problems.append(text)
	return found.size()


## The problem with `value` against the field spec, or "".
static func _check_value(spec: Array, value: Variant) -> String:
	var type: String = spec[0]
	match type:
		"string":
			return "" if typeof(value) == TYPE_STRING else "must be text"
		"bool":
			return "" if typeof(value) == TYPE_BOOL else "must be true or false"
		"dict":
			return "" if typeof(value) == TYPE_DICTIONARY else "must be an object"
		"color":
			if typeof(value) == TYPE_STRING:
				return "" if Color.html_is_valid(str(value)) else "is not a valid colour"
			if value is Array and (value as Array).size() >= 3 and (value as Array).size() <= 4 and _all_numbers(value):
				return ""
			return "must be [r, g, b] or an HTML colour"
		"pair":
			return "" if value is Array and (value as Array).size() == 2 and _all_numbers(value) else "must be two numbers [x, z]"
		"range":
			if _is_number(value) or (value is Array and (value as Array).size() == 2 and _all_numbers(value)):
				return ""
			return "must be a number or [min, max]"
		"number or":
			return "" if _is_number(value) or value == spec[1] else "must be a number or \"%s\"" % spec[1]
		"text or list":
			if typeof(value) == TYPE_STRING:
				return ""
			if value is Array:
				for item: Variant in value:
					if typeof(item) != TYPE_STRING:
						return "must be a file name or a list of file names"
				return ""
			return "must be a file name or a list of file names"
		"any":
			return ""
		"enum":
			var allowed: Array = spec[1]
			return "" if allowed.has(value) else "must be one of %s" % ", ".join(PackedStringArray(allowed))
		"list":
			if not value is Array:
				return "must be a list"
			for item: Variant in value:
				if not _is_item(spec[1], item):
					return "has an item that is not %s" % ("text" if spec[1] == "string" else str(spec[1]))
			return ""
		"int", "number":
			if not _is_number(value):
				return "must be a number"
			var number := float(value)
			if type == "int" and not is_equal_approx(number, roundf(number)):
				return "must be a whole number"
			if spec[1] != null and number < float(spec[1]):
				return "must be at least %s" % spec[1]
			if spec[2] != null and number > float(spec[2]):
				return "must be at most %s" % spec[2]
			return ""
	return ""


static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


static func _all_numbers(list: Array) -> bool:
	for item: Variant in list:
		if not _is_number(item):
			return false
	return true


static func _is_item(item_type: String, item: Variant) -> bool:
	match item_type:
		"string":
			return typeof(item) == TYPE_STRING
		"number":
			return _is_number(item)
		"dict":
			return typeof(item) == TYPE_DICTIONARY
	return true


## " (did you mean 'x'?)" when an unknown key is one edit away from a real one, else "".
static func _suggest(key: String, table: Dictionary) -> String:
	var lowered := key.to_lower().replace("-", "_")
	for candidate: String in table:
		if candidate == lowered or _one_edit(candidate, lowered):
			return " (did you mean '%s'?)" % candidate
	return ""


## Same as _suggest() for a plain list of names.
static func _suggest_in(key: String, names: Array) -> String:
	var lowered := key.to_lower().replace("-", "_")
	for candidate: String in names:
		if candidate == lowered or _one_edit(candidate, lowered):
			return " (did you mean '%s'?)" % candidate
	return ""


static func _one_edit(a: String, b: String) -> bool:
	if absi(a.length() - b.length()) > 1 or a == b:
		return false
	var i := 0
	while i < mini(a.length(), b.length()) and a[i] == b[i]:
		i += 1
	if a.length() == b.length():
		return a.substr(i + 1) == b.substr(i + 1)
	if a.length() > b.length():
		return a.substr(i + 1) == b.substr(i)
	return a.substr(i) == b.substr(i + 1)
