extends Node
## Dev tool: lists lines of the project's scripts that match any pattern in res://tools/grep_patterns.txt (one per line).

func _ready() -> void:
	var patterns := PackedStringArray()
	for line in FileAccess.get_file_as_string("res://tools/grep_patterns.txt").split("\n", false):
		if line.strip_edges() != "":
			patterns.append(line.strip_edges())
	var out := PackedStringArray()
	for root in ["res://game", "res://ui", "res://autoload", "res://tools", "res://data"]:
		_scan(root, patterns, out)
	var f := FileAccess.open("res://tools/grep_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()


func _scan(dir_path: String, patterns: PackedStringArray, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_scan(dir_path.path_join(sub), patterns, out)
	for file_name in dir.get_files():
		if file_name == "grep_scan.gd" or file_name.begins_with("grep_"):
			continue
		var ext := file_name.get_extension()
		if ext != "gd" and ext != "cs" and ext != "json" and ext != "tscn":
			continue
		var path := dir_path.path_join(file_name)
		var n := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			for p in patterns:
				if line.contains(p):
					out.append("%s:%d: %s" % [path.trim_prefix("res://"), n, line.strip_edges().left(170)])
					break
