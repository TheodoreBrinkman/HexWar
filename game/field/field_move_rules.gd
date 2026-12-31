extends RefCounted
## The rules of a drawn move on the height-map table, apart from any scene: how long a path may be for an action and the
## terrain it crosses, how a click past the limit is cut back, and why a path can't be walked. Everything is a static
## function of (path, action, unit, units) so it can be tested without a battle. The limit is strict: a path is never
## allowed a millimetre past its allowance, and corners sit on the 0.1 m grid that network decisions carry.

const MoveRules = preload("res://game/rules/move_rules.gd")

const MIN_GAP := 6.0 # elements can't stand closer than this
const FLYER_SLOPE := 89.0 # degrees: flyers ignore the slope limit
const SNAP_STEP := 0.1 # metres: the grid decisions travel on
const BISECT_STEPS := 16
const BACK_OFF_STEPS := 40
const MIN_USEFUL_M := 1.0 # a shortened segment under this is no movement at all


## A path corner on the 0.1 m grid decisions travel in, so the path that is walked is exactly the path that was checked.
static func snap(xz: Vector2) -> Vector2:
	# Exactly the arithmetic a decision uses (tenths of a metre), so the two can never round differently.
	return Vector2(roundi(xz.x * 10.0), roundi(xz.y * 10.0)) * 0.1


static func xz_of(node: Node3D) -> Vector2:
	return Vector2(node.position.x, node.position.z)


static func is_flyer(unit) -> bool:
	return BattleEnv.is_flyer(unit.move_profile)


static func max_slope_for(unit) -> float:
	return FLYER_SLOPE if is_flyer(unit) else FieldPath.DEFAULT_MAX_SLOPE


static func move_mode(action: String) -> String:
	return "patrol" if action == "move_shoot" else action


## 0 plain, 1 rough, 2 difficult: the worst terrain a path touches, as the move allowance rules use it.
static func layer_of(unit, action: String, info: Dictionary) -> int:
	if action == "jump":
		return MoveRules.LAYER_PLAIN # jump jets clear whatever lies between
	var grade := BattleEnv.adjust_grade(int(info["max_grade"]), is_flyer(unit))
	if grade >= 3:
		return MoveRules.LAYER_DIFFICULT
	if grade == 2:
		return MoveRules.LAYER_ROUGH
	return MoveRules.LAYER_PLAIN


## Inches a path covers for the armed move: along the ground, or in a straight line for a jump.
static func length_in(path: FieldPath, action: String, info: Dictionary) -> int:
	if action == "jump" and path != null and path.points.size() >= 2:
		var from: Vector2 = path.points[0]
		var to: Vector2 = path.points[path.points.size() - 1]
		return Rules.meters_to_inches(from.distance_to(to))
	return int(info["length_inches"])


static func allowance(unit, action: String, info: Dictionary) -> int:
	return MoveRules.allowance(unit.m, move_mode(action), layer_of(unit, action, info))


## Is the path longer than the move allows, to the metre? (The rules compare whole inches, which lets a path run up to half
## an inch over; the shaded area and the red part of the path line are exact, so a click is cut back exactly.)
static func too_long(path: FieldPath, action: String, unit) -> bool:
	var info := path.measure()
	var meters := float(info["length_m"])
	if action == "jump" and path.points.size() >= 2:
		meters = (path.points[0] as Vector2).distance_to(path.points[path.points.size() - 1])
	return meters > float(allowance(unit, action, info)) * Rules.METERS_PER_INCH # strict: not a millimetre past


## The last clicked point is beyond the move's allowance: pulls it back along its segment to where the allowance runs out
## (the allowance can shrink along the way, when the segment enters rough ground, so this searches for the spot). Returns
## the message to show.
static func shorten_last_segment(path: FieldPath, action: String, unit) -> String:
	var end: Vector2 = path.points[path.points.size() - 1]
	var from: Vector2 = path.points[path.points.size() - 2]
	path.undo()
	var low := 0.0
	var high := 1.0
	for i in BISECT_STEPS:
		var mid := (low + high) * 0.5
		path.points.append(from.lerp(end, mid))
		var over := too_long(path, action, unit)
		path.undo()
		if over:
			high = mid
		else:
			low = mid
	var segment := from.distance_to(end)
	if low * segment < MIN_USEFUL_M:
		return "No movement left in that direction."
	# Snap the end to the 0.1 m grid; if rounding pushed it past the limit, back off a tenth of a metre at a time.
	var t := low
	var step := SNAP_STEP / maxf(segment, SNAP_STEP)
	for i in BACK_OFF_STEPS:
		path.points.append(snap(from.lerp(end, t)))
		var over := too_long(path, action, unit)
		path.undo()
		if not over:
			break
		t -= step
	if t * segment < MIN_USEFUL_M:
		return "No movement left in that direction."
	path.points.append(snap(from.lerp(end, t)))
	return "Shortened to the limit of the move."


## Why a path ending at `end` (or running through enemies) isn't allowed, "" when it is.
static func problem(path: FieldPath, unit, units: Array, end: Vector2) -> String:
	for other in units:
		if other == unit or other.is_destroyed():
			continue
		var d := xz_of(other).distance_to(end)
		if d < MIN_GAP:
			return "another element is standing there"
		if other.team != unit.team and d < Rules.METERS_PER_INCH:
			return "a move can't end in base contact with an enemy (that takes a Charge)"
	for p in path.polyline(MIN_GAP * 0.5):
		for other in units:
			if other.team != unit.team and not other.is_destroyed() and xz_of(other).distance_to(Vector2(p.x, p.z)) < MIN_GAP * 0.8:
				return "an enemy element blocks the path"
	return ""


## Why `path` can't be walked by `unit` for `action` ("" when it can).
static func error(path: FieldPath, action: String, unit, units: Array) -> String:
	if path == null or path.points.size() < 2:
		return "Click at least one point first."
	if (action == "rapid" or action == "jump") and path.points.size() != 2:
		return "A %s is one straight line." % action
	var info := path.measure()
	var limit := allowance(unit, action, info)
	var inches := length_in(path, action, info)
	if inches > limit:
		return "Too long: %d of %d inches." % [inches, limit]
	if action == "move_shoot" and layer_of(unit, action, info) >= MoveRules.LAYER_DIFFICULT:
		return "No Move & Shoot through difficult terrain."
	var why := problem(path, unit, units, path.points[path.points.size() - 1])
	if why != "":
		return why.substr(0, 1).to_upper() + why.substr(1) + "."
	return ""
