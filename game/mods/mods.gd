class_name Mods
extends RefCounted
## Mod support. A mod is a resource pack (.pck or .zip) dropped into the mods folder; it adds data files (units,
## factions, munitions, sounds, 3D assets) plus the models, images and audio they use. Nothing is patched in code: the
## databases (UnitDB, Factions, AssetDB, MunitionFX, SoundFX) ask this class for the extra files and merge them in.
## See MODDING.md for the full guide.
##
## How it works (the standard Godot approach):
##   1. Packs found in the mod folders are mounted with ProjectSettings.load_resource_pack(path, false). `false` = a
##      pack never replaces a file the game already has, so a mod can add content but not silently swap game files.
##   2. Every mod lives in its own namespace, res://mods/<mod id>/, and describes itself with res://mods/<id>/mod.json.
##      The folders are scanned after mounting, so loose folders in the project (development) work the same as packs.
##   3. The databases merge the files each mod lists. An id that already exists is kept (and a warning logged) unless
##      the mod sets "overrides": true.
##
## Installed vs active: every enabled mod found is *installed*; the *active* set is the mods the databases currently
## merge. Offline play uses every installed mod. In a multiplayer game the host chooses the mods (set_active is called
## with exactly the host's list on every machine), and a client that lacks one downloads it from the host (ModSync) as a
## .zip into user://mods_cache, where it is checked by validate_zip before being mounted. Downloaded mods are active
## only while the host's game uses them.
##
## Mod folders: user://mods (the player's mods folder, created on first run) and a "mods" folder next to the game's
## executable. Disable a mod without deleting it by listing its id in user://mods/disabled.txt (one per line).
##
## Mods are data only: model assets must be glTF / FBX (no scenes), and no mod script is ever run.

const ROOT := "res://mods"
const USER_DIR := "user://mods"
const CACHE_DIR := "user://mods_cache"
const DISABLED_FILE := "user://mods/disabled.txt"
const MANIFEST := "mod.json"
const PACK_EXTENSIONS: Array[String] = ["pck", "zip"]
## Manifest keys that name data files, and what they hold (see MODDING.md).
const KINDS: Array[String] = ["factions", "units", "assets", "munitions", "sounds", "terrain", "field_pieces"]
const Terrain = preload("res://game/hex/terrain.gd")
const DataSchema = preload("res://game/data/data_schema.gd")
## 3D model formats a mod asset may use. Scenes (.tscn) are refused: they can carry scripts.
const MODEL_EXTENSIONS: Array[String] = ["gltf", "glb", "fbx"]
## The game's own version, compared with a mod's "min_game_version".
const GAME_VERSION_SETTING := "application/config/version"

## What a mod zip received from another player may contain (everything else is refused).
const ZIP_ALLOWED_EXTENSIONS: Array[String] = ["json", "md", "txt", "gltf", "glb", "fbx", "bin", "png", "jpg", "jpeg", "webp", "svg", "wav", "ogg", "mp3", "import", "ctex", "scn", "res", "md5", "oggvorbisstr", "mp3str", "sample", "tex", "stex"]
const MAX_MOD_MEGABYTES := 128
const MAX_MOD_BYTES := MAX_MOD_MEGABYTES * 1024 * 1024 # a shared mod zip
const MAX_UNPACKED_BYTES := 384 * 1024 * 1024
const MAX_ZIP_FILES := 4000

static var _loaded := false
static var _all: Array[Dictionary] = [] ## installed (enabled) mods in load order
static var _mods: Array[Dictionary] = [] ## active mods, in load order
static var _local_ids: PackedStringArray = [] ## ids installed by the player (not fetched for a game)
static var _packages: Dictionary = {} ## mod id -> {path, hash, size}: the .zip a mod came from (shareable)
static var _problems: PackedStringArray = []
static var _messages: PackedStringArray = []
static var _packs: PackedStringArray = []


## The active mods, in load order: [{id, name, version, author, description, root, priority, overrides, manifest}].
static func mods() -> Array[Dictionary]:
	_ensure_loaded()
	return _mods


## Every installed, enabled mod (active or not).
static func installed() -> Array[Dictionary]:
	_ensure_loaded()
	return _all


static func count() -> int:
	_ensure_loaded()
	return _mods.size()


