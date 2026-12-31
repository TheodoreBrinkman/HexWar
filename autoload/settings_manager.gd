extends Node
## Persists and applies player settings. Registered as the SettingsManager autoload.

signal settings_changed

const SAVE_PATH := "user://settings.cfg"
const GameInput = preload("res://game/input/game_input.gd")

# --- Audio ---------------------------------------------------------------
## Audio buses exposed in the settings screen. "Master" always exists; the rest
## are created at startup if the project's bus layout doesn't already have them.
## Master first (it scales everything). Weapons = firing and impacts, Vehicles = engines / footsteps,
## Effects = explosions and crashes (see game/units/sound_fx.gd).
const BUS_NAMES: Array[String] = ["Master", "Music", "Ambient", "Weapons", "Vehicles", "Effects", "UI"]
const BUS_LABELS := {
	"Master": "Master Volume", "Music": "Music", "Ambient": "Ambient", "Weapons": "Weapons", 
	"Vehicles": "Vehicles", "Effects": "Explosions & Effects", "UI": "Interface",
}
const BUS_HINTS := {
	"Master": "Overall volume - scales every channel below.",
	"Music": "Background music.",
	"Ambient": "Environment and atmosphere.",
	"Weapons": "Weapon fire and shell / missile impacts.",
	"Vehicles": "Engines, rotors and footsteps.",
	"Effects": "Explosions and crashes.",
	"UI": "Menu and interface sounds.",
}
const DEFAULT_VOLUME := 0.8

# --- Graphics options (used by the settings screen to build its dropdowns) ---
enum DisplayMode { WINDOWED, BORDERLESS, EXCLUSIVE_FULLSCREEN }
const DISPLAY_MODE_LABELS: Array[String] = ["Windowed", "Borderless Fullscreen", "Exclusive Fullscreen"]

## Common window sizes by aspect ratio. Only those that fit the screen are offered, together with
## the screen's own native size (see get_available_resolutions).
const RESOLUTIONS: Array[Vector2i] = [
	# 4:3
	Vector2i(1024, 768), Vector2i(1280, 960), Vector2i(1600, 1200),
	# 16:10
	Vector2i(1280, 800), Vector2i(1440, 900), Vector2i(1680, 1050), Vector2i(1920, 1200),
	Vector2i(2560, 1600), Vector2i(3840, 2400),
	# 16:9
	Vector2i(1152, 648), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900),
	Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160),
	# 21:9 ultra-wide
	Vector2i(2560, 1080), Vector2i(3440, 1440), Vector2i(3840, 1600), Vector2i(5120, 2160),
	# 32:9 super ultra-wide
	Vector2i(3840, 1080), Vector2i(5120, 1440),
]
## Aspect ratios named in the resolution list: [label, ratio].
const ASPECTS := [["4:3", 1.333], ["5:4", 1.25], ["16:10", 1.6], ["16:9", 1.778], ["21:9", 2.37], ["32:9", 3.556]]
const MIN_RESOLUTION := Vector2i(1024, 576)
const DEFAULT_RESOLUTION := Vector2i(1152, 648)

const FPS_LIMITS: Array[int] = [0, 30, 60, 120, 144, 240] # 0 = unlimited
const MSAA_LABELS: Array[String] = ["Off", "2x", "4x", "8x"] # index matches Viewport.MSAA
const SHADOW_LABELS: Array[String] = ["Low", "Medium", "High"]
const SHADOW_ATLAS_SIZES: Array[int] = [1024, 2048, 4096]

const MIN_RENDER_SCALE := 0.5
const MAX_RENDER_SCALE := 1.0
## Size of the whole interface (the root window's content scale factor, on top of the project's stretch settings).
const MIN_UI_SCALE := 0.75
const MAX_UI_SCALE := 1.25

# --- Current values ----------------------------------------------------------
var volumes: Dictionary = {} # bus name -> linear volume 0.0 - 1.0

var display_mode: int = DisplayMode.WINDOWED
var resolution: Vector2i = DEFAULT_RESOLUTION # used in windowed mode
var vsync: bool = true
var max_fps: int = 0
var msaa: int = 0 # index into MSAA_LABELS (3D only)
var fxaa: bool = false
var render_scale: float = 1.0 # 3D render resolution scale
var shadow_quality: int = 1 # index into SHADOW_LABELS
var ui_scale: float = 1.0 # interface size multiplier, MIN_UI_SCALE..MAX_UI_SCALE

## Stored and exposed for the game's renderer to read. Godot 4.7 has no built-in
## high-level raytracing switch, so this flag alone doesn't change the image.
var raytracing: bool = false

# --- Gameplay ----------------------------------------------------------------
## Which battlefield games use: "hex" (the hex map) or "table" (the height-map table). See MapKind.
var map_kind: String = "table"


func _ready() -> void:
	GameInput.ensure() # the camera and battle hotkey actions (res://game/input/game_input.gd)
	for bus_name in BUS_NAMES:
		volumes[bus_name] = DEFAULT_VOLUME
	_ensure_buses()
	load_settings()
	apply()


