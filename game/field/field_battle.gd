class_name FieldBattle
extends Node3D
## A hot-seat skirmish on the height-map table (FieldMap): the same Hardwar rules as the hex battle (initiative, one
## activation at a time, two Action Tokens, D12 attack / defence rolls, hit allocation) but with free movement drawn as a
## multi-click path across smooth ground, and shooting checked by real arcs, distances and FieldLOS.
##
## Actions: Cautious / Patrol / Rapid / Jump moves, Shoot, Move & Shoot, Aimed shot, Charge, Strike and Break off in
## close combat, Guard (with reaction shots), Dig In, Reload (jump jets) and Do Nothing.
## Saving (named saves, see SaveGame) and network play are here; the AI is not.

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const FieldCamera = preload("res://game/field/field_camera.gd")
const FieldMoveRules = preload("res://game/field/field_move_rules.gd")
const FieldOverlay = preload("res://game/field/field_overlay.gd")
const FieldSaveState = preload("res://game/field/field_save_state.gd")
const FieldNetBridge = preload("res://game/field/field_net_bridge.gd")
const FieldCombat = preload("res://game/field/field_combat.gd")
const FieldDeployment = preload("res://game/field/field_deployment.gd")
const FieldActionMenu = preload("res://game/field/field_action_menu.gd")
const FieldTurns = preload("res://game/battle/battle_turns.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")
const FieldInput = preload("res://game/field/field_input.gd")
const FieldHud = preload("res://game/field/field_hud.gd")
const FieldActivation = preload("res://game/field/field_activation.gd")

const WALK_STEP := 14.0 # meters between the points an element walks through
const MIN_GAP := 6.0 # elements can't stand closer than this
const FLYER_MAX_SLOPE := 89.0 # degrees: aircraft ignore the ground's slope
const SKY_COLOR := Color(0.55, 0.7, 0.85)
const AMBIENT_COLOR := Color(0.7, 0.75, 0.8)
const AMBIENT_ENERGY := 0.6
const SUN_ROTATION := Vector3(-50.0, -35.0, 0.0) # degrees
const SHADOW_DISTANCE := 900.0 # metres
const CAMERA_FAR := 3500.0 # metres: far enough to see the whole table

var map: FieldMap
var ui: BattleUI
var camera: Camera3D
var rng := RandomNumberGenerator.new()

var units: Array = []
var selected: Unit = null
var acting: Unit = null
var team_count := 2
var active_team := 0
var turn_order: Array[int] = []
var turn_number := 1
var action := ""
var busy := false
var game_over := false
var path: FieldPath = null

var _seed := 0
var _phase := TurnPhase.Phase.IDLE # what the player is being waited on for (path, target, facing, Move & Shoot target)
var _awaiting_target: bool: # Move & Shoot: the move is done and a target is being picked
	get:
		return _phase == TurnPhase.Phase.PICK_SHOT
var _facing_unit: Unit = null
var _facing_original := 0.0
var _rig: FieldCamera # orbit / pan / follow behaviour of `camera`
var _view: FieldOverlay # the move shading and the path / target lines
var _reach: FieldReach: # the ground grid behind the shading
	get:
		return _view.reach
var _reach_key: String:
	get:
		return _view.reach_key
var _sun: DirectionalLight3D
var _net := FieldNetBridge.new() # the network side: what is in flight, and the pump of the shared stream
var _combat := FieldCombat.new(self) # shooting, reactions, charges, close combat and damage
var _turns := FieldTurns.new(self) # initiative, whose activation is next, end of turn, victory
var _pointer := FieldInput.new(self) # mouse and keys: what a click means in each phase
var _hud := FieldHud.new(self) # roster, unit card, hint line, reach shading and lines
var _activation := FieldActivation.new(self) # one element's activation: tokens, walking, facing, simple actions
const PendingChoice = preload("res://game/battle/pending_choice.gd")

var _facing_choice := PendingChoice.new() # the facing after a move (answer: none)
var _target_choice := PendingChoice.new() # the shot target (answer: the Unit, or null = hold fire)


