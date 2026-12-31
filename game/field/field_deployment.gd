extends RefCounted
## Where each force starts on the height-map table, and the stand-in table used when a battle starts without a layout.

const DEPLOY_SPACING := 18.0 # metres between neighbours in a force's line
const DEPLOY_SLOPE := 25.0 # degrees: nothing is deployed on steeper ground
const EDGE_MARGIN := 12.0 # metres kept clear of the table edge


## A table for when the battle is started without one (tests, the editor): rolling ground with a few pieces.
static func demo_table(map: FieldMap, seed_value: int) -> void:
	map.generate("rolling", seed_value)
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	for id: String in ["hill_small", "hill_small", "wood", "wood", "grove", "house", "house", "ruins", "scrub"]:
		var spot := Vector2(r.randf_range(130.0, map.field.width_m - 130.0), r.randf_range(50.0, map.field.depth_m - 50.0))
		map.add_piece(id, spot, r.randf_range(0.0, TAU))


## Starting spots for each force on an ellipse around the table, facing in, moved off buildings and steep ground.
## `counts` is the number of elements per force; the result is one Array[Vector2] per force.
static func spots(map: FieldMap, counts: Array, min_gap: float) -> Array:
	var center := Vector2(map.field.width_m, map.field.depth_m) * 0.5
	var radius := Vector2(map.field.width_m * 0.4, map.field.depth_m * 0.36)
	var taken: Array[Vector2] = []
	var out: Array = []
	for team in counts.size():
		var angle := PI + TAU * team / counts.size()
		var anchor := center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y)
		var inward := (center - anchor).normalized()
		var side := Vector2(-inward.y, inward.x)
		var line: Array[Vector2] = []
		for i in int(counts[team]):
			var wanted := anchor + side * (float(i) - (int(counts[team]) - 1) * 0.5) * DEPLOY_SPACING
			var spot := free_spot(map, wanted, taken, min_gap)
			taken.append(spot)
			line.append(spot)
		out.append(line)
	return out


## The nearest legal spot to `wanted`, searching in widening rings.
static func free_spot(map: FieldMap, wanted: Vector2, taken: Array[Vector2], min_gap: float) -> Vector2:
	var checker := FieldPath.new(map)
	for ring in 40:
		var steps := maxi(ring * 6, 1)
		for k in steps:
			var spot := wanted + Vector2.from_angle(TAU * k / steps) * ring * 5.0
			if not map.field.in_bounds(spot.x, spot.y) or spot.x < EDGE_MARGIN or spot.y < EDGE_MARGIN or spot.x > map.field.width_m - EDGE_MARGIN or spot.y > map.field.depth_m - EDGE_MARGIN:
				continue
			if checker.blocked_by(spot) != "" or map.field.slope_deg_at(spot.x, spot.y) > DEPLOY_SLOPE:
				continue
			var clash := false
			for other in taken:
				if other.distance_to(spot) < min_gap * 2.0:
					clash = true
					break
			if not clash:
				return spot
	return wanted
