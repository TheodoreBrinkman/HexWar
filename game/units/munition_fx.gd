class_name MunitionFX
extends RefCounted
## What a shot looks like in flight: a glowing bolt, a tracer, or a Steelfront munition model (res://data/munitions.json),
## flown from the muzzle to the target with an optional lob, a trail, a salvo and an impact flash. Cosmetic only.
## Units choose one with "munition" in their unit json; anything unknown falls back to DEFAULT_ID.

const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/munitions.json"
const PACK_ROOT := "res://assets/steelfront/Steelfront_MissilesMunitions_v1.0"
const DEFAULT_ID := "energy_bolt"
const MIN_FLIGHT := 0.25 # seconds a shot takes at the least and the most, whatever the distance
const MAX_FLIGHT := 1.8

# Defaults for the fields a munition leaves out (munitions.json).
const DEFAULT_LENGTH_M := 2.0
const DEFAULT_SIZE := 0.5
const DEFAULT_SPEED := 100.0 # m/s
const DEFAULT_IMPACT := 2.0 # flash radius, metres
const DEFAULT_SALVO_GAP := 0.08 # seconds between the rounds of a salvo
const FALLBACK_IMPACT := 2.5 # the built-in energy bolt used when the file is unreadable

# Flight.
const SPREAD_VERTICAL := 0.3 # a salvo's scatter is this much flatter up and down
const ARC_SHAPE := 4.0 # height of a lob at time t is arc * ARC_SHAPE * t * (1 - t): a parabola that peaks at `arc`
const MIN_AIM_LENGTH := 0.001
const FLAT_AIM := 0.99 # a shot this close to straight up or down is oriented with another up vector
const TRAIL_LINGER := 0.1 # seconds a spent trail is kept after its particles have gone
const GLOW_ENERGY := 3.0 # emission strength of bolts and tracers
const MIN_MODEL_SIZE := 0.0001 # a model smaller than this (metres) counts as empty
const SQUARE_ON := 1.05 # a model's longest side must beat the next by this factor to be turned along +Z

# Trails: size and lifetime in metres / seconds, amount of particles, rise in m/s; `color` overrides the shot's own.
const TRAIL_STYLES := {
	"smoke": {"color": Color(0.78, 0.78, 0.8, 0.7), "size": 0.9, "life": 0.9, "amount": 32, "rise": 0.6},
	"fire": {"color": Color(1.0, 0.62, 0.2, 0.9), "size": 0.6, "life": 0.45, "amount": 32, "rise": 0.0},
	"tracer": {"size": 0.25, "life": 0.18, "amount": 20, "rise": 0.0},
}
const TRAIL_ALPHA := 0.9
const TRAIL_EMIT_SHARE := 0.3 # emission radius as a share of the particle size
const TRAIL_SIZE_JITTER := 1.4
const TRAIL_MESH_SEGMENTS := 8
const TRAIL_MESH_RINGS := 4
const PLASMA_MIN_GREEN := 0.9 # a fire trail on a shot this green (and not red) keeps the shot's colour
const PLASMA_MAX_RED := 0.7

# The impact flash.
const IMPACT_TIME := 0.25
const IMPACT_START := 0.4 # of the radius
const IMPACT_END := 2.0
const IMPACT_ALPHA := 0.9
const IMPACT_WARMTH := 0.5 # how far the flash is pulled toward IMPACT_HOT
const IMPACT_HOT := Color(1.0, 0.85, 0.5)

static var _defs: Dictionary = {}
static var _scenes: Dictionary = {}


static func ids() -> Array:
	_ensure_loaded()
	return _defs.keys()


static func has_munition(id: String) -> bool:
	_ensure_loaded()
	return _defs.has(id)


## The normalized definition of `id` (the default munition when it is unknown).
static func get_def(id: String) -> Dictionary:
	_ensure_loaded()
	return _defs.get(id, _defs[DEFAULT_ID])


## Forgets everything loaded, so the next use reloads (the active mods changed).
static func reset() -> void:
	_defs = {}
	_scenes = {}