func _ready() -> void:
	var world_env := WorldEnvironment.new()
	world_env.environment = Environment.new()
	world_env.environment.background_mode = Environment.BG_COLOR
	world_env.environment.background_color = SKY_COLOR
	world_env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world_env.environment.ambient_light_color = AMBIENT_COLOR
	world_env.environment.ambient_light_energy = AMBIENT_ENERGY
	add_child(world_env)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = SUN_ROTATION
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = SHADOW_DISTANCE
	add_child(_sun)
	camera = Camera3D.new()
	camera.far = CAMERA_FAR
	add_child(camera)
	map = FieldMap.new()
	add_child(map)
	_rig = FieldCamera.new(camera, map)
	_view = FieldOverlay.new(map)
	add_child(_view)
	ui = BattleUI.create() as BattleUI
	add_child(ui)
	ui.action_requested.connect(_on_action)
	ui.unit_clicked.connect(_on_roster_click)
	ui.menu_requested.connect(_to_menu)
	ui.rematch_requested.connect(_rematch)
	ui.save_check = _save_blocker
	ui.save_action = save_game
	ui.prompt_chosen.connect(_on_prompt_chosen)
	var loaded: Dictionary = SaveGame.pending # set by the Load Game screen
	SaveGame.pending = {}
	if Net.is_online():
		# Network game: every machine runs the same simulation from the host's seed and the same ordered decisions.
		_seed = Net.game_seed
		rng.seed = _seed
		ui.set_rematch_visible(false)
		Net.seat_left.connect(_on_seat_left)
		Net.disconnected.connect(_on_net_disconnected)
		Net.host_migrated.connect(_on_host_migrated)
	else:
		rng.randomize()
		_seed = randi()
		if not loaded.is_empty() and str(loaded.get("kind", "")) == "field":
			_seed = int(str(loaded.get("seed", _seed)))
			_new_game(loaded)
			return
	_new_game()


# --- Setting up --------------------------------------------------------------------------------
func _new_game(restore: Dictionary = {}) -> void:
	if not restore.is_empty():
		_apply_saved_setup(restore)
	SoundFX.warm_up()
	for unit: Unit in units:
		if is_instance_valid(unit):
			unit.queue_free()
	for wreck in get_tree().get_nodes_in_group("wreck"):
		wreck.queue_free()
	units.clear()
	selected = null
	acting = null
	action = ""
	path = null
	_phase = TurnPhase.Phase.IDLE
	busy = false
	game_over = false
	BattleEnv.configure(BattleEnv.decode(SceneRouter.setup.environment))
	if SceneRouter.setup.field_layout.is_empty():
		FieldDeployment.demo_table(map, _seed)
	else:
		map.load_layout(SceneRouter.setup.field_layout)
	_view.forget_table()
	var forces := SceneRouter.setup.current_forces()
	team_count = forces.size()
	UnitModel.camo = UnitModel.camo_for_biome(Biome.resolve(SceneRouter.setup.biome, _seed))
	var counts: Array = []
	for force: Array in forces:
		counts.append(force.size())
	var spots := FieldDeployment.spots(map, counts, MIN_GAP)
	var center := Vector3(map.field.width_m * 0.5, 0.0, map.field.depth_m * 0.5)
	for team in team_count:
		for i in mini(forces[team].size() if restore.is_empty() else 0, spots[team].size()):
			var unit := Unit.new()
			unit.setup(forces[team][i], team, Vector2i.ZERO)
			unit.position = map.standing_position(spots[team][i], unit.fly_height)
			unit.face_toward(center)
			unit.died.connect(_on_unit_died)
			unit.fid = units.size() # the same on every machine: decisions name elements by this number
			add_child(unit)
			units.append(unit)
	_rig.frame_table(center)
	turn_number = 1
	if not restore.is_empty():
		_restore_units(restore)
	ui.hide_result()
	ui.clear_log()
	var names: PackedStringArray = []
	for team in team_count:
		names.append(SceneRouter.setup.team_name(team))
	ui.log_message("Skirmish on a height-map table (%s, %d pieces): %s." % [map.preset, map.pieces.size(), " vs ".join(names)])
	if restore.is_empty():
		_start_turn()
	else:
		_finish_restore(restore)