static func has_mod(id: String) -> bool:
	_ensure_loaded()
	for mod in _mods:
		if mod["id"] == id:
			return true
	return false


## Notes and problems found while loading (also printed), for a log screen.
static func messages() -> PackedStringArray:
	_ensure_loaded()
	return _messages


## "id@version,id@version" of the active mods in load order.
static func signature() -> String:
	_ensure_loaded()
	var parts: PackedStringArray = []
	for mod in _mods:
		parts.append("%s@%s" % [mod["id"], mod["version"]])
	return ",".join(parts)


## Data files the active mods list for `kind` (one of KINDS): [{mod, path, overrides, root}] in load order. Missing files
## are skipped with a warning.
static func files(kind: String) -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	for mod in _mods:
		var manifest: Dictionary = mod["manifest"]
		var listed: Variant = manifest.get(kind, [])
		var names: Array = listed if listed is Array else [listed]
		for name_value in names:
			var path := _resolve(mod, str(name_value))
			if FileAccess.file_exists(path):
				out.append({"mod": mod["id"], "path": path, "overrides": mod["overrides"], "root": mod["root"]})
			else:
				_warn("mod '%s': %s file '%s' not found" % [mod["id"], kind, name_value])
	return out


## Extra unit files that add units to the faction `faction_key` (manifest "faction_units": {key: file or [files]}).
static func faction_unit_files(faction_key: String) -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	for mod in _mods:
		var table: Dictionary = (mod["manifest"] as Dictionary).get("faction_units", {})
		if not table.has(faction_key):
			continue
		var listed: Variant = table[faction_key]
		var names: Array = listed if listed is Array else [listed]
		for name_value in names:
			var path := _resolve(mod, str(name_value))
			if FileAccess.file_exists(path):
				out.append({"mod": mod["id"], "path": path, "overrides": mod["overrides"], "root": mod["root"]})
			else:
				_warn("mod '%s': unit file '%s' for faction '%s' not found" % [mod["id"], name_value, faction_key])
	return out


## Parses a JSON file into a Dictionary ({} with a warning when it is unreadable).
static func read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		_warn("%s is missing or is not a valid JSON object" % path)
		return {}
	return parsed


## A path written in a mod's data: relative to the mod's folder unless it already starts with res://. Paths that climb
## out of the mod's folder ("..") are refused (returns "").
static func mod_path(entry: Dictionary, value: String) -> String:
	if value == "":
		return ""
	if value.contains(".."):
		_warn("mod '%s': path '%s' may not contain '..'" % [entry["mod"], value])
		return ""
	var full := value if value.begins_with("res://") else "%s/%s" % [entry["root"], value]
	if not full.begins_with(str(entry["root"]) + "/"):
		_warn("mod '%s': path '%s' is outside the mod's folder" % [entry["mod"], value])
		return ""
	return full


## True when a model path is a format mods may use (see MODEL_EXTENSIONS).
static func is_model_path(path: String) -> bool:
	return MODEL_EXTENSIONS.has(path.get_extension().to_lower())


## Adds `incoming` entries to `target`. Keys starting with "_" (comments) are ignored; an id that already exists is
## kept unless `overrides` is true. Returns the number of entries added or replaced.
static func merge(target: Dictionary, incoming: Dictionary, mod_id: String, what: String, overrides: bool) -> int:
	var changed := 0
	for id: String in incoming:
		if id.begins_with("_"):
			continue
		if target.has(id) and not overrides:
			_warn("mod '%s': %s '%s' already exists; kept the existing one (set \"overrides\": true to replace it)" % [mod_id, what, id])
			continue
		target[id] = incoming[id]
		changed += 1
	return changed


static func _warn(text: String) -> void:
	_messages.append(text)
	push_warning("Mods: " + text)


# --- Active set (per game) ----------------------------------------------------------------------------------
## Makes the installed mods in `ids` active, plus everything they depend on, in dependency order, and reloads every
## database. Unknown ids are ignored; a mod whose dependencies can't be met is left out (see problems()).
static func set_active(ids: Array) -> void:
	_ensure_loaded()
	var resolved := resolve(ids)
	_problems = resolved["problems"]
	for text in _problems:
		_warn(text)
	var chosen: Array[Dictionary] = []
	chosen.assign(resolved["order"])
	if _same_mods(chosen, _mods):
		return
	_mods = chosen
	_reset_databases()
	print("Mods: active set is now [%s]" % signature())


