extends Node
## Maintenance tool: applies exact-text replacements to a non-script text file (a .md doc), which script_patch can't edit.
## Reads tools/text_patch.txt: line 1 is the res:// path, then any number of blocks written as
##   <<<<   (a line)   old text (exact, may span lines)   ====   new text   >>>>
## Each old text must occur exactly once. Writes tools/text_patch_result.txt; the file is only changed when every block applies.

const PATCH := "res://tools/text_patch.txt"
const OUT := "res://tools/text_patch_result.txt"


func _ready() -> void:
	var lines := FileAccess.get_file_as_string(PATCH).split("\n")
	var path := lines[0].strip_edges()
	var text := FileAccess.get_file_as_string(path)
	var report := PackedStringArray()
	var ok := not text.is_empty()
	if not ok:
		report.append("cannot read " + path)
	var mode := 0 # 0 outside, 1 old, 2 new
	var old_lines := PackedStringArray()
	var new_lines := PackedStringArray()
	var applied := 0
	for i in range(1, lines.size()):
		var line: String = lines[i]
		if line == "<<<<":
			mode = 1
			old_lines = PackedStringArray()
			new_lines = PackedStringArray()
		elif line == "====" and mode == 1:
			mode = 2
		elif line == ">>>>" and mode == 2:
			mode = 0
			var old_text := "\n".join(old_lines)
			var new_text := "\n".join(new_lines)
			var count := text.count(old_text) if old_text != "" else 0
			if count != 1:
				report.append("block %d: old text found %d times: %s" % [applied + 1, count, old_text.left(60)])
				ok = false
			else:
				text = text.replace(old_text, new_text)
				applied += 1
		elif mode == 1:
			old_lines.append(line)
		elif mode == 2:
			new_lines.append(line)
	if ok:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	report.append("blocks applied: %d" % applied)
	report.append("RESULT: %s" % ("PASS" if ok else "FAIL"))
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	fa.store_string("\n".join(report) + "\n")
	fa.close()
	get_tree().quit()
