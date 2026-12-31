@tool
extends RefCounted
# Audits a project's assets four ways and returns all of them in one pass:
#
# 1. "unused" — asset files that nothing appears to reference. A file counts
#    as used if either its res:// path OR its uid://... (resolved via
#    ResourceLoader.get_resource_uid, same as Godot's own importer uses)
#    shows up as plain text anywhere in the project's text-based files.
#    Checking the uid as well as the path matters because a scene can
#    reference a resource purely by uid="uid://..." with a stale path=
#    string sitting right next to it — a path-only search would wrongly
#    call that resource unused. Each unused entry also gets a confidence
#    tier (see _confidence below) so a buyer can triage the long tail of
#    "probably fine" results separately from the ones worth acting on first.
# 2. "oversized" — image files whose pixel dimensions are large enough
#    (default: either side over 2048px) that they are a common, easy-to-miss
#    cause of bloated exports and slow imports, independent of whether the
#    image is referenced anywhere.
# 3. "dead_folders" — folders where every asset file placed directly inside
#    that folder is unused (subfolders are reported separately on their own
#    merits). A folder like this is usually a leftover from a cut feature or
#    an old art pass, not a loose file worth reviewing one at a time.
# 4. "unlicensed" — folders that contain third-party-looking asset files
#    (anything that isn't a .gd/.cs/.tscn/.tres you authored) but have no
#    LICENSE/CREDITS/ATTRIBUTION/NOTICE file anywhere from that folder up to
#    the project root. Shipping bundled art, audio or fonts without keeping
#    their license text next to them is one of the most common Asset
#    Store/store-review rejections, so this is a correctness check, not a
#    tidiness one.
#
# All heuristics are static: they cannot see references built at runtime
# from a variable, and "oversized" is a size judgement call, not a defect —
# review before deleting or resizing anything.

const ASSET_EXTENSIONS := [
	"png", "jpg", "jpeg", "webp", "svg", "bmp", "hdr", "exr",
	"ogg", "wav", "mp3",
	"ttf", "otf", "woff", "woff2",
	"tres", "res", "theme",
	"glb", "gltf", "obj", "fbx", "mesh",
]
const TEXT_EXTENSIONS := ["tscn", "tres", "gd", "cs", "cfg", "import", "theme", "godot"]
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp", "bmp"]
const SKIP_DIRS := [".godot", ".git", "addons/unused_resource_finder"]
const OVERSIZED_DIMENSION_PX := 2048
const LICENSE_FILENAMES := ["license", "licence", "credits", "attribution", "notice"]

func scan(root: String = "res://") -> Dictionary:
	var all_entries: Array = []
	_walk(root, all_entries)

	var assets: Array = []
	var text_blob := ""
	var license_dirs := {}
	for entry in all_entries:
		var ext: String = entry["path"].get_extension().to_lower()
		if ext in ASSET_EXTENSIONS:
			assets.append(entry)
		if ext in TEXT_EXTENSIONS:
			var f := FileAccess.open(entry["path"], FileAccess.READ)
			if f:
				text_blob += f.get_as_text()
				text_blob += "\n"
				f.close()
		var stem: String = entry["path"].get_file().get_basename().to_lower()
		if stem in LICENSE_FILENAMES:
			license_dirs[entry["path"].get_base_dir()] = true

	var orphans: Array = []
	var oversized: Array = []
	var unused_by_dir := {}
	var asset_count_by_dir := {}
	for asset in assets:
		var path: String = asset["path"]
		var dir: String = path.get_base_dir()
		asset_count_by_dir[dir] = asset_count_by_dir.get(dir, 0) + 1
		if not _is_referenced(path, text_blob):
			var confidence := _confidence(path, text_blob)
			orphans.append({"path": path, "size": asset["size"], "confidence": confidence})
			unused_by_dir[dir] = unused_by_dir.get(dir, 0) + 1
		var ext: String = path.get_extension().to_lower()
		if ext in IMAGE_EXTENSIONS:
			var dims := _image_dimensions(path)
			if dims.x > OVERSIZED_DIMENSION_PX or dims.y > OVERSIZED_DIMENSION_PX:
				oversized.append({"path": path, "size": asset["size"], "width": int(dims.x), "height": int(dims.y)})

	var dead_folders: Array = []
	for dir in asset_count_by_dir.keys():
		if unused_by_dir.get(dir, 0) == asset_count_by_dir[dir]:
			dead_folders.append({"path": dir, "asset_count": asset_count_by_dir[dir]})

	var unlicensed: Array = []
	for dir in asset_count_by_dir.keys():
		if not _has_license_in_ancestry(dir, license_dirs):
			unlicensed.append({"path": dir, "asset_count": asset_count_by_dir[dir]})

	orphans.sort_custom(func(a, b): return a["path"] < b["path"])
	oversized.sort_custom(func(a, b): return (a["width"] * a["height"]) > (b["width"] * b["height"]))
	dead_folders.sort_custom(func(a, b): return a["path"] < b["path"])
	unlicensed.sort_custom(func(a, b): return a["path"] < b["path"])
	return {
		"unused": orphans,
		"oversized": oversized,
		"dead_folders": dead_folders,
		"unlicensed": unlicensed,
	}

func _is_referenced(path: String, text_blob: String) -> bool:
	if text_blob.contains(path):
		return true
	var uid := ResourceLoader.get_resource_uid(path)
	if uid != ResourceUID.INVALID_ID:
		var uid_text := ResourceUID.id_to_text(uid)
		if text_blob.contains(uid_text):
			return true
	return false

# "High" confidence means the scan found nothing that would explain the file
# being loaded another way. "Low" means the file's name looks like one of a
# procedurally-numbered set (e.g. "frame_07.png") and the shared, non-numeric
# part of that name ("frame_") turns up elsewhere in the project's code —
# a strong sign it's actually built from a loop or format string at runtime
# (res://frames/frame_%02d.png % i) rather than genuinely unused.
func _confidence(path: String, text_blob: String) -> String:
	var stem: String = path.get_file().get_basename()
	var stripped := stem.rstrip("0123456789")
	if stripped == stem or stripped.is_empty():
		return "High"
	if text_blob.contains(stripped):
		return "Low"
	return "High"

func _has_license_in_ancestry(dir: String, license_dirs: Dictionary) -> bool:
	if license_dirs.has("res://"):
		return true
	var relative: String = dir.trim_prefix("res://")
	var parts: PackedStringArray = relative.split("/", false)
	var current := "res://"
	for part in parts:
		current = current.path_join(part)
		if license_dirs.has(current):
			return true
	return false

func _image_dimensions(path: String) -> Vector2i:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return Vector2i.ZERO
	return Vector2i(img.get_width(), img.get_height())

func _walk(path: String, results: Array) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry in [".", ".."]:
			entry = dir.get_next()
			continue
		var full_path: String = path.path_join(entry)
		var relative: String = full_path.replace("res://", "")
		if dir.current_is_dir():
			var skip := false
			for skip_dir in SKIP_DIRS:
				if relative.begins_with(skip_dir):
					skip = true
					break
			if not skip:
				_walk(full_path, results)
		else:
			if not entry.ends_with(".import"):
				results.append({"path": full_path, "size": FileAccess.get_file_as_bytes(full_path).size()})
		entry = dir.get_next()
	dir.list_dir_end()
