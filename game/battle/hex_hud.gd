extends RefCounted
## What the player is offered on the hex table: the action list for the selected element, the panels and the hint line, and
## the highlights (reachable hexes, targets) of the armed action. The armed action itself (`action`, `_plan`, `_targets`)
## stays on the battle, which the tests and the network code read; this component fills it in.

const HexMap = preload("res://game/hex/hex_map.gd")
const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const ActionMenu = preload("res://game/battle/action_menu.gd")

var b: Node3D # the hex battle
var map: Node3D:
	get: return b.map
var ui: BattleUI:
	get: return b.ui


func _init(battle: Node3D) -> void:
	b = battle


## Fixed slots, always in this order so the panel never shifts between units (the UI
## greys out unavailable actions instead of removing them and prefixes each with its
## hotkey; see battle_ui.ACTION_KEYS). The list is shared with the field battle (ActionMenu).
func actions_for(unit: Unit) -> Array:
	var can: bool = b._can_control(unit) # simulation rule; the buttons are greyed for other players in refresh_ui
	return ActionMenu.actions_for(unit, can, b.action)


func refresh_ui() -> void:
	ui.update_roster(b.units, b.selected, b.active_team)
	ui.set_turn(b.active_team, b.turn_number)
	var actions: Array = actions_for(b.selected) if b.selected != null else []
	if b.selected != null and not Net.controls(b.selected.team):
		for entry: Dictionary in actions:
			entry["enabled"] = false # another player's element: inspect only
	ui.show_unit(b.selected, actions)
	if b.game_over:
		ui.set_hint("")
	elif b.acting != null:
		ui.set_hint("%s: %d action(s) left. Choose the next action." % [b.acting.display_name, b.acting.tokens])
	elif b.action == "move_shoot":
		ui.set_hint("Move & Shoot: click where to move, then set the facing and pick a target.  Esc: cancel")
	elif b.action != "":
		ui.set_hint("Click a highlighted hex.  Esc: cancel")
	else:
		ui.set_hint("%s: pick one of your elements that has not acted (Tab), then an action (click or hotkey 1-0/G/H/K/B)." % SceneRouter.setup.team_name(b.active_team))


## Recomputes the plan and highlights for the armed action.
func prepare() -> void:
	b._plan = {}
	b._targets = {}
	map.clear_marks()
	if b.selected != null:
		map.add_marks([b.selected.hex], HexMap.Mark.SELECTED)
		if b._i_can_control(b.selected) and b.action != "":
			arm_action(b.selected)
	refresh_ui()


func arm_action(unit: Unit) -> void:
	match b.action:
		"cautious", "patrol":
			b._plan = MoveRules.reachable(map, unit, b.action, b.unit_at)
			_mark_destinations(unit, HexMap.Mark.MOVE)
		"rapid":
			b._plan = MoveRules.straight(map, unit, "rapid", b.unit_at)
			_mark_destinations(unit, HexMap.Mark.MOVE)
		"jump":
			b._plan = MoveRules.straight(map, unit, "cautious", b.unit_at, true)
			_mark_destinations(unit, HexMap.Mark.JUMP)
		"shoot", "aimed":
			b._targets = shot_targets(unit)
			map.add_marks(b._targets.keys(), HexMap.Mark.ATTACK)
		"move_shoot":
			b._plan = MoveRules.reachable(map, unit, "patrol", b.unit_at)
			var dest: Dictionary = b._plan["dest"]
			for hex: Vector2i in dest.keys():
				if int(dest[hex]["layer"]) >= MoveRules.LAYER_DIFFICULT: # no Move & Shoot through Difficult terrain
					dest.erase(hex)
			_mark_destinations(unit, HexMap.Mark.MOVE)
		"charge":
			b._targets = charge_targets(unit)
			map.add_marks(b._targets.keys(), HexMap.Mark.ATTACK)


func _mark_destinations(unit: Unit, mark: int) -> void:
	var tiles: Array = b._plan["dest"].keys()
	tiles.erase(unit.hex)
	map.add_marks(tiles, mark)


func shot_targets(unit: Unit) -> Dictionary:
	var out: Dictionary = {}
	for other: Unit in b.units:
		if other.team != unit.team and not other.is_destroyed() and Targeting.assess(map, unit, other)["ok"]:
			out[other.hex] = other
	return out


func charge_targets(unit: Unit) -> Dictionary:
	var out: Dictionary = {}
	for other: Unit in b.units:
		if other.team == unit.team or other.is_destroyed() or other.in_close_combat():
			continue
		if not LineOfSight.check(map, unit, other)["los"]:
			continue
		if not MoveRules.charge_path(map, unit, other, b.unit_at).is_empty():
			out[other.hex] = other
	return out


## A button of the action panel (or its hotkey).
func on_action(id: String) -> void:
	if b.busy or b.game_over or b.selected == null or not b._i_can_control(b.selected):
		return
	match id:
		"guard", "dig_in", "reload", "nothing", "strike", "breakoff":
			b._commit(id)
		_:
			b.action = "" if b.action == id else id
			b._ms_dest = HexMap.INVALID
			prepare()
