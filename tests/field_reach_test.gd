extends GdUnitTestSuite
## FieldReach, the shading of where a move can get to: open ground, buildings, foliage, steep ground, enemies,
## friends, straight lines and jumps.

var map: FieldMap
var reach: FieldReach
var start := Vector2(40.0, 100.0)
var none: Array = []


func before_test() -> void:
	map = auto_free(FieldMap.new())
	add_child(map)
	map.generate("flat", 1)


func _check(ok: bool, what: String) -> void:
	assert_bool(ok).override_failure_message(what).is_true()


func _ids() -> Dictionary:
	var ids := {"house": "", "wood": "", "hill": ""}
	for id: String in FieldPieces.ids():
		var data := FieldPieces.piece(id)
		if ids["house"] == "" and data["kind"] != "hill" and int(data["grade"]) == 0 and data["footprint"] == "box":
			ids["house"] = id
		if id == "wood":
			ids["wood"] = id
		if ids["hill"] == "" and data["kind"] == "hill":
			ids["hill"] = id
	return ids


func test_open_ground_gives_the_full_allowance() -> void:
	var started := Time.get_ticks_msec()
	reach = FieldReach.new(map)
	var build_ms := Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	reach.compute(start, PackedFloat32Array([60.0, 0.0, 0.0]), 40.0, false, none, none)
	var compute_ms := Time.get_ticks_msec() - started
	_check(reach.band_at(start + Vector2(55.0, 0.0)) == 1, "55 m away on open ground is in reach")
	_check(reach.band_at(start + Vector2(0.0, 55.0)) == 1, "55 m away the other way is in reach")
	_check(reach.band_at(start + Vector2(40.0, 40.0)) == 1, "a diagonal 56 m away is in reach")
	_check(reach.band_at(start + Vector2(66.0, 0.0)) == 0, "66 m away is out of reach")
	_check(reach.band_at(start + Vector2(48.0, 48.0)) == 0, "a diagonal 68 m away is out of reach")
	_check(build_ms < 4000 and compute_ms < 1500, "it is quick enough (build %d ms, compute %d ms)" % [build_ms, compute_ms])


func test_the_outline_is_one_smooth_mesh() -> void:
	reach = FieldReach.new(map)
	reach.compute(start, PackedFloat32Array([60.0, 0.0, 0.0]), 40.0, false, none, none)
	var mesh := reach.build_mesh()
	_check(mesh.get_surface_count() == 1, "the shading is one mesh")
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var farthest := 0.0
	for v: Vector3 in verts:
		farthest = maxf(farthest, Vector2(v.x, v.z).distance_to(start))
	_check(farthest <= 61.0 and farthest >= 58.5, "the smoothed outline lies at the allowance, 60 m out (%.1f m)" % farthest)
	var worst_off := 0.0
	for i in verts.size():
		if colors[i].a > 0.5 and Vector2(verts[i].x, verts[i].z).distance_to(start) > 58.0:
			worst_off = maxf(worst_off, absf(Vector2(verts[i].x, verts[i].z).distance_to(start) - 60.0))
	_check(worst_off < 2.6, "the outer edge follows the circle closely (off by %.2f m)" % worst_off)


func test_buildings_block_and_deflect() -> void:
	var ids := _ids()
	_check(ids["house"] != "" and ids["wood"] != "" and ids["hill"] != "", "the catalogue has a building, a wood and a hill (%s)" % str(ids))
	var house_at := Vector2(70.0, 100.0)
	var house_size: Vector2 = FieldPieces.piece(ids["house"])["size"]
	map.add_piece(ids["house"], house_at, 0.0)
	reach = FieldReach.new(map)
	var allowance := PackedFloat32Array([90.0, 0.0, 0.0])
	reach.compute(start, allowance, 40.0, false, none, none)
	_check(reach.band_at(house_at) == 0, "the inside of a building is out of reach")
	var behind := house_at + Vector2(house_size.x * 0.5 + 6.0, 0.0)
	_check(reach.band_at(behind) == 1, "the ground behind a building is reached by going round it")
	reach.compute(start, allowance, 40.0, false, none, none, FieldReach.Kind.LINE)
	_check(reach.band_at(behind) == 0, "a straight line can't pass through the building")
	_check(reach.band_at(start + Vector2(0.0, 60.0)) == 1, "a straight line along open ground still works")
	reach.compute(start, allowance, 40.0, false, none, none, FieldReach.Kind.JUMP)
	_check(reach.band_at(behind) == 0, "a jump is a straight line too: the building is in the way")


