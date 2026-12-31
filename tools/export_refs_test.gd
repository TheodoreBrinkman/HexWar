extends Node

func _ready() -> void:
	var refs: Dictionary = ExportAssetRefs.collect()
	var out := PackedStringArray()
	out.append("files: %d, broken: %d" % [refs["files"].size(), refs["broken"].size()])
	var n := 0
	for path: String in refs["files"]:
		if n < 15:
			out.append("  %s  <- %s" % [path, refs["files"][path]])
		n += 1
	for path: String in refs["broken"]:
		out.append("BROKEN %s  <- %s" % [path, refs["broken"][path]])
	out.append("RESULT: %s" % ("PASS" if refs["broken"].is_empty() else "FAIL (%d broken)" % refs["broken"].size()))
	var f := FileAccess.open("res://tools/export_refs_test_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()
