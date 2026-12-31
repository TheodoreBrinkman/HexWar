extends GdUnitTestSuite
## The keyboard layer (G4 / G10): every default key maps to its InputMap action, the battle hotkeys resolve to their
## action ids, the labels are filled in, and the camera axes read the actions.

const GameInput = preload("res://game/input/game_input.gd")


func before_test() -> void:
	GameInput.ensure()
	GameInput.reset_all()


func test_every_battle_hotkey_resolves_to_its_action() -> void:
	for id: String in GameInput.BATTLE_ACTION_IDS:
		var action := GameInput.battle_action(id)
		var keys: Array = GameInput.DEFAULTS.get(String(action), [])
		assert_array(keys).override_failure_message("%s has a default key" % id).is_not_empty()
		var event := InputEventKey.new()
		event.keycode = keys[0] as Key
		event.pressed = true
		assert_str(GameInput.battle_action_of(event)).override_failure_message("key of %s" % id).is_equal(id)
		assert_str(GameInput.key_label(action)).override_failure_message("label of %s" % id).is_not_empty()


func test_an_unbound_key_resolves_to_no_action() -> void:
	var stray := InputEventKey.new()
	stray.keycode = KEY_F9
	stray.pressed = true
	assert_str(GameInput.battle_action_of(stray)).is_equal("")


func test_camera_axes_read_the_actions() -> void:
	Input.action_press(GameInput.CAM_TURN_LEFT)
	var turn := GameInput.turn_axis()
	Input.action_release(GameInput.CAM_TURN_LEFT)
	Input.action_press(GameInput.CAM_UP)
	Input.action_press(GameInput.CAM_RIGHT)
	var pan := GameInput.pan_vector()
	Input.action_release(GameInput.CAM_UP)
	Input.action_release(GameInput.CAM_RIGHT)
	assert_float(turn).is_equal_approx(1.0, 0.001)
	assert_float(pan.x).is_greater(0.0)
	assert_float(pan.y).is_less(0.0)


func test_the_builtin_menu_actions_exist() -> void:
	for ui_action in [&"ui_accept", &"ui_cancel", &"ui_focus_next"]:
		assert_bool(InputMap.has_action(ui_action)).override_failure_message("missing %s" % ui_action).is_true()
