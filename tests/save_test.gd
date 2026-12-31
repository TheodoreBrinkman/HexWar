extends GdUnitTestSuite
## Named saves: the multi-slot store (names, overwrite, delete, listing) and a save / load round trip for both the
## height-map battle and the hex battle.

const BattleSave = preload("res://game/save/battle_save.gd")
const FIELD_LAYOUT := {"preset": "rolling", "seed": 7, "width": 540.0, "depth": 360.0, "cell": 2.0, "pieces": [
	{"id": "hill_small", "x": 270.0, "z": 180.0, "yaw": 0.0}, {"id": "wood", "x": 200.0, "z": 100.0, "yaw": 0.0}]}


func before_test() -> void:
	Mods.set_active([])
	SceneRouter.setup.forces = []
	var forces: Array = SceneRouter.setup.current_forces()
	SceneRouter.setup.forces = forces.duplicate(true)
	_cleanup()


func after_test() -> void:
	_cleanup()
	Mods.use_local()
	SceneRouter.setup.field_layout = {}
	SaveGame.pending = {}


func _cleanup() -> void:
	for entry: Dictionary in SaveGame.list():
		if str(entry["name"]).to_lower().begins_with("ztest"):
			SaveGame.delete(str(entry["id"]))


func _minimal(turn: int) -> Dictionary:
	return {"units": [], "setup": {}, "turn_number": turn, "kind": "hex"}


func _test_saves() -> Array:
	return SaveGame.list().filter(func(e: Dictionary) -> bool: return str(e["name"]).to_lower().begins_with("ztest"))


func test_an_empty_name_is_refused() -> void:
	assert_str(SaveGame.write("   ", _minimal(1))).is_not_empty()


func test_saves_are_written_listed_and_deleted() -> void:
	assert_str(SaveGame.write("ztest Alpha", _minimal(1))).is_empty()
	assert_str(SaveGame.write("ztest Beta!", _minimal(2))).is_empty()
	assert_str(SaveGame.write("ztest beta?", _minimal(3))).is_empty()
	assert_bool(SaveGame.find_id("ztest beta?") != SaveGame.find_id("ztest Beta!")).override_failure_message("names that clean to the same file name need their own file").is_true()
	assert_int(_test_saves().size()).is_equal(3)
	var id := SaveGame.find_id("ztest Beta!")
	assert_bool(SaveGame.delete(id)).is_true()
	assert_bool(SaveGame.read(id).is_empty()).is_true()


func test_the_same_name_in_any_case_overwrites() -> void:
	SaveGame.write("ztest Alpha", _minimal(1))
	assert_str(SaveGame.write("ZTEST alpha", _minimal(5))).is_empty()
	assert_int(int(SaveGame.read(SaveGame.find_id("ztest alpha")).get("turn_number"))).is_equal(5)
	assert_int(_test_saves().size()).is_equal(1)


func test_a_long_name_is_cut() -> void:
	assert_int(SaveGame.clean_name("x".repeat(100)).length()).is_equal(SaveGame.MAX_NAME)


func test_scenes_follow_the_kind() -> void:
	assert_str(SaveGame.scene_for({"kind": "field"})).is_equal(SceneRouter.FIELD_BATTLE)
	assert_str(SaveGame.scene_for({})).is_equal(SceneRouter.BATTLE)


func test_a_typed_save_keeps_64_bit_values_through_json() -> void:
	var save = BattleSave.new()
	save.kind = "field"
	save.seed_value = 4611686018427387904
	save.rng_state = 9007199254740993
	save.turn_order.assign([1, 0])
	save.biome = "desert"
	save.units.append({"kind": "x", "team": 1})
	var round_trip = BattleSave.from_dict(JSON.parse_string(JSON.stringify(save.to_dict())))
	assert_int(round_trip.seed_value).is_equal(save.seed_value)
	assert_int(round_trip.rng_state).is_equal(save.rng_state)
	assert_array(round_trip.turn_order).is_equal([1, 0])
	assert_str(round_trip.biome).is_equal("desert")
	assert_int(round_trip.units.size()).is_equal(1)
	assert_str(round_trip.kind).is_equal("field")


func test_missing_fields_fall_back_to_defaults() -> void:
	assert_int(BattleSave.from_dict({}).turn_number).is_equal(1)
	assert_bool(BattleSave.from_dict({}).units.is_empty()).is_true()


func test_versions_migrate_or_are_refused() -> void:
	assert_bool(BattleSave.migrate({"version": BattleSave.VERSION, "units": []}).is_empty()).is_false()
	assert_bool(BattleSave.migrate({"version": BattleSave.VERSION + 1}).is_empty()).is_true()
	assert_bool(BattleSave.migrate({}).is_empty()).is_true()


