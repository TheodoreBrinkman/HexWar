class_name UnitModel
extends Node3D
## A unit's 3D model from an animated asset (res://data/assets.json, loaded through AssetDB). It paints the pack's atlas
## with the battlefield's camouflage and the player's team colour, and drives the clips: Idle / Move follow the speed
## the unit is actually travelling at, one-shots (fire, hit reactions, death) play on request, the turret turns toward
## targets and helicopter rotors spin. create() returns null when the asset is unknown or fails to load, so the caller
## keeps the procedural model.

const PAINT_SHADER := preload("res://game/units/team_paint.gdshader")
const CAMO_BY_BIOME := {"desert": "Desert", "badlands": "Desert", "alpine": "Winter"}
const DEFAULT_CAMO := "Woodland"
const FADE := 0.15 # seconds to blend between clips
const MIN_MOVE_MPS := 0.5 # slower than this counts as standing still
const MAX_SPEED_SCALE := 8.0
const TURRET_DPS := 150.0
const DIM_TINT := 0.45
const AXES := {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}

## The camouflage set of the current battlefield (battle.gd sets it from the biome).
static var camo := DEFAULT_CAMO

var asset: Dictionary = {}
var team_color := Color.WHITE

var _body: Node3D
var _player: AnimationPlayer
var _paints: Array[ShaderMaterial] = []
var _track_paints: Array[ShaderMaterial] = []
var _turret: Node3D
var _aim_tween: Tween
var _rotors: Array = [] # {node, axis, dps}
var _last_position := Vector3.ZERO
var _current := "" # the state whose clip is playing ("" = none yet)
var _one_shot := false
var _dead := false
var _track_offset := Vector2.ZERO # texture scroll of the tracks, advanced with the distance travelled


static func camo_for_biome(biome_id: String) -> String:
	return CAMO_BY_BIOME.get(biome_id, DEFAULT_CAMO)


## Null when `asset_id` is unknown or its scene cannot be loaded.
static func create(asset_id: String, color: Color) -> UnitModel:
	var def := AssetDB.get_def(asset_id)
	if def.is_empty():
		return null
	var scene_path: String = def["scene"]
	if not ResourceLoader.exists(scene_path):
		push_warning("UnitModel: asset '%s' scene %s not found; using the procedural model" % [asset_id, scene_path])
		return null
	var scene := load(scene_path) as PackedScene
	if scene == null:
		return null
	var model := UnitModel.new()
	model.asset = def
	model.team_color = color
	if not model._build(scene):
		model.free()
		return null
	return model


func _build(scene: PackedScene) -> bool:
	_body = scene.instantiate() as Node3D
	if _body == null:
		return false
	_body.scale = Vector3.ONE * float(asset["scale"])
	add_child(_body)
	_player = _find_player(_body)
	_paint(_body, false)
	var turret_name: String = asset["turret"]
	if turret_name != "":
		_turret = _find_part(_body, turret_name)
	_setup_rotors()
	_setup_animations()
	return true


func _ready() -> void:
	_last_position = global_position


# --- Look -------------------------------------------------------------------------------------------
func set_team_color(color: Color) -> void:
	team_color = color
	for paint in _paints:
		paint.set_shader_parameter("team_color", color)


## Dims the model once its element has finished its activation (or is knocked out).
func set_dimmed(dimmed: bool) -> void:
	for paint in _paints:
		paint.set_shader_parameter("tint", DIM_TINT if dimmed else 1.0)


## Brief white flash when hit; completes when it has faded.
func flash(duration: float = 0.28) -> void:
	if _paints.is_empty():
		return
	var tween := create_tween()
	tween.tween_method(func(value: float) -> void:
		for paint in _paints:
			paint.set_shader_parameter("flash", value), 1.0, 0.0, duration)
	await tween.finished


