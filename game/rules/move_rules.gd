extends RefCounted
## Movement rules from the Hardwar rulebook, on the hex grid (1 hex = 1 inch of the tabletop game).
##
##  - Cautious: up to M hexes. Patrol: up to 2x M. Rapid: up to 3x M in a straight line.
##  - Every hex costs 1, plus elevation_cost per elevation level changed (flyers).
##  - Terrain grades come from the unit's movement profile (see Movement): 0 cannot enter,
##    1 Plain, 2 Rough, 3 Difficult. A move that touches Rough or Difficult terrain loses 1 M
##    (before the mode multiplier). A move through Difficult terrain cannot be combined with
##    shooting, and a Rapid move through it risks a hit.
##  - Friendly elements can be passed (not stopped on); enemy elements block and no move may
##    end in base contact (an adjacent hex) with an enemy except by a Charge.
##
## Works on any map object with has_hex(), info() - so with both the GDScript and C# maps.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const Terrain = preload("res://game/hex/terrain.gd")

const MODE_MULT := {"cautious": 1, "patrol": 2, "rapid": 3, "jump": 1}
## Search layers: what the path so far has touched.
const LAYER_PLAIN := 0
const LAYER_ROUGH := 1
const LAYER_DIFFICULT := 2


# --- Hex lines ---------------------------------------------------------------------
## The hexes on the straight line from a to b, both included.
static func hex_line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var steps := HexGrid.distance(a, b)
	var out: Array[Vector2i] = []
	if steps == 0:
		out.append(a)
		return out
	# A tiny nudge keeps lines that run exactly along a hex edge from flipping between hexes.
	var ax := float(a.x) + 1e-6
	var az := float(a.y) + 2e-6
	var ay := -ax - az
	var bx := float(b.x) + 1e-6
	var bz := float(b.y) + 2e-6
	var by := -bx - bz
	for i in steps + 1:
		var t := float(i) / float(steps)
		out.append(_cube_round(lerpf(ax, bx, t), lerpf(ay, by, t), lerpf(az, bz, t)))
	return out


static func _cube_round(x: float, y: float, z: float) -> Vector2i:
	var rx := roundf(x)
	var ry := roundf(y)
	var rz := roundf(z)
	var dx := absf(rx - x)
	var dy := absf(ry - y)
	var dz := absf(rz - z)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(int(rx), int(rz))


# --- Allowances ----------------------------------------------------------------------
## Hexes a move of `mode` may cover, given the layer (terrain touched) of the path.
static func allowance(m: int, mode: String, layer: int) -> int:
	return int(MODE_MULT[mode]) * maxi(m - (1 if layer >= LAYER_ROUGH else 0), 0)


static func _next_layer(layer: int, grade: int) -> int:
	if grade == 3:
		return LAYER_DIFFICULT
	if grade == 2:
		return maxi(layer, LAYER_ROUGH)
	return layer


## Hexes adjacent to any enemy of `unit`: no move may enter them (that needs a Charge).
static func enemy_zone(unit: Node3D, unit_at: Dictionary) -> Dictionary:
	var zone: Dictionary = {}
	for hex: Vector2i in unit_at:
		var other: Node3D = unit_at[hex]
		if other.team != unit.team:
			for n in HexGrid.neighbors(hex):
				zone[n] = true
	return zone