# --- Audio API -----------------------------------------------------------------
func get_volume(bus_name: String) -> float:
	return volumes.get(bus_name, DEFAULT_VOLUME)


## Every channel back to its default level.
func reset_audio() -> void:
	for bus_name in BUS_NAMES:
		volumes[bus_name] = DEFAULT_VOLUME
		_apply_bus(bus_name)
	settings_changed.emit()


func set_volume(bus_name: String, value: float) -> void:
	volumes[bus_name] = clampf(value, 0.0, 1.0)
	_apply_bus(bus_name)
	settings_changed.emit()


# --- Graphics helpers ----------------------------------------------------------
## Raytracing needs the Forward+ renderer (Vulkan RenderingDevice). This doesn't
## check GPU hardware support.
func is_raytracing_available() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


## Resolutions for the screen the window is on: queries the screen's size, offers the common
## 4:3 / 16:10 / 16:9 / ultra-wide (21:9, 32:9) sizes that fit it, the screen's native size, and
## (for a screen with an unusual aspect) scaled-down steps of it. Always includes the active one.
func get_available_resolutions() -> Array[Vector2i]:
	var screen_size := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var result: Array[Vector2i] = []
	if screen_size == Vector2i.ZERO: # query unsupported (headless): offer the whole table
		result.append_array(RESOLUTIONS)
	else:
		for r in RESOLUTIONS:
			if r.x <= screen_size.x and r.y <= screen_size.y:
				result.append(r)
		if not result.has(screen_size):
			result.append(screen_size)
		if aspect_label(screen_size).contains("."): # not a standard ratio: add steps of its own shape
			for fraction in [0.5, 0.6, 0.75, 0.9]:
				var step := Vector2i(roundi(screen_size.x * fraction / 8.0) * 8, roundi(screen_size.y * fraction / 8.0) * 8)
				if step.x >= MIN_RESOLUTION.x and step.y >= MIN_RESOLUTION.y and not result.has(step):
					result.append(step)
	if not result.has(resolution):
		result.append(resolution)
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x * a.y < b.x * b.y or (a.x * a.y == b.x * b.y and a.x < b.x))
	return result


## "16:9", "21:9" ... for a resolution, or a decimal ratio such as "2.15:1" when it matches none.
func aspect_label(size: Vector2i) -> String:
	if size.y <= 0:
		return ""
	var ratio := float(size.x) / float(size.y)
	for aspect: Array in ASPECTS:
		if absf(ratio - float(aspect[1])) < 0.04:
			return str(aspect[0])
	return "%.2f:1" % ratio


## Menu text for a resolution, e.g. "3440 x 1440  (21:9)".
func resolution_label(size: Vector2i) -> String:
	return "%d x %d  (%s)" % [size.x, size.y, aspect_label(size)]


# --- Snapshots (the settings screen's Revert) ------------------------------------
## A copy of every setting, to give back to restore().
func snapshot() -> Dictionary:
	return {
		"volumes": volumes.duplicate(), "display_mode": display_mode, "resolution": resolution, "vsync": vsync,
		"max_fps": max_fps, "msaa": msaa, "fxaa": fxaa, "render_scale": render_scale, "shadow_quality": shadow_quality,
		"ui_scale": ui_scale, "raytracing": raytracing, "map_kind": map_kind, "controls": GameInput.export_bindings(),
	}


## Puts every setting back to a snapshot() and applies it.
func restore(saved: Dictionary) -> void:
	volumes = (saved["volumes"] as Dictionary).duplicate()
	display_mode = saved["display_mode"]
	resolution = saved["resolution"]
	vsync = saved["vsync"]
	max_fps = saved["max_fps"]
	msaa = saved["msaa"]
	fxaa = saved["fxaa"]
	render_scale = saved["render_scale"]
	shadow_quality = saved["shadow_quality"]
	ui_scale = saved["ui_scale"]
	raytracing = saved["raytracing"]
	map_kind = saved["map_kind"]
	if saved.has("controls"):
		GameInput.import_bindings(saved["controls"])
	apply()


