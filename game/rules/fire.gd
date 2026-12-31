class_name Fire
extends RefCounted
## Burning terrain (Hardwar Core Rulebook, Flammable / Burning Forest, pp.69-73). Flammable terrain hit by a
## Laser, Plasma or Flamer attack catches fire and burns at 1 damage per turn; when its fuel is gone it is burnt
## out (the foliage is gone, so it stops blocking sight). A burning hex is Dangerous and covered in Smoke on top of
## its usual characteristics, and fire can spread to flammable neighbours.
##
## State is per battle (static, like BattleEnv) and lives outside the map, so the GDScript and C# maps stay identical.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const Terrain = preload("res://game/hex/terrain.gd")

## Abilities whose attacks can set terrain alight.
const INCENDIARY: Array[String] = ["laser", "plasma", "flamer"]
## Turns a hex burns before it is burnt out, per terrain armour/fuel (Forest A3, Scrub A2).
const FUEL := {Terrain.Type.FOREST: 3, Terrain.Type.SCRUB: 2}
## A burning hex sets each flammable neighbour alight on a D12 of at most this.
const SPREAD_ON := 2
## Smoke height in meters above the ground (it blocks sight like foliage of this height).
const SMOKE_M := 3.0

static var burning: Dictionary = {} # hex -> turns of fuel left
static var burnt: Dictionary = {} # hex -> true, burnt out


static func reset() -> void:
	burning = {}
	burnt = {}


static func is_burning(hex: Vector2i) -> bool:
	return burning.has(hex)


static func is_burnt(hex: Vector2i) -> bool:
	return burnt.has(hex)


static func is_incendiary(unit: Node3D) -> bool:
	for ability: String in INCENDIARY:
		if unit.has_ability(ability):
			return true
	return false


## True when the terrain at `hex` can catch fire right now.
static func can_ignite(map: Node3D, hex: Vector2i) -> bool:
	if not map.has_hex(hex) or burning.has(hex) or burnt.has(hex):
		return false
	var data: Dictionary = map.info(hex)
	return bool(data.get("flammable", false)) and BattleEnv.atmosphere != "near_vacuum" # no fires without air


## Sets `hex` alight. Returns false when it cannot burn.
static func ignite(map: Node3D, hex: Vector2i) -> bool:
	if not can_ignite(map, hex):
		return false
	var data: Dictionary = map.info(hex)
	burning[hex] = int(data.get("fuel", FUEL.get(int(data["type"]), 2))) # mod tiles may set their own fuel
	return true


## End of a turn: every fire burns down by one and may spread. Returns events [{hex, kind}] with kind
## "spread" (a new fire) or "burnt" (burnt out), in a stable order.
static func end_of_turn(map: Node3D, rng: RandomNumberGenerator) -> Array:
	var events: Array = []
	var current: Array = burning.keys()
	current.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
	var fresh: Array[Vector2i] = []
	for hex: Vector2i in current:
		for n in HexGrid.neighbors(hex):
			if can_ignite(map, n) and not fresh.has(n) and rng.randi_range(1, 12) <= SPREAD_ON:
				fresh.append(n)
	for hex: Vector2i in current:
		burning[hex] = int(burning[hex]) - 1
		if int(burning[hex]) <= 0:
			burning.erase(hex)
			burnt[hex] = true
			events.append({"hex": hex, "kind": "burnt"})
	for hex: Vector2i in fresh:
		if ignite(map, hex):
			events.append({"hex": hex, "kind": "spread"})
	return events