# --- Saving and loading ---------------------------------------------------------------------------
## Why saving isn't possible right now ("" = possible).
func _save_blocker() -> String:
	return FieldSaveState.blocker(self)


## Saves under `save_name` (replacing a save of that name). Returns "" on success, otherwise the reason it failed.
func save_game(save_name: String) -> String:
	var blocker := _save_blocker()
	if blocker != "":
		return blocker
	return SaveGame.write(save_name, _capture_state())


func _capture_state() -> Dictionary:
	return FieldSaveState.capture(self)


func _apply_saved_setup(data: Dictionary) -> void:
	FieldSaveState.apply_setup(data)


func _restore_units(data: Dictionary) -> void:
	FieldSaveState.restore_units(self, data)


func _finish_restore(data: Dictionary) -> void:
	FieldSaveState.finish_restore(self, data)


# --- Camera and input ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if Net.has_input(): # nothing waits on the stream in an offline game, or between decisions
		_pump_net()
	_rig.keys_enabled = not ui.is_pause_open() # typing a save name must not move the camera
	_rig.update(delta)


func _unhandled_input(event: InputEvent) -> void:
	_pointer.unhandled_input(event)


# --- Turns ------------------------------------------------------------------------------------
## The turn structure lives in FieldTurns; these are the entry points the rest of the game and the tests use.
func _start_turn() -> void:
	_turns.start_turn()


func _alive_teams() -> Array[int]:
	return _turns.alive_teams()


func _ready_units(team: int) -> Array:
	return _turns.ready_units(team)


func _advance() -> void:
	_turns.advance()


func _check_victory() -> bool:
	return _turns.check_victory()


func _rematch() -> void:
	_seed = randi()
	_new_game()


func _to_menu() -> void:
	Net.leave() # no-op offline; online this drops the connection
	SceneRouter.go_to(SceneRouter.MAIN_MENU)


func _on_unit_died(unit: Unit) -> void:
	_combat.unlock(unit)
	units.erase(unit)
	if selected == unit:
		selected = null
	if acting == unit:
		acting = null
	ui.notify("[b]%s destroyed![/b]" % unit.display_name, "danger")


# --- Selection and the armed action --------------------------------------------------------------
func _can_control(unit: Unit) -> bool:
	if game_over or busy or unit == null or not is_instance_valid(unit):
		return false
	if unit.team != active_team or unit.tokens <= 0 or unit.is_out():
		return false
	return acting == null or acting == unit


func _on_roster_click(unit: Node3D) -> void:
	if busy or game_over or acting != null or unit.team != active_team or unit.is_out():
		return
	_select(unit)


func _select(unit: Unit) -> void:
	selected = unit
	for other: Unit in units:
		other.set_selected(other == unit)
	action = ""
	_rig.follow = unit
	_arm()


func _select_next_ready() -> void:
	if busy or game_over or acting != null:
		return
	var ready := _ready_units(active_team)
	if ready.is_empty():
		return
	var at := ready.find(selected)
	_select(ready[(at + 1) % ready.size()])


func _actions_for(unit: Unit) -> Array:
	return FieldActionMenu.actions_for(unit, _can_control(unit), action)


func _refresh_ui() -> void:
	_hud.refresh_ui()


var _message := ""


## Sets the armed action up: a path to draw, or a target to click.
func _arm() -> void:
	_phase = TurnPhase.Phase.IDLE
	path = null
	_message = ""
	if selected != null and _i_can_control(selected):
		match action:
			"cautious", "patrol", "rapid", "jump", "move_shoot":
				path = FieldPath.new(map, FLYER_MAX_SLOPE if _is_flyer(selected) else FieldPath.DEFAULT_MAX_SLOPE)
				path.add_point(_xz(selected))
				_phase = TurnPhase.Phase.PICK_PATH
			"shoot", "aimed", "charge":
				_phase = TurnPhase.Phase.PICK_TARGET
	_refresh_ui()


func _on_action(id: String) -> void:
	if busy or game_over or selected == null or not _i_can_control(selected):
		return
	match id:
		"dig_in", "nothing", "guard", "reload", "strike", "breakoff":
			_commit(selected, id)
		_:
			action = "" if action == id else id
			_arm()


