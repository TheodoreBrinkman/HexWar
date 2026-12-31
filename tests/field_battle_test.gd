extends GdUnitTestSuite
## Plays the actions of the height-map battle (game/field/field_battle.gd) through its real code: deployment, a path
## move, the move limit, facing, a shot with hit allocation, charge, close combat, guard, reload, jump and the turn flow.
## Every case starts from the same fresh, seeded battle (before_test), so each can run on its own.

const TurnPhase = preload("res://game/battle/turn_phase.gd")
const TABLE_SEED := 20261224 # a fixed table and dice, so the scenario never depends on luck
const DICE_SEED := 77

var _battle: Node3D
var _running := true


func before_test() -> void:
	_running = true
	Mods.set_active([])
	SceneRouter.setup.forces = []
	SceneRouter.setup.field_layout = {"preset": "flat", "seed": 1, "width": 540.0, "depth": 360.0, "cell": 2.0, "pieces": [
		{"id": "hill_small", "x": 270.0, "z": 180.0, "yaw": 0.0}]}
	_battle = (load("res://game/field/field_battle.tscn") as PackedScene).instantiate()
	seed(TABLE_SEED) # the battle takes its deployment seed from the global generator: the same table every run
	add_child(_battle)
	_battle.rng.seed = DICE_SEED # and the dice come out the same too
	_auto_answer()
	await _frames(3)


func after_test() -> void:
	_running = false
	if is_instance_valid(_battle):
		_battle.queue_free()
	Mods.use_local()
	SceneRouter.setup.field_layout = {}
	await await_idle_frame()


func _check(label: String, ok: bool, detail: String = "") -> void:
	assert_bool(ok).override_failure_message("%s%s" % [label, "" if detail == "" else " -> " + detail]).is_true()


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


## Answers every dice / hit prompt with "auto" so the battle never waits for a click.
func _auto_answer() -> void:
	while _running:
		await get_tree().process_frame
		if is_instance_valid(_battle) and _battle.ui.is_asking():
			_battle.ui.prompt_answered.emit("auto")


## Waits until the battle is not animating; answers the facing step.
func _idle() -> void:
	await _frames(2)
	for i in 2500:
		await get_tree().process_frame
		if _battle._phase == TurnPhase.Phase.PICK_FACING:
			_battle._finish_facing(false)
		elif not _battle.busy:
			return


func _xz(node: Node3D) -> Vector2:
	return Vector2(node.position.x, node.position.z)


func _enabled(unit: Node3D, id: String) -> bool:
	for entry: Dictionary in _battle._actions_for(unit):
		if entry["id"] == id:
			return bool(entry["enabled"])
	return false


## The first element of a team that is still in the fight (and, when `mover`, can move at all).
func _first(team: int, mover := false, not_this: Node3D = null) -> Node3D:
	for u in _battle.units:
		if u.team == team and not u.is_out() and u != not_this and (not mover or u.m > 0):
			return u
	return null


## Is this path error one of the traffic rules (another element in the way) rather than a length or terrain problem?
func _is_traffic_rule(message: String) -> bool:
	return message.begins_with("Another element") or message.begins_with("An enemy element") or message.begins_with("A move can't end")


## Puts two opposing units on open ground `gap` metres apart with fresh tokens, `a` to move.
func _stage(a: Node3D, e: Node3D, gap: float) -> void:
	var b := _battle
	b._select(null)
	b.busy = false
	b.acting = null
	for u in b.units:
		u.tokens = 2
		u.activated = false
		u.guarding = false
		u.locked_with = null
	a.position = b.map.standing_position(Vector2(300.0, 40.0), a.fly_height)
	e.position = b.map.standing_position(Vector2(300.0 + gap, 40.0), e.fly_height)
	a.face_toward(e.position)
	e.face_toward(a.position)
	b.active_team = a.team


