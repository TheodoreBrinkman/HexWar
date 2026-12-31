@tool
extends EditorExportPlugin
## Mod version of the HexWar export check. Copy this one file into a mod project (it needs nothing else from the game) and
## register it from an editor plugin (`add_export_plugin(preload("mod_export_check.gd").new())`), or enable the
## "HexWar Export Check" plugin in the HexWar project, which registers it for you.
##
## When you export a mod pack (Project > Export > Export PCK/ZIP) it looks at every mod in res://mods/<id>/ that the
## preset exports and makes sure the files its JSON refers to are really in the pack:
##   - the data files listed in mod.json (factions, units, faction_units, assets, munitions, sounds, terrain),
##   - the models, destroyed models, munition models, terrain decor models, sounds and faction symbols those data files name,
##   - the textures and other files the models use.
## Anything missing is added to the pack automatically (the log says which, and what to put in the preset); anything
## that can't be added, a reference to a file that does not exist, a wrong mod id, or a file type the game refuses to
## load from a mod is reported as an error. A mod the preset does not export at all is skipped.
##
## Project setting `hexwar/export/auto_include_mod_assets` (default true): set it to false to only report.

const SETTING_AUTO_INCLUDE := "hexwar/export/auto_include_mod_assets"
const TAG := "[HexWar mod export check] "
const MODS_ROOT := "res://mods"
const KINDS: Array[String] = ["factions", "units", "assets", "munitions", "sounds", "terrain", "field_pieces"]
## Keep in step with Mods.ZIP_ALLOWED_EXTENSIONS (what the game accepts from a mod pack it receives).
const ALLOWED_EXTENSIONS: Array[String] = ["json", "md", "txt", "gltf", "glb", "fbx", "bin", "png", "jpg", "jpeg", "webp", "svg", "wav", "ogg", "mp3", "import", "ctex", "scn", "res", "md5", "oggvorbisstr", "mp3str", "sample", "tex", "stex"]
## Packs the game never runs these from a mod; flagged specially.
const REFUSED_EXTENSIONS: Array[String] = ["gd", "cs", "tscn", "scn", "tres", "dll", "so", "gdextension"]

var _listed: Dictionary = {}
var _closure: Dictionary = {}


func _get_name() -> String:
	return "HexWarModExportCheck"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var preset := get_export_preset()
	if preset == null:
		return
	_prepare(preset)
	var auto_include := bool(ProjectSettings.get_setting(SETTING_AUTO_INCLUDE, true))
	var dir := DirAccess.open(MODS_ROOT)
	if dir == null:
		return
	for folder in dir.get_directories():
		if FileAccess.file_exists("%s/%s/mod.json" % [MODS_ROOT, folder]):
			_check_mod(preset, folder, auto_include)


func _check_mod(preset: EditorExportPreset, folder: String, auto_include: bool) -> void:
	var root := "%s/%s" % [MODS_ROOT, folder]
	var refs := _collect(root, folder)
	var files: Dictionary = refs["files"]
	var broken: Dictionary = refs["broken"]
	var in_scope := false
	for path: String in files:
		if _status(preset, path) == "ok":
			in_scope = true
			break
	if not in_scope:
		print(TAG + "mod '%s' is not part of this export; skipped." % folder)
		return
	for problem: String in refs["problems"]:
		push_error(TAG + "mod '%s': %s" % [folder, problem])
	for path: String in broken:
		push_error(TAG + "mod '%s': %s refers to %s, which does not exist." % [folder, broken[path], path])
	var missing: Array[String] = []
	var excluded: Array[String] = []
	var added: Array[String] = []
	var unfixable: Array[String] = []
	for path: String in files:
		match _status(preset, path):
			"missing":
				missing.append(path)
				if auto_include and _add(path):
					added.append(path)
				else:
					unfixable.append(path)
			"excluded":
				excluded.append(path)
	print(TAG + "mod '%s': %d file(s) referenced, %d missing, %d excluded by filter." % [folder, files.size(), missing.size(), excluded.size()])
	if not excluded.is_empty():
		push_error(TAG + "mod '%s': the exclude filter removes %d file(s) the mod needs, e.g. %s." % [folder, excluded.size(), excluded[0]])
	if missing.is_empty():
		return
	var advice := "Fix the preset: add '%s/*' to 'Filters to export non-resource files/folders' (and tick the mod folder in the Resources tab for 'selected resources' presets)." % root
	if not added.is_empty():
		push_warning(TAG + "mod '%s': %d file(s) were not in the pack and were added automatically (%s). %s" % [folder, added.size(), ", ".join(added.slice(0, 3)) + ("..." if added.size() > 3 else ""), advice])
	if not unfixable.is_empty():
		push_error(TAG + "mod '%s': %d file(s) are missing from the pack and could not be added, e.g. %s. %s" % [folder, unfixable.size(), unfixable[0], advice])


