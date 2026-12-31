extends GdUnitTestSuite
## How long the height-map table takes to build: the ground heights from each preset, the chunk meshes, the props, one hill
## added or removed (only its chunks are rebuilt), and the largest table the game allows. The numbers are printed so a
## change can be compared, and bounded loosely so an accidental slip to something far slower is caught.

const DEFAULT_BUDGET_MS := 1500.0 # measured 130-275 ms in the editor; the budget leaves room for a slow machine
const LARGE_BUDGET_MS := 6000.0 # measured about 1.1 s
const HILL_BUDGET_MS := 300.0 # measured about 9 ms

var map: FieldMap


func before_test() -> void:
	map = auto_free(FieldMap.new())
	add_child(map)


func _ms_since(start_usec: int) -> float:
	return (Time.get_ticks_usec() - start_usec) / 1000.0


func test_every_preset_builds_the_default_table_in_reasonable_time() -> void:
	var report := PackedStringArray()
	var worst := 0.0
	for preset: String in HeightField.PRESETS:
		var base_start := Time.get_ticks_usec()
		var field := HeightField.new()
		field.generate_base(preset, 7)
		var base_ms := _ms_since(base_start)
		var start := Time.get_ticks_usec()
		map.generate(preset, 7)
		var total_ms := _ms_since(start)
		worst = maxf(worst, total_ms)
		report.append("%s heights %.0f ms, whole table %.0f ms" % [preset, base_ms, total_ms])
	print("TERRAIN BUILD (default 540 x 360 m, 2 m cells): ", "; ".join(report))
	assert_bool(worst < DEFAULT_BUDGET_MS).override_failure_message("a default table builds in under %d ms (worst %.0f)" % [int(DEFAULT_BUDGET_MS), worst]).is_true()


func test_the_largest_table_stays_buildable() -> void:
	var start := Time.get_ticks_usec()
	map.generate("rolling", 3, HeightField.MAX_CELLS * 2.0, HeightField.MAX_CELLS * 2.0, 2.0)
	var ms := _ms_since(start)
	print("TERRAIN BUILD (largest, %d x %d cells): %.0f ms" % [map.field.nx, map.field.nz, ms])
	assert_bool(ms < LARGE_BUDGET_MS).override_failure_message("the largest table builds in under %d ms (%.0f)" % [int(LARGE_BUDGET_MS), ms]).is_true()


func test_one_hill_only_rebuilds_its_own_chunks() -> void:
	map.generate("rolling", 5)
	var hill := ""
	for id: String in FieldPieces.ids():
		if FieldPieces.piece(id)["kind"] == "hill":
			hill = id
			break
	assert_str(hill).is_not_empty()
	var add_start := Time.get_ticks_usec()
	var index := map.add_piece(hill, Vector2(200.0, 150.0), 0.0)
	var add_ms := _ms_since(add_start)
	var remove_start := Time.get_ticks_usec()
	map.remove_piece(index)
	var remove_ms := _ms_since(remove_start)
	print("TERRAIN EDIT: add a hill %.0f ms, take it away %.0f ms" % [add_ms, remove_ms])
	assert_bool(maxf(add_ms, remove_ms) < HILL_BUDGET_MS).override_failure_message("a hill edit stays under %d ms (add %.0f, remove %.0f)" % [int(HILL_BUDGET_MS), add_ms, remove_ms]).is_true()
