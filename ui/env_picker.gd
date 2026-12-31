class_name EnvPicker
extends HFlowContainer
## Picks the optional environmental conditions (up to BattleEnv.MAX_CONDITIONS), the atmosphere and the gravity of a
## battle (rulebook p.75-77). value() is the BattleEnv.encode() string stored in SceneRouter.setup.environment / lobby rules.
## The controls are in env_picker.tscn: instance it in a scene, or make one in code with EnvPicker.create().

signal changed

const SCENE_PATH := "res://ui/env_picker.tscn" # loaded lazily: preloading would be a cyclic reference (the scene uses this script)

@onready var conditions_field: LabelledField = %ConditionsField
@onready var conditions_button: MenuButton = %ConditionsButton
@onready var atmosphere_option: OptionButton = %AtmosphereOption
@onready var gravity_option: OptionButton = %GravityOption

var _building := false
var _pending_value := "" # set_value() called before the picker was in the tree
var _has_pending := false


static func create() -> EnvPicker:
	return (load(SCENE_PATH) as PackedScene).instantiate() as EnvPicker


func _ready() -> void:
	conditions_field.caption = "Conditions (max %d)" % BattleEnv.MAX_CONDITIONS
	var popup := conditions_button.get_popup()
	popup.hide_on_checkable_item_selection = false
	for i in BattleEnv.CONDITION_IDS.size():
		var id := BattleEnv.CONDITION_IDS[i]
		popup.add_check_item(BattleEnv.CONDITIONS[id]["label"], i)
		popup.set_item_tooltip(i, BattleEnv.CONDITIONS[id]["text"])
	popup.id_pressed.connect(_on_condition_toggled)

	atmosphere_option.add_item("Earth-like")
	for id in BattleEnv.ATMOSPHERE_IDS:
		atmosphere_option.add_item(BattleEnv.ATMOSPHERES[id]["label"])
	atmosphere_option.item_selected.connect(func(_i: int) -> void: _emit())

	gravity_option.add_item("Normal")
	for id in BattleEnv.GRAVITY_IDS:
		gravity_option.add_item(BattleEnv.GRAVITIES[id]["label"])
	gravity_option.item_selected.connect(func(_i: int) -> void: _emit())
	_update_text()
	if _has_pending:
		set_value(_pending_value)


func value() -> String:
	return BattleEnv.encode(_config())


func set_value(text: String) -> void:
	if not is_node_ready():
		_pending_value = text
		_has_pending = true
		return
	var config := BattleEnv.decode(text)
	_building = true
	var popup := conditions_button.get_popup()
	for i in BattleEnv.CONDITION_IDS.size():
		popup.set_item_checked(i, config["conditions"].has(BattleEnv.CONDITION_IDS[i]))
	atmosphere_option.select(BattleEnv.ATMOSPHERE_IDS.find(config["atmosphere"]) + 1)
	gravity_option.select(BattleEnv.GRAVITY_IDS.find(config["gravity"]) + 1)
	_building = false
	_update_text()


func _config() -> Dictionary:
	var list: Array = []
	var popup := conditions_button.get_popup()
	for i in BattleEnv.CONDITION_IDS.size():
		if popup.is_item_checked(i):
			list.append(BattleEnv.CONDITION_IDS[i])
	var atmo_at := atmosphere_option.selected - 1
	var grav_at := gravity_option.selected - 1
	return {
		"conditions": list,
		"atmosphere": BattleEnv.ATMOSPHERE_IDS[atmo_at] if atmo_at >= 0 else "",
		"gravity": BattleEnv.GRAVITY_IDS[grav_at] if grav_at >= 0 else "",
	}


func _on_condition_toggled(id: int) -> void:
	var popup := conditions_button.get_popup()
	var index := popup.get_item_index(id)
	var on := not popup.is_item_checked(index)
	if on and (_config()["conditions"] as Array).size() >= BattleEnv.MAX_CONDITIONS:
		return
	popup.set_item_checked(index, on)
	_emit()


func _emit() -> void:
	_update_text()
	if not _building:
		changed.emit()


func _update_text() -> void:
	var count := (_config()["conditions"] as Array).size()
	conditions_button.text = "None" if count == 0 else "%d selected" % count
