extends Control
## Quick Play setup: pick the map, the number of players (2-6) and the rules for building forces
## (minimum / maximum number of elements, total Class budget), then give each player a faction and
## build their force with a ForceEditor. A faction adds its own units to the player's choices on top
## of the generic ones. Start is only possible when every force is within the agreed limits.
## The controls are all in quick_play.tscn; the ForceEditors (one per player) are added to ForceBox.

# Remembered between visits to this screen.
static var _players := 2
static var _budget := GameSetup.DEFAULT_BUDGET
static var _min_elements := GameSetup.DEFAULT_MIN_ELEMENTS
static var _max_elements := GameSetup.DEFAULT_MAX_ELEMENTS
static var _forces: Array = [] # per player: Array of unit ids
static var _factions: Array = [] # per player: faction key, "" = none
static var _field_layout: Dictionary = {} # the height-map table chosen (remembered between visits); {} = a demo table
static var _map_kind := "" # this screen's choice of battlefield (remembered between visits); "" = follow the setting

@onready var _shape_option: OptionButton = %ShapeOption
@onready var _biome_option: OptionButton = %BiomeOption
@onready var _env_picker: EnvPicker = %EnvPicker
@onready var _player_spin: SpinBox = %PlayerSpin
@onready var _budget_spin: SpinBox = %BudgetSpin
@onready var _min_spin: SpinBox = %MinSpin
@onready var _max_spin: SpinBox = %MaxSpin
@onready var _field_check: CheckBox = %FieldCheck
@onready var _field_edit_button: Button = %FieldEditButton
@onready var _force_box: HFlowContainer = %ForceBox
@onready var _status: Label = %StatusLabel
@onready var _back_button: Button = %BackButton
@onready var _auto_fill_button: Button = %AutoFillButton
@onready var _start_button: Button = %StartButton

var _rng := RandomNumberGenerator.new()
var _editors: Array[ForceEditor] = []
var _field_editor: FieldEditor
var _building := false # true while the controls are being filled in (ignore their signals)


func _ready() -> void:
	_rng.randomize()
	_building = true
	_fill_options()
	_player_spin.min_value = GameSetup.MIN_PLAYERS
	_player_spin.max_value = GameSetup.MAX_PLAYERS
	_player_spin.value = _players
	_budget_spin.value = _budget
	_min_spin.value = _min_elements
	_max_spin.value = _max_elements
	_shape_option.select(maxi(GameSetup.SHAPES.find(SceneRouter.setup.shape), 0))
	_biome_option.select(maxi(Biome.IDS.find(SceneRouter.setup.biome), 0))
	_env_picker.set_value(SceneRouter.setup.environment)
	_map_kind = "" # each visit starts from the configured battlefield (Settings > Gameplay)
	_show_field()
	_building = false
	_connect_signals()
	while _factions.size() < _players:
		_factions.append("")
	if _forces.size() != _players:
		_fill_all()
	_rebuild_forces()
	_back_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back()


func _fill_options() -> void:
	for shape: String in GameSetup.SHAPES:
		_shape_option.add_item(GameSetup.SHAPE_LABELS[shape])
	for id: String in Biome.IDS:
		_biome_option.add_item(Biome.LABELS[id])


func _connect_signals() -> void:
	_shape_option.item_selected.connect(func(i: int) -> void: SceneRouter.setup.shape = GameSetup.SHAPES[i])
	_biome_option.item_selected.connect(func(i: int) -> void: SceneRouter.setup.biome = Biome.IDS[i])
	_env_picker.changed.connect(func() -> void: SceneRouter.setup.environment = _env_picker.value())
	_field_check.toggled.connect(_on_field_toggled)
	_field_edit_button.pressed.connect(_open_field_editor)
	_player_spin.value_changed.connect(_on_players_changed)
	_budget_spin.value_changed.connect(_on_rules_changed)
	_min_spin.value_changed.connect(_on_rules_changed)
	_max_spin.value_changed.connect(_on_rules_changed)
	_back_button.pressed.connect(_on_back)
	_auto_fill_button.pressed.connect(_on_auto_fill)
	_start_button.pressed.connect(_on_start)


