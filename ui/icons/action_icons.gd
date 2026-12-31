class_name ActionIcons
extends RefCounted
## Icons for the battle actions (ids as used by battle.gd's action list). They are white-on-transparent
## SVGs in res://ui/icons/actions/, drawn for this game (the rulebook has none to reuse), and are
## tinted by the button's icon colours. Missing ids simply have no icon.

const DIR := "res://ui/icons/actions/"
const IDS: Array[String] = [
	"cautious", "patrol", "rapid", "jump", "shoot", "move_shoot", "aimed", "charge",
	"strike", "breakoff", "dig_in", "reload", "guard", "nothing",
]

static var _cache: Dictionary = {}


## The icon for an action id, or null.
static func get_icon(id: String) -> Texture2D:
	if _cache.has(id):
		return _cache[id]
	var texture: Texture2D = null
	var path := DIR + id + ".svg"
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_cache[id] = texture
	return texture


## Gives a button the action's icon, sized to sit beside its text.
static func apply(button: Button, id: String, size: int = 22) -> void:
	var icon := get_icon(id)
	if icon == null:
		return
	button.icon = icon
	button.expand_icon = false # keep the icon's width in the button's minimum size, so a long label can't squeeze it out
	button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_constant_override("icon_max_width", size)
	button.add_theme_constant_override("h_separation", 8)
