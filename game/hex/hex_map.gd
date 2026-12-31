extends Node3D
## The 3D hex battlefield, built to scale to very large maps.
##
## - Terrain and decorations are drawn with a few MultiMeshes per spatial chunk, so a
##   100x100 map is a few hundred draw calls and the whole map shares six materials-worth
##   of GPU state (per-tile colors live in the instance data).
## - Highlights come from two pooled MultiMeshes that only contain the marked hexes.
## - Picking is pure math (no per-tile collision bodies).
## - There are no per-tile nodes at all.
##
## KEEP IN SYNC: a C# port lives in game/hex_cs/HexMapCs.cs (selected via HexMapFactory and the
## hexwar/use_csharp_map project setting). Any change here must be mirrored there (and in
## hex_map_cs_proxy.gd for API changes); run tools/parity_test/parity_test.tscn to verify.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const Terrain = preload("res://game/hex/terrain.gd")

const MAP_RADIUS := 5
const INVALID := Vector2i(9999, 9999)
const NOISE_X := 1.732421875 # 1774/1024, about sqrt(3): horizontal noise spacing per hex (exact in float and double)

## All distances below are meters (see HexGrid: a hex is 7.5 m flat to flat).
const CHUNK_WORLD_SIZE := 100.0 # meters per chunk edge (chunks are culled independently)
const DECORATION_RANGE := 400.0 # trees/peaks further than this from the camera are not drawn
const MAX_TILE_HEIGHT := 11.0 # top of the picking ray march (above the highest terrain: level 20 = 10.3 m)
const PICK_STEPS := 20
const PICK_EPSILON := 0.04
const MIN_FLOOR := -4.0 # bottom of every tile prism, below the deepest seabed
const FILL_LIFT := 0.13 # highlight fill sits this far above the hex top
const RING_LIFT := 0.22 # highlight ring sits this far above the hex top
const DEFAULT_HEIGHT := 1.3 # fallback for hexes that aren't on the map

## Start hexes per team (point-mirrored). Forced to passable terrain.
const SPAWNS: Array = [
	[Vector2i(-4, 0), Vector2i(-3, -2), Vector2i(-5, 2)],
	[Vector2i(4, 0), Vector2i(3, 2), Vector2i(5, -2)],
]

enum Mark { HOVER, SELECTED, MOVE, ATTACK, JUMP }
const MARK_COLORS := {
	Mark.JUMP: Color(0.8, 0.35, 1.0, 0.55),
	Mark.HOVER: Color(1, 1, 1, 0.3),
	Mark.SELECTED: Color(1, 0.9, 0.2, 0.6),
	Mark.MOVE: Color(1.0, 0.85, 0.1, 1.0), # drawn as a ring, not a filled tile
	Mark.ATTACK: Color(1, 0.2, 0.2, 0.55),
}

var terrain: Dictionary = {} # Vector2i -> Terrain.Type

var _heights: Dictionary = {} # Vector2i -> top of the solid ground (the seabed for water)
var _tops: Dictionary = {} # Vector2i -> top of the hex: water surface for water, else ground
var _levels: Dictionary = {} # Vector2i -> elevation level (see terrain.gd)
var _marks: Dictionary = {}
var _hover: Vector2i = INVALID
var _overlays_dirty := false
var _elevation: Dictionary = {} # Vector2i -> signed level (Terrain.MIN_LEVEL..MAX_LEVEL; below 0 = water depth)
var _info_cache: Dictionary = {} # Vector2i -> info() result
var _model_cache: Dictionary = {} # decor model path -> [{mesh, transform}] (see _model_parts)

var _tile_mesh: CylinderMesh
var _cone_mesh: CylinderMesh
var _tile_material: StandardMaterial3D
var _decoration_material: StandardMaterial3D
var _water_mesh: CylinderMesh
var _water_material: StandardMaterial3D
var _fill_instances: MultiMeshInstance3D
var _ring_instances: MultiMeshInstance3D


