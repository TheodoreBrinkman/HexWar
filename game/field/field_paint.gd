extends RefCounted
## Painted terrain on the height-map table: brush strokes over the ground, in meters. A stroke is a capsule (a segment
## and a radius) painted with the id of a foliage piece type (FieldPieces), or with ERASE. Each spot holds one painted
## type: the latest stroke covering it wins. Rows travel in FieldMap.layout()["paint"] as [id, ax, az, bx, bz, radius].
## Pure data: no scene tree.

const ERASE := ""
const BUCKET_M := 16.0

var rows: Array = [] # [id, ax, az, bx, bz, radius], oldest first

var _buckets: Dictionary = {} # Vector2i -> PackedInt32Array of row indices, oldest first
var _bounds: Dictionary = {} # id -> Rect2 around everything painted with it


func clear() -> void:
	rows.clear()
	_buckets.clear()
	_bounds.clear()


func is_empty() -> bool:
	return rows.is_empty()


## Adds a stroke from a to b. Returns the rectangle it covers.
func add(id: String, a: Vector2, b: Vector2, radius: float) -> Rect2:
	var index := rows.size()
	rows.append([id, a.x, a.y, b.x, b.y, radius])
	var rect := stroke_rect(a, b, radius)
	var from := Vector2i((rect.position / BUCKET_M).floor())
	var to := Vector2i((rect.end / BUCKET_M).floor())
	for j in range(from.y, to.y + 1):
		for i in range(from.x, to.x + 1):
			var key := Vector2i(i, j)
			var list: PackedInt32Array = _buckets.get(key, PackedInt32Array())
			list.append(index)
			_buckets[key] = list
	if id != ERASE:
		_bounds[id] = (_bounds[id] as Rect2).merge(rect) if _bounds.has(id) else rect
	return rect


static func stroke_rect(a: Vector2, b: Vector2, radius: float) -> Rect2:
	return Rect2(a, Vector2.ZERO).expand(b).grow(radius)


## The type ids that have been painted (some may since have been erased or painted over), in first-painted order.
func ids() -> Array:
	return _bounds.keys()


## A rectangle holding everything painted with `id`.
func bounds(id: String) -> Rect2:
	return _bounds.get(id, Rect2())


## The type painted at `p`, or ERASE ("") when the spot is bare.
func type_at(p: Vector2) -> String:
	var list: PackedInt32Array = _buckets.get(Vector2i((p / BUCKET_M).floor()), PackedInt32Array())
	for k in range(list.size() - 1, -1, -1):
		var row: Array = rows[list[k]]
		var a := Vector2(row[1], row[2])
		var b := Vector2(row[3], row[4])
		var radius: float = row[5]
		if Geometry2D.get_closest_point_to_segment(p, a, b).distance_squared_to(p) <= radius * radius:
			return row[0]
	return ERASE
