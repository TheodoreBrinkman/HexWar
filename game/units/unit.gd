extends Node3D
## A combat element. Its stat line (C, M, F, A, D), abilities and look come from res://data/units.json
## (see UnitDB); the rules that act on it live in res://game/rules/ and the turn flow in battle.gd.
##
## Stats follow the Hardwar rulebook: every hit lowers one active stat by 1 and fills the Damage Bar.
## M = 0 immobilised, F = 0 disarmed, D = 0 deactivated, A = 0 destroyed.

signal died(unit: Node3D)

const HexGrid = preload("res://game/hex/hex_grid.gd")
const ProceduralModel = preload("res://game/units/procedural_model.gd")

## World units are meters. Each procedural model below is authored at an arbitrary size;
## this is the height of its tallest part, so the body can be scaled to the unit's
## `height` (meters) from units.json.
const MODEL_HEIGHTS := {"mech": 1.18, "tank": 0.72, "artillery": 0.72, "wheeled": 0.64, "hover": 0.54, "vtol": 0.8, "infantry": 0.84}
const DAMAGE_LIMIT := 12 # boxes in the Damage Bar
const TURN_TIME_MIN := 0.04 # seconds to turn toward the next leg of a move (plus the per-radian part)
const TURN_TIME_PER_RADIAN := 0.12 # (a half turn takes about 0.4 s; a straight leg costs nothing)
const SQUAD_SPREAD := 1.5 # meters from the squad center to each soldier
## Up to GameSetup.MAX_PLAYERS forces. (The selection ring is yellow, so no team uses yellow.)
## These are the defaults; a player's faction can override them (use SceneRouter.setup.team_color() / team_name()).
const TEAM_COLORS: Array[Color] = GameSetup.DEFAULT_TEAM_COLORS
const TEAM_NAMES: Array[String] = GameSetup.DEFAULT_TEAM_NAMES
const STAT_NAMES := {"m": "Mobility", "f": "Firepower", "a": "Armour", "d": "Defence"}

# Rules numbers (the rulebook's, not tuning).
const DUG_IN_COVER := 3 # extra range for anyone shooting at a dug-in element
const FULL_ARC := 360.0 # degrees: alert elements and Cautious movers see all around
const FRONT_ARC := 180.0 # degrees: normal arc of vision and of fire
# Motion and effects (seconds, metres, radians).
const MIN_LEG := 0.01 # a leg shorter than this is not walked
const MIN_TURN := 0.02 # a turn smaller than this is skipped
const LEG_TIME := 0.22 # seconds to walk one leg of a move
const JUMP_TIME := 0.55
const JUMP_ARC_BASE := 5.0 # peak height of a jump: this plus a share of its length
const JUMP_ARC_PER_M := 0.15
const GRAVITY := 9.8 # crash fall time
const FALL_TIME_MIN := 0.35
const FALL_TIME_MAX := 1.2
const CRASH_TILT_X := 0.3 # a crashing flyer pitches and rolls as it falls...
const CRASH_TILT_Z := 0.4
const WRECK_TILT_X := 0.12 # ...and settles at a smaller tilt when it ends up a wreck
const WRECK_TILT_Z := 0.16
const SETTLE_TIME := 0.18
const SHRINK_TIME := 0.3 # procedural models shrink away when destroyed
const AIM_LEAD := 0.15 # extra wait after the turret has turned, before the shot leaves
const FLASH_TIME := 0.28 # asset model hit flash
const FLASH_IN := 0.08 # procedural model hit flash (white, then back)
const FLASH_OUT := 0.2
const DIM_DARKEN := 0.55 # how much a spent element's colour is darkened
const SELECT_COLOR := Color(1.0, 0.9, 0.2)
# The team ring and the name label.
const RING_RADIUS := 0.58 # of a hex's size
const RING_HEIGHT := 0.2
const RING_LIFT := 0.1 # the ring's centre above the ground
const LABEL_PIXEL_SIZE := 0.008
const LABEL_FONT_SIZE := 40
const LABEL_OUTLINE_SIZE := 12
const LABEL_RAISE := 1.2 # metres above the model
# Movement sound: the loop fades with the speed the unit really travels at.
const SILENT_DB := -80.0
const AUDIBLE_DB := -60.0 # below this the loop is stopped
const MOVING_SPEED := 0.5 # m/s above which a unit counts as moving
const PITCH_BASE := 0.85
const PITCH_SPEED_SPAN := 60.0 # m/s over which the pitch rises
const PITCH_RISE := 0.5
const FADE_DB_PER_SECOND := 120.0

