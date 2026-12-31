extends GdUnitTestSuite
## Terrain / rendering regression: builds a map per biome twice and checks that the terrain and every MultiMesh
## (instance counts, transforms, colours) come out identical both times (the generator is seeded, so any difference
## means hidden randomness or state), that each map is full size and that it renders something.

const BIOMES := ["temperate", "forested_hills", "desert", "badlands", "alpine", "coastal"]
const EXPECTED_HEXES := 36 * 28


## {text, hexes, instances} for a freshly generated map of `biome`.
func _fingerprint(biome: String) -> Dictionary:
	var map: Node3D = HexMapFactory.create()
	add_child(map)
	map.generate(4242, 36, 28, 0, [], biome)
	var terrain_hash := 0
	var kinds: Dictionary = {}
	for hex: Vector2i in map.terrain:
		terrain_hash = hash([terrain_hash, hex.x, hex.y, int(map.terrain[hex])])
		kinds[map.terrain[hex]] = int(kinds.get(map.terrain[hex], 0)) + 1
	var chunks := 0
	var meshes := 0
	var instances := 0
	var render_hash := 0
	for chunk in map.get_children():
		if chunk.get_child_count() == 0:
			continue
		chunks += 1
		for mmi in chunk.get_children():
			var mm: MultiMesh = (mmi as MultiMeshInstance3D).multimesh
			meshes += 1
			instances += mm.instance_count
			for i in mm.instance_count:
				render_hash = hash([render_hash, str(mm.get_instance_transform(i)), str(mm.get_instance_color(i)) if mm.use_colors else ""])
	var result := {
		"text": "hexes=%d kinds=%s terrain_hash=%d chunks=%d multimeshes=%d instances=%d render_hash=%d" % [map.terrain.size(), str(kinds), terrain_hash, chunks, meshes, instances, render_hash],
		"hexes": map.terrain.size(),
		"instances": instances,
	}
	map.queue_free()
	await await_idle_frame()
	return result


func test_every_biome_builds_identically_twice() -> void:
	for biome: String in BIOMES:
		var first := await _fingerprint(biome)
		var second := await _fingerprint(biome)
		assert_str(str(second["text"])).override_failure_message("%s is deterministic" % biome).is_equal(str(first["text"]))
		assert_int(first["hexes"]).override_failure_message("%s has %d hexes" % [biome, EXPECTED_HEXES]).is_equal(EXPECTED_HEXES)
		assert_int(first["instances"]).override_failure_message("%s renders instances" % biome).is_greater(0)
