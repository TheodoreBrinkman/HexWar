class_name Deployment
extends RefCounted
## Chooses start hexes for every force. Forces are spread evenly around the table (two players face
## each other across the long axis), each in a loose cluster with no two elements adjacent.

const HexGrid = preload("res://game/hex/hex_grid.gd")

const EDGE_FRACTION := 0.78 # how far from the center toward the table edge a force's anchor sits
const SEARCH_RADIUS := 14


## `counts[team]` = number of elements of that force. Returns one Array[Vector2i] per team.
static func place(map_shape: String, counts: Array) -> Array:
	var valid: Dictionary = {}
	for hex in GameSetup.hexes(map_shape):
		valid[hex] = true
	var center := GameSetup.map_center(map_shape)
	var half := GameSetup.map_half_extent(map_shape)
	var taken: Dictionary = {}
	var out: Array = []
	for team in counts.size():
		var angle := -PI / 2.0 + TAU * team / counts.size()
		var anchor_point := center + Vector3(cos(angle) * half.x, 0.0, sin(angle) * half.y) * EDGE_FRACTION
		var anchor := _nearest_valid(HexGrid.from_world(anchor_point), valid)
		var candidates: Array[Vector2i] = [anchor]
		candidates.append_array(HexGrid.range_around(anchor, SEARCH_RADIUS))
		candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return HexGrid.distance(a, anchor) < HexGrid.distance(b, anchor))
		var picked: Array[Vector2i] = []
		for hex in candidates:
			if picked.size() >= int(counts[team]):
				break
			if not valid.has(hex) or taken.has(hex) or _touches(hex, taken):
				continue
			picked.append(hex)
			taken[hex] = true
		out.append(picked)
	return out


static func _touches(hex: Vector2i, taken: Dictionary) -> bool:
	for n in HexGrid.neighbors(hex):
		if taken.has(n):
			return true
	return false


static func _nearest_valid(hex: Vector2i, valid: Dictionary) -> Vector2i:
	if valid.has(hex):
		return hex
	for radius in range(1, 40):
		for n in HexGrid.range_around(hex, radius):
			if valid.has(n):
				return n
	return hex
