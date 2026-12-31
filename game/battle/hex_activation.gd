extends RefCounted
## One element's activation on the hex table: starting and finishing an action, moving, jumping, Move & Shoot, choosing the
## facing and the shot target, and the simple actions (Guard, Dig In, Reload, Do Nothing). The state (selected, acting, the
## armed plan, the pending facing / target) stays on the battle, which the tests and the save code read.

const HexMap = preload("res://game/hex/hex_map.gd")
const HexGrid = preload("res://game/hex/hex_grid.gd")
const Unit = preload("res://game/units/unit.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")

var b: Node3D # the hex battle
var map: Node3D:
	get: return b.map
var ui: BattleUI:
	get: return b.ui


func _init(battle: Node3D) -> void:
	b = battle


# --- Starting and finishing an action ----------------------------------------------------
## Locks the UI, marks the element as activated and spends tokens.
func begin_action(unit: Unit, token_cost: int = 1) -> void:
	b.busy = true
	ui.set_input_locked(true)
	b.acting = unit
	unit.activated = true
	unit.spend_token(token_cost)
	b.action = ""
	b._ms_dest = HexMap.INVALID
	map.clear_marks()


## Guard reactions, clean-up, then either the element's next action or the next activation.
func end_action(unit: Unit, seen_hexes: Array = [], react: bool = true, cautious: bool = false) -> void:
	if react and is_instance_valid(unit) and not unit.is_out():
		await b._run_reactions(unit, seen_hexes if not seen_hexes.is_empty() else [unit.hex])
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


# --- Movement -------------------------------------------------------------------------
## Walks along the planned path to `hex`. Returns every hex the element passed (start included).
func move_unit(unit: Unit, hex: Vector2i, mode: String) -> Array:
	var entry: Dictionary = b._plan["dest"][hex]
	var path: Array[Vector2i] = MoveRules.path_to(b._plan, hex)
	var seen: Array = [unit.hex]
	var points: Array[Vector3] = []
	for step in path:
		points.append(map.standing_position(step, unit.fly_height))
		seen.append(step)
	b.unit_at.erase(unit.hex)
	if not points.is_empty():
		await unit.move_along(points)
	unit.hex = hex
	b.unit_at[hex] = unit
	unit.dug_in = false
	var terrain := MoveRules.terrain_hits(int(entry["layer"]), mode, int(entry["dist"]), b.rng)
	if terrain["hits"] > 0:
		ui.log_message("Rough going: %s rolls %d on a D12 (less than the %d moved) and takes a hit." % [unit.display_name, terrain["die"], entry["dist"]])
		await b._allocate(unit, int(terrain["hits"]), 0, null, "[b]%s[/b] is hit by the terrain." % unit.display_name)
		await b._finish_damage(unit)
	if is_instance_valid(unit) and not unit.is_out():
		var risk := MoveRules.hazard_risk(map, unit.move_profile, path, mode, int(entry["dist"]), b.rng)
		for roll: Dictionary in risk["rolls"]:
			ui.log_message("%s terrain: %s rolls %d on a D12 (the move was %d)." % [str(roll["kind"]).capitalize(), unit.display_name, int(roll["die"]), entry["dist"]])
		if int(risk["hits"]) > 0:
			await b._allocate(unit, int(risk["hits"]), 0, null, "[b]%s[/b] is hit by dangerous terrain." % unit.display_name)
			await b._finish_damage(unit)
		if int(risk["lost_actions"]) > 0 and is_instance_valid(unit) and not unit.is_out() and unit.tokens > 0:
			unit.spend_token()
			ui.log_message("%s struggles on treacherous ground and loses an action." % unit.display_name)
	return seen


func do_move(hex: Vector2i) -> void:
	var unit: Unit = b.selected
	var mode: String = b.action
	begin_action(unit)
	var seen: Array = await move_unit(unit, hex, mode)
	ui.log_message("%s moves (%s) to %s." % [unit.display_name, mode, str(map.info(hex)["name"]).to_lower()])
	if mode == "cautious" and is_instance_valid(unit):
		unit.alert_now = true
	await choose_facing(unit)
	await end_action(unit, seen, true, mode == "cautious")