## cols > 0 builds a rectangular cols x rows map; otherwise a hexagon of `radius` hexes (0 means
## MAP_RADIUS). `spawns` (any hexes on the map) are forced to open ground and connected to each
## other; with no spawns given, the legacy two-team SPAWNS apply to the default hexagon only.
func generate(seed_value: int, cols: int = 0, rows: int = 0, radius: int = 0, spawns: Array = [], biome_id: String = Biome.DEFAULT) -> void:
	for child in get_children():
		child.queue_free()
	terrain.clear()
	_elevation.clear()
	_info_cache.clear()
	_heights.clear()
	_tops.clear()
	_levels.clear()
	_marks.clear()
	_hover = INVALID

	var elevation := FastNoiseLite.new()
	elevation.seed = seed_value
	elevation.frequency = 0.12 # gentle enough that neighbors differ by a few levels, not a dozen

	var moisture := FastNoiseLite.new()
	moisture.seed = seed_value + 1
	moisture.frequency = 0.09
	var river_noise := FastNoiseLite.new()
	river_noise.seed = seed_value + 2
	river_noise.frequency = 0.05
	var ford_noise := FastNoiseLite.new()
	ford_noise.seed = seed_value + 3
	ford_noise.frequency = 0.25
	var detail := FastNoiseLite.new()
	detail.seed = seed_value + 4
	detail.frequency = 0.2

	var biome := Biome.resolve(biome_id, seed_value)
	var has_mod_tiles := Terrain.has_mod_tiles()

	var hexes: Array[Vector2i] = HexGrid.rectangle(cols, rows) if cols > 0 else HexGrid.within_radius(radius if radius > 0 else MAP_RADIUS)
	# Coastal maps: the sea lies along the north or south edge (the teams start east and west).
	var sea_sign := 1.0 if posmod(seed_value, 2) == 0 else -1.0
	var low := INF
	var high := -INF
	for hex in hexes:
		var z := hex.y * 1.5 * sea_sign
		low = minf(low, z)
		high = maxf(high, z)
	var span := maxf(high - low, 0.001)
	for hex in hexes:
		# Sample noise at the hex's grid position (in hex units, so terrain looks the same at any scale).
		# Built from exact binary fractions so GDScript (double) and C# (float) sample identical points.
		var nx := (hex.x + hex.y * 0.5) * NOISE_X
		var nz := hex.y * 1.5
		var e := elevation.get_noise_2d(nx, nz)
		var coast := 1.0
		if biome == "coastal":
			coast = (nz * sea_sign - low) / span + e * 0.2
		var land := Biome.level(biome, e, coast)
		var m := moisture.get_noise_2d(nx, nz)
		var d := detail.get_noise_2d(nx, nz)
		var rare := (hex.x * 73856093 ^ hex.y * 19349663 ^ seed_value * 83492791) & 1023
		var cut := Biome.river(biome, land, river_noise.get_noise_2d(nx, nz), ford_noise.get_noise_2d(nx, nz))
		if cut < 0:
			_set_hex(hex, cut, Terrain.Type.CREEK if cut == -1 else Terrain.Type.RIVER)
		else:
			var surface := Biome.surface(biome, land, m, d, coast, rare)
			if has_mod_tiles:
				surface = Terrain.placed(biome, land, m, d, coast, hex, seed_value, surface) # a mod's tile may take the hex
			_set_hex(hex, land, surface)

	var starts: Array[Vector2i] = []
	for spawn: Vector2i in spawns:
		starts.append(spawn)
	if starts.is_empty() and cols == 0 and radius == 0: # legacy skirmish hexagon
		for team_spawns: Array in SPAWNS:
			starts.append_array(team_spawns)
	if not starts.is_empty():
		_clear_spawn_areas(starts, seed_value, biome_id)
		_ensure_connected(starts)

	for hex: Vector2i in terrain:
		var level: int = _elevation[hex]
		_heights[hex] = Terrain.ground_height(level)
		_tops[hex] = Terrain.WATER_SURFACE if level < 0 else _heights[hex]
		_levels[hex] = maxi(level, 0) # flyers measure from the water surface

	_build_visuals()
	_mark_dirty()


