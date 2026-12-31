class_name FieldReach
extends RefCounted
## Where an element can get to on the height-map table: the limits of a move, worked out on a grid of 3 m cells laid
## over the ground. The same things stop a path in FieldPath (ground too steep, a solid piece, an enemy in the way) and
## the same things shorten it (foliage and structures make the going rough or difficult, which costs inches of
## allowance, see MoveRules). The result is a `band` for every cell: 0 out of reach, 1 clear going (the full
## allowance), 2 reachable only with the shorter rough-ground allowance, 3 only with the difficult-ground one.
##
## Three kinds of move: WALK (cautious, patrol, move & shoot: any path, so a flood fill around obstacles), LINE (rapid:
## one straight line, so what a line can reach) and JUMP (one straight line measured flat, terrain between ignored
## except for solid things). It is a close approximation of what FieldPath accepts, not a promise: the real path is
## still checked when it is confirmed.

enum Kind { WALK, LINE, JUMP }

const CELL_M := 3.0
const SAMPLE_M := 1.5 # step of the straight-line scans
const RAY_STEP_DEG := 0.5
const LIFT := 0.5 # how far above the ground the overlay floats
const EDGE_WIDTH := 0.9
const SAMPLE_OFFSETS: Array[Vector2] = [Vector2.ZERO, Vector2(1.1, 1.1), Vector2(-1.1, 1.1), Vector2(1.1, -1.1), Vector2(-1.1, -1.1)]
const NEIGHBOURS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
	Vector2i(2, 1), Vector2i(2, -1), Vector2i(-2, 1), Vector2i(-2, -1),
	Vector2i(1, 2), Vector2i(-1, 2), Vector2i(1, -2), Vector2i(-1, -2),
]
const FILL_COLORS: Array[Color] = [Color(0.25, 0.85, 1.0, 0.2), Color(1.0, 0.85, 0.25, 0.24), Color(1.0, 0.5, 0.2, 0.28)]
const EDGE_COLORS: Array[Color] = [Color(0.45, 0.95, 1.0, 0.95), Color(1.0, 0.9, 0.35, 0.95), Color(1.0, 0.58, 0.25, 0.95)]

var map: FieldMap
var cols := 0
var rows := 0
## Result of the last compute(): per cell 0 (out of reach) or 1..3, see above.
var band := PackedByteArray()
var present: Array[bool] = [false, false, false, false] # present[b]: some cell has band b

var _grade := PackedByteArray() # 0 impassable piece, else the hardest grade of the foliage / structure on the cell (1 = none)
var _slope := PackedFloat32Array() # steepest ground in the cell, degrees
var _height := PackedFloat32Array() # ground height at the cell centre
var _need := PackedByteArray() # the allowance layer a cell forces (0 plain, 1 rough, 2 difficult), for the last unit type
var _extra := PackedByteArray() # cells closed off by elements in the way
var _margin := PackedFloat32Array() # metres of allowance left on arriving at a cell (negative: short by that much)
var _solid := PackedByteArray() # 1: nothing could ever stand or pass here (a piece, a cliff, an element), so the shading's edge is the cell's edge
var _need_cache: Dictionary = {} # flyer (bool) -> the `_need` array for it
var _hk := PackedFloat32Array()
var _hv := PackedInt32Array()


