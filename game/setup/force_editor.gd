class_name ForceEditor
extends PanelContainer
## One player's faction and force: the player / faction header, an independently scrolling unit tree
## (movement-type groups, units sorted by Class then name, faction units tinted with the faction
## colour) with +/- rows, and the Class / element totals. Used by Quick Play (one per player) and by
## the multiplayer lobby (the local player's own).
## The layout is in force_editor.tscn (instance it, or use ForceEditor.create()); the tree is made of
## force_section.tscn and force_unit_row.tscn instances.
##
## Set the state with setup() / set_rules(); read `faction` and `force` back when `changed` fires
## (it fires only for edits made by the user).

signal changed

## Display order of the movement-type categories (any other type follows, alphabetically).
const MOVEMENT_ORDER: Array = ["infantry", "wheeled", "tracked", "walker", "hover", "omnidirectional"]
const SCENE_PATH := "res://game/setup/force_editor.tscn" # loaded lazily: the scene uses this script
const SECTION_SCENE: PackedScene = preload("res://game/setup/force_section.tscn")
const ROW_SCENE: PackedScene = preload("res://game/setup/force_unit_row.tscn")
const OK_COLOR := Color(0.55, 0.9, 0.6)
const PROBLEM_COLOR := Color(1.0, 0.5, 0.4)

var player_index := 0
var title_text := ""
var faction := ""
var force: Array = []
var budget := GameSetup.DEFAULT_BUDGET
var min_elements := GameSetup.DEFAULT_MIN_ELEMENTS
var max_elements := GameSetup.DEFAULT_MAX_ELEMENTS
var list_height := 250.0

@onready var _icon: TextureRect = %Icon
@onready var _title: Label = %TitleLabel
@onready var _picker: OptionButton = %FactionPicker
@onready var _description: Label = %Description
@onready var _list_scroll: ScrollContainer = %ListScroll
@onready var _list: VBoxContainer = %List
@onready var _summary: Label = %Summary
@onready var _fill_button: Button = %AutoFillButton
@onready var _clear_button: Button = %ClearButton

var _rng := RandomNumberGenerator.new()
var _rows: Dictionary = {} # unit id -> ForceUnitRow
var _listed_faction := "<none>" # the faction the tree was built for


static func create() -> ForceEditor:
	return (load(SCENE_PATH) as PackedScene).instantiate() as ForceEditor


func _init() -> void:
	_rng.randomize()


func _ready() -> void:
	_picker.add_item("No faction (generic units)")
	_picker.set_item_metadata(0, "")
	for key: String in Factions.keys():
		_picker.add_item(Factions.display_name(key))
		_picker.set_item_metadata(_picker.item_count - 1, key)
	_picker.item_selected.connect(_on_faction_selected)
	_fill_button.pressed.connect(func() -> void:
		fill()
		changed.emit())
	_clear_button.pressed.connect(func() -> void:
		force = []
		_refresh()
		changed.emit())
	_refresh()


## Sets the player this editor belongs to and its current choices (silent: no `changed`).
func setup(index: int, faction_key: String, force_ids: Array, title: String = "") -> void:
	player_index = index
	faction = faction_key
	force = force_ids.duplicate()
	title_text = title if title != "" else "Player %d" % (index + 1)
	_refresh()


## Sets the agreed limits (silent).
func set_rules(new_budget: int, new_min: int, new_max: int) -> void:
	budget = new_budget
	min_elements = new_min
	max_elements = new_max
	_refresh()


## Replaces the choices from outside (silent).
func set_state(faction_key: String, force_ids: Array) -> void:
	faction = faction_key
	force = force_ids.duplicate()
	_refresh()


## Fills the force with a random legal selection (silent).
func fill() -> void:
	force = random_force(faction, budget, max_elements, _rng)
	_refresh()


func problem() -> String:
	return problem_for(faction, force, budget, min_elements, max_elements)


## Empty when `unit_ids` is a legal force for `faction_key`, otherwise what is wrong with it.
static func problem_for(faction_key: String, unit_ids: Array, budget_limit: int, min_count: int, max_count: int) -> String:
	var cost := GameSetup.force_cost(unit_ids)
	if unit_ids.size() < min_count:
		return "needs at least %d elements." % min_count
	if unit_ids.size() > max_count:
		return "has more than %d elements." % max_count
	if cost > budget_limit:
		return "is over budget (Class %d > %d)." % [cost, budget_limit]
	var available := UnitDB.ids_for(faction_key)
	for id: String in unit_ids:
		if not available.has(id):
			return "uses a unit that is not allowed."
	return ""