# --- Deployment ---------------------------------------------------------------------------------------
func test_both_forces_deploy_on_the_table() -> void:
	var b := _battle
	var forces := SceneRouter.setup.current_forces()
	_check("every unit of both forces is on the table", b.units.size() == int(forces[0].size()) + int(forces[1].size()), "%d units" % b.units.size())
	var spread_ok := true
	var ground_ok := true
	for u in b.units:
		ground_ok = ground_ok and absf(u.position.y - (b.map.ground_height(u.position.x, u.position.z) + u.fly_height)) < 0.01
		for v in b.units:
			if u != v and _xz(u).distance_to(_xz(v)) < b.MIN_GAP:
				spread_ok = false
	_check("units stand on the ground", ground_ok)
	_check("no two units overlap", spread_ok)
	var west := 0
	for u in b.units:
		if u.team == 0 and u.position.x < 270.0:
			west += 1
	_check("force 0 deploys on the west half", west == int(forces[0].size()), "%d" % west)


# --- Moving -------------------------------------------------------------------------------------------
func test_a_drawn_path_is_walked_and_costs_one_action() -> void:
	var b := _battle
	var unit = b._ready_units(b.active_team)[0]
	b._select(unit)
	b._on_action("cautious")
	_check("arming a move starts a path at the unit", b._phase == TurnPhase.Phase.PICK_PATH and b.path.points.size() == 1)
	var start := _xz(unit)
	var toward := (Vector2(270.0, 180.0) - start).normalized()
	var goal := start + toward * 15.0
	b._on_click(b.map.ground_position(goal))
	_check("a clicked point extends the path", b.path.points.size() == 2)
	b._on_click(Vector3(-50.0, 0.0, -50.0))
	_check("a point off the table is refused", b.path.points.size() == 2)
	var before_pos: Vector3 = unit.position
	b._confirm_path()
	await _idle()
	_check("the unit walked to the end of the path", _xz(unit).distance_to(goal) < 0.5, str(unit.position))
	_check("a move costs one action token", unit.tokens == 1, "%d" % unit.tokens)
	_check("the unit ended on the ground", absf(unit.position.y - (b.map.ground_height(unit.position.x, unit.position.z) + unit.fly_height)) < 0.5)
	_check("it moved", before_pos.distance_to(unit.position) > 5.0)


func test_a_click_beyond_the_allowance_is_cut_back_to_the_limit() -> void:
	var b := _battle
	var unit = b._ready_units(b.active_team)[0]
	var far := Vector2(1.0 if unit.position.x < 270.0 else -1.0, 0.0) * 250.0
	b._select(unit)
	b._on_action("cautious")
	b._on_click(b.map.ground_position(_xz(unit) + far))
	var limit_m := float(b._allowance(unit, b.path.measure())) * Rules.METERS_PER_INCH
	var reached := float(b.path.measure()["length_m"])
	_check("a click beyond the allowance is shortened to the limit", b.path.points.size() == 2 and absf(reached - limit_m) <= 0.1 and b._length_in(b.path.measure()) <= b._allowance(unit, b.path.measure()) and str(b._message).begins_with("Shortened"), "%s, %.1f of %.1f m" % [str(b._message), reached, limit_m])
	_check("the shortened path can be walked, and nothing is spent until it is", b._path_error(unit) == "" and not b.busy and unit.tokens == 2, b._path_error(unit))
	var heading: Vector2 = (b.path.points[1] - b.path.points[0]).normalized()
	var shrunk_before: bool = b._reach != null and b._reach.band_at(b.path.points[1] + heading * 20.0) == 0 and b._reach.band_at(b.path.points[0]) == 0
	_check("the shading has shrunk to what is left from the last point", b._reach != null and b._reach_key != "" and shrunk_before, "key %s" % b._reach_key)
	b._on_click(b.map.ground_position(_xz(unit) + far))
	_check("no more movement once the allowance is used up", b.path.points.size() == 2 and str(b._message).begins_with("No movement left"), str(b._message))


