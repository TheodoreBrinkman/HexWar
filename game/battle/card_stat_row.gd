class_name CardStatRow
extends Control
## One stat line on a UnitCard: the letter, the current value and the stat's pips. Set `stat` ("m", "f", "a" or "d")
## on the instance, then call show_unit().

@export_enum("m", "f", "a", "d") var stat := "m"

@onready var _letter: Label = %Letter
@onready var _value: Label = %Value
@onready var _pips: PipGrid = %Pips


func _ready() -> void:
	_letter.text = stat.to_upper()
	var bold := UnitCard.bold_font(self)
	_letter.add_theme_font_override("font", bold)
	_value.add_theme_font_override("font", bold)


func show_unit(unit: Node3D) -> void:
	_value.text = str(unit.get(stat))
	_pips.show_stat(int(unit.get(stat)), int(unit.get("max_" + stat)))
