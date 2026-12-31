extends RefCounted
## Mouse and keyboard handling for the height-map battle: what a click means in each phase (select, draw a path, pick a
## target, set a facing), the path editing keys, camera drag / zoom hand-off and the hover read-out. The state it changes
## (phase, armed action, path...) stays on the battle, which draws it and acts on it.

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const FieldMoveRules = preload("res://game/field/field_move_rules.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")
const GameInput = preload("res://game/input/game_input.gd") # the rebindable controls

const PICK_RADIUS := 14.0 # meters around a click that select an element
const MAX_NET_POINTS := 15 # corners of a path in a network game (a decision carries at most 16 values)

var b: Node3D # the FieldBattle
var map: FieldMap:
	get: return b.map
var units: Array:
	get: return b.units
var ui: BattleUI:
	get: return b.ui
var _right_dragged := false
var _hover_name := "\u0000" # what the hover label shows now (never equal to a real name before the first hover)
var _hover_text := ""


func _init(battle: Node3D) -> void:
	b = battle


func unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(GameInput.CAM_ZOOM_IN):
		b._rig.zoom_in()
		return
	if event.is_action_pressed(GameInput.CAM_ZOOM_OUT):
		b._rig.zoom_out()
		return
	if event is InputEventMouseButton:
		if event.pressed:
			match event.button_index:
				MOUSE_BUTTON_LEFT:
					on_click(map.pick(b.camera, event.position))
				MOUSE_BUTTON_RIGHT:
					_right_dragged = false
		elif event.button_index == MOUSE_BUTTON_RIGHT and not _right_dragged:
			undo_point() # a right click (not a camera drag) takes the last path point back
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_right_dragged = true
			b._rig.orbit(event.relative)
		else:
			update_hover(map.pick(b.camera, event.position))
	elif (event is InputEventKey or event is InputEventJoypadButton) and event.is_pressed() and not event.is_echo():
		# The rebindable battle commands (GameInput): confirm (Enter / Space), cancel (Esc), next element (Tab).
		var confirm: bool = event.is_action_pressed(GameInput.CONFIRM)
		var cancel: bool = event.is_action_pressed(GameInput.CANCEL)
		match b._phase:
			TurnPhase.Phase.PICK_FACING:
				if confirm or cancel:
					b._submit_facing("restore" if cancel else "keep")
					return
			TurnPhase.Phase.PICK_SHOT:
				if confirm or cancel:
					b._submit_target(null) # hold fire
					return
			TurnPhase.Phase.PICK_PATH:
				if confirm:
					confirm_path()
					return
				if event.is_action_pressed(GameInput.UNDO_POINT):
					undo_point()
					return
		if event.is_action_pressed(GameInput.NEXT_UNIT):
			b._select_next_ready()
		elif cancel:
			if b.action != "" and not b.busy:
				b.action = ""
				b._arm()
			else:
				ui.show_pause_menu()


## The ground read-out under the mouse. Mouse motion arrives many times a frame, so the label is only touched when
## its words change.
func update_hover(hit: Vector3) -> void:
	if hit == FieldMap.NO_HIT:
		_show_hover("", "")
		return
	var text := "Height %.1f m   Slope %d degrees" % [hit.y, int(round(map.field.slope_deg_at(hit.x, hit.z)))]
	var name := "Open ground"
	var index := map.piece_at(Vector2(hit.x, hit.z))
	var painted := map.painted_at(Vector2(hit.x, hit.z))
	if index >= 0:
		name = str(map.piece_data(index)["name"])
	elif painted != "":
		name = str(FieldPieces.piece(painted)["name"])
	_show_hover(name, text)


func _show_hover(name: String, text: String) -> void:
	if name == _hover_name and text == _hover_text:
		return
	_hover_name = name
	_hover_text = text
	ui.show_tile(name, text)


