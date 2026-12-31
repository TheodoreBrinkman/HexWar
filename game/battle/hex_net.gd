extends "res://game/battle/battle_net_stream.gd"
## Network play on the hex table. Every decision is committed through Net's ordered stream and applied identically on every
## machine (see autoload/net.gd); offline, the same entry points act directly. This component submits this player's
## decisions, applies the next input of the shared stream once the battle has reached the state it is for, and reports seats
## leaving, host changes and disconnects.

const HexMap = preload("res://game/hex/hex_map.gd")
const Unit = preload("res://game/units/unit.gd")

const SHOT_ACTIONS: Array[String] = ["shoot", "aimed", "move_shoot", "charge"] # actions that pick an enemy

var b: Node3D # the hex battle


func _init(battle: Node3D) -> void:
	b = battle


## Starts the armed action `id` (offline: immediately; online: through the stream).
func commit(id: String, hex: Vector2i = HexMap.INVALID) -> void:
	if b.selected == null:
		return
	if not Net.is_online():
		start(id, hex)
		return
	if waiting or dead:
		return
	waiting = true
	Net.submit_input(b.selected.team, "do", [b.selected.hex, id, hex])


## Runs action `id` for `selected` (the plan / targets are already computed).
func start(id: String, hex: Vector2i) -> void:
	match id:
		"guard":
			b._do_guard()
		"dig_in":
			b._do_dig_in()
		"reload":
			b._do_reload()
		"nothing":
			b._do_nothing()
		"strike":
			b._do_close_combat(false)
		"breakoff":
			b._do_close_combat(true)
		"cautious", "patrol", "rapid":
			b._do_move(hex)
		"jump":
			b._do_jump(hex)
		"move_shoot":
			b._do_move_shoot(hex)
		"shoot", "aimed":
			if b._targets.has(hex):
				b._do_shoot(b._targets[hex], id == "aimed")
		"charge":
			if b._targets.has(hex):
				b._do_charge(b._targets[hex])


func submit_target(hex: Vector2i) -> void:
	if not Net.is_online():
		b._target_choice.resolve(b._pending_targets.get(hex)) # null = hold fire
		return
	if b.acting == null or not Net.controls(b.acting.team) or waiting or dead:
		return
	waiting = true
	Net.submit_input(b.acting.team, "target", [hex])


func submit_facing(restore: bool, hex: Vector2i) -> void:
	var facing_unit: Unit = b._facing_unit
	if facing_unit == null or not is_instance_valid(facing_unit):
		return
	if not Net.is_online():
		if hex != HexMap.INVALID:
			facing_unit.face_toward(b.map.standing_position(hex, 0.0))
			b._finish_facing(false)
		else:
			b._finish_facing(restore)
		return
	if not Net.controls(facing_unit.team) or waiting or dead:
		return
	var mode := "restore" if restore else "keep"
	var turn_to := hex
	if mode == "keep" and turn_to == HexMap.INVALID and b._hover_hex != HexMap.INVALID and b._hover_hex != facing_unit.hex:
		turn_to = b._hover_hex # Enter while hovering a direction means: face that way
	if turn_to != HexMap.INVALID:
		mode = "turn"
	else:
		facing_unit.rotation.y = b._facing_original # drop the local preview so every machine agrees
	waiting = true
	Net.submit_input(facing_unit.team, "face", [mode, turn_to])


func on_prompt_chosen(id: String) -> void:
	if not Net.is_online() or waiting or dead:
		return
	if not b.ui.is_asking() or not Net.controls(b.ui.prompt_team()):
		return
	waiting = true
	Net.submit_input(b.ui.prompt_team(), "prompt", [id])


## Applies the next input of the shared stream once this machine has reached the state it is for.
func pump() -> void:
	var item := take_next(b, b.phase)
	if item == null:
		return
	match item.kind:
		Decision.DO:
			apply_do(item.team, item.args)
		Decision.FACE:
			var mode := item.str_arg(0)
			var hex := item.vec_arg(1, HexMap.INVALID)
			if mode == "turn" and b.map.has_hex(hex) and hex != b._facing_unit.hex:
				b._facing_unit.face_toward(b.map.standing_position(hex, 0.0))
				b._finish_facing(false)
			else:
				b._finish_facing(mode == "restore")
		Decision.TARGET:
			var target_hex := item.vec_arg(0, HexMap.INVALID)
			b._target_choice.resolve(b._pending_targets.get(target_hex))
		# "left" is not used on the hex table: a seat leaving is reported by on_seat_left


## A committed action from the stream: [unit hex, action id, hex]. Everything is re-checked here
## with the same rules on every machine, so a stale or invalid input is simply ignored.
func apply_do(team: int, args: Array) -> void:
	if args.size() < 3 or not (args[0] is Vector2i) or not (args[1] is String) or not (args[2] is Vector2i):
		return # malformed (it came from another machine)
	var unit: Unit = b.unit_at.get(args[0])
	var id := str(args[1])
	var hex: Vector2i = args[2]
	if unit == null or team != b.active_team or not b._can_control(unit):
		return
	var allowed := false
	for entry: Dictionary in b._actions_for(unit):
		if entry["id"] == id and entry["enabled"]:
			allowed = true
	if not allowed:
		return
	b._select(unit)
	if id in ["guard", "dig_in", "reload", "nothing", "strike", "breakoff"]:
		start(id, hex)
		return
	b.action = id
	b._ms_dest = HexMap.INVALID
	b._arm_action(unit)
	var valid := false
	if id in SHOT_ACTIONS and id != "move_shoot":
		valid = b._targets.has(hex)
	else:
		valid = b._plan.has("dest") and b._plan["dest"].has(hex) and (id != "move_shoot" or hex != unit.hex)
	if not valid:
		b.action = ""
		b._prepare()
		return
	start(id, hex)


func on_seat_left(team: int, left_name: String) -> void:
	b.ui.notify("[b]%s (%s) has left the game.[/b] Their elements stay on the table but can no longer act." % [left_name, SceneRouter.setup.team_name(team)], "warn")


func on_host_migrated(gap_ms: float, planned: bool) -> void:
	b.ui.notify("[i]The host %s; a backup took over (%d ms). Play continues.[/i]" % ["handed over" if planned else "dropped out", int(gap_ms)], "warn")


func on_disconnected(reason: String) -> void:
	dead = true
	b.ui.notify("[b]%s[/b] The battle cannot continue; leave with Main Menu." % reason, "danger", 8.0)
	b.ui.set_hint(reason)
