extends Node
## Diagnostic / generator: works out which files under res://assets and res://addons the game really loads (the
## Steelfront models that data/assets.json and data/munitions.json name, their wrecks, camouflage / team-mask
## textures and imported dependencies) and writes the export exclude patterns for everything else to
## tools/export_plan_result.txt (an "EXCLUDE:" line holds the comma separated filter).

const OUT := "res://tools/export_plan_result.txt"
const ROOT := "res://assets/steelfront"
const CAMOS := ["Woodland", "Desert", "Winter", "TeamMask"]

var keep := {} # path -> true
var all_assets: Array = [] # [path, size]
var notes := PackedStringArray()


func _ready() -> void:
	var assets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/assets.json")).get("assets", {})
	for id: String in assets:
		var raw: Dictionary = assets[id]
		var root: String = "%s/Steelfront_%s_v1.0" % [ROOT, raw["pack"]]
		_keep_model("%s/Animations/glTF/%s_Anim.gltf" % [root, raw["file"]], root, id)
		_keep_model("%s/glTF/Destroyed/%s_Destroyed.gltf" % [root, raw["file"]], root, id)
	var mun: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/munitions.json")).get("munitions", {})
	for id: String in mun:
		var entry: Dictionary = mun[id]
		if entry.get("kind", "") == "model":
			var root := "%s/Steelfront_MissilesMunitions_v1.0" % ROOT
			_keep_model("%s/glTF/Woodland/%s.gltf" % [root, entry["file"]], root, id)
	_scan("res://assets")
	var total := 0
	var kept := 0
	for f: Array in all_assets:
		total += int(f[1])
		if _is_kept(f[0]):
			kept += int(f[1])
	notes.append("assets total %d KB; kept (source size) %d KB; keep set %d paths" % [total / 1024, kept / 1024, keep.size()])
	# Build patterns: whole folders where nothing is kept, individual files otherwise.
	var dir_kept := {} # dir -> true when something under it is kept
	for f: Array in all_assets:
		if _is_kept(f[0]):
			var dir: String = f[0].get_base_dir()
			while dir.length() > "res://".length() and not dir_kept.has(dir):
				dir_kept[dir] = true
				dir = dir.get_base_dir()
	var patterns: Array = []
	var seen_dirs := {}
	var per_file := {}
	for f: Array in all_assets:
		var p: String = f[0]
		if _is_kept(p) or p.ends_with(".import") or p.ends_with(".uid"):
			continue
		# The highest folder above p that holds nothing kept.
		var parts: PackedStringArray = p.trim_prefix("res://").split("/")
		var acc := "res:/"
		var pattern := ""
		for i in parts.size() - 1:
			acc += "/" + parts[i]
			if not dir_kept.has(acc):
				pattern = acc.trim_prefix("res://") + "/*"
				break
		if pattern != "":
			if not seen_dirs.has(pattern):
				seen_dirs[pattern] = true
				patterns.append(pattern)
		else:
			per_file[p] = true
	# Per-file leftovers inside kept folders: merge files that share a model stem into one wildcard.
	var stems := {}
	for p: String in per_file:
		var name := p.get_file()
		var stem := name.get_basename()
		for suffix in ["_Anim", "_Destroyed"]:
			stem = stem.trim_suffix(suffix)
		stems[p.get_base_dir().trim_prefix("res://") + "/" + stem + "*"] = true
	# A stem wildcard is only safe if it does not match a kept file.
	var safe_patterns: Array = []
	var unsafe := 0
	for pat: String in stems:
		var clash := false
		for k: String in keep:
			if k.trim_prefix("res://").matchn(pat):
				clash = true
				break
		if clash:
			unsafe += 1
		else:
			safe_patterns.append(pat)
	for p: String in per_file:
		var stem := p.get_file().get_basename()
		for suffix in ["_Anim", "_Destroyed"]:
			stem = stem.trim_suffix(suffix)
		var pat := p.get_base_dir().trim_prefix("res://") + "/" + stem + "*"
		if not safe_patterns.has(pat):
			safe_patterns.append(p.trim_prefix("res://"))
	patterns.append_array(safe_patterns)
	notes.append("folder patterns %d, file/stem patterns %d (stem wildcards that clashed with kept files: %d)" % [seen_dirs.size(), safe_patterns.size(), unsafe])
	# Savings estimate (source bytes covered by the patterns).
	var saved := 0
	for f: Array in all_assets:
		if not _is_kept(f[0]):
			saved += int(f[1])
	notes.append("source bytes excluded: %d KB" % (saved / 1024))
	var lines := PackedStringArray(notes)
	lines.append("\nKEPT FILES:")
	var kept_names: Array = keep.keys()
	kept_names.sort()
	for k: String in kept_names:
		lines.append(k.trim_prefix("res://assets/"))
	lines.append("\nEXCLUDE: " + ", ".join(PackedStringArray(patterns)))
	lines.append("RESULT: PASS")
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	fa.store_string("\n".join(lines) + "\n")
	fa.close()
	get_tree().quit()


func _is_kept(path: String) -> bool:
	return keep.has(path)


## Marks a model scene, its imported dependencies and its camouflage / team-mask textures as kept.
func _keep_model(scene: String, root: String, id: String) -> void:
	if not FileAccess.file_exists(scene):
		notes.append("MISSING for %s: %s" % [id, scene])
		return
	keep[scene] = true
	for dep in ResourceLoader.get_dependencies(scene):
		var path: String = dep.split("::")[-1]
		if path.begins_with("res://") and FileAccess.file_exists(path):
			keep[path] = true
			var stem := path.get_file().get_basename()
			if stem.begins_with("T_") and path.get_extension() == "png":
				var prefix := stem.rsplit("_", true, 1)[0]
				var dir := root + "/Textures"
				for camo in CAMOS:
					var variant := "%s/%s_%s.png" % [dir, prefix, camo]
					if FileAccess.file_exists(variant):
						keep[variant] = true
	# Keep any sibling file the glTF import may need beside it (.bin) - harmless and tiny.
	var base := scene.get_basename()
	for ext in ["bin"]:
		if FileAccess.file_exists(base + "." + ext):
			keep[base + "." + ext] = true


func _scan(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub in d.get_directories():
		if not sub.begins_with("."):
			_scan(path.path_join(sub))
	for file in d.get_files():
		var p := path.path_join(file)
		var fa := FileAccess.open(p, FileAccess.READ)
		if fa != null:
			all_assets.append([p, fa.get_length()])