# --- Forces -----------------------------------------------------------------------------
## One ForceEditor per player.
func _rebuild_forces() -> void:
	for child in _force_box.get_children():
		_force_box.remove_child(child)
		child.queue_free()
	_editors.clear()
	for p in _players:
		var editor := ForceEditor.create()
		editor.set_rules(_budget, _min_elements, _max_elements)
		editor.setup(p, _factions[p], _forces[p])
		editor.changed.connect(_on_editor_changed.bind(p, editor))
		_force_box.add_child(editor)
		_editors.append(editor)
	_update_status()


func _on_editor_changed(p: int, editor: ForceEditor) -> void:
	_factions[p] = editor.faction
	_forces[p] = editor.force.duplicate()
	_update_status()


func _update_status() -> void:
	var problems: PackedStringArray = []
	for p in _players:
		var problem := ForceEditor.problem_for(_factions[p], _forces[p], _budget, _min_elements, _max_elements)
		if problem != "":
			problems.append("Player %d %s" % [p + 1, problem])
	_start_button.disabled = not problems.is_empty()
	_status.text = "Ready to fight." if problems.is_empty() else "  ".join(problems)


func _fill_all() -> void:
	_forces = []
	for p in _players:
		_forces.append(ForceEditor.random_force(_factions[p], _budget, _max_elements, _rng))


func _on_auto_fill() -> void:
	_fill_all()
	_rebuild_forces()


func _on_players_changed(value: float) -> void:
	if _building:
		return
	_players = int(value)
	while _factions.size() < _players:
		_factions.append("")
	while _forces.size() < _players:
		_forces.append(ForceEditor.random_force(_factions[_forces.size()], _budget, _max_elements, _rng))
	while _forces.size() > _players:
		_forces.pop_back()
	_rebuild_forces()


func _on_rules_changed(_value: float) -> void:
	if _building:
		return
	_budget = int(_budget_spin.value)
	_min_elements = int(_min_spin.value)
	_max_elements = maxi(int(_max_spin.value), _min_elements)
	if int(_max_spin.value) != _max_elements:
		_building = true
		_max_spin.value = _max_elements
		_building = false
	_rebuild_forces()


## The height-map table: switch it on to open the editor; the hex battlefield and terrain controls then don't apply.
func _show_field() -> void:
	var table := _kind() == MapKind.TABLE
	_field_check.set_pressed_no_signal(table)
	_field_edit_button.disabled = not table
	_field_check.text = "Height-map table" if _field_layout.is_empty() else "Height-map table (%s, %d pieces)" % [str(_field_layout.get("preset", "flat")).capitalize(), (_field_layout.get("pieces", []) as Array).size()]
	_shape_option.disabled = table
	_biome_option.disabled = table


## The battlefield for this game: the choice made here, else the configured one (Settings > Gameplay).
func _kind() -> String:
	return _map_kind if MapKind.is_valid(_map_kind) else MapKind.configured()


func _on_field_toggled(on: bool) -> void:
	if _building:
		return
	_map_kind = MapKind.TABLE if on else MapKind.HEX
	_show_field()
	if on:
		_open_field_editor()


func _open_field_editor() -> void:
	if _field_editor != null:
		return
	_field_editor = FieldEditor.create()
	add_child(_field_editor)
	_field_editor.open(_field_layout)
	_field_editor.finished.connect(func(layout: Dictionary, accepted: bool) -> void:
		_field_editor.queue_free()
		_field_editor = null
		if accepted:
			_field_layout = layout
		_show_field())


func _on_start() -> void:
	var kind := _kind()
	SceneRouter.setup.map_kind = kind
	SceneRouter.setup.field_layout = _field_layout.duplicate(true) if kind == MapKind.TABLE else {}
	SceneRouter.setup.shape = GameSetup.SHAPES[_shape_option.selected]
	SceneRouter.setup.biome = Biome.IDS[_biome_option.selected]
	SceneRouter.setup.environment = _env_picker.value()
	SceneRouter.setup.forces = _forces.duplicate(true)
	SceneRouter.setup.player_factions = _factions.slice(0, _players)
	SceneRouter.setup.player_names = [] # a local game: no named people
	SceneRouter.go_to(MapKind.battle_scene(kind))


func _on_back() -> void:
	SceneRouter.go_to(SceneRouter.MAIN_MENU)
