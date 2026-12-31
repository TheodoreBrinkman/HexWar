extends RefCounted
## The game's controls (issues G4 / G10 / U6): the camera, the battle commands and the battle action hotkeys are InputMap
## actions, so nothing in the game looks at a raw key code, and the Controls tab of the Settings screen can rebind them.
## SettingsManager calls ensure() at startup, then loads the player's saved bindings (import_bindings) over the defaults.
## An action that already exists in the InputMap, for example one added in Project Settings, is left as it is by ensure().
##
## A binding is a text "spec" so it can be stored, compared and shown: "key:<keycode>", "mouse:<button>", "pad:<button>"
## or "axis:<axis>:<+|->" (a stick or trigger pushed one way). Each action has two keyboard / mouse slots and one
## gamepad slot in the Controls tab (slot 0, 1 and 2).

## Camera.
const CAM_UP := &"cam_up"
const CAM_DOWN := &"cam_down"
const CAM_LEFT := &"cam_left"
const CAM_RIGHT := &"cam_right"
const CAM_TURN_LEFT := &"cam_turn_left"
const CAM_TURN_RIGHT := &"cam_turn_right"
const CAM_ZOOM_IN := &"cam_zoom_in"
const CAM_ZOOM_OUT := &"cam_zoom_out"

## Interface and battle commands (the mouse always selects with the left button and turns the camera with the right).
const TOGGLE_LOG := &"toggle_log"
const CONFIRM := &"battle_confirm" ## keeps a facing, ends a path, holds fire
const CANCEL := &"battle_cancel" ## backs out of what is armed; with nothing armed it opens the pause menu
const NEXT_UNIT := &"battle_next_unit"
const UNDO_POINT := &"battle_undo_point" ## takes the last point off a path being drawn (the right mouse button does too)

## Battle action buttons: the action id -> the InputMap action ("battle_" + id). Numbers follow the grid reading order,
## letters are mnemonics (G guard, H hold / do nothing, K knock = strike, B break off).
const ACTION_PREFIX := "battle_"
const BATTLE_ACTION_IDS: Array[String] = [
	"cautious", "patrol", "rapid", "jump", "shoot", "move_shoot", "aimed", "charge",
	"dig_in", "reload", "guard", "nothing", "strike", "breakoff",
]

## Default keyboard keys.
const DEFAULTS := {
	"cam_up": [KEY_W, KEY_UP],
	"cam_down": [KEY_S, KEY_DOWN],
	"cam_left": [KEY_A, KEY_LEFT],
	"cam_right": [KEY_D, KEY_RIGHT],
	"cam_turn_left": [KEY_Q],
	"cam_turn_right": [KEY_E],
	"cam_zoom_in": [KEY_PAGEUP],
	"cam_zoom_out": [KEY_PAGEDOWN],
	"battle_next_unit": [KEY_TAB],
	"battle_confirm": [KEY_ENTER, KEY_SPACE],
	"battle_cancel": [KEY_ESCAPE],
	"battle_undo_point": [KEY_Z],
	"toggle_log": [KEY_L],
	"battle_cautious": [KEY_1],
	"battle_patrol": [KEY_2],
	"battle_rapid": [KEY_3],
	"battle_jump": [KEY_4],
	"battle_shoot": [KEY_5],
	"battle_move_shoot": [KEY_6],
	"battle_aimed": [KEY_7],
	"battle_charge": [KEY_8],
	"battle_dig_in": [KEY_9],
	"battle_reload": [KEY_0],
	"battle_guard": [KEY_G],
	"battle_nothing": [KEY_H],
	"battle_strike": [KEY_K],
	"battle_breakoff": [KEY_B],
}

## Default mouse and gamepad bindings (specs). The action buttons have none on a gamepad until the player picks them.
const OTHER_DEFAULTS := {
	"cam_up": ["axis:1:-"],
	"cam_down": ["axis:1:+"],
	"cam_left": ["axis:0:-"],
	"cam_right": ["axis:0:+"],
	"cam_turn_left": ["pad:9"],
	"cam_turn_right": ["pad:10"],
	"cam_zoom_in": ["mouse:4", "axis:5:+"],
	"cam_zoom_out": ["mouse:5", "axis:4:+"],
	"battle_next_unit": ["pad:3"],
	"battle_confirm": ["pad:0"],
	"battle_cancel": ["pad:1"],
	"battle_undo_point": ["pad:2"],
	"toggle_log": ["pad:4"],
}

## The Controls tab: [group title, [actions]].
const GROUPS := [
	["Camera", ["cam_up", "cam_down", "cam_left", "cam_right", "cam_turn_left", "cam_turn_right", "cam_zoom_in", "cam_zoom_out"]],
	["Battle commands", ["battle_next_unit", "battle_confirm", "battle_cancel", "battle_undo_point", "toggle_log"]],
	["Action buttons", ["battle_cautious", "battle_patrol", "battle_rapid", "battle_jump", "battle_shoot", "battle_move_shoot", "battle_aimed",
		"battle_charge", "battle_dig_in", "battle_reload", "battle_guard", "battle_nothing", "battle_strike", "battle_breakoff"]],
]

