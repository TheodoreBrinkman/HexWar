class_name Combat
extends RefCounted
## Attack resolution: shooting (Attack Roll vs Defence Roll) and Combat Rolls for Charge and
## Close Combat. Everything here is pure dice logic; applying damage is up to the battle.


## A shooting attack. `defence_dice` is 0 when the target has no Arc of Vision to the shooter.
## Result: dice (attack_rolled, defence_rolled, attack, defence, cancelled), threshold,
## hits, crits, groups, unused.
static func shoot(attack_dice: int, defence_dice: int, effective_range: int, rng: RandomNumberGenerator, explode_at: int = Dice.SIDES) -> Dictionary:
	var rolled := Dice.opposed(attack_dice, defence_dice, rng, explode_at)
	var grouped := Dice.best_groups(rolled["attack"], effective_range)
	rolled["threshold"] = effective_range
	rolled["hits"] = grouped["hits"]
	rolled["crits"] = grouped["crits"]
	rolled["groups"] = grouped["groups"]
	rolled["unused"] = grouped["unused"]
	return rolled


## A Combat Roll: both sides roll Class dice at once, equal results cancel, and each side's
## remaining dice are grouped against the opponent's C+A. Result: side_a / side_b, each with
## {rolled, remaining, threshold, hits, crits, groups, unused}, plus cancelled.
static func combat(a_dice: int, b_dice: int, a_threshold: int, b_threshold: int, rng: RandomNumberGenerator) -> Dictionary:
	var rolled := Dice.opposed(a_dice, b_dice, rng)
	var a := Dice.best_groups(rolled["attack"], a_threshold)
	var b := Dice.best_groups(rolled["defence"], b_threshold)
	a["rolled"] = rolled["attack_rolled"]
	a["remaining"] = rolled["attack"]
	a["threshold"] = a_threshold
	b["rolled"] = rolled["defence_rolled"]
	b["remaining"] = rolled["defence"]
	b["threshold"] = b_threshold
	return {"side_a": a, "side_b": b, "cancelled": rolled["cancelled"]}


## Readable (BBCode) summary of a shooting roll.
static func describe_shot(result: Dictionary, attacker: String, target: String, attack_count: int, defence_count: int) -> String:
	var lines: Array[String] = []
	lines.append("[b]%s[/b] fires at [b]%s[/b]  (needs %d per hit)" % [attacker, target, result["threshold"]])
	lines.append("Attack  F%d: %s" % [attack_count, _dice_text(result["attack_rolled"], Color(1.0, 0.7, 0.3))])
	if defence_count > 0:
		lines.append("Defence D%d: %s" % [defence_count, _dice_text(result["defence_rolled"], Color(0.4, 0.8, 1.0))])
		lines.append("Cancelled pairs: %d" % result["cancelled"])
	else:
		lines.append("Defence: none (shot from outside the target's arc of vision)")
	lines.append(_groups_text(result))
	return "\n".join(lines)


## Readable summary of a Combat Roll.
static func describe_combat(result: Dictionary, a_name: String, b_name: String, a_class: int, b_class: int) -> String:
	var a: Dictionary = result["side_a"]
	var b: Dictionary = result["side_b"]
	var lines: Array[String] = []
	lines.append("[b]%s[/b] (C%d)  %s" % [a_name, a_class, _dice_text(a["rolled"], Color(1.0, 0.7, 0.3))])
	lines.append("[b]%s[/b] (C%d)  %s" % [b_name, b_class, _dice_text(b["rolled"], Color(0.4, 0.8, 1.0))])
	lines.append("Cancelled pairs: %d" % result["cancelled"])
	lines.append("%s - %s" % [a_name, _groups_text(a)])
	lines.append("%s - %s" % [b_name, _groups_text(b)])
	return "\n".join(lines)


static func _dice_text(dice: Array, color: Color) -> String:
	if dice.is_empty():
		return "-"
	var parts: Array[String] = []
	for v in dice:
		parts.append("[color=#%s]%d[/color]" % [color.to_html(false), v])
	return " ".join(parts)


static func _groups_text(result: Dictionary) -> String:
	var groups: Array = result["groups"]
	if groups.is_empty():
		return "No hits  (need %d, left: %s)" % [result["threshold"], _plain(result["unused"])]
	var parts: Array[String] = []
	for g: Dictionary in groups:
		parts.append("[%s=%d%s]" % ["+".join(g["dice"].map(func(v: int) -> String: return str(v))), g["sum"], " CRIT" if g["crit"] else ""])
	var text := "%d hit%s: %s" % [result["hits"], "" if result["hits"] == 1 else "s", " ".join(parts)]
	if result["crits"] > 0:
		text += "  (%d critical)" % result["crits"]
	return text


static func _plain(dice: Array) -> String:
	if dice.is_empty():
		return "-"
	return " ".join(dice.map(func(v: int) -> String: return str(v)))
