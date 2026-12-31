@tool
class_name ExportAssetRefs
extends RefCounted
## Finds the files the game loads by path out of its JSON data (res://data/*.json): 3D models, destroyed models,
## munition models, sound files, faction symbols, and the JSON files themselves. Nothing in a scene points at
## them, so Godot's export does not know the game needs them; the export check (export_plugin.gd) makes sure
## they are in the export.
##
## Reads the JSON directly (these scripts run inside the editor, where the game's own scripts don't), so keep the
## path rules below in step with asset_db.gd, munition_fx.gd, sound_fx.gd and factions.gd.

const DATA_DIR := "res://data"
const ASSETS_JSON := "res://data/assets.json"
const MUNITIONS_JSON := "res://data/munitions.json"
const SOUNDS_JSON := "res://data/sounds.json"
const FACTIONS_JSON := "res://data/factions.json"


## {"files": {path: why it is needed}, "broken": {path: what refers to it}} - `broken` are references to files that
## do not exist.
static func collect() -> Dictionary:
	var files: Dictionary = {}
	var broken: Dictionary = {}
	_data_files(DATA_DIR, files)
	_assets(files, broken)
	_munitions(files, broken)
	_sounds(files, broken)
	_factions(files, broken)
	_code(files)
	_dependencies(files)
	return {"files": files, "broken": broken}


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


static func _need(files: Dictionary, broken: Dictionary, path: String, why: String) -> void:
	if path == "":
		return
	if FileAccess.file_exists(path):
		if not files.has(path):
			files[path] = why
	elif not broken.has(path):
		broken[path] = why


## Every .json under res://data (they are read with FileAccess, so they are non-resource files).
static func _data_files(dir_path: String, files: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_data_files(dir_path.path_join(sub), files)
	for file_name in dir.get_files():
		if file_name.get_extension().to_lower() == "json":
			files[dir_path.path_join(file_name)] = "game data"


static func _assets(files: Dictionary, broken: Dictionary) -> void:
	var raw_assets: Dictionary = _read(ASSETS_JSON).get("assets", {})
	for id: String in raw_assets:
		if id.begins_with("_") or typeof(raw_assets[id]) != TYPE_DICTIONARY:
			continue
		var raw: Dictionary = raw_assets[id]
		var scene := str(raw.get("scene", ""))
		var destroyed := str(raw.get("destroyed", ""))
		if scene == "" and raw.has("pack") and raw.has("file"):
			var root: String = AssetDB.PACK_ROOT % str(raw["pack"])
			scene = "%s/Animations/glTF/%s_Anim.gltf" % [root, raw["file"]]
			if destroyed == "":
				destroyed = "%s/glTF/Destroyed/%s_Destroyed.gltf" % [root, raw["file"]]
		_need(files, broken, scene, "asset '%s'" % id)
		_need(files, broken, destroyed, "asset '%s' (destroyed model)" % id)


static func _munitions(files: Dictionary, broken: Dictionary) -> void:
	var raw_munitions: Dictionary = _read(MUNITIONS_JSON).get("munitions", {})
	for id: String in raw_munitions:
		if id.begins_with("_") or typeof(raw_munitions[id]) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_munitions[id]
		var file := str(entry.get("file", ""))
		if str(entry.get("kind", "bolt")) != "model" or file == "":
			continue
		var candidates: Array[String] = []
		if file.begins_with("res://"):
			candidates.append(file)
		else:
			candidates.append("%s/glTF/Woodland/%s.gltf" % [MunitionFX.PACK_ROOT, file])
		var found := false
		for path in candidates: # the game loads the first one that exists
			if FileAccess.file_exists(path):
				files[path] = "munition '%s'" % id
				found = true
				break
		if not found:
			broken[candidates[0]] = "munition '%s'" % id


static func _sounds(files: Dictionary, broken: Dictionary) -> void:
	var raw_sounds: Dictionary = _read(SOUNDS_JSON).get("sounds", {})
	for id: String in raw_sounds:
		if id.begins_with("_") or typeof(raw_sounds[id]) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_sounds[id]
		var file := str(entry.get("file", ""))
		if file == "":
			continue
		if FileAccess.file_exists(file):
			files[file] = "sound '%s'" % id
		elif not entry.has("synth"): # (a sound with a recipe quietly falls back to it)
			broken[file] = "sound '%s'" % id


static func _factions(files: Dictionary, broken: Dictionary) -> void:
	var raw_factions: Dictionary = _read(FACTIONS_JSON).get("factions", {})
	for key: String in raw_factions:
		if typeof(raw_factions[key]) == TYPE_DICTIONARY:
			_need(files, broken, str(raw_factions[key].get("symbol", "")), "faction '%s' symbol" % key)


## Scripts nothing in a scene points at: every `class_name` script (used by name from other scripts, so a preset that
## exports only selected scenes loses them: "Could not find type ..." at startup) and the autoload targets (named in
## project.godot, often by uid://).
static func _code(files: Dictionary) -> void:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		var path := str(entry.get("path", ""))
		if path.begins_with("res://") and FileAccess.file_exists(path) and not files.has(path):
			files[path] = "class '%s'" % entry.get("class", "")
	for property in ProjectSettings.get_property_list():
		var name_text := str(property["name"])
		if not name_text.begins_with("autoload/"):
			continue
		var target := str(ProjectSettings.get_setting(name_text)).trim_prefix("*")
		if target.begins_with("uid://"):
			target = ResourceUID.ensure_path(target)
		if target.begins_with("res://") and FileAccess.file_exists(target) and not files.has(target):
			files[target] = "autoload '%s'" % name_text.trim_prefix("autoload/")


## Textures and other files the models themselves use.
static func _dependencies(files: Dictionary) -> void:
	for path: String in files.keys():
		if path.get_extension().to_lower() == "json":
			continue
		for dependency in ResourceLoader.get_dependencies(path):
			var dep_path := str(dependency).get_slice("::", str(dependency).get_slice_count("::") - 1)
			if dep_path.begins_with("res://") and FileAccess.file_exists(dep_path) and not files.has(dep_path):
				files[dep_path] = "used by %s" % path.get_file()