var kind: String # unit id in units.json
var team: int
var hex: Vector2i
var display_name: String
var unit_type: String # walker, vehicle, trooper, aircraft
var movement_type: String
var move_profile: Dictionary # from Movement.profile(), used by MoveRules
var abilities: Array[String] = []

var c: int # Class
var m: int # current Mobility
var f: int # current Firepower
var a: int # current Armour
var d: int # current Defence
var max_m: int
var max_f: int
var max_a: int
var max_d: int
var damage_taken := 0 # the Damage Bar; never repaired

var height_m: float # overall height in meters (one soldier's height for infantry)
var squad_size := 1 # bodies shown (infantry squads); they disappear as the element is damaged
var fly_height: float # meters above the hex top (water surface over water); 0 walks on the land

var tokens := 0 # Action Tokens left this turn
var activated := false # has begun (or finished) its activation this turn
var guarding := false # holds a Guard token: may react to an enemy action
var dug_in := false # +3 cover until it moves
var alert_now := false # a Cautious move gives a 360 degree arc of vision for the next action
var jets_ready := true # Jump Jets are exhausted after a jump and need a Reload
var locked_with: Node3D = null # opponent in close combat
var fid := -1 # height-map battles: the element's number, the same on every machine (decisions name elements by it)

var munition := "" # projectile visual id (munitions.json); "" = default
var _move_player: AudioStreamPlayer3D # looping engine / footsteps (sounds.json)
var _move_base_db := 0.0
var _move_idle_db := SILENT_DB
var _last_position := Vector3.ZERO
var _ring: MeshInstance3D
var _model: UnitModel # Steelfront asset model; null = procedural fallback
var _torso_material: StandardMaterial3D
var _ring_material: StandardMaterial3D
var _label: Label3D
var _members: Array[Node3D] = []


func setup(unit_id: String, unit_team: int, start_hex: Vector2i) -> void:
	kind = unit_id
	team = unit_team
	hex = start_hex
	var data := UnitDB.get_def(unit_id)
	display_name = data["name"]
	unit_type = data["type"]
	movement_type = data["movement"]
	move_profile = Movement.profile(movement_type)
	abilities = data["abilities"].duplicate()
	c = data["c"]
	m = data["m"]
	f = data["f"]
	a = data["a"]
	d = data["d"]
	max_m = m
	max_f = f
	max_a = a
	max_d = d
	munition = data.get("munition", "")
	height_m = data["height"]
	squad_size = data["squad_size"]
	fly_height = move_profile["hover_height"]
	_build_visuals(data)
	_setup_move_audio(data.get("move_sound", ""))
	_update_label()


# --- Rules state ------------------------------------------------------------------------
func team_color() -> Color:
	return SceneRouter.setup.team_color(team)


func has_ability(ability: String) -> bool:
	return abilities.has(ability)


## The Damage Bar is 12 boxes on every card: the most cumulative damage any element can survive,
## whatever its stats and however much it is repaired (repairs restore stats, never the bar).
func max_damage() -> int:
	return DAMAGE_LIMIT


func is_destroyed() -> bool:
	return a <= 0


func is_deactivated() -> bool:
	return d <= 0


func is_immobilised() -> bool:
	return m <= 0


func is_disarmed() -> bool:
	return f <= 0


## Out of the fight: destroyed, deactivated, or both disarmed and immobilised (the rulebook counts
## those as destroyed for victory purposes).
func is_out() -> bool:
	return is_destroyed() or is_deactivated() or (is_immobilised() and is_disarmed())


func in_close_combat() -> bool:
	return locked_with != null and is_instance_valid(locked_with)


## Facing as a flat world vector (the model's forward is +Z).
func forward() -> Vector3:
	return Vector3(sin(rotation.y), 0.0, cos(rotation.y))


## Alert elements, and elements that made a Cautious move earlier in the activation, see all around.
func arc_of_vision() -> float:
	return FULL_ARC if has_ability("alert") or alert_now else FRONT_ARC


func arc_of_fire() -> float:
	return FRONT_ARC


func sees(point: Vector3) -> bool:
	return Rules.in_arc(forward(), position, point, arc_of_vision())


## Extra range added for anyone shooting at this element from cover it provides itself.
func dug_in_cover() -> int:
	return DUG_IN_COVER if dug_in else 0


## Stats a hit may be put on (the commander picks one; 0 means already knocked out).
func allocatable_stats() -> Array[String]:
	var out: Array[String] = []
	for stat: String in ["m", "f", "a", "d"]:
		if get(stat) > 0:
			out.append(stat)
	return out