func test_foliage_shortens_the_reach() -> void:
	var ids := _ids()
	var wood_at := Vector2(110.0, 100.0)
	map.add_piece("scrub", wood_at, 0.0)
	reach = FieldReach.new(map)
	reach.compute(start, PackedFloat32Array([100.0, 50.0, 0.0]), 40.0, false, none, none)
	_check(reach.band_at(Vector2(40.0, 170.0)) == 1, "70 m over open ground is in reach")
	_check(reach.band_at(wood_at) == 0, "the middle of the scrub, 70 m away, is out of reach on a 50 m rough allowance")
	_check(reach.band_at(wood_at - Vector2(15.0, 0.0)) == 0, "so is its near side, 55 m away")
	reach.compute(start, PackedFloat32Array([100.0, 65.0, 0.0]), 40.0, false, none, none)
	_check(reach.band_at(wood_at - Vector2(15.0, 0.0)) == 2, "with a 65 m rough allowance the near side is reached, as rough going")
	_check(reach.band_at(wood_at - Vector2(40.0, 0.0)) == 1, "ground before the scrub is still clear going")
	_check(reach.band_at(wood_at + Vector2(0.0, 40.0)) == 1, "open ground beside it keeps the full allowance")
	map.remove_piece(map.pieces.size() - 1)
	map.add_piece(ids["wood"], wood_at, 0.0)
	reach = FieldReach.new(map)
	reach.compute(start, PackedFloat32Array([100.0, 100.0, 0.0]), 40.0, false, none, none)
	_check(reach.band_at(wood_at) == 0, "difficult going can't be entered when its allowance is zero")
	reach.compute(start, PackedFloat32Array([100.0, 100.0, 80.0]), 40.0, false, none, none)
	_check(reach.band_at(wood_at - Vector2(20.0, 0.0)) == 3, "with a difficult allowance the wood is reached, as band 3")


func test_steep_ground_limits_the_reach() -> void:
	var ids := _ids()
	map.add_piece(ids["hill"], Vector2(100.0, 200.0), 0.0)
	reach = FieldReach.new(map)
	var steep_cells := 0
	for k in reach.cols * reach.rows:
		if reach._slope[k] > 5.0:
			steep_cells += 1
	_check(steep_cells > 0, "a small hill has ground steeper than 5 degrees (%d cells)" % steep_cells)
	var allowance := PackedFloat32Array([150.0, 0.0, 0.0])
	reach.compute(Vector2(100.0, 130.0), allowance, 5.0, false, none, none)
	var bad := 0
	var reached_low := 0
	for k in reach.cols * reach.rows:
		if reach.band[k] != 0:
			reached_low += 1
			if reach._slope[k] > 5.0:
				bad += 1
		reach.band[k] = 0
	_check(steep_cells == 0 or bad == 0, "no reachable cell is steeper than the limit (%d steep cells)" % steep_cells)
	reach.compute(Vector2(100.0, 130.0), allowance, 89.0, false, none, none)
	var reached_high := 0
	for k in reach.cols * reach.rows:
		if reach.band[k] != 0:
			reached_high += 1
	_check(reached_high >= reached_low, "a unit that can climb anything reaches at least as far (%d vs %d cells)" % [reached_high, reached_low])


func test_elements_in_the_way() -> void:
	reach = FieldReach.new(map)
	var enemy: Array = [Vector3(70.0, 100.0, 4.8)]
	var stop_at: Array = [Vector3(100.0, 100.0, 4.0)]
	var allowance := PackedFloat32Array([90.0, 0.0, 0.0])
	reach.compute(start, allowance, 40.0, false, enemy, none)
	_check(reach.band_at(Vector2(70.0, 100.0)) == 0, "an enemy's own ground is out of reach")
	_check(reach.band_at(Vector2(100.0, 100.0)) == 1, "the ground behind an enemy is reached by going round")
	reach.compute(start, allowance, 40.0, false, enemy, none, FieldReach.Kind.LINE)
	_check(reach.band_at(Vector2(100.0, 100.0)) == 0, "a straight line can't pass through an enemy")
	reach.compute(start, allowance, 40.0, false, none, stop_at)
	_check(reach.band_at(Vector2(100.0, 100.0)) == 0 and reach.band_at(Vector2(120.0, 100.0)) == 1, "a friend can be passed but not stood on")


