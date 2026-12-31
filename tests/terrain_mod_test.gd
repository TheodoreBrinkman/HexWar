extends GdUnitTestSuite
## Mod terrain tile: with no mods the registry has only the built-ins; with example_mod active the Crystal Field tile
## exists, the generator places it (badlands/desert), it renders, and movement/rules know it.

const Terrain = preload("res://game/hex/terrain.gd")


func after_test() -> void:
	Mods.use_local()


func _crystal_hexes(biome: String) -> Dictionary:
	var tile: int = Terrain.id_of("example_crystal_field")
	var map: Node3D = HexMapFactory.create()
	add_child(map)
	map.generate(4242, 36, 28, 0, [Vector2i(0, 0), Vector2i(30, 20)], biome)
	var placed := 0
	for hex: Vector2i in map.terrain:
		if map.terrain[hex] == tile:
			placed += 1
	var result := {"hexes": map.terrain.size(), "crystal": placed}
	map.queue_free()
	await await_idle_frame()
	return result


func test_with_no_mods_only_the_builtin_tiles_exist() -> void:
	Mods.set_active([])
	assert_int(Terrain.count()).is_equal(18)
	assert_int(Terrain.builtin_count()).is_equal(18)
	assert_bool(Terrain.has_mod_tiles()).is_false()


func test_the_example_mod_adds_crystal_field() -> void:
	Mods.set_active(["example_mod"])
	var tile: int = Terrain.id_of("example_crystal_field")
	assert_int(Terrain.count()).is_equal(19)
	assert_int(tile).is_equal(18)
	assert_str(str(Terrain.info(tile)["name"])).is_equal("Crystal Field")
	assert_int(int(Terrain.info(tile)["cost"])).is_equal(2)
	assert_int(int(Terrain.info(tile)["cover"])).is_equal(1)


func test_every_movement_type_has_a_grade_for_the_mod_tile() -> void:
	Mods.set_active(["example_mod"])
	var tile: int = Terrain.id_of("example_crystal_field")
	var expected := {"walker": 2, "tracked": 1, "wheeled": 3, "hover": 1, "omnidirectional": 1, "infantry": 1}
	for id: String in expected:
		var grades: Array = Movement.profile(id)["grades"]
		assert_bool(tile < grades.size()).override_failure_message("%s has a grade for the tile" % id).is_true()
		assert_int(int(grades[tile])).override_failure_message("grade for %s" % id).is_equal(expected[id])


func test_the_generator_places_the_tile_on_badlands_and_desert_only() -> void:
	Mods.set_active(["example_mod"])
	for biome in ["badlands", "desert"]:
		var r := await _crystal_hexes(biome)
		assert_int(r["hexes"]).override_failure_message("%s maps are full size" % biome).is_equal(1008)
		assert_int(r["crystal"]).override_failure_message("%s maps place the crystal tile" % biome).is_greater(0)
	var temperate := await _crystal_hexes("temperate")
	assert_int(temperate["hexes"]).is_equal(1008)
	assert_int(temperate["crystal"]).override_failure_message("temperate ground never gets the crystal tile").is_equal(0)
