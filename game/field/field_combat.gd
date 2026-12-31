extends "res://game/battle/battle_combat_base.gd"
## Everything that happens to an element after it commits to an attack on the height-map table: shooting, Guard reactions,
## charges, close combat (Strike / Break-off) and the step away after a break-off. FieldBattle keeps the turn flow, the
## input and the choice of WHAT to do; this component resolves it. Hit allocation, the damage aftermath and the Combat
## Roll itself are BattleDamage (shared with the hex battle). It works on the battle it is given (`b`) and reads its
## map, units, ui and dice through it, so the rules and the order of events are exactly what the battle always did.

const MoveRules = preload("res://game/rules/move_rules.gd")

const CONTACT_M := 6.5 # a charge stops this far from its target: bases in contact (under 1 inch), yet not overlapping
const STEP_AWAY_M := 9.0 # a break-off moves the element this far from its opponent (out of contact)

var map: FieldMap:
	get: return b.map


func _finish_plain(unit: Unit) -> void:
	await b._end_action(unit, false, [], false)


# --- Shooting ---------------------------------------------------------------------------------------------
func do_shoot(target: Unit, aimed: bool) -> void:
	var unit: Unit = b.selected
	b._begin_action(unit, 2 if aimed else 1)
	if aimed:
		# The enemy may react to the aiming element BEFORE the aimed attack takes place.
		await run_reactions(unit, [unit.position])
		if not is_instance_valid(unit) or unit.is_out() or not is_instance_valid(target):
			await b._end_action(unit, false, [], false)
			return
	await resolve_shot(unit, target, unit.f + (1 if aimed else 0), "Aimed shot" if aimed else "Shoot")
	await b._end_action(unit, false, [], not aimed)


func resolve_shot(attacker: Unit, target: Unit, dice: int, label: String) -> void:
	dice = ceili(dice * BattleEnv.firepower_multiplier())
	var assess := FieldTargeting.assess(map, attacker, target)
	if not assess["ok"]:
		ui.log_message("%s's %s at %s is lost: %s." % [attacker.display_name, label.to_lower(), target.display_name, str(assess["reason"]).to_lower()])
		return
	var result := Combat.shoot(dice, int(assess["defence_dice"]), int(assess["effective"]), rng, int(assess["explode_at"]))
	await _fire_effect(attacker, target)
	var text := "[b]%s[/b]  (range %d\", cover %d)\n%s" % [label, int(assess["range_in"]), int(assess["cover"]), Combat.describe_shot(result, attacker.display_name, target.display_name, dice, int(assess["defence_dice"]))]
	ui.log_message(text)
	await damage.apply_hits(attacker, target, int(result["hits"]), int(result["crits"]), text)


# --- Guard reactions ---------------------------------------------------------------------------------
## After an action, each opposing element on Guard that saw the active element at any of the `seen` points may shoot at it.
func run_reactions(active: Unit, seen: Array) -> void:
	for guard: Unit in units.duplicate():
		if not is_instance_valid(active) or active.is_out():
			return
		if not is_instance_valid(guard) or guard.team == active.team or not guard.guarding:
			continue
		if guard.is_out() or guard.in_close_combat():
			continue
		var saw := false
		for p: Vector3 in seen:
			var aim := p + Vector3.UP * float(active.height_m) * FieldTargeting.AIM_FRACTION
			if guard.sees(p) and FieldLOS.check(map, FieldTargeting.eye_of(guard), aim)["los"]:
				saw = true
				break
		if not saw:
			continue
		var assess := FieldTargeting.assess(map, guard, active)
		if await ask_reaction(guard, active, assess):
			guard.guarding = false
			guard.refresh()
			await resolve_shot(guard, active, guard.f, "Reaction shot")


# --- Charge and close combat ---------------------------------------------------------------------------
## A charge: a straight run to base contact with `target` ({} when it can't be done).
## Returns {path, info, mode, layer, inches}.
func charge_plan(unit: Unit, target: Unit) -> Dictionary:
	if unit.m <= 0 or target.is_destroyed() or target.in_close_combat() or unit.in_close_combat():
		return {}
	var from: Vector2 = b._xz(unit)
	var to: Vector2 = b._xz(target)
	if from.distance_to(to) <= CONTACT_M:
		return {}
	if not FieldLOS.check(map, FieldTargeting.eye_of(unit), FieldTargeting.aim_of(target))["los"]:
		return {}
	var end := to + (from - to).normalized() * CONTACT_M
	var charge_path := FieldPath.new(map, 89.0 if b._is_flyer(unit) else FieldPath.DEFAULT_MAX_SLOPE)
	charge_path.add_point(from)
	if charge_path.add_point(end) != "":
		return {}
	var info := charge_path.measure()
	var mode := "rapid" if unit.has_ability("rapid") and BattleEnv.allows_rapid() else "patrol"
	var layer: int = b._layer_of(unit, info)
	var inches := int(info["length_inches"])
	if inches > MoveRules.allowance(unit.m, mode, layer):
		return {}
	var line := charge_path.polyline(b.MIN_GAP * 0.5)
	for other: Unit in units:
		if other == unit or other == target or other.is_destroyed():
			continue
		if b._xz(other).distance_to(end) < b.MIN_GAP:
			return {}
		if other.team != unit.team:
			for p: Vector3 in line:
				if b._xz(other).distance_to(Vector2(p.x, p.z)) < b.MIN_GAP * 0.8:
					return {}
	return {"path": charge_path, "info": info, "mode": mode, "layer": layer, "inches": inches}