## The terrain type's data with this hex's own elevation filled in: "elevation" (signed level, below 0 =
## water), "level" (0 or more, what flyers measure), "height" (meters, the seabed for water) and, for
## water, "depth" (meters). Cached: do not modify the result.
func info(hex: Vector2i) -> Dictionary:
	if _info_cache.has(hex):
		return _info_cache[hex]
	var data: Dictionary = Terrain.info(terrain[hex]).duplicate()
	var level: int = _elevation[hex]
	data["elevation"] = level
	data["level"] = maxi(level, 0)
	data["height"] = Terrain.ground_height(level)
	if level < 0:
		data["depth"] = -level * Terrain.LEVEL_M
	_info_cache[hex] = data
	return data


## Sets a hex's elevation level and the bare terrain type that goes with it.
func _set_level(hex: Vector2i, level: int) -> void:
	_set_hex(hex, level, Terrain.type_for_level(level))


## Sets a hex's elevation level and its surface terrain type.
func _set_hex(hex: Vector2i, level: int, type: int) -> void:
	_elevation[hex] = level
	terrain[hex] = type


## Where a ground unit stands: on the land (the seabed in water hexes).
func surface_position(hex: Vector2i) -> Vector3:
	var p := HexGrid.to_world(hex)
	p.y = _heights.get(hex, DEFAULT_HEIGHT)
	return p


## Where a unit with the given hover height stands. Zero (or less) = on the land; otherwise
## `hover_height` above the hex top, i.e. above the water surface over water.
func standing_position(hex: Vector2i, hover_height: float = 0.0) -> Vector3:
	if hover_height <= 0.0:
		return surface_position(hex)
	var p := _top_point(hex)
	p.y += hover_height
	return p


## The visible top of a hex (water surface for water): highlights sit here.
func _top_point(hex: Vector2i) -> Vector3:
	var p := HexGrid.to_world(hex)
	p.y = _tops.get(hex, DEFAULT_HEIGHT)
	return p


func has_hex(hex: Vector2i) -> bool:
	return terrain.has(hex)


func _ready() -> void:
	set_process(_overlays_dirty) # only runs on the frame after a mark changes (see _mark_dirty)


func _process(_delta: float) -> void:
	if _overlays_dirty:
		_rebuild_overlays()
	set_process(_overlays_dirty)


## Asks for the highlights to be rewritten once, next frame.
func _mark_dirty() -> void:
	_overlays_dirty = true
	set_process(true)


# --- Picking and highlights -----------------------------------------------------
## Marches the camera ray down through the tile height band; the first hex whose top
## surface is above the ray wins. A handful of samples, no physics.
func pick(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	if direction.y > -0.001:
		return INVALID
	var t_top := (MAX_TILE_HEIGHT - origin.y) / direction.y
	var t_bottom := -origin.y / direction.y
	for i in PICK_STEPS + 1:
		var t := lerpf(t_top, t_bottom, float(i) / PICK_STEPS)
		if t < 0.0:
			continue
		var point := origin + direction * t
		var hex := HexGrid.from_world(point)
		if _tops.has(hex) and point.y <= _tops[hex] + PICK_EPSILON:
			return hex
	return INVALID


func set_hover(hex: Vector2i) -> void:
	if hex == _hover:
		return
	_hover = hex
	_mark_dirty()


func add_marks(hexes: Array, kind: int) -> void:
	for hex in hexes:
		_marks[hex] = kind
	_mark_dirty()


func clear_marks() -> void:
	_marks.clear()
	_mark_dirty()


func mark_of(hex: Vector2i) -> int:
	return _marks.get(hex, -1)


## Rewrites the two highlight MultiMeshes from the current marks. Runs at most once
## per frame, however many marks changed.
func _rebuild_overlays() -> void:
	_overlays_dirty = false
	if _fill_instances == null:
		return

	var fill_hexes: Array[Vector2i] = []
	var fill_colors: Array[Color] = []
	var ring_hexes: Array[Vector2i] = []
	for hex: Vector2i in _marks:
		var kind: int = _marks[hex]
		if kind == Mark.JUMP:
			ring_hexes.append(hex) # a landing hex is a legal destination like a move hex: ring plus fill, so it never reads as an attack hex by colour alone
		if kind == Mark.MOVE:
			ring_hexes.append(hex)
			if hex == _hover:
				fill_hexes.append(hex)
				fill_colors.append(MARK_COLORS[Mark.HOVER])
		else:
			var color: Color = MARK_COLORS[kind]
			fill_hexes.append(hex)
			fill_colors.append(color.lerp(Color.WHITE, 0.35) if hex == _hover else color)
	if _hover != INVALID and _heights.has(_hover) and not _marks.has(_hover):
		fill_hexes.append(_hover)
		fill_colors.append(MARK_COLORS[Mark.HOVER])

	var fill_mm := _fill_instances.multimesh
	_ensure_capacity(fill_mm, fill_hexes.size())
	for i in fill_hexes.size():
		fill_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, _top_point(fill_hexes[i]) + Vector3(0, FILL_LIFT, 0)))
		fill_mm.set_instance_color(i, fill_colors[i])
	fill_mm.visible_instance_count = fill_hexes.size()

	var ring_mm := _ring_instances.multimesh
	_ensure_capacity(ring_mm, ring_hexes.size())
	for i in ring_hexes.size():
		ring_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, _top_point(ring_hexes[i]) + Vector3(0, RING_LIFT, 0)))
	ring_mm.visible_instance_count = ring_hexes.size()


