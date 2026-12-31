extends Node
## Dumps what Godot imported from the Steelfront animated glTF files: clip names, AABB, materials. Run
## res://tools/model_test/inventory.tscn and read the INV| lines.

const BASE := "res://assets/steelfront/"
const ASSETS: Array[String] = [
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_Tank_Light_01_Anim.gltf",
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_Tank_Medium_01_Anim.gltf",
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_Tank_Heavy_02_Anim.gltf",
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_Tank_Medium_02_Anim.gltf",
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_IFV_01_Anim.gltf",
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_APC_Tracked_01_Anim.gltf",
	"Steelfront_TanksArmour_v1.0/Animations/glTF/SM_Veh_APC_Wheeled_02_Anim.gltf",
	"Steelfront_ArtilleryRockets_v1.0/Animations/glTF/SM_Veh_SPG_01_Anim.gltf",
	"Steelfront_ArtilleryRockets_v1.0/Animations/glTF/SM_Veh_SPG_02_Anim.gltf",
	"Steelfront_LightVehicles_v1.0/Animations/glTF/SM_Veh_Jeep_01_Anim.gltf",
	"Steelfront_Helicopters_v1.0/Animations/glTF/SM_Air_Heli_Attack_01_Anim.gltf",
	"Steelfront_Helicopters_v1.0/Animations/glTF/SM_Air_Heli_Scout_01_Anim.gltf",
	"Steelfront_Helicopters_v1.0/Animations/glTF/SM_Air_Heli_Attack_02_Anim.gltf",
	"Steelfront_Helicopters_v1.0/Animations/glTF/SM_Air_Heli_Transport_01_Anim.gltf",
]


func _ready() -> void:
	for path in ASSETS:
		var scene := load(BASE + path) as PackedScene
		if scene == null:
			print("INV|%s|LOAD FAILED" % path.get_file())
			continue
		var root := scene.instantiate() as Node3D
		add_child(root)
		var player := _find_player(root)
		var clips: PackedStringArray = []
		if player != null:
			for clip in player.get_animation_list():
				var anim := player.get_animation(clip)
				clips.append("%s(%.1fs,%s)" % [clip, anim.length, "loop" if anim.loop_mode != Animation.LOOP_NONE else "once"])
		var box := _aabb(root)
		var mats: PackedStringArray = []
		_materials(root, mats)
		print("INV|%s|root=%s|children=%d|player=%s|aabb=%s size=%s|mats=%s" % [path.get_file(), root.name, root.get_child_count(), str(player.get_path_to(root)) if player else "none", box.position, box.size, ", ".join(mats)])
		print("INV|%s|clips=%s" % [path.get_file(), " ".join(clips)])
		root.queue_free()
	print("INV|done")


func _find_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found := _find_player(child)
		if found != null:
			return found
	return null


func _aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mesh_node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_node as MeshInstance3D
		var box: AABB = mi.mesh.get_aabb() if mi.mesh else AABB()
		var xform: Transform3D = root.global_transform.affine_inverse() * mi.global_transform
		box = xform * box
		out = box if first else out.merge(box)
		first = false
	return out


func _materials(root: Node, out: PackedStringArray) -> void:
	for mesh_node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i)
			var label := "%s:%s" % [mat.resource_name if mat else "null", (mat as BaseMaterial3D).albedo_texture.resource_path.get_file() if mat is BaseMaterial3D and (mat as BaseMaterial3D).albedo_texture else "-"]
			if not out.has(label):
				out.append(label)
