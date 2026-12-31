extends GdUnitTestSuite
## The data schemas (G9): every entry in the game's own data files and the example mods passes validation, and the
## validator catches each kind of mistake.

const DataSchema = preload("res://game/data/data_schema.gd")
const Terrain = preload("res://game/hex/terrain.gd")


func test_the_games_data_has_no_schema_problems() -> void:
	DataSchema.reset()
	UnitDB.reset()
	MunitionFX.reset()
	AssetDB.reset()
	Factions.reset()
	FieldPieces.reset()
	SoundFX.reset()
	Terrain.reset()
	Movement.reset()
	assert_bool(SoundFX.has_sound("zap")).is_true() # loading checks every sound, its recipe and layers
	assert_int(Terrain.count()).is_greater(0) # ... every terrain tile, decoration and placement
	assert_int(Movement.types().size()).is_greater(0) # ... every movement type and its grades
	for id in ["example_core", "example_mod"]:
		assert_array(DataSchema.validate("mod", id, Mods.read_json("res://mods/%s/mod.json" % id))).is_empty()
	var units := UnitDB.ids().size() # loading a database checks its entries
	var munitions := MunitionFX.ids().size()
	var assets := AssetDB.ids().size()
	var factions := Factions.keys().size()
	var pieces := FieldPieces.ids().size()
	assert_int(units).is_greater(0)
	assert_int(munitions).is_greater(0)
	assert_int(assets).is_greater(0)
	assert_int(factions).is_greater(0)
	assert_int(pieces).is_greater(0)
	assert_array(DataSchema.problems()).override_failure_message("schema problems in the game's data and the example mods").is_empty()


func test_a_valid_unit_passes_and_comment_keys_are_ignored() -> void:
	assert_array(DataSchema.validate("unit", "ok", {"name": "Scout", "model": "mech", "c": 2, "m": 6, "abilities": ["jump_jets"], "_note": "comment"})).is_empty()


func test_a_misspelt_key_is_reported_with_a_suggestion() -> void:
	var typo := DataSchema.validate("unit", "u", {"squadsize": 3})
	assert_int(typo.size()).is_equal(1)
	assert_str(typo[0]).contains("unknown field 'squadsize'").contains("squad_size")


func test_wrong_types_and_ranges_are_reported() -> void:
	assert_array(DataSchema.validate("unit", "u", {"m": "fast"})).is_not_empty() # text where a number belongs
	assert_array(DataSchema.validate("unit", "u", {"c": 2.5})).is_not_empty() # a fraction where a whole number belongs
	assert_array(DataSchema.validate("unit", "u", {"c": 0})).is_not_empty() # below its minimum
	assert_array(DataSchema.validate("unit", "u", {"model": "submarine"})).is_not_empty() # an unknown choice
	assert_array(DataSchema.validate("unit", "u", {"abilities": ["jump_jets", 4]})).is_not_empty() # a list item of the wrong type
	assert_array(DataSchema.validate("unit", "u", "not an object")).is_not_empty()
	assert_array(DataSchema.validate("field piece", "p", {"grade": 4})).is_not_empty() # above its maximum
	assert_array(DataSchema.validate("field piece", "p", {"color": "not a colour"})).is_not_empty()


func test_assets_need_a_scene_or_a_pack_and_file() -> void:
	assert_array(DataSchema.validate("asset", "a", {"scale": 1.0})).is_not_empty()
	assert_array(DataSchema.validate("asset", "a", {"pack": "Tanks", "file": "T_Tank"})).is_empty()


func test_a_field_piece_with_colour_list_pair_and_grade_passes() -> void:
	assert_array(DataSchema.validate("field piece", "p", {"kind": "hill", "color": [0.4, 0.5, 0.3], "size": [10, 20], "grade": 2})).is_empty()


func test_a_sound_needs_a_file_or_a_recipe_and_its_layers_are_checked() -> void:
	assert_array(DataSchema.validate("sound", "s", {"volume_db": -3})).is_not_empty()
	assert_array(DataSchema.validate("sound", "s", {"file": "res://a.wav", "pitch_var": 0.1})).is_empty()
	assert_array(DataSchema.validate("sound layer", "s", {"type": "triangle"})).is_not_empty()
	assert_array(DataSchema.validate("sound layer", "s", {"type": "saw", "f0": 40, "am_depth": 2})).is_not_empty()
	assert_array(DataSchema.validate("sound layer", "s", {"type": "noise", "lp": 900, "decay": 0.1})).is_empty()


func test_terrain_tiles_decor_and_placement_are_checked() -> void:
	assert_array(DataSchema.validate("terrain tile", "t", {"like": "rubble", "grade": 2, "color": [0.4, 0.3, 0.6], "placement": [{"chance": 100}]})).is_empty()
	assert_array(DataSchema.validate("terrain tile", "t", {"grade": 5})).is_not_empty()
	assert_array(DataSchema.validate("terrain tile", "t", {"hazard": "lethal"})).is_not_empty()
	assert_array(DataSchema.validate("terrain decor", "t", {"shape": "cone", "height": [0.3, 0.7], "count": 3})).is_empty()
	assert_array(DataSchema.validate("terrain decor", "t", {"model": "tree.glb", "yaw": "random"})).is_empty()
	assert_array(DataSchema.validate("terrain decor", "t", {"radius": 0.2})).is_not_empty() # no shape or model
	assert_array(DataSchema.validate("terrain decor", "t", {"shape": "cone", "height": "tall"})).is_not_empty()
	assert_array(DataSchema.validate("tile placement", "t", {"chance": 5000})).is_not_empty()


func test_movement_types_and_grades_are_checked() -> void:
	assert_array(DataSchema.validate("movement type", "m", {"label": "Walker", "grade_map": [0, 1, 2, 3], "elevation_cost": 0})).is_empty()
	assert_array(DataSchema.validate("movement type", "m", {"grade_map": [0, 1, 2]})).is_not_empty() # needs four numbers
	assert_array(DataSchema.validate("movement type", "m", {"cliff_ok": "yes"})).is_not_empty()
	var before := DataSchema.problems().size()
	assert_int(DataSchema.check_grades("m", {"plains": 1, "forset": 3, "swamp": 7}, ["plains", "forest", "swamp"])).is_equal(2)
	assert_int(DataSchema.problems().size()).is_equal(before + 2)


func test_a_mod_manifest_is_checked() -> void:
	assert_array(DataSchema.validate("mod", "m", {"id": "m", "version": "1.0.0", "units": ["a.json"], "terrain": "t.json", "dependencies": {"x": ">=1"}})).is_empty()
	assert_array(DataSchema.validate("mod", "m", {"id": "m", "unts": ["a.json"]})).is_not_empty()
	assert_array(DataSchema.validate("mod", "m", {"id": "m", "units": [1]})).is_not_empty()


func test_check_records_the_problem_it_logs() -> void:
	var before := DataSchema.problems().size()
	DataSchema.check("munition", "m", {"kind": "laser"})
	assert_int(DataSchema.problems().size()).is_equal(before + 1)
