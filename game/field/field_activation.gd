extends RefCounted
## Carries out one activation of an element on the height-map table: spending the token, walking or leaping a path, the
## facing step, the Move & Shoot target pick and the simple actions (Guard, Reload, Dig In, Do Nothing). Attacks are
## FieldCombat's job. The state (busy, acting, phase, path...) lives on the battle, which this component drives.

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")

var b: Node3D # the FieldBattle
var map: FieldMap:
	get: return b.map
var ui: BattleUI:
	get: return b.ui


func _init(battle: Node3D) -> void:
	b = battle


func begin_action(unit: Unit, token_cost: int = 1) -> void:
	b.busy = true
	ui.set_input_locked(true)
	b.acting = unit
	unit.activated = true
	unit.spend_token(token_cost)
	b.action = ""
	b._phase = TurnPhase.Phase.IDLE
	b.path = null
	b._message = ""
	b._view.clear()


func end_action(unit: Unit, cautious: bool = false, seen: Array = [], react: bool = true) -> void:
	if react and is_instance_valid(unit) and not unit.is_out():
		await b._combat.run_reactions(unit, seen if not seen.is_empty() else [unit.position])
	if is_instance_valid(unit):
		if not cautious and not unit.guarding:
			unit.alert_now = false
		unit.refresh()
	b.busy = false
	ui.set_input_locked(false)
	if b._check_victory():
		b._select(null)
		return
	if not is_instance_valid(unit) or unit.is_out() or unit.tokens <= 0:
		if is_instance_valid(unit):
			unit.tokens = 0
			unit.refresh()
		b._advance()
		return
	b._select(unit)


func do_move(unit: Unit, info: Dictionary) -> void:
	var action: String = b.action
	var mode: String = b._move_mode()
	var shoot_after := action == "move_shoot"
	var jump := action == "jump"
	var layer: int = b._layer_of(unit, info)
	var inches: int = b._length_in(info)
	var line = b.path.polyline(b.WALK_STEP)
	var end_xz: Vector2 = b.path.points[b.path.points.size() - 1] # read before begin_action clears the path
	var seen: Array = []
	for p: Vector3 in line:
		seen.append(p + Vector3.UP * unit.fly_height)
	begin_action(unit)
	var points: Array[Vector3] = []
	for i in range(1, line.size()):
		points.append(line[i] + Vector3.UP * unit.fly_height)
	unit.dug_in = false
	b._rig.follow = unit
	if jump:
		await unit.jump_to(map.standing_position(end_xz, unit.fly_height))
		unit.jets_ready = false
		ui.log_message("%s jumps, %d inches. Jump jets spent." % [unit.display_name, inches])
	else:
		await unit.move_along(points)
		ui.log_message("%s moves (%s), %d inches." % [unit.display_name, mode, inches])
	var terrain := MoveRules.terrain_hits(layer, mode, inches, b.rng)
	if int(terrain["hits"]) > 0:
		ui.log_message("Rough going: %s rolls %d on a D12 (less than the %d moved) and takes a hit." % [unit.display_name, terrain["die"], inches])
		await b._combat.allocate(unit, int(terrain["hits"]), 0, null, "[b]%s[/b] is hit by the terrain." % unit.display_name)
		await b._combat.finish_damage(unit)
	if mode == "cautious" and is_instance_valid(unit):
		unit.alert_now = true
	if is_instance_valid(unit) and not unit.is_out():
		await choose_facing(unit)
		if shoot_after:
			var target: Unit = await pick_shot_target(unit)
			if target != null and is_instance_valid(target) and not target.is_destroyed():
				await b._combat.resolve_shot(unit, target, ceili(unit.f / 2.0), "Move & Shoot")
			else:
				ui.log_message("%s holds fire." % unit.display_name)
	await end_action(unit, mode == "cautious", seen, not shoot_after)


func choose_facing(unit: Unit) -> void:
	if b.game_over or not is_instance_valid(unit) or unit.is_out():
		return
	b._facing_unit = unit
	b._facing_original = unit.rotation.y
	b._phase = TurnPhase.Phase.PICK_FACING
	b._view.clear_lines()
	b._refresh_ui()
	b._facing_choice.begin()
	await b._facing_choice.wait()
	b._phase = TurnPhase.Phase.IDLE
	b._facing_unit = null


func finish_facing(restore: bool) -> void:
	if b._facing_unit == null:
		return
	if restore and is_instance_valid(b._facing_unit):
		b._facing_unit.rotation.y = b._facing_original
	b._facing_choice.resolve()


func pick_shot_target(unit: Unit) -> Unit:
	var targets: Array = b._shot_targets(unit)
	if targets.is_empty():
		ui.notify("%s has no target in sight." % unit.display_name, "warn")
		return null
	b._target_choice.begin()
	b._phase = TurnPhase.Phase.PICK_SHOT
	b._refresh_ui()
	var picked: Unit = await b._target_choice.wait()
	b._phase = TurnPhase.Phase.IDLE
	b._view.clear_lines()
	return picked


func do_simple(id: String) -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	if id == "guard":
		unit.guarding = true
		ui.log_message("%s goes on guard." % unit.display_name)
		await end_action(unit, false, [], false)
	elif id == "reload":
		var dice := Dice.roll(unit.d, b.rng)
		var ok := false
		for die in dice:
			if die > unit.damage_taken:
				ok = true
		ui.log_message("%s reloads: D%d rolled %s against Damage %d - %s." % [unit.display_name, unit.d, str(dice), unit.damage_taken, "jump jets recharged" if ok else "failed"])
		if ok:
			unit.jets_ready = true
		await end_action(unit)
	elif id == "dig_in":
		unit.dug_in = true
		ui.log_message("%s digs in (+3 cover until it moves)." % unit.display_name)
		await end_action(unit)
	elif unit.unit_type == "aircraft":
		ui.log_message("%s hovers." % unit.display_name)
		unit.alert_now = true
		await end_action(unit, true)
	else:
		ui.log_message("%s does nothing." % unit.display_name)
		await end_action(unit)
