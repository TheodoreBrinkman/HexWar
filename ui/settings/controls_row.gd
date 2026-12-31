class_name ControlsRow
extends HBoxContainer
## One row of the Controls tab: an action's name, its two keyboard / mouse slots, its gamepad slot and a Reset button.
## It only shows and reports clicks; ControlsPanel does the rebinding.

const GameInput = preload("res://game/input/game_input.gd")

signal slot_pressed(action: String, slot: int)
signal reset_pressed(action: String)

@onready var name_label: Label = %NameLabel
@onready var reset_button: Button = %ResetButton

var action := ""
var _slot_buttons: Array[Button] = []


func _ready() -> void:
	_slot_buttons = [%Slot0, %Slot1, %Slot2]
	for i in _slot_buttons.size():
		_slot_buttons[i].pressed.connect(func() -> void: slot_pressed.emit(action, i))
	_slot_buttons[0].tooltip_text = "Click, then press a key or mouse button. Esc cancels, Delete clears."
	_slot_buttons[1].tooltip_text = _slot_buttons[0].tooltip_text
	_slot_buttons[2].tooltip_text = "Click, then press a gamepad button, or push a stick or trigger. Esc cancels, Delete clears."
	reset_button.pressed.connect(func() -> void: reset_pressed.emit(action))


func setup(action_id: String) -> void:
	action = action_id
	name_label.text = GameInput.label_of(action_id)
	refresh()


## Shows the action's current bindings.
func refresh() -> void:
	var kb: Array[String] = []
	var pad: Array[String] = []
	for spec in GameInput.specs_of(action):
		(pad if GameInput.is_pad(spec) else kb).append(spec)
	_slot_buttons[0].text = GameInput.describe(kb[0]) if kb.size() > 0 else "-"
	_slot_buttons[1].text = GameInput.describe(kb[1]) if kb.size() > 1 else "-"
	_slot_buttons[2].text = GameInput.describe(pad[0]) if pad.size() > 0 else "-"
	reset_button.disabled = GameInput.is_default(action)


## Marks the slot that is waiting for a new input (-1 for none).
func set_listening(slot: int) -> void:
	for i in _slot_buttons.size():
		if i == slot:
			_slot_buttons[i].text = "press..."
	if slot < 0:
		refresh()
