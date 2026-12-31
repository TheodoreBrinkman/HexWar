extends Node
## Code audit: walks game/, autoload/, ui/ and tools/ and reports size and smell counts per file. Result: res://tools/code_audit_result.txt

const ROOTS := ["res://game", "res://autoload", "res://ui", "res://tools", "res://data"]
const PATTERNS := {
	"print": "\\bprint\\(",
	"todo": "TODO|FIXME|HACK|XXX",
	"getnode": "get_node\\(|\\$[A-Za-z\"]",
	"process": "func _(physics_)?process\\(",
	"runtimeload": "[^e]load\\(\"",
	"children": "get_children\\(\\)|find_children\\(",
	"untyped": "^\\s*var \\w+ = ",
	"dyn": ":= .*\\.get\\(|\\bcall\\(|\\bhas_method\\(|\\bget_meta\\(",
	"await": "\\bawait\\b",
	"timer": "create_timer",
	"static": "^static var",
	"signal": "^signal ",
	"connect": "\\.connect\\(",
	"magic": "[^\\w.\"][0-9]+\\.[0-9]+[^\\w\"]",
}

var _out := PackedStringArray()


func _ready() -> void:
	var regexes := {}
	for key: String in PATTERNS:
		var re := RegEx.new()
		re.compile(PATTERNS[key])
		regexes[key] = re
	var rows: Array = []
	for root: String in ROOTS:
		_walk(root, rows, regexes)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["lines"] > b["lines"])
	var total_lines := 0
	for r: Dictionary in rows:
		total_lines += int(r["lines"])
	_out.append("FILES %d  LINES %d" % [rows.size(), total_lines])
	_out.append("path | lines | funcs | longest func (name:lines) | counts")
	for r: Dictionary in rows:
		if int(r["lines"]) < 150 and rows.find(r) > 60:
			continue
		_out.append("%s | %d | %d | %s | %s" % [r["path"], r["lines"], r["funcs"], r["longest"], r["counts"]])
	var f := FileAccess.open("res://tools/code_audit_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(_out))
	f.close()
	get_tree().quit()


func _walk(dir_path: String, rows: Array, regexes: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if sub.begins_with("."):
			continue
		_walk(dir_path.path_join(sub), rows, regexes)
	for file in dir.get_files():
		if file.ends_with(".gd") or file.ends_with(".cs") or file.ends_with(".tscn") or file.ends_with(".json") or file.ends_with(".tres"):
			rows.append(_audit(dir_path.path_join(file), regexes))


func _audit(path: String, regexes: Dictionary) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var lines := text.split("\n")
	var funcs := 0
	var longest := ""
	var longest_n := 0
	var current := ""
	var start := 0
	var is_gd := path.ends_with(".gd")
	if is_gd:
		for i in lines.size():
			var line: String = lines[i]
			if line.begins_with("func ") or line.begins_with("static func "):
				if current != "" and i - start > longest_n:
					longest_n = i - start
					longest = "%s:%d" % [current, longest_n]
				funcs += 1
				current = line.get_slice("(", 0).replace("static ", "").replace("func ", "")
				start = i
		if current != "" and lines.size() - start > longest_n:
			longest_n = lines.size() - start
			longest = "%s:%d" % [current, longest_n]
	var counts := []
	if is_gd:
		for key: String in regexes:
			var re: RegEx = regexes[key]
			var n := 0
			for line: String in lines:
				if line.strip_edges().begins_with("#"):
					continue
				if re.search(line) != null:
					n += 1
			if n > 0:
				counts.append("%s=%d" % [key, n])
	return {"path": path, "lines": lines.size(), "funcs": funcs, "longest": longest, "counts": " ".join(counts)}