## Applies one point of damage to `stat` ("m", "f", "a" or "d") and fills the Damage Bar.
func apply_hit(stat: String) -> void:
	if get(stat) <= 0:
		return
	set(stat, get(stat) - 1)
	damage_taken = mini(damage_taken + 1, max_damage())
	if stat == "m" and m <= 0:
		dug_in = false
	if damage_taken >= DAMAGE_LIMIT:
		a = 0 # the Damage Bar is full: destroyed whatever is left of its stats
	_update_label()


func begin_turn() -> void:
	activated = false
	guarding = false
	alert_now = false
	tokens = 0 if is_out() else Rules.ACTION_TOKENS
	if is_out():
		activated = true
	_update_tint()


func spend_token(count: int = 1) -> void:
	tokens = maxi(tokens - count, 0)


## Short stat line for the HUD, e.g. "C2  M4/5  F3  A2  D3".
func stat_line() -> String:
	return "C%d   M%s   F%s   A%s   D%s" % [c, _stat(m, max_m), _stat(f, max_f), _stat(a, max_a), _stat(d, max_d)]


func _stat(value: int, maximum: int) -> String:
	return str(value) if value == maximum else "%d/%d" % [value, maximum]


## Status words (damage states, guard, dug in...).
func status_text() -> String:
	var parts: PackedStringArray = []
	if is_destroyed():
		parts.append("DESTROYED")
	elif is_deactivated():
		parts.append("Deactivated")
	else:
		if is_immobilised():
			parts.append("Immobilised")
		if is_disarmed():
			parts.append("Disarmed")
	if guarding:
		parts.append("On guard")
	if dug_in:
		parts.append("Dug in")
	if in_close_combat():
		parts.append("In close combat")
	if has_ability("jump_jets") and not jets_ready:
		parts.append("Jump jets spent")
	return ", ".join(parts)


func set_selected(selected: bool) -> void:
	_ring_material.albedo_color = SELECT_COLOR if selected else team_color()
	_ring_material.emission = _ring_material.albedo_color


# --- Motion ------------------------------------------------------------------------------
## Walks the unit along world-space points, then awaits completion.
## The unit turns (by the short way round) to face each leg before travelling it, so it always moves forward. Each
## leg's direction is measured from the previous point, not from the start.
func move_along(points: Array[Vector3]) -> void:
	var tween := create_tween()
	var previous := position
	var yaw := rotation.y
	for point in points:
		var direction := point - previous
		direction.y = 0.0
		if direction.length() > MIN_LEG:
			var target_yaw := atan2(direction.x, direction.z)
			var turn := absf(angle_difference(yaw, target_yaw))
			if turn > MIN_TURN:
				var from_yaw := yaw
				tween.tween_method(
					func(t: float) -> void: rotation.y = lerp_angle(from_yaw, target_yaw, t),
					0.0, 1.0, TURN_TIME_MIN + TURN_TIME_PER_RADIAN * turn
				)
			yaw = target_yaw
		tween.tween_property(self, "position", point, LEG_TIME)
		previous = point
	await tween.finished
	rotation.y = yaw # (keeps the heading exact once the tween is done)


## Leaps to a world-space point in an arc, then awaits completion.
func jump_to(point: Vector3) -> void:
	var from := position
	face_toward(point)
	var arc := JUMP_ARC_BASE + from.distance_to(point) * JUMP_ARC_PER_M # meters
	var tween := create_tween()
	tween.tween_method(
		func(t: float) -> void: position = from.lerp(point, t) + Vector3(0.0, sin(t * PI) * arc, 0.0),
		0.0, 1.0, JUMP_TIME
	)
	await tween.finished
	position = point


func face_toward(target: Vector3) -> void:
	var direction := target - position
	direction.y = 0.0
	if direction.length() > MIN_LEG:
		rotation.y = atan2(direction.x, direction.z)


## Brief white flash when hit.
## `from_pos` (world) picks the front/rear/side hit-reaction clip on asset models.
func flash_hit(from_pos: Vector3 = Vector3.INF) -> void:
	if _model != null:
		if from_pos != Vector3.INF:
			_model.play_hit(from_pos)
		await _model.flash(FLASH_TIME)
		return
	var flash := create_tween()
	flash.tween_property(_torso_material, "albedo_color", Color.WHITE, FLASH_IN)
	flash.tween_property(_torso_material, "albedo_color", team_color(), FLASH_OUT)
	await flash.finished
	_update_tint()


