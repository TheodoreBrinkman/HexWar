extends GdUnitTestSuite
## The height-map battlefield (game/field): presets, hill pieces, line of sight through ground, foliage and
## structures, path drawing, layout round trip, the network rules and rendering counts.

var map: FieldMap


func before_test() -> void:
	Mods.set_active([])
	map = auto_free(FieldMap.new())
	add_child(map)


func after_test() -> void:
	Mods.use_local()


func _check(label: String, ok: bool, detail: String = "") -> void:
	assert_bool(ok).override_failure_message("%s%s" % [label, "" if detail == "" else " -> " + detail]).is_true()


func _hash(m: FieldMap) -> int:
	return hash(m.field.heights)


func _eye(x: float, z: float, height: float = 3.0) -> Vector3:
	return map.standing_position(Vector2(x, z)) + Vector3.UP * height


func test_presets() -> void:
	map.generate("flat", 1)
	var flat_max := 0.0
	for h in map.field.heights:
		flat_max = maxf(flat_max, h)
	_check("flat table is level", flat_max == 0.0, "max %f" % flat_max)
	_check("table is 72 x 48 inches", is_equal_approx(map.field.width_m, 540.0) and is_equal_approx(map.field.depth_m, 360.0), "%f x %f" % [map.field.width_m, map.field.depth_m])
	_check("chunk meshes cover the table", map.get_child_count() == 9 * 6 + 1, "%d children" % map.get_child_count())
	for preset: String in HeightField.PRESETS:
		map.generate(preset, 7)
		var lo := INF
		var hi := -INF
		for h in map.field.heights:
			lo = minf(lo, h)
			hi = maxf(hi, h)
		var first := _hash(map)
		map.generate(preset, 7)
		_check("preset %s is deterministic" % preset, first == _hash(map))
		_check("preset %s lowest point is 0 (high %.1f)" % [preset, hi], is_zero_approx(lo))
		if preset != "flat":
			_check("preset %s has relief" % preset, hi > 2.0, "high %.1f" % hi)
	await await_idle_frame()


func test_pieces_and_line_of_sight() -> void:
	map.generate("flat", 1)
	var a := _eye(50.0, 180.0)
	var b := _eye(450.0, 180.0, 1.5)
	var clear := FieldLOS.check(map, a, b)
	_check("open ground: clear line", clear["los"] and clear["foliage_inches"] == 0 and not clear["partial_cover"], str(clear))

	# A hill is solid ground.
	var hill := map.add_piece("hill_large", Vector2(250.0, 180.0))
	_check("hill raised the ground at its centre to 18 m", absf(map.ground_height(250.0, 180.0) - 18.0) < 0.1, str(map.ground_height(250.0, 180.0)))
	_check("hill falls to level ground at its rim", map.ground_height(180.0, 180.0) < 0.05, str(map.ground_height(180.0, 180.0)))
	_check("hill blocks the line", not FieldLOS.check(map, a, b)["los"])
	var top := FieldLOS.check(map, _eye(250.0, 180.0), b)
	_check("from the hilltop the line is clear", top["los"], str(top))
	var hill_normal := map.field.normal_at(220.0, 180.0)
	_check("the hill slope tilts the surface normal", hill_normal.y < 0.99 and hill_normal.x < 0.0, str(hill_normal))
	map.remove_piece(hill)
	_check("removing the hill levels the ground", map.ground_height(250.0, 180.0) == 0.0)
	_check("line is clear again", FieldLOS.check(map, a, b)["los"])

	# Foliage: 1 inch of range per inch, 6 inches blocks.
	var grove := map.add_piece("grove", Vector2(250.0, 180.0))
	var through := FieldLOS.check(map, a, b)
	_check("grove: see-through with foliage cover", through["los"] and through["foliage_inches"] >= 4 and through["foliage_inches"] <= 5 and through["cover"] >= 4, str(through))
	map.remove_piece(grove)
	map.add_piece("wood", Vector2(250.0, 180.0))
	var blocked := FieldLOS.check(map, a, b)
	_check("wood: 6+ inches of foliage blocks the line", not blocked["los"] and blocked["foliage_inches"] >= 6, str(blocked))
	var over := FieldLOS.check(map, _eye(50.0, 180.0, 25.0), _eye(450.0, 180.0, 25.0))
	_check("the line above the treetops is clear", over["los"] and over["foliage_inches"] == 0, str(over))
	var around := FieldLOS.check(map, _eye(50.0, 100.0), _eye(450.0, 100.0, 1.5))
	_check("the line beside the wood is clear", around["los"] and around["foliage_inches"] == 0, str(around))
	map.remove_piece(0)

	# Structures.
	map.add_piece("house", Vector2(250.0, 180.0))
	var house := FieldLOS.check(map, a, b)
	_check("a house blocks the line", not house["los"] and house["blocked_by"] == "House", str(house))
	_check("a line over the roof is clear", FieldLOS.check(map, _eye(50.0, 180.0, 14.0), _eye(450.0, 180.0, 14.0))["los"])
	map.remove_piece(0)
	map.add_piece("wall", Vector2(250.0, 180.0))
	var wall := FieldLOS.check(map, a, b)
	_check("a ruined wall is see-through with partial cover", wall["los"] and wall["partial_cover"] and wall["cover"] >= LineOfSight.PARTIAL_COVER_RANGE, str(wall))
	map.remove_piece(0)
	_check("the table is empty again", map.pieces.is_empty())

	# A rotated building: yaw turns the footprint.
	map.add_piece("warehouse", Vector2(250.0, 180.0), PI * 0.5)
	_check("a turned warehouse covers its rotated footprint", map.piece_contains(0, Vector2(250.0, 195.0)) and not map.piece_contains(0, Vector2(265.0, 180.0)))
	map.remove_piece(0)
	await await_idle_frame()


