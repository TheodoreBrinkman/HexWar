extends Node
## Diagnostic: which files under res://assets are reachable from the game. Roots are every scene / resource / script outside
## addons/, tools/ and assets/ plus project.godot; dependencies come from ResourceLoader.get_dependencies, and any
## quoted "res://..." string or assets-relative folder in scripts is treated as a root too. Writes tools/asset_use_result.txt.

const OUT := "res://tools/asset_use_result.txt"

var all_files: Array = [] # [path, size]
var used := {} # path -> true
var queue: Array = []
var dir_refs := {} # string literals that name a folder or a pattern under assets/


func _ready() -> void:
	_scan("res://")
	var re := RegEx.new()
	re.compile("[\"'](res://[^\"']+)[\"']")
	var loose := RegEx.new()
	loose.compile("[\"']([^\"']*(?:steelfront|assets/)[^\"']*)[\"']")
	for f: Array in all_files:
		var p: String = f[0]
		if p.begins_with("res://addons/") or p.begins_with("res://tools/") or p.begins_with("res://assets/"):
			continue
		var ext := p.get_extension()
		if ext in ["tscn", "tres", "gd", "godot", "json", "cfg"]:
			_mark(p)
			var text := FileAccess.get_file_as_string(p)
			for m in re.search_all(text):
				_mark(m.get_string(1))
			for m in loose.search_all(text):
				var s := m.get_string(1)
				if not s.begins_with("res://") or not FileAccess.file_exists(s):
					dir_refs["%s  <- %s" % [s, p.get_file()]] = true
	while not queue.is_empty():
		var p: String = queue.pop_back()
		if p.get_extension() in ["tscn", "tres", "scn", "res", "gltf", "glb", "material"] or ResourceLoader.exists(p):
			for dep in ResourceLoader.get_dependencies(p):
				# Entries look like "uid://...::Type::res://path" or plain paths.
				var parts := dep.split("::")
				_mark(parts[parts.size() - 1])
		# Imported files list their source through the .import file.
	var lines := PackedStringArray()
	var used_kb := 0
	var unused_kb := 0
	var by_dir_used := {}
	var by_dir_unused := {}
	for f: Array in all_files:
		var p: String = f[0]
		if not p.begins_with("res://assets/") or p.ends_with(".import") or p.ends_with(".uid"):
			continue
		var parts := p.trim_prefix("res://assets/").split("/")
		var key := "/".join(parts.slice(0, mini(3, parts.size() - 1)))
		if used.has(p):
			used_kb += int(f[1]) / 1024
			by_dir_used[key] = int(by_dir_used.get(key, 0)) + int(f[1]) / 1024
		else:
			unused_kb += int(f[1]) / 1024
			by_dir_unused[key] = int(by_dir_unused.get(key, 0)) + int(f[1]) / 1024
	lines.append("assets used: %d KB, not reached: %d KB" % [used_kb, unused_kb])
	lines.append("\n== used by folder (KB) ==")
	for k in by_dir_used:
		lines.append("%8d  %s" % [by_dir_used[k], k])
	lines.append("\n== NOT reached by folder (KB) ==")
	for k in by_dir_unused:
		lines.append("%8d  %s" % [by_dir_unused[k], k])
	lines.append("\n== Used asset files ==")
	var names: Array = []
	for p: String in used:
		if p.begins_with("res://assets/"):
			names.append(p)
	names.sort()
	lines.append_array(PackedStringArray(names))
	lines.append("\n== Quoted strings mentioning assets that are not plain existing res:// paths ==")
	var refs: Array = dir_refs.keys()
	refs.sort()
	lines.append_array(PackedStringArray(refs))
	lines.append("RESULT: PASS")
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	fa.store_string("\n".join(lines) + "\n")
	fa.close()
	get_tree().quit()


func _mark(path: String) -> void:
	if not path.begins_with("res://") or used.has(path):
		return
	if not FileAccess.file_exists(path):
		return
	used[path] = true
	queue.append(path)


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
			all_files.append([p, fa.get_length()])