## Why mods were left out of the active set the last time it was chosen (missing or too-old dependencies, cycles).
static func problems() -> PackedStringArray:
	_ensure_loaded()
	return _problems


## Resolves a mod selection against the installed mods: adds every dependency (transitively), drops mods whose
## dependencies are missing or the wrong version, and orders the rest so a mod always loads after the mods it depends on
## (and after any it lists in \"load_after\"); ties go by priority, then id.
## Returns {order: Array[Dictionary] (installed mod entries), problems: PackedStringArray}.
static func resolve(ids: Array) -> Dictionary:
	_ensure_loaded()
	var resolution_problems: PackedStringArray = []
	var by_id: Dictionary = {}
	for mod in _all:
		by_id[mod["id"]] = mod
	var chosen: Dictionary = {}
	var queue: Array[Dictionary] = []
	for id in ids:
		queue.append({"id": str(id), "from": "", "constraint": ""})
	while not queue.is_empty():
		var item: Dictionary = queue.pop_front()
		var id: String = item["id"]
		var from: String = item["from"]
		if not by_id.has(id):
			if from != "":
				resolution_problems.append("mod '%s' needs mod '%s', which is not installed" % [from, id])
			continue
		var mod: Dictionary = by_id[id]
		if from != "" and not _satisfies(str(mod["version"]), str(item["constraint"])):
			resolution_problems.append("mod '%s' needs '%s' %s, but version %s is installed" % [from, id, item["constraint"], mod["version"]])
			continue
		if chosen.has(id):
			continue
		chosen[id] = mod
		for dep: Dictionary in mod["dependencies"]:
			queue.append({"id": dep["id"], "from": id, "constraint": dep["constraint"]})
	# A mod stays only if every dependency of it stayed.
	var changed := true
	while changed:
		changed = false
		for id: String in chosen.keys():
			for dep: Dictionary in chosen[id]["dependencies"]:
				var dep_mod: Variant = by_id.get(dep["id"])
				if not chosen.has(dep["id"]) or dep_mod == null or not _satisfies(str(dep_mod["version"]), str(dep["constraint"])):
					chosen.erase(id)
					changed = true
					break
	# Dependency order (Kahn's algorithm, always taking the lowest priority / id first).
	var order: Array[Dictionary] = []
	var waiting: Dictionary = chosen.duplicate()
	while not waiting.is_empty():
		var ready: Array[Dictionary] = []
		for id: String in waiting:
			var mod: Dictionary = waiting[id]
			var blocked := false
			var before: Array = []
			for dep: Dictionary in mod["dependencies"]:
				before.append(dep["id"])
			before.append_array(mod["load_after"])
			for other in before:
				if waiting.has(other) and other != id:
					blocked = true
					break
			if not blocked:
				ready.append(mod)
		if ready.is_empty():
			resolution_problems.append("dependency cycle between: %s; left out" % ", ".join(waiting.keys()))
			break
		ready.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a["priority"]) < int(b["priority"]) or (int(a["priority"]) == int(b["priority"]) and str(a["id"]) < str(b["id"])))
		order.append(ready[0])
		waiting.erase(ready[0]["id"])
	return {"order": order, "problems": resolution_problems}


## `ids` plus all their dependencies, in load order (what a host puts in a game's mod list).
static func closure(ids: Array) -> Array:
	var out: Array = []
	for mod: Dictionary in resolve(ids)["order"]:
		out.append(mod["id"])
	return out


## Every mod `id` needs (transitively), without `id` itself.
static func requires(id: String) -> Array:
	var out := closure([id])
	out.erase(id)
	return out


## Problems with using the single mod `id` (missing dependencies and so on); empty when it can be used.
static func problems_for(id: String) -> PackedStringArray:
	var resolved := resolve([id])
	var out: PackedStringArray = resolved["problems"]
	if out.is_empty() and not closure([id]).has(id) and _is_installed(id):
		out.append("its dependencies can't be satisfied")
	return out


static func _is_installed(id: String) -> bool:
	for mod in _all:
		if mod["id"] == id:
			return true
	return false


