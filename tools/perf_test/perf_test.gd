extends Node3D
## Benchmark: builds a large rectangular hex map and prints "PERF|key|value" lines.
## Run res://tools/perf_test/perf_test.tscn and read the game log.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const HexMap = preload("res://game/hex/hex_map.gd")

const COLS := 100
const ROWS := 100
const WARMUP_FRAMES := 30
const SAMPLE_FRAMES := 120

const RESULTS_FILE := "res://tools/perf_test/results_optimized.txt"

var map: HexMap
var camera: Camera3D
var _center: Vector3
var _file: FileAccess


func _ready() -> void:
	_file = FileAccess.open(RESULTS_FILE, FileAccess.WRITE)
	# GPU/CPU render time per frame, independent of any vsync cap.
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	# Measure real cost, not the monitor refresh rate.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_center = Vector3(COLS * sqrt(3.0) * 0.5, 0.0, ROWS * 0.75) * HexGrid.SIZE # world is in meters
	_setup_scene()
	await get_tree().process_frame
	await _run()


func _run() -> void:
	_log("config", "%dx%d = %d tiles, renderer=%s, adapter=%s" % [
		COLS, ROWS, COLS * ROWS,
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(),
	])
	var mem_before := _mb(Performance.MEMORY_STATIC)

	var t0 := Time.get_ticks_usec()
	map = HexMap.new()
	add_child(map)
	map.generate(1234, COLS, ROWS)
	_log("build_ms", "%.0f" % _ms_since(t0))

	var t1 := Time.get_ticks_usec()
	await get_tree().process_frame
	await get_tree().process_frame
	_log("first_two_frames_ms", "%.0f" % _ms_since(t1))
	_log("node_count", "%d" % int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	_log("object_count", "%d" % int(Performance.get_monitor(Performance.OBJECT_COUNT)))
	_log("resource_count", "%d" % int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)))
	_log("static_mem_mb", "%.0f" % (_mb(Performance.MEMORY_STATIC) - mem_before))

	# CPU-side tests first, so a slow renderer can't prevent them from running.
	_set_view("close")
	await get_tree().process_frame
	await get_tree().physics_frame
	_bench_picking()
	_bench_paths_and_marks()

	for view in ["close", "mid", "far"]:
		_set_view(view)
		await _sample_frames(view)
	_log("done", "1")


func _sample_frames(label: String) -> void:
	# Warm-up and sampling are both time-capped so a very slow renderer still finishes.
	var warm_start := Time.get_ticks_usec()
	for i in WARMUP_FRAMES:
		await get_tree().process_frame
		if Time.get_ticks_usec() - warm_start > 3_000_000:
			break
	var times: Array[float] = []
	var last := Time.get_ticks_usec()
	var started := last
	for i in SAMPLE_FRAMES:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		if now - started > 5_000_000:
			break
	times.sort()
	var total := 0.0
	for t in times:
		total += t
	var avg := total / times.size()
	_log("%s_frame_ms" % label, "avg=%.1f p95=%.1f max=%.1f (%.0f fps)" % [
		avg, times[int(times.size() * 0.95)], times[-1], 1000.0 / avg,
	])
	var viewport_rid := get_viewport().get_viewport_rid()
	_log("%s_render_ms" % label, "gpu=%.2f cpu=%.2f" % [
		RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid),
		RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid),
	])
	_log("%s_draw_calls" % label, "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_log("%s_objects" % label, "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
	_log("%s_primitives" % label, "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))


func _bench_picking() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var size := get_viewport().get_visible_rect().size
	var hits := 0
	var t0 := Time.get_ticks_usec()
	for i in 500:
		if map.pick(camera, Vector2(rng.randf() * size.x, rng.randf() * size.y)) != HexMap.INVALID:
			hits += 1
	_log("pick_us_each", "%.0f (hits %d/500)" % [_ms_since(t0) * 1000.0 / 500.0, hits])


func _bench_paths_and_marks() -> void:
	var start := Vector2i(25, 50)
	var last_result: Dictionary = {}
	for move_points in [8, 20, 40]:
		var t0 := Time.get_ticks_usec()
		var result := map.find_reachable(start, move_points, {})
		_log("reachable_move%d_ms" % move_points, "%.1f (%d tiles)" % [_ms_since(t0), result["cost"].size()])
		if move_points == 20:
			last_result = result
	var tiles: Array = last_result["cost"].keys()
	var t1 := Time.get_ticks_usec()
	map.add_marks(tiles, HexMap.Mark.MOVE)
	_log("add_marks_ms", "%.1f (%d tiles)" % [_ms_since(t1), tiles.size()])
	var t2 := Time.get_ticks_usec()
	map.clear_marks()
	_log("clear_marks_ms", "%.1f" % _ms_since(t2))


func _set_view(view: String) -> void:
	# Same views as before the meters change, scaled by the hex size.
	var zoom: float = {"close": 16.0, "mid": 60.0, "far": 240.0}[view] * HexGrid.SIZE
	var pitch := deg_to_rad(55.0)
	camera.position = _center + Vector3(0.0, sin(pitch), cos(pitch)) * zoom
	camera.look_at(_center)


func _setup_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.03, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.65, 0.8)
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 100.0 * HexGrid.SIZE # the old default, scaled
	add_child(sun)
	camera = Camera3D.new()
	camera.current = true
	add_child(camera)


func _ms_since(start_usec: int) -> float:
	return (Time.get_ticks_usec() - start_usec) / 1000.0


func _mb(monitor: Performance.Monitor) -> float:
	return Performance.get_monitor(monitor) / 1048576.0


func _log(key: String, value: String) -> void:
	var line := "%s: %s" % [key, value]
	print("PERF|%s|%s" % [key, value])
	# Also write to a file; renderer error spam can push these out of the log buffer.
	if _file != null:
		_file.store_line(line)
		_file.flush()