static func _ensure_loaded() -> void:
	if not _defs.is_empty():
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var raw: Dictionary = parsed.get("munitions", {}) if typeof(parsed) == TYPE_DICTIONARY else {}
	if raw.is_empty():
		push_error("MunitionFX: could not read %s" % PATH)
		raw = {DEFAULT_ID: {"kind": "bolt"}}
	for mod_file in Mods.files("munitions"):
		var incoming: Dictionary = Mods.read_json(mod_file["path"]).get("munitions", {})
		for id: String in incoming:
			if id.begins_with("_") or typeof(incoming[id]) != TYPE_DICTIONARY:
				continue
			var mod_entry: Dictionary = (incoming[id] as Dictionary).duplicate()
			if mod_entry.has("file"):
				var model_path := Mods.mod_path(mod_file, str(mod_entry["file"]))
				mod_entry["file"] = model_path if Mods.is_model_path(model_path) else ""
			Mods.merge(raw, {id: mod_entry}, mod_file["mod"], "munition", mod_file["overrides"])
	for id: String in raw:
		if id.begins_with("_"):
			continue
		var entry: Dictionary = raw[id]
		DataSchema.check("munition", id, entry)
		_defs[id] = {
			"id": id,
			"kind": str(entry.get("kind", "bolt")),
			"file": str(entry.get("file", "")),
			"length_m": float(entry.get("length_m", DEFAULT_LENGTH_M)),
			"flip": bool(entry.get("flip", false)),
			"size": float(entry.get("size", DEFAULT_SIZE)),
			"speed": maxf(float(entry.get("speed", DEFAULT_SPEED)), 1.0),
			"arc": float(entry.get("arc", 0.0)),
			"arc_min": float(entry.get("arc_min", 0.0)),
			"trail": str(entry.get("trail", "none")),
			"color": str(entry.get("color", "team")),
			"impact": float(entry.get("impact", DEFAULT_IMPACT)),
			"salvo": maxi(int(entry.get("salvo", 1)), 1),
			"salvo_gap": float(entry.get("salvo_gap", DEFAULT_SALVO_GAP)),
			"spread": float(entry.get("spread", 0.0)),
			"fire_sound": str(entry.get("fire_sound", "")), # sounds.json ids; "" = the table in sounds.json
			"impact_sound": str(entry.get("impact_sound", "")),
		}
	if not _defs.has(DEFAULT_ID):
		_defs[DEFAULT_ID] = {"id": DEFAULT_ID, "kind": "bolt", "file": "", "length_m": DEFAULT_LENGTH_M, "flip": false, "size": DEFAULT_SIZE, "speed": DEFAULT_SPEED, "arc": 0.0, "arc_min": 0.0, "trail": "none", "color": "team", "impact": FALLBACK_IMPACT, "salvo": 1, "salvo_gap": DEFAULT_SALVO_GAP, "spread": 0.0, "fire_sound": "", "impact_sound": ""}


# --- Flight -------------------------------------------------------------------------------------------
## Fires the munition `id` from `from` to `to` (world points) and completes when the last projectile has landed.
## `host` is the node the projectiles are added to (the battle).
static func fire(host: Node3D, id: String, from: Vector3, to: Vector3, team_color: Color) -> void:
	var def := get_def(id)
	var state := {"left": int(def["salvo"])}
	for i in int(def["salvo"]):
		var aim := to
		if i > 0 and float(def["spread"]) > 0.0:
			aim += Vector3(randf_range(-1.0, 1.0), randf_range(-SPREAD_VERTICAL, SPREAD_VERTICAL), randf_range(-1.0, 1.0)) * float(def["spread"])
		_fly(host, def, from, aim, team_color, float(def["salvo_gap"]) * i, state)
	while int(state["left"]) > 0 and host.is_inside_tree():
		await host.get_tree().process_frame


