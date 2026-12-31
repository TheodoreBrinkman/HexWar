extends GdUnitTestSuite
## The rebindable controls (U6): the specs behind them, assigning / stealing / clearing / resetting inputs, saving them
## with the settings snapshot, and the Controls tab's panel taking a new input.

const GameInput = preload("res://game/input/game_input.gd")
const PANEL_SCENE: PackedScene = preload("res://ui/settings/controls_panel.tscn")

var _original := {}


func before_test() -> void:
	GameInput.ensure()
	_original = GameInput.export_bindings() # put back after each test so the player's own settings are not touched
	GameInput.reset_all()


func after_test() -> void:
	GameInput.import_bindings(_original)


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func _ok(ok: bool, what: String) -> void:
	assert_bool(ok).override_failure_message(what).is_true()


# --- Specs -------------------------------------------------------------------------------

func test_every_control_is_registered() -> void:
	for action in GameInput.all_actions():
		_ok(InputMap.has_action(action) and not GameInput.specs_of(action).is_empty(), "%s is in the InputMap with a binding" % action)
	var listed := 0
	for group: Array in GameInput.GROUPS:
		listed += (group[1] as Array).size()
	assert_int(listed).override_failure_message("the Controls tab lists every control exactly once").is_equal(GameInput.all_actions().size())


func test_specs_round_trip() -> void:
	for spec in ["key:87", "mouse:4", "pad:3", "axis:1:-", "axis:5:+"]:
		assert_str(GameInput.spec_of(GameInput.event_of(spec))).is_equal(spec)


func test_junk_specs_are_rejected() -> void:
	for spec in ["", "key:", "key:0", "mouse:99", "pad:x", "axis:9:+", "axis:1:0", "foo:1", "key"]:
		assert_object(GameInput.event_of(spec)).override_failure_message("'%s' is not a binding" % spec).is_null()


func test_specs_are_described_in_words() -> void:
	assert_str(GameInput.describe("key:87")).is_equal("W")
	assert_str(GameInput.describe("mouse:4")).is_equal("Wheel up")
	assert_str(GameInput.describe("pad:0")).is_equal("Pad A")
	assert_str(GameInput.describe("axis:1:-")).is_equal("Left stick up")
	assert_str(GameInput.key_label(&"battle_shoot")).is_equal("5")


func test_no_two_controls_share_a_default_input() -> void:
	var seen := {}
	for action in GameInput.all_actions():
		for spec in GameInput.default_specs(action):
			_ok(not seen.has(spec), "%s is the default of both %s and %s" % [spec, action, seen.get(spec, "")])
			seen[spec] = action


# --- Assigning ---------------------------------------------------------------------------

func test_assigning_replaces_the_slot_and_keeps_the_other() -> void:
	var moved := GameInput.assign("cam_up", 0, "key:88") # X
	assert_array(GameInput.specs_of("cam_up")).contains(["key:88"]).not_contains(["key:%d" % KEY_W]).contains(["key:%d" % KEY_UP])
	assert_array(moved).is_empty()


func test_taking_an_input_names_the_control_that_lost_it() -> void:
	GameInput.assign("cam_up", 0, "key:88")
	var moved := GameInput.assign("battle_shoot", 0, "key:88")
	assert_array(moved).contains_exactly(["Camera forward"])
	assert_array(GameInput.specs_of("cam_up")).not_contains(["key:88"])
	assert_array(GameInput.specs_of("battle_shoot")).contains(["key:88"])


func test_clearing_a_slot_and_the_gamepad_slot() -> void:
	GameInput.assign("cam_up", 0, "")
	assert_array(GameInput.specs_of("cam_up")).not_contains(["key:%d" % KEY_W])
	GameInput.assign("cam_up", GameInput.PAD_SLOT, "pad:5")
	assert_array(GameInput.specs_of("cam_up")).contains(["pad:5"]).not_contains(["axis:1:-"])


func test_reset_action_takes_defaults_back() -> void:
	GameInput.assign("battle_shoot", 0, "key:88")
	assert_array(GameInput.reset_action("cam_up")).is_empty()
	assert_bool(GameInput.is_default("cam_up")).is_true()
	assert_array(GameInput.specs_of("battle_shoot")).contains(["key:88"]) # unrelated controls are not disturbed
	GameInput.assign("battle_guard", 0, "key:%d" % KEY_W) # takes W from the camera
	var lost := GameInput.reset_action("cam_up")
	assert_bool(GameInput.is_default("cam_up")).is_true()
	assert_array(lost).contains_exactly(["Guard"])


