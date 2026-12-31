extends GdUnitTestSuite
## The hex battle's activation, input and decision paths after the split into components: select by click, hover
## read-out, an action committed through HexNet, Move, Jump, Reload, Guard, Dig In, Do Nothing and Move & Shoot.
## Dialogs are answered automatically while the test waits.

const HexMap = preload("res://game/hex/hex_map.gd")

var battle: Node3D


func before_test() -> void:
	battle = (load("res://game/battle/battle.tscn") as PackedScene).instantiate()
	battle.skip_facing = true
	SceneRouter.setup.shape = "skirmish"
	SceneRouter.setup.biome = "temperate"
	SceneRouter.setup.player_factions = []
	SceneRouter.setup.forces = [
		["medium_combat_bot", "light_troopers"],
		["jump_troopers", "heavy_troopers", "light_skirmish_bot"],
	]
	add_child(battle)
	await get_tree().create_timer(0.5).timeout


func after_test() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	await await_idle_frame()


func _answer_prompt() -> void:
	if battle.ui == null:
		return
	var panel: Control = battle.ui._prompt_panel
	if not panel.visible:
		return
	for button: Button in battle.ui._prompt_buttons.get_children():
		if not button.disabled and not button.is_queued_for_deletion():
			button.pressed.emit()
			return


func _unit(display_name: String) -> Node3D:
	for unit: Node3D in battle.units:
		if unit.display_name == display_name:
			return unit
	return null


func _wait_idle() -> void:
	await get_tree().create_timer(0.3).timeout
	var guard := 0
	while (battle.busy or battle._picking_target) and guard < 600:
		_answer_prompt()
		if battle._picking_target:
			battle._submit_target(HexMap.INVALID) # hold fire
		await get_tree().create_timer(0.1).timeout
		guard += 1


func _fresh(team: int) -> void:
	for unit: Node3D in battle.units:
		unit.begin_turn()
	battle.active_team = team
	battle.acting = null


func test_a_click_selects_and_hover_shows_the_tile() -> void:
	var leaper := _unit("Jump Troopers")
	var trooper := _unit("Heavy Troopers")
	_fresh(1)
	battle._on_click(leaper.hex)
	assert_object(battle.selected).is_same(leaper)
	battle._update_hover(trooper.hex)
	assert_bool(battle._hover_hex == trooper.hex).is_true()
	assert_int(battle._actions_for(leaper).size()).override_failure_message("the action list has 14 slots").is_equal(14)


func test_jump_lands_and_reload_recharges_the_jets() -> void:
	var leaper := _unit("Jump Troopers")
	_fresh(1)
	battle._on_click(leaper.hex)
	battle._on_action("jump")
	assert_bool(battle._plan.has("dest") and not battle._plan["dest"].is_empty()).override_failure_message("arming a jump shows destinations").is_true()
	var dests: Array = battle._plan["dest"].keys()
	var target_hex: Vector2i = dests[dests.size() / 2]
	battle._on_click(target_hex)
	await _wait_idle()
	assert_bool(leaper.hex == target_hex and not leaper.jets_ready).override_failure_message("the jump landed (click -> commit -> start)").is_true()
	assert_int(leaper.tokens).override_failure_message("the jump spent an action").is_equal(1)
	for attempt in 8:
		if leaper.jets_ready:
			break
		_fresh(1)
		battle._select(leaper)
		battle._commit("reload")
		await _wait_idle()
	assert_bool(leaper.jets_ready).override_failure_message("reload recharges the jets").is_true()


func test_guard_dig_in_and_do_nothing() -> void:
	var trooper := _unit("Heavy Troopers")
	var skirmisher := _unit("Light Skirmish Bot")
	_fresh(1)
	battle._select(trooper)
	battle._commit("guard")
	await _wait_idle()
	assert_bool(trooper.guarding).override_failure_message("guard sets the flag").is_true()
	_fresh(1)
	battle._select(trooper)
	battle._commit("dig_in")
	await _wait_idle()
	assert_bool(trooper.dug_in).override_failure_message("dig in sets cover").is_true()
	_fresh(1)
	battle._select(skirmisher)
	var before: int = skirmisher.tokens
	battle._commit("nothing")
	await _wait_idle()
	assert_int(skirmisher.tokens).override_failure_message("do nothing spends an action").is_equal(before - 1)


func test_cautious_and_move_and_shoot_moves() -> void:
	var skirmisher := _unit("Light Skirmish Bot")
	_fresh(1)
	battle._select(skirmisher)
	battle._on_action("cautious")
	var start: Vector2i = skirmisher.hex
	var spots: Array = battle._plan["dest"].keys()
	spots.erase(start)
	assert_array(spots).override_failure_message("a cautious move has destinations").is_not_empty()
	battle._on_click(spots[spots.size() / 2])
	await _wait_idle()
	assert_bool(skirmisher.hex != start).override_failure_message("the element moved").is_true()
	assert_bool(skirmisher.alert_now or skirmisher.tokens <= 0).override_failure_message("a cautious move leaves it alert").is_true()
	_fresh(1)
	battle._select(skirmisher)
	battle._on_action("move_shoot")
	var ms_spots: Array = battle._plan["dest"].keys()
	ms_spots.erase(skirmisher.hex)
	if not ms_spots.is_empty():
		var ms_start: Vector2i = skirmisher.hex
		battle._on_click(ms_spots[0])
		await _wait_idle()
		assert_bool(skirmisher.hex != ms_start and not battle.busy).override_failure_message("move & shoot moved the element and left the table idle").is_true()


func test_victory_is_detected_through_the_shared_component() -> void:
	assert_int(battle._alive_teams().size()).override_failure_message("alive teams: both").is_equal(2)
	for unit: Node3D in battle.units.duplicate():
		if unit.team == 0 and is_instance_valid(unit):
			unit.a = 0
			await unit.destroy()
	await get_tree().create_timer(0.5).timeout
	assert_bool(battle._check_victory() and battle.game_over).override_failure_message("victory detected").is_true()