# --- Persistence ---------------------------------------------------------------
func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return

	for bus_name in BUS_NAMES:
		var fallback: float = DEFAULT_VOLUME
		if bus_name == "Master": # older saves used a single master_volume key
			fallback = cfg.get_value("audio", "master_volume", DEFAULT_VOLUME)
		volumes[bus_name] = clampf(cfg.get_value("audio", bus_name, fallback), 0.0, 1.0)

	# Older saves had a plain fullscreen bool (which meant borderless fullscreen).
	var legacy_fullscreen: bool = cfg.get_value("video", "fullscreen", false)
	var default_mode: int = DisplayMode.BORDERLESS if legacy_fullscreen else DisplayMode.WINDOWED
	display_mode = clampi(cfg.get_value("video", "display_mode", default_mode), 0, DISPLAY_MODE_LABELS.size() - 1)

	var saved_resolution: Variant = cfg.get_value("video", "resolution", DEFAULT_RESOLUTION)
	if saved_resolution is Vector2i and saved_resolution.x >= 640 and saved_resolution.y >= 360:
		resolution = saved_resolution

	vsync = cfg.get_value("video", "vsync", vsync)
	var saved_fps: int = cfg.get_value("video", "max_fps", max_fps)
	max_fps = saved_fps if FPS_LIMITS.has(saved_fps) else 0
	msaa = clampi(cfg.get_value("video", "msaa", msaa), 0, MSAA_LABELS.size() - 1)
	fxaa = cfg.get_value("video", "fxaa", fxaa)
	render_scale = clampf(cfg.get_value("video", "render_scale", render_scale), MIN_RENDER_SCALE, MAX_RENDER_SCALE)
	shadow_quality = clampi(cfg.get_value("video", "shadow_quality", shadow_quality), 0, SHADOW_LABELS.size() - 1)
	ui_scale = clampf(cfg.get_value("video", "ui_scale", ui_scale), MIN_UI_SCALE, MAX_UI_SCALE)
	raytracing = cfg.get_value("video", "raytracing", raytracing) and is_raytracing_available()
	var saved_kind := str(cfg.get_value("gameplay", "map_kind", map_kind))
	map_kind = saved_kind if saved_kind == "hex" or saved_kind == "table" else "table"
	if cfg.has_section("controls"): # the player's bindings; a control that is not in the file keeps its default
		var saved_controls := {}
		for action in cfg.get_section_keys("controls"):
			saved_controls[action] = cfg.get_value("controls", action)
		GameInput.import_bindings(saved_controls)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for bus_name in BUS_NAMES:
		cfg.set_value("audio", bus_name, volumes[bus_name])
	cfg.set_value("video", "display_mode", display_mode)
	cfg.set_value("video", "resolution", resolution)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "max_fps", max_fps)
	cfg.set_value("video", "msaa", msaa)
	cfg.set_value("video", "fxaa", fxaa)
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("video", "shadow_quality", shadow_quality)
	cfg.set_value("video", "ui_scale", ui_scale)
	cfg.set_value("video", "raytracing", raytracing)
	cfg.set_value("gameplay", "map_kind", map_kind)
	for action in GameInput.all_actions():
		cfg.set_value("controls", action, GameInput.specs_of(action))
	cfg.save(SAVE_PATH)


# --- Applying ------------------------------------------------------------------
func apply() -> void:
	for bus_name in BUS_NAMES:
		_apply_bus(bus_name)
	apply_display()
	apply_rendering()


## Window mode and size. Only call this when display settings actually change,
## since in windowed mode it resizes and re-centers the window.
func apply_display() -> void:
	match display_mode:
		DisplayMode.WINDOWED:
			# Leaving fullscreen / maximized completes asynchronously, and a size set in the same
			# frame is ignored (or reverted). So switch the mode first, wait a frame, then resize.
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				await get_tree().process_frame
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			_apply_windowed_size()
			# Some platforms settle the new size a frame later; make sure it stuck.
			await get_tree().process_frame
			if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_size() != resolution:
				_apply_windowed_size()
		DisplayMode.BORDERLESS:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		DisplayMode.EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	settings_changed.emit()


## Resizes the window to `resolution` and centers it on its screen (kept fully on screen).
## Has no effect while the game is embedded in the editor's Game tab, which owns the window.
func _apply_windowed_size() -> void:
	var window := get_window()
	window.size = resolution
	DisplayServer.window_set_size(resolution)
	var screen := DisplayServer.window_get_current_screen()
	var origin := DisplayServer.screen_get_position(screen)
	var screen_size := DisplayServer.screen_get_size(screen)
	var position := origin + (screen_size - resolution) / 2
	position.x = maxi(position.x, origin.x)
	position.y = maxi(position.y, origin.y)
	window.position = position


## VSync, frame cap, anti-aliasing, render scale and shadows.
func apply_rendering() -> void:
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)
	Engine.max_fps = max_fps

	# These apply to the root viewport. Any SubViewport you add later needs the
	# same values set on it.
	var root_viewport := get_tree().root
	root_viewport.msaa_3d = msaa as Viewport.MSAA
	root_viewport.screen_space_aa = (
		Viewport.SCREEN_SPACE_AA_FXAA if fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
	)
	root_viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	root_viewport.scaling_3d_scale = render_scale
	root_viewport.content_scale_factor = ui_scale

	var shadow_filter: RenderingServer.ShadowQuality = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
	match shadow_quality:
		0:
			shadow_filter = RenderingServer.SHADOW_QUALITY_SOFT_LOW
		2:
			shadow_filter = RenderingServer.SHADOW_QUALITY_SOFT_HIGH
	RenderingServer.directional_shadow_atlas_set_size(SHADOW_ATLAS_SIZES[shadow_quality], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(shadow_filter)
	RenderingServer.positional_soft_shadow_filter_set_quality(shadow_filter)

	settings_changed.emit()


func _apply_bus(bus_name: String) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	var value: float = volumes[bus_name]
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))
	AudioServer.set_bus_mute(index, value <= 0.001)


func _ensure_buses() -> void:
	for bus_name in BUS_NAMES:
		if AudioServer.get_bus_index(bus_name) != -1:
			continue
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, "Master")
