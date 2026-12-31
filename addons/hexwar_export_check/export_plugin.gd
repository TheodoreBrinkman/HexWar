@tool
extends EditorExportPlugin
## Runs at the start of every export. The game loads its 3D models, munition models, sounds, faction symbols and data
## files by path out of res://data/*.json, so nothing in a scene tells Godot to export them, and a preset set to
## "selected resources" or without a `*.json` include filter silently leaves them out (the game then falls back to
## procedural models and silence, or fails to start). This checks every file ExportAssetRefs finds against the preset
## and reports each one that would be missing.
##
## Project setting `hexwar/export/auto_include_json_assets` (default true): when on, files that would be missing are
## added to the export automatically (non-resource files as they are, imported assets with their .import data), and
## the export log lists them so the preset can be fixed properly. Turn it off to only report.
##
## Files the preset excludes on purpose (an exclude filter match) are reported and never added.

const SETTING_AUTO_INCLUDE := "hexwar/export/auto_include_json_assets"
const TAG := "[HexWar export check] "

var _listed: Dictionary = {} ## files named in the preset's resource list
var _closure: Dictionary = {} ## those files plus everything they depend on


func _get_name() -> String:
	return "HexWarExportCheck"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var preset := get_export_preset()
	if preset == null:
		return
	if preset.get_export_filter() != EditorExportPreset.EXPORT_ALL_RESOURCES:
		push_error(TAG + "Preset '%s' does not use 'Export all resources in the project for the selected platform'. HexWar loads scripts by class_name and files by path, which no scene points at, so a build from this preset will start with 'Could not find type ...' errors and dead menus. Change Resources > Export Mode on this preset (this check can only patch part of what is missing)." % preset.get_preset_name())
	var refs: Dictionary = ExportAssetRefs.collect()
	var files: Dictionary = refs["files"]
	var broken: Dictionary = refs["broken"]
	for path: String in broken:
		push_error(TAG + "%s refers to %s, which does not exist." % [broken[path], path])
	_prepare(preset)
	var auto_include := bool(ProjectSettings.get_setting(SETTING_AUTO_INCLUDE, true))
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
	print(TAG + "%d file(s) loaded through the JSON data checked against preset '%s': %d missing, %d excluded by filter." % [files.size(), preset.get_preset_name(), missing.size(), excluded.size()])
	if not excluded.is_empty():
		push_error(TAG + "The exclude filter removes %d file(s) the game loads, e.g. %s. The game will fall back to procedural models / silence for them." % [excluded.size(), excluded[0]])
	if missing.is_empty():
		return
	var code_missing := 0
	for path in missing:
		var why := str(files[path])
		if why.begins_with("class '") or why.begins_with("autoload '"):
			code_missing += 1
	if code_missing > 0:
		push_error(TAG + "%d script(s) the game needs (class_name scripts / autoloads, e.g. %s) are not in this preset, so the exported game would fail at startup with 'Could not find type ...'. Set this preset's Resources > Export Mode to 'Export all resources in the project for the selected platform' (and use the exclude filter for what you don't want, e.g. tools/*, mods/tools/*)." % [code_missing, missing[0]])
	var folders := _folder_patterns(missing)
	var advice := "Fix the preset: add to 'Filters to export non-resource files/folders': %s  (and, for 'selected resources' presets, tick the 3D models / sounds in the Resources tab)." % ", ".join(folders)
	if not added.is_empty():
		push_warning(TAG + "%d file(s) were not in the export and have been added automatically (%s). %s" % [added.size(), ", ".join(added.slice(0, 3)) + ("..." if added.size() > 3 else ""), advice])
	if not unfixable.is_empty():
		push_error(TAG + "%d file(s) are missing from the export and could not be added automatically, e.g. %s. %s" % [unfixable.size(), unfixable[0], advice])


# --- Is a file in the export? -----------------------------------------------------------------
func _prepare(preset: EditorExportPreset) -> void:
	_listed.clear()
	_closure.clear()
	for path in preset.get_files_to_export():
		_listed[path] = true
	var roots: Array[String] = []
	for path: String in _listed:
		roots.append(path)
	# The engine always exports the main scene and the autoloads.
	roots.append(str(ProjectSettings.get_setting("application/run/main_scene", "")))
	for property in ProjectSettings.get_property_list():
		var name_text := str(property["name"])
		if name_text.begins_with("autoload/"):
			roots.append(str(ProjectSettings.get_setting(name_text)).trim_prefix("*"))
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
	var is_resource := EditorInterface.get_resource_filesystem().get_file_type(path) != ""
	if not is_resource:
		# Non-resource files (our .json) are only exported when an include filter names them (or the list does).
		return "ok" if _listed.has(path) and mode != EditorExportPreset.EXCLUDE_SELECTED_RESOURCES else "missing"
	match mode:
		EditorExportPreset.EXPORT_ALL_RESOURCES:
			return "ok"
		EditorExportPreset.EXCLUDE_SELECTED_RESOURCES:
			return "missing" if _listed.has(path) else "ok"
		EditorExportPreset.EXPORT_CUSTOMIZED:
			return "missing" if preset.get_file_export_mode(path, 0) == 3 else "ok" # 3 = remove from the export
	return "ok" if _closure.has(path) else "missing"


func _matches(filters: String, path: String) -> bool:
	for pattern in filters.split(",", false):
		var text := pattern.strip_edges()
		if text != "" and (path.matchn(text) or path.trim_prefix("res://").matchn(text)):
			return true
	return false


# --- Adding what is missing -------------------------------------------------------------------
## Adds one file (a plain file as it is; an imported asset as its imported data + .import file). False when it can't.
func _add(path: String) -> bool:
	var import_path := path + ".import"
	if not FileAccess.file_exists(import_path):
		# Not an imported asset (our .json files, which the editor calls a "JSON" resource, plus text scenes and so
		# on): the file itself is what the game reads, so it goes in as it is.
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


## Folder patterns that would cover the missing files, for the advice message ("res://data/*", ...).
func _folder_patterns(paths: Array[String]) -> PackedStringArray:
	var out: PackedStringArray = []
	for path in paths:
		var pattern := path.get_base_dir() + "/*"
		if not out.has(pattern):
			out.append(pattern)
	return out
