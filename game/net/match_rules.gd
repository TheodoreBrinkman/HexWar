extends RefCounted
## The rules of a networked match that the lobby leader sets: table shape, biome, environment, force limits, the optional
## height-map table layout and the mods in use. HexWarMatch replicates them as a plain Dictionary (to_dict); this is the
## typed view the lobby and the battle read them through (from_dict fills defaults and fixes wrong types).

var shape := "rectangle"
var biome: String = Biome.DEFAULT
var env := "||"
var budget: int = GameSetup.DEFAULT_BUDGET
var min_elements: int = GameSetup.DEFAULT_MIN_ELEMENTS
var max_elements: int = GameSetup.DEFAULT_MAX_ELEMENTS
var field: Dictionary = {} # height-map table layout (FieldLayout / FieldMap.layout()); empty = the hex map
var mods: Array = [] # share entries ("id|version|sha256") of the mods this game uses


static func from_dict(d: Dictionary) -> RefCounted:
	var r := new()
	r.shape = str(d.get("shape", r.shape))
	r.biome = str(d.get("biome", r.biome))
	r.env = str(d.get("env", r.env))
	r.budget = int(d.get("budget", r.budget))
	r.min_elements = int(d.get("min", r.min_elements))
	r.max_elements = int(d.get("max", r.max_elements))
	var f = d.get("field", {})
	r.field = f if f is Dictionary else {}
	var m = d.get("mods", [])
	r.mods = m if m is Array else []
	return r


func to_dict() -> Dictionary:
	return {
		"shape": shape, "biome": biome, "env": env, "budget": budget, "min": min_elements, "max": max_elements,
		"field": field, "mods": mods,
	}


func uses_field() -> bool:
	return not field.is_empty()
