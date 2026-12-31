extends Node
## Diagnostic: prints the lines of the game's own text files (outside addons/, tools/, assets/, .godot) that match
## the regular expression on the first line of tools/grep_query.txt; if the second line is "count", prints match
## counts per file instead. Writes tools/grep_audit_result.txt.

const OUT := "res://tools/grep_audit_result.txt"
const TEXT_EXT := ["gd", "tscn", "tres", "cfg", "godot", "json", "gdshader", "dialogue", "txt"]

var lines := PackedStringArray()
var re := RegEx.new()
var counts_only := false
var counts := {}


func _ready() -> void:
	var query_lines := FileAccess.get_file_as_string("res://tools/grep_query.txt").split("\n")
	re.compile(query_lines[0].strip_edges())
	counts_only = query_lines.size() > 1 and query_lines[1].strip_edges() == "count"
	lines.append("query: " + query_lines[0])
	var tools_only := query_lines.size() > 2 and query_lines[2].strip_edges() == "tools" # third line "tools": search res://tools instead
	_scan("res://tools" if tools_only else "res://")
	if counts_only:
		var keys: Array = counts.keys()
		keys.sort_custom(func(a, b) -> bool: return counts[a] > counts[b])
		for k in keys:
			lines.append("%4d  %s" % [counts[k], k])
	lines.append("RESULT: PASS")
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	fa.store_string("\n".join(lines) + "\n")
	fa.close()
	get_tree().quit()


func _scan(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub in d.get_directories():
		var p := path.path_join(sub)
		if sub.begins_with(".") or p in ["res://addons", "res://tools", "res://assets"]:
			continue
		_scan(p)
	for file in d.get_files():
		if file.get_extension() not in TEXT_EXT or file == "export_presets.cfg":
			continue
		var p := path.path_join(file)
		var n := 0
		for line in FileAccess.get_file_as_string(p).split("\n"):
			n += 1
			if re.search(line) != null:
				if counts_only:
					counts[p.trim_prefix("res://")] = int(counts.get(p.trim_prefix("res://"), 0)) + 1
				else:
					lines.append("%s:%d: %s" % [p.trim_prefix("res://"), n, line.strip_edges().left(170)])
					if lines.size() > 400:
						return
