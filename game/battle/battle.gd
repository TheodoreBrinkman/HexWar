class_name HexBattle
extends Node3D
## Turn-based hex skirmish using the Hardwar core rules: initiative, alternating activations of one
## element at a time, two Action Tokens each, Move / Shoot / Aimed / Move & Shoot / Charge / Guard,
## D12 attack, defence and combat rolls (see res://game/rules/). Hot-seat: both sides are played here.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const HexMap = preload("res://game/hex/hex_map.gd")
const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const BattleTurns = preload("res://game/battle/battle_turns.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")
const HexCombat = preload("res://game/battle/hex_combat.gd")
const HexFire = preload("res://game/battle/hex_fire.gd")
const HexSaveState = preload("res://game/battle/hex_save_state.gd")
const HexActivation = preload("res://game/battle/hex_activation.gd")
const HexNet = preload("res://game/battle/hex_net.gd")
const HexCamera = preload("res://game/battle/hex_camera.gd")
const HexHud = preload("res://game/battle/hex_hud.gd")
const HexInput = preload("res://game/battle/hex_input.gd")
const GameInput = preload("res://game/input/game_input.gd") # the rebindable controls


var map: Node3D # hex_map.gd or its C# port behind hex_map_cs_proxy.gd (see HexMapFactory)
var ui: BattleUI
var camera: Camera3D
var rng := RandomNumberGenerator.new()

var units: Array = [] # living units
var unit_at: Dictionary = {} # hex -> unit
var selected: Unit = null
var acting: Unit = null # the element whose activation is under way
var team_count := 2
var active_team := 0 # whose turn it is to activate an element
var turn_order: Array[int] = [] # teams in initiative order this turn (only forces still fighting)
var turn_number := 1
var action := "" # armed action: cautious, patrol, rapid, jump, shoot, aimed, move_shoot, charge
var busy := false
var game_over := false

var _turns := BattleTurns.new(self) # turn order, initiative and victory
var _combat := HexCombat.new(self) # shots, reactions, charges, close combat
var _fire := HexFire.new(self) # burning terrain: the burn phase and the flames
var _activation := HexActivation.new(self) # one element's activation: moving, facing, target pick, simple actions
var _net := HexNet.new(self) # network play: decisions through Net's ordered stream
var _view := HexCamera.new(self) # sky, sun and the orbit camera
var _hud := HexHud.new(self) # the action list, panels, hint and the highlights of the armed action
var _pointer := HexInput.new(self) # clicks and the hover read-out

var _plan: Dictionary = {} # movement plan of the armed action
var _targets: Dictionary = {} # hex -> Unit, valid targets of the armed action
var _ms_dest := HexMap.INVALID # Move & Shoot: the declared destination (the target is picked after it)
var _seed := 0
var _hover_hex: Vector2i = HexMap.INVALID
var _map_center := Vector3.ZERO
const PendingChoice = preload("res://game/battle/pending_choice.gd")

var _facing_choice := PendingChoice.new() # the facing after a move (answer: none)
var _target_choice := PendingChoice.new() # the shot target (answer: the Unit, or null = hold fire)

var phase := TurnPhase.Phase.IDLE # what the player is being waited on for (facing, Move & Shoot target)
var _picking_target: bool: # waiting for a click on a target (Move & Shoot, after the facing)
	get:
		return phase == TurnPhase.Phase.PICK_SHOT
var _pending_targets: Dictionary = {}

var skip_facing := false # scripted tests set this so they never wait for a click
var _facing_unit: Unit = null # the element whose facing is being chosen after its move
var _facing_original := 0.0
var _follow: Node3D = null # the camera tracks this element (the selected one) until the player pans


func _init() -> void:
	_turns.end_of_turn_phase = _burn_phase # burning terrain is resolved at the end of every turn


