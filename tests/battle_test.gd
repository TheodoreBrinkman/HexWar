extends GdUnitTestSuite
## The hex battle controller: charge, close combat (strike, break-off), jump, reload, dig in and victory.
## Dialogs are answered automatically. Some checks depend on the dice, so the guard is the number that always run.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const EXPECTED_MIN_CHECKS := 6
const TABLE_SEED := 20261224 # a fixed table and dice, so the scenario never depends on luck
const DICE_SEED := 77

var battle: Node3D
var checks := 0
var _auto := true


func before_test() -> void:
	checks = 0
	_auto = true
	battle = (load("res://game/battle/battle.tscn") as PackedScene).instantiate()
	battle.skip_facing = true
	SceneRouter.setup.shape = "skirmish"
	SceneRouter.setup.biome = "temperate"
	SceneRouter.setup.player_factions = []
	SceneRouter.setup.forces = [
		["medium_combat_bot", "light_troopers"],
		["jump_troopers", "heavy_troopers", "light_skirmish_bot"],
	]
	seed(TABLE_SEED) # the battle takes its table seed from the global generator: the same table every run
	add_child(battle)
	battle.rng.seed = DICE_SEED # and the dice come out the same too
	_answer_dialogs()
	await get_tree().create_timer(0.5).timeout


func after_test() -> void:
	_auto = false
	if is_instance_valid(battle):
		battle.queue_free()
	await await_idle_frame()


func _answer_dialogs() -> void:
	while _auto:
		await get_tree().process_frame
		if not is_instance_valid(battle) or battle.ui == null:
			continue
		if not battle.ui._prompt_panel.visible:
			continue
		var pick: Button = null
		for button: Button in battle.ui._prompt_buttons.get_children():
			if button.disabled or button.is_queued_for_deletion():
				continue
			if pick == null or button.text in ["Auto (rest)", "Stay locked", "Shoot"]:
				pick = button
		if pick != null:
			pick.pressed.emit()


func _check(label: String, ok: bool) -> void:
	checks += 1
	assert_bool(ok).override_failure_message(label).is_true()


func _unit(kind_name: String) -> Node3D:
	for unit: Node3D in battle.units:
		if unit.display_name == kind_name:
			return unit
	return null


func _place(unit: Node3D, hex: Vector2i) -> void:
	battle.unit_at.erase(unit.hex)
	unit.hex = hex
	battle.unit_at[hex] = unit
	unit.position = battle.map.standing_position(hex, unit.fly_height)


func _wait_idle() -> void:
	var guard := 0
	while battle.busy and guard < 600:
		await get_tree().create_timer(0.1).timeout
		guard += 1


func _fresh(team: int) -> void:
	for unit: Node3D in battle.units:
		unit.begin_turn()
	battle.active_team = team
	battle.acting = null


func test_the_battle_controller_plays_through() -> void:
	var assault := _unit("Medium Combat Bot")
	var leaper := _unit("Jump Troopers")
	var map: Node3D = battle.map
	# --- Charge: the Blue walker charges the Red leaper from 3 hexes away ---
	var spot := Vector2i(-999, -999)
	for hex: Vector2i in HexGrid.range_around(leaper.hex, 3):
		if HexGrid.distance(hex, leaper.hex) != 3 or not map.has_hex(hex) or battle.unit_at.has(hex):
			continue
		var grade := int(assault.move_profile["grades"][int(map.info(hex)["type"])])
		if grade < 1 or grade > 2:
			continue
		var saved: Vector2i = assault.hex
		_place(assault, hex)
		if not MoveRules.charge_path(map, assault, leaper, battle.unit_at).is_empty():
			_fresh(0)
			battle._select(assault)
			battle.action = "charge"
			battle._prepare()
			if battle._targets.has(leaper.hex):
				spot = hex
				break
		_place(assault, saved)
	_check("found a charge position", spot.x != -999)
	if spot.x == -999:
		return
	_fresh(0)
	battle._select(assault)
	battle.action = "charge"
	battle._prepare()
	_check("leaper is a charge target", battle._targets.has(leaper.hex))
	battle._do_charge(leaper)
	await get_tree().create_timer(0.3).timeout
	await _wait_idle()
	_check("charge finished, no stuck dialog", not battle.busy and not battle.ui._prompt_panel.visible)
	_check("charger ended adjacent to target", not is_instance_valid(leaper) or HexGrid.distance(assault.hex, leaper.hex) == 1)

	# --- Strike / Break-off while locked ---
	if is_instance_valid(leaper) and not leaper.is_out() and not assault.is_out():
		for round_no in 3:
			if not (is_instance_valid(leaper) and is_instance_valid(assault)) or leaper.is_out() or assault.is_out():
				break
			if assault.locked_with == null:
				break
			_fresh(0)
			battle._select(assault)
			battle._do_close_combat(round_no == 2)
			await get_tree().create_timer(0.3).timeout
			await _wait_idle()
			_check("close combat round %d resolved" % (round_no + 1), not battle.busy)

	# --- Jump jets: the Red leaper jumps, jets spent, reload ---
	var jumper := _unit("Jump Troopers")
	if jumper != null and not jumper.is_out():
		jumper.locked_with = null
		_fresh(1)
		battle._select(jumper)
		battle.action = "jump"
		battle._prepare()
		var dests: Array = battle._plan["dest"].keys() if battle._plan.has("dest") else []
		_check("jump has destinations", not dests.is_empty())
		if not dests.is_empty():
			var target_hex: Vector2i = dests[dests.size() / 2]
			battle._do_jump(target_hex)
			await get_tree().create_timer(0.3).timeout
			await _wait_idle()
			_check("jumper landed", jumper.hex == target_hex and not jumper.jets_ready)
			_fresh(1)
			battle._select(jumper)
			for attempt in 6:
				if jumper.jets_ready:
					break
				_fresh(1)
				battle._select(jumper)
				battle._do_reload()
				await get_tree().create_timer(0.2).timeout
				await _wait_idle()
			_check("reload recharges the jets", jumper.jets_ready)

	# --- Dig in ---
	var trooper := _unit("Heavy Troopers")
	if trooper != null:
		_fresh(1)
		battle._select(trooper)
		battle._do_dig_in()
		await get_tree().create_timer(0.2).timeout
		await _wait_idle()
		_check("dig in sets cover", trooper.dug_in)

	# --- Victory: knock out all of Blue ---
	for unit: Node3D in battle.units.duplicate():
		if unit.team == 0 and is_instance_valid(unit):
			unit.a = 0
			await unit.destroy()
	await get_tree().create_timer(0.5).timeout
	_check("victory detected", battle._check_victory() and battle.game_over)
	assert_int(checks).override_failure_message("only %d checks ran, at least %d expected" % [checks, EXPECTED_MIN_CHECKS]).is_greater_equal(EXPECTED_MIN_CHECKS)