## Does `version` meet `constraint` (\"\", \"*\", \">=1.2\", \">1\", \"<=2\", \"<2\", \"=1.0\" or a bare version meaning >=)?
static func _satisfies(version: String, constraint: String) -> bool:
	var text := constraint.strip_edges()
	if text == "" or text == "*":
		return true
	var op := ">="
	for candidate in [">=", "<=", ">", "<", "="]:
		if text.begins_with(candidate):
			op = candidate
			text = text.substr(candidate.length()).strip_edges()
			break
	var cmp := _compare_versions(version, text)
	match op:
		">=":
			return cmp >= 0
		"<=":
			return cmp <= 0
		">":
			return cmp > 0
		"<":
			return cmp < 0
	return cmp == 0


## \"dependencies\" as written in a manifest: {\"id\": \">=1.0\"} or [\"id\", \"id>=1.0\"] -> [{id, constraint}].
static func _parse_dependencies(raw: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw is Dictionary:
		for id in raw:
			if _is_id(str(id)):
				out.append({"id": str(id), "constraint": str(raw[id])})
	elif raw is Array:
		for item in raw:
			var text := str(item).strip_edges()
			var at := text.length()
			for i in text.length():
				if "<>=".contains(text[i]):
					at = i
					break
			var id := text.left(at).strip_edges()
			if _is_id(id):
				out.append({"id": id, "constraint": text.substr(at).strip_edges()})
	return out


## Back to the player's own mods (what offline play uses).
static func use_local() -> void:
	var ids: Array = []
	for id in _local_ids:
		ids.append(id)
	set_active(ids)


static func _same_mods(a: Array[Dictionary], b: Array[Dictionary]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i]["id"] != b[i]["id"] or a[i]["version"] != b[i]["version"] or a[i]["root"] != b[i]["root"]:
			return false
	return true


static func _reset_databases() -> void:
	DataSchema.reset() # the databases are about to reload and check their entries again
	Factions.reset()
	UnitDB.reset()
	AssetDB.reset()
	MunitionFX.reset()
	SoundFX.reset()
	Terrain.reset()
	FieldPieces.reset()
	Movement.reset() # its grade tables have a column per terrain type, mod tiles included


# --- Sharing (the manifest a host puts in the match rules) --------------------------------------------------------
## "id|version|sha256" for an installed mod. The hash is "" when the mod can't be sent to other players (it is a loose
## folder or a .pck, not a .zip).
static func share_entry(id: String) -> String:
	_ensure_loaded()
	for mod in _all:
		if mod["id"] == id:
			return "%s|%s|%s" % [id, mod["version"], package_hash(id)]
	return ""


## The sha256 (hex) of the .zip the mod came from, or "".
static func package_hash(id: String) -> String:
	_ensure_loaded()
	return str(_packages.get(id, {}).get("hash", ""))


static func is_shareable(id: String) -> bool:
	return package_hash(id) != ""


## {id, version, hash} from a share entry, or {} when it is not valid (it comes from another machine).
static func parse_entry(entry: String) -> Dictionary:
	var parts := entry.split("|")
	if parts.size() != 3 or not _is_id(parts[0]) or parts[1].length() > 32 or parts[1] == "":
		return {}
	if parts[2] != "" and (parts[2].length() != 64 or not parts[2].is_valid_hex_number(false)):
		return {}
	return {"id": parts[0], "version": parts[1], "hash": parts[2]}


## True for a share entry that is syntactically valid (used by the replicated match, which must not depend on local data).
static func is_valid_entry(entry: String) -> bool:
	return entry.length() <= 140 and not parse_entry(entry).is_empty()


## True when the installed mod matches `entry` ({id, version, hash}) exactly.
static func has_exact(entry: Dictionary) -> bool:
	_ensure_loaded()
	for mod in _all:
		if mod["id"] == entry["id"]:
			if mod["version"] != entry["version"]:
				return false
			var want := str(entry["hash"])
			return want == "" or package_hash(mod["id"]) == want
	return false


## Path of the .zip that can be served for `id` with the given hash, or "".
static func package_path(id: String, hash_value: String) -> String:
	_ensure_loaded()
	var record: Dictionary = _packages.get(id, {})
	return str(record.get("path", "")) if str(record.get("hash", "")) == hash_value and hash_value != "" else ""


static func _is_id(text: String) -> bool:
	if text == "" or text.length() > 48:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


## Checks a mod .zip received from another player. "" when it is safe to mount, otherwise why not. Only data may be
## inside: every file must live under mods/<id>/ (or the .godot/imported cache the editor writes for it), have an allowed
## extension, and binary resources may not reference scripts. Nothing from the archive is executed.
static func validate_zip(path: String, id: String) -> String:
	if not _is_id(id):
		return "bad mod id"
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return "not a valid zip file"
	var names := zip.get_files()
	if names.size() > MAX_ZIP_FILES:
		zip.close()
		return "too many files"
	var prefix := "mods/%s/" % id
	var total := 0
	var has_manifest := false
	for entry in names:
		if entry.ends_with("/"):
			continue
		if entry.contains("..") or entry.contains("\\") or entry.begins_with("/") or entry.contains(":"):
			zip.close()
			return "unsafe path '%s'" % entry
		if not (entry.begins_with(prefix) or entry.begins_with(".godot/imported/")):
			zip.close()
			return "'%s' is outside mods/%s/" % [entry, id]
		var ext := entry.get_extension().to_lower()
		if not ZIP_ALLOWED_EXTENSIONS.has(ext):
			zip.close()
			return "'%s' is not an allowed file type" % entry
		var bytes := zip.read_file(entry)
		total += bytes.size()
		if total > MAX_UNPACKED_BYTES:
			zip.close()
			return "too large when unpacked"
		if ext == "scn" or ext == "res":
			var problem := _binary_resource_problem(bytes)
			if problem != "":
				zip.close()
				return "'%s' %s" % [entry, problem]
		if entry == prefix + MANIFEST:
			var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
			if typeof(parsed) != TYPE_DICTIONARY or str(parsed.get("id", "")) != id:
				zip.close()
				return "mod.json is missing or its id is not '%s'" % id
			has_manifest = true
	zip.close()
	return "" if has_manifest else "it has no mod.json"


## Imported models are stored as binary scene resources; a hand-made one could carry a script. Refuse any that mention
## scripts, and compressed ones (which can't be inspected).
static func _binary_resource_problem(bytes: PackedByteArray) -> String:
	if bytes.size() < 4:
		return "is not a resource"
	if bytes.slice(0, 4).get_string_from_ascii() == "RSCC":
		return "is compressed and can't be checked"
	var text := bytes.get_string_from_ascii()
	if text.contains("Script") or text.contains("script") or text.contains("GDExtension"):
		return "refers to scripts"
	return ""


## Mounts a validated downloaded mod zip (downloaded packs may replace an older copy of the same mod, which is why
## they are validated first) and makes it installed. Returns "" or an error.
static func install_downloaded(path: String, id: String, hash_value: String) -> String:
	_ensure_loaded()
	var problem := validate_zip(path, id)
	if problem != "":
		return problem
	if not ProjectSettings.load_resource_pack(path, true):
		return "the game could not open the pack"
	_packs.append(path)
	_packages[id] = {"path": path, "hash": hash_value, "size": FileAccess.get_size(path)}
	_scan()
	return ""


# --- Loading ----------------------------------------------------------------------------------------------
static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	DirAccess.make_dir_recursive_absolute(USER_DIR) # so players can find the folder
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	for dir_path in _mod_dirs():
		for file_name in _pack_files(dir_path):
			var path := dir_path.path_join(file_name)
			if ProjectSettings.load_resource_pack(path, false):
				_packs.append(path)
				if file_name.get_extension().to_lower() == "zip":
					_register_zip(path)
			else:
				_warn("could not open mod pack %s" % path)
	_scan()
	var all_ids: Array = []
	for mod in _all:
		all_ids.append(mod["id"])
	var resolved := resolve(all_ids)
	_mods.assign(resolved["order"])
	_problems = resolved["problems"]
	for text in _problems:
		_warn(text)
	_local_ids = []
	for mod in _all:
		_local_ids.append(mod["id"])
		_messages.append("loaded mod '%s' %s" % [mod["id"], mod["version"]])
	if not _mods.is_empty() or not _packs.is_empty():
		print("Mods: %d mod(s) from %d pack(s): %s" % [_mods.size(), _packs.size(), signature()])


## Notes which mod ids a zip pack contains, so they can be offered to other players.
static func _register_zip(path: String) -> void:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return
	var found: PackedStringArray = []
	for entry in zip.get_files():
		var parts := entry.split("/")
		if parts.size() == 3 and parts[0] == "mods" and parts[2] == MANIFEST and _is_id(parts[1]):
			found.append(parts[1])
	zip.close()
	if found.is_empty():
		return
	var size := FileAccess.get_size(path)
	if size > MAX_MOD_BYTES:
		@warning_ignore("integer_division")
		_warn("%s is larger than %d MB, so it can't be sent to other players" % [path, MAX_MOD_MEGABYTES])
		return
	var hash_value := FileAccess.get_sha256(path)
	for id in found:
		if not _packages.has(id):
			_packages[id] = {"path": path, "hash": hash_value, "size": size}


## (Re)reads every res://mods/<id>/mod.json that is not disabled into _all, in load order.
static func _scan() -> void:
	var disabled := _disabled_ids()
	var found: Array[Dictionary] = []
	var root := DirAccess.open(ROOT)
	if root != null:
		for folder in root.get_directories():
			var mod := _read_manifest(folder)
			if mod.is_empty():
				continue
			if disabled.has(mod["id"]) and not _packages.has(mod["id"]):
				_messages.append("mod '%s' is disabled" % mod["id"])
				continue
			found.append(mod)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) < int(b["priority"]) or (int(a["priority"]) == int(b["priority"]) and str(a["id"]) < str(b["id"])))
	_all = found