func _field_state(b: Node3D) -> String:
	var parts := PackedStringArray()
	for u: Node3D in b.units:
		parts.append("%s:%d:%.2f,%.2f,%.2f:%.3f:%d:%d:%d:%d:%d" % [u.kind, u.team, u.position.x, u.position.y, u.position.z, u.rotation.y, u.tokens, u.damage_taken, u.m, int(u.guarding), b.units.find(u.locked_with)])
	parts.append("turn %d team %d order %s rng %d/%d" % [b.turn_number, b.active_team, str(b.turn_order), b.rng.seed, b.rng.state])
	return " | ".join(parts)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func test_a_field_battle_round_trips() -> void:
	SceneRouter.setup.field_layout = FIELD_LAYOUT.duplicate(true)
	var a: Node3D = (load("res://game/field/field_battle.tscn") as PackedScene).instantiate()
	add_child(a)
	await _frames(3)
	var u0: Node3D = a.units[0]
	var u1: Node3D = a.units[1]
	var foe: Node3D = a.units.filter(func(u: Node3D) -> bool: return u.team != u0.team)[0]
	u0.apply_hit(u0.allocatable_stats()[0])
	u0.tokens = 1
	u0.activated = true
	u0.position += Vector3(11.0, 0.0, -7.0)
	u0.position.y = a.map.ground_height(u0.position.x, u0.position.z)
	u0.rotation.y = 1.25
	u1.guarding = true
	u1.locked_with = foe
	foe.locked_with = u1
	a.rng.randi()
	var saved_state := _field_state(a)
	var count: int = a.units.size()
	assert_str(a.save_game("ztest field")).is_empty()
	a.busy = true
	assert_str(a.save_game("ztest busy")).override_failure_message("saving is refused mid-action").is_not_empty()
	assert_str(SaveGame.find_id("ztest busy")).is_empty()
	a.busy = false
	a.queue_free()
	await _frames(3)
	SceneRouter.setup.field_layout = {}
	var data := SaveGame.read(SaveGame.find_id("ztest field"))
	assert_str(str(data.get("kind", ""))).is_equal("field")
	assert_str(SaveGame.scene_for(data)).is_equal(SceneRouter.FIELD_BATTLE)
	SaveGame.pending = data
	var b: Node3D = (load("res://game/field/field_battle.tscn") as PackedScene).instantiate()
	add_child(b)
	await _frames(3)
	assert_bool(SaveGame.pending.is_empty()).override_failure_message("loading consumes the pending save").is_true()
	assert_int(b.units.size()).is_equal(count)
	assert_int(b.map.pieces.size()).is_equal(2)
	assert_str(b.map.preset).is_equal("rolling")
	assert_str(_field_state(b)).is_equal(saved_state)
	assert_bool(not b._ready_units(b.active_team).is_empty() or b.turn_number >= 1).is_true()
	b.queue_free()
	await _frames(3)


func _hex_state(b: Node3D) -> String:
	var parts := PackedStringArray()
	for u: Node3D in b.units:
		parts.append("%s:%d:%d,%d:%d:%d:%d" % [u.kind, u.team, u.hex.x, u.hex.y, u.tokens, u.damage_taken, u.m])
	parts.append("turn %d team %d rng %d" % [b.turn_number, b.active_team, b.rng.state])
	return " | ".join(parts)


func test_a_hex_battle_round_trips() -> void:
	SceneRouter.setup.field_layout = {}
	var a: Node3D = (load("res://game/battle/battle.tscn") as PackedScene).instantiate()
	add_child(a)
	await _frames(3)
	var u0: Node3D = a.units[0]
	u0.apply_hit(u0.allocatable_stats()[0])
	u0.tokens = 1
	var saved_state := _hex_state(a)
	assert_str(a.save_game("ztest hex")).is_empty()
	a.queue_free()
	await _frames(3)
	var data := SaveGame.read(SaveGame.find_id("ztest hex"))
	assert_str(str(data.get("kind", ""))).is_equal("hex")
	assert_str(SaveGame.scene_for(data)).is_equal(SceneRouter.BATTLE)
	SaveGame.pending = data
	var b: Node3D = (load("res://game/battle/battle.tscn") as PackedScene).instantiate()
	add_child(b)
	await _frames(3)
	assert_str(_hex_state(b)).is_equal(saved_state)
	b.queue_free()
	await _frames(3)
