class_name HeightField
extends RefCounted
## A regular grid of ground heights in meters over a width x depth rectangle (x runs 0..width, z runs 0..depth, y is up).
## `base` is the starting surface from a preset (flat, hills, an image, ...); `heights` is the base with every hill piece
## applied on top. Heights between grid vertices are interpolated, so the ground is smooth and the same function serves
## rendering, picking, line of sight and path drawing.

const PRESETS: Dictionary = {
	"flat": {"name": "Flat", "info": "A level table."},
	"gentle": {"name": "Gentle Slopes", "info": "Low, broad undulations a few meters high."},
	"rolling": {"name": "Rolling Hills", "info": "Hills and hollows up to about 16 m."},
	"ridge": {"name": "Central Ridge", "info": "A long ridge across the middle of the table."},
	"valley": {"name": "Valley", "info": "A valley floor between two rising sides."},
	"plateau": {"name": "Plateau", "info": "A raised plateau in the middle with sloping sides."},
	"craters": {"name": "Crater Field", "info": "Shell craters with raised rims."},
}
const IMAGE_PREFIX := "image:" ## a preset id "image:res://path.png" uses the picture's brightness as height
const MAX_CELLS := 640
const MIN_HEIGHT := -20.0
const MAX_HEIGHT := 90.0

var width_m := 0.0
var depth_m := 0.0
var cell_m := 2.0
var nx := 1 ## cells along x (vertices: nx + 1)
var nz := 1
var image_height := 30.0 ## meters a white pixel of an image preset stands for
var base := PackedFloat32Array()
var heights := PackedFloat32Array()


func _init(width: float = 540.0, depth: float = 360.0, cell: float = 2.0) -> void:
	cell_m = clampf(cell, 0.5, 10.0)
	nx = clampi(int(ceil(width / cell_m)), 1, MAX_CELLS)
	nz = clampi(int(ceil(depth / cell_m)), 1, MAX_CELLS)
	width_m = nx * cell_m
	depth_m = nz * cell_m
	base.resize((nx + 1) * (nz + 1))
	heights = base.duplicate()


func is_preset(preset: String) -> bool:
	return PRESETS.has(preset) or preset.begins_with(IMAGE_PREFIX)


## Height of the ground at a point (meters), interpolated; points off the table use the nearest edge.
func height_at(x: float, z: float) -> float:
	var fx := clampf(x / cell_m, 0.0, float(nx))
	var fz := clampf(z / cell_m, 0.0, float(nz))
	var ix := mini(int(fx), nx - 1)
	var iz := mini(int(fz), nz - 1)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * (nx + 1) + ix
	var stride := nx + 1
	return lerpf(lerpf(heights[i], heights[i + 1], tx), lerpf(heights[i + stride], heights[i + stride + 1], tx), tz)


## The surface normal at a point.
func normal_at(x: float, z: float) -> Vector3:
	var e := cell_m
	var dx := height_at(x + e, z) - height_at(x - e, z)
	var dz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-dx / (2.0 * e), 1.0, -dz / (2.0 * e)).normalized()


## Steepness of the ground at a point in degrees (0 = level).
func slope_deg_at(x: float, z: float) -> float:
	return rad_to_deg(acos(clampf(normal_at(x, z).y, -1.0, 1.0)))


func in_bounds(x: float, z: float) -> bool:
	return x >= 0.0 and z >= 0.0 and x <= width_m and z <= depth_m


# --- Presets ----------------------------------------------------------------------------------
## Fills `base` (and `heights`) from a preset id. Unknown ids give a flat table. The lowest point is moved to 0 m.
func generate_base(preset: String, seed_value: int = 0) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var craters: Array[Vector4] = [] # x, z, radius, depth
	var image: Image = null
	match preset:
		"gentle":
			noise.frequency = 0.006
		"rolling":
			noise.frequency = 0.011
			noise.fractal_octaves = 3
		"ridge", "valley":
			noise.frequency = 0.02
		"craters":
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value
			for i in 9:
				craters.append(Vector4(rng.randf_range(0.0, width_m), rng.randf_range(0.0, depth_m), rng.randf_range(16.0, 40.0), rng.randf_range(2.5, 6.0)))
		_:
			if preset.begins_with(IMAGE_PREFIX):
				image = _load_image(preset.substr(IMAGE_PREFIX.length()))
				if image == null:
					push_warning("HeightField: cannot load height-map image '%s'; using a flat table" % preset)
	var stride := nx + 1
	var low := INF
	for iz in nz + 1:
		for ix in nx + 1:
			var h := _preset_height(preset, noise, ix * cell_m, iz * cell_m, craters, image)
			base[iz * stride + ix] = h
			low = minf(low, h)
	for i in base.size():
		base[i] -= low
	heights = base.duplicate()


