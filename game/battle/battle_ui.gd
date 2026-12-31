extends CanvasLayer
## Heads-up display for a skirmish, laid out like a BattleTech command bar: a banner across the top (turn, the unit
## roster as a row of chips, the hint), terrain / target panel top right, combat log on the left, and the selected
## unit's card with its action buttons centred along the bottom. Also prompts, result window, audio window and the pause menu. All the fixed controls are in battle_ui.tscn (make one
## with BattleUI.create()); this script fills them in and talks to the battle controller through signals.
## The buttons that depend on the unit (roster entries, actions, prompt options) are created here.

signal action_requested(action: String)
signal unit_clicked(unit: Node3D)
signal menu_requested
signal rematch_requested
signal prompt_answered(id: String)
signal prompt_chosen(id: String) ## a button was clicked in a network game (the battle routes it through the host)

const SCENE_PATH := "res://game/battle/battle_ui.tscn" # loaded lazily: the scene uses this script
const MUTED := Color(0.5, 0.65, 0.72)

# Hotkeys for the action buttons (never W/A/S/D/Q/E/Tab/Esc/Space/Enter, which the
# camera and cancel already use). Numbers follow the grid reading order, letters
# are mnemonics: G guard, H hover, K nock (strike), B break off.
const GameInput = preload("res://game/input/game_input.gd") # the hotkeys are InputMap actions ("battle_<id>")
const ACTION_CELL_W := 118.0 # fixed button width so the panel never reflows between units

## Messages (issue U3). log_message() adds a line to the battle log; notify() adds the line and a short toast; warn() shows why
## something was refused on a warning line under the turn hint, kept until the player's next click or key press.
const KIND_COLORS := {
	"info": Color(0.82, 0.57, 0.15), "good": Color(0.45, 0.8, 0.4), "warn": Color(0.95, 0.75, 0.25), "danger": Color(0.9, 0.35, 0.3),
}
const MAX_TOASTS := 4
const TOAST_SECONDS := 4.0
static var _log_collapsed := false ## the log's Hide / Show state is kept between battles

var save_check := Callable(): ## set by the battle: returns why saving is impossible right now, "" when it is possible
	set(value):
		save_check = value
		if _pause != null:
			_pause.save_check = value
var save_action := Callable(): ## set by the battle: takes the save's name, saves, returns "" on success or the reason it failed
	set(value):
		save_action = value
		if _pause != null:
			_pause.save_action = value

@onready var _roster_title: Label = %RosterTitle
@onready var _roster_scroll: ScrollContainer = %RosterScroll
@onready var _roster_box: HBoxContainer = %RosterBox
@onready var _turn_label: Label = %TurnLabel
@onready var _hint_label: Label = %HintLabel
@onready var _tile_label: Label = %TileLabel
@onready var _target_card: UnitCard = %TargetCard
@onready var _audio_button: Button = %AudioButton
@onready var _menu_button: Button = %MenuButton
@onready var _unit_panel: PanelContainer = %UnitPanel
@onready var _card: UnitCard = %Card
@onready var _unit_label: Label = %UnitLabel
@onready var _action_row: GridContainer = %ActionRow
@onready var _log: RichTextLabel = %Log
@onready var _log_toggle: Button = %LogToggle
@onready var _warn_label: Label = %WarnLabel
@onready var _toasts: VBoxContainer = %Toasts
@onready var _prompt_panel: PanelContainer = %PromptPanel
@onready var _prompt_text: RichTextLabel = %PromptText
@onready var _prompt_buttons: HBoxContainer = %PromptButtons
@onready var _result_panel: Control = %ResultOverlay
@onready var _result_label: Label = %ResultLabel
@onready var _rematch_button: Button = %RematchButton
@onready var _result_menu_button: Button = %ResultMenuButton
@onready var _audio_overlay: Control = %AudioOverlay
@onready var _close_audio_button: Button = %CloseButton
@onready var _pause: PauseMenu = %PauseMenu
@onready var _card_popup: UnitCardPopup = %CardPopup

var _active_team := 0
var _action_buttons := {} # id -> Button, rebuilt by show_unit()
var _locked := false
var _asking := false
var _prompt_team := -1


static func create() -> CanvasLayer:
	return (load(SCENE_PATH) as PackedScene).instantiate() as CanvasLayer