func _paint(root: Node, wreck: bool) -> void:
	var cache: Dictionary = {}
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface in mesh_instance.mesh.get_surface_count():
			var source := mesh_instance.mesh.surface_get_material(surface) as BaseMaterial3D
			# Glass and rotor blur are see-through: keep the imported material.
			if source == null or source.albedo_texture == null or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			if not cache.has(source):
				cache[source] = _make_paint(source, wreck)
			mesh_instance.set_surface_override_material(surface, cache[source])


func _make_paint(source: BaseMaterial3D, wreck: bool) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = PAINT_SHADER
	var texture: Texture2D = source.albedo_texture
	var mask: Texture2D = null
	if not wreck:
		# The glTF carries one camouflage; the pack's Textures folder has the others and the team mask.
		var stem := texture.resource_path.get_file().get_basename() # e.g. T_Armour_Woodland
		var prefix := stem.rsplit("_", true, 1)[0] # T_Armour
		var textures_dir := String(asset["scene"]).get_base_dir().get_base_dir().get_base_dir() + "/Textures"
		var atlas := "%s/%s_%s.png" % [textures_dir, prefix, camo]
		if ResourceLoader.exists(atlas):
			texture = load(atlas)
		var mask_path := "%s/%s_TeamMask.png" % [textures_dir, prefix]
		if ResourceLoader.exists(mask_path):
			mask = load(mask_path)
	paint.set_shader_parameter("albedo_tex", texture)
	if mask != null:
		paint.set_shader_parameter("team_mask", mask)
		paint.set_shader_parameter("use_mask", true)
	paint.set_shader_parameter("team_color", team_color)
	paint.set_shader_parameter("roughness_value", source.roughness)
	paint.set_shader_parameter("metallic_value", source.metallic)
	_paints.append(paint)
	if String(source.resource_name).contains("Tracks"):
		_track_paints.append(paint)
	return paint


# --- Parts --------------------------------------------------------------------------------------------
func _find_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_player(child)
		if found != null:
			return found
	return null


## The part whose name ends in "_<suffix>" (the pack names parts <asset>_<Part>).
func _find_part(root: Node, suffix: String) -> Node3D:
	for node in root.find_children("*_" + suffix, "Node3D", true, false):
		if node.name.ends_with("_" + suffix):
			return node
	return null


func _setup_rotors() -> void:
	for entry: Dictionary in asset["rotors"]:
		var part := str(entry.get("part", ""))
		var blades := _find_part(_body, part)
		if blades == null:
			continue
		var spinner := blades
		var blur := _find_part(_body, part + "_Blur")
		if blur != null:
			blades.visible = false # a fast rotor is drawn as its blur disc
			spinner = blur
		_rotors.append({"node": spinner, "axis": AXES.get(str(entry.get("axis", "y")), Vector3.UP), "dps": float(entry.get("dps", 720.0))})


# --- Animation ----------------------------------------------------------------------------------------
func _setup_animations() -> void:
	if _player == null:
		return
	for state: String in asset["loop"]:
		var clip := _clip_for(state)
		if clip != "":
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_strip_turret_rotation()
	_player.animation_finished.connect(_on_clip_finished)


## The clips that move the turret (hit reactions, death) would snap it back to the bow, so only the traverse
## clip keeps its turret rotation; the turret is aimed from code.
func _strip_turret_rotation() -> void:
	if _turret == null:
		return
	for clip in _player.get_animation_list():
		if clip.contains("Traverse"):
			continue
		var animation := _player.get_animation(clip)
		for track in range(animation.get_track_count() - 1, -1, -1):
			var path := animation.track_get_path(track)
			if animation.track_get_type(track) == Animation.TYPE_ROTATION_3D and path.get_name_count() > 0 and path.get_name(path.get_name_count() - 1) == _turret.name:
				animation.remove_track(track)


## The clip of a state, or "" when this asset has none.
func _clip_for(state: String) -> String:
	var clip: String = asset["animations"].get(state, "")
	return clip if clip != "" and _player != null and _player.has_animation(clip) else ""


func _play_state(state: String) -> void:
	_current = state
	var clip := _clip_for(state)
	if clip != "":
		_player.play(clip, FADE)