func _preset_height(preset: String, noise: FastNoiseLite, x: float, z: float, craters: Array[Vector4], image: Image) -> float:
	var n := noise.get_noise_2d(x, z) * 0.5 + 0.5 # 0..1
	match preset:
		"gentle":
			return n * 6.0
		"rolling":
			return n * 16.0
		"ridge":
			var t := (z - depth_m * 0.5) / 55.0
			return 24.0 * exp(-t * t) + n * 4.0
		"valley":
			var t := (z - depth_m * 0.5) / 70.0
			return 22.0 * (1.0 - exp(-t * t)) + n * 3.0
		"plateau":
			var d := Vector2((x - width_m * 0.5) / (width_m * 0.3), (z - depth_m * 0.5) / (depth_m * 0.3)).length()
			return 14.0 * (1.0 - smoothstep(0.8, 1.3, d))
		"craters":
			var h := 0.0
			for c in craters:
				var d := Vector2(x - c.x, z - c.y).length() / c.z
				if d < 1.0:
					h -= c.w * 0.5 * (1.0 + cos(PI * d))
				elif d < 1.4:
					h += c.w * 0.25 * 0.5 * (1.0 + cos(PI * (d - 1.0) / 0.4))
			return h
	if image != null:
		return _image_height(image, x, z)
	return 0.0


func _image_height(image: Image, x: float, z: float) -> float:
	var fx := clampf(x / width_m, 0.0, 1.0) * (image.get_width() - 1)
	var fz := clampf(z / depth_m, 0.0, 1.0) * (image.get_height() - 1)
	var x0 := int(fx)
	var z0 := int(fz)
	var x1 := mini(x0 + 1, image.get_width() - 1)
	var z1 := mini(z0 + 1, image.get_height() - 1)
	var tx := fx - x0
	var tz := fz - z0
	var top := lerpf(_gray(image.get_pixel(x0, z0)), _gray(image.get_pixel(x1, z0)), tx)
	var bottom := lerpf(_gray(image.get_pixel(x0, z1)), _gray(image.get_pixel(x1, z1)), tx)
	return lerpf(top, bottom, tz) * image_height


static func _gray(color: Color) -> float:
	return (color.r + color.g + color.b) / 3.0


static func _load_image(path: String) -> Image:
	if ResourceLoader.exists(path):
		var texture := load(path) as Texture2D
		if texture != null:
			var image := texture.get_image()
			if image != null:
				if image.is_compressed():
					image.decompress()
				return image
	return Image.load_from_file(path) if FileAccess.file_exists(path) else null


# --- Hills ------------------------------------------------------------------------------------
## Heights = base + every hill piece ({data, pos: Vector2, yaw}) in `pieces`.
func bake(pieces: Array) -> void:
	heights = base.duplicate()
	for entry: Dictionary in pieces:
		apply_piece(entry["data"], entry["pos"], float(entry["yaw"]))


## Raises (or digs) the ground for one hill piece. Returns the vertex rectangle it touched.
func apply_piece(piece: Dictionary, pos: Vector2, yaw: float) -> Rect2i:
	if piece["kind"] != "hill":
		return Rect2i()
	var rect := vertex_rect(piece, pos)
	var stride := nx + 1
	var height: float = piece["height"]
	for iz in range(rect.position.y, rect.end.y):
		for ix in range(rect.position.x, rect.end.x):
			var weight := _hill_weight(piece, Vector2(ix * cell_m, iz * cell_m) - pos, yaw)
			if weight > 0.0:
				var i := iz * stride + ix
				heights[i] = clampf(heights[i] + height * weight, MIN_HEIGHT, MAX_HEIGHT)
	return rect


## The vertices a piece can influence (its bounding circle).
func vertex_rect(piece: Dictionary, pos: Vector2) -> Rect2i:
	var bound: float = piece["bound"]
	var ix0 := clampi(int(floor((pos.x - bound) / cell_m)), 0, nx)
	var ix1 := clampi(int(ceil((pos.x + bound) / cell_m)), 0, nx)
	var iz0 := clampi(int(floor((pos.y - bound) / cell_m)), 0, nz)
	var iz1 := clampi(int(ceil((pos.y + bound) / cell_m)), 0, nz)
	return Rect2i(ix0, iz0, ix1 - ix0 + 1, iz1 - iz0 + 1)


## 0..1 how much of a hill's height applies at `offset` (world offset from its center).
func _hill_weight(piece: Dictionary, offset: Vector2, yaw: float) -> float:
	if piece["footprint"] == "circle":
		var d := offset.length() / float(piece["radius"])
		return 0.0 if d >= 1.0 else 0.5 * (1.0 + cos(PI * d))
	var size: Vector2 = piece["size"]
	var local := offset.rotated(yaw) # world -> piece space (Basis(UP, yaw) turns piece space into world)
	var outside := Vector2(maxf(absf(local.x) - size.x * 0.5, 0.0), maxf(absf(local.y) - size.y * 0.5, 0.0)).length()
	var edge: float = piece["edge"]
	if edge <= 0.0:
		return 1.0 if outside <= 0.0 else 0.0
	var t := 1.0 - outside / edge
	return 0.0 if t <= 0.0 else smoothstep(0.0, 1.0, t)