func _ready() -> void:
	_audio_button.pressed.connect(show_audio_options)
	_menu_button.pressed.connect(show_exit_confirm) # leaving asks about saving first
	_close_audio_button.pressed.connect(hide_audio_options)
	_rematch_button.pressed.connect(func() -> void: rematch_requested.emit())
	_result_menu_button.pressed.connect(func() -> void: menu_requested.emit())
	_pause.save_check = save_check
	_pause.save_action = save_action
	_pause.menu_requested.connect(menu_requested.emit)
	# Buttons the battle should keep for the keyboard (Space / arrows):
	for button: Button in [_audio_button, _menu_button, _log_toggle]:
		button.focus_mode = Control.FOCUS_NONE
	_warn_label.add_theme_color_override("font_color", KIND_COLORS["warn"])
	_log_toggle.pressed.connect(func() -> void: set_log_collapsed(not _log_collapsed))
	set_log_collapsed(_log_collapsed)


## Floating stat card for `unit` beside `anchor` (screen position); used for targets and list hovering.
func show_unit_card(unit: Node3D, anchor: Vector2, prefer_left := false) -> void:
	if _card_popup != null and not is_audio_open():
		_card_popup.show_near(unit, anchor, prefer_left)


## The target's card in the top-right tile panel, under the terrain text.
func show_target_card(unit: Node3D) -> void:
	_target_card.show_unit(unit)
	_target_card.visible = true


func hide_target_card() -> void:
	if _target_card != null:
		_target_card.visible = false


func hide_unit_card() -> void:
	if _card_popup != null:
		_card_popup.hide_card()


## While the audio window is open it swallows all keys (Esc closes it) so the battle
## underneath ignores them; otherwise an action button's hotkey acts like a click on it.
func _input(event: InputEvent) -> void:
	if is_pause_open():
		return # the pause menu handles its own keys
	if _audio_overlay != null and _audio_overlay.visible:
		if event is InputEventKey and event.pressed:
			if event.keycode == KEY_ESCAPE:
				hide_audio_options()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(GameInput.TOGGLE_LOG, false, true):
		set_log_collapsed(not _log_collapsed)
		get_viewport().set_input_as_handled()
		return
	# A warning stays until the player's next click or Esc / Enter (the battle sees the same event after this and may warn again).
	if _warn_label.visible and _is_next_action(event):
		clear_warning()
	if (event is InputEventKey or event is InputEventJoypadButton) and event.is_pressed() and not event.is_echo() and not _locked and not _asking:
		var id := GameInput.battle_action_of(event)
		if id != "" and _action_buttons.has(id):
			var button: Button = _action_buttons[id]
			if button != null and not button.disabled:
				action_requested.emit(id)
				get_viewport().set_input_as_handled()


