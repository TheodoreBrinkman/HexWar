extends MenuScreen
## Settings screen with Audio, Graphics, Gameplay and Controls tabs (all in settings_menu.tscn).
## Changes apply live and are saved when leaving the screen. "Apply and save" saves now and stays; "Revert changes"
## puts every setting back to how it was when the screen opened (or at the last Apply). After a change of display
## mode or resolution a prompt asks to keep it, and goes back by itself after KEEP_SECONDS so a mode the monitor can't
## show never strands the player. The Graphics tab shows the window size, scaling mode and interface scale in use.

## Emitted instead of leaving for the main menu when the screen is embedded (the in-battle pause menu).
signal closed

## Set before adding to the tree to open this screen over a running game.
var embedded := false

@onready var display_mode_option: OptionButton = %DisplayModeOption
@onready var resolution_option: OptionButton = %ResolutionOption
@onready var vsync_toggle: CheckButton = %VSyncToggle
@onready var fps_option: OptionButton = %FpsOption
@onready var msaa_option: OptionButton = %MsaaOption
@onready var fxaa_toggle: CheckButton = %FxaaToggle
@onready var scale_slider: HSlider = %ScaleSlider
@onready var scale_value_label: Label = %ScaleValueLabel
@onready var shadow_option: OptionButton = %ShadowOption
@onready var raytracing_toggle: CheckButton = %RaytracingToggle
@onready var map_kind_option: OptionButton = %MapKindOption
@onready var map_kind_hint: Label = %MapKindHint
@onready var current_info: Label = %CurrentInfo
@onready var ui_scale_slider: HSlider = %UiScaleSlider
@onready var ui_scale_value_label: Label = %UiScaleValueLabel
@onready var revert_button: Button = %RevertButton
@onready var apply_button: Button = %ApplyButton
@onready var keep_dialog: ConfirmationDialog = %KeepDisplayDialog
@onready var keep_timer: Timer = %KeepDisplayTimer
@onready var audio_panel: AudioPanel = $Margin/Panel/Content/Body/Tabs/Audio/AudioPanel
@onready var controls_panel: ControlsPanel = %ControlsPanel

## Seconds the "keep these display settings?" prompt waits before going back.
const KEEP_SECONDS := 10.0

const MAP_KIND_HINTS := {
	MapKind.HEX: "Hex map: the original board of hexes, shaped by the map shape and biome chosen in Quick Play.",
	MapKind.TABLE: "Height-map table: smooth terrain in continuous space, with pieces, line-drawn movement and movement-reach shading.",
}

var _resolutions: Array[Vector2i] = []
var _opened: Dictionary = {} ## SettingsManager.snapshot() from when the screen opened or was last applied (what Revert restores)
var _display_before: Dictionary = {} ## display mode and resolution from before a change that awaits "keep?"
var _dragging_ui_scale := false


func _ready() -> void:
	super()
	_opened = SettingsManager.snapshot()
	_setup_graphics()
	_setup_gameplay()
	revert_button.pressed.connect(_on_revert_pressed)
	apply_button.pressed.connect(_on_apply_pressed)
	keep_dialog.confirmed.connect(_keep_display)
	keep_dialog.canceled.connect(_undo_display)
	keep_timer.timeout.connect(_undo_display)
	SettingsManager.settings_changed.connect(_refresh_current)
	_refresh_current()


## The Gameplay tab: which kind of battlefield games use (see MapKind).
func _setup_gameplay() -> void:
	var labels: Array[String] = []
	for kind: String in MapKind.ALL:
		labels.append(MapKind.LABELS[kind])
	_fill_option(map_kind_option, labels, maxi(MapKind.ALL.find(MapKind.configured()), 0))
	map_kind_hint.text = MAP_KIND_HINTS[MapKind.configured()]
	map_kind_option.item_selected.connect(func(index: int) -> void:
		SettingsManager.map_kind = MapKind.ALL[index]
		SceneRouter.setup.map_kind = "" # a new default applies to the next game
		map_kind_hint.text = MAP_KIND_HINTS[SettingsManager.map_kind]
		SettingsManager.settings_changed.emit())


