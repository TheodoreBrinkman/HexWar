extends GdUnitTestSuite
## Painted terrain on the height-map table: the strokes, the rules they feed, the layout round trip and the editor brush.

const FieldPaint = preload("res://game/field/field_paint.gd")

var map: FieldMap


func before_test() -> void:
	Mods.set_active([])
	map = auto_free(FieldMap.new())
	add_child(map)
	map.generate("flat", 1)


func after_test() -> void:
	Mods.use_local()


func _eye(x: float, z: float, height: float) -> Vector3:
	return map.standing_position(Vector2(x, z)) + Vector3.UP * height


func _instances() -> int:
	var total := 0
	for child in map.get_node("Props").get_children():
		total += (child as MultiMeshInstance3D).multimesh.instance_count
	return total


func test_the_latest_stroke_wins() -> void:
	assert_bool(map.paint_stroke("wood", Vector2(100, 100), Vector2(160, 100), 15.0)).is_true()
	assert_str(map.painted_at(Vector2(130, 110))).is_equal("wood")
	map.paint_stroke("scrub", Vector2(130, 100), Vector2(130, 100), 10.0)
	assert_str(map.painted_at(Vector2(130, 100))).is_equal("scrub")
	map.paint_stroke("", Vector2(130, 100), Vector2(130, 100), 5.0)
	assert_str(map.painted_at(Vector2(130, 100))).is_equal("")
	assert_str(map.painted_at(Vector2(130, 108))).is_equal("scrub")
	assert_str(map.painted_at(Vector2(100, 100))).is_equal("wood")
	assert_bool(map.paint_stroke("house", Vector2(10, 10), Vector2(10, 10), 5.0)).is_false()
	await await_idle_frame()


func test_painted_terrain_feeds_the_rules() -> void:
	map.paint_stroke("wood", Vector2(250, 140), Vector2(250, 220), 40.0)
	map.refresh_paint()
	var through := FieldLOS.check(map, _eye(50, 180, 3.0), _eye(450, 180, 1.5))
	assert_bool(through["los"]).is_false()
	assert_int(through["foliage_inches"]).is_greater_equal(6)
	assert_bool(FieldLOS.check(map, _eye(50, 300, 3.0), _eye(450, 300, 1.5))["los"]).is_true()
	var path := FieldPath.new(map)
	path.add_point(Vector2(100, 180))
	path.add_point(Vector2(400, 180))
	assert_int(int(path.measure()["max_grade"])).is_equal(3)
	assert_int(FieldPath.new(map).grade_at(Vector2(250, 180))).is_equal(3)
	assert_int(FieldPath.new(map).grade_at(Vector2(250, 300))).is_equal(1)
	assert_int(_instances()).is_greater(100)
	await await_idle_frame()


func test_rough_ground_slows_but_does_not_hide() -> void:
	map.paint_stroke("bog", Vector2(250, 140), Vector2(250, 220), 40.0)
	assert_bool(FieldLOS.check(map, _eye(50, 180, 3.0), _eye(450, 180, 1.5))["los"]).is_true()
	assert_int(FieldPath.new(map).grade_at(Vector2(250, 180))).is_equal(3)
	await await_idle_frame()


func test_layout_round_trip() -> void:
	assert_bool(map.layout().has("paint")).is_false()
	map.paint_stroke("wood", Vector2(100.3, 100.7), Vector2(140.1, 120.9), 15.0)
	map.paint_stroke("", Vector2(120, 110), Vector2(120, 110), 5.0)
	var layout := map.layout()
	assert_bool(FieldLayout.sanitize(layout) == layout).is_true()
	var copy: FieldMap = auto_free(FieldMap.new())
	add_child(copy)
	copy.load_layout(JSON.parse_string(JSON.stringify(layout)))
	assert_str(copy.painted_at(Vector2(100, 100))).is_equal("wood")
	assert_str(copy.painted_at(Vector2(120, 110))).is_equal("")
	map.generate("flat", 1)
	assert_bool(map.paint.is_empty()).is_true()
	await await_idle_frame()


func test_sanitize_drops_bad_strokes() -> void:
	var rows: Array = [["wood", 1.0, 1.0, 2.0, 2.0, 1e9], ["bad id!", 1.0, 1.0, 1.0, 1.0, 5.0], ["wood", NAN, 1.0, 1.0, 1.0, 5.0],
		["wood", 0.0, 0.0, 1400.0, 1400.0, 5.0], 7, ["wood", 1.0]]
	var cleaned: Array = FieldLayout.sanitize({"paint": rows})["paint"]
	assert_int(cleaned.size()).is_equal(1)
	assert_float(cleaned[0][5]).is_equal(FieldLayout.MAX_BRUSH)
	var many: Array = []
	for i in FieldLayout.MAX_STROKES + 50:
		many.append(["wood", 1.0, 1.0, 2.0, 2.0, 5.0])
	assert_int((FieldLayout.sanitize({"paint": many})["paint"] as Array).size()).is_equal(FieldLayout.MAX_STROKES)


func test_the_editor_brush_paints_and_erases() -> void:
	var editor: FieldEditor = auto_free(FieldEditor.create())
	add_child(editor)
	editor.size = Vector2(1280, 720)
	await await_idle_frame()
	await await_idle_frame()
	var check: CheckBox = editor.get_node("%PaintCheck")
	check.button_pressed = true
	var centre: Vector2 = (editor.get_node("%ViewContainer") as Control).size * 0.5
	for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var press := InputEventMouseButton.new()
		press.button_index = button
		press.pressed = true
		press.position = centre
		editor._on_view_input(press)
		var motion := InputEventMouseMotion.new()
		motion.position = centre + Vector2(60, 0)
		editor._on_view_input(motion)
		var release := InputEventMouseButton.new()
		release.button_index = button
		release.position = motion.position
		editor._on_view_input(release)
		var hit := editor.map.pick(editor.camera, centre)
		var expected := "wood" if button == MOUSE_BUTTON_LEFT else ""
		assert_str(editor.map.painted_at(Vector2(hit.x, hit.z))).is_equal(expected)
	assert_int(editor.map.pieces.size()).is_equal(0)
