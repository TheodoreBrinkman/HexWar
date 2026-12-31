class_name HexMapFactory
extends RefCounted
## Creates the hex map. There is one implementation (hex_map.gd); the C# port was retired, so this
## is just the single place that decides which map class the hex battle builds.

const GDSCRIPT_MAP := preload("res://game/hex/hex_map.gd")


static func create() -> Node3D:
	return GDSCRIPT_MAP.new()
