class_name LineOfSight
extends RefCounted
## Line of sight over the hex map, in real 3D. The line runs from the shooter's eye to the middle of
## the target. Hills and mountains are Solid (they block the line when it passes below their top);
## forests are Foliage: +1 to the effective range per inch of foliage along the line, and
## FOLIAGE_BLOCK_INCHES of it blocks the line completely. Works with either map implementation.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const Terrain = preload("res://game/hex/terrain.gd")

const STEP := HexGrid.HEX_WIDTH * 0.2 # meters between samples along the line
const PARTIAL_COVER_RANGE := 3 # range added when the line passes through an open structure (ruins)


## {los: bool, cover: int (range added by foliage), foliage_inches: int}
static func check(map: Node3D, attacker: Node3D, target: Node3D) -> Dictionary:
	return check_at(map, attacker.hex, attacker, target.hex, target)


## Same test with the two elements standing on arbitrary hexes (their heights and fly heights are
## taken from the elements), e.g. to see whether a guard could spot a unit midway through a move.
static func check_at(map: Node3D, from_hex: Vector2i, attacker: Node3D, to_hex: Vector2i, target: Node3D) -> Dictionary:
	var eye: Vector3 = map.standing_position(from_hex, attacker.fly_height) + Vector3.UP * attacker.height_m * 0.8
	var aim: Vector3 = map.standing_position(to_hex, target.fly_height) + Vector3.UP * target.height_m * 0.5
	var flat := Vector2(aim.x - eye.x, aim.z - eye.z).length()
	var samples := maxi(int(ceil(flat / STEP)), 1)
	var seg := eye.distance_to(aim) / samples
	var foliage_m := 0.0
	var structure := false
	var cache: Dictionary = {}
	for i in range(0, samples + 1):
		var p := eye.lerp(aim, float(i) / samples)
		var hex := HexGrid.from_world(Vector3(p.x, 0.0, p.z))
		if not map.has_hex(hex):
			continue
		if not cache.has(hex):
			var data: Dictionary = map.info(hex)
			var los_class: String = data.get("los", "open")
			var reach := float(data.get("foliage_m", 0.0))
			if Fire.is_burning(hex):
				los_class = "foliage" # burning terrain is covered in smoke
				reach = maxf(reach, Fire.SMOKE_M)
			elif Fire.is_burnt(hex) and los_class == "foliage":
				los_class = "open" # burnt out: the foliage is gone
				reach = 0.0
			cache[hex] = {"los": los_class, "reach": reach, "top": map.surface_position(hex).y}
		var tile: Dictionary = cache[hex]
		# Ground is solid: the line is blocked wherever it dips below the terrain (any elevation, any type).
		if p.y < tile["top"] - 0.05:
			return {"los": false, "cover": 0, "foliage_inches": 0, "partial_cover": false}
		if p.y < tile["top"] + tile["reach"]:
			match tile["los"]:
				"foliage":
					foliage_m += seg
				"structure":
					structure = true # an open structure: partial cover, see-through
	var inches := Rules.meters_to_inches(foliage_m)
	var cover := inches + (PARTIAL_COVER_RANGE if structure else 0) + BattleEnv.cover_bonus()
	return {"los": inches < Rules.FOLIAGE_BLOCK_INCHES, "cover": cover, "foliage_inches": inches, "partial_cover": structure}