func _on_clip_finished(_clip: StringName) -> void:
	if _dead:
		return
	if _one_shot:
		_one_shot = false
		_current = "" # Idle / Move resumes next frame


## Plays a one-shot clip of `state` (falling back to `fallback`). False when the asset has neither.
func _play_once(state: String, fallback: String = "") -> bool:
	var clip := _clip_for(state)
	if clip == "" and fallback != "":
		clip = _clip_for(fallback)
	if clip == "":
		return false
	_one_shot = true
	_current = state
	_player.speed_scale = 1.0
	_player.play(clip, 0.05)
	return true


## The main weapon fires (recoil clip). Call after aim_at() has turned the turret.
func play_fire() -> void:
	_play_once("fire", "fire_alt")


## Hit reaction, from the side the shot came from (`from_world` = the attacker's position).
func play_hit(from_world: Vector3) -> void:
	if _dead:
		return
	var local := to_local(from_world)
	var state := "hit_front"
	if absf(local.x) > absf(local.z):
		state = "hit_left" if local.x > 0.0 else "hit_right" # the model faces +Z, so +X is its left
	elif local.z < 0.0:
		state = "hit_rear"
	_play_once(state)


## Turns the turret toward a world point; returns how long the turn takes.
func aim_at(world_point: Vector3) -> float:
	if _turret == null or _dead:
		return 0.0
	var local := _body.global_transform.affine_inverse() * world_point
	var target := atan2(local.x, local.z)
	var delta := wrapf(target - _turret.rotation.y, -PI, PI)
	var duration := clampf(absf(rad_to_deg(delta)) / TURRET_DPS, 0.05, 0.8)
	if _aim_tween != null:
		_aim_tween.kill()
	_aim_tween = create_tween()
	_aim_tween.tween_property(_turret, "rotation:y", _turret.rotation.y + delta, duration)
	return duration


## Rotors stop turning (a helicopter that has been knocked out of the air).
func stop_rotors() -> void:
	_rotors.clear()


## Plays the death clip, then swaps to the burnt wreck mesh when the pack has one. Completes when done.
func play_death() -> void:
	_dead = true
	_rotors.clear()
	var clip := _clip_for("death")
	if clip != "":
		_player.speed_scale = 1.0
		_player.play(clip, 0.05)
		await get_tree().create_timer(_player.get_animation(clip).length).timeout
	_swap_to_wreck()


func _swap_to_wreck() -> void:
	var path: String = asset["destroyed"]
	if path == "" or not ResourceLoader.exists(path):
		set_dimmed(true)
		return
	var wreck_scene := load(path) as PackedScene
	var wreck := wreck_scene.instantiate() as Node3D if wreck_scene != null else null
	if wreck == null:
		set_dimmed(true)
		return
	_body.queue_free()
	_body = wreck
	_body.scale = Vector3.ONE * float(asset["scale"])
	add_child(_body)
	_paints.clear()
	_track_paints.clear()
	_player = null
	_turret = null
	_paint(_body, true)


func _process(delta: float) -> void:
	for rotor: Dictionary in _rotors:
		(rotor["node"] as Node3D).rotate_object_local(rotor["axis"], deg_to_rad(float(rotor["dps"])) * delta)
	if _dead or delta <= 0.0:
		return
	var moved := global_position.distance_to(_last_position)
	_last_position = global_position
	var speed := moved / delta
	var moving := speed > MIN_MOVE_MPS
	var track_u := float(asset["track_u_per_m"])
	if moving and track_u != 0.0:
		_track_offset.x -= track_u * moved # kept here: reading it back from the shader each frame allocates
		for paint in _track_paints:
			paint.set_shader_parameter("uv_offset", _track_offset)
	if _one_shot or _player == null:
		return
	if moving:
		if _current != "move":
			_play_state("move")
		if _clip_for("move") != "":
			_player.speed_scale = clampf(speed / float(asset["move_ref_mps"]), 0.5, MAX_SPEED_SCALE)
	elif _current != "idle":
		_play_state("idle")
		_player.speed_scale = 1.0