func charge_targets(unit: Unit) -> Array:
	var out: Array = []
	for other: Unit in units:
		if other.team != unit.team and not other.is_destroyed() and not charge_plan(unit, other).is_empty():
			out.append(other)
	return out


func do_charge(target: Unit) -> void:
	var unit: Unit = b.selected
	var plan := charge_plan(unit, target)
	b._begin_action(unit)
	if plan.is_empty():
		ui.notify("%s's charge fails." % unit.display_name, "warn")
		await b._end_action(unit, false, [], false)
		return
	var charge_path: FieldPath = plan["path"]
	var inches: int = plan["inches"]
	ui.log_message("%s charges %s (%s move, %d inches)." % [unit.display_name, target.display_name, plan["mode"], inches])
	var unseen := not target.sees(unit.position)
	# Guards (the target included) may shoot at the charger before it arrives.
	await run_reactions(unit, [unit.position])
	if not is_instance_valid(unit) or unit.is_out() or not is_instance_valid(target) or target.is_destroyed():
		await b._end_action(unit, false, [], false)
		return
	var counter := target.guarding and not target.in_close_combat()
	var passive := spend_defence(target, counter) # a counter-charge uses the Guard token
	var line := charge_path.polyline(b.WALK_STEP)
	var points: Array[Vector3] = []
	for i in range(1, line.size()):
		points.append(line[i] + Vector3.UP * unit.fly_height)
	b._rig.follow = unit
	unit.dug_in = false
	await unit.move_along(points)
	unit.face_toward(target.position)
	target.face_toward(unit.position)
	var terrain := MoveRules.terrain_hits(int(plan["layer"]), str(plan["mode"]), inches, rng)
	if int(terrain["hits"]) > 0:
		await damage.allocate(unit, int(terrain["hits"]), 0, null, "[b]%s[/b] is hit by the terrain." % unit.display_name)
		await damage.finish_damage(unit)
	if is_instance_valid(unit) and not unit.is_out():
		var a_class := Targeting.combat_class(unit, true, false, inches, unseen)
		var b_class := Targeting.combat_class(target, counter, true, inches if counter else 0, false)
		await damage.resolve_combat(unit, target, a_class, b_class, passive, "Counter-charge" if counter else "Charge")
	await b._end_action(unit, false, [], false)


## The battle and the tests reach these through the component.
func unlock(unit: Unit) -> void:
	damage.unlock(unit)


func allocate(target: Unit, hits: int, crits: int, attacker: Unit, head: String) -> void:
	await damage.allocate(target, hits, crits, attacker, head)


func finish_damage(unit: Unit) -> void:
	await damage.finish_damage(unit)


## Moves an element up to `steps` lengths of STEP_AWAY_M directly away from `from`, onto free, open ground.
func step_away(unit: Unit, from: Unit, steps: int = 1) -> void:
	if not is_instance_valid(unit) or not is_instance_valid(from):
		return
	var checker := FieldPath.new(map)
	for _s in steps:
		var away: Vector2 = (b._xz(unit) - b._xz(from)).normalized()
		if away == Vector2.ZERO:
			away = Vector2.RIGHT
		var best := Vector2.INF
		var best_gap := -1.0
		for turn in [0.0, 0.5, -0.5, 1.0, -1.0]:
			var spot: Vector2 = b._xz(unit) + away.rotated(turn) * STEP_AWAY_M
			if not map.field.in_bounds(spot.x, spot.y) or checker.blocked_by(spot) != "":
				continue
			if map.field.slope_deg_at(spot.x, spot.y) > FieldPath.DEFAULT_MAX_SLOPE and not b._is_flyer(unit):
				continue
			var clear := true
			for other: Unit in units:
				if other != unit and not other.is_destroyed() and b._xz(other).distance_to(spot) < b.MIN_GAP:
					clear = false
					break
			if clear and spot.distance_to(b._xz(from)) > best_gap:
				best = spot
				best_gap = spot.distance_to(b._xz(from))
		if best == Vector2.INF:
			return
		var facing := unit.rotation.y
		await unit.move_along([map.standing_position(best, unit.fly_height)])
		unit.rotation.y = facing


func _fire_effect(from: Unit, to: Unit) -> void:
	from.face_toward(to.position)
	var lead := from.aim_and_fire(to.position)
	if lead > 0.0:
		await b.get_tree().create_timer(lead).timeout
	await MunitionFX.fire(b, from.munition, from.position + Vector3(0, from.height_m * 0.6, 0),
			to.position + Vector3(0, to.height_m * 0.5, 0), from.team_color())
