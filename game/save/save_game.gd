class_name SaveGame
extends RefCounted
## Saved games: any number of named saves, one JSON file each in user://saves/. The battles (battle.gd for hex
## tables, game/field/field_battle.gd for height-map tables) build the data and bring it back; this class only
## stores and finds it. Loading is two steps: the main menu puts the data in `pending` and opens the right
## battle scene (by the save's "kind": "hex" or "field"), which picks it up.

const DIR := "user://saves"
const LEGACY_PATH := "user://savegame.json" # the old single slot; imported once as "Old save"
const BattleSave = preload("res://game/save/battle_save.gd")
const VERSION := BattleSave.VERSION # the format written by write(); older versions are upgraded by BattleSave.migrate()
const MAX_NAME := 40

## Set by the Load screen; the battle takes it (and clears it) when it starts.
static var pending: Dictionary = {}
## The name used for the last save or load this session; offered again as the default.
static var last_name := ""


## Trims and cleans a name typed by the player (no control characters, at most MAX_NAME characters).
static func clean_name(raw: String) -> String:
	var out := ""
	for i in raw.length():
		var code := raw.unicode_at(i)
		if code >= 32 and code != 127:
			out += raw[i]
	return out.strip_edges().substr(0, MAX_NAME).strip_edges()


## A file-name-safe id for a save name.
static func slug(save_name: String) -> String:
	var out := ""
	for i in save_name.length():
		var ch := save_name[i].to_lower()
		var code := ch.unicode_at(0)
		if (code >= 97 and code <= 122) or (code >= 48 and code <= 57):
			out += ch
		elif not out.ends_with("_"):
			out += "_"
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out if out != "" else "save"


static func _path(id: String) -> String:
	return "%s/%s.json" % [DIR, id]


static func _parse(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {}
	var data: Dictionary = BattleSave.migrate(parsed) # older formats are upgraded; unknown or newer ones come back empty
	if data.is_empty() or not data.has("units") or not data.has("setup"):
		return {}
	return data


## Brings the old single-slot save over into the folder (once).
static func _migrate_legacy() -> void:
	if not FileAccess.file_exists(LEGACY_PATH):
		return
	var data := _parse(LEGACY_PATH)
	if not data.is_empty() and not FileAccess.file_exists(_path("old_save")):
		DirAccess.make_dir_recursive_absolute(DIR)
		data["name"] = "Old save"
		var file := FileAccess.open(_path("old_save"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(data, "\t"))
			file.close()
			DirAccess.remove_absolute(LEGACY_PATH)
	elif data.is_empty() == false:
		DirAccess.remove_absolute(LEGACY_PATH)


## Every usable save, newest first: [{id, name, kind, turn, saved_at, summary}].
static func list() -> Array:
	_migrate_legacy()
	var out: Array = []
	var dir := DirAccess.open(DIR)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		var id := file_name.trim_suffix(".json")
		var data := _parse(_path(id))
		if data.is_empty():
			continue
		var when := str(data.get("saved_at", "")).replace("T", " ")
		var kind := str(data.get("kind", "hex"))
		var turn := int(data.get("turn_number", 1))
		out.append({
			"id": id, "name": str(data.get("name", id)), "kind": kind, "turn": turn, "saved_at": when,
			"summary": "%s table, turn %d - %s" % ["Height-map" if kind == "field" else "Hex", turn, when],
		})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return str(x["saved_at"]) > str(y["saved_at"]))
	return out


static func any_saves() -> bool:
	return not list().is_empty()


## The id of the save called `save_name` (same name, ignoring case), or "" when there is none.
static func find_id(save_name: String) -> String:
	var wanted := clean_name(save_name).to_lower()
	for entry: Dictionary in list():
		if str(entry["name"]).to_lower() == wanted:
			return str(entry["id"])
	return ""


## A name nobody has used yet, e.g. "Save 3".
static func default_name() -> String:
	if last_name != "":
		return last_name
	var n := list().size() + 1
	while find_id("Save %d" % n) != "":
		n += 1
	return "Save %d" % n


## Writes `data` as the save called `save_name` (replacing one of that name). Returns "" on success, else why not.
static func write(save_name: String, data: Dictionary) -> String:
	var clean := clean_name(save_name)
	if clean == "":
		return "Type a name for the save."
	DirAccess.make_dir_recursive_absolute(DIR)
	var id := find_id(clean)
	if id == "":
		id = slug(clean)
		var base := id
		var n := 2
		while FileAccess.file_exists(_path(id)): # another name that cleans to the same file name
			id = "%s_%d" % [base, n]
			n += 1
	var out := data.duplicate()
	out["version"] = VERSION
	out["name"] = clean
	out["saved_at"] = Time.get_datetime_string_from_system(false, true)
	var file := FileAccess.open(_path(id), FileAccess.WRITE)
	if file == null:
		return "The save file could not be written."
	file.store_string(JSON.stringify(out, "\t"))
	file.close()
	last_name = clean
	return ""


## The saved data for `id`, or an empty Dictionary when it can't be used.
static func read(id: String) -> Dictionary:
	return _parse(_path(id))


static func delete(id: String) -> bool:
	return DirAccess.remove_absolute(_path(id)) == OK


## Which scene plays a save: height-map saves go to the field battle, the rest to the hex battle.
static func scene_for(data: Dictionary) -> String:
	return MapKind.battle_scene(MapKind.of_save(str(data.get("kind", "hex"))))
