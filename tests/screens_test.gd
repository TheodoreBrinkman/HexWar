extends GdUnitTestSuite
## Instantiates each reworked screen and checks that it loads and has its key nodes; then the pause menu's behaviour.

const NODES := {
	"res://ui/main_menu/main_menu.tscn": ["MultiplayerButton", "LoadButton"],
	"res://ui/credits/credits.tscn": ["Heading", "Body", "BackButton"],
	"res://ui/campaigns/campaigns.tscn": ["Heading", "Body", "BackButton"],
	"res://ui/settings/settings_menu.tscn": ["Tabs", "DisplayModeOption", "ScaleSlider", "RaytracingToggle"],
	"res://ui/settings/audio_panel.tscn": ["Rows", "ResetButton"],
	"res://ui/env_picker.tscn": ["ConditionsField", "ConditionsButton", "AtmosphereOption", "GravityOption"],
	"res://game/quick_play/quick_play.tscn": ["ShapeOption", "EnvPicker", "ForceBox", "StartButton", "BackButton"],
	"res://game/lobby/lobby.tscn": ["ConnectPanel", "LobbyPanel", "ForceEditor", "SeatBox", "StartButton", "AddressField"],
	"res://game/battle/pause_menu.tscn": ["MainPage", "ConfirmPage", "SavePage", "NameEdit", "SaveList", "SettingsHolder"],
	"res://ui/saves/load_menu.tscn": ["Rows", "StatusLabel", "BackButton"],
	"res://game/setup/force_editor.tscn": ["TitleLabel", "FactionPicker", "List", "Summary", "AutoFillButton", "ClearButton"],
	"res://game/field/field_editor.tscn": ["SurfaceOption", "SeedSpin", "PieceList", "Map", "Camera", "DoneButton", "CancelButton"],
}


func test_every_screen_loads_and_has_its_key_nodes() -> void:
	for path: String in NODES:
		var ps := load(path) as PackedScene
		assert_object(ps).override_failure_message("load " + path).is_not_null()
		var inst := ps.instantiate()
		add_child(inst)
		await await_idle_frame()
		await await_idle_frame()
		for n: String in NODES[path]:
			var found := inst.get_node_or_null("%" + n) != null or inst.find_child(n, true, false) != null
			assert_bool(found).override_failure_message("%s has %s" % [path.get_file(), n]).is_true()
		inst.queue_free()
		await await_idle_frame()


func test_the_pause_menu_flow() -> void:
	var pm := auto_free((load("res://game/battle/pause_menu.tscn") as PackedScene).instantiate()) as PauseMenu
	pm.save_check = func() -> String: return ""
	pm.save_action = func(_n: String) -> String: return ""
	add_child(pm)
	await await_idle_frame()
	assert_bool(pm.is_open()).override_failure_message("starts closed").is_false()
	pm.open()
	assert_bool(pm.is_open()).is_true()
	assert_bool(pm.get_node("%MainPage").visible).is_true()
	assert_bool(pm.get_node("%SaveButton").disabled).is_false()
	pm.get_node("%SaveButton").pressed.emit()
	assert_bool(pm.get_node("%SavePage").visible).override_failure_message("Save opens the name page").is_true()
	assert_bool(pm.get_node("%MainPage").visible).is_false()
	assert_str(pm.get_node("%NameEdit").text).override_failure_message("default name").is_not_empty()
	pm.get_node("%SaveCancelButton").pressed.emit()
	assert_bool(pm.get_node("%MainPage").visible).override_failure_message("Cancel returns").is_true()
	pm.get_node("%MainMenuButton").pressed.emit()
	assert_bool(pm.get_node("%ConfirmPage").visible).override_failure_message("Main Menu asks to save first").is_true()
	var left := [false]
	pm.menu_requested.connect(func() -> void: left[0] = true)
	pm.get_node("%ConfirmExitButton").pressed.emit()
	assert_bool(left[0]).override_failure_message("Exit without saving leaves").is_true()
	pm.close()
	assert_bool(pm.is_open()).is_false()


func test_settings_embed_in_the_pause_menu() -> void:
	var s: Node = auto_free((load("res://ui/settings/settings_menu.tscn") as PackedScene).instantiate())
	s.embedded = true
	add_child(s)
	await await_idle_frame()
	assert_object(s).is_not_null()