func _ensure_capacity(multimesh: MultiMesh, needed: int) -> void:
	if multimesh.instance_count < needed:
		multimesh.instance_count = maxi(needed, multimesh.instance_count * 2)


# --- Pathfinding ----------------------------------------------------------------
## Bucket-queue Dijkstra (costs are small integers), linear in the reachable area.
## Returns {"cost": {hex: cost}, "came": {hex: previous}}. Hexes in `blocked`
## (e.g. occupied) can't be entered.
## `profile` is a movement profile from Movement.profile(): {"terrain_cost": [cost per
## Terrain.Type, 0 = impassable], "elevation_cost": extra cost per elevation level changed}.
## An empty profile uses the default terrain costs and ignores elevation.
func find_reachable(start: Vector2i, move_points: int, blocked: Dictionary, profile: Dictionary = {}) -> Dictionary:
	var terrain_costs: Array = profile.get("terrain_cost", Terrain.default_costs())
	var elevation_cost: int = profile.get("elevation_cost", 0)
	var cost: Dictionary = {start: 0}
	var came: Dictionary = {}
	var buckets: Array = []
	for i in move_points + 1:
		buckets.append([])
	buckets[0].append(start)
	for spent in move_points + 1:
		for current: Vector2i in buckets[spent]:
			if cost[current] != spent:
				continue # reached more cheaply via another route
			for n in HexGrid.neighbors(current):
				if not terrain.has(n) or blocked.has(n):
					continue
				var step: int = terrain_costs[terrain[n]]
				if step == 0:
					continue
				if elevation_cost != 0:
					step += elevation_cost * Terrain.climb(_levels[n] - _levels[current])
				var new_cost := spent + step
				if new_cost > move_points:
					continue
				if not cost.has(n) or new_cost < cost[n]:
					cost[n] = new_cost
					came[n] = current
					buckets[new_cost].append(n)
	return {"cost": cost, "came": came}


## Hexes a jumping unit can land on: within `jump_range` of `start` (terrain in between is
## ignored), on the map, not in `blocked`, and terrain the movement profile can enter.
func find_jump_targets(start: Vector2i, jump_range: int, blocked: Dictionary, profile: Dictionary = {}) -> Array:
	var terrain_costs: Array = profile.get("terrain_cost", Terrain.default_costs())
	var out: Array = []
	for hex in HexGrid.range_around(start, jump_range):
		if terrain.has(hex) and not blocked.has(hex) and terrain_costs[terrain[hex]] > 0:
			out.append(hex)
	return out