func unit_near(xz: Vector2, own_team: bool) -> Unit:
	var best: Unit = null
	var best_distance := PICK_RADIUS
	for unit: Unit in units:
		if unit.is_destroyed():
			continue
		if own_team and unit.team != b.active_team:
			continue
		if not own_team and unit.team == b.active_team:
			continue
		var d: float = b._xz(unit).distance_to(xz)
		if d < best_distance:
			best = unit
			best_distance = d
	return best


func on_click(hit: Vector3) -> void:
	if hit == FieldMap.NO_HIT or b.game_over:
		return
	var xz := Vector2(hit.x, hit.z)
	if b.busy and b._phase != TurnPhase.Phase.PICK_FACING and b._phase != TurnPhase.Phase.PICK_SHOT:
		return # an animation or dice prompt is running; only the two mid-action waits take clicks
	match b._phase:
		TurnPhase.Phase.PICK_FACING:
			b._submit_facing("turn", xz)
		TurnPhase.Phase.PICK_SHOT:
			var shot_target := unit_near(xz, false)
			if shot_target == null:
				return
			var shot_check := FieldTargeting.assess(map, b.acting, shot_target)
			if not shot_check["ok"]:
				ui.warn("%s: %s." % [shot_target.display_name, str(shot_check["reason"])])
				return
			b._submit_target(shot_target)
		TurnPhase.Phase.PICK_PATH:
			add_path_point(xz)
		TurnPhase.Phase.PICK_TARGET:
			var target := unit_near(xz, false)
			if target == null:
				return
			if b.action == "charge":
				if b._combat.charge_plan(b.selected, target).is_empty():
					ui.warn("%s can't be charged (out of sight, too far, or the way is blocked)." % target.display_name)
					return
				b._commit(b.selected, "charge", target)
			else:
				var assess := FieldTargeting.assess(map, b.selected, target)
				if not assess["ok"]:
					ui.warn("%s: %s." % [target.display_name, str(assess["reason"])])
					return
				b._commit(b.selected, b.action, target)
		_:
			var unit := unit_near(xz, true)
			if unit != null and b.acting == null and not unit.is_out():
				b._select(unit)


func add_path_point(xz: Vector2) -> void:
	xz = FieldMoveRules.snap(xz) # on the 0.1 m grid decisions travel in: the path walked is exactly the path checked
	if (b.action == "rapid" or b.action == "jump") and b.path.points.size() >= 2:
		b.path.undo() # a Rapid move or a jump is one straight line: the new click replaces its end
	if Net.is_online() and b.path.points.size() > MAX_NET_POINTS:
		b._message = "Too many corners for a network game (at most %d)." % MAX_NET_POINTS
	else:
		b._message = b.path.add_point(xz)
		# Longer than the move allows, to the metre? Cut the click back to where the allowance runs out.
		if b._message == "" and FieldMoveRules.too_long(b.path, b.action, b.selected):
			b._message = FieldMoveRules.shorten_last_segment(b.path, b.action, b.selected)
	if b._message != "":
		ui.warn(b._message) # stays on screen (and in the log) until the next click
	b._refresh_ui()


func undo_point() -> void:
	if b._phase != TurnPhase.Phase.PICK_PATH or b.path == null or b.path.points.size() <= 1 or b.busy:
		return
	b.path.undo()
	b._message = ""
	b._refresh_ui()


func confirm_path() -> void:
	if b.busy or b.path == null or b.selected == null:
		return
	var unit: Unit = b.selected
	b._message = b._path_error(unit)
	if b._message != "":
		ui.warn(b._message)
		b._refresh_ui()
		return
	# Decisions travel as whole numbers: the corners in tenths of a metre.
	var pts: Array = []
	for i in range(1, b.path.points.size()):
		var corner: Vector2 = b.path.points[i]
		pts.append(Vector2i(roundi(corner.x * 10.0), roundi(corner.y * 10.0)))
	b._commit(unit, b.action, null, pts)
