extends Node

func _ready() -> void:
	var f := FileAccess.open("res://tools/ping_result.txt", FileAccess.WRITE)
	f.store_string("pong")
	f.close()
	get_tree().quit()