# --- Clicks ----------------------------------------------------------------------------------------
## Where a shot-down flyer lands (BattleDamage asks every battle for this).
func _crash_position(unit: Unit) -> Vector3:
	return map.standing_position(_xz(unit), 0.0)


func _xz(node: Node3D) -> Vector2:
	return Vector2(node.position.x, node.position.z)


func _is_flyer(unit: Unit) -> bool:
	return BattleEnv.is_flyer(unit.move_profile)


func _on_click(hit: Vector3) -> void:
	_pointer.on_click(hit)


# --- Movement ------------------------------------------------------------------------------------------
## 0 plain, 1 rough, 2 difficult: the worst terrain a path touches, as the move allowance rules use it.
func _layer_of(unit: Unit, info: Dictionary) -> int:
	return FieldMoveRules.layer_of(unit, action, info)


## Inches a path covers for the armed move: along the ground, or in a straight line for a jump.
func _length_in(info: Dictionary) -> int:
	return FieldMoveRules.length_in(path, action, info)


func _move_mode() -> String:
	return FieldMoveRules.move_mode(action)


func _allowance(unit: Unit, info: Dictionary) -> int:
	return FieldMoveRules.allowance(unit, action, info)


## Why the armed path (`path`, `action`) can't be walked by `unit` ("" when it can).
func _path_error(unit: Unit) -> String:
	return FieldMoveRules.error(path, action, unit, units)


func _confirm_path() -> void:
	_pointer.confirm_path()


# --- Network play ------------------------------------------------------------------------------
## Every decision is committed through Net's ordered stream and applied identically on every machine (see
## autoload/net.gd). Offline, the same entry points act directly.
func _uid(unit: Unit) -> int:
	return unit.fid if unit != null and is_instance_valid(unit) else -1


func _unit_by_id(id: int) -> Unit:
	for unit: Unit in units:
		if unit.fid == id:
			return unit
	return null


## Same as _can_control, but also requires that this machine plays the unit's side (always true offline).
func _i_can_control(unit: Unit) -> bool:
	return _can_control(unit) and Net.controls(unit.team)


## Starts action `id` for `unit`: offline immediately, online through the stream.
func _commit(unit: Unit, id: String, target: Unit = null, pts: Array = []) -> void:
	if unit == null:
		return
	if not Net.is_online():
		_start(unit, id, target, pts)
		return
	if _net.can_send():
		_net.send(unit.team, "do", [_uid(unit), id, _uid(target), pts])


## Runs one action of `unit` (the target and the path corners in tenths of a metre come from the decision).
func _start(unit: Unit, id: String, target: Unit, pts: Array) -> void:
	_select(unit)
	match id:
		"guard", "dig_in", "reload", "nothing":
			_do_simple(id)
		"strike", "breakoff":
			_combat.do_close_combat(id == "breakoff")
		"cautious", "patrol", "rapid", "jump", "move_shoot":
			var walked := FieldPath.new(map, FLYER_MAX_SLOPE if _is_flyer(unit) else FieldPath.DEFAULT_MAX_SLOPE)
			walked.add_point(_xz(unit))
			for corner: Vector2i in pts:
				if walked.add_point(Vector2(corner.x, corner.y) * 0.1) != "":
					return
			action = id
			path = walked
			var refusal := _path_error(unit)
			if refusal != "":
				push_warning("Move refused: %s" % refusal)
				_message = refusal
				action = ""
				path = null
				_refresh_ui()
				return
			_activation.do_move(unit, path.measure())
		"shoot", "aimed":
			if target != null and not target.is_destroyed() and FieldTargeting.assess(map, unit, target)["ok"]:
				_combat.do_shoot(target, id == "aimed")
		"charge":
			if target != null and not _combat.charge_plan(unit, target).is_empty():
				_combat.do_charge(target)


