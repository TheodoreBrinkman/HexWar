extends Node3D
## Lays every munition out in a row, nose toward +Z (screen-up), then fires each across the floor in turn.

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.4, 0.5)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	var ids := MunitionFX.ids()
	for i in ids.size():
		var p := MunitionFX.make_projectile(MunitionFX.get_def(ids[i]), Color(0.2, 0.5, 1.0))
		p.position = Vector3((i - (ids.size() - 1) * 0.5) * 6.0, 0, 0)
		add_child(p)
		print("MU|%s" % ids[i])
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 60, -4)
	cam.look_at(Vector3(0, 0, 0), Vector3.FORWARD)
	await get_tree().create_timer(6.0).timeout
	for id in ids:
		print("FIRE|%s" % id)
		await MunitionFX.fire(self, id, Vector3(-30, 6, 20), Vector3(30, 2, 20), Color(1, 0.3, 0.2))
	print("MU|done")