# --- Walking / driving / flying (any path) ---------------------------------------------
## Every hex `unit` can reach with a move of `mode` (cautious or patrol).
## Returns {"dest": {hex: {dist, layer, state}}, "came": {state: state}, "mode": mode}.
## A destination is never occupied; a 0-hex Cautious move (staying put) is included.
static func reachable(map: Node3D, unit: Node3D, mode: String, unit_at: Dictionary) -> Dictionary:
	var grades: Array = unit.move_profile["grades"]
	var elevation_cost: int = unit.move_profile["elevation_cost"]
	var flyer := BattleEnv.is_flyer(unit.move_profile)
	if mode == "rapid" and not BattleEnv.allows_rapid():
		return {"dest": {}, "came": {}, "mode": mode}
	var cap := allowance(unit.m, mode, LAYER_PLAIN)
	var zone := enemy_zone(unit, unit_at)
	var info_cache: Dictionary = {}
	var best: Dictionary = {}
	var came: Dictionary = {}
	var start := Vector3i(unit.hex.x, unit.hex.y, LAYER_PLAIN)
	best[start] = 0
	var buckets: Array = []
	for i in cap + 1:
		buckets.append([])
	buckets[0].append(start)
	for dist in cap + 1:
		for state: Vector3i in buckets[dist]:
			if best[state] != dist:
				continue
			var hex := Vector2i(state.x, state.y)
			var here: Dictionary = _info(map, hex, info_cache)
			var level: int = here["level"]
			for n in HexGrid.neighbors(hex):
				if not map.has_hex(n) or zone.has(n):
					continue
				var occupant: Node3D = unit_at.get(n)
				if occupant != null and occupant.team != unit.team:
					continue
				var n_info: Dictionary = _info(map, n, info_cache)
				if _cliff_blocked(unit.move_profile, here, n_info):
					continue
				var grade: int = BattleEnv.adjust_grade(grades[n_info["type"]], flyer)
				if grade == 0:
					continue
				var layer := _next_layer(state.z, grade)
				var n_dist: int = dist + 1 + elevation_cost * Terrain.climb(int(n_info["level"]) - level)
				if n_dist > allowance(unit.m, mode, layer):
					continue
				var n_state := Vector3i(n.x, n.y, layer)
				if not best.has(n_state) or n_dist < best[n_state]:
					best[n_state] = n_dist
					came[n_state] = state
					if n_dist <= cap:
						buckets[n_dist].append(n_state)
	var dest: Dictionary = {}
	for state: Vector3i in best:
		var hex := Vector2i(state.x, state.y)
		if hex == unit.hex:
			if mode != "cautious" or state.z != LAYER_PLAIN:
				continue
		elif unit_at.has(hex):
			continue
		var entry: Dictionary = dest.get(hex, {})
		if entry.is_empty() or state.z < entry["layer"] or (state.z == entry["layer"] and best[state] < entry["dist"]):
			dest[hex] = {"dist": best[state], "layer": state.z, "state": state}
	return {"dest": dest, "came": came, "mode": mode}


# --- Straight-line moves (Rapid, Jump Jets) ------------------------------------------------
## Straight-line destinations. With `ignore_terrain` (jump jets) the terrain in between does
## not matter, only the landing hex does. Same result shape as reachable(), but every
## destination carries its `path` (hexes, start excluded).
static func straight(map: Node3D, unit: Node3D, mode: String, unit_at: Dictionary, ignore_terrain: bool = false) -> Dictionary:
	var grades: Array = unit.move_profile["grades"]
	var elevation_cost: int = 0 if ignore_terrain else int(unit.move_profile["elevation_cost"])
	if mode == "rapid" and not BattleEnv.allows_rapid():
		return {"dest": {}, "came": {}, "mode": mode}
	var cap := allowance(unit.m, mode, LAYER_PLAIN)
	var zone := enemy_zone(unit, unit_at)
	var info_cache: Dictionary = {}
	var dest: Dictionary = {}
	for target in HexGrid.range_around(unit.hex, cap):
		if not map.has_hex(target) or unit_at.has(target):
			continue
		var plan := _walk_line(map, unit, hex_line(unit.hex, target), grades, elevation_cost, zone, unit_at, ignore_terrain, info_cache)
		if plan.is_empty() or plan["dist"] > allowance(unit.m, mode, plan["layer"]):
			continue
		dest[target] = plan
	return {"dest": dest, "came": {}, "mode": mode}


## Checks one straight line. Returns {dist, layer, path} or {} when it cannot be walked.
static func _walk_line(map: Node3D, unit: Node3D, line: Array[Vector2i], grades: Array, elevation_cost: int, zone: Dictionary, unit_at: Dictionary, ignore_terrain: bool, info_cache: Dictionary, allow_zone_end: bool = false) -> Dictionary:
	var layer := LAYER_PLAIN
	var dist := 0
	var path: Array[Vector2i] = []
	var previous: Vector2i = unit.hex
	for i in range(1, line.size()):
		var step: Vector2i = line[i]
		if not map.has_hex(step):
			return {}
		var occupant: Node3D = unit_at.get(step)
		if occupant != null and occupant.team != unit.team:
			return {}
		var is_last := i == line.size() - 1
		if zone.has(step) and not (allow_zone_end and is_last):
			return {}
		var info: Dictionary = _info(map, step, info_cache)
		if not ignore_terrain and _cliff_blocked(unit.move_profile, _info(map, previous, info_cache), info):
			return {}
		var grade: int = BattleEnv.adjust_grade(grades[info["type"]], BattleEnv.is_flyer(unit.move_profile))
		if ignore_terrain and not is_last:
			grade = 1
		if grade == 0:
			return {}
		layer = _next_layer(layer, grade)
		dist += 1 + elevation_cost * Terrain.climb(int(info["level"]) - int(_info(map, previous, info_cache)["level"]))
		path.append(step)
		previous = step
	return {"dist": dist, "layer": layer, "path": path}


