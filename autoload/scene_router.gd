extends Node
## Central scene switching with a fade transition. Registered as the SceneRouter autoload.

const MAIN_MENU := "res://ui/main_menu/main_menu.tscn"
const QUICK_PLAY := "res://game/quick_play/quick_play.tscn"
const BATTLE := "res://game/battle/battle.tscn"
const FIELD_BATTLE := "res://game/field/field_battle.tscn" # skirmish on a height-map table (SceneRouter.setup.field_layout)
const LOBBY := "res://game/lobby/lobby.tscn"
const CAMPAIGNS := "res://ui/campaigns/campaigns.tscn"
const SETTINGS := "res://ui/settings/settings_menu.tscn"
const CREDITS := "res://ui/credits/credits.tscn"

const FADE_TIME := 0.25

## The settings for the game being set up or played (map, forces, factions, table layout). The one owner of that
## state: screens fill it in, battles read it, and nothing keeps its own copy in a static variable.
var setup := GameSetup.new()

var _fade_rect: ColorRect
var _busy := false


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color.BLACK
	_fade_rect.modulate.a = 0.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade_rect)


func go_to(path: String) -> void:
	if _busy:
		return
	if not ResourceLoader.exists(path):
		push_error("SceneRouter: scene not found: %s" % path)
		return
	_busy = true
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP # block clicks mid-transition
	await _fade_to(1.0)
	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await _fade_to(0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false


## Starts a fresh GameSetup (all defaults) and returns it.
func new_setup() -> GameSetup:
	setup = GameSetup.new()
	return setup


## True when `path` is the scene on screen now.
func is_current(path: String) -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == path


func quit_game() -> void:
	await _fade_to(1.0)
	get_tree().quit()


func _fade_to(alpha: float) -> void:
	var tween := create_tween()
	tween.tween_property(_fade_rect, "modulate:a", alpha, FADE_TIME)
	await tween.finished
