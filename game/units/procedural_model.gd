extends RefCounted
## The boxes-and-cylinders stand-in bodies for units that have no Steelfront asset (see Unit._build_visuals). Each shape is
## authored at an arbitrary size; the caller scales `body` so the tallest part matches the unit's height.

## Builds the body for `model` ("mech", "tank", "artillery", "wheeled", "hover", "vtol" or "infantry") under `body`.
## Returns the soldiers of an infantry squad (empty for everything else) so the unit can hide them as it takes damage.
static func build(body: Node3D, model: String, torso: Material, dark: Material, barrel: float, body_scale: float, squad_size: int, squad_spread: float) -> Array[Node3D]:
	var members: Array[Node3D] = []
	match model:
		"tank", "artillery":
			_tank(body, torso, dark, barrel)
		"wheeled":
			_wheeled(body, torso, dark, barrel)
		"hover":
			_hover(body, torso, dark, barrel)
		"vtol":
			_vtol(body, torso, dark, barrel)
		"infantry":
			members = _infantry(body, torso, dark, barrel, body_scale, squad_size, squad_spread)
		_:
			_mech(body, torso, dark, barrel)
	return members


static func material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


static func _mech(body: Node3D, torso: Material, dark: Material, barrel: float) -> void:
	_add_box(body, Vector3(0.18, 0.5, 0.18), Vector3(-0.18, 0.3, 0), dark)
	_add_box(body, Vector3(0.18, 0.5, 0.18), Vector3(0.18, 0.3, 0), dark)
	_add_box(body, Vector3(0.7, 0.45, 0.45), Vector3(0, 0.75, 0), torso)
	_add_box(body, Vector3(0.28, 0.2, 0.28), Vector3(0, 1.08, 0.05), dark)
	_add_box(body, Vector3(0.12, 0.12, barrel), Vector3(0.42, 0.75, barrel * 0.5), dark)


static func _tank(body: Node3D, torso: Material, dark: Material, barrel: float) -> void:
	_add_box(body, Vector3(0.24, 0.3, 1.0), Vector3(-0.4, 0.15, 0), dark)
	_add_box(body, Vector3(0.24, 0.3, 1.0), Vector3(0.4, 0.15, 0), dark)
	_add_box(body, Vector3(0.62, 0.26, 0.85), Vector3(0, 0.38, 0), torso)
	_add_box(body, Vector3(0.42, 0.2, 0.42), Vector3(0, 0.62, -0.05), dark)
	_add_box(body, Vector3(0.14, 0.14, barrel), Vector3(0, 0.64, 0.15 + barrel * 0.5), dark)


static func _wheeled(body: Node3D, torso: Material, dark: Material, barrel: float) -> void:
	_add_box(body, Vector3(0.55, 0.24, 1.0), Vector3(0, 0.34, 0), torso)
	for x in [-0.34, 0.34]:
		for z in [-0.32, 0.32]:
			_add_cylinder(body, 0.17, 0.14, Vector3(x, 0.17, z), dark, Vector3(0.0, 0.0, 90.0))
	_add_box(body, Vector3(0.3, 0.18, 0.3), Vector3(0, 0.55, -0.1), dark)
	_add_box(body, Vector3(0.1, 0.1, barrel), Vector3(0, 0.56, 0.05 + barrel * 0.5), dark)


static func _hover(body: Node3D, torso: Material, dark: Material, barrel: float) -> void:
	_add_box(body, Vector3(0.95, 0.08, 1.05), Vector3(0, 0.1, 0), dark)
	_add_box(body, Vector3(0.8, 0.22, 0.9), Vector3(0, 0.26, 0), torso)
	_add_cylinder(body, 0.2, 0.06, Vector3(-0.3, 0.42, -0.25), dark)
	_add_cylinder(body, 0.2, 0.06, Vector3(0.3, 0.42, -0.25), dark)
	_add_box(body, Vector3(0.3, 0.16, 0.3), Vector3(0, 0.46, 0.1), dark)
	_add_box(body, Vector3(0.1, 0.1, barrel), Vector3(0, 0.47, 0.2 + barrel * 0.5), dark)


static func _vtol(body: Node3D, torso: Material, dark: Material, barrel: float) -> void:
	_add_box(body, Vector3(0.3, 0.26, 1.0), Vector3(0, 0.5, 0), torso)
	_add_box(body, Vector3(1.3, 0.06, 0.34), Vector3(0, 0.55, -0.05), dark)
	_add_cylinder(body, 0.32, 0.03, Vector3(-0.62, 0.62, -0.05), dark)
	_add_cylinder(body, 0.32, 0.03, Vector3(0.62, 0.62, -0.05), dark)
	_add_box(body, Vector3(0.08, 0.28, 0.4), Vector3(0, 0.66, -0.58), dark)
	_add_box(body, Vector3(0.1, 0.1, barrel), Vector3(0, 0.34, 0.3 + barrel * 0.5), dark)


## One soldier per squad member, spread around the element's centre. `body_scale` converts the squad spread from
## metres into model units.
static func _infantry(body: Node3D, torso: Material, dark: Material, barrel: float, body_scale: float, squad_size: int, squad_spread: float) -> Array[Node3D]:
	var members: Array[Node3D] = []
	for i in squad_size:
		var member := Node3D.new()
		if squad_size > 1:
			var angle := TAU * i / squad_size + 0.4
			member.position = Vector3(cos(angle), 0.0, sin(angle)) * (squad_spread / body_scale)
		body.add_child(member)
		members.append(member)
		_add_box(member, Vector3(0.11, 0.32, 0.12), Vector3(-0.08, 0.16, 0), dark)
		_add_box(member, Vector3(0.11, 0.32, 0.12), Vector3(0.08, 0.16, 0), dark)
		_add_box(member, Vector3(0.3, 0.34, 0.2), Vector3(0, 0.49, 0), torso)
		_add_box(member, Vector3(0.16, 0.16, 0.16), Vector3(0, 0.76, 0), dark)
		_add_box(member, Vector3(0.06, 0.06, barrel), Vector3(0.2, 0.5, barrel * 0.5), dark)
	return members


static func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = mat
	parent.add_child(instance)


static func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rotation_degrees_xyz := Vector3.ZERO) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.rotation_degrees = rotation_degrees_xyz
	instance.material_override = mat
	parent.add_child(instance)
