class_name PauseMenu
extends Control
## The pause menu shared by both battles (Esc): Resume / Save Game / Settings / Main Menu, with a "save first?" step
## before leaving and a page for naming a save. The controls are in pause_menu.tscn; BattleUI instances it.
## The battle supplies `save_check` and `save_action`; this emits `menu_requested` when the player leaves.

signal menu_requested

const MUTED := Color(0.5, 0.65, 0.72)
const WARN := Color(1.0, 0.55, 0.45)
const CAUTION := Color(1.0, 0.8, 0.4)
const GOOD := Color(0.55, 0.9, 0.6)
const SETTINGS_SCENE := "res://ui/settings/settings_menu.tscn"
const SettingsMenu = preload("res://ui/settings/settings_menu.gd")
const GameInput = preload("res://game/input/game_input.gd")

var save_check := Callable() ## returns why saving is impossible right now, "" when it is possible
var save_action := Callable() ## takes the save's name, saves, returns "" on success or the reason it failed

@onready var _main_page: VBoxContainer = %MainPage
@onready var _resume_button: Button = %ResumeButton
@onready var _save_button: Button = %SaveButton
@onready var _settings_button: Button = %SettingsButton
@onready var _menu_button: Button = %MainMenuButton
@onready var _status: Label = %StatusLabel
@onready var _confirm_page: VBoxContainer = %ConfirmPage
@onready var _confirm_text: Label = %ConfirmText
@onready var _confirm_save_button: Button = %ConfirmSaveButton
@onready var _confirm_exit_button: Button = %ConfirmExitButton
@onready var _confirm_cancel_button: Button = %ConfirmCancelButton
@onready var _confirm_status: Label = %ConfirmStatus
@onready var _save_page: VBoxContainer = %SavePage
@onready var _name_edit: LineEdit = %NameEdit
@onready var _save_go_button: Button = %SaveGoButton
@onready var _save_cancel_button: Button = %SaveCancelButton
@onready var _save_status: Label = %SaveStatus
@onready var _save_list: VBoxContainer = %SaveList
@onready var _settings_holder: Control = %SettingsHolder

var _settings: SettingsMenu
var _save_then_exit := false
var _overwrite_armed := "" # the name the player has been warned about replacing


func _ready() -> void:
	_name_edit.max_length = SaveGame.MAX_NAME
	_name_edit.text_changed.connect(func(_text: String) -> void: _clear_save_warning())
	_name_edit.text_submitted.connect(func(_text: String) -> void: _on_save_go())
	_resume_button.pressed.connect(close)
	_save_button.pressed.connect(func() -> void: _open_save_page(false))
	_settings_button.pressed.connect(_open_settings)
	_menu_button.pressed.connect(_show_exit_confirm)
	_confirm_save_button.pressed.connect(func() -> void: _open_save_page(true))
	_confirm_exit_button.pressed.connect(func() -> void: menu_requested.emit())
	_confirm_cancel_button.pressed.connect(_show_main)
	_save_go_button.pressed.connect(_on_save_go)
	_save_cancel_button.pressed.connect(_show_main)


func is_open() -> bool:
	return visible


func open() -> void:
	if visible:
		return
	_show_main()
	visible = true


## Opens straight onto the "save before leaving?" step (the HUD's Main Menu button).
func open_exit_confirm() -> void:
	open()
	_show_exit_confirm()


func close() -> void:
	visible = false


## Esc backs out one step (Settings handles its own Esc); every other key is swallowed so the battle ignores it.
func _input(event: InputEvent) -> void:
	if not visible or _settings_holder.visible:
		return
	if event is InputEventKey and event.pressed:
		if (event.keycode == KEY_ESCAPE or event.is_action(GameInput.CANCEL)) and not event.echo:
			if _confirm_page.visible or _save_page.visible:
				_show_main()
			else:
				close()
		elif _save_page.visible:
			return # the name box needs the keys (the GUI marks them handled; the camera ignores them while paused)
		get_viewport().set_input_as_handled()


