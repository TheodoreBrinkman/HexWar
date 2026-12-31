extends RefCounted
## Brings the screen up to date with the battle's state: the roster, the unit card and its buttons, the hint line, the
## shaded reach and the path / target lines. It only reads the battle; nothing here changes the game.

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")

const GameInput = preload("res://game/input/game_input.gd")

const ARROW_COLOR_OK := Color(0.2, 0.9, 1.0)
const ARROW_COLOR_FAR := Color(1.0, 0.35, 0.3)
const ARROW_COLOR_ROUGH := Color(1.0, 0.85, 0.25) # same hues as the reach shading
const ARROW_COLOR_DIFFICULT := Color(1.0, 0.55, 0.15)
const PATH_PALETTE := {"ok": ARROW_COLOR_OK, "rough": ARROW_COLOR_ROUGH, "difficult": ARROW_COLOR_DIFFICULT, "far": ARROW_COLOR_FAR}
const TARGET_LINE_COLOR := Color(0.3, 1.0, 0.3)

var b: Node3D # the FieldBattle
var units: Array:
	get: return b.units
var ui: BattleUI:
	get: return b.ui


func _init(battle: Node3D) -> void:
	b = battle


func refresh_ui() -> void:
	var selected: Unit = b.selected
	ui.update_roster(units, selected, b.active_team)
	ui.set_turn(b.active_team, b.turn_number)
	var actions: Array = b._actions_for(selected) if selected != null else []
	if selected != null and not Net.controls(selected.team):
		for entry: Dictionary in actions:
			entry["enabled"] = false # another player's element: inspect only
	ui.show_unit(selected, actions)
	var hint := ""
	if b.game_over:
		hint = ""
	elif b._phase == TurnPhase.Phase.PICK_FACING:
		hint = "Choose %s's facing: click a direction (Enter keeps it, Esc restores the old one)." % b._facing_unit.display_name
	elif b._phase == TurnPhase.Phase.PICK_SHOT:
		hint = "Click a target for %s (Enter / Esc: hold fire)." % b.acting.display_name
	elif b._phase == TurnPhase.Phase.PICK_PATH:
		hint = path_hint()
	elif b._phase == TurnPhase.Phase.PICK_TARGET:
		hint = "Click an enemy to %s (green lines show who %s can reach).  Esc: cancel" % ["charge" if b.action == "charge" else "shoot at", selected.display_name]
	elif b.acting != null:
		hint = "%s: %d action(s) left. Choose the next action." % [b.acting.display_name, b.acting.tokens]
	elif Net.is_online() and not Net.controls(b.active_team):
		hint = "%s is choosing..." % SceneRouter.setup.team_name(b.active_team)
	else:
		hint = "%s: pick one of your elements that has not acted (click it, or Tab), then an action." % SceneRouter.setup.team_name(b.active_team)
	ui.set_hint(hint)
	redraw_overlay()


func path_hint() -> String:
	update_reach()
	var selected: Unit = b.selected
	var action: String = b.action
	var info: Dictionary = b.path.measure()
	var allowance: int = b._allowance(selected, info)
	var text := "Path: %d / %d inches (numbers on the line are each leg).  Click points along the route; right click or %s takes the last point back, %s walks it, %s cancels." % [
		b._length_in(info), allowance, GameInput.key_label(GameInput.UNDO_POINT), GameInput.key_label(GameInput.CONFIRM), GameInput.key_label(GameInput.CANCEL)]
	if action == "rapid":
		text = "Rapid: click the end of a straight line (up to %d inches).  Enter walks it." % allowance
	elif action == "jump":
		text = "Jump: click the landing spot (%d of %d inches).  Enter leaps.  Esc cancels." % [b._length_in(info), allowance]
	if action != "rapid" and action != "jump":
		var full := MoveRules.allowance(selected.m, b._move_mode(), MoveRules.LAYER_PLAIN)
		if allowance < full:
			text += "  (The route crosses %s going: %d of %d inches.)" % ["difficult" if b._layer_of(selected, info) == MoveRules.LAYER_DIFFICULT else "rough", allowance, full]
	var reach: FieldReach = b._reach
	if reach != null and b._reach_key != "":
		text += "  Shading: the ground this move can reach."
		if reach.present[2] or reach.present[3]:
			text += " Yellow / orange: rough / difficult going, which shortens the reach."
	var message: String = b._message
	return text + ("  " + message if message != "" else "")


## Shades the ground an armed move can reach (see FieldReach): recomputed only when the element, move or place changes.
func update_reach() -> void:
	var selected: Unit = b.selected
	if b.game_over or b._phase != TurnPhase.Phase.PICK_PATH or b.path == null or selected == null or not is_instance_valid(selected):
		b._view.clear_reach()
		return
	b._view.show_reach(selected, b.action, b.path, units, b._uid(selected))


func redraw_overlay() -> void:
	b._view.clear_lines()
	update_reach()
	if b.game_over:
		return
	if b._phase == TurnPhase.Phase.PICK_PATH and b.path != null and b.path.points.size() >= 2:
		var budget := float(b._allowance(b.selected, b.path.measure())) * Rules.METERS_PER_INCH
		b._view.show_path(b.path, budget, PATH_PALETTE, b.action != "jump")
	elif b._phase == TurnPhase.Phase.PICK_TARGET or b._phase == TurnPhase.Phase.PICK_SHOT:
		var after_move: bool = b._phase == TurnPhase.Phase.PICK_SHOT
		var shooter: Unit = b.acting if after_move else b.selected
		var candidates: Array = b._combat.charge_targets(shooter) if (b.action == "charge" and not after_move) else b._shot_targets(shooter)
		var points := PackedVector3Array()
		var colors := PackedColorArray()
		for target: Unit in candidates:
			points.append(FieldTargeting.eye_of(shooter))
			points.append(FieldTargeting.aim_of(target))
			colors.append(TARGET_LINE_COLOR)
			colors.append(TARGET_LINE_COLOR)
		b._view.show_lines(points, colors, Mesh.PRIMITIVE_LINES)
