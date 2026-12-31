extends GdUnitTestSuite
## MapKind: the setting picks hex or table, a game can override it, and the scene / layout / save helpers agree.

var _saved_setting := ""
var _saved_game := ""


func before_test() -> void:
	_saved_setting = SettingsManager.map_kind
	_saved_game = SceneRouter.setup.map_kind


func after_test() -> void:
	SettingsManager.map_kind = _saved_setting
	SceneRouter.setup.map_kind = _saved_game


func test_the_setting_picks_hex_or_table() -> void:
	SceneRouter.setup.map_kind = ""
	SettingsManager.map_kind = "hex"
	assert_str(MapKind.current()).is_equal(MapKind.HEX)
	assert_bool(MapKind.uses_table()).is_false()
	SettingsManager.map_kind = "table"
	assert_str(MapKind.current()).is_equal(MapKind.TABLE)
	assert_bool(MapKind.uses_table()).is_true()


func test_a_games_own_choice_overrides_the_setting() -> void:
	SettingsManager.map_kind = "table"
	SceneRouter.setup.map_kind = MapKind.HEX
	assert_str(MapKind.current()).is_equal(MapKind.HEX)
	assert_str(MapKind.configured()).is_equal(MapKind.TABLE)
	SceneRouter.setup.map_kind = "nonsense"
	assert_str(MapKind.current()).override_failure_message("an unknown game choice falls back to the setting").is_equal(MapKind.TABLE)


func test_an_unknown_setting_falls_back_to_the_default_table() -> void:
	SceneRouter.setup.map_kind = ""
	SettingsManager.map_kind = "nonsense"
	assert_str(MapKind.configured()).is_equal(MapKind.DEFAULT)
	assert_str(MapKind.DEFAULT).is_equal(MapKind.TABLE)


func test_scene_layout_and_save_helpers_agree() -> void:
	assert_str(MapKind.battle_scene(MapKind.TABLE)).is_equal(SceneRouter.FIELD_BATTLE)
	assert_str(MapKind.battle_scene(MapKind.HEX)).is_equal(SceneRouter.BATTLE)
	assert_str(MapKind.of_layout(MapKind.default_layout())).is_equal(MapKind.TABLE)
	assert_str(MapKind.of_layout({})).is_equal(MapKind.HEX)
	assert_str(MapKind.of_save("field")).is_equal(MapKind.TABLE)
	assert_str(MapKind.of_save("hex")).is_equal(MapKind.HEX)
	assert_str(MapKind.save_kind(MapKind.TABLE)).is_equal("field")
	assert_str(MapKind.save_kind(MapKind.HEX)).is_equal("hex")


func test_the_default_layout_builds_an_empty_flat_table() -> void:
	var table := FieldMap.new()
	add_child(auto_free(table))
	table.load_layout(MapKind.default_layout())
	assert_array(table.pieces).is_empty()
	assert_float(absf(table.ground_height(100.0, 100.0))).is_less(0.01)
	assert_float(table.field.width_m).is_equal(FieldMap.DEFAULT_WIDTH)


func test_the_setting_is_saved_and_loaded() -> void:
	SettingsManager.map_kind = "table"
	SettingsManager.save_settings()
	SettingsManager.map_kind = "hex"
	SettingsManager.load_settings()
	assert_str(SettingsManager.map_kind).is_equal("table")
	SettingsManager.map_kind = _saved_setting
	SettingsManager.save_settings()
