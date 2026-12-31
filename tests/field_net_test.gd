extends GdUnitTestSuite
## Network play on the height-map table without a network: the battle is put in online mode (Net.phase = BATTLE) and fed the
## ordered decision stream by hand. Run A makes decisions (every one is recorded as it enters the stream); run B is a
## fresh battle with the same seed that is given only the recorded stream. Both must end in exactly the same state, which
## is what keeps every machine of a real game identical.

const TurnPhase = preload("res://game/battle/turn_phase.gd")
const MAX_DECISIONS := 14
const EXPECTED_CHECKS := 6 # fewer checks means the script stopped early

var _record: Array = []
var _recording := true
var _checks := 0


func before_test() -> void:
	_record = []
	_recording = true
	_checks = 0
	Mods.set_active([])
	SceneRouter.setup.forces = []
	var forces: Array = SceneRouter.setup.current_forces()
	SceneRouter.setup.forces = forces.duplicate(true)
	SceneRouter.setup.field_layout = {"preset": "rolling", "seed": 7, "width": 540.0, "depth": 360.0, "cell": 2.0, "pieces": [
		{"id": "hill_small", "x": 270.0, "z": 180.0, "yaw": 0.0}, {"id": "wood", "x": 200.0, "z": 100.0, "yaw": 0.0}]}
	Engine.time_scale = 6.0


func after_test() -> void:
	Engine.time_scale = 1.0
	Net.phase = Net.Phase.OFFLINE
	Net._inbox.clear()
	Mods.use_local()
	SceneRouter.setup.field_layout = {}


func _check(ok: bool, what: String) -> void:
	_checks += 1
	assert_bool(ok).override_failure_message(what).is_true()


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _push(team: int, kind: String, args: Array) -> void:
	var item := {"team": team, "kind": kind, "args": args}
	Net._inbox.append(item)
	if _recording:
		_record.append(item.duplicate(true))


func _start_battle() -> Node3D:
	Net._inbox.clear()
	Net.phase = Net.Phase.BATTLE
	Net.game_seed = 424242
	var battle: Node3D = (load("res://game/field/field_battle.tscn") as PackedScene).instantiate()
	add_child(battle)
	await _frames(3)
	return battle


func _state(b: Node3D) -> String:
	var list: Array = b.units.duplicate()
	list.sort_custom(func(x: Node3D, y: Node3D) -> bool: return x.fid < y.fid)
	var parts := PackedStringArray()
	for u: Node3D in list:
		parts.append("%d:%.2f,%.2f:%d:%d:%d" % [u.fid, u.position.x, u.position.z, u.tokens, u.damage_taken, int(u.guarding)])
	parts.append("turn %d team %d rng %d over %s" % [b.turn_number, b.active_team, b.rng.state, str(b.game_over)])
	return " | ".join(parts)


## Waits until every queued decision has been applied and nothing is animating.
func _settle(b: Node3D, limit: int = 6000) -> bool:
	var quiet := 0
	for i in limit:
		await get_tree().process_frame
		if not Net.has_input() and not b.busy and not TurnPhase.is_mid_action(b._phase) and not b.ui.is_asking():
			quiet += 1
			if quiet > 5:
				return true
		else:
			quiet = 0
	return false


## One decision for the side to move, chosen from the battle's own state.
func _decide(b: Node3D, picker: RandomNumberGenerator) -> void:
	var team: int = b.active_team
	var ready: Array = b._ready_units(team)
	if ready.is_empty():
		return
	var unit: Node3D = ready[picker.randi() % ready.size()]
	var enemies: Array = b.units.filter(func(u: Node3D) -> bool: return u.team != team and not u.is_out())
	if enemies.is_empty():
		return
	var nearest: Node3D = enemies[0]
	for e: Node3D in enemies:
		if Vector2(e.position.x - unit.position.x, e.position.z - unit.position.z).length() < Vector2(nearest.position.x - unit.position.x, nearest.position.z - unit.position.z).length():
			nearest = e
	var roll := picker.randi() % 4
	var enabled: Dictionary = {}
	for entry: Dictionary in b._actions_for(unit):
		enabled[entry["id"]] = entry["enabled"]
	var shootable: Array = b._shot_targets(unit)
	if roll == 0 and enabled.get("shoot", false) and not shootable.is_empty():
		_push(team, "do", [unit.fid, "shoot", shootable[0].fid, []])
	elif roll == 1 and enabled.get("patrol", false):
		var toward := Vector2(nearest.position.x - unit.position.x, nearest.position.z - unit.position.z).normalized()
		var mid := Vector2(unit.position.x, unit.position.z) + toward * 14.0
		var end := Vector2(unit.position.x, unit.position.z) + toward * 26.0
		_push(team, "do", [unit.fid, "patrol", -1, [Vector2i(roundi(mid.x * 10.0), roundi(mid.y * 10.0)), Vector2i(roundi(end.x * 10.0), roundi(end.y * 10.0))]])
	elif roll == 2 and enabled.get("guard", false):
		_push(team, "do", [unit.fid, "guard", -1, []])
	elif roll == 3 and enabled.get("charge", false) and not b._charge_plan(unit, nearest).is_empty():
		_push(team, "do", [unit.fid, "charge", nearest.fid, []])
	else:
		_push(team, "do", [unit.fid, "nothing", -1, []])