func test_a_far_click_is_legal_for_every_element_and_action() -> void:
	# Every element, every walked action: a far click ends exactly at the limit and the path is legal (it can be walked).
	var b := _battle
	var sweep_bad := PackedStringArray()
	for u in b.units:
		if u.team != b.active_team or u.is_out() or u.m <= 0:
			continue
		var combos := []
		for name_of_action in ["cautious", "patrol", "rapid", "jump", "move_shoot"]:
			for angle_step in 5:
				combos.append([name_of_action, 0.37 + angle_step * 1.31 + u.get_index() * 0.53])
		for combo in combos:
			var act: String = combo[0]
			var heading_angle: float = combo[1]
			b._select(u)
			b.action = ""
			b._on_action(act)
			if b.path == null:
				continue
			b._on_click(b.map.ground_position(_xz(u) + Vector2(cos(heading_angle), sin(heading_angle)) * (30.0 + 35.0 * fposmod(heading_angle, 3.0))))
			if b.path.points.size() < 2:
				continue # blocked at the start (a house next to it)
			var info: Dictionary = b.path.measure()
			var exact: float = float(info["length_m"])
			if act == "jump":
				exact = (b.path.points[0] as Vector2).distance_to(b.path.points[b.path.points.size() - 1])
			# What Enter sends (corners in tenths of a metre) must rebuild a path that is still legal.
			var again := FieldPath.new(b.map, b.path.max_slope_deg)
			again.add_point(_xz(u))
			for k in range(1, b.path.points.size()):
				var corner: Vector2 = b.path.points[k]
				again.add_point(Vector2(roundi(corner.x * 10.0), roundi(corner.y * 10.0)) * 0.1)
			var saved_path = b.path
			b.path = again
			var replay_error: String = b._path_error(u)
			b.path = saved_path
			# A far click can legitimately end on top of another element (or run into an enemy); that is the
			# traffic rule doing its job, not a length problem, so only the limit and the replay are held to account.
			if replay_error != "" and not _is_traffic_rule(replay_error):
				sweep_bad.append("%s %s: after sending, %s" % [u.display_name, act, replay_error])
			if exact > float(b._allowance(u, info)) * Rules.METERS_PER_INCH or b._length_in(info) > b._allowance(u, info) or (b._path_error(u) != "" and not _is_traffic_rule(b._path_error(u))):
				sweep_bad.append("%s %s: %d / %d in, %s" % [u.display_name, act, b._length_in(info), b._allowance(u, info), b._path_error(u)])
		b._on_action(b.action) # disarm
	_check("a far click is legal for every element and action", sweep_bad.is_empty(), ", ".join(sweep_bad))


# --- Shooting -----------------------------------------------------------------------------------------
func test_a_shot_on_open_ground_uses_an_action() -> void:
	# An enemy 45 m in front of the shooter on open ground.
	var b := _battle
	var unit = b._ready_units(b.active_team)[0]
	var enemy := _first(1 - unit.team)
	var spot := Vector2(unit.position.x + unit.forward().x * 45.0, unit.position.z + unit.forward().z * 45.0)
	enemy.position = b.map.standing_position(spot, enemy.fly_height)
	enemy.face_toward(unit.position)
	var assess: Dictionary = FieldTargeting.assess(b.map, unit, enemy)
	_check("an enemy in front on open ground can be shot", assess["ok"], str(assess))
	if assess["ok"]:
		_check("range is measured in inches", int(assess["range_in"]) == maxi(Rules.meters_to_inches(45.0) - 1, 0), str(assess["range_in"]))
	var behind := FieldTargeting.assess(b.map, enemy, unit)
	_check("the same enemy faces back, so the shot is mutual", behind["ok"], str(behind))
	var tokens_before: int = unit.tokens
	b._select(unit)
	b._on_action("shoot")
	_check("arming a shot shows the targets", b._phase == TurnPhase.Phase.PICK_TARGET)
	b._on_click(b.map.ground_position(spot))
	await _idle()
	_check("the shot used an action token", unit.tokens == tokens_before - 1, "%d of %d" % [unit.tokens, tokens_before])


# --- Charge and close combat --------------------------------------------------------------------------
func test_a_charge_needs_a_target_in_reach_and_spends_an_action() -> void:
	var b := _battle
	var a := _first(0, true)
	var e := _first(1)
	_stage(a, e, 40.0)
	_check("a charge needs a target in reach", b._charge_plan(a, e).size() > 0 or a.m < 3, "m=%d" % a.m)
	_stage(a, e, 14.0)
	var plan: Dictionary = b._charge_plan(a, e)
	_check("a charge on a near enemy is possible", not plan.is_empty())
	_stage(a, e, 3.0)
	_check("no charge when already in contact", b._charge_plan(a, e).is_empty())

	_stage(a, e, 14.0)
	b._select(a)
	b._on_action("charge")
	_check("arming a charge shows the targets", b._phase == TurnPhase.Phase.PICK_TARGET and b.action == "charge")
	b._on_click(b.map.ground_position(Vector2(314.0, 40.0)))
	await _idle()
	_check("a charge spends an action and the defender reacts", a.tokens == 1 and (not is_instance_valid(e) or e.is_out() or e.tokens == 1), "a=%d" % a.tokens)