## A Charge path: a straight line from `unit` up to base contact with `target`.
## Returns {dist, layer, path, mode} or {} when the charge is impossible.
static func charge_path(map: Node3D, unit: Node3D, target: Node3D, unit_at: Dictionary) -> Dictionary:
	var line := hex_line(unit.hex, target.hex)
	line.pop_back() # stop in base contact, on the hex before the target
	var mode := "rapid" if unit.has_ability("rapid") and BattleEnv.allows_rapid() else "patrol"
	var grades: Array = unit.move_profile["grades"]
	var elevation_cost: int = unit.move_profile["elevation_cost"]
	var plan := _walk_line(map, unit, line, grades, elevation_cost, {}, unit_at, false, {})
	if plan.is_empty():
		return {}
	if plan["dist"] > allowance(unit.m, mode, plan["layer"]):
		return {}
	plan["mode"] = mode
	# The path must not end on another unit.
	if not plan["path"].is_empty() and unit_at.has(plan["path"].back()):
		return {}
	return plan


# --- Results -----------------------------------------------------------------------------
## The hexes of the move to `hex` (the start hex excluded).
static func path_to(plan: Dictionary, hex: Vector2i) -> Array[Vector2i]:
	var entry: Dictionary = plan["dest"][hex]
	if entry.has("path"):
		return entry["path"]
	var out: Array[Vector2i] = []
	var state: Vector3i = entry["state"]
	while plan["came"].has(state):
		out.push_front(Vector2i(state.x, state.y))
		state = plan["came"][state]
	return out


## Hits suffered from the terrain on a move: a Rapid move through Difficult terrain rolls a
## D12 and takes a (non-critical) hit if the result is lower than the distance moved.
static func terrain_hits(layer: int, mode: String, dist: int, rng: RandomNumberGenerator) -> Dictionary:
	if layer == LAYER_DIFFICULT and mode == "rapid":
		var die := rng.randi_range(1, 12)
		return {"hits": 1 if die < dist else 0, "die": die}
	return {"hits": 0, "die": 0}


## A step between two neighbouring hexes that is a cliff stops every unit that cannot scale cliffs.
static func _cliff_blocked(profile: Dictionary, from_info: Dictionary, to_info: Dictionary) -> bool:
	return not profile.get("cliff_ok", false) and Terrain.is_cliff(int(from_info["elevation"]), int(to_info["elevation"]))


## The risks of a move along `path` (hexes entered, start excluded) at `mode` over `dist` hexes. Hover craft and
## aircraft ignore ground hazards. Rulebook: Dangerous terrain - a D12 below the distance moved is a hit;
## Hazardous - the same check on a Patrol move, and Rapid takes one hit automatically plus the check for a second;
## Treacherous - a failed D12 costs one action instead. Burning/Gale rules add Treacherous movement everywhere.
## Returns {hits: int, lost_actions: int, rolls: Array of {kind, die}}.
static func hazard_risk(map: Node3D, move_profile: Dictionary, path: Array, mode: String, dist: int, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"hits": 0, "lost_actions": 0, "rolls": []}
	if float(move_profile.get("hover_height", 0.0)) > 0.0 or path.is_empty():
		return out
	var dangerous := false
	var hazardous := false
	var treacherous := BattleEnv.has("gale")
	for hex: Vector2i in path:
		if Fire.is_burning(hex):
			dangerous = true # burning terrain is Dangerous on top of its usual characteristics
		match str(map.info(hex).get("hazard", "")):
			"dangerous":
				dangerous = true
			"hazardous":
				hazardous = true
			"treacherous":
				treacherous = true
	if dangerous:
		var die := rng.randi_range(1, 12)
		out["rolls"].append({"kind": "dangerous", "die": die})
		if die < dist:
			out["hits"] += 1
	if hazardous and mode != "cautious":
		if mode == "rapid":
			out["hits"] += 1
		var die := rng.randi_range(1, 12)
		out["rolls"].append({"kind": "hazardous", "die": die})
		if die < dist:
			out["hits"] += 1
	if treacherous:
		var die := rng.randi_range(1, 12)
		out["rolls"].append({"kind": "treacherous", "die": die})
		if die < dist:
			out["lost_actions"] += 1
	return out


static func _info(map: Node3D, hex: Vector2i, cache: Dictionary) -> Dictionary:
	if not cache.has(hex):
		cache[hex] = map.info(hex)
	return cache[hex]
