extends Control
## Opens the FieldEditor over a layout, changes it through its map and reads the result back.

func _ready() -> void:
	var out := PackedStringArray()
	var editor := FieldEditor.create()
	add_child(editor)
	var start := {"preset": "rolling", "seed": 9, "width": 540.0, "depth": 360.0, "cell": 2.0, "pieces": [{"id": "house", "x": 100.0, "z": 100.0, "yaw": 0.0}]}
	editor.open(start)
	await get_tree().process_frame
	out.append("%s opened with the pieces of the layout" % ("ok  " if editor.map.pieces.size() == 1 and editor.map.preset == "rolling" and editor.map.seed_number == 9 else "FAIL"))
	editor.map.add_piece("wood", Vector2(300.0, 200.0))
	var result: Array = []
	editor.finished.connect(func(layout: Dictionary, accepted: bool) -> void: result.assign([layout, accepted]))
	for button in editor.find_children("*", "Button", true, false):
		if (button as Button).text == "Use this table":
			(button as Button).pressed.emit()
	out.append("%s accept returns both pieces" % ("ok  " if result.size() == 2 and result[1] and (result[0]["pieces"] as Array).size() == 2 and result[0] == FieldLayout.sanitize(result[0]) else "FAIL"))
	result.clear()
	for button in editor.find_children("*", "Button", true, false):
		if (button as Button).text == "Cancel":
			(button as Button).pressed.emit()
	out.append("%s cancel returns the original" % ("ok  " if result.size() == 2 and not result[1] and result[0] == start else "FAIL"))
	var f := FileAccess.open("res://tools/field_editor_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()