static func build_path(came: Dictionary, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var current := goal
	while current != start:
		path.push_front(current)
		if not came.has(current):
			return []
		current = came[current]
	return path


# --- Generation helpers -----------------------------------------------------------
func _clear_spawn_areas(starts: Array[Vector2i], seed_value: int, biome_id: String) -> void:
	for spawn in starts:
		if not terrain.has(spawn):
			continue
		_set_hex(spawn, maxi(_elevation[spawn], 0), Biome.open_ground(Biome.resolve(biome_id, seed_value))) # start hexes are open dry land
		for n in HexGrid.neighbors(spawn):
			if terrain.has(n) and not Terrain.is_passable(terrain[n]):
				if _elevation[n] < 0:
					_set_level(n, -1) # wadeable
				else:
					_set_hex(n, _elevation[n], Biome.open_ground(Biome.resolve(biome_id, seed_value))) # crevasse next to the start


## If deep water cuts the start areas apart, turn it all into shallows.
func _ensure_connected(starts: Array[Vector2i]) -> void:
	var seen: Dictionary = {starts[0]: true}
	var stack: Array[Vector2i] = [starts[0]]
	while not stack.is_empty():
		var current: Vector2i = stack.pop_back()
		for n in HexGrid.neighbors(current):
			if terrain.has(n) and not seen.has(n) and Terrain.is_passable(terrain[n]):
				seen[n] = true
				stack.append(n)
	for spawn in starts:
		if terrain.has(spawn) and not seen.has(spawn):
			for hex in terrain:
				if terrain[hex] == Terrain.Type.DEEP_WATER:
					_set_level(hex, -1)
				elif terrain[hex] == Terrain.Type.CREVASSE:
					terrain[hex] = Terrain.Type.ICE
				elif Terrain.like_of(terrain[hex]) >= 0 and not Terrain.is_passable(terrain[hex]):
					terrain[hex] = Terrain.Type.PLAINS if _elevation[hex] >= 0 else Terrain.Type.SHALLOWS # a mod's impassable tile
			return


# --- Rendering ------------------------------------------------------------------------
func _build_visuals() -> void:
	_create_shared_resources()

	# Group hexes into world-space chunks so each chunk is culled on its own.
	var chunks: Dictionary = {}
	for hex: Vector2i in terrain:
		var p := HexGrid.to_world(hex)
		var key := Vector2i(floori(p.x / CHUNK_WORLD_SIZE), floori(p.z / CHUNK_WORLD_SIZE))
		if not chunks.has(key):
			chunks[key] = []
		chunks[key].append(hex)
	for key: Vector2i in chunks:
		_build_chunk(key, chunks[key])

	_fill_instances = _make_overlay_instances(_make_fill_mesh(), _make_overlay_material(true), true)
	_ring_instances = _make_overlay_instances(
		_make_ring_mesh(HexGrid.SIZE * 0.8, HexGrid.SIZE * 0.68), _make_overlay_material(false), false
	)


func _create_shared_resources() -> void:
	# Unit-sized meshes; each instance scales them to its own height / radius.
	_tile_mesh = CylinderMesh.new()
	_tile_mesh.top_radius = HexGrid.SIZE * 0.96
	_tile_mesh.bottom_radius = HexGrid.SIZE * 0.96
	_tile_mesh.height = 1.0
	_tile_mesh.radial_segments = 6
	_tile_mesh.rings = 1
	_tile_mesh.cap_bottom = false # never visible

	_cone_mesh = CylinderMesh.new()
	_cone_mesh.top_radius = 0.0
	_cone_mesh.bottom_radius = 1.0
	_cone_mesh.height = 1.0
	_cone_mesh.radial_segments = 6
	_cone_mesh.rings = 1
	_cone_mesh.cap_bottom = false

	_tile_material = _make_vertex_color_material(0.9)
	_decoration_material = _make_vertex_color_material(0.85)

	# A thin hex plate per water hex, drawn translucent at the water surface.
	_water_mesh = CylinderMesh.new()
	_water_mesh.top_radius = HexGrid.SIZE
	_water_mesh.bottom_radius = HexGrid.SIZE
	_water_mesh.height = 0.09
	_water_mesh.radial_segments = 6
	_water_mesh.rings = 1
	_water_mesh.cap_bottom = false
	_water_material = _make_vertex_color_material(0.12)
	_water_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_material.metallic_specular = 0.8


func _build_chunk(key: Vector2i, hexes: Array) -> void:
	# Instances are positioned relative to the chunk center so the chunk's own
	# origin (used for visibility ranges) sits in the middle of its tiles.
	var origin := Vector3((key.x + 0.5) * CHUNK_WORLD_SIZE, 0.0, (key.y + 0.5) * CHUNK_WORLD_SIZE)
	var chunk := Node3D.new()
	chunk.position = origin
	add_child(chunk)

	var tiles := MultiMesh.new()
	tiles.transform_format = MultiMesh.TRANSFORM_3D
	tiles.use_colors = true
	tiles.mesh = _tile_mesh
	tiles.instance_count = hexes.size()

	var cone_transforms: Array[Transform3D] = []
	var cone_colors: Array[Color] = []
	var model_parts: Dictionary = {} # mesh instance id -> {mesh, transforms}
	var water_transforms: Array[Transform3D] = []
	var water_colors: Array[Color] = []
	var rng := RandomNumberGenerator.new()

	for i in hexes.size():
		var hex: Vector2i = hexes[i]
		var type: int = terrain[hex]
		var height: float = _heights[hex]
		var local := HexGrid.to_world(hex) - origin
		rng.seed = hash(hex)
		var data := Terrain.info(type)
		var level: int = _elevation[hex]
		# Shade by elevation: higher ground lighter, deeper seabed darker.
		var shade := level * (0.012 if level > 0 else 0.03)
		var color: Color = (data["color"] as Color).lightened(rng.randf_range(-0.04, 0.06) + shade)
		# Every prism runs from MIN_FLOOR up to the ground (seabed for water).
		var tile_height := height - MIN_FLOOR
		tiles.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1.0, tile_height, 1.0)), local + Vector3(0, MIN_FLOOR + tile_height * 0.5, 0)))
		tiles.set_instance_color(i, color)
		if data["water"]:
			water_transforms.append(Transform3D(Basis.IDENTITY, local + Vector3(0, _tops[hex], 0)))
			water_colors.append((data["water_color"] as Color).darkened(0.06 * (-level - 1)))
		_collect_decoration(type, local, height, rng, cone_transforms, cone_colors, model_parts)

	_add_multimesh(chunk, tiles, _tile_material, 0.0)

	for part: Dictionary in model_parts.values():
		var part_transforms: Array[Transform3D] = part["transforms"]
		var props := MultiMesh.new()
		props.transform_format = MultiMesh.TRANSFORM_3D
		props.mesh = part["mesh"]
		props.instance_count = part_transforms.size()
		for m in part_transforms.size():
			props.set_instance_transform(m, part_transforms[m])
		_add_multimesh(chunk, props, null, DECORATION_RANGE)

	if not water_transforms.is_empty():
		var water := MultiMesh.new()
		water.transform_format = MultiMesh.TRANSFORM_3D
		water.use_colors = true
		water.mesh = _water_mesh
		water.instance_count = water_transforms.size()
		for k in water_transforms.size():
			water.set_instance_transform(k, water_transforms[k])
			water.set_instance_color(k, water_colors[k])
		var water_instance := _add_multimesh(chunk, water, _water_material, 0.0)
		water_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if not cone_transforms.is_empty():
		var cones := MultiMesh.new()
		cones.transform_format = MultiMesh.TRANSFORM_3D
		cones.use_colors = true
		cones.mesh = _cone_mesh
		cones.instance_count = cone_transforms.size()
		for j in cone_transforms.size():
			cones.set_instance_transform(j, cone_transforms[j])
			cones.set_instance_color(j, cone_colors[j])
		_add_multimesh(chunk, cones, _decoration_material, DECORATION_RANGE)