func do_jump(hex: Vector2i) -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	var start: Vector2i = unit.hex
	b.unit_at.erase(unit.hex)
	await unit.jump_to(map.standing_position(hex, unit.fly_height))
	unit.hex = hex
	b.unit_at[hex] = unit
	unit.dug_in = false
	unit.jets_ready = false
	ui.log_message("%s jumps to %s. Jump jets spent." % [unit.display_name, str(map.info(hex)["name"]).to_lower()])
	await choose_facing(unit)
	await end_action(unit, [start, hex])


## Move first, then set the facing, then pick a target from where the element now stands and shoot.
func do_move_shoot(hex: Vector2i) -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	var seen: Array = await move_unit(unit, hex, "patrol")
	if is_instance_valid(unit) and not unit.is_out():
		await choose_facing(unit)
		var target: Unit = await pick_shot_target(unit)
		if target != null and is_instance_valid(target) and not target.is_destroyed():
			await b._resolve_shot(unit, target, ceili(unit.f / 2.0), "Move & Shoot")
		else:
			ui.log_message("%s holds fire." % unit.display_name)
	await end_action(unit, seen)


## After a move the element may turn to face any direction: hover to preview, click a hex to face
## it, Enter / Space keeps the current facing, Esc restores the facing it arrived with.
func choose_facing(unit: Unit) -> void:
	if b.skip_facing or b.game_over or not is_instance_valid(unit) or unit.is_out() or unit.in_close_combat():
		return
	b._facing_unit = unit
	b.phase = TurnPhase.Phase.PICK_FACING
	b._facing_original = unit.rotation.y
	b._follow = unit
	map.clear_marks()
	var around: Array = []
	for n in HexGrid.neighbors(unit.hex):
		if map.has_hex(n):
			around.append(n)
	map.add_marks(around, HexMap.Mark.MOVE)
	ui.set_hint("Choose %s's facing: click a direction (Enter keeps the current facing, Esc restores the old one)." % unit.display_name)
	b._facing_choice.begin()
	await b._facing_choice.wait()
	b.phase = TurnPhase.Phase.IDLE
	b._facing_unit = null
	map.clear_marks()


func finish_facing(restore: bool) -> void:
	if b._facing_unit == null:
		return
	if restore and is_instance_valid(b._facing_unit):
		b._facing_unit.rotation.y = b._facing_original
	b._facing_choice.resolve()


## Highlights the enemies `unit` can shoot at and waits for a click on one. Enter / Space / Esc
## hold fire (returns null).
func pick_shot_target(unit: Unit) -> Unit:
	b._pending_targets = b._shot_targets(unit)
	if b._pending_targets.is_empty():
		ui.notify("%s has no target in sight." % unit.display_name, "warn")
		return null
	map.clear_marks()
	map.add_marks([unit.hex], HexMap.Mark.SELECTED)
	map.add_marks(b._pending_targets.keys(), HexMap.Mark.ATTACK)
	ui.set_hint("Click a target for %s (Enter / Esc: hold fire)." % unit.display_name)
	b.phase = TurnPhase.Phase.PICK_SHOT
	b._target_choice.begin()
	var picked: Unit = await b._target_choice.wait()
	b.phase = TurnPhase.Phase.IDLE
	map.clear_marks()
	return picked


# --- Simple actions -----------------------------------------------------------------------
func do_guard() -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	unit.guarding = true
	ui.log_message("%s goes on guard." % unit.display_name)
	await end_action(unit, [], false)


func do_dig_in() -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	unit.dug_in = true
	ui.log_message("%s digs in (+3 cover until it moves)." % unit.display_name)
	await end_action(unit)


func do_reload() -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	var dice := Dice.roll(unit.d, b.rng)
	var ok := false
	for die in dice:
		if die > unit.damage_taken:
			ok = true
	ui.log_message("%s reloads: D%d rolled %s against Damage %d - %s." % [unit.display_name, unit.d, str(dice), unit.damage_taken, "jump jets recharged" if ok else "failed"])
	if ok:
		unit.jets_ready = true
	await end_action(unit)


func do_nothing() -> void:
	var unit: Unit = b.selected
	begin_action(unit)
	if unit.unit_type == "aircraft" and not unit.in_close_combat():
		ui.log_message("%s hovers (a 0 hex Cautious move)." % unit.display_name)
		unit.alert_now = true
		await end_action(unit, [], true, true)
	else:
		ui.log_message("%s does nothing." % unit.display_name)
		await end_action(unit)
