extends RefCounted
## Axial hex math for pointy-top hexes. A hex is a Vector2i(q, r).

## World units are meters. A hex is HEX_WIDTH across, flat to flat; SIZE is the circumradius
## (center to corner) = HEX_WIDTH / sqrt(3). KEEP IN SYNC with HexGridCs.cs.
const HEX_WIDTH := 7.5
const SIZE := 4.3301270189
const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]


static func to_world(hex: Vector2i) -> Vector3:
	return Vector3(SIZE * sqrt(3.0) * (hex.x + hex.y * 0.5), 0.0, SIZE * 1.5 * hex.y)


## The hex containing a world-space point (inverse of to_world, ignoring height).
static func from_world(point: Vector3) -> Vector2i:
	var q := (sqrt(3.0) / 3.0 * point.x - point.z / 3.0) / SIZE
	var r := (2.0 / 3.0 * point.z) / SIZE
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(int(rq), int(rr))


## Every hex within `radius` of `center`, excluding the center itself.
static func range_around(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dq in range(-radius, radius + 1):
		for dr in range(maxi(-radius, -dq - radius), mini(radius, -dq + radius) + 1):
			if dq != 0 or dr != 0:
				out.append(center + Vector2i(dq, dr))
	return out


static func neighbors(hex: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in DIRS:
		out.append(hex + d)
	return out


static func distance(a: Vector2i, b: Vector2i) -> int:
	var dq := a.x - b.x
	var dr := a.y - b.y
	return int((absi(dq) + absi(dr) + absi(dq + dr)) / 2.0)


## A rectangular map of `cols` x `rows` hexes (odd rows shifted half a hex).
static func rectangle(cols: int, rows: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r in rows:
		var shift := int(floor(r / 2.0))
		for c in cols:
			out.append(Vector2i(c - shift, r))
	return out


## All hexes within `radius` of the origin (a hexagon-shaped map).
static func within_radius(radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for q in range(-radius, radius + 1):
		for r in range(maxi(-radius, -q - radius), mini(radius, -q + radius) + 1):
			out.append(Vector2i(q, r))
	return out