## Fills the Graphics controls (declared in the scene) from SettingsManager and connects them.
func _setup_graphics() -> void:
	_fill_option(display_mode_option, SettingsManager.DISPLAY_MODE_LABELS, SettingsManager.display_mode)
	display_mode_option.item_selected.connect(_on_display_mode_selected)

	# Resolution (windowed mode only; fullscreen modes use the desktop resolution)
	_resolutions = SettingsManager.get_available_resolutions()
	var resolution_labels: Array[String] = []
	for r in _resolutions:
		resolution_labels.append(SettingsManager.resolution_label(r))
	_fill_option(resolution_option, resolution_labels, maxi(_resolutions.find(SettingsManager.resolution), 0))
	resolution_option.item_selected.connect(_on_resolution_selected)
	_update_resolution_enabled()

	_setup_toggle(vsync_toggle, SettingsManager.vsync, _on_vsync_toggled)

	var fps_labels: Array[String] = []
	for limit in SettingsManager.FPS_LIMITS:
		fps_labels.append("Unlimited" if limit == 0 else "%d FPS" % limit)
	_fill_option(fps_option, fps_labels, maxi(SettingsManager.FPS_LIMITS.find(SettingsManager.max_fps), 0))
	fps_option.item_selected.connect(_on_fps_selected)

	_fill_option(msaa_option, SettingsManager.MSAA_LABELS, SettingsManager.msaa)
	msaa_option.item_selected.connect(_on_msaa_selected)
	_setup_toggle(fxaa_toggle, SettingsManager.fxaa, _on_fxaa_toggled)

	scale_slider.min_value = SettingsManager.MIN_RENDER_SCALE
	scale_slider.max_value = SettingsManager.MAX_RENDER_SCALE
	scale_slider.value = SettingsManager.render_scale
	scale_value_label.text = _percent(scale_slider.value)
	scale_slider.value_changed.connect(_on_render_scale_changed)

	ui_scale_slider.min_value = SettingsManager.MIN_UI_SCALE
	ui_scale_slider.max_value = SettingsManager.MAX_UI_SCALE
	ui_scale_slider.value = SettingsManager.ui_scale
	ui_scale_value_label.text = _percent(ui_scale_slider.value)
	ui_scale_slider.drag_started.connect(func() -> void: _dragging_ui_scale = true)
	ui_scale_slider.drag_ended.connect(_on_ui_scale_drag_ended)
	ui_scale_slider.value_changed.connect(_on_ui_scale_changed)

	_fill_option(shadow_option, SettingsManager.SHADOW_LABELS, SettingsManager.shadow_quality)
	shadow_option.item_selected.connect(_on_shadow_selected)

	# Raytracing (experimental; see SettingsManager.raytracing)
	if SettingsManager.is_raytracing_available():
		_setup_toggle(raytracing_toggle, SettingsManager.raytracing, _on_raytracing_toggled)
		raytracing_toggle.tooltip_text = "Experimental. Stores your preference for the renderer to use."
	else:
		raytracing_toggle.disabled = true
		raytracing_toggle.button_pressed = false
		raytracing_toggle.text = "Needs Forward+ renderer"
		raytracing_toggle.tooltip_text = "Raytracing requires the Forward+ (Vulkan) renderer."


func _on_display_mode_selected(index: int) -> void:
	var before := _display_state()
	SettingsManager.display_mode = index
	SettingsManager.apply_display()
	_update_resolution_enabled()
	_ask_keep_display(before)


func _on_resolution_selected(index: int) -> void:
	var before := _display_state()
	SettingsManager.resolution = _resolutions[index]
	SettingsManager.apply_display()
	_ask_keep_display(before)


func _display_state() -> Dictionary:
	return {"display_mode": SettingsManager.display_mode, "resolution": SettingsManager.resolution}


## Shows the "keep these display settings?" prompt. `before` is what to go back to; the oldest one is kept when several
## changes are made while the prompt is open.
func _ask_keep_display(before: Dictionary) -> void:
	if _display_before.is_empty():
		_display_before = before
	keep_dialog.dialog_text = "Going back to the previous display settings in %d seconds unless you choose Keep." % int(KEEP_SECONDS)
	keep_timer.start(KEEP_SECONDS)
	keep_dialog.popup_centered()


func _keep_display() -> void:
	keep_timer.stop()
	_display_before = {}


## Goes back to the display settings from before the change (the prompt was declined or timed out).
func _undo_display() -> void:
	keep_timer.stop()
	keep_dialog.hide()
	if _display_before.is_empty():
		return
	SettingsManager.display_mode = _display_before["display_mode"]
	SettingsManager.resolution = _display_before["resolution"]
	_display_before = {}
	SettingsManager.apply_display()
	_sync_controls()


func _on_ui_scale_changed(value: float) -> void:
	ui_scale_value_label.text = _percent(value)
	if not _dragging_ui_scale: # a keyboard step applies at once; a mouse drag waits for the release
		_apply_ui_scale(value)


func _on_ui_scale_drag_ended(changed: bool) -> void:
	_dragging_ui_scale = false
	if changed:
		_apply_ui_scale(ui_scale_slider.value)


func _apply_ui_scale(value: float) -> void:
	SettingsManager.ui_scale = value
	SettingsManager.apply_rendering()


func _on_apply_pressed() -> void:
	SettingsManager.save_settings()
	_opened = SettingsManager.snapshot() # Revert now goes back to this point


