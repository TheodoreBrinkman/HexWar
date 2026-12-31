extends RefCounted
## The turn structure shared by the hex battle and the height-map battle: initiative, whose activation is next, the end of
## a turn, forfeits and the victory check. The state itself (turn_number, turn_order, active_team, game_over...) stays on
## the battle, which the tests and the save code read; this component changes it. A battle may set `end_of_turn_phase` (the
## hex battle's fires) and it is run at the end of every turn.

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")

## Run (and awaited) before each new turn starts, e.g. the hex battle's burn phase; the battle sets it. Unset = none.
var end_of_turn_phase := Callable()

var b: Node3D # the battle (hex or field)
var units: Array:
	get: return b.units
var ui: BattleUI:
	get: return b.ui


func _init(battle: Node3D) -> void:
	b = battle


func start_turn() -> void:
	for unit: Unit in units:
		unit.begin_turn()
	ui.log_message("[b]-- Turn %d --[/b]" % b.turn_number)
	decide_initiative()
	b.active_team = b.turn_order[0]
	b.acting = null
	b._select(null)


func alive_teams() -> Array[int]:
	var out: Array[int] = []
	for team in b.team_count:
		if units.any(func(u: Unit) -> bool: return u.team == team and not u.is_out()):
			out.append(team)
	return out


## Turn 1: each side rolls a D12 (rerolled until all differ), highest first. Later: fewer Action Tokens first, rolls break ties.
func decide_initiative() -> void:
	var teams := alive_teams()
	if teams.is_empty():
		teams.append(0)
	var tokens: Dictionary = {}
	for team in teams:
		tokens[team] = 0
	for unit: Unit in units:
		if tokens.has(unit.team):
			tokens[unit.team] += unit.tokens
	var rolls: Dictionary = {}
	var unique := false
	while not unique:
		rolls.clear()
		for team in teams:
			rolls[team] = b.rng.randi_range(1, 12)
		var seen: Array = []
		unique = true
		for value in rolls.values():
			if seen.has(value):
				unique = false
			seen.append(value)
	var by_tokens: bool = b.turn_number > 1
	teams.sort_custom(func(x: int, y: int) -> bool:
		if by_tokens and tokens[x] != tokens[y]:
			return tokens[x] < tokens[y]
		return rolls[x] > rolls[y])
	b.turn_order = teams
	var parts: PackedStringArray = []
	for team in teams:
		parts.append("%s %d" % [SceneRouter.setup.team_name(team), tokens[team] if by_tokens else rolls[team]])
	ui.log_message("Initiative (%s): %s - %s goes first." % ["fewest Action Tokens, rolls break ties" if by_tokens else "D12 roll", ", ".join(parts), SceneRouter.setup.team_name(teams[0])])


func ready_units(team: int) -> Array:
	return units.filter(func(u: Unit) -> bool: return u.team == team and u.tokens > 0 and not u.is_out() and not u.activated)


## Hands the table to the next side that still has an element to activate, or ends the turn.
func advance() -> void:
	b.acting = null
	if b.game_over:
		b._select(null)
		return
	var order: Array[int] = b.turn_order
	var start := maxi(order.find(b.active_team), 0)
	for step in range(1, order.size() + 1):
		var team: int = order[(start + step) % order.size()]
		if not ready_units(team).is_empty():
			b.active_team = team
			b._select(null)
			return
	end_turn()


func end_turn() -> void:
	if end_of_turn_phase.is_valid():
		await end_of_turn_phase.call()
		if b.game_over:
			return
	for unit: Unit in units:
		unit.guarding = false # situation update: Guard tokens are removed
		unit.alert_now = false
	b.turn_number += 1
	start_turn()


func check_victory() -> bool:
	if b.game_over:
		return true
	var alive := alive_teams()
	if alive.size() > 1:
		return false
	b.game_over = true
	if alive.is_empty():
		ui.log_message("All forces are out of action. Draw!")
		ui.show_result(-1)
	else:
		ui.log_message("%s is the last force standing and wins!" % SceneRouter.setup.team_name(alive[0]))
		ui.show_result(alive[0])
	return true


## A player left: their elements are removed (at the same point of the stream on every machine) so play carries on.
func forfeit(team: int) -> void:
	for unit: Unit in units.duplicate():
		if unit.team == team:
			units.erase(unit)
			if b.selected == unit:
				b.selected = null
			unit.queue_free()
	if b.game_over:
		return
	if check_victory():
		b._select(null)
	elif b.active_team == team or ready_units(b.active_team).is_empty():
		advance()
	else:
		b._select(null)
