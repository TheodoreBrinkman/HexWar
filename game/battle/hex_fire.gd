extends RefCounted
## Burning terrain on the hex table (rules: see Fire). The end-of-turn burn phase (elements standing in flames risk a hit,
## fires spread and burn out) and the visuals: flame and smoke on every burning hex, an ash patch where it burnt out.

const HexGrid = preload("res://game/hex/hex_grid.gd")
const Unit = preload("res://game/units/unit.gd")

const BURN_HIT_BELOW := 6 # house rule: an element that ends the turn in a burning hex takes a hit on a D12 below this

var b: Node3D # the hex battle (the visuals are its children)
var _fire_nodes: Dictionary = {} # hex -> Node3D (flames + smoke)
var _ash_nodes: Dictionary = {} # hex -> Node3D (burnt out)


func _init(battle: Node3D) -> void:
	b = battle


## End of every turn: fires burn down (and may spread), elements standing in flames risk a hit.
func burn_phase() -> void:
	if Fire.burning.is_empty():
		return
	for unit: Unit in b.units.duplicate():
		if not is_instance_valid(unit) or unit.is_out() or not Fire.is_burning(unit.hex) or float(unit.move_profile.get("hover_height", 0.0)) > 0.0:
			continue
		var die: int = b.rng.randi_range(1, 12)
		b.ui.log_message("Burning terrain: %s rolls %d on a D12%s." % [unit.display_name, die, " and takes a hit" if die < BURN_HIT_BELOW else ""])
		if die < BURN_HIT_BELOW:
			var stat: String = b._auto_stat(unit)
			if stat != "":
				unit.apply_hit(stat)
				b.ui.log_message("  -> %s: %s down to %d" % [unit.display_name, Unit.STAT_NAMES[stat], int(unit.get(stat))])
			await b._finish_damage(unit)
	for event: Dictionary in Fire.end_of_turn(b.map, b.rng):
		var name_text := str(b.map.info(event["hex"])["name"]).to_lower()
		if event["kind"] == "spread":
			b.ui.log_message("The fire spreads to a %s." % name_text)
		else:
			b.ui.log_message("A %s has burnt out." % name_text)
	sync_visuals()
	if b._check_victory():
		return


func sync_visuals() -> void:
	for hex: Vector2i in _fire_nodes.keys():
		if not Fire.is_burning(hex):
			_fire_nodes[hex].queue_free()
			_fire_nodes.erase(hex)
	for hex: Vector2i in Fire.burning:
		if not _fire_nodes.has(hex):
			_fire_nodes[hex] = _make_flames(hex)
	for hex: Vector2i in Fire.burnt:
		if not _ash_nodes.has(hex):
			_ash_nodes[hex] = _make_ash(hex)


func clear_visuals() -> void:
	for node: Node3D in _fire_nodes.values():
		node.queue_free()
	for node: Node3D in _ash_nodes.values():
		node.queue_free()
	_fire_nodes.clear()
	_ash_nodes.clear()


func _make_flames(hex: Vector2i) -> Node3D:
	var root := Node3D.new()
	b.add_child(root)
	root.position = b.map.surface_position(hex)
	var flame_material := StandardMaterial3D.new()
	flame_material.albedo_color = Color(1.0, 0.45, 0.1)
	flame_material.emission_enabled = true
	flame_material.emission = Color(1.0, 0.4, 0.05)
	flame_material.emission_energy_multiplier = 2.5
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.6
	cone.height = 4.0
	var flame := MeshInstance3D.new()
	flame.mesh = cone
	flame.material_override = flame_material
	flame.position.y = 2.0
	root.add_child(flame)
	var smoke_material := StandardMaterial3D.new()
	smoke_material.albedo_color = Color(0.25, 0.25, 0.27, 0.5)
	smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var puff := SphereMesh.new()
	puff.radius = 2.4
	puff.height = 4.8
	var smoke := MeshInstance3D.new()
	smoke.mesh = puff
	smoke.material_override = smoke_material
	smoke.position.y = Fire.SMOKE_M + 1.0
	root.add_child(smoke)
	var tween := flame.create_tween().set_loops()
	tween.tween_property(flame, "scale", Vector3(1.15, 1.35, 1.15), 0.35)
	tween.tween_property(flame, "scale", Vector3(0.9, 0.85, 0.9), 0.35)
	return root


func _make_ash(hex: Vector2i) -> Node3D:
	var disc := CylinderMesh.new()
	disc.top_radius = HexGrid.SIZE * 0.85
	disc.bottom_radius = HexGrid.SIZE * 0.85
	disc.height = 0.06
	disc.radial_segments = 6
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.09, 0.08, 0.08)
	material.roughness = 1.0
	var ash := MeshInstance3D.new()
	ash.mesh = disc
	ash.material_override = material
	b.add_child(ash)
	ash.position = b.map.surface_position(hex) + Vector3(0, 0.04, 0)
	return ash
