class_name ControlsPanel
extends VBoxContainer
## The Controls tab of the Settings screen: every rebindable control (GameInput.GROUPS) as a ControlsRow. Click a slot, then
## press the new key, mouse button or gamepad input (Esc cancels, Delete clears the slot). An input can do only one thing, so
## giving a control an input another one had takes it from the other and says so. Changes apply at once; the Settings screen
## saves them (SettingsManager.save_settings()) like every other setting and refresh() shows them again after Revert.

const GameInput = preload("res://game/input/game_input.gd")
const ROW_SCENE: PackedScene = preload("res://ui/settings/controls_row.tscn")
const AXIS_THRESHOLD := 0.6 ## how far a stick or trigger must be pushed to count as a choice

@onready var rows_box: VBoxContainer = %Rows
@onready var status_label: Label = %StatusLabel
@onready var reset_all_button: Button = %ResetAllButton

var _rows := {} # action -> ControlsRow
var _listening_action := ""
var _listening_slot := -1


func _ready() -> void:
	for group: Array in GameInput.GROUPS:
		var title := Label.new()
		title.text = str(group[0]).to_upper()
		title.theme_type_variation = &"SubheadingLabel"
		rows_box.add_child(title)
		for action: String in group[1]:
			var row := ROW_SCENE.instantiate() as ControlsRow
			rows_box.add_child(row)
			row.setup(action)
			row.slot_pressed.connect(_on_slot_pressed)
			row.reset_pressed.connect(_on_reset)
			_rows[action] = row
	reset_all_button.pressed.connect(_on_reset_all)


## Shows the current bindings in every row (also stops waiting for an input).
func refresh() -> void:
	_stop_listening()
	for row: ControlsRow in _rows.values():
		row.refresh()


func is_listening() -> bool:
	return _listening_slot >= 0


## Starts waiting for the new input of a slot (a click on its button does this).
func start_listening(action: String, slot: int) -> void:
	_stop_listening()
	_listening_action = action
	_listening_slot = slot
	(_rows[action] as ControlsRow).set_listening(slot)
	status_label.text = "%s: press a %s now. Esc cancels, Delete clears the slot." % [
		GameInput.label_of(action), "gamepad button or stick" if slot == GameInput.PAD_SLOT else "key or mouse button"]


## What the player pressed while a slot waits: Esc cancels, Delete / Backspace clears, a usable input is chosen.
func _input(event: InputEvent) -> void:
	if _listening_slot < 0:
		return
	var for_pad := _listening_slot == GameInput.PAD_SLOT
	var spec := ""
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var code: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		if code == KEY_ESCAPE:
			_stop_listening()
			status_label.text = "Cancelled."
			get_viewport().set_input_as_handled()
			return
		if code == KEY_SHIFT or code == KEY_CTRL or code == KEY_ALT or code == KEY_META:
			return # a modifier on its own is not a choice
		if code != KEY_DELETE and code != KEY_BACKSPACE:
			if for_pad:
				get_viewport().set_input_as_handled()
				return
			spec = GameInput.spec_of(event)
	elif event is InputEventMouseButton:
		if not event.pressed or for_pad or event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			return # the left and right buttons stay for clicking and turning the camera
		spec = GameInput.spec_of(event)
	elif event is InputEventJoypadButton:
		if not event.pressed or not for_pad:
			return
		spec = GameInput.spec_of(event)
	elif event is InputEventJoypadMotion:
		if not for_pad or absf(event.axis_value) < AXIS_THRESHOLD:
			return
		spec = GameInput.spec_of(event)
	else:
		return
	get_viewport().set_input_as_handled()
	_choose(spec)


## Gives the waiting slot `spec` ("" clears it).
func _choose(spec: String) -> void:
	var action := _listening_action
	var slot := _listening_slot
	_stop_listening()
	var moved := GameInput.assign(action, slot, spec)
	_refresh_rows()
	if spec == "":
		status_label.text = "%s: slot cleared." % GameInput.label_of(action)
	elif moved.is_empty():
		status_label.text = "%s is now %s." % [GameInput.label_of(action), GameInput.describe(spec)]
	else:
		status_label.text = "%s is now %s. It was taken from: %s." % [GameInput.label_of(action), GameInput.describe(spec), ", ".join(moved)]
	SettingsManager.settings_changed.emit()


func _stop_listening() -> void:
	if _listening_slot < 0:
		return
	_listening_action = ""
	_listening_slot = -1
	_refresh_rows()


func _refresh_rows() -> void:
	for row: ControlsRow in _rows.values():
		row.set_listening(-1)


func _on_slot_pressed(action: String, slot: int) -> void:
	if _listening_slot == slot and _listening_action == action:
		_stop_listening()
		status_label.text = "Cancelled."
	else:
		start_listening(action, slot)


func _on_reset(action: String) -> void:
	_stop_listening()
	var moved := GameInput.reset_action(action)
	_refresh_rows()
	status_label.text = "%s is back to its default." % GameInput.label_of(action)
	if not moved.is_empty():
		status_label.text += " Its inputs were taken from: %s." % ", ".join(moved)
	SettingsManager.settings_changed.emit()


func _on_reset_all() -> void:
	_stop_listening()
	GameInput.reset_all()
	_refresh_rows()
	status_label.text = "Every control is back to its default."
	SettingsManager.settings_changed.emit()
