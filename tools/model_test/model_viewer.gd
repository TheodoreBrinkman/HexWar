extends Node3D
## Lays every Steelfront asset out in a grid (alternating team colours) on a 7.5 m hex-spaced floor so scale,
## facing, team paint, rotors and animations can be checked by eye. Run model_viewer.tscn.
## Env: SHOT=1 -> prints MV| lines; the camera orbits slowly.

const SPACING := 11.0
var _models: Array = []
var _cam: Camera3D
var _t := 0.0


func _ready() -> void:
	UnitModel.camo = "Woodland"
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.45, 0.55)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	floor.mesh = plane
	add_child(floor)

	var ids := AssetDB.ids()
	var cols := 5
	for i in ids.size():
		var m := UnitModel.create(ids[i], SceneRouter.setup.team_color(i % 2))
		print("MV|%s|%s" % [ids[i], "ok" if m != null else "FAILED"])
		if m == null:
			continue
		m.position = Vector3((i % cols - (cols - 1) * 0.5) * SPACING, 0, (i / cols) * SPACING)
		add_child(m)
		_models.append(m)

	_cam = Camera3D.new()
	add_child(_cam)
	_cam.position = Vector3(0, 28, -26)
	_cam.look_at(Vector3(0, 0, 8))
	await get_tree().create_timer(2.0).timeout
	for m: UnitModel in _models:
		m.play_fire()
	await get_tree().create_timer(1.5).timeout
	_models[0].play_hit(Vector3(50, 0, 0))
	await get_tree().create_timer(2.0).timeout
	if _models.size() > 2:
		_models[2].play_death()