## Adds the decorations of `type` (res://data/terrain.json, or a mod's tile) standing on the hex at `local`: cones go
## into the chunk's shared cone arrays and every mesh of a model decoration into its own per-mesh array, so the whole
## chunk still draws as a handful of MultiMeshes. Lengths in the data are fractions of the hex size.
func _collect_decoration(type: int, local: Vector3, height: float, rng: RandomNumberGenerator, transforms: Array[Transform3D], colors: Array[Color], model_parts: Dictionary) -> void:
	var s := HexGrid.SIZE
	for decor: Dictionary in Terrain.visual(type):
		for i in int(decor["count"]):
			var spread: Vector2 = decor["spread"]
			var offset := Vector3.ZERO
			if spread != Vector2.ZERO:
				offset = Vector3(rng.randf_range(-spread.x, spread.x), 0.0, rng.randf_range(-spread.y, spread.y)) * s
			var base_y := height + float(decor["lift"]) * s
			if decor["kind"] == "cone":
				var cone_height: Vector2 = decor["height"]
				var h := cone_height.x if cone_height.x == cone_height.y else rng.randf_range(cone_height.x, cone_height.y)
				_add_cone(transforms, colors, local + offset, base_y, float(decor["radius"]) * s, h * s, decor["color"])
			else:
				var yaw: float = rng.randf_range(0.0, TAU) if decor["random_yaw"] else float(decor["yaw"])
				var placement := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3.ONE * float(decor["scale"])), Vector3(local.x + offset.x, base_y, local.z + offset.z))
				for part: Dictionary in _model_parts(str(decor["model"])):
					var mesh: Mesh = part["mesh"]
					var key := mesh.get_instance_id()
					if not model_parts.has(key):
						model_parts[key] = {"mesh": mesh, "transforms": [] as Array[Transform3D]}
					(model_parts[key]["transforms"] as Array[Transform3D]).append(placement * (part["transform"] as Transform3D))