func _setup_move_audio(override: String) -> void:
	var loop := SoundFX.make_loop(SoundFX.movement_sound_for(movement_type, override))
	if loop.is_empty():
		return
	_move_player = loop["player"]
	_move_base_db = loop["base_db"]
	_move_idle_db = loop["idle_db"]
	add_child(_move_player)
	_last_position = position
	# Rotors keep turning while hovering: _process starts the loop once the unit is in the tree
	# (setup() runs before the unit is added, where play() would fail).


## Silences the movement loop for good (destroyed, or a flyer that has crashed).
func _stop_move_audio() -> void:
	if _move_player != null:
		_move_player.stop()
		_move_player.queue_free()
		_move_player = null


## The movement loop follows the speed the unit actually travels at: it fades in while moving (pitch rises with
## speed) and out when it stops.
func _process(delta: float) -> void:
	if _move_player == null:
		set_process(false) # no engine loop (none defined, or the engine is dead): nothing left to follow per frame
		return
	if delta <= 0.0:
		return
	var speed := position.distance_to(_last_position) / delta
	_last_position = position
	var moving := speed > MOVING_SPEED
	var target_db := (_move_base_db if moving else _move_idle_db) if SoundFX.enabled else SILENT_DB
	if moving:
		_move_player.pitch_scale = PITCH_BASE + clampf(speed / PITCH_SPEED_SPAN, 0.0, PITCH_RISE)
	var db := move_toward(_move_player.volume_db, target_db + SoundFX.volume_db, FADE_DB_PER_SECOND * delta)
	_move_player.volume_db = db
	if db <= AUDIBLE_DB:
		if _move_player.playing:
			_move_player.stop()
	elif not _move_player.playing:
		_move_player.play()


## A flying element that is destroyed or immobilised drops to the terrain below (`ground` = the standing
## position on its hex at ground level). It stays grounded afterwards. `wrecked` = it ends up a wreck, so it
## comes down tilted; an immobilised one settles level.
func crash_to(ground: Vector3, wrecked: bool) -> void:
	if fly_height <= 0.0:
		return
	fly_height = 0.0
	_stop_move_audio() # the engine is dead
	var drop := maxf(position.y - ground.y, 0.0)
	var fall_time := clampf(sqrt(2.0 * drop / GRAVITY), FALL_TIME_MIN, FALL_TIME_MAX) # free fall under gravity
	if _model != null:
		_model.stop_rotors()
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "position:y", ground.y, fall_time).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	var side := 1.0 if (hex.x + hex.y) % 2 == 0 else -1.0
	if _model != null:
		tween.tween_property(_model, "rotation:x", CRASH_TILT_X, fall_time)
		tween.tween_property(_model, "rotation:z", CRASH_TILT_Z * side, fall_time)
	await tween.finished
	SoundFX.play_at(self, "crash", global_position)
	if _ring != null:
		_ring.position.y = RING_LIFT
	if _model != null:
		var settle := create_tween().set_parallel(true)
		var tilt := 1.0 if wrecked else 0.0
		settle.tween_property(_model, "rotation:x", WRECK_TILT_X * tilt, SETTLE_TIME)
		settle.tween_property(_model, "rotation:z", WRECK_TILT_Z * side * tilt, SETTLE_TIME)
		await settle.finished


## Removes a destroyed element from the board.
func destroy() -> void:
	died.emit(self)
	_stop_move_audio()
	if get_parent() != null:
		SoundFX.play_at(get_parent(), "explosion", global_position)
	if _model != null:
		# Play the death clip, leave a wreck on the hex (cleared when a new game starts).
		_label.visible = false
		for child in get_children():
			if child is MeshInstance3D:
				child.visible = false # the team ring
		add_to_group("wreck")
		await _model.play_death()
		return
	var shrink := create_tween()
	shrink.tween_property(self, "scale", Vector3.ONE * 0.01, SHRINK_TIME)
	await shrink.finished
	queue_free()


func refresh() -> void:
	_update_label()
	_update_tint()


## Everything a saved game needs to bring this element back (see SaveGame / battle.gd). `locked_with` is
## stored by the battle, as an index into its unit list.
func export_state() -> Dictionary:
	return {
		"kind": kind, "team": team, "hex": [hex.x, hex.y], "rot": rotation.y,
		"m": m, "f": f, "a": a, "d": d, "damage": damage_taken,
		"tokens": tokens, "activated": activated, "guarding": guarding, "dug_in": dug_in,
		"alert_now": alert_now, "jets_ready": jets_ready,
		"grounded": float(move_profile.get("hover_height", 0.0)) > 0.0 and fly_height <= 0.0, # a flyer that crashed
	}


