extends RefCounted
## The orbit camera of the height-map battle: WASD / arrows pan, Q / E turn, the wheel zooms, a right-drag orbits, and the
## camera glides after the selected element until the player pans. It only needs the Camera3D and the FieldMap (to keep
## the focus on the ground); the battle just forwards input and calls update() once a frame.

const GameInput = preload("res://game/input/game_input.gd")

const ZOOM_STEP := 0.88
const MIN_DISTANCE := 40.0
const MAX_DISTANCE := 1600.0
const PAN_SPEED := 0.7 # of the distance per second
const TURN_SPEED := 1.6 # radians per second
const FOLLOW_RATE := 5.0
const ORBIT_YAW := 0.005
const ORBIT_PITCH := 0.004
const MIN_PITCH := -85.0 # degrees
const MAX_PITCH := -20.0

var camera: Camera3D
var map: FieldMap
## Typing a save name must not move the camera: the battle turns this off while a dialog has the keyboard.
var keys_enabled := true
var focus := Vector3.ZERO
var yaw := 0.0
var pitch := deg_to_rad(-55.0)
var distance := 420.0
var follow: Node3D = null
var _dirty := true # the camera has not been placed yet, or the ground changed under it
var _applied: Array = [] # [focus x, focus z, yaw, pitch, distance] the camera was last placed at


func _init(for_camera: Camera3D, for_map: FieldMap) -> void:
	camera = for_camera
	map = for_map


## Looks at the middle of the table from a distance that shows its width.
func frame_table(center: Vector3) -> void:
	focus = center
	invalidate()
	distance = clampf(map.field.width_m * 0.85, 150.0, 1400.0)
	yaw = 0.0


func zoom_in() -> void:
	distance = maxf(distance * ZOOM_STEP, MIN_DISTANCE)


func zoom_out() -> void:
	distance = minf(distance / ZOOM_STEP, MAX_DISTANCE)


## A right-button drag, in screen pixels.
func orbit(relative: Vector2) -> void:
	yaw -= relative.x * ORBIT_YAW
	pitch = clampf(pitch - relative.y * ORBIT_PITCH, deg_to_rad(MIN_PITCH), deg_to_rad(MAX_PITCH))


func update(delta: float) -> void:
	var move := Vector2.ZERO
	if keys_enabled:
		move = GameInput.pan_vector()
		yaw += GameInput.turn_axis() * TURN_SPEED * delta
	if move != Vector2.ZERO:
		focus += Vector3(move.x, 0.0, move.y).rotated(Vector3.UP, yaw) * distance * PAN_SPEED * delta
		follow = null
	elif follow != null and is_instance_valid(follow):
		focus = focus.lerp(follow.position, minf(FOLLOW_RATE * delta, 1.0))
	focus.x = clampf(focus.x, 0.0, map.field.width_m)
	focus.z = clampf(focus.z, 0.0, map.field.depth_m)
	var state := [focus.x, focus.z, yaw, pitch, distance]
	if not _dirty and state == _applied:
		return # nothing moved since the last frame: leave the camera as it is
	_dirty = false
	_applied = state
	focus.y = map.ground_height(focus.x, focus.z)
	camera.position = focus + Vector3(0.0, 0.0, distance).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)
	camera.look_at(focus, Vector3.UP)


## Makes the next update() place the camera even if its settings did not change (the table under it was replaced).
func invalidate() -> void:
	_dirty = true

