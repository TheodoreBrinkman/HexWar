class_name ForceSection
extends VBoxContainer
## A collapsible node of the force editor's unit tree: a header button that shows / hides its content, with the unit
## count beside the title. Add the unit rows to `content`. `state_key` makes the open / closed state survive rebuilds.

static var collapsed: Dictionary = {} # state key -> true when collapsed

@onready var _header: Button = %HeaderButton
@onready var _count_label: Label = %CountLabel
@onready var _indent: MarginContainer = %Indent
@onready var content: VBoxContainer = %Content

var _state_key := ""
var _title := ""


func _ready() -> void:
	_header.pressed.connect(_toggle)
	_count_label.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_toggle())
	_show_state()


## `count_color`: transparent for the default accent colour.
func setup(state_key: String, title: String, count: int, count_color := Color(0, 0, 0, 0)) -> void:
	_state_key = state_key
	_title = title
	_count_label.text = "(%d)" % count
	if count_color.a > 0.0:
		_count_label.add_theme_color_override("font_color", count_color)
	if is_node_ready():
		_show_state()


func _toggle() -> void:
	collapsed[_state_key] = not collapsed.get(_state_key, false)
	_show_state()


func _show_state() -> void:
	var open: bool = not collapsed.get(_state_key, false)
	_indent.visible = open
	_header.text = "%s %s" % ["[-]" if open else "[+]", _title]
