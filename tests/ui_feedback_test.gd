extends GdUnitTestSuite
## The battle HUD's messages (U3: log kinds, toasts, the kept warning line, the log's Hide / Show) and the settings
## snapshot / restore behind the Settings screen's Revert button (U5).

const BattleUI = preload("res://game/battle/battle_ui.gd")
const GameInput = preload("res://game/input/game_input.gd")


func before_test() -> void:
	GameInput.ensure()


func _click() -> InputEventMouseButton:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	return click


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func _hud() -> CanvasLayer:
	var ui := BattleUI.create() as CanvasLayer
	add_child(auto_free(ui))
	await await_idle_frame()
	return ui


func test_a_new_hud_is_quiet() -> void:
	var ui := await _hud()
	assert_int(ui.toast_count()).is_equal(0)
	assert_str(ui.warning_text()).is_equal("")


func test_log_message_writes_to_the_log_only() -> void:
	var ui := await _hud()
	var log: RichTextLabel = ui.get_node("%Log")
	ui.log_message("plain line")
	ui.log_message("careful", "warn")
	assert_str(log.get_parsed_text()).contains("plain line").contains("careful")
	assert_int(ui.toast_count()).is_equal(0)


func test_notify_makes_a_toast_and_logs_it_without_bbcode() -> void:
	var ui := await _hud()
	var log: RichTextLabel = ui.get_node("%Log")
	ui.notify("[b]Scout destroyed![/b]", "danger")
	assert_int(ui.toast_count()).is_equal(1)
	assert_str(log.get_parsed_text()).contains("Scout destroyed!")
	var toast_text := ""
	for label in ui.get_node("%Toasts").find_children("*", "Label", true, false):
		toast_text += (label as Label).text
	assert_str(toast_text).is_equal("Scout destroyed!")


func test_toasts_are_capped() -> void:
	var ui := await _hud()
	for i in 8:
		ui.notify("message %d" % i)
	assert_int(ui.toast_count()).is_equal(BattleUI.MAX_TOASTS)


func test_the_warning_line_stays_until_the_next_action() -> void:
	var ui := await _hud()
	var log: RichTextLabel = ui.get_node("%Log")
	ui.warn("Tank: No line of sight.")
	assert_str(ui.warning_text()).is_equal("Tank: No line of sight.")
	assert_str(log.get_parsed_text()).contains("No line of sight")
	ui._input(_key(KEY_W))
	assert_str(ui.warning_text()).override_failure_message("moving the camera does not clear the warning").is_not_empty()
	ui._input(_click())
	assert_str(ui.warning_text()).override_failure_message("the next click clears it").is_equal("")
	ui.warn("again")
	ui._input(_key(KEY_ESCAPE))
	assert_str(ui.warning_text()).override_failure_message("Esc clears it").is_equal("")
	ui.warn("before the turn changes")
	ui.set_turn(0, 2)
	assert_str(ui.warning_text()).override_failure_message("a new turn clears it").is_equal("")


func test_the_log_collapses_and_stays_that_way() -> void:
	var ui := await _hud()
	var log: RichTextLabel = ui.get_node("%Log")
	ui.set_log_collapsed(true)
	assert_bool(log.visible).is_false()
	var toggle := InputEventAction.new()
	toggle.action = GameInput.TOGGLE_LOG
	toggle.pressed = true
	ui._input(toggle)
	assert_bool(log.visible).override_failure_message("toggle_log shows the log again").is_true()
	ui.set_log_collapsed(true)
	ui.queue_free()
	await await_idle_frame()
	var second := await _hud()
	assert_bool((second.get_node("%Log") as RichTextLabel).visible).override_failure_message("the log stays hidden in the next battle").is_false()
	second.set_log_collapsed(false) # leave the static state as found


func test_settings_snapshot_and_restore() -> void:
	var original: Dictionary = SettingsManager.snapshot()
	SettingsManager.ui_scale = SettingsManager.MAX_UI_SCALE
	SettingsManager.vsync = not SettingsManager.vsync
	SettingsManager.set_volume("Music", 0.1)
	var changed: Dictionary = SettingsManager.snapshot()
	assert_float(changed["ui_scale"]).is_equal(SettingsManager.MAX_UI_SCALE)
	assert_float(changed["volumes"]["Music"]).is_equal(0.1)
	SettingsManager.restore(original)
	assert_dict(SettingsManager.snapshot()).is_equal(original)
	assert_float(get_tree().root.content_scale_factor).is_equal(original["ui_scale"])
	(changed["volumes"] as Dictionary)["Music"] = 0.9
	assert_float(SettingsManager.get_volume("Music")).override_failure_message("a snapshot is a copy").is_equal(original["volumes"]["Music"])
	assert_bool(SettingsManager.MIN_UI_SCALE < 1.0 and SettingsManager.MAX_UI_SCALE > 1.0).is_true()