func test_two_runs_of_the_same_stream_end_in_the_same_state() -> void:
	# Run A: decisions made from the battle's state, each recorded as it enters the stream.
	_recording = true
	var a := await _start_battle()
	var picker := RandomNumberGenerator.new()
	picker.seed = 99
	var decisions := 0
	var frames := 0
	while decisions < MAX_DECISIONS and not a.game_over and frames < 20000:
		frames += 1
		await get_tree().process_frame
		if Net.has_input():
			continue
		if a.ui.is_asking():
			_push(a.ui.prompt_team(), "prompt", ["auto"])
		elif a._phase == TurnPhase.Phase.PICK_FACING:
			_push(a._facing_unit.team, "face", ["keep", Vector2i.ZERO])
		elif a._phase == TurnPhase.Phase.PICK_SHOT:
			var choices: Array = a._shot_targets(a.acting)
			_push(a.acting.team, "target", [choices[0].fid if not choices.is_empty() else -1])
		elif not a.busy:
			_decide(a, picker)
			decisions += 1
	var settled: bool = await _settle(a)
	_check(settled and decisions >= MAX_DECISIONS or a.game_over, "run A made %d decisions and settled (settled %s)" % [decisions, str(settled)])
	var state_a := _state(a)
	var moved := 0
	for item in _record:
		if item["kind"] == "do":
			moved += 1
	_check(_record.size() >= MAX_DECISIONS, "the stream held %d decisions" % _record.size())
	_check(moved > 0 and (a.turn_number > 1 or a.units.any(func(u: Node3D) -> bool: return u.tokens < 2)), "the battle progressed (units moved or acted)")
	a.queue_free()
	await _frames(3)

	# Run B: a fresh battle fed only the recorded stream, all at once: the battle's own gating applies each item when ready.
	_recording = false
	var b := await _start_battle()
	for item: Dictionary in _record:
		Net._inbox.append(item.duplicate(true))
	var settled_b: bool = await _settle(b, 20000)
	_check(settled_b and not Net.has_input(), "run B applied the whole recorded stream (left %d)" % Net._inbox.size())
	var state_b := _state(b)
	assert_str(state_b).override_failure_message("both runs must end in exactly the same state").is_equal(state_a)
	_checks += 1

	# Bad decisions are dropped, not applied: wrong team, unknown unit, impossible path.
	var before := _state(b)
	var active: int = b.active_team
	var mine: Node3D = b._ready_units(active)[0] if not b._ready_units(active).is_empty() else null
	if mine != null:
		_push(1 - active, "do", [mine.fid, "nothing", -1, []])
		_push(active, "do", [9999, "nothing", -1, []])
		_push(active, "do", [mine.fid, "patrol", -1, [Vector2i(-500, -500)]])
		_push(active, "do", [mine.fid, "patrol", -1, [Vector2i(99999, 99999)]])
		await _settle(b)
		_check(_state(b) == before and not Net.has_input(), "wrong-team, unknown-unit and impossible-path decisions change nothing")
	# A seat leaving removes its elements at that point of the stream; with one force left the battle is over.
	_push(1, "left", ["Gone"])
	await _settle(b)
	_check(not b.units.any(func(u: Node3D) -> bool: return u.team == 1) and b.game_over, "a player leaving removes their elements and ends a two-player battle")
	b.queue_free()
	assert_int(_checks).override_failure_message("the whole script ran (%d checks, at least %d)" % [_checks, EXPECTED_CHECKS]).is_greater_equal(EXPECTED_CHECKS)
