extends Node
## Maintenance tool: regular-expression replace across the project's .gd files (outside addons/ and .godot).
## Reads tools/code_replace.txt: line 1 the pattern, line 2 the replacement ($1 etc. are groups), line 3 "apply" to
## write the changes (anything else only reports). Writes tools/code_replace_result.txt with the per-file counts.

const RULES := "res://tools/code_replace.txt"
const OUT := "res://tools/code_replace_result.txt"
const SKIP_FILES := ["code_replace.gd", "grep_audit.gd", "text_patch.gd"]

var _re := RegEx.new()
var _replacement := ""
var _apply := false
var _report := PackedStringArray()
var _total := 0


func _ready() -> void:
	var lines := FileAccess.get_file_as_string(RULES).split("\n")
	_re.compile(lines[0].strip_edges())
	_replacement = lines[1].strip_edges()
	_apply = lines.size() > 2 and lines[2].strip_edges() == "apply"
	_report.append("pattern: %s => %s (%s)" % [lines[0].strip_edges(), _replacement, "apply" if _apply else "dry run"])
	_scan("res://")
	_report.append("matches: %d" % _total)
	_report.append("RESULT: PASS")
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	fa.store_string("\n".join(_report) + "\n")
	fa.close()
	get_tree().quit()


func _scan(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if sub.begins_with(".") or path.path_join(sub) == "res://addons":
			continue
		_scan(path.path_join(sub))
	for file in dir.get_files():
		if file.get_extension() != "gd" or file in SKIP_FILES:
			continue
		var p := path.path_join(file)
		var text := FileAccess.get_file_as_string(p)
		var n := _re.search_all(text).size()
		if n == 0:
			continue
		_total += n
		_report.append("%4d  %s" % [n, p.trim_prefix("res://")])
		if _apply:
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_string(_re.sub(text, _replacement, true))
			f.close()