func test_locked_elements_strike_or_break_off_instead_of_moving_or_shooting() -> void:
	var b := _battle
	var a2 := _first(0)
	var e2 := _first(1)
	_stage(a2, e2, 7.0)
	a2.locked_with = e2
	e2.locked_with = a2
	_check("a locked element can strike", _enabled(a2, "strike") and _enabled(a2, "breakoff"))
	_check("a locked element can't move or shoot", not _enabled(a2, "patrol") and not _enabled(a2, "shoot"))
	_check("locked elements can't be shot at", not FieldTargeting.assess(b.map, a2, e2)["ok"])
	b._select(a2)
	b._on_action("strike")
	await _idle()
	_check("a strike spends an action", not is_instance_valid(a2) or a2.is_out() or a2.tokens == 1)


# --- Guard, reload, jump ------------------------------------------------------------------------------
func test_guard_takes_the_last_token_only() -> void:
	var b := _battle
	var g := _first(1)
	var m := _first(0)
	_stage(m, g, 60.0)
	b.active_team = g.team
	g.tokens = 1
	_check("guard is offered with one token left", _enabled(g, "guard"))
	g.tokens = 2
	_check("guard is not offered with two tokens", not _enabled(g, "guard"))
	g.tokens = 1
	b.active_team = g.team
	b._select(g)
	b._on_action("guard")
	await _idle()
	_check("guarding sets the flag and uses the token", g.guarding and g.tokens == 0)


func test_reload_costs_an_action() -> void:
	var b := _battle
	var g := _first(1)
	var r := _first(0)
	_stage(r, g, 60.0)
	r.jets_ready = false
	b.active_team = r.team
	b._select(r)
	b._do_simple("reload")
	await _idle()
	_check("reload costs an action", r.tokens == 1 or not is_instance_valid(r), "%d" % r.tokens)


func test_a_jump_is_one_straight_leap_that_spends_the_jets() -> void:
	# A straight leap over a hill, M inches at most.
	var b := _battle
	var g := _first(1)
	var r := _first(0)
	_stage(r, g, 60.0)
	r.jets_ready = true
	b.active_team = r.team
	b._select(r)
	b.action = "jump"
	b._arm()
	_check("arming a jump starts a path", b._phase == TurnPhase.Phase.PICK_PATH and b.path != null)
	var leap := Vector2(1.0, 0.0) * minf(float(r.m), 3.0) * Rules.METERS_PER_INCH * 0.8
	b._on_click(b.map.ground_position(_xz(r) + leap))
	b._on_click(b.map.ground_position(_xz(r) + leap * 1.1))
	_check("a jump is one straight line (a new click replaces the end)", b.path.points.size() == 2)
	b._confirm_path()
	await _idle()
	_check("a jump spends the action and the jets", r.tokens == 1 and not r.jets_ready, "tokens %d jets %s" % [r.tokens, str(r.jets_ready)])


# --- Line of sight, turn flow, victory ----------------------------------------------------------------
func test_a_house_between_two_points_blocks_the_line() -> void:
	var table: FieldMap = auto_free(FieldMap.new())
	add_child(table)
	table.generate("flat", 1)
	table.add_piece("house", Vector2(100.0, 100.0))
	var los := FieldLOS.check(table, Vector3(60.0, 4.0, 100.0), Vector3(140.0, 4.0, 100.0))
	_check("a house between two points blocks the line", not los["los"], str(los))


func test_a_new_turn_begins_when_nobody_has_tokens_left() -> void:
	var b := _battle
	var turn_before: int = b.turn_number
	for u in b.units:
		u.tokens = 0
	b._advance()
	_check("when nobody has tokens left a new turn begins", b.turn_number == turn_before + 1, "%d" % b.turn_number)
	_check("the new turn gives every element its tokens back", b.units.all(func(u: Node3D) -> bool: return u.tokens > 0 or u.is_out()))


func test_knocking_out_a_whole_force_ends_the_battle() -> void:
	var b := _battle
	for u in b.units.duplicate():
		if u.team == 1:
			u.a = 0
			u.damage_taken = 12
	b._check_victory()
	_check("knocking out a whole force ends the battle", b.game_over)
