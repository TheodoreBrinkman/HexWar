extends Node

func _ready() -> void:
	var out := PackedStringArray()
	for uid in ["uid://cgo4kiocg4a4a", "uid://wor3ha2itwtg", "uid://c3rodes2l3gxb", "uid://dyg0mud6y4dv"]:
		var id := ResourceUID.text_to_id(uid)
		var path := ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else "<unknown>"
		out.append("%s -> %s exists=%s" % [uid, path, FileAccess.file_exists(path)])
	var f := FileAccess.open("res://tools/uid_test_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()