func _ready() -> void:
	_view.setup()
	camera = _view.camera
	map = HexMapFactory.create()
	add_child(map)
	ui = BattleUI.create() as BattleUI
	add_child(ui)
	ui.action_requested.connect(_on_action)
	ui.unit_clicked.connect(_on_roster_click)
	ui.menu_requested.connect(_to_menu)
	ui.rematch_requested.connect(_rematch)
	ui.prompt_chosen.connect(_net.on_prompt_chosen)
	if Net.is_online():
		# Network game: every machine runs the same simulation from the host's seed.
		_seed = Net.game_seed
		rng.seed = _seed
		ui.set_rematch_visible(false)
		Net.seat_left.connect(_net.on_seat_left)
		Net.disconnected.connect(_net.on_disconnected)
		Net.host_migrated.connect(_net.on_host_migrated)
	else:
		rng.randomize()
		_seed = randi()
	ui.save_check = _save_blocker
	ui.save_action = save_game
	var loaded: Dictionary = SaveGame.pending
	SaveGame.pending = {}
	if not loaded.is_empty() and not Net.is_online():
		_seed = int(loaded.get("seed", _seed))
		_new_game(loaded)
	else:
		_new_game()


func _process(delta: float) -> void:
	if Net.has_input(): # nothing waits on the stream in an offline game, or between decisions
		_pump_net()
	_view.update(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(GameInput.CAM_ZOOM_IN):
		_view.zoom_in()
		return
	if event.is_action_pressed(GameInput.CAM_ZOOM_OUT):
		_view.zoom_out()
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_on_click(map.pick(camera, event.position))
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_view.drag(event.relative)
		else:
			_update_hover(map.pick(camera, event.position))
	elif (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) and event.is_pressed() and not event.is_echo():
		# The rebindable battle commands (GameInput): confirm (Enter / Space), cancel (Esc), next element (Tab).
		var accept: bool = event.is_action_pressed(GameInput.CONFIRM)
		var cancel: bool = event.is_action_pressed(GameInput.CANCEL)
		match phase:
			TurnPhase.Phase.PICK_SHOT:
				if accept or cancel:
					_submit_target(HexMap.INVALID) # hold fire
					return
			TurnPhase.Phase.PICK_FACING:
				if accept or cancel:
					_submit_facing(cancel, HexMap.INVALID)
					return
		if event.is_action_pressed(GameInput.NEXT_UNIT):
			_select_next_ready()
		elif cancel:
			if action != "":
				action = ""
				_ms_dest = HexMap.INVALID
				_prepare()
			else:
				ui.show_pause_menu() # Save / Settings / Main Menu (asks about saving first)


# --- Network play ----------------------------------------------------------------
## Every decision goes through HexNet (Net's ordered stream online; offline the same entry points act directly).
func _commit(id: String, hex: Vector2i = HexMap.INVALID) -> void:
	_net.commit(id, hex)


func _submit_target(hex: Vector2i) -> void:
	_net.submit_target(hex)


func _submit_facing(restore: bool, hex: Vector2i) -> void:
	_net.submit_facing(restore, hex)


func _pump_net() -> void:
	_net.pump()


# --- Setup ---------------------------------------------------------------------
## `restore` = a saved game's data (see _capture_state): the same table is rebuilt from its seed and setup,
## then the units, fire, turn and dice are put back as they were. Empty = a fresh skirmish.
func _new_game(restore: Dictionary = {}) -> void:
	if not restore.is_empty():
		_apply_saved_setup(restore)
	SoundFX.warm_up()
	for unit: Unit in units:
		unit.queue_free()
	for wreck in get_tree().get_nodes_in_group("wreck"):
		wreck.queue_free()
	units.clear()
	unit_at.clear()
	Fire.reset()
	_clear_fire_visuals()
	selected = null
	acting = null
	action = ""
	busy = false
	game_over = false
	var forces := SceneRouter.setup.current_forces()
	team_count = forces.size()
	var counts: Array = []
	for force: Array in forces:
		counts.append(force.size())
	var shape := SceneRouter.setup.shape
	var spawns := Deployment.place(shape, counts)
	var all_spawns: Array = []
	for team_spawns: Array in spawns:
		all_spawns.append_array(team_spawns)
	BattleEnv.configure(BattleEnv.decode(SceneRouter.setup.environment)) # optional environmental conditions / off-world setting
	var args := GameSetup.map_args(shape)
	map.generate(_seed, int(args["cols"]), int(args["rows"]), int(args["radius"]), all_spawns, SceneRouter.setup.biome)  # biome: see Biome
	_map_center = GameSetup.map_center(shape)
	UnitModel.camo = UnitModel.camo_for_biome(Biome.resolve(SceneRouter.setup.biome, _seed))
	if restore.is_empty():
		for team in team_count:
			var team_spawns: Array = spawns[team]
			for i in mini(forces[team].size(), team_spawns.size()):
				_spawn_unit(forces[team][i], team, team_spawns[i])
	_view.frame(shape, _map_center)
	turn_number = 1
	ui.hide_result()
	ui.clear_log()
	if not restore.is_empty():
		_restore_state(restore)
		return
	var names: PackedStringArray = []
	for team in team_count:
		names.append(SceneRouter.setup.team_name(team))
	ui.log_message("Skirmish begins: %s." % " vs ".join(names))
	_start_turn()


func _spawn_unit(kind: String, team: int, hex: Vector2i) -> Unit:
	var unit := Unit.new()
	unit.setup(kind, team, hex)
	unit.position = map.standing_position(hex, unit.fly_height)
	unit.face_toward(_map_center) # every force starts facing the middle of the table
	unit.died.connect(_on_unit_died)
	add_child(unit)
	units.append(unit)
	unit_at[hex] = unit
	return unit


# --- Saving and loading ---------------------------------------------------------
## Why the game can't be saved right now ("" = it can). Saving waits for a quiet moment so that nothing is
## half-resolved: no animation running, no dice or hit prompt open, no facing / target being chosen.
func _save_blocker() -> String:
	if Net.is_online():
		return "Saving isn't available in multiplayer games."
	if game_over:
		return "The battle is over."
	if busy or acting != null or TurnPhase.is_mid_action(phase) or ui.is_asking():
		return "Finish the current action first."
	return ""


## Saves under `save_name` (replacing a save of that name). Returns "" on success, otherwise the reason it failed.
func save_game(save_name: String) -> String:
	var blocker := _save_blocker()
	if blocker != "":
		return blocker
	var data := _capture_state()
	data["kind"] = "hex"
	return SaveGame.write(save_name, data)


## What is saved and how it is put back is HexSaveState.
func _capture_state() -> Dictionary:
	return HexSaveState.capture(self)


func _apply_saved_setup(data: Dictionary) -> void:
	HexSaveState.apply_setup(data)


func _restore_state(data: Dictionary) -> void:
	HexSaveState.restore(self, data)


# --- Turn flow ------------------------------------------------------------------
## Turn order, initiative, the next activation and victory live in BattleTurns (shared with the field battle).
func _start_turn() -> void:
	_turns.start_turn()


func _alive_teams() -> Array[int]:
	return _turns.alive_teams()


func _ready_units(team: int) -> Array:
	return _turns.ready_units(team)


func _advance() -> void:
	_turns.advance()


func _rematch() -> void:
	_seed = randi()
	_new_game()


func _to_menu() -> void:
	Net.leave() # no-op offline; online this drops the connection
	SceneRouter.go_to(SceneRouter.MAIN_MENU)


# --- Selection and input ---------------------------------------------------------
func _can_control(unit: Unit) -> bool:
	if game_over or busy or unit == null or not is_instance_valid(unit):
		return false
	return unit.team == active_team and (acting == null or acting == unit) and unit.tokens > 0 and not unit.is_out()


## Same, but also requires that this machine plays the unit's side (always true offline). Used only
## for what this player may click; the simulation itself uses the pure _can_control().
func _i_can_control(unit: Unit) -> bool:
	return _can_control(unit) and Net.controls(unit.team)


func _on_click(hex: Vector2i) -> void:
	_pointer.on_click(hex)


func _on_roster_click(unit: Unit) -> void:
	if not busy and not game_over:
		_select(unit)


func _select(unit: Unit) -> void:
	if selected != null and is_instance_valid(selected):
		selected.set_selected(false)
	selected = unit if unit != null and is_instance_valid(unit) else null
	action = ""
	_ms_dest = HexMap.INVALID
	if selected != null:
		selected.set_selected(true)
		_follow = selected
	_prepare()


func _select_next_ready() -> void:
	if busy or game_over:
		return
	if acting != null:
		_select(acting)
		return
	var candidates := _ready_units(active_team)
	if candidates.is_empty():
		return
	_select(candidates[(candidates.find(selected) + 1) % candidates.size()])


func _update_hover(hex: Vector2i) -> void:
	_pointer.update_hover(hex)


# --- Actions list and marks --------------------------------------------------------
## The action list, panels and highlights are HexHud.
func _actions_for(unit: Unit) -> Array:
	return _hud.actions_for(unit)


func _refresh_ui() -> void:
	_hud.refresh_ui()


func _prepare() -> void:
	_hud.prepare()


func _arm_action(unit: Unit) -> void:
	_hud.arm_action(unit)


func _shot_targets(unit: Unit) -> Dictionary:
	return _hud.shot_targets(unit)


func _charge_targets(unit: Unit) -> Dictionary:
	return _hud.charge_targets(unit)


func _on_action(id: String) -> void:
	_hud.on_action(id)


# --- Starting and finishing an action ----------------------------------------------------
## One element's activation is HexActivation. These are the entry points the combat code, the net handlers and the tests use.
func _begin_action(unit: Unit, token_cost: int = 1) -> void:
	_activation.begin_action(unit, token_cost)


func _end_action(unit: Unit, seen_hexes: Array = [], react: bool = true, cautious: bool = false) -> void:
	await _activation.end_action(unit, seen_hexes, react, cautious)


func _finish_facing(restore: bool) -> void:
	_activation.finish_facing(restore)


func _do_move(hex: Vector2i) -> void:
	await _activation.do_move(hex)


func _do_jump(hex: Vector2i) -> void:
	await _activation.do_jump(hex)


func _do_move_shoot(hex: Vector2i) -> void:
	await _activation.do_move_shoot(hex)


func _do_guard() -> void:
	await _activation.do_guard()


func _do_dig_in() -> void:
	await _activation.do_dig_in()


func _do_reload() -> void:
	await _activation.do_reload()


func _do_nothing() -> void:
	await _activation.do_nothing()


# --- Fire ----------------------------------------------------------------------------------------
## Burning terrain is HexFire; the end of every turn runs its burn phase (BattleTurns looks for this method).
func _burn_phase() -> void:
	await _fire.burn_phase()


func _sync_fire_visuals() -> void:
	_fire.sync_visuals()


func _clear_fire_visuals() -> void:
	_fire.clear_visuals()


# --- Shooting ----------------------------------------------------------------------------------
## Shooting, Guard reactions, charges and close combat are HexCombat; hit allocation and the damage aftermath are
## BattleDamage (shared with the field battle). These are the entry points the rest of the battle uses.
func _do_shoot(target: Unit, aimed: bool) -> void:
	await _combat.do_shoot(target, aimed)


func _resolve_shot(attacker: Unit, target: Unit, dice: int, label: String) -> void:
	await _combat.resolve_shot(attacker, target, dice, label)


func _run_reactions(active: Unit, seen_hexes: Array) -> void:
	await _combat.run_reactions(active, seen_hexes)


func _allocate(target: Unit, hits: int, crits: int, attacker: Unit, head: String) -> void:
	await _combat.damage.allocate(target, hits, crits, attacker, head)


func _finish_damage(unit: Unit) -> void:
	await _combat.damage.finish_damage(unit)


func _auto_stat(unit: Unit) -> String:
	return _combat.damage.auto_stat_of(unit)


func _unlock(unit: Unit) -> void:
	_combat.damage.unlock(unit)


## Where a shot-down flyer lands (BattleDamage asks every battle for this).
func _crash_position(unit: Unit) -> Vector3:
	return map.standing_position(unit.hex, 0.0)


# --- Charge and close combat ------------------------------------------------------------------------
func _do_charge(target: Unit) -> void:
	await _combat.do_charge(target)


func _do_close_combat(break_off: bool) -> void:
	await _combat.do_close_combat(break_off)


# --- Victory and events ----------------------------------------------------------------------------------
func _check_victory() -> bool:
	return _turns.check_victory()


func _on_unit_died(unit: Unit) -> void:
	_unlock(unit)
	units.erase(unit)
	if unit_at.get(unit.hex) == unit:
		unit_at.erase(unit.hex)
	if selected == unit:
		selected = null
	if acting == unit:
		acting = null
	ui.notify("[b]%s destroyed![/b]" % unit.display_name, "danger")

