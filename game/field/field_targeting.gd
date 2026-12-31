class_name FieldTargeting
extends RefCounted
## Whether and how one element can shoot another on the height-map table (the counterpart of Targeting for the hex map):
## same rules, but distances are real meters, the arc of fire is checked from the true positions and line of sight
## is FieldLOS from the shooter's eye to the middle of the target.

const EYE_FRACTION := 0.85 # eye height as a fraction of the unit's height
const AIM_FRACTION := 0.5 # the line ends at the middle of the target
const BASE_CONTACT_INCHES := 1 # bases in contact are range 0 (as on the hex map, where adjacent hexes are)


## Result: {ok, reason, distance_m, range_in, cover, effective (threshold per hit), defence_dice, explode_at, los}.
static func assess(map: FieldMap, attacker: Node3D, target: Node3D) -> Dictionary:
	var distance := Vector2(attacker.position.x - target.position.x, attacker.position.z - target.position.z).length()
	var out := {"ok": false, "reason": "", "distance_m": distance}
	if attacker.is_disarmed():
		out["reason"] = "Disarmed"
		return out
	if attacker.in_close_combat() or target.in_close_combat():
		out["reason"] = "Elements in close combat cannot be shot"
		return out
	if not Rules.in_arc(attacker.forward(), attacker.position, target.position, attacker.arc_of_fire()):
		out["reason"] = "Outside arc of fire"
		return out
	var los := FieldLOS.check(map, eye_of(attacker), aim_of(target))
	var cover: int = int(los["cover"]) + target.dug_in_cover()
	out["los"] = los
	if not los["los"] or cover >= 6:
		out["reason"] = "No line of sight"
		return out
	var range_in := maxi(Rules.meters_to_inches(distance) - BASE_CONTACT_INCHES, 0)
	if attacker.unit_type == "aircraft" or target.unit_type == "aircraft":
		range_in += Rules.meters_to_inches(absf(attacker.fly_height - target.fly_height)) # height difference
	out["ok"] = true
	out["range_in"] = range_in
	out["cover"] = cover
	out["effective"] = range_in + target.a + cover
	out["defence_dice"] = maxi(target.d + BattleEnv.defence_modifier(), 0) if target.sees(attacker.position) else 0
	out["explode_at"] = Dice.SIDES
	return out


## Same check with the shooter standing at `from_xz` (x, z) and facing the target (Move & Shoot).
static func assess_from(map: FieldMap, attacker: Node3D, from_xz: Vector2, target: Node3D) -> Dictionary:
	var saved_pos: Vector3 = attacker.position
	var saved_yaw: float = attacker.rotation.y
	attacker.position = map.standing_position(from_xz, attacker.fly_height)
	attacker.face_toward(target.position)
	var out := assess(map, attacker, target)
	attacker.position = saved_pos
	attacker.rotation.y = saved_yaw
	return out


static func eye_of(unit: Node3D) -> Vector3:
	return unit.position + Vector3.UP * (float(unit.height_m) * EYE_FRACTION)


static func aim_of(unit: Node3D) -> Vector3:
	return unit.position + Vector3.UP * (float(unit.height_m) * AIM_FRACTION)