## One full shading pass per kind of move, as a click would trigger it (compute + mesh): printed so the cost can be
## compared between changes, and bounded so a slip back to something far slower is caught.
func test_a_shading_pass_is_quick_enough_to_run_on_a_click() -> void:
	reach = FieldReach.new(map)
	var walk := PackedFloat32Array([60.0, 45.0, 30.0])
	var line := PackedFloat32Array([60.0, 0.0, 0.0])
	var report := PackedStringArray()
	var worst := 0
	for entry: Array in [["walk", walk, FieldReach.Kind.WALK], ["line", line, FieldReach.Kind.LINE], ["jump", line, FieldReach.Kind.JUMP]]:
		var compute_start := Time.get_ticks_usec()
		reach.compute(start, entry[1], 40.0, false, none, none, entry[2])
		var compute_ms := (Time.get_ticks_usec() - compute_start) / 1000.0
		var mesh_start := Time.get_ticks_usec()
		reach.build_mesh()
		var mesh_ms := (Time.get_ticks_usec() - mesh_start) / 1000.0
		worst = maxi(worst, int(compute_ms + mesh_ms))
		report.append("%s compute %.1f ms, mesh %.1f ms" % [entry[0], compute_ms, mesh_ms])
	print("REACH TIMINGS: ", "; ".join(report))
	_check(worst < 400, "a shading pass stays under 400 ms (%s)" % "; ".join(report))


## The look-ups a hover, a click or a line-of-sight check makes against a full table (the most pieces it allows).
## Printed so a change can be compared, and bounded so an accidental quadratic scan is caught.
func test_piece_look_ups_stay_cheap_on_a_full_table() -> void:
	var layout := map.layout()
	var list: Array = []
	for k in FieldMap.MAX_PIECES:
		list.append({"id": "scrub", "x": 10.0 + float(k % 40) * 12.0, "z": 10.0 + float(k / 40) * 12.0, "yaw": 0.0})
	layout["pieces"] = list
	map.load_layout(layout) # one rebuild of the props instead of one per piece
	_check(map.pieces.size() == FieldMap.MAX_PIECES, "the table holds %d pieces (%d)" % [FieldMap.MAX_PIECES, map.pieces.size()])
	var runs := 500
	var at_start := Time.get_ticks_usec()
	for k in runs:
		map.piece_at(Vector2(20.0 + float(k % 50) * 9.0, 30.0 + float(k % 7) * 40.0))
	var at_ms := (Time.get_ticks_usec() - at_start) / 1000.0
	var near_start := Time.get_ticks_usec()
	for k in runs:
		var a := Vector2(10.0 + float(k % 50) * 9.0, 20.0)
		map.pieces_near(a, a + Vector2(80.0, 60.0), 4.0)
	var near_ms := (Time.get_ticks_usec() - near_start) / 1000.0
	print("PIECE LOOK-UPS: piece_at %.3f ms each, pieces_near %.3f ms each (%d pieces)" % [at_ms / runs, near_ms / runs, map.pieces.size()])
	_check(at_ms / runs < 2.0 and near_ms / runs < 2.0, "a look-up stays under 2 ms (piece_at %.3f, pieces_near %.3f)" % [at_ms / runs, near_ms / runs])


func test_jumps_are_measured_flat() -> void:
	reach = FieldReach.new(map)
	reach.compute(start, PackedFloat32Array([30.0, 0.0, 0.0]), 40.0, false, none, none, FieldReach.Kind.JUMP)
	_check(reach.band_at(Vector2(60.0, 100.0)) == 1 and reach.band_at(Vector2(80.0, 100.0)) == 0, "a jump reaches its allowance and no further")
