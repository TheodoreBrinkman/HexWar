class_name ForceUnitRow
extends HBoxContainer
## One unit in the force editor's tree: name and Class, the number owned, and - / + buttons.

signal count_change(unit_id: String, delta: int)

const GENERIC_COLOR := Color(0.85, 0.9, 0.95)

var unit_id := ""

@onready var _name_label: Label = %NameLabel
@onready var _minus_button: Button = %MinusButton
@onready var _count_label: Label = %CountLabel
@onready var _plus_button: Button = %PlusButton


func _ready() -> void:
	_name_label.mouse_filter = Control.MOUSE_FILTER_PASS # so the stats tooltip shows
	_minus_button.pressed.connect(func() -> void: count_change.emit(unit_id, -1))
	_plus_button.pressed.connect(func() -> void: count_change.emit(unit_id, 1))


## Faction units use their faction's colour (lightened to read on the dark theme); generic units are neutral.
static func unit_color(def: Dictionary) -> Color:
	if str(def["faction"]) != "":
		return (Factions.get_def(str(def["faction"]))["primary"] as Color).lightened(0.25)
	return GENERIC_COLOR


func setup(id: String) -> void:
	unit_id = id
	var def := UnitDB.get_def(id)
	_name_label.text = "%s  C%d" % [def["name"], def["c"]]
	_name_label.tooltip_text = "M%d F%d A%d D%d  %s" % [def["m"], def["f"], def["a"], def["d"], ", ".join(def["abilities"])]
	_name_label.add_theme_color_override("font_color", unit_color(def))


## `owned`: how many are in the force; `can_add`: whether one more fits the budget and element limit.
func refresh(owned: int, can_add: bool) -> void:
	_count_label.text = str(owned)
	_minus_button.disabled = owned == 0
	_plus_button.disabled = not can_add