const LABELS := {
	"cam_up": "Camera forward", "cam_down": "Camera back", "cam_left": "Camera left", "cam_right": "Camera right",
	"cam_turn_left": "Turn camera left", "cam_turn_right": "Turn camera right", "cam_zoom_in": "Zoom in", "cam_zoom_out": "Zoom out",
	"battle_next_unit": "Next ready element", "battle_confirm": "Confirm (keep facing, end path, hold fire)",
	"battle_cancel": "Cancel / pause menu", "battle_undo_point": "Undo last path point", "toggle_log": "Show or hide the battle log",
	"battle_cautious": "Cautious move", "battle_patrol": "Patrol move", "battle_rapid": "Rapid move", "battle_jump": "Jump",
	"battle_shoot": "Shoot", "battle_move_shoot": "Move and shoot", "battle_aimed": "Aimed shot", "battle_charge": "Charge",
	"battle_dig_in": "Dig in", "battle_reload": "Reload", "battle_guard": "Guard", "battle_nothing": "Do nothing",
	"battle_strike": "Strike", "battle_breakoff": "Break off",
}

const KB_SLOTS := 2 ## keyboard / mouse slots per action; the gamepad slot comes after them
const PAD_SLOT := 2
const _PAD_BUTTONS := ["A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "LB", "RB", "D-pad up", "D-pad down", "D-pad left", "D-pad right"]
const _MOUSE_BUTTONS := {3: "Middle click", 4: "Wheel up", 5: "Wheel down", 6: "Wheel left", 7: "Wheel right", 8: "Mouse back", 9: "Mouse forward"}
const _AXES := {0: ["Left stick left", "Left stick right"], 1: ["Left stick up", "Left stick down"], 2: ["Right stick left", "Right stick right"],
	3: ["Right stick up", "Right stick down"], 4: ["Left trigger", "Left trigger"], 5: ["Right trigger", "Right trigger"]}


## Registers every default action that the InputMap does not have yet.
static func ensure() -> void:
	for action: String in DEFAULTS:
		if not InputMap.has_action(action):
			set_specs(action, default_specs(action))


# --- Reading input -----------------------------------------------------------------
## The InputMap action of a battle action button ("jump" -> "battle_jump").
static func battle_action(id: String) -> StringName:
	return StringName(ACTION_PREFIX + id)


## Which battle action button (id) the event presses, or "" for none.
static func battle_action_of(event: InputEvent) -> String:
	for id: String in BATTLE_ACTION_IDS:
		if event.is_action_pressed(battle_action(id), false, true):
			return id
	return ""


## Camera pan as a vector (x: right, y: back/down the screen).
static func pan_vector() -> Vector2:
	return Input.get_vector(CAM_LEFT, CAM_RIGHT, CAM_UP, CAM_DOWN)


## Camera turn: +1 turning left, -1 turning right.
static func turn_axis() -> float:
	return Input.get_axis(CAM_TURN_RIGHT, CAM_TURN_LEFT)


## The first keyboard / mouse binding shown as text, e.g. "5", "G" or "Wheel up" ("" when it has none).
static func key_label(action: StringName) -> String:
	for spec in specs_of(String(action)):
		if not is_pad(spec):
			return describe(spec)
	return ""


# --- Bindings as specs ---------------------------------------------------------------
static func all_actions() -> Array[String]:
	var out: Array[String] = []
	for action: String in DEFAULTS:
		out.append(action)
	return out


static func label_of(action: String) -> String:
	return LABELS.get(action, action)


## The specs an action starts with.
static func default_specs(action: String) -> Array[String]:
	var out: Array[String] = []
	for keycode: int in DEFAULTS.get(action, []):
		out.append("key:%d" % keycode)
	for spec: String in OTHER_DEFAULTS.get(action, []):
		out.append(spec)
	return out


## The specs an action has now (keyboard / mouse first, then gamepad).
static func specs_of(action: String) -> Array[String]:
	var kb: Array[String] = []
	var pad: Array[String] = []
	if InputMap.has_action(action):
		for event in InputMap.action_get_events(action):
			var spec := spec_of(event)
			if spec == "":
				continue
			if is_pad(spec):
				pad.append(spec)
			else:
				kb.append(spec)
	return kb + pad


static func is_pad(spec: String) -> bool:
	return spec.begins_with("pad:") or spec.begins_with("axis:")


static func is_default(action: String) -> bool:
	return specs_of(action) == default_specs(action)


## The spec of an input event, or "" for one the controls do not support.
static func spec_of(event: InputEvent) -> String:
	var key := event as InputEventKey
	if key != null:
		var code: Key = key.keycode if key.keycode != KEY_NONE else key.physical_keycode
		return "key:%d" % code if code != KEY_NONE else ""
	var mouse := event as InputEventMouseButton
	if mouse != null:
		return "mouse:%d" % mouse.button_index
	var pad := event as InputEventJoypadButton
	if pad != null:
		return "pad:%d" % pad.button_index
	var axis := event as InputEventJoypadMotion
	if axis != null and absf(axis.axis_value) > 0.0:
		return "axis:%d:%s" % [axis.axis, "+" if axis.axis_value > 0.0 else "-"]
	return ""


## The input event for a spec, or null when the text is not a valid spec.
static func event_of(spec: String) -> InputEvent:
	var parts := spec.split(":")
	if parts.size() < 2 or not parts[1].is_valid_int():
		return null
	var number := int(parts[1])
	match parts[0]:
		"key":
			if number <= 0:
				return null
			var key := InputEventKey.new()
			key.keycode = number as Key
			return key
		"mouse":
			if number < 1 or number > 9:
				return null
			var mouse := InputEventMouseButton.new()
			mouse.button_index = number as MouseButton
			return mouse
		"pad":
			if number < 0 or number > 20:
				return null
			var pad := InputEventJoypadButton.new()
			pad.button_index = number as JoyButton
			return pad
		"axis":
			if parts.size() != 3 or number < 0 or number > 5 or (parts[2] != "+" and parts[2] != "-"):
				return null
			var motion := InputEventJoypadMotion.new()
			motion.axis = number as JoyAxis
			motion.axis_value = 1.0 if parts[2] == "+" else -1.0
			return motion
	return null


## A spec as text for the player: "W", "Wheel up", "A", "Left stick up".
static func describe(spec: String) -> String:
	var parts := spec.split(":")
	if parts.size() < 2 or not parts[1].is_valid_int():
		return ""
	var number := int(parts[1])
	match parts[0]:
		"key":
			return OS.get_keycode_string(number as Key)
		"mouse":
			return _MOUSE_BUTTONS.get(number, "Mouse %d" % number)
		"pad":
			return "Pad " + (_PAD_BUTTONS[number] if number >= 0 and number < _PAD_BUTTONS.size() else str(number))
		"axis":
			if _AXES.has(number) and parts.size() == 3:
				return _AXES[number][1 if parts[2] == "+" else 0]
	return spec


# --- Changing bindings ----------------------------------------------------------------
## Replaces an action's events with `specs` (invalid ones are skipped).
static func set_specs(action: String, specs: Array[String]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	for spec in specs:
		var event := event_of(spec)
		if event != null:
			InputMap.action_add_event(action, event)


## Which other actions already use `spec`.
static func owners(spec: String, except_action := "") -> Array[String]:
	var out: Array[String] = []
	for action in all_actions():
		if action != except_action and specs_of(action).has(spec):
			out.append(action)
	return out


## Puts `spec` ("" clears) in slot 0 / 1 (keyboard or mouse) or 2 (gamepad) of an action. An action that had the same
## input loses it (one input does one thing); the labels of those actions are returned so the screen can say so.
static func assign(action: String, slot: int, spec: String) -> Array[String]:
	var moved: Array[String] = []
	if spec != "":
		for other in owners(spec, action):
			var left := specs_of(other)
			left.erase(spec)
			set_specs(other, left)
			moved.append(label_of(other))
	var kb: Array[String] = []
	var pad: Array[String] = []
	for current in specs_of(action):
		(pad if is_pad(current) else kb).append(current)
	if slot >= PAD_SLOT:
		pad = [] as Array[String]
		if spec != "":
			pad.append(spec)
	else:
		var rebuilt: Array[String] = []
		for i in maxi(kb.size(), slot + 1):
			var current := kb[i] if i < kb.size() else ""
			if i == slot:
				current = spec
			elif spec != "" and current == spec:
				current = ""
			if current != "":
				rebuilt.append(current)
		kb = rebuilt
	set_specs(action, kb + pad)
	return moved


## Puts an action back to its default bindings.
static func reset(action: String) -> void:
	set_specs(action, default_specs(action))


## Puts an action back to its defaults even when another action has taken one of them: the other loses it. Returns the
## labels of the actions that lost an input.
static func reset_action(action: String) -> Array[String]:
	var moved: Array[String] = []
	for spec in default_specs(action):
		for other in owners(spec, action):
			var left := specs_of(other)
			left.erase(spec)
			set_specs(other, left)
			if not moved.has(label_of(other)):
				moved.append(label_of(other))
	reset(action)
	return moved


static func reset_all() -> void:
	for action in all_actions():
		reset(action)


## {action: [specs]} for every control, for saving and for the Settings screen's Revert.
static func export_bindings() -> Dictionary:
	var out := {}
	for action in all_actions():
		out[action] = specs_of(action)
	return out


## Applies a saved {action: [specs]}. An action missing from it (a control added after it was saved) gets its defaults.
static func import_bindings(saved: Dictionary) -> void:
	for action in all_actions():
		if saved.has(action) and saved[action] is Array:
			var specs: Array[String] = []
			for spec in saved[action]:
				if spec is String and event_of(spec) != null and not specs.has(spec):
					specs.append(spec)
			set_specs(action, specs)
		else:
			reset(action)
