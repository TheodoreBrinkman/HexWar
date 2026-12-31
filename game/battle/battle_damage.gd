extends RefCounted
## What happens to an element once it is hit, shared by the hex battle and the height-map battle: hit allocation (critical
## hits are chosen by the attacker, the rest by the target's commander), overkill, knock-outs and destruction, and the Combat
## Roll of close combat (Strike, charge, Break-off). Only two things differ between the tables and are asked of the battle:
## `_crash_position(unit)` (where a shot-down flyer lands) and the `mover` that steps an element away after a break-off
## (`mover.step_away(unit, from, steps)`).

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")

var b: Node3D # the battle (hex or field)
var mover: RefCounted # the battle's combat component: step_away(unit, from, steps)
var ui: BattleUI:
	get: return b.ui
var rng: RandomNumberGenerator:
	get: return b.rng


func _init(battle: Node3D, step_mover: RefCounted) -> void:
	b = battle
	mover = step_mover


## Shows the roll, then applies `hits` (the first `crits` are critical: the attacker picks the stat), overkill and the aftermath.
func apply_hits(attacker: Unit, target: Unit, hits: int, crits: int, text: String) -> void:
	if hits <= 0:
		await ui.ask(text + "\n[b]No hits.[/b]", [{"id": "ok", "label": "OK"}], attacker.team)
		return
	await allocate(target, hits, crits, attacker, text)
	if is_instance_valid(target) and hits > target.c and target.tokens > 0:
		var lost := mini(hits - target.c, target.tokens)
		target.spend_token(lost)
		ui.log_message("Overkill: %s loses %d action token(s)." % [target.display_name, lost])
	if is_instance_valid(target):
		await target.flash_hit(attacker.position if is_instance_valid(attacker) else Vector3.INF)
	await finish_damage(target)


## Puts `hits` points of damage on `target`. `attacker` may be null (terrain damage).
func allocate(target: Unit, hits: int, crits: int, attacker: Unit, head: String) -> void:
	for i in hits:
		if not is_instance_valid(target) or target.is_destroyed():
			return
		var stats := target.allocatable_stats()
		if stats.is_empty():
			return
		var stat: String = stats[0]
		if stats.size() > 1:
			var critical := i < crits and attacker != null
			var chooser_team: int = attacker.team if critical else target.team
			var options: Array = []
			for s: String in ["m", "f", "a", "d"]:
				options.append({"id": s, "label": "%s %d" % [Unit.STAT_NAMES[s], int(target.get(s))], "disabled": int(target.get(s)) <= 0})
			options.append({"id": "auto", "label": "Auto (rest)"})
			var prompt := "%s\n[b]Hit %d of %d%s[/b] on %s. %s assigns it:" % [head, i + 1, hits, " - CRITICAL" if critical else "", target.display_name, SceneRouter.setup.team_name(chooser_team)]
			var answer: String = await ui.ask(prompt, options, chooser_team)
			if answer == "auto":
				for _k in range(i, hits):
					if is_instance_valid(target) and not target.is_destroyed():
						var auto_stat := auto_stat_of(target)
						if auto_stat != "":
							target.apply_hit(auto_stat)
							ui.log_message("  -> %s: %s down to %d" % [target.display_name, Unit.STAT_NAMES[auto_stat], int(target.get(auto_stat))])
				return
			stat = answer
		target.apply_hit(stat)
		ui.log_message("  -> %s: %s down to %d" % [target.display_name, Unit.STAT_NAMES[stat], int(target.get(stat))])


## Default assignment for "Auto": wear down the strongest of Firepower/Defence/Mobility, Armour last.
func auto_stat_of(unit: Unit) -> String:
	var best := ""
	var best_value := 0
	for s: String in ["f", "d", "m"]:
		if int(unit.get(s)) > best_value:
			best = s
			best_value = int(unit.get(s))
	return best if best != "" else ("a" if unit.a > 0 else "")


## Removes a destroyed element; marks knocked-out ones as finished for the turn.
func finish_damage(unit: Unit) -> void:
	if not is_instance_valid(unit):
		return
	# Flyers that are shot down or crippled fall to the terrain below.
	if unit.fly_height > 0.0 and (unit.is_destroyed() or unit.is_immobilised()):
		if not unit.is_destroyed():
			ui.log_message("%s is immobilised and crashes to the ground." % unit.display_name)
		await unit.crash_to(b._crash_position(unit), unit.is_destroyed())
		if not is_instance_valid(unit):
			return
	if unit.is_destroyed():
		await unit.destroy()
	elif unit.is_out():
		unit.tokens = 0
		unit.guarding = false
		unit.refresh()
		ui.log_message("%s is knocked out (%s)." % [unit.display_name, unit.status_text()])