## A random force: picks units (generic and the faction's own) that still fit the budget until
## nothing more can be added.
static func random_force(faction_key: String, budget_limit: int, max_count: int, rng: RandomNumberGenerator) -> Array:
	var allowed: Array = UnitDB.ids_for(faction_key)
	var result: Array = []
	var remaining := budget_limit
	while result.size() < max_count:
		var fits: Array = allowed.filter(func(id: String) -> bool: return int(UnitDB.get_def(id)["c"]) <= remaining)
		if fits.is_empty():
			break
		var pick: String = fits[rng.randi_range(0, fits.size() - 1)]
		result.append(pick)
		remaining -= int(UnitDB.get_def(pick)["c"])
	result.sort_custom(func(a: String, b: String) -> bool: return int(UnitDB.get_def(a)["c"]) > int(UnitDB.get_def(b)["c"]))
	return result


# --- Showing the state ----------------------------------------------------------------
## Brings every control up to date. The unit tree is only rebuilt when the faction (and so the list of units)
## changes; otherwise the rows just update their counts, which also keeps the scroll position.
func _refresh() -> void:
	if not is_node_ready():
		return # _ready() shows the state
	var cost := GameSetup.force_cost(force)

	var swatch_color: Color = Factions.get_def(faction)["primary"] if faction != "" else GameSetup.DEFAULT_TEAM_COLORS[player_index % GameSetup.DEFAULT_TEAM_COLORS.size()]
	var symbol := Factions.symbol_texture(faction) if faction != "" else null
	_icon.texture = symbol
	_icon.visible = symbol != null
	_title.text = title_text if title_text != "" else "Player %d" % (player_index + 1)
	_title.add_theme_color_override("font_color", swatch_color)
	for i in _picker.item_count:
		if str(_picker.get_item_metadata(i)) == faction:
			_picker.select(i)
			break
	_description.visible = faction != ""
	if faction != "":
		_description.text = str(Factions.get_def(faction)["description"])

	_list_scroll.custom_minimum_size.y = list_height
	if _listed_faction != faction:
		_build_tree()
	for id: String in _rows:
		var def := UnitDB.get_def(id)
		(_rows[id] as ForceUnitRow).refresh(force.count(id), force.size() < max_elements and cost + int(def["c"]) <= budget)

	_summary.text = "Class %d / %d    Elements %d (%d-%d)" % [cost, budget, force.size(), min_elements, max_elements]
	_summary.add_theme_color_override("font_color", PROBLEM_COLOR if problem() != "" else OK_COLOR)


## The collapsible movement-type groups with a row for each unit the faction can field.
func _build_tree() -> void:
	_listed_faction = faction
	_rows.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for category: Array in _categorize(UnitDB.ids_for(faction)):
		var shown: Array = category[1]
		# The count takes the faction's colour when the group holds a faction-specific unit.
		var count_color := Color(0, 0, 0, 0)
		for unit_id: String in shown:
			if str(UnitDB.get_def(unit_id)["faction"]) != "":
				count_color = ForceUnitRow.unit_color(UnitDB.get_def(unit_id))
				break
		var section := SECTION_SCENE.instantiate() as ForceSection
		_list.add_child(section)
		section.setup("player%d:%s" % [player_index, category[0]], _movement_title(category[0]), shown.size(), count_color)
		for id: String in shown:
			var row := ROW_SCENE.instantiate() as ForceUnitRow
			section.content.add_child(row)
			row.setup(id)
			row.count_change.connect(_change_count)
			_rows[id] = row


func _change_count(id: String, delta: int) -> void:
	if delta > 0:
		force.append(id)
	else:
		force.erase(id) # removes one
	_refresh()
	changed.emit()


## Changing faction drops the units of the old faction from the force.
func _on_faction_selected(index: int) -> void:
	faction = str(_picker.get_item_metadata(index))
	var available := UnitDB.ids_for(faction)
	force = force.filter(func(id: String) -> bool: return available.has(id))
	_refresh()
	changed.emit()


# --- Grouping helpers ---------------------------------------------------------------
## Unit ids sorted by Class, then alphabetically by name.
func _sort_units(ids: Array) -> Array:
	var sorted := ids.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool:
		var da := UnitDB.get_def(a)
		var db := UnitDB.get_def(b)
		if int(da["c"]) != int(db["c"]):
			return int(da["c"]) < int(db["c"])
		return str(da["name"]).naturalnocasecmp_to(str(db["name"])) < 0)
	return sorted


## [[movement_type, [ids sorted by Class then name]], ...] in MOVEMENT_ORDER.
func _categorize(ids: Array) -> Array:
	var buckets := {}
	for id: String in ids:
		var key := str(UnitDB.get_def(id)["movement"])
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(id)
	var keys: Array = buckets.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var ia := MOVEMENT_ORDER.find(a)
		var ib := MOVEMENT_ORDER.find(b)
		if ia == -1: ia = 1000
		if ib == -1: ib = 1000
		if ia != ib:
			return ia < ib
		return a < b)
	var result: Array = []
	for key: String in keys:
		result.append([key, _sort_units(buckets[key])])
	return result


func _movement_title(key: String) -> String:
	return key.replace("_", " ").capitalize()
