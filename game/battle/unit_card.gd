class_name UnitCard
extends Control
## A unit's stat card, modelled on the printed Hardwar cards but compact. The unit image (for now a placeholder:
## the faction symbol on a team-coloured hex pattern) fills the whole card and the card text sits over it: name,
## unit type and Class across the top; M / F / A / D with a double-stacked block of fixed-size pips (lost points
## in red); the 12-box Total Damage bar; the abilities (movement ability in italics); and the Action Tokens left
## this turn. Text carries an outline (the CardDarkLabel / CardLightLabel theme variations in unit_card_theme.tres)
## so it stays readable over any image.
## The layout is in unit_card.tscn: instance it in a scene, or make one in code with UnitCard.create().
## Call show_unit(unit) whenever the unit changes; it refreshes itself.

const CARD_SIZE := Vector2(272, 196)
const SCENE_PATH := "res://game/battle/unit_card.tscn" # loaded lazily: preloading would be a cyclic reference (the scene uses this script)
const PAPER := Color(0.97, 0.98, 1.0)
const BLACK := Color(0, 0, 0)
const TITLE_WIDTH := 170.0 # the name shrinks to fit this

static var _bold: FontVariation
static var _italic: FontVariation

@onready var _art: CardArt = %Art
@onready var _title: Label = %Title
@onready var _type_label: Label = %TypeLabel
@onready var _class_label: Label = %ClassLabel
@onready var _status: Label = %StatusLabel
@onready var _stats: VBoxContainer = $Stats
@onready var _damage_bar: PipGrid = %DamageBar
@onready var _abilities: HFlowContainer = %Abilities
@onready var _tokens: HBoxContainer = %Tokens
@onready var _frame: Panel = %Frame

var _unit: Node3D
var _token_full: StyleBoxFlat
var _token_empty: StyleBoxFlat


static func create() -> UnitCard:
	return (load(SCENE_PATH) as PackedScene).instantiate() as UnitCard


## The card's bold face (the theme's default font, emboldened), shared by every card element.
static func bold_font(from: Control) -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = _default_font(from)
		_bold.variation_embolden = 0.8
	return _bold


static func italic_font(from: Control) -> Font:
	if _italic == null:
		_italic = FontVariation.new()
		_italic.base_font = _default_font(from)
		_italic.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.22, 1.0), Vector2.ZERO)
	return _italic


static func _default_font(from: Control) -> Font:
	var font := from.get_theme_default_font()
	return font if font != null else ThemeDB.fallback_font


func _ready() -> void:
	var bold := bold_font(self)
	for label: Label in [_title, _class_label, _status, $DamageLabel]:
		label.add_theme_font_override("font", bold)
	_token_full = _token_style(Color(PAPER, 1.0), BLACK)
	_token_empty = _token_style(Color(0, 0, 0, 0), PAPER)
	for i in Rules.ACTION_TOKENS:
		var token := Panel.new()
		token.custom_minimum_size = Vector2(12, 12)
		token.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tokens.add_child(token)
	if _unit != null:
		_refresh()


func show_unit(unit: Node3D) -> void:
	_unit = unit
	if is_node_ready():
		_refresh()


func _refresh() -> void:
	if _unit == null or not is_instance_valid(_unit):
		return
	var color: Color = _unit.team_color()
	var key: String = SceneRouter.setup.faction_of(_unit.team)
	_art.show_art(color, Factions.symbol_texture(key) if key != "" else null)
	(_frame.get_theme_stylebox("panel") as StyleBoxFlat).border_color = color

	_title.text = _unit.display_name.to_upper()
	var font_size := 20
	var bold := bold_font(self)
	while font_size > 11 and bold.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > TITLE_WIDTH:
		font_size -= 1
	_title.add_theme_font_size_override("font_size", font_size)
	_type_label.text = str(_unit.unit_type).to_upper()
	_class_label.text = "C%d" % _unit.c
	_status.text = _unit.status_text()

	for row: CardStatRow in _stats.get_children():
		row.show_unit(_unit)
	_damage_bar.show_damage(_unit.damage_taken, _unit.max_damage())
	_show_abilities()
	for i in _tokens.get_child_count():
		(_tokens.get_child(i) as Panel).add_theme_stylebox_override("panel", _token_full if i < _unit.tokens else _token_empty)


## Abilities, wrapped over up to two lines; the movement ability is italic.
func _show_abilities() -> void:
	for child in _abilities.get_children():
		_abilities.remove_child(child)
		child.queue_free()
	var abilities: Array = _unit.abilities
	for i in abilities.size():
		var id: String = abilities[i]
		var label := Label.new()
		label.theme_type_variation = &"CardDarkLabel"
		label.text = str(id).replace("_", " ").capitalize() + (", " if i < abilities.size() - 1 else "")
		label.add_theme_font_size_override("font_size", 12)
		if id == _unit.movement_type:
			label.add_theme_font_override("font", italic_font(self))
		_abilities.add_child(label)


func _token_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	return style
