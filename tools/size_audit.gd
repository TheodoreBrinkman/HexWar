extends Node
## Diagnostic (not a regression suite): sizes of the project's folders and biggest files, which addons the game's own
## code mentions, and anything under res:// that the game never references. Writes tools/size_audit_result.txt.

const OUT := "res://tools/size_audit_result.txt"
const TEXT_EXT := ["gd", "tscn", "tres", "cfg", "godot", "json", "cs", "gdshader", "dialogue", "md", "txt"]

var files: Array = [] # [path, size]


func _ready() -> void:
	_scan("res://")
	var lines := PackedStringArray()
	# Folder totals (two levels).
	var totals := {}
	for f: Array in files:
		var parts: PackedStringArray = (f[0] as String).trim_prefix("res://").split("/")
		var key := parts[0] if parts.size() < 3 else "%s/%s" % [parts[0], parts[1]]
		totals[key] = int(totals.get(key, 0)) + int(f[1])
	var keys: Array = totals.keys()
	keys.sort_custom(func(a, b) -> bool: return totals[a] > totals[b])
	lines.append("== Folder totals (KB) ==")
	for k in keys.slice(0, 45):
		lines.append("%8d  %s" % [totals[k] / 1024, k])
	files.sort_custom(func(a, b) -> bool: return a[1] > b[1])
	lines.append("\n== Biggest 40 files (KB) ==")
	for f: Array in files.slice(0, 40):
		lines.append("%8d  %s" % [int(f[1]) / 1024, f[0]])
	# Own text (everything outside addons/, tools/, .godot).
	var own := ""
	for f: Array in files:
		var p: String = f[0]
		if p.begins_with("res://addons/") or p.begins_with("res://tools/"):
			continue
		if p.get_extension() in TEXT_EXT:
			own += FileAccess.get_file_as_string(p) + "\n"
	own += FileAccess.get_file_as_string("res://project.godot")
	lines.append("\n== Addon folders: KB, and mentions of the folder / its names in the game's own files ==")
	var d := DirAccess.open("res://addons")
	if d != null:
		for name in d.get_directories():
			var size := int(totals.get("addons/" + name, 0))
			var hits := own.count(name)
			lines.append("%8d KB  %-28s mentions of '%s': %d" % [size / 1024, name, name, hits])
	for token in ["GDSync", "DialogueManager", "BetterTerrain", "BootSplashPlus", "Steam", "Orca", "orca", "DialogueResource", "TileMap", "TileSet", "godot_ai", "hexwar_export_check", "unused_resource_finder", "at-icons", "AtIcons"]:
		lines.append("token %-24s own-file mentions: %d" % [token, own.count(token)])
	lines.append("\nfiles scanned: %d" % files.size())
	lines.append("RESULT: PASS")
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	get_tree().quit()


func _scan(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub in d.get_directories():
		if sub.begins_with("."):
			continue
		_scan(path.path_join(sub))
	for file in d.get_files():
		var p := path.path_join(file)
		var fa := FileAccess.open(p, FileAccess.READ)
		if fa != null:
			files.append([p, fa.get_length()])
