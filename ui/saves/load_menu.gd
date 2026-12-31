class_name LoadMenu
extends Control
## The Load Game window: lists every named save (newest first) with Load and Delete buttons.
## The window is in load_menu.tscn (make one with LoadMenu.create()); the rows are save_entry_row.tscn instances.
## The main menu adds it on top of itself and frees it when `closed` fires.

signal closed
signal chosen(id: String)

const SCENE_PATH := "res://ui/saves/load_menu.tscn" # loaded lazily: the scene uses this script
const ROW_SCENE: PackedScene = preload("res://ui/saves/save_entry_row.tscn")

@onready var _rows: VBoxContainer = %Rows
@onready var _status: Label = %StatusLabel
@onready var _back_button: Button = %BackButton

var _pending_delete := "" # id waiting for a second click


static func create() -> LoadMenu:
	return (load(SCENE_PATH) as PackedScene).instantiate() as LoadMenu


func _ready() -> void:
	_back_button.pressed.connect(func() -> void: closed.emit())
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		closed.emit()


func _refresh() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var saves := SaveGame.list()
	if saves.is_empty():
		var none := Label.new()
		none.text = "There are no saved games."
		none.theme_type_variation = &"MutedLabel"
		_rows.add_child(none)
		return
	for entry: Dictionary in saves:
		var id: String = entry["id"]
		var row := ROW_SCENE.instantiate() as SaveEntryRow
		_rows.add_child(row)
		row.setup(entry, _pending_delete == id)
		row.load_pressed.connect(func() -> void: chosen.emit(id))
		row.delete_pressed.connect(func() -> void: _on_delete(id, str(entry["name"])))


func _on_delete(id: String, save_name: String) -> void:
	if _pending_delete != id:
		_pending_delete = id
		_status.text = "Click Delete again to remove '%s'." % save_name
	else:
		_pending_delete = ""
		_status.text = "Deleted '%s'." % save_name if SaveGame.delete(id) else "Could not delete '%s'." % save_name
	_refresh()
