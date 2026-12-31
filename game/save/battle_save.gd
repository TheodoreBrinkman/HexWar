extends RefCounted
## What a saved battle holds, as typed fields instead of a loose Dictionary. Both battles capture into one of these
## (HexSaveState / FieldSaveState) and restore from one; to_dict() / from_dict() are the only places that know the
## JSON key names. The file's "version" lets old saves be upgraded: add a step to migrate() when the format changes.
## 64-bit dice values are written as text (JSON numbers lose precision).

const VERSION := 1
const KIND_HEX := "hex"
const KIND_FIELD := "field"

var kind := KIND_HEX
var seed_value := 0 ## the table's seed (the hex file stores it as a number, the field file as text)
var rng_seed := 0
var rng_state := 0
var turn_number := 1
var active_team := 0
var turn_order: Array[int] = []
var team_count := 2
# The game setup the battle was started from.
var shape := "" ## hex tables only
var biome := ""
var environment := ""
var forces: Array = []
var factions: Array = []
var names: Array = []
var layout: Dictionary = {} ## field tables only: FieldMap.layout()
var units: Array[Dictionary] = [] ## Unit.export_state() plus placement and the close-combat "lock" index
var burning: Array = [] ## hex tables: [[col, row, turns], ...]
var burnt: Array = [] ## hex tables: [[col, row], ...]


func to_dict() -> Dictionary:
	var setup := {"biome": biome, "environment": environment, "forces": forces, "factions": factions, "names": names}
	var out := {
		"version": VERSION,
		"kind": kind,
		"rng_seed": str(rng_seed),
		"rng_state": str(rng_state),
		"turn_number": turn_number,
		"active_team": active_team,
		"turn_order": Array(turn_order),
		"team_count": team_count,
		"setup": setup,
		"units": units,
	}
	if kind == KIND_FIELD:
		out["seed"] = str(seed_value)
		out["layout"] = layout
	else:
		out["seed"] = seed_value
		setup["shape"] = shape
		out["fire"] = {"burning": burning, "burnt": burnt}
	return out


## Reads a save's data (already migrated); missing or odd fields fall back to defaults.
static func from_dict(data: Dictionary) -> RefCounted:
	var save: RefCounted = (load("res://game/save/battle_save.gd") as GDScript).new()
	save.kind = str(data.get("kind", KIND_HEX))
	save.seed_value = int(str(data.get("seed", 0)))
	save.rng_seed = int(str(data.get("rng_seed", 0)))
	save.rng_state = int(str(data.get("rng_state", 0)))
	save.turn_number = int(data.get("turn_number", 1))
	save.active_team = int(data.get("active_team", 0))
	for team in data.get("turn_order", []):
		save.turn_order.append(int(team))
	save.team_count = int(data.get("team_count", 2))
	var setup: Dictionary = data.get("setup", {})
	save.shape = str(setup.get("shape", ""))
	save.biome = str(setup.get("biome", ""))
	save.environment = str(setup.get("environment", ""))
	save.forces = Array(setup.get("forces", []))
	save.factions = Array(setup.get("factions", []))
	save.names = Array(setup.get("names", []))
	save.layout = Dictionary(data.get("layout", {}))
	for entry: Dictionary in data.get("units", []):
		save.units.append(entry)
	var fire: Dictionary = data.get("fire", {})
	save.burning = Array(fire.get("burning", []))
	save.burnt = Array(fire.get("burnt", []))
	return save


## Brings data of an older format up to VERSION, one step per version. Returns {} when the data is unusable
## (not a save, or written by a newer game than this one).
static func migrate(data: Dictionary) -> Dictionary:
	var version := int(data.get("version", 0))
	if version < 1 or version > VERSION:
		return {}
	# Future formats: if version == 1: <upgrade the keys>; version = 2 ... then set data["version"] = VERSION.
	return data
