class_name SaveEntryRow
extends HBoxContainer
## One line of the Load Game window: the save's name and summary on a Load button, and a Delete button
## that asks for a second click.

signal load_pressed
signal delete_pressed

@onready var _load_button: Button = %LoadButton
@onready var _delete_button: Button = %DeleteButton


func _ready() -> void:
	_load_button.pressed.connect(func() -> void: load_pressed.emit())
	_delete_button.pressed.connect(func() -> void: delete_pressed.emit())


## `entry` is one item of SaveGame.list(); `confirming`: the Delete button is waiting for its second click.
func setup(entry: Dictionary, confirming: bool) -> void:
	_load_button.text = "%s\n%s" % [entry["name"], entry["summary"]]
	_delete_button.text = "Really delete?" if confirming else "Delete"