func test_path_drawing() -> void:
	map.generate("flat", 1)
	var path := FieldPath.new(map)
	_check("first point", path.add_point(Vector2(50.0, 180.0)) == "")
	_check("second point", path.add_point(Vector2(250.0, 180.0)) == "")
	_check("third point", path.add_point(Vector2(250.0, 300.0)) == "")
	var m := path.measure()
	_check("flat path length is the sum of the segments", absf(float(m["length_m"]) - 320.0) < 0.5, str(m))
	_check("length in inches", int(m["length_inches"]) == int(ceil(320.0 / 7.5)), str(m))
	var cut := path.truncate(10.0)
	_check("10 inches of movement ends 75 m along", not cut["complete"] and (cut["end"] as Vector3).distance_to(Vector3(125.0, 0.0, 180.0)) < 0.5, str(cut["end"]))
	_check("a long allowance completes the path", path.truncate(100.0)["complete"])
	path.undo()
	_check("undo removes the last point", path.points.size() == 2)
	_check("off the table is refused", path.add_point(Vector2(-5.0, 10.0)) == "off the table")

	map.add_piece("hill_large", Vector2(250.0, 180.0))
	var over_hill := FieldPath.new(map)
	over_hill.add_point(Vector2(100.0, 180.0))
	over_hill.add_point(Vector2(400.0, 180.0))
	var hm := over_hill.measure()
	_check("a path over a hill is longer than the flat distance", float(hm["length_m"]) > 300.5, str(hm))
	_check("the hill slope is measured", float(hm["steepest_deg"]) > 5.0 and float(hm["steepest_deg"]) < 40.0, str(hm))
	map.remove_piece(0)

	map.add_piece("house", Vector2(250.0, 180.0))
	var blocked := FieldPath.new(map)
	blocked.add_point(Vector2(100.0, 180.0))
	_check("a segment through a house is refused", blocked.add_point(Vector2(400.0, 180.0)).begins_with("blocked by House"))
	_check("going around it is fine", blocked.add_point(Vector2(250.0, 120.0)) == "" and blocked.add_point(Vector2(400.0, 180.0)) == "")
	_check("a point inside the house is refused", FieldPath.new(map).add_point(Vector2(250.0, 180.0)).begins_with("blocked by"))
	map.remove_piece(0)

	map.add_piece("wood", Vector2(250.0, 180.0))
	var wood := FieldPath.new(map)
	wood.add_point(Vector2(100.0, 180.0))
	wood.add_point(Vector2(400.0, 180.0))
	_check("a path through a wood is difficult going", int(wood.measure()["max_grade"]) == 3)

	# A cliff made of a tall narrow hill is too steep to cross.
	map.generate("flat", 1)
	map.add_piece("mesa", Vector2(250.0, 180.0))
	var steep := FieldPath.new(map, 8.0)
	steep.add_point(Vector2(150.0, 180.0))
	_check("a slope over the limit is refused", steep.add_point(Vector2(220.0, 180.0)).begins_with("too steep"))
	await await_idle_frame()


