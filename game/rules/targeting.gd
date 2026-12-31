class_name Targeting
extends RefCounted
## Whether and how one element can shoot another, and the Class modifiers of a Charge.

const HexGrid = preload("res://game/hex/hex_grid.gd")


## Result: {ok, reason, distance (hexes), range_in, cover, effective (threshold per hit),
## defence_dice (0 when the target cannot see the shooter), explode_at}.
static func assess(map: Node3D, attacker: Node3D, target: Node3D) -> Dictionary:
	var out := {"ok": false, "reason": "", "distance": HexGrid.distance(attacker.hex, target.hex)}
	if attacker.is_disarmed():
		out["reason"] = "Disarmed"
		return out
	if attacker.in_close_combat() or target.in_close_combat():
		out["reason"] = "Elements in close combat cannot be shot"
		return out
	if not Rules.in_arc(attacker.forward(), attacker.position, target.position, attacker.arc_of_fire()):
		out["reason"] = "Outside arc of fire"
		return out
	var los := LineOfSight.check(map, attacker, target)
	var cover: int = int(los["cover"]) + target.dug_in_cover()
	if not los["los"] or cover >= 6:
		out["reason"] = "No line of sight"
		return out
	var range_in := Rules.range_inches(out["distance"])
	if attacker.unit_type == "aircraft" or target.unit_type == "aircraft":
		range_in += Rules.meters_to_inches(absf(attacker.fly_height - target.fly_height)) # height difference
	out["ok"] = true
	out["range_in"] = range_in
	out["cover"] = cover
	out["effective"] = range_in + target.a + cover
	out["defence_dice"] = maxi(target.d + BattleEnv.defence_modifier(), 0) if target.sees(attacker.position) else 0 # irradiated: -1 D
	out["explode_at"] = Rules.WATER_EXPLODE_AT if map.info(target.hex).get("water", false) else Dice.SIDES
	return out


## Same check, but the shooter is treated as standing on `from_hex` facing the target (used for
## Move & Shoot, where the position changes before firing).
static func assess_from(map: Node3D, attacker: Node3D, from_hex: Vector2i, target: Node3D) -> Dictionary:
	var saved_hex: Vector2i = attacker.hex
	var saved_pos: Vector3 = attacker.position
	attacker.hex = from_hex
	attacker.position = map.standing_position(from_hex, attacker.fly_height)
	var out := assess(map, attacker, target)
	attacker.hex = saved_hex
	attacker.position = saved_pos
	return out


## Dice and Class for one side of a Combat Roll (charge modifiers from the rulebook table).
## `charging` is true for the attacker (or a counter-charging defender), `moved_in` the distance of
## the charge, `unseen` true when the charger was outside the defender's line of sight.
static func combat_class(unit: Node3D, charging: bool, defending: bool, moved_in: int, unseen: bool, attacking: bool = false) -> int:
	var value: int = unit.c
	if charging:
		value += 1 # charging element
		value += int(moved_in / Rules.CHARGE_BONUS_INCHES)
		if unseen:
			value += 1
	if (charging or attacking) and (unit.unit_type == "walker" or unit.unit_type == "vehicle"):
		value += 1 # Walker or Vehicle attacking (charge or close combat strike)
	if defending and (unit.unit_type == "walker" or unit.unit_type == "trooper"):
		value += 1
	if unit.unit_type == "aircraft":
		value -= 1
	if unit.movement_type == "hover":
		value -= 1 # hovercraft
	if unit.is_immobilised():
		value -= 1
	return maxi(value, 0)