# --- What a mod refers to ---------------------------------------------------------------------
## {files: {path: why}, broken: {path: why}, problems: PackedStringArray} for the mod in `root`.
func _collect(root: String, folder: String) -> Dictionary:
	var files: Dictionary = {}
	var broken: Dictionary = {}
	var problems := PackedStringArray()
	var manifest_path := root + "/mod.json"
	files[manifest_path] = "mod manifest"
	var manifest := _read(manifest_path)
	if manifest.is_empty():
		problems.append("mod.json is missing or is not a valid JSON object")
		return {"files": files, "broken": broken, "problems": problems}
	if str(manifest.get("id", "")) != folder:
		problems.append("mod.json \"id\" ('%s') must equal the folder name '%s'" % [manifest.get("id", ""), folder])
	var data_files: Array[Array] = [] # [kind, path]
	for kind in KINDS:
		for name_value in _as_list(manifest.get(kind, [])):
			data_files.append([kind, _full(root, str(name_value))])
	var faction_units: Variant = manifest.get("faction_units", {})
	if faction_units is Dictionary:
		for key in faction_units:
			for name_value in _as_list(faction_units[key]):
				data_files.append(["units", _full(root, str(name_value))])
	for pair in data_files:
		var kind: String = pair[0]
		var path: String = pair[1]
		_need(files, broken, root, path, "%s file listed in mod.json" % kind)
		var data := _read(path)
		match kind:
			"assets":
				for id: String in _entries(data, "assets"):
					var entry: Dictionary = data["assets"][id]
					_need(files, broken, root, _full(root, str(entry.get("scene", ""))), "asset '%s'" % id)
					_need(files, broken, root, _full(root, str(entry.get("destroyed", ""))), "asset '%s' (destroyed model)" % id)
			"munitions":
				for id: String in _entries(data, "munitions"):
					var entry: Dictionary = data["munitions"][id]
					if str(entry.get("kind", "bolt")) == "model":
						_need(files, broken, root, _full(root, str(entry.get("file", ""))), "munition '%s'" % id)
			"sounds":
				for id: String in _entries(data, "sounds"):
					var entry: Dictionary = data["sounds"][id]
					var file := str(entry.get("file", ""))
					if file == "":
						continue
					var full := _full(root, file)
					if FileAccess.file_exists(full) or not entry.has("synth"): # (a recipe quietly replaces a missing file)
						_need(files, broken, root, full, "sound '%s'" % id)
			"field_pieces":
				for id: String in _entries(data, "pieces"):
					var decor: Variant = data["pieces"][id].get("decor", [])
					for item: Variant in (decor if decor is Array else []):
						if item is Dictionary and item.has("model"):
							_need(files, broken, root, _full(root, str(item["model"])), "field piece '%s' decor model" % id)
			"terrain":
				for table_key in ["tiles", "visuals"]:
					for id: String in _entries(data, table_key):
						var decor: Variant = data[table_key][id].get("decor", [])
						for item: Variant in (decor if decor is Array else []):
							if item is Dictionary and item.has("model"):
								_need(files, broken, root, _full(root, str(item["model"])), "terrain '%s' decor model" % id)
			"factions":
				for key: String in _entries(data, "factions"):
					_need(files, broken, root, _full(root, str(data["factions"][key].get("symbol", ""))), "faction '%s' symbol" % key)
	# Textures and other files the models use.
	for path: String in files.keys():
		if path.get_extension().to_lower() == "json":
			continue
		for dependency in ResourceLoader.get_dependencies(path):
			var text := str(dependency)
			var dep_path := text.get_slice("::", text.get_slice_count("::") - 1)
			if dep_path.begins_with("res://") and FileAccess.file_exists(dep_path) and not files.has(dep_path):
				files[dep_path] = "used by %s" % path.get_file()
	# File types the game refuses.
	for path: String in files:
		var ext := path.get_extension().to_lower()
		if REFUSED_EXTENSIONS.has(ext) or (ext != "" and not ALLOWED_EXTENSIONS.has(ext) and not path.begins_with("res://.godot")):
			problems.append("%s (%s) is a file type the game will not load from a mod" % [path, files[path]])
	return {"files": files, "broken": broken, "problems": problems}


