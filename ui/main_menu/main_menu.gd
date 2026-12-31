extends Control
## HexWar main menu: Quick Play, Multiplayer, Load Game (only when a save exists), Campaigns, Settings, Credits, Exit.
## All the buttons are in main_menu.tscn; this script wires them up.

@onready var quick_play_button: Button = %QuickPlayButton
@onready var multiplayer_button: Button = %MultiplayerButton
@onready var load_button: Button = %LoadButton
@onready var campaigns_button: Button = %CampaignsButton
@onready var settings_button: Button = %SettingsButton
@onready var credits_button: Button = %CreditsButton
@onready var exit_button: Button = %ExitButton
@onready var version_label: Label = %VersionLabel
@onready var _margin: MarginContainer = %Margin
@onready var _title: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _spacer: Control = %Spacer
@onready var _buttons: GridContainer = %Buttons

const BUTTON_COLUMN_W := 340.0
const BUTTON_HALF_W := 230.0
const COMPACT_PAD := 6.0 # top / bottom padding of a button in the compact layouts
const BUTTON_STATES := ["normal", "hover", "pressed", "focus", "disabled"]
@onready var _column: VBoxContainer = %Column
var _fitting := false
var _refit := false


func _ready() -> void:
	quick_play_button.pressed.connect(SceneRouter.go_to.bind(SceneRouter.QUICK_PLAY))
	multiplayer_button.pressed.connect(SceneRouter.go_to.bind(SceneRouter.LOBBY))
	campaigns_button.pressed.connect(SceneRouter.go_to.bind(SceneRouter.CAMPAIGNS))
	settings_button.pressed.connect(SceneRouter.go_to.bind(SceneRouter.SETTINGS))
	credits_button.pressed.connect(SceneRouter.go_to.bind(SceneRouter.CREDITS))
	exit_button.pressed.connect(SceneRouter.quit_game)

	# Load Game appears only when there is something to load.
	var save_count := SaveGame.list().size()
	load_button.visible = save_count > 0
	load_button.tooltip_text = "%d saved game%s" % [save_count, "" if save_count == 1 else "s"]
	load_button.pressed.connect(_open_load_menu)

	# Browsers can't quit the game, so hide Exit on web builds.
	if OS.has_feature("web"):
		exit_button.hide()

	# Set the version in Project Settings > Application > Config > Version.
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	version_label.text = "v%s" % (version if not version.is_empty() else "Dev")

	# Keyboard / gamepad navigation starts on the first button.
	quick_play_button.grab_focus()

	# Keep everything on screen at any window size: compact the layout when the window is short or narrow.
	resized.connect(_fit)
	_fit()


## Three steps, tried in order until the menu fits: the full layout; no subtitle and tighter gaps; the buttons in two
## columns. (If even that doesn't fit, the menu scrolls.)
func _fit() -> void:
	if _fitting:
		_refit = true
		return
	_fitting = true
	_refit = true
	while _refit:
		_refit = false
		# A narrow window gives the left margin back.
		_margin.add_theme_constant_override("margin_left", 120 if size.x >= 700.0 else 32)
		var room := size.y - float(_margin.get_theme_constant("margin_top") + _margin.get_theme_constant("margin_bottom"))
		for mode in 3:
			_apply_mode(mode)
			await get_tree().process_frame # the containers recompute their minimum sizes
			if _column.get_combined_minimum_size().y <= room:
				break
	_fitting = false


## mode 0: the full layout; 1: no subtitle, shorter buttons, tighter gaps; 2: as 1, with the buttons in two columns.
func _apply_mode(mode: int) -> void:
	_subtitle.visible = mode == 0
	_spacer.visible = mode == 0
	_buttons.columns = 2 if mode == 2 else 1
	_buttons.add_theme_constant_override("v_separation", 10 if mode == 0 else 4)
	_buttons.custom_minimum_size.x = BUTTON_COLUMN_W if mode < 2 else BUTTON_HALF_W * 2.0 + 10.0
	for node: Node in _buttons.get_children():
		var button := node as Button
		button.custom_minimum_size.x = BUTTON_HALF_W if mode == 2 else 0.0
		for state: String in BUTTON_STATES:
			if mode == 0:
				button.remove_theme_stylebox_override(state)
				continue
			var style := button.get_theme_stylebox(state).duplicate() as StyleBox
			style.content_margin_top = COMPACT_PAD
			style.content_margin_bottom = COMPACT_PAD
			button.add_theme_stylebox_override(state, style)


func _open_load_menu() -> void:
	var menu := LoadMenu.create()
	add_child(menu)
	menu.closed.connect(menu.queue_free)
	menu.chosen.connect(_on_save_chosen)


func _on_save_chosen(id: String) -> void:
	var data := SaveGame.read(id)
	if data.is_empty():
		return
	SaveGame.last_name = str(data.get("name", ""))
	SaveGame.pending = data
	SceneRouter.go_to(SaveGame.scene_for(data))