func unlock(unit: Unit) -> void:
	if not is_instance_valid(unit):
		return
	var other: Node3D = unit.locked_with
	unit.locked_with = null
	if other != null and is_instance_valid(other) and other.locked_with == unit:
		other.locked_with = null


## A Combat Roll: both sides roll Class dice, equal dice cancel, the rest are grouped against the opponent's C+A.
## Both sides' hits apply (a passive defender only through critical hits); the side with more hits wins and
## chooses whether to stay locked or break off.
func resolve_combat(a: Unit, other: Unit, a_class: int, b_class: int, b_passive: bool, label: String) -> void:
	var result := Combat.combat(a_class, b_class, other.c + other.a, a.c + a.a, rng)
	var side_a: Dictionary = result["side_a"]
	var side_b: Dictionary = result["side_b"]
	var hits_a := int(side_a["hits"])
	var hits_b := int(side_b["crits"]) if b_passive else int(side_b["hits"])
	var text := "[b]%s[/b]%s\n%s" % [label, " (defender passive: only critical hits count)" if b_passive else "", Combat.describe_combat(result, a.display_name, other.display_name, a_class, b_class)]
	ui.log_message(text)
	var winner: Unit = a if hits_a > hits_b else (other if hits_b > hits_a else null)
	text += "\n[b]%s %d - %d %s[/b]" % [a.display_name, hits_a, hits_b, other.display_name]
	await allocate(other, hits_a, int(side_a["crits"]), a, text)
	await allocate(a, hits_b, int(side_b["crits"]), other, text)
	if hits_a == 0 and hits_b == 0:
		await ui.ask(text + "\nNo hits on either side.", [{"id": "ok", "label": "OK"}], a.team)
	for unit: Unit in [a, other]:
		if is_instance_valid(unit) and unit.unit_type != "walker" and unit.is_immobilised() and not unit.is_destroyed():
			ui.log_message("%s is immobilised in combat and destroyed." % unit.display_name)
			unit.a = 0
		await finish_damage(unit)
	if not is_instance_valid(a) or not is_instance_valid(other) or a.is_out() or other.is_out():
		unlock(a)
		unlock(other)
		return
	if winner == null:
		ui.log_message("Draw: both break off.")
		unlock(a)
		unlock(other)
		await mover.step_away(a, other, 1)
		await mover.step_away(other, a, 1)
		return
	var loser: Unit = other if winner == a else a
	var choice: String = await ui.ask("%s\n%s wins and chooses:" % [text, winner.display_name], [
		{"id": "lock", "label": "Stay locked"},
		{"id": "break", "label": "Break off"},
	], winner.team)
	if choice == "lock":
		a.locked_with = other
		other.locked_with = a
		ui.log_message("%s keeps %s locked in close combat." % [winner.display_name, loser.display_name])
	else:
		unlock(a)
		unlock(other)
		await mover.step_away(winner, loser, 1)
		ui.log_message("%s breaks off." % winner.display_name)


## Break-off: a Combat Roll; if the breaking element wins it disengages instead of dealing damage.
func resolve_break_off(a: Unit, other: Unit, a_class: int, b_class: int) -> void:
	var result := Combat.combat(a_class, b_class, other.c + other.a, a.c + a.a, rng)
	var hits_a := int((result["side_a"] as Dictionary)["hits"])
	var hits_b := int((result["side_b"] as Dictionary)["hits"])
	var text := "[b]Break-off[/b]\n%s" % Combat.describe_combat(result, a.display_name, other.display_name, a_class, b_class)
	ui.log_message(text)
	if hits_a > hits_b:
		await ui.ask(text + "\n[b]%s breaks away.[/b]" % a.display_name, [{"id": "ok", "label": "OK"}], a.team)
		unlock(a)
		await mover.step_away(a, other, maxi(hits_a, 1))
	else:
		await ui.ask(text + "\n[b]%s cannot break away.[/b]" % a.display_name, [{"id": "ok", "label": "OK"}], a.team)