func _on_revert_pressed() -> void:
	keep_timer.stop()
	keep_dialog.hide()
	_display_before = {}
	SettingsManager.restore(_opened)
	SceneRouter.setup.map_kind = "" # the map-kind default may have changed back
	_sync_controls()


## Shows the current SettingsManager values in every control (after a Revert or an undone display change).
func _sync_controls() -> void:
	display_mode_option.select(SettingsManager.display_mode)
	resolution_option.select(maxi(_resolutions.find(SettingsManager.resolution), 0))
	_set_toggle(vsync_toggle, SettingsManager.vsync)
	fps_option.select(maxi(SettingsManager.FPS_LIMITS.find(SettingsManager.max_fps), 0))
	msaa_option.select(SettingsManager.msaa)
	_set_toggle(fxaa_toggle, SettingsManager.fxaa)
	scale_slider.set_value_no_signal(SettingsManager.render_scale)
	scale_value_label.text = _percent(SettingsManager.render_scale)
	ui_scale_slider.set_value_no_signal(SettingsManager.ui_scale)
	ui_scale_value_label.text = _percent(SettingsManager.ui_scale)
	shadow_option.select(SettingsManager.shadow_quality)
	if SettingsManager.is_raytracing_available():
		_set_toggle(raytracing_toggle, SettingsManager.raytracing)
	map_kind_option.select(maxi(MapKind.ALL.find(SettingsManager.map_kind), 0))
	map_kind_hint.text = MAP_KIND_HINTS[SettingsManager.map_kind]
	_update_resolution_enabled()
	audio_panel.refresh()
	controls_panel.refresh()
	_refresh_current()


func _set_toggle(toggle: CheckButton, pressed: bool) -> void:
	toggle.set_pressed_no_signal(pressed)
	toggle.text = "On" if pressed else "Off"


## The "Right now" line on the Graphics tab: the window as it is, the scaling the project applies, and the two scales.
func _refresh_current() -> void:
	var stretch := "%s, aspect %s" % [ProjectSettings.get_setting("display/window/stretch/mode", "disabled"), ProjectSettings.get_setting("display/window/stretch/aspect", "keep")]
	current_info.text = "%s, window %s. Scaling: %s. Interface %s, 3D render %s." % [
		SettingsManager.DISPLAY_MODE_LABELS[SettingsManager.display_mode],
		SettingsManager.resolution_label(get_window().size), stretch,
		_percent(SettingsManager.ui_scale), _percent(SettingsManager.render_scale),
	]


func _on_vsync_toggled(pressed: bool) -> void:
	SettingsManager.vsync = pressed
	SettingsManager.apply_rendering()


func _on_fps_selected(index: int) -> void:
	SettingsManager.max_fps = SettingsManager.FPS_LIMITS[index]
	SettingsManager.apply_rendering()


func _on_msaa_selected(index: int) -> void:
	SettingsManager.msaa = index
	SettingsManager.apply_rendering()


func _on_fxaa_toggled(pressed: bool) -> void:
	SettingsManager.fxaa = pressed
	SettingsManager.apply_rendering()


func _on_render_scale_changed(value: float) -> void:
	SettingsManager.render_scale = value
	SettingsManager.apply_rendering()
	scale_value_label.text = _percent(value)


func _on_shadow_selected(index: int) -> void:
	SettingsManager.shadow_quality = index
	SettingsManager.apply_rendering()


func _on_raytracing_toggled(pressed: bool) -> void:
	SettingsManager.raytracing = pressed
	SettingsManager.settings_changed.emit()


func _update_resolution_enabled() -> void:
	resolution_option.disabled = SettingsManager.display_mode != SettingsManager.DisplayMode.WINDOWED


# --- Widget helpers ----------------------------------------------------------
func _fill_option(option: OptionButton, labels: Array, selected: int) -> void:
	option.clear()
	for label in labels:
		option.add_item(str(label))
	option.select(clampi(selected, 0, labels.size() - 1))


## A toggle that shows "On" / "Off" and calls `handler` with its state.
func _setup_toggle(toggle: CheckButton, pressed: bool, handler: Callable) -> void:
	toggle.set_pressed_no_signal(pressed)
	toggle.text = "On" if pressed else "Off"
	toggle.toggled.connect(func(is_on: bool) -> void: toggle.text = "On" if is_on else "Off")
	toggle.toggled.connect(handler)


func _percent(value: float) -> String:
	return "%d%%" % roundi(value * 100.0)


func _on_back_pressed() -> void:
	if controls_panel.is_listening():
		controls_panel.refresh() # a binding was waiting for its input: Back cancels that first
		return
	if not _display_before.is_empty():
		_undo_display() # leaving with an unanswered "keep?" prompt means no
	SettingsManager.save_settings()
	if embedded:
		closed.emit()
	else:
		SceneRouter.go_to(SceneRouter.MAIN_MENU)