static func _fly(host: Node3D, def: Dictionary, from: Vector3, to: Vector3, team_color: Color, delay: float, state: Dictionary) -> void:
	if delay > 0.0:
		await host.get_tree().create_timer(delay).timeout
	var colour := _colour(def, team_color)
	var proj := make_projectile(def, team_color)
	host.add_child(proj)
	proj.position = from
	SoundFX.play_at(host, SoundFX.fire_sound_for(def), from)
	var trail := _make_trail(def, colour)
	if trail != null:
		proj.add_child(trail)
	var dist := from.distance_to(to)
	var duration := clampf(dist / float(def["speed"]), MIN_FLIGHT, MAX_FLIGHT)
	var arc := 0.0
	if float(def["arc"]) > 0.0:
		arc = maxf(dist * float(def["arc"]), float(def["arc_min"]))
	var oriented: bool = def["kind"] != "bolt"
	var tween := host.create_tween()
	tween.tween_method(func(t: float) -> void:
		proj.position = from.lerp(to, t) + Vector3.UP * (arc * ARC_SHAPE * t * (1.0 - t))
		if oriented:
			var dir := (to - from) + Vector3.UP * (arc * ARC_SHAPE * (1.0 - 2.0 * t))
			if dir.length() > MIN_AIM_LENGTH:
				var up := Vector3.UP if absf(dir.normalized().y) < FLAT_AIM else Vector3.RIGHT
				proj.look_at(proj.position - dir, up), # the model's nose is +Z; look_at aims -Z
		0.0, 1.0, duration)
	await tween.finished
	if trail != null: # leave the trail to fade where it is
		trail.reparent(host)
		trail.emitting = false
		host.get_tree().create_timer(trail.lifetime + TRAIL_LINGER).timeout.connect(trail.queue_free)
	proj.queue_free()
	_impact(host, to, colour, float(def["impact"]))
	SoundFX.play_at(host, SoundFX.impact_sound_for(def), to)
	state["left"] = int(state["left"]) - 1


static func _colour(def: Dictionary, team_color: Color) -> Color:
	var spec: String = def["color"]
	return team_color if spec == "team" or spec == "" else Color.html(spec)


## The projectile node, nose along +Z and centred on its origin. Public so tools can preview a munition.
static func make_projectile(def: Dictionary, team_color: Color) -> Node3D:
	var colour := _colour(def, team_color)
	var holder := Node3D.new()
	var kind: String = def["kind"]
	if kind == "model":
		var model := _make_model(def)
		if model != null:
			holder.add_child(model)
			return holder
		kind = "bolt" # the model is missing: fly a glowing ball instead
	var mesh_instance := MeshInstance3D.new()
	if kind == "tracer":
		var capsule := CapsuleMesh.new()
		capsule.radius = float(def["size"])
		capsule.height = maxf(float(def["length_m"]), float(def["size"]) * 2.0 + 0.01)
		mesh_instance.mesh = capsule
		mesh_instance.rotation_degrees.x = 90.0 # the capsule runs along Y; lay it along Z
	else:
		var sphere := SphereMesh.new()
		sphere.radius = float(def["size"])
		sphere.height = float(def["size"]) * 2.0
		mesh_instance.mesh = sphere
	mesh_instance.material_override = _glow(colour)
	holder.add_child(mesh_instance)
	return holder