static func _mod_dirs() -> Array[String]:
	var dirs: Array[String] = [USER_DIR]
	var beside_exe := OS.get_executable_path().get_base_dir().path_join("mods")
	if not OS.has_feature("editor") and DirAccess.dir_exists_absolute(beside_exe):
		dirs.append(beside_exe)
	return dirs


static func _pack_files(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if PACK_EXTENSIONS.has(file_name.get_extension().to_lower()):
			out.append(file_name)
	out.sort()
	return out


static func _disabled_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	if FileAccess.file_exists(DISABLED_FILE):
		for line in FileAccess.get_file_as_string(DISABLED_FILE).split("\n"):
			var id := line.strip_edges()
			if id != "" and not id.begins_with("#"):
				out.append(id)
	return out


## Reads and validates res://mods/<folder>/mod.json. Returns {} (with a warning) when it can't be used.
static func _read_manifest(folder: String) -> Dictionary:
	var root := "%s/%s" % [ROOT, folder]
	var path := "%s/%s" % [root, MANIFEST]
	if not FileAccess.file_exists(path):
		return {}
	var manifest := read_json(path)
	if manifest.is_empty():
		return {}
	DataSchema.check("mod", folder, manifest)
	var id := str(manifest.get("id", ""))
	if not _is_id(id) or id != folder:
		_warn("%s: \"id\" must be lower-case letters, digits and underscores, and equal the folder name '%s'" % [path, folder])
		return {}
	var needed := str(manifest.get("min_game_version", ""))
	if needed != "" and _compare_versions(str(ProjectSettings.get_setting(GAME_VERSION_SETTING, "0.0.0")), needed) < 0:
		_warn("mod '%s' needs game version %s or newer; skipped" % [id, needed])
		return {}
	return {
		"id": id,
		"name": str(manifest.get("name", id)),
		"version": str(manifest.get("version", "0.0.0")),
		"author": str(manifest.get("author", "")),
		"description": str(manifest.get("description", "")),
		"priority": int(manifest.get("priority", 0)),
		"overrides": bool(manifest.get("overrides", false)),
		"dependencies": _parse_dependencies(manifest.get("dependencies", {})),
		"load_after": _id_list(manifest.get("load_after", [])),
		"root": root,
		"manifest": manifest,
	}


static func _id_list(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for item in raw:
			if _is_id(str(item)):
				out.append(str(item))
	return out


## A manifest file name is relative to the mod's folder; a full res:// path is used as it is.
static func _resolve(mod: Dictionary, name_value: String) -> String:
	return name_value if name_value.begins_with("res://") else "%s/%s" % [mod["root"], name_value]


## -1 / 0 / 1 comparing dotted version numbers ("0.2.1" vs "0.10").
static func _compare_versions(a: String, b: String) -> int:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0