## The reverse of export_state(), applied to a freshly set-up unit. The caller places it on the map.
func import_state(s: Dictionary) -> void:
	m = clampi(int(s.get("m", m)), 0, max_m)
	f = clampi(int(s.get("f", f)), 0, max_f)
	a = clampi(int(s.get("a", a)), 0, max_a)
	d = clampi(int(s.get("d", d)), 0, max_d)
	damage_taken = clampi(int(s.get("damage", 0)), 0, DAMAGE_LIMIT)
	tokens = int(s.get("tokens", tokens))
	activated = bool(s.get("activated", false))
	guarding = bool(s.get("guarding", false))
	dug_in = bool(s.get("dug_in", false))
	alert_now = bool(s.get("alert_now", false))
	jets_ready = bool(s.get("jets_ready", true))
	rotation.y = float(s.get("rot", rotation.y))
	if bool(s.get("grounded", false)):
		fly_height = 0.0 # it came down earlier and stays on the ground
		_stop_move_audio()
		if _model != null:
			_model.stop_rotors()
		if _ring != null:
			_ring.position.y = RING_LIFT
	refresh()


func _update_label() -> void:
	# The second line names the side, so friend and foe never depend on telling the team colours apart.
	_label.text = "%s  %d/%d\n%s" % [display_name, max_damage() - damage_taken, max_damage(), SceneRouter.setup.team_name(team)]
	_update_members()


## Squads lose visible soldiers as the Damage Bar fills (always at least one while not destroyed).
func _update_members() -> void:
	if _members.is_empty():
		return
	var alive := ceili(float(max_damage() - damage_taken) / max_damage() * _members.size()) if a > 0 else 0
	for i in _members.size():
		_members[i].visible = i < alive


## Turns the turret toward a world point (asset models only) and plays the fire animation.
## Returns the seconds to wait before the shot should leave the barrel.
func aim_and_fire(world_point: Vector3) -> float:
	if _model == null:
		return 0.0
	var t := _model.aim_at(world_point)
	get_tree().create_timer(t).timeout.connect(_model.play_fire)
	return t + AIM_LEAD


func _update_tint() -> void:
	var dim := (activated and tokens <= 0) or is_out()
	if _model != null:
		_model.set_dimmed(dim)
		return
	_torso_material.albedo_color = team_color().darkened(DIM_DARKEN) if (activated and tokens <= 0) or is_out() else team_color()


# --- Visuals -----------------------------------------------------------------------
func _build_visuals(data: Dictionary) -> void:
	var model: String = data["model"]
	var body_scale: float = height_m / MODEL_HEIGHTS[model]
	_torso_material = ProceduralModel.material(team_color(), 0.4, 0.3)
	var dark := ProceduralModel.material(Color(0.14, 0.15, 0.18), 0.6, 0.5)

	# Team ring stays on the ground even when the unit floats above it.
	_ring_material = StandardMaterial3D.new()
	_ring_material.albedo_color = team_color()
	_ring_material.emission_enabled = true
	_ring_material.emission = team_color()
	_ring_material.emission_energy_multiplier = 0.8
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = HexGrid.SIZE * RING_RADIUS
	ring_mesh.bottom_radius = HexGrid.SIZE * RING_RADIUS
	ring_mesh.height = RING_HEIGHT
	ring_mesh.radial_segments = 6
	var ring := MeshInstance3D.new()
	ring.mesh = ring_mesh
	ring.position.y = RING_LIFT - fly_height
	_ring = ring
	ring.material_override = _ring_material
	add_child(ring)

	# A Steelfront asset replaces the procedural body; no asset (or a load failure) falls back to it.
	var asset_id: String = data.get("asset", "")
	if asset_id != "":
		_model = UnitModel.create(asset_id, team_color())
		if _model == null:
			push_warning("Unit '%s': asset '%s' failed to load; using the procedural model" % [kind, asset_id])
	if _model != null:
		add_child(_model)
		_add_label()
		return

	var body := Node3D.new()
	body.scale = Vector3.ONE * body_scale
	add_child(body)
	_members = ProceduralModel.build(body, model, _torso_material, dark, float(data["barrel"]), body_scale, squad_size, SQUAD_SPREAD)
	_add_label()


func _add_label() -> void:
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.pixel_size = LABEL_PIXEL_SIZE * HexGrid.SIZE # keeps the text a constant size relative to the hexes
	_label.font_size = LABEL_FONT_SIZE
	_label.outline_size = LABEL_OUTLINE_SIZE
	_label.position.y = height_m + LABEL_RAISE
	add_child(_label)


