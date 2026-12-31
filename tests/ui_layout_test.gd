extends GdUnitTestSuite
## Layout check for every menu screen (issue U1): each screen is put in a viewport of several sizes and no visible
## control may stick out past the viewport edge, except inside a ScrollContainer (which clips and scrolls) or a clipping control.

const SCREENS := [
	"res://ui/main_menu/main_menu.tscn",
	"res://ui/credits/credits.tscn",
	"res://ui/campaigns/campaigns.tscn",
	"res://ui/settings/settings_menu.tscn",
	"res://ui/env_picker.tscn",
	"res://game/quick_play/quick_play.tscn",
	"res://game/lobby/lobby.tscn",
	"res://game/battle/pause_menu.tscn",
	"res://ui/saves/load_menu.tscn",
	"res://game/setup/force_editor.tscn",
	"res://game/field/field_editor.tscn",
	"BATTLE_HUD",
]
const BATTLE_HUD := "BATTLE_HUD"
const BATTLE_HUD_SCENE := "res://game/battle/battle_ui.tscn"
const HUD_UNITS := ["medium_combat_bot", "light_troopers", "heavy_troopers", "jump_troopers", "light_skirmish_bot", "heavy_troopers"]
const HUD_ACTIONS := ["cautious", "patrol", "rapid", "jump", "shoot", "move_shoot", "aimed", "charge", "dig_in", "reload", "guard", "nothing", "strike", "breakoff"]
## The project stretches with canvas_items / expand from a 1152x648 base, so a window never lays out smaller than that.
const BASE := Vector2(1152, 648)
const Unit = preload("res://game/units/unit.gd")
const SLACK := 1.5


func test_layout_at_640x360() -> void:
	await _check_size(Vector2i(640, 360))


func test_layout_at_1024x768() -> void:
	await _check_size(Vector2i(1024, 768))


func test_layout_at_1152x648() -> void:
	await _check_size(Vector2i(1152, 648))


func test_layout_at_1920x1080() -> void:
	await _check_size(Vector2i(1920, 1080))


func test_layout_at_3440x1440() -> void:
	await _check_size(Vector2i(3440, 1440))


func _check_size(size: Vector2i) -> void:
	var problems: Array[String] = []
	for path: String in SCREENS:
		await _check_screen(path, size, problems)
	assert_array(problems).override_failure_message("overflow at %dx%d: %s" % [size.x, size.y, "\n".join(problems)]).is_empty()


func _check_screen(path: String, size: Vector2i, problems: Array[String]) -> void:
	var scene := load(BATTLE_HUD_SCENE if path == BATTLE_HUD else path) as PackedScene
	if scene == null:
		problems.append("%s: could not load" % path.get_file())
		return
	var logical := _logical_size(size)
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.size_2d_override = Vector2i(logical)
	viewport.size_2d_override_stretch = true
	viewport.disable_3d = true
	add_child(viewport)
	var screen := scene.instantiate()
	viewport.add_child(screen)
	if screen is PauseMenu:
		screen.open()
	await await_idle_frame()
	if path == BATTLE_HUD:
		_fill_battle_hud(screen, viewport)
	await await_idle_frame()
	await await_idle_frame()
	var bad: Array[String] = []
	_collect_overflow(screen, Rect2(Vector2.ZERO, logical), bad)
	if not bad.is_empty():
		problems.append("%s (laid out %dx%d): %s" % [path.get_file(), logical.x, logical.y, "; ".join(bad.slice(0, 4))])
	viewport.queue_free()
	await await_idle_frame()


func _fill_battle_hud(hud: Node, viewport: SubViewport) -> void:
	var units: Array = []
	for i in HUD_UNITS.size():
		var unit := Unit.new()
		unit.setup(HUD_UNITS[i], 0 if i < 3 else 1, Vector2i(i, 0))
		viewport.add_child(unit)
		units.append(unit)
	hud.set_turn(0, 1)
	hud.set_hint("Blue Squadron: pick one of your elements that has not acted (Tab), then an action (click or hotkey 1-0/G/H/K/B).")
	hud.update_roster(units, units[0], 0)
	var actions: Array = []
	for id: String in HUD_ACTIONS:
		actions.append({"id": id, "label": id.capitalize().replace("_", " & "), "enabled": true, "pressed": false, "tip": ""})
	hud.show_unit(units[0], actions)
	hud.show_tile("Open ground", "Cover: none\nMove cost: 1")
	hud.show_target_card(units[4])
	hud.log_message("Skirmish begins.")


func _logical_size(window: Vector2i) -> Vector2:
	var factor := minf(window.x / BASE.x, window.y / BASE.y)
	return (Vector2(window) / factor).round()


func _collect_overflow(node: Node, bounds: Rect2, bad: Array[String]) -> void:
	for child in node.get_children():
		var control := child as Control
		if control != null:
			if not control.visible:
				continue
			var rect := control.get_global_rect()
			if rect.size.x > 0.0 and rect.size.y > 0.0:
				if rect.position.x < bounds.position.x - SLACK or rect.position.y < bounds.position.y - SLACK \
						or rect.end.x > bounds.end.x + SLACK or rect.end.y > bounds.end.y + SLACK:
					bad.append("%s (%d,%d to %d,%d)" % [control.name, rect.position.x, rect.position.y, rect.end.x, rect.end.y])
			if control is ScrollContainer or control.clip_contents:
				continue
		_collect_overflow(child, bounds, bad)