static func _glow(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.emission_enabled = true
	material.emission = colour
	material.emission_energy_multiplier = GLOW_ENERGY
	return material


## Loads the model, scales its longest side to length_m and turns that side to run along +Z.
static func _make_model(def: Dictionary) -> Node3D:
	var scene := _scene_for(str(def["file"]))
	if scene == null:
		push_warning("MunitionFX: model '%s' not found; using a bolt" % def["file"])
		return null
	var model := scene.instantiate() as Node3D
	if model == null:
		return null
	var aabb := _merged_aabb(model, Transform3D.IDENTITY)
	var longest := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if longest <= MIN_MODEL_SIZE:
		model.free()
		return null
	var turn := Basis.IDENTITY
	if aabb.size.x >= aabb.size.y and aabb.size.x >= aabb.size.z and aabb.size.x > aabb.size.z * 1.05:
		turn = Basis(Vector3.UP, -PI * 0.5) # X -> +Z
	elif aabb.size.y >= aabb.size.z and aabb.size.y > aabb.size.z * 1.05:
		turn = Basis(Vector3.RIGHT, PI * 0.5) # Y -> +Z
	if bool(def["flip"]):
		turn = Basis(Vector3.UP, PI) * turn
	var scale := float(def["length_m"]) / longest
	model.transform = Transform3D(turn * Basis.from_scale(Vector3.ONE * scale), -(turn * aabb.get_center()) * scale)
	return model


static func _scene_for(file: String) -> PackedScene:
	if file == "":
		return null
	if _scenes.has(file):
		return _scenes[file]
	var scene: PackedScene = null
	var candidates: Array = [file] if file.begins_with("res://") else ["%s/glTF/Woodland/%s.gltf" % [PACK_ROOT, file]]
	for path in candidates:
		if ResourceLoader.exists(path):
			scene = load(path) as PackedScene
			if scene != null:
				break
	_scenes[file] = scene
	return scene


static func _merged_aabb(node: Node, xform: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		box = xform * (node as MeshInstance3D).mesh.get_aabb()
		first = false
	for child in node.get_children():
		if child is Node3D:
			var child_box := _merged_aabb(child, xform * (child as Node3D).transform)
			if child_box.size == Vector3.ZERO:
				continue
			box = child_box if first else box.merge(child_box)
			first = false
	return box


# --- Trail and impact ---------------------------------------------------------------------------------
static func _make_trail(def: Dictionary, colour: Color) -> CPUParticles3D:
	var style: String = def["trail"]
	if style == "none" or style == "":
		return null
	var spec: Dictionary = TRAIL_STYLES.get(style, TRAIL_STYLES["tracer"]) # an unknown style is drawn as a tracer
	var size: float = spec["size"]
	var rise: float = spec["rise"]
	var start: Color = spec.get("color", Color(colour, TRAIL_ALPHA)) # the munition's own colour unless the style sets one
	if style == "fire" and colour.g > PLASMA_MIN_GREEN and colour.r < PLASMA_MAX_RED:
		start = Color(colour, TRAIL_ALPHA) # plasma keeps its own colour
	var particles := CPUParticles3D.new()
	particles.amount = spec["amount"]
	particles.lifetime = spec["life"]
	particles.local_coords = false
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = size * TRAIL_EMIT_SHARE
	particles.direction = Vector3.UP
	particles.spread = 180.0
	particles.initial_velocity_min = 0.0
	particles.initial_velocity_max = rise
	particles.gravity = Vector3.ZERO
	particles.scale_amount_min = size
	particles.scale_amount_max = size * TRAIL_SIZE_JITTER
	var ramp := Gradient.new()
	ramp.set_color(0, start)
	ramp.set_color(1, Color(start, 0.0))
	particles.color_ramp = ramp
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = TRAIL_MESH_SEGMENTS
	sphere.rings = TRAIL_MESH_RINGS
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	sphere.material = material
	particles.mesh = sphere
	return particles


## A short expanding flash where the shot lands. Frees itself.
static func _impact(host: Node3D, point: Vector3, colour: Color, radius: float) -> void:
	if radius <= 0.0 or not host.is_inside_tree():
		return
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(colour.lerp(IMPACT_HOT, IMPACT_WARMTH), IMPACT_ALPHA)
	var flash := MeshInstance3D.new()
	flash.mesh = sphere
	flash.material_override = material
	host.add_child(flash)
	flash.position = point
	flash.scale = Vector3.ONE * radius * IMPACT_START
	var tween := host.create_tween().set_parallel(true)
	tween.tween_property(flash, "scale", Vector3.ONE * radius * IMPACT_END, IMPACT_TIME).set_ease(Tween.EASE_OUT)
	tween.tween_property(material, "albedo_color:a", 0.0, IMPACT_TIME)
	tween.chain().tween_callback(flash.queue_free)