## A left or right click, or the confirm / cancel command: what counts as "the player's next action" for a warning.
func _is_next_action(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and (event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT)
	return event.is_action_pressed(GameInput.CANCEL) or event.is_action_pressed(GameInput.CONFIRM)


func is_pause_open() -> bool:
	return _pause != null and _pause.is_open()


func show_pause_menu() -> void:
	if is_pause_open() or is_audio_open():
		return
	hide_unit_card()
	hide_target_card()
	_pause.open()


## Opens the pause menu on its "save before leaving?" step (the Main Menu button in the HUD).
func show_exit_confirm() -> void:
	if is_pause_open() or is_audio_open():
		return
	hide_unit_card()
	hide_target_card()
	_pause.open_exit_confirm()


func hide_pause_menu() -> void:
	_pause.close()


func show_audio_options() -> void:
	hide_unit_card()
	hide_target_card()
	_audio_overlay.visible = true


func hide_audio_options() -> void:
	_audio_overlay.visible = false
	SettingsManager.save_settings()


func is_audio_open() -> bool:
	return _audio_overlay != null and _audio_overlay.visible


# --- Public API ---------------------------------------------------------------
func set_turn(active_team: int, turn_number: int) -> void:
	_active_team = active_team
	clear_warning()
	var color: Color = SceneRouter.setup.team_color(active_team)
	_set_border(_unit_panel, color) # the unit controls are for the side whose turn it is
	var team_name: String = SceneRouter.setup.team_name(active_team)
	var person := SceneRouter.setup.player_name(active_team)
	_turn_label.text = "TURN %d  -  %s ACTIVATES" % [turn_number, (team_name if person == "" else "%s (%s)" % [team_name, person]).to_upper()]
	_turn_label.add_theme_color_override("font_color", color)


func set_hint(text: String) -> void:
	_hint_label.text = text


func update_roster(all_units: Array, selected: Node3D, active_team: int) -> void:
	# Only the side whose turn it is gets a selection list.
	var units: Array = all_units.filter(func(u: Node3D) -> bool: return u.team == active_team)
	_roster_title.text = "%s  (o = action tokens)" % SceneRouter.setup.team_name(active_team).to_upper()
	_roster_title.add_theme_color_override("font_color", SceneRouter.setup.team_color(active_team))
	hide_unit_card() # the hovered entry is about to be rebuilt
	for child in _roster_box.get_children():
		child.queue_free()
	for unit: Node3D in units:
		var button := _hud_button()
		var pips := ""
		if unit.is_out():
			pips = "out"
		else:
			pips = "o".repeat(unit.tokens) if unit.tokens > 0 else "done"
			if unit.guarding:
				pips += " G"
		button.text = "%s  %s" % [unit.display_name, pips]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_color_override("font_color", unit.team_color())
		button.add_theme_color_override("font_hover_color", unit.team_color().lightened(0.4))
		if unit == selected:
			button.add_theme_stylebox_override("normal", button.get_theme_stylebox("hover"))
		button.pressed.connect(func() -> void: unit_clicked.emit(unit))
		# Hovering an entry shows that unit's card beside the list.
		button.mouse_entered.connect(func() -> void:
			var rect := button.get_global_rect()
			show_unit_card(unit, Vector2(rect.position.x, rect.end.y + 6.0)))
		button.mouse_exited.connect(hide_unit_card)
		_roster_box.add_child(button)


## `actions`: ordered [{id, label, enabled, pressed, tip}] shown as buttons under the unit stats.
## Every slot is always present (battle.gd greys unavailable ones), and each label is prefixed
## with its hotkey; fixed cell sizes keep the panel the same shape for any unit.
func show_unit(unit: Node3D, actions: Array) -> void:
	_unit_panel.visible = unit != null
	for child in _action_row.get_children():
		child.queue_free()
	_action_buttons.clear()
	if unit == null:
		return
	_card.show_unit(unit)
	_unit_label.text = "%s\n%s" % [SceneRouter.setup.team_name(unit.team), unit.move_profile["label"]]
	_unit_label.add_theme_color_override("font_color", SceneRouter.setup.team_color(unit.team))
	for action: Dictionary in actions:
		var button := _hud_button(&"ActionButton")
		var id: String = action["id"]
		var hotkey := GameInput.key_label(GameInput.battle_action(id))
		button.text = ("(%s) %s" % [hotkey, action["label"]]) if hotkey != "" else action["label"]
		button.toggle_mode = true
		button.disabled = not action.get("enabled", true) or _locked
		button.button_pressed = action.get("pressed", false)
		var tip: String = action.get("tip", "")
		if hotkey != "":
			tip = "%s\nHotkey: %s" % [tip, hotkey]
		button.tooltip_text = tip
		ActionIcons.apply(button, id, 16)
		button.custom_minimum_size = Vector2(ACTION_CELL_W, 0) # keeps columns aligned across units
		button.pressed.connect(func() -> void: action_requested.emit(id))
		_action_row.add_child(button)
		_action_buttons[id] = button


func show_tile(hex_name: String, details: String) -> void:
	_tile_label.text = "%s\n%s" % [hex_name, details] if not hex_name.is_empty() else "-"


## Adds a line (BBCode) to the battle log. `kind` ("info", "good", "warn", "danger") colours it; "" is plain text.
func log_message(text: String, kind := "") -> void:
	if KIND_COLORS.has(kind):
		_log.append_text("[color=#%s]%s[/color]\n" % [(KIND_COLORS[kind] as Color).to_html(false), text])
	else:
		_log.append_text(text + "\n")


## A line in the log and a toast that fades after `seconds`: for events the player should not miss.
func notify(text: String, kind := "info", seconds := TOAST_SECONDS) -> void:
	log_message(text, kind)
	var plain := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(text, "", true)
	var color: Color = KIND_COLORS.get(kind, KIND_COLORS["info"])
	var toast := PanelContainer.new()
	toast.theme_type_variation = &"HudPanel"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.055, 0.07, 0.94)
	style.border_color = color
	style.border_width_left = 4
	style.set_content_margin_all(8)
	toast.add_theme_stylebox_override("panel", style)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = plain
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_child(label)
	_toasts.add_child(toast)
	while _toasts.get_child_count() > MAX_TOASTS: # the oldest makes room
		var oldest := _toasts.get_child(0)
		_toasts.remove_child(oldest)
		oldest.queue_free()
	var tween := toast.create_tween()
	tween.tween_interval(seconds)
	tween.tween_property(toast, "modulate:a", 0.0, 0.5)
	tween.tween_callback(toast.queue_free)