## A path written in a mod's data: relative to the mod folder unless it starts with res://.
func _full(root: String, value: String) -> String:
	if value == "" or value.contains(".."):
		return ""
	return value if value.begins_with("res://") else "%s/%s" % [root, value]


func _need(files: Dictionary, broken: Dictionary, root: String, path: String, why: String) -> void:
	if path == "":
		return
	if not path.begins_with(root + "/"):
		broken[path] = why + " (outside the mod's folder)"
	elif FileAccess.file_exists(path):
		if not files.has(path):
			files[path] = why
	elif not broken.has(path):
		broken[path] = why


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _as_list(value: Variant) -> Array:
	return value if value is Array else [value]


## Ids of the dictionary entries under `data[key]` (comment keys and non-objects skipped).
func _entries(data: Dictionary, key: String) -> Array[String]:
	var out: Array[String] = []
	var table: Variant = data.get(key, {})
	if table is Dictionary:
		for id: String in table:
			if not id.begins_with("_") and typeof(table[id]) == TYPE_DICTIONARY:
				out.append(id)
	return out


# --- Is a file in the export? -----------------------------------------------------------------
func _prepare(preset: EditorExportPreset) -> void:
	_listed.clear()
	_closure.clear()
	for path in preset.get_files_to_export():
		_listed[path] = true
	var roots: Array[String] = []
	for path: String in _listed:
		roots.append(path)
	roots.append(str(ProjectSettings.get_setting("application/run/main_scene", "")))
	while not roots.is_empty():
		var path: String = roots.pop_back()
		if path == "" or _closure.has(path) or not FileAccess.file_exists(path):
			continue
		_closure[path] = true
		for dependency in ResourceLoader.get_dependencies(path):
			var text := str(dependency)
			roots.append(text.get_slice("::", text.get_slice_count("::") - 1))


## "ok", "missing" or "excluded" for one file under the preset.
func _status(preset: EditorExportPreset, path: String) -> String:
	if _matches(preset.get_exclude_filter(), path):
		return "excluded"
	if _matches(preset.get_include_filter(), path):
		return "ok"
	var mode := preset.get_export_filter()
	if EditorInterface.get_resource_filesystem().get_file_type(path) == "":
		return "ok" if _listed.has(path) and mode != EditorExportPreset.EXCLUDE_SELECTED_RESOURCES else "missing"
	match mode:
		EditorExportPreset.EXPORT_ALL_RESOURCES:
			return "ok"
		EditorExportPreset.EXCLUDE_SELECTED_RESOURCES:
			return "missing" if _listed.has(path) else "ok"
		EditorExportPreset.EXPORT_CUSTOMIZED:
			return "missing" if preset.get_file_export_mode(path, 0) == 3 else "ok"
	return "ok" if _closure.has(path) else "missing"


func _matches(filters: String, path: String) -> bool:
	for pattern in filters.split(",", false):
		var text := pattern.strip_edges()
		if text != "" and (path.matchn(text) or path.trim_prefix("res://").matchn(text)):
			return true
	return false


## Adds one file (a plain file as it is; an imported asset as its imported data + .import file). False when it can't.
func _add(path: String) -> bool:
	var import_path := path + ".import"
	if not FileAccess.file_exists(import_path):
		# Not an imported asset (.json is a "JSON" resource to the editor, but the game reads the file itself).
		add_file(path, FileAccess.get_file_as_bytes(path), false)
		return true
	var config := ConfigFile.new()
	if config.load(import_path) != OK:
		return false
	var destinations: Array = config.get_value("deps", "dest_files", [])
	if destinations.is_empty():
		return false
	for destination in destinations:
		if FileAccess.file_exists(str(destination)):
			add_file(str(destination), FileAccess.get_file_as_bytes(str(destination)), false)
	add_file(import_path, FileAccess.get_file_as_bytes(import_path), false)
	return true
