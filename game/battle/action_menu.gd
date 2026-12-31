extends RefCounted
## The action buttons offered for an element, shared by the hex battle (HexHud) and the height-map battle
## (FieldActionMenu): fixed slots in a fixed order, each with its label, whether it is enabled and its tip. The rules for
## what is allowed are the same on both tables; only whether Rapid is allowed in the current environment is passed in.

const MoveRules = preload("res://game/rules/move_rules.gd")


static func _entry(id: String, label: String, enabled: bool, armed: String, tip: String = "") -> Dictionary:
	return {"id": id, "label": label, "enabled": enabled, "pressed": armed == id, "tip": tip}


## `can` = the element may act now (its turn, tokens left, nothing else acting); `armed` = the armed action id;
## `rapid_allowed` = the environment lets elements move Rapid.
static func actions_for(unit: Node3D, can: bool, armed: String, rapid_allowed: bool = true) -> Array:
	var closed: bool = unit.in_close_combat()
	var moves: bool = unit.m > 0
	var free: bool = can and not closed
	var out: Array = []
	out.append(_entry("cautious", "Cautious %d" % MoveRules.allowance(unit.m, "cautious", 0), free and moves, armed, "Move up to M inches, then see all around (360 degree arc of vision)"))
	out.append(_entry("patrol", "Patrol %d" % MoveRules.allowance(unit.m, "patrol", 0), free and moves, armed, "Move up to 2xM inches"))
	out.append(_entry("rapid", "Rapid %d" % MoveRules.allowance(unit.m, "rapid", 0), free and moves and unit.has_ability("rapid") and rapid_allowed, armed, "A straight line up to 3xM inches"))
	out.append(_entry("jump", "Jump", free and moves and unit.has_ability("jump_jets") and unit.jets_ready, armed, "A straight leap up to M inches over any terrain; the jets need a Reload afterwards"))
	out.append(_entry("shoot", "Shoot", free and not unit.is_disarmed(), armed, "Attack roll of F dice"))
	out.append(_entry("move_shoot", "Move & Shoot", free and moves and not unit.is_disarmed(), armed, "Declare the move, set the facing, pick a target; F is halved (rounded up)"))
	out.append(_entry("aimed", "Aimed Shot", free and unit.tokens >= 2 and not unit.is_disarmed(), armed, "Uses both actions, +1 F"))
	out.append(_entry("charge", "Charge", free and moves, armed, "Close in on an enemy in sight and fight a Combat Roll"))
	out.append(_entry("dig_in", "Dig In", free and unit.has_ability("dig_in"), armed, "+3 cover until it moves"))
	out.append(_entry("reload", "Reload", free and unit.has_ability("jump_jets") and not unit.jets_ready, armed, "Roll D dice: any die above the Damage Bar total recharges the jets"))
	out.append(_entry("guard", "Guard", can and unit.tokens == 1, armed, "Last action only: shoot at an enemy that moves in sight later this turn"))
	out.append(_entry("nothing", "Hover" if (unit.unit_type == "aircraft" and not closed) else "Do Nothing", can, armed))
	out.append(_entry("strike", "Strike", can and closed, armed, "Combat Roll against the locked opponent"))
	out.append(_entry("breakoff", "Break off", can and closed, armed, "Combat Roll; win it to disengage"))
	return out