## How many toasts are showing.
func toast_count() -> int:
	return _toasts.get_child_count()


## Why something was refused ("Out of range", "No line of sight"): shown on a warning line under the turn hint and logged,
## and kept until the player's next click or Esc / Enter so it can be read.
func warn(text: String) -> void:
	_warn_label.text = text
	_warn_label.visible = true
	log_message(text, "warn")


func clear_warning() -> void:
	_warn_label.visible = false
	_warn_label.text = ""


func warning_text() -> String:
	return _warn_label.text if _warn_label.visible else ""


## Hides or shows the battle log (its Hide / Show button, or the "toggle_log" key).
func set_log_collapsed(collapsed: bool) -> void:
	_log_collapsed = collapsed
	_log.visible = not collapsed
	_log_toggle.text = "Show" if collapsed else "Hide"
	_log_toggle.tooltip_text = "Show or hide the battle log (%s)" % GameInput.key_label(GameInput.TOGGLE_LOG)


func set_input_locked(locked: bool) -> void:
	_locked = locked
	if locked:
		hide_unit_card()
		hide_target_card()


## Shows `text` (BBCode) with one button per option ({id, label, disabled}) and waits for a
## click; returns the chosen id. Used for dice results, hit allocation and guard reactions.
func ask(text: String, options: Array, team: int = -1) -> String:
	# The window's border shows whose input is needed (`team`, by default the side whose turn it is).
	_prompt_team = team if team >= 0 else _active_team
	_set_border(_prompt_panel, SceneRouter.setup.team_color(_prompt_team))
	# In a network game only the player whose decision it is can click; the others just watch.
	var online := Net.is_online()
	var mine := Net.controls(_prompt_team)
	_prompt_text.text = text if mine else "%s\n[i]Waiting for %s...[/i]" % [text, _who(_prompt_team)]
	for child in _prompt_buttons.get_children():
		_prompt_buttons.remove_child(child)
		child.queue_free()
	for option: Dictionary in options:
		var button := _hud_button()
		button.text = option["label"]
		button.disabled = option.get("disabled", false) or not mine
		var id: String = option["id"]
		if online:
			button.pressed.connect(func() -> void: prompt_chosen.emit(id))
		else:
			button.pressed.connect(func() -> void: prompt_answered.emit(id))
		_prompt_buttons.add_child(button)
	_prompt_panel.visible = true
	_asking = true
	var answer: String = await prompt_answered
	_asking = false
	_prompt_panel.visible = false
	return answer


func is_asking() -> bool:
	return _asking


## The team whose answer the open prompt is waiting for.
func prompt_team() -> int:
	return _prompt_team


## Network games: applies the answer that came back through the host.
func answer(id: String) -> void:
	if _asking:
		prompt_answered.emit(id)


## "Team name (player)" for network games, plain team name otherwise.
func _who(team: int) -> String:
	var person := SceneRouter.setup.player_name(team)
	return SceneRouter.setup.team_name(team) if person == "" else "%s (%s)" % [person, SceneRouter.setup.team_name(team)]


## Network games have no rematch button (the lobby is the way back).
func set_rematch_visible(visible: bool) -> void:
	if _rematch_button != null:
		_rematch_button.visible = visible


## `team` < 0 means nobody is left standing (a draw).
func show_result(team: int) -> void:
	if team < 0:
		_result_label.text = "DRAW"
		_result_label.add_theme_color_override("font_color", MUTED)
	else:
		_result_label.text = "%s WINS" % SceneRouter.setup.team_name(team).to_upper()
		_result_label.add_theme_color_override("font_color", SceneRouter.setup.team_color(team))
	_result_panel.visible = true


func hide_result() -> void:
	_result_panel.visible = false


func clear_log() -> void:
	_log.clear()


# --- Helpers ----------------------------------------------------------------------
## A compact HUD button (theme variation `variation`); focus stays off so Space/arrow keys belong to the game.
func _hud_button(variation := &"HudButton") -> Button:
	var button := Button.new()
	button.theme_type_variation = variation
	button.focus_mode = Control.FOCUS_NONE
	return button


## Colours a panel's border (used to show which player a window is waiting for). The panel needs its own
## (local-to-scene) stylebox: UnitPanel and PromptPanel have one.
func _set_border(panel: PanelContainer, color: Color) -> void:
	if panel == null:
		return
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if style == null:
		return
	style.border_color = color
	style.set_border_width_all(3)