## A committed action from the stream: [unit number, action id, target number (-1 none), path corners].
## Everything is re-checked with the same rules on every machine, so a stale or invalid decision is ignored.
func _apply_do(team: int, args: Array) -> void:
	if args.size() != 4 or not (args[3] is Array):
		return
	var unit := _unit_by_id(int(args[0]))
	var id := str(args[1])
	if unit == null or unit.team != team or team != active_team or not _can_control(unit):
		return
	var allowed := false
	for entry: Dictionary in _actions_for(unit):
		if entry["id"] == id and entry["enabled"]:
			allowed = true
	if not allowed:
		return
	var pts: Array = []
	for corner in args[3]:
		if corner is Vector2i:
			pts.append(corner)
	_start(unit, id, _unit_by_id(int(args[2])), pts)


func _submit_target(target: Unit) -> void:
	if not Net.is_online():
		_target_choice.resolve(target)
		return
	if acting == null or not Net.controls(acting.team) or not _net.can_send():
		return
	_net.send(acting.team, "target", [_uid(target)])


func _submit_facing(mode: String, xz: Vector2 = Vector2.ZERO) -> void:
	if _facing_unit == null or not is_instance_valid(_facing_unit):
		return
	if not Net.is_online():
		_apply_facing(mode, Vector2i(roundi(xz.x * 10.0), roundi(xz.y * 10.0)))
		return
	if not Net.controls(_facing_unit.team) or not _net.can_send():
		return
	_net.send(_facing_unit.team, "face", [mode, Vector2i(roundi(xz.x * 10.0), roundi(xz.y * 10.0))])


func _apply_facing(mode: String, tenths: Vector2i) -> void:
	if _facing_unit == null or not is_instance_valid(_facing_unit):
		return
	if mode == "turn":
		_facing_unit.face_toward(Vector3(tenths.x * 0.1, _facing_unit.position.y, tenths.y * 0.1))
		_finish_facing(false)
	else:
		_finish_facing(mode == "restore")


func _on_prompt_chosen(id: String) -> void:
	if not Net.is_online() or not _net.can_send():
		return
	if not ui.is_asking() or not Net.controls(ui.prompt_team()):
		return
	_net.send(ui.prompt_team(), "prompt", [id])


## Applies the next decision of the shared stream once this machine has reached the state it is for.
func _pump_net() -> void:
	_net.pump(self)


func _on_seat_left(team: int, left_name: String) -> void:
	ui.notify("[b]%s (%s) has left the game.[/b] Their elements leave the table." % [left_name, SceneRouter.setup.team_name(team)], "warn")


## A player left: their elements are removed (at the same point of the stream on every machine) so play carries on.
func _forfeit(team: int) -> void:
	_turns.forfeit(team)


func _on_host_migrated(gap_ms: float, planned: bool) -> void:
	ui.notify("[i]The host %s; a backup took over (%d ms). Play continues.[/i]" % ["handed over" if planned else "dropped out", int(gap_ms)], "warn")


func _on_net_disconnected(reason: String) -> void:
	_net.dead = true
	ui.notify("[b]%s[/b] The battle cannot continue; leave with Main Menu." % reason, "danger", 8.0)
	ui.set_hint(reason)


## One element's activation lives in FieldActivation. These are the entry points the combat code and the tests use.
func _begin_action(unit: Unit, token_cost: int = 1) -> void:
	_activation.begin_action(unit, token_cost)


func _end_action(unit: Unit, cautious: bool = false, seen: Array = [], react: bool = true) -> void:
	await _activation.end_action(unit, cautious, seen, react)


func _finish_facing(restore: bool) -> void:
	_activation.finish_facing(restore)


func _do_simple(id: String) -> void:
	_activation.do_simple(id)


func _shot_targets(unit: Unit) -> Array:
	var out: Array = []
	for other: Unit in units:
		if other.team != unit.team and not other.is_destroyed() and FieldTargeting.assess(map, unit, other)["ok"]:
			out.append(other)
	return out


## Combat (shooting, reactions, charges, close combat, damage) lives in FieldCombat. These two are kept for the tests.
func _charge_plan(unit: Unit, target: Unit) -> Dictionary:
	return _combat.charge_plan(unit, target)


func _charge_targets(unit: Unit) -> Array:
	return _combat.charge_targets(unit)