func test_reset_all_and_rebound_buttons() -> void:
	GameInput.assign("battle_guard", 0, "key:88")
	assert_str(GameInput.battle_action_of(_key(KEY_X))).is_equal("guard")
	assert_str(GameInput.battle_action_of(_key(KEY_G))).is_equal("")
	GameInput.reset_all()
	for action in GameInput.all_actions():
		_ok(GameInput.is_default(action), "%s is back to its default" % action)


# --- Saving ------------------------------------------------------------------------------

func test_exported_bindings_import_back() -> void:
	var saved := GameInput.export_bindings()
	GameInput.assign("cam_left", 0, "key:88")
	GameInput.assign("battle_reload", 0, "mouse:3")
	GameInput.import_bindings(saved)
	assert_bool(GameInput.is_default("cam_left") and GameInput.is_default("battle_reload")).is_true()


func test_bad_saved_bindings_are_skipped() -> void:
	GameInput.import_bindings({"cam_left": ["key:88", "bogus", "key:88"], "battle_guard": "not a list"})
	assert_array(GameInput.specs_of("cam_left")).contains_exactly(["key:88"])
	assert_bool(GameInput.is_default("battle_guard") and GameInput.is_default("cam_right")).is_true()


func test_settings_snapshot_includes_the_controls() -> void:
	var snap: Dictionary = SettingsManager.snapshot()
	GameInput.assign("battle_jump", 0, "key:88")
	SettingsManager.restore(snap)
	assert_bool(GameInput.is_default("battle_jump")).override_failure_message("Revert undoes a rebinding").is_true()


# --- The Controls panel ------------------------------------------------------------------

func _open_panel() -> ControlsPanel:
	var panel := PANEL_SCENE.instantiate() as ControlsPanel
	add_child(auto_free(panel))
	await await_idle_frame()
	return panel


func test_panel_has_a_row_for_every_control() -> void:
	var panel := await _open_panel()
	assert_int(panel.find_children("*", "ControlsRow", true, false).size()).is_equal(GameInput.all_actions().size())


func test_panel_takes_keys_and_ignores_modifiers() -> void:
	var panel := await _open_panel()
	panel.start_listening("battle_guard", 0)
	assert_bool(panel.is_listening()).is_true()
	panel._input(_key(KEY_SHIFT))
	assert_bool(panel.is_listening()).override_failure_message("a modifier key on its own is not taken").is_true()
	panel._input(_key(KEY_X))
	assert_bool(panel.is_listening()).is_false()
	assert_array(GameInput.specs_of("battle_guard")).contains(["key:88"])
	panel.start_listening("battle_guard", 0)
	panel._input(_key(KEY_ESCAPE))
	assert_bool(panel.is_listening()).is_false()
	assert_array(GameInput.specs_of("battle_guard")).contains(["key:88"]) # Esc cancels and keeps the old binding


func test_panel_mouse_pad_and_clear() -> void:
	var panel := await _open_panel()
	panel.start_listening("battle_guard", 0)
	var left_click := InputEventMouseButton.new()
	left_click.button_index = MOUSE_BUTTON_LEFT
	left_click.pressed = true
	panel._input(left_click)
	assert_bool(panel.is_listening()).override_failure_message("the left mouse button is never taken").is_true()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	panel._input(wheel)
	assert_array(GameInput.specs_of("battle_guard")).contains(["mouse:5"])
	assert_array(GameInput.specs_of("cam_zoom_out")).not_contains(["mouse:5"])
	panel.start_listening("battle_guard", GameInput.PAD_SLOT)
	panel._input(_key(KEY_Z))
	assert_bool(panel.is_listening()).override_failure_message("a key press is not taken by a gamepad slot").is_true()
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_X
	button.pressed = true
	panel._input(button)
	assert_array(GameInput.specs_of("battle_guard")).contains(["pad:2"])
	panel.start_listening("battle_guard", 0)
	panel._input(_key(KEY_DELETE))
	assert_array(GameInput.specs_of("battle_guard")).not_contains(["mouse:5"])


func test_panel_stick_needs_a_firm_push() -> void:
	var panel := await _open_panel()
	panel.start_listening("cam_up", GameInput.PAD_SLOT)
	var weak := InputEventJoypadMotion.new()
	weak.axis = JOY_AXIS_LEFT_X
	weak.axis_value = 0.2
	panel._input(weak)
	assert_bool(panel.is_listening()).is_true()
	var strong := InputEventJoypadMotion.new()
	strong.axis = JOY_AXIS_RIGHT_Y
	strong.axis_value = -0.9
	panel._input(strong)
	assert_array(GameInput.specs_of("cam_up")).contains(["axis:3:-"])
