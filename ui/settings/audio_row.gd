class_name AudioRow
extends HBoxContainer
## One audio channel: name, volume slider, percent and a Test button. AudioPanel instances audio_row.tscn once
## per bus and calls setup(). Changes apply live through SettingsManager.

@onready var name_label: Label = %NameLabel
@onready var slider: HSlider = %Slider
@onready var value_label: Label = %ValueLabel
@onready var test_button: Button = %TestButton

var bus_name := ""


## Call after the row is in the tree.
func setup(bus: String) -> void:
	bus_name = bus
	tooltip_text = SettingsManager.BUS_HINTS.get(bus, "")
	slider.tooltip_text = tooltip_text
	name_label.text = SettingsManager.BUS_LABELS.get(bus, bus)
	if bus == "Master":
		name_label.theme_type_variation = &"AccentLabel"
	refresh()
	slider.value_changed.connect(_on_slider_changed)
	if SoundFX.preview_sound_for(bus) != "":
		test_button.pressed.connect(func() -> void: SoundFX.preview(self, bus_name))
	else:
		test_button.disabled = true # nothing plays on this channel yet
		test_button.tooltip_text = "No sounds use this channel yet."


## Shows the channel's current volume without changing it.
func refresh() -> void:
	var value := SettingsManager.get_volume(bus_name)
	slider.set_value_no_signal(value)
	value_label.text = _percent(value)


func _on_slider_changed(value: float) -> void:
	SettingsManager.set_volume(bus_name, value)
	value_label.text = _percent(value)


func _percent(value: float) -> String:
	return "%d%%" % roundi(value * 100.0)