func test_the_layout_goes_through_the_match_rules() -> void:
	map.generate("rolling", 5)
	map.add_piece("hill_large", Vector2(250.0, 180.0))
	map.add_piece("wood", Vector2(100.0, 100.0), 1.0)
	var layout := map.layout()
	_check("sanitize keeps a good layout", FieldLayout.sanitize(layout) == layout)
	_check("sanitize refuses a non-dictionary", FieldLayout.sanitize("nope").is_empty() and FieldLayout.sanitize(null).is_empty())
	var rough := {"preset": "flat", "seed": -4, "width": 1e9, "depth": 3.0, "cell": 0.0, "pieces": [
		{"id": "wood", "x": 1e9, "z": -5.0, "yaw": 9.0}, {"id": "bad id!", "x": 1.0, "z": 1.0}, 7, {"id": "house", "x": NAN, "z": 1.0}]}
	var cleaned := FieldLayout.sanitize(rough)
	_check("sanitize clamps numbers and drops junk", cleaned["seed"] == 0 and cleaned["width"] == FieldLayout.MAX_SIZE and cleaned["depth"] == FieldLayout.MIN_SIZE and cleaned["cell"] == FieldLayout.MIN_CELL and (cleaned["pieces"] as Array).size() == 1 and float(cleaned["pieces"][0]["x"]) == FieldLayout.MAX_SIZE, str(cleaned))
	var many: Array = []
	for i in 500:
		many.append({"id": "house", "x": 1.0, "z": 1.0, "yaw": 0.0})
	_check("sanitize caps the piece count", (FieldLayout.sanitize({"pieces": many})["pieces"] as Array).size() == FieldLayout.MAX_PIECES)

	var match_game := HexWarMatch.new()
	match_game.add_player(1)
	match_game.add_player(2)
	match_game.seats[1]["ready"] = true
	match_game.step(1, {2: HexWarMatch.encode(1, "field", [layout])})
	_check("only the leader sets the table", (match_game.rules["field"] as Dictionary).is_empty())
	match_game.seats[0]["ready"] = true
	match_game.step(2, {1: HexWarMatch.encode(1, "field", [layout])})
	_check("the leader sets the table", match_game.rules["field"] == layout)
	_check("changing the table un-readies everyone", not bool(match_game.seats[0]["ready"]) and not bool(match_game.seats[1]["ready"]))
	match_game.step(3, {1: HexWarMatch.encode(2, "rules", ["rectangle", 12, 3, 8, "temperate", "||", []])})
	_check("the rules command keeps the table", match_game.rules["field"] == layout)
	match_game.step(4, {1: HexWarMatch.encode(3, "field", [{"preset": ""}])})
	_check("an unusable layout is ignored", match_game.rules["field"] == layout)
	match_game.step(5, {1: HexWarMatch.encode(4, "field", [{}])})
	_check("an empty layout goes back to the hex map", (match_game.rules["field"] as Dictionary).is_empty())


func test_layout_and_rendering() -> void:
	map.generate("rolling", 99)
	map.add_piece("hill_small", Vector2(100.0, 100.0))
	map.add_piece("crater", Vector2(300.0, 250.0))
	map.add_piece("wood", Vector2(400.0, 100.0))
	map.add_piece("house", Vector2(200.0, 300.0), 0.7)
	map.add_piece("tower", Vector2(120.0, 220.0))
	await await_idle_frame()
	var props := map.get_node("Props")
	_check("props are a few MultiMeshes", props.get_child_count() >= 3 and props.get_child_count() <= 6, "%d" % props.get_child_count())
	var trees := 0
	for child in props.get_children():
		trees += (child as MultiMeshInstance3D).multimesh.instance_count
	_check("the wood has many trees", trees > 150, "%d instances" % trees)

	var layout := map.layout()
	var copy: FieldMap = auto_free(FieldMap.new())
	add_child(copy)
	copy.load_layout(layout)
	_check("layout round trip keeps the ground", _hash(copy) == _hash(map))
	_check("layout round trip keeps the pieces", copy.layout() == layout)
	var parsed: Variant = JSON.parse_string(JSON.stringify(layout))
	var json_copy: FieldMap = auto_free(FieldMap.new())
	add_child(json_copy)
	json_copy.load_layout(parsed)
	_check("layout survives JSON", _hash(json_copy) == _hash(map) and json_copy.pieces.size() == 5)
	var bad := layout.duplicate(true)
	(bad["pieces"] as Array).append({"id": "no_such_piece", "x": 1.0, "z": 1.0, "yaw": 0.0})
	json_copy.load_layout(bad)
	_check("unknown pieces are skipped", json_copy.pieces.size() == 5)
	_check("pieces off the table are refused", map.add_piece("house", Vector2(-1.0, 5.0)) == -1)

	# Mods can add pieces.
	Mods.set_active(["example_mod"])
	_check("the example mod adds a piece", FieldPieces.has_piece("example_crystal_spire"))
	_check("a mod piece can be placed", map.add_piece("example_crystal_spire", Vector2(60.0, 60.0)) >= 0)
	Mods.set_active([])
	_check("without the mod the piece is gone", not FieldPieces.has_piece("example_crystal_spire"))
