extends RefCounted
## The hex battle's light, sky and camera: an orbit rig (pivot, arm, camera) that pans with WASD / arrows, turns with Q / E or
## a right-drag, zooms with the wheel and glides onto the element the battle says to follow (`b._follow`).

const GameInput = preload("res://game/input/game_input.gd")

const MIN_ZOOM := 25.0 # camera distance in meters
const ZOOM_FACTOR := 0.88 # each wheel step multiplies / divides the camera distance by this

var b: Node3D # the hex battle
var camera: Camera3D
var _pivot: Node3D
var _arm: Node3D
var _sun: DirectionalLight3D
var _zoom := 70.0
var _max_zoom := 100.0 # camera distance limits and pan area follow the map size
var _pan_min := Vector3(-45.0, 0.0, -35.0)
var _pan_max := Vector3(45.0, 0.0, 35.0)


func _init(battle: Node3D) -> void:
	b = battle


## Builds the sky, the sun and the camera rig as children of the battle.
func setup() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.03, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.65, 0.8)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	b.add_child(world_env)

	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -35, 0)
	_sun.light_energy = 1.1
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 300.0 # meters; adjusted with the zoom in update()
	b.add_child(_sun)

	_pivot = Node3D.new()
	b.add_child(_pivot)
	_arm = Node3D.new()
	_arm.rotation.x = deg_to_rad(-55.0)
	_pivot.add_child(_arm)
	camera = Camera3D.new()
	camera.position.z = _zoom
	camera.current = true
	camera.near = 1.0 # meters; a larger near plane keeps depth precision good at this scale
	camera.far = 2000.0
	_arm.add_child(camera)


## Centers the camera on the table and sets the zoom and pan limits from its size.
func frame(shape: String, center: Vector3) -> void:
	var half := GameSetup.map_half_extent(shape)
	_pan_min = Vector3(center.x - half.x, 0.0, center.z - half.y)
	_pan_max = Vector3(center.x + half.x, 0.0, center.z + half.y)
	_max_zoom = clampf(maxf(half.x, half.y) * 2.4, 100.0, 800.0)
	_zoom = minf(maxf(half.x, half.y) * 1.2, _max_zoom) if shape != "skirmish" else 70.0
	_pivot.position = center
	camera.position.z = _zoom


func update(delta: float) -> void:
	var input := Vector2.ZERO
	var keys_ok: bool = not b.ui.is_pause_open() # typing a save name must not move the camera
	if keys_ok:
		input = GameInput.pan_vector()
	var follow: Node3D = b._follow
	if input != Vector2.ZERO:
		var direction := Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, _pivot.rotation.y)
		_pivot.position += direction * 9.0 * (_zoom / 12.0) * delta
		_pivot.position = _pivot.position.clamp(_pan_min, _pan_max)
		b._follow = null # manual panning takes over until another element is selected
	elif follow != null and is_instance_valid(follow):
		# Glide the camera onto the selected element and keep it centered while it moves.
		var focus := Vector3(follow.position.x, 0.0, follow.position.z)
		_pivot.position = _pivot.position.lerp(focus, minf(5.0 * delta, 1.0)).clamp(_pan_min, _pan_max)
	if keys_ok:
		_pivot.rotation.y += GameInput.turn_axis() * 1.6 * delta
	camera.position.z = lerpf(camera.position.z, _zoom, minf(8.0 * delta, 1.0))
	# Keep shadows sharp up close but still covering the ground the camera looks at when zoomed out.
	_sun.directional_shadow_max_distance = clampf(camera.position.z * 1.6, 300.0, 1400.0)


func zoom_in() -> void:
	_zoom = maxf(_zoom * ZOOM_FACTOR, MIN_ZOOM)


func zoom_out() -> void:
	_zoom = minf(_zoom / ZOOM_FACTOR, _max_zoom)


## A right-drag turns the table (sideways) and tilts the view (up and down).
func drag(relative: Vector2) -> void:
	_pivot.rotation.y -= relative.x * 0.005
	_arm.rotation.x = clampf(_arm.rotation.x - relative.y * 0.004, deg_to_rad(-80.0), deg_to_rad(-25.0))