## The meshes of a decoration model with their transform inside the model: [{mesh, transform}]. Loaded once per map;
## empty (with a warning) when the model can't be loaded, so a bad mod tile just has no props.
func _model_parts(path: String) -> Array:
	if _model_cache.has(path):
		return _model_cache[path]
	var parts: Array = []
	var scene := ResourceLoader.load(path) as PackedScene if ResourceLoader.exists(path) else null
	if scene == null:
		push_warning("HexMap: terrain decor model '%s' could not be loaded" % path)
	else:
		var root := scene.instantiate()
		_gather_meshes(root, Transform3D.IDENTITY, parts)
		root.free()
	_model_cache[path] = parts
	return parts


func _gather_meshes(node: Node, xform: Transform3D, parts: Array) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		parts.append({"mesh": (node as MeshInstance3D).mesh, "transform": xform})
	for child in node.get_children():
		if child is Node3D:
			_gather_meshes(child, xform * (child as Node3D).transform, parts)


func _add_cone(transforms: Array[Transform3D], colors: Array[Color], local: Vector3, base_y: float, radius: float, cone_height: float, color: Color) -> void:
	transforms.append(Transform3D(
		Basis.from_scale(Vector3(radius, cone_height, radius)),
		Vector3(local.x, base_y + cone_height * 0.5, local.z)
	))
	colors.append(color)


func _add_multimesh(parent: Node3D, multimesh: MultiMesh, material: Material, range_end: float) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.material_override = material
	if range_end > 0.0:
		instance.visibility_range_end = range_end
	parent.add_child(instance)
	return instance


func _make_vertex_color_material(roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = roughness
	return material


func _make_overlay_material(per_instance_color: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if per_instance_color:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.render_priority = 1 # draw after the translucent water
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
	else:
		material.albedo_color = MARK_COLORS[Mark.MOVE]
	return material


func _make_overlay_instances(mesh: Mesh, material: Material, per_instance_color: bool) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = per_instance_color
	multimesh.mesh = mesh
	multimesh.instance_count = 256
	multimesh.visible_instance_count = 0
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.material_override = material
	add_child(instance)
	return instance


func _make_fill_mesh() -> CylinderMesh:
	var disc := CylinderMesh.new()
	disc.top_radius = HexGrid.SIZE * 0.9
	disc.bottom_radius = HexGrid.SIZE * 0.9
	disc.height = FILL_LIFT * 0.5
	disc.radial_segments = 6
	disc.rings = 1
	return disc


## A flat hexagonal ring (pointy-top, matching the tile prisms) in the XZ plane.
func _make_ring_mesh(outer: float, inner: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 6:
		var a0 := deg_to_rad(60.0 * k)
		var a1 := deg_to_rad(60.0 * (k + 1))
		var dir0 := Vector3(sin(a0), 0.0, cos(a0))
		var dir1 := Vector3(sin(a1), 0.0, cos(a1))
		for vertex: Vector3 in [dir0 * outer, dir1 * outer, dir1 * inner, dir0 * outer, dir1 * inner, dir0 * inner]:
			surface.add_vertex(vertex)
	return surface.commit()