func _blocker() -> String:
	return str(save_check.call()) if save_check.is_valid() else "Saving isn't available here."


func _say(label: Label, text: String, color: Color) -> void:
	label.text = text
	label.add_theme_color_override("font_color", color)


func _show_main() -> void:
	_confirm_page.visible = false
	_save_page.visible = false
	_main_page.visible = true
	var blocker := _blocker()
	_save_button.disabled = blocker != ""
	_say(_status, blocker, MUTED)


## "Main Menu": asks whether to save first (a multiplayer game can't be saved, so it just asks to leave).
func _show_exit_confirm() -> void:
	_main_page.visible = false
	_save_page.visible = false
	_confirm_page.visible = true
	var online := Net.is_online()
	var blocker := _blocker()
	_confirm_save_button.visible = not online
	_confirm_save_button.disabled = blocker != ""
	_confirm_status.text = blocker if (blocker != "" and not online) else ""
	_confirm_text.text = "Leave the multiplayer game?" if online else "Do you want to save before returning to the main menu?"


# --- Saving ------------------------------------------------------------------------------------
## The "name your save" page. `then_exit`: leave for the main menu once it has been saved.
func _open_save_page(then_exit: bool) -> void:
	_save_then_exit = then_exit
	_overwrite_armed = ""
	_main_page.visible = false
	_confirm_page.visible = false
	_save_page.visible = true
	_name_edit.text = SaveGame.default_name()
	_save_status.text = ""
	_save_go_button.text = "Save and exit" if then_exit else "Save"
	_rebuild_save_list()
	_name_edit.grab_focus()
	_name_edit.select_all()


func _clear_save_warning() -> void:
	_overwrite_armed = ""
	_save_status.text = ""


## The existing saves, newest first; clicking one copies its name into the box (to replace it).
func _rebuild_save_list() -> void:
	for child in _save_list.get_children():
		_save_list.remove_child(child)
		child.queue_free()
	var saves := SaveGame.list()
	if saves.is_empty():
		var none := Label.new()
		none.text = "No saves yet."
		none.theme_type_variation = &"MutedLabel"
		_save_list.add_child(none)
		return
	for entry: Dictionary in saves:
		var button := Button.new()
		button.text = "%s   (%s)" % [entry["name"], entry["summary"]]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.tooltip_text = "Replace this save"
		var save_name: String = entry["name"]
		button.pressed.connect(func() -> void:
			_name_edit.text = save_name
			_clear_save_warning())
		_save_list.add_child(button)


## Save pressed (or Enter in the name box). A name that is already taken asks for a second press.
func _on_save_go() -> void:
	var save_name := SaveGame.clean_name(_name_edit.text)
	if save_name == "":
		_say(_save_status, "Type a name for the save.", WARN)
		return
	if SaveGame.find_id(save_name) != "" and _overwrite_armed != save_name.to_lower():
		_overwrite_armed = save_name.to_lower()
		_say(_save_status, "'%s' already exists. Press Save again to replace it." % save_name, CAUTION)
		return
	var failure := str(save_action.call(save_name)) if save_action.is_valid() else "Saving isn't available here."
	if failure != "":
		_say(_save_status, failure, WARN)
		return
	if _save_then_exit:
		menu_requested.emit()
		return
	_show_main()
	_say(_status, "Saved '%s'." % save_name, GOOD)


# --- Settings ----------------------------------------------------------------------------------
## Opens the real settings screen full-screen over everything (embedded: Back closes it instead of leaving).
func _open_settings() -> void:
	_close_settings()
	_settings = (load(SETTINGS_SCENE) as PackedScene).instantiate() as SettingsMenu
	_settings.embedded = true
	_settings.closed.connect(_close_settings)
	_settings_holder.add_child(_settings)
	_settings_holder.visible = true


func _close_settings() -> void:
	_settings_holder.visible = false
	if _settings != null:
		_settings.queue_free()
		_settings = null
