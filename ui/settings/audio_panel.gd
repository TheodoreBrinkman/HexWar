class_name AudioPanel
extends VBoxContainer
## Volume sliders for every audio channel (SettingsManager.BUS_NAMES): Master first, then each channel with a
## Test button where there is a sound to play. Changes apply live; whoever shows the panel saves them
## (SettingsManager.save_settings()) when it closes. Used by the Settings screen and the in-battle audio window.
## Make one with AudioPanel.create(); the rows are audio_row.tscn instances.

const SCENE_PATH := "res://ui/settings/audio_panel.tscn" # loaded lazily: preloading would be a cyclic reference
const ROW_SCENE: PackedScene = preload("res://ui/settings/audio_row.tscn")

@onready var rows: VBoxContainer = %Rows
@onready var reset_button: Button = %ResetButton

var _rows: Array[AudioRow] = []


static func create() -> AudioPanel:
	return (load(SCENE_PATH) as PackedScene).instantiate() as AudioPanel


func _ready() -> void:
	SoundFX.warm_up() # so the Test buttons are instant
	for bus_name in SettingsManager.BUS_NAMES:
		var row := ROW_SCENE.instantiate() as AudioRow
		rows.add_child(row)
		row.setup(bus_name)
		_rows.append(row)
		if bus_name == "Master":
			rows.add_child(HSeparator.new())
	reset_button.pressed.connect(_on_reset)


## Shows the current SettingsManager volumes in every row (after the settings were reverted).
func refresh() -> void:
	for row in _rows:
		row.refresh()


func _on_reset() -> void:
	SettingsManager.reset_audio()
	for row in _rows:
		row.refresh()
