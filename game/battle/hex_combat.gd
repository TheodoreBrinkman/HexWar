extends "res://game/battle/battle_combat_base.gd"
## Everything that happens to an element after it commits to an attack on the hex table: shooting, Guard reactions,
## charges, close combat and the step away after a break-off. HexBattle keeps the turn flow, the input and the choice of
## WHAT to do; this component resolves it. Hit allocation, the damage aftermath and the Combat Roll are BattleDamage
## (shared with the height-map battle). It works on the battle it is given (`b`).

const HexGrid = preload("res://game/hex/hex_grid.gd")
const HexMap = preload("res://game/hex/hex_map.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")

var map: Node3D:
	get: return b.map
var unit_at: Dictionary:
	get: return b.unit_at


func _finish_plain(unit: Unit) -> void:
	await b._end_action(unit, [], false)


# --- Shooting ----------------------------------------------------------------------------------
func do_shoot(target: Unit, aimed: bool) -> void:
	var unit: Unit = b.selected
	b._begin_action(unit, 2 if aimed else 1)
	if aimed:
		# The enemy may react to the aiming element BEFORE the aimed attack takes place.
		await run_reactions(unit, [unit.hex])
		if not is_instance_valid(unit) or unit.is_out() or not is_instance_valid(target):
			await b._end_action(unit, [], false)
			return
	await resolve_shot(unit, target, unit.f + (1 if aimed else 0), "Aimed shot" if aimed else "Shoot")
	await b._end_action(unit, [unit.hex] if is_instance_valid(unit) else [], not aimed)


## One shooting attack: range check, attack roll vs defence roll, grouping into hits, damage.
func resolve_shot(attacker: Unit, target: Unit, dice: int, label: String) -> void:
	dice = ceili(dice * BattleEnv.firepower_multiplier()) # gale: Firepower halved, rounded up
	var assess := Targeting.assess(map, attacker, target)
	if not assess["ok"]:
		ui.log_message("%s's %s at %s is lost: %s." % [attacker.display_name, label.to_lower(), target.display_name, str(assess["reason"]).to_lower()])
		return
	var result := Combat.shoot(dice, int(assess["defence_dice"]), int(assess["effective"]), rng, int(assess["explode_at"]))
	await _fire_effect(attacker, target)
	var text := "[b]%s[/b]\n%s" % [label, Combat.describe_shot(result, attacker.display_name, target.display_name, dice, int(assess["defence_dice"]))]
	ui.log_message(text)
	var burn_hex: Vector2i = target.hex
	var incendiary := int(result["hits"]) > 0 and Fire.is_incendiary(attacker)
	await damage.apply_hits(attacker, target, int(result["hits"]), int(result["crits"]), text)
	if incendiary and Fire.ignite(map, burn_hex):
		ui.log_message("[b]%s sets the %s alight![/b]" % [attacker.display_name if is_instance_valid(attacker) else "The attacker", str(map.info(burn_hex)["name"]).to_lower()])
		b._sync_fire_visuals()


## Guard reactions: after an action, each opposing element on Guard that saw the active element
## at any point may shoot at it.
func run_reactions(active: Unit, seen_hexes: Array) -> void:
	for guard: Unit in units.duplicate():
		if not is_instance_valid(active) or active.is_out():
			return
		if not is_instance_valid(guard) or guard.team == active.team or not guard.guarding:
			continue
		if guard.is_out() or guard.in_close_combat():
			continue
		var saw := false
		for h: Vector2i in seen_hexes:
			var point: Vector3 = map.standing_position(h, active.fly_height)
			if guard.sees(point) and LineOfSight.check_at(map, guard.hex, guard, h, active)["los"]:
				saw = true
				break
		if not saw:
			continue
		var assess := Targeting.assess(map, guard, active)
		if await ask_reaction(guard, active, assess):
			guard.guarding = false
			guard.refresh()
			await resolve_shot(guard, active, guard.f, "Reaction shot")


# --- Charge and close combat ------------------------------------------------------------------------
func do_charge(target: Unit) -> void:
	var unit: Unit = b.selected
	var plan := MoveRules.charge_path(map, unit, target, unit_at)
	b._begin_action(unit)
	if plan.is_empty():
		ui.notify("%s's charge fails." % unit.display_name, "warn")
		await b._end_action(unit)
		return
	ui.log_message("%s charges %s (%s move, %d hex)." % [unit.display_name, target.display_name, plan["mode"], plan["dist"]])
	var start: Vector2i = unit.hex
	var unseen := not target.sees(unit.position)
	# Guards (the target included) may shoot at the charger before it arrives.
	await run_reactions(unit, [start])
	if not is_instance_valid(unit) or unit.is_out() or not is_instance_valid(target) or target.is_destroyed():
		await b._end_action(unit, [], false)
		return
	var counter := target.guarding and not target.in_close_combat()
	var passive := spend_defence(target, counter) # a counter-charge uses the Guard token
	var points: Array[Vector3] = []
	var path: Array = plan["path"]
	for step: Vector2i in path:
		points.append(map.standing_position(step, unit.fly_height))
	unit_at.erase(unit.hex)
	if not points.is_empty():
		await unit.move_along(points)
		unit.hex = path.back()
	unit_at[unit.hex] = unit
	unit.dug_in = false
	unit.face_toward(target.position)
	target.face_toward(unit.position)
	var terrain := MoveRules.terrain_hits(int(plan["layer"]), str(plan["mode"]), int(plan["dist"]), rng)
	if terrain["hits"] > 0:
		await damage.allocate(unit, int(terrain["hits"]), 0, null, "[b]%s[/b] is hit by the terrain." % unit.display_name)
		await damage.finish_damage(unit)
	if is_instance_valid(unit) and not unit.is_out():
		var a_class := Targeting.combat_class(unit, true, false, int(plan["dist"]), unseen)
		var b_class := Targeting.combat_class(target, counter, true, int(plan["dist"]) if counter else 0, false)
		await damage.resolve_combat(unit, target, a_class, b_class, passive, "Counter-charge" if counter else "Charge")
	await b._end_action(unit, [], false)


## Moves an element up to `steps` hexes directly away from `from` onto free, enterable ground.
func step_away(unit: Unit, from: Unit, steps: int = 1) -> void:
	if not is_instance_valid(unit) or not is_instance_valid(from):
		return
	for _s in steps:
		var best := HexMap.INVALID
		var best_distance := HexGrid.distance(unit.hex, from.hex)
		for n in HexGrid.neighbors(unit.hex):
			if not map.has_hex(n) or unit_at.has(n):
				continue
			if int(unit.move_profile["grades"][int(map.info(n)["type"])]) == 0:
				continue
			var d := HexGrid.distance(n, from.hex)
			if d > best_distance:
				best = n
				best_distance = d
		if best == HexMap.INVALID:
			return
		var facing := unit.rotation.y
		unit_at.erase(unit.hex)
		await unit.move_along([map.standing_position(best, unit.fly_height)])
		unit.rotation.y = facing
		unit.hex = best
		unit_at[best] = unit


func _fire_effect(from: Unit, to: Unit) -> void:
	var lead := from.aim_and_fire(to.position) # turret traverse + fire clip on asset models
	if lead > 0.0:
		await b.get_tree().create_timer(lead).timeout
	# The projectile's look comes from the firer's "munition" (data/munitions.json; default energy bolt).
	await MunitionFX.fire(b, from.munition, from.position + Vector3(0, from.height_m * 0.6, 0),
			to.position + Vector3(0, to.height_m * 0.5, 0), from.team_color())
