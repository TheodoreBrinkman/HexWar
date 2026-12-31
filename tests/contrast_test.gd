extends GdUnitTestSuite
## Colour contrast of the theme (U7): every text colour the theme sets reaches the WCAG AA ratio (4.5 : 1) against the
## background it is drawn on, and button borders reach 3 : 1. A translucent panel is measured over a bright backdrop (light
## terrain or snow in the 3D view behind it), and a translucent button over that panel. Disabled text is exempt (WCAG).

const THEME_PATH := "res://ui/theme/hexwar_theme.tres"
const BACKDROP := Color(0.75, 0.75, 0.75)
const TEXT_RATIO := 4.5
const BORDER_RATIO := 3.0

var _theme: Theme


func before_test() -> void:
	_theme = load(THEME_PATH) as Theme


## WCAG relative luminance of an sRGB colour.
static func luminance(color: Color) -> float:
	var linear: Array[float] = []
	for channel: float in [color.r, color.g, color.b]:
		linear.append(channel / 12.92 if channel <= 0.04045 else pow((channel + 0.055) / 1.055, 2.4))
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


## WCAG contrast ratio (1 to 21) of two opaque colours.
static func ratio(a: Color, b: Color) -> float:
	var la := luminance(a)
	var lb := luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


## `top` drawn over the opaque `under`.
static func over(top: Color, under: Color) -> Color:
	return Color(top.r * top.a + under.r * (1.0 - top.a), top.g * top.a + under.g * (1.0 - top.a), top.b * top.a + under.b * (1.0 - top.a), 1.0)


func _bg(type: String, style: String, under: Color) -> Color:
	return over((_theme.get_stylebox(style, type) as StyleBoxFlat).bg_color, under)


func _border(type: String, style: String) -> Color:
	return (_theme.get_stylebox(style, type) as StyleBoxFlat).border_color


func _panel() -> Color:
	return _bg("PanelContainer", "panel", BACKDROP)


func _hud_panel() -> Color:
	return _bg("HudPanel", "panel", BACKDROP)


func _check(label: String, fg: Color, bg: Color, needed: float, failures: PackedStringArray) -> void:
	var got := ratio(fg, bg)
	if got < needed:
		failures.append("%s: %.2f : 1 (needs %.1f)" % [label, got, needed])


func test_the_ratio_function_matches_known_values() -> void:
	assert_float(ratio(Color.BLACK, Color.WHITE)).is_equal_approx(21.0, 0.01)
	assert_float(ratio(Color.WHITE, Color.WHITE)).is_equal_approx(1.0, 0.001)
	assert_float(ratio(Color(0.46667, 0.46667, 0.46667), Color.WHITE)).is_equal_approx(4.48, 0.05) # #777 on white
	assert_float(over(Color(0, 0, 0, 0.5), Color.WHITE).r).is_equal_approx(0.5, 0.001)


func test_labels_reach_the_text_ratio_on_their_panels() -> void:
	var failures: PackedStringArray = []
	for panel_name: String in ["PanelContainer", "HudPanel"]:
		var bg := _panel() if panel_name == "PanelContainer" else _hud_panel()
		for type: String in ["Label", "AccentLabel", "HeadingLabel", "SubheadingLabel", "TitleLabel", "CaptionLabel", "HintLabel", "MutedLabel", "SubtitleLabel"]:
			_check("%s on %s" % [type, panel_name], _theme.get_color("font_color", type), bg, TEXT_RATIO, failures)
	assert_array(failures).override_failure_message("low-contrast labels:\n" + "\n".join(failures)).is_empty()


func test_the_version_label_is_readable_on_black() -> void:
	var failures: PackedStringArray = []
	_check("VersionLabel on black", _theme.get_color("font_color", "VersionLabel"), Color.BLACK, TEXT_RATIO, failures)
	assert_array(failures).override_failure_message("\n".join(failures)).is_empty()


func test_buttons_reach_the_text_ratio_in_every_state() -> void:
	var failures: PackedStringArray = []
	var panel := _panel()
	var states := {
		"font_color": "normal", "font_hover_color": "hover", "font_focus_color": "focus", "font_pressed_color": "pressed",
	}
	for type: String in ["Button", "ActionButton", "HudButton", "SlimButton"]:
		for color_name: String in states:
			var style: String = states[color_name]
			var fg := _theme.get_color(color_name, "Button") # the variations inherit Button's text colours
			_check("%s %s" % [type, style], fg, _bg(type if type != "Button" else "Button", style, panel), TEXT_RATIO, failures)
	assert_array(failures).override_failure_message("low-contrast buttons:\n" + "\n".join(failures)).is_empty()


func test_tabs_and_popup_menus_reach_the_text_ratio() -> void:
	var failures: PackedStringArray = []
	var panel := _panel()
	_check("tab selected", _theme.get_color("font_selected_color", "TabContainer"), _bg("TabContainer", "tab_selected", panel), TEXT_RATIO, failures)
	_check("tab unselected", _theme.get_color("font_unselected_color", "TabContainer"), _bg("TabContainer", "tab_unselected", panel), TEXT_RATIO, failures)
	_check("tab hovered", _theme.get_color("font_hovered_color", "TabContainer"), _bg("TabContainer", "tab_hovered", panel), TEXT_RATIO, failures)
	var popup := _bg("PopupMenu", "panel", BACKDROP)
	_check("popup item", _theme.get_color("font_color", "PopupMenu"), popup, TEXT_RATIO, failures)
	_check("popup item hovered", _theme.get_color("font_hover_color", "PopupMenu"), _bg("PopupMenu", "hover", popup), TEXT_RATIO, failures)
	assert_array(failures).override_failure_message("low-contrast tabs or menus:\n" + "\n".join(failures)).is_empty()


func test_button_edges_stand_out_from_the_panel() -> void:
	var failures: PackedStringArray = []
	var panel := _panel()
	for type: String in ["Button", "ActionButton", "HudButton", "SlimButton"]:
		for style: String in ["normal", "hover", "pressed"]:
			_check("%s %s border" % [type, style], _border(type, style), panel, BORDER_RATIO, failures)
	assert_array(failures).override_failure_message("button borders that blend into the panel:\n" + "\n".join(failures)).is_empty()