func _init(field_map: FieldMap) -> void:
	map = field_map
	cols = maxi(ceili(map.field.width_m / CELL_M), 1)
	rows = maxi(ceili(map.field.depth_m / CELL_M), 1)
	var n := cols * rows
	_grade.resize(n)
	_grade.fill(1)
	_slope.resize(n)
	_height.resize(n)
	for j in rows:
		for i in cols:
			var c := _centre(i, j)
			var steepest := 0.0
			for off: Vector2 in SAMPLE_OFFSETS:
				var p := c + off
				if map.field.in_bounds(p.x, p.y):
					steepest = maxf(steepest, map.field.slope_deg_at(p.x, p.y))
			_slope[j * cols + i] = steepest
			_height[j * cols + i] = map.ground_height(c.x, c.y)
	for index in map.piece_count():
		var data := map.piece_data(index)
		if data["kind"] == "hill":
			continue # hills only change the ground, which the slope already shows
		var grade := int(data["grade"])
		var pos := map.piece_pos(index)
		var reach := map.piece_bound(index) + CELL_M
		var i0 := maxi(floori((pos.x - reach) / CELL_M), 0)
		var i1 := mini(floori((pos.x + reach) / CELL_M), cols - 1)
		var j0 := maxi(floori((pos.y - reach) / CELL_M), 0)
		var j1 := mini(floori((pos.y + reach) / CELL_M), rows - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var c := _centre(i, j)
				for off: Vector2 in SAMPLE_OFFSETS:
					if map.piece_contains(index, c + off):
						var k := j * cols + i
						if grade == 0:
							_grade[k] = 0
						elif _grade[k] != 0:
							_grade[k] = maxi(_grade[k], grade)
						break


## Works out the reach of an element standing at `start` (x, z in meters).
## budgets: the metres it may cover on [plain, rough, difficult] going (0 = that kind of going is not allowed);
## blockers: Vector3(x, z, radius) circles a move can't pass through (enemies);
## no_stop: circles a move can pass (friends) but not end in.
func compute(start: Vector2, budgets: PackedFloat32Array, slope_limit: float, flyer: bool, blockers: Array, no_stop: Array, kind: Kind = Kind.WALK) -> void:
	var n := cols * rows
	band.resize(n)
	band.fill(0)
	_margin.resize(n)
	_margin.fill(-CELL_M)
	_need = _need_for(flyer)
	_extra.resize(n)
	_extra.fill(0)
	_stamp(blockers, _extra)
	match kind:
		Kind.WALK:
			for layer in 3:
				if budgets[layer] > 0.0:
					_flood(start, layer, budgets[layer], slope_limit)
		_:
			_rays(start, budgets, slope_limit, kind == Kind.JUMP)
	var blocked_ends := PackedByteArray()
	blocked_ends.resize(n)
	blocked_ends.fill(0)
	_stamp(no_stop, blocked_ends)
	var top_layer := -1
	for layer in 3:
		if budgets[layer] > 0.0:
			top_layer = layer
	_solid.resize(n)
	present = [false, false, false, false]
	for k in n:
		var closed := _grade[k] == 0 or _extra[k] != 0 or _slope[k] > slope_limit or (kind != Kind.JUMP and _need[k] > top_layer)
		_solid[k] = 1 if closed or blocked_ends[k] != 0 else 0
		if _solid[k] != 0:
			band[k] = 0
		present[band[k]] = true


## The allowance layer every cell forces (0 plain, 1 rough, 2 difficult) for walkers or flyers. The grades and the
## conditions of the battle don't change while this grid lives (a new game builds a new one), so each is worked out once.
func _need_for(flyer: bool) -> PackedByteArray:
	if _need_cache.has(flyer):
		return _need_cache[flyer]
	var need := PackedByteArray()
	need.resize(_grade.size())
	for k in _grade.size():
		var effective := BattleEnv.adjust_grade(maxi(_grade[k], 1), flyer)
		need[k] = 2 if effective >= 3 else (1 if effective == 2 else 0)
	_need_cache[flyer] = need
	return need


## Forgets the cached layers (the battle conditions changed under a grid that is kept).
func forget_conditions() -> void:
	_need_cache.clear()


## The cell an end point falls in, and how it is reached (0 = not reachable). For tests and hover read-outs.
func band_at(xz: Vector2) -> int:
	if not map.field.in_bounds(xz.x, xz.y) or band.is_empty():
		return 0
	return band[_cell_at(xz)]


# --- Walking: a flood fill, once per layer ----------------------------------------------------------
func _flood(start: Vector2, layer: int, budget: float, slope_limit: float) -> void:
	var n := cols * rows
	var start_cell := _cell_at(start)
	if _need[start_cell] > layer:
		return
	var best := PackedFloat32Array()
	best.resize(n)
	best.fill(INF)
	_hk.clear()
	_hv.clear()
	best[start_cell] = 0.0
	_push(0.0, start_cell)
	while not _hk.is_empty():
		var key := _hk[0]
		var k := _pop()
		if key > best[k]:
			continue
		var ci := k % cols
		var cj := floori(float(k) / cols)
		for off: Vector2i in NEIGHBOURS:
			var ni := ci + off.x
			var nj := cj + off.y
			if ni < 0 or nj < 0 or ni >= cols or nj >= rows:
				continue
			var nk := nj * cols + ni
			if not _passable(nk, layer, slope_limit):
				continue
			if absi(off.x) == 2:
				var sx := signi(off.x)
				if not _passable(cj * cols + ci + sx, layer, slope_limit) or not _passable((cj + signi(off.y)) * cols + ci + sx, layer, slope_limit):
					continue
			elif absi(off.y) == 2:
				var sy := signi(off.y)
				if not _passable((cj + sy) * cols + ci, layer, slope_limit) or not _passable((cj + sy) * cols + ci + signi(off.x), layer, slope_limit):
					continue
			var plan := Vector2(off).length() * CELL_M
			var rise := _height[nk] - _height[k]
			var cost := key + sqrt(plan * plan + rise * rise)
			if cost >= best[nk]:
				continue
			best[nk] = cost # kept even just past the limit: it places the shading's edge between the cells
			if cost <= budget:
				_push(cost, nk)
	for k in n:
		if best[k] == INF:
			continue
		_margin[k] = maxf(_margin[k], budget - best[k])
		if best[k] <= budget and band[k] == 0:
			band[k] = layer + 1


func _passable(k: int, layer: int, slope_limit: float) -> bool:
	return _grade[k] != 0 and _extra[k] == 0 and _slope[k] <= slope_limit and _need[k] <= layer


func _push(key: float, value: int) -> void:
	_hk.append(key)
	_hv.append(value)
	var i := _hk.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if _hk[parent] <= _hk[i]:
			break
		_swap(i, parent)
		i = parent


func _pop() -> int:
	var top := _hv[0]
	var last := _hk.size() - 1
	_hk[0] = _hk[last]
	_hv[0] = _hv[last]
	_hk.resize(last)
	_hv.resize(last)
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < last and _hk[l] < _hk[m]:
			m = l
		if r < last and _hk[r] < _hk[m]:
			m = r
		if m == i:
			break
		_swap(i, m)
		i = m
	return top


func _swap(a: int, b: int) -> void:
	var key := _hk[a]
	_hk[a] = _hk[b]
	_hk[b] = key
	var value := _hv[a]
	_hv[a] = _hv[b]
	_hv[b] = value


# --- Straight lines (Rapid, Jump) ---------------------------------------------------------------------
## Walks a ray every half degree and marks the cells it reaches. A ray stops at the table edge, a solid piece, ground
## that is too steep, an enemy, or when its length passes the allowance for the worst going met so far. For a jump
## the length is measured flat and the going doesn't matter.
func _rays(start: Vector2, budgets: PackedFloat32Array, slope_limit: float, jump: bool) -> void:
	var rays := int(360.0 / RAY_STEP_DEG)
	var longest := maxf(budgets[0], 0.0)
	var start_height := map.ground_height(start.x, start.y)
	for r in rays:
		var direction := Vector2.from_angle(TAU * float(r) / rays)
		var travelled := 0.0
		var layer := 0
		var previous_height := start_height
		var t := SAMPLE_M
		while t <= longest + SAMPLE_M:
			var p := start + direction * t
			t += SAMPLE_M
			if not map.field.in_bounds(p.x, p.y):
				break
			var k := _cell_at(p)
			if _grade[k] == 0 or _extra[k] != 0 or _slope[k] > slope_limit:
				break
			if not jump:
				layer = maxi(layer, _need[k])
			var h := map.ground_height(p.x, p.y)
			if jump:
				travelled += SAMPLE_M
			else:
				travelled += sqrt(SAMPLE_M * SAMPLE_M + (h - previous_height) * (h - previous_height))
			previous_height = h
			if budgets[layer] <= 0.0:
				break
			_margin[k] = maxf(_margin[k], budgets[layer] - travelled)
			if travelled > budgets[layer]:
				break
			if band[k] == 0 or layer + 1 < band[k]:
				band[k] = layer + 1


# --- Helpers -------------------------------------------------------------------------------------------
func _centre(i: int, j: int) -> Vector2:
	return Vector2(minf((i + 0.5) * CELL_M, map.field.width_m - 0.01), minf((j + 0.5) * CELL_M, map.field.depth_m - 0.01))


func _cell_at(p: Vector2) -> int:
	return clampi(int(p.y / CELL_M), 0, rows - 1) * cols + clampi(int(p.x / CELL_M), 0, cols - 1)


## Marks the cells whose centre lies in any of the circles (Vector3: x, z, radius).
func _stamp(circles: Array, into: PackedByteArray) -> void:
	for circle: Vector3 in circles:
		var r := circle.z
		var i0 := maxi(floori((circle.x - r) / CELL_M), 0)
		var i1 := mini(floori((circle.x + r) / CELL_M), cols - 1)
		var j0 := maxi(floori((circle.y - r) / CELL_M), 0)
		var j1 := mini(floori((circle.y + r) / CELL_M), rows - 1)
		var at := Vector2(circle.x, circle.y)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				if _centre(i, j).distance_to(at) <= r:
					into[j * cols + i] = 1


# --- Drawing -----------------------------------------------------------------------------------------
## A translucent sheet over the ground that can be reached (coloured by band, blending where the band changes), with a
## bright edge along its limit. The grid nodes are the cell centres; the limit is a marching-squares contour through
## them: it crosses between two nodes where the allowance runs out (placed by how much each has left), or at the
## cell's edge where the other node is solid, so the outline is smooth instead of following the cells.
func build_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for j in rows - 1:
		for i in cols - 1:
			var k00 := j * cols + i
			var k10 := k00 + 1
			var k01 := k00 + cols
			var k11 := k01 + 1
			if band[k00] == 0 and band[k10] == 0 and band[k01] == 0 and band[k11] == 0:
				continue
			_triangle(vertices, colors, k00, k10, k01)
			_triangle(vertices, colors, k10, k11, k01)
	var mesh := ArrayMesh.new()
	if vertices.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The part of one grid triangle (three node indices) that is inside the reachable area, with the edge strip along its limit.
func _triangle(vertices: PackedVector3Array, colors: PackedColorArray, a: int, b: int, c: int) -> void:
	var inside: Array[int] = []
	var outside: Array[int] = []
	for k in [a, b, c]:
		if band[k] > 0:
			inside.append(k)
		else:
			outside.append(k)
	match inside.size():
		3:
			_emit(vertices, colors, _centre_of(a), _centre_of(b), _centre_of(c), _fill(a), _fill(b), _fill(c))
		1:
			var p := inside[0]
			var q := _crossing(p, outside[0])
			var r := _crossing(p, outside[1])
			_emit(vertices, colors, _centre_of(p), q, r, _fill(p), _fill(p), _fill(p))
			_edge(vertices, colors, q, r, _centre_of(p), band[p])
		2:
			var p := inside[0]
			var q := inside[1]
			var out := outside[0]
			var pq := _crossing(p, out)
			var qq := _crossing(q, out)
			_emit(vertices, colors, _centre_of(p), _centre_of(q), qq, _fill(p), _fill(q), _fill(q))
			_emit(vertices, colors, _centre_of(p), qq, pq, _fill(p), _fill(q), _fill(p))
			_edge(vertices, colors, pq, qq, (_centre_of(p) + _centre_of(q)) * 0.5, band[p])


func _centre_of(k: int) -> Vector2:
	return _centre(k % cols, floori(float(k) / cols))


func _fill(k: int) -> Color:
	return FILL_COLORS[band[k] - 1]


## Where the outline crosses between an inside node and an outside one.
func _crossing(inside: int, outside: int) -> Vector2:
	var t := 0.5
	if _solid[outside] == 0:
		var here := _margin[inside]
		t = clampf(here / (here - _margin[outside]), 0.05, 0.95) if here - _margin[outside] > 0.001 else 0.5
	return _centre_of(inside).lerp(_centre_of(outside), t)


func _up(p: Vector2) -> Vector3:
	var x := clampf(p.x, 0.0, map.field.width_m - 0.01)
	var z := clampf(p.y, 0.0, map.field.depth_m - 0.01)
	return Vector3(x, map.ground_height(x, z) + LIFT, z)


func _emit(vertices: PackedVector3Array, colors: PackedColorArray, p: Vector2, q: Vector2, r: Vector2, cp: Color, cq: Color, cr: Color) -> void:
	vertices.append(_up(p))
	vertices.append(_up(q))
	vertices.append(_up(r))
	colors.append(cp)
	colors.append(cq)
	colors.append(cr)


## A strip along the limit p-q, reaching inwards (towards `inner`).
func _edge(vertices: PackedVector3Array, colors: PackedColorArray, p: Vector2, q: Vector2, inner: Vector2, b: int) -> void:
	var along := q - p
	if along.length() < 0.05:
		return
	var inward := Vector2(-along.y, along.x).normalized()
	if inward.dot(inner - p) < 0.0:
		inward = -inward
	var color := EDGE_COLORS[b - 1]
	var p2 := p + inward * EDGE_WIDTH
	var q2 := q + inward * EDGE_WIDTH
	var lift := Vector3(0.0, 0.06, 0.0)
	var a3 := _up(p) + lift
	var b3 := _up(q) + lift
	var c3 := _up(p2) + lift
	var d3 := _up(q2) + lift
	for v: Vector3 in [a3, b3, c3, b3, d3, c3]:
		vertices.append(v)
		colors.append(color)
