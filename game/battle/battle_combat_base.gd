extends RefCounted
## The rules-level part of combat that the hex table (HexCombat) and the height-map table (FieldCombat) share: the
## battle handle, the damage component, how a defender spends a Guard/token when attacked, the Guard reaction prompt and
## the Strike / Break-off sequence. What differs legitimately stays in the subclasses: geometry (hexes vs metres),
## line of sight, movement and how an action is ended (each battle has its own _end_action signature).

const Unit = preload("res://game/units/unit.gd")
const BattleUI = preload("res://game/battle/battle_ui.gd")
const BattleDamage = preload("res://game/battle/battle_damage.gd")

var b: Node3D # the battle (HexBattle or FieldBattle)
var damage: BattleDamage
var units: Array:
	get: return b.units
var ui: BattleUI:
	get: return b.ui
var rng: RandomNumberGenerator:
	get: return b.rng


func _init(battle: Node3D) -> void:
	b = battle
	damage = BattleDamage.new(battle, self)


## Ends the action of `unit` the way this battle does it (no Guard reactions, no token spend beyond what was paid).
func _finish_plain(_unit: Unit) -> void:
	pass


## The defender answers an attack: a counter (or a Guard) uses its Guard token, otherwise a token is spent; with
## none left it is passive. Returns true when the defender is passive.
func spend_defence(foe: Unit, counter: bool) -> bool:
	if counter:
		foe.guarding = false
		return false
	if foe.tokens > 0:
		foe.spend_token()
		return false
	return true


## The Guard prompt for a reaction shot; true when the player chooses to shoot.
func ask_reaction(guard: Unit, active: Unit, assess: Dictionary) -> bool:
	var can_shoot: bool = assess["ok"]
	var text := "[b]%s[/b] (on guard) saw [b]%s[/b]." % [guard.display_name, active.display_name]
	if not can_shoot:
		text += "\nIt cannot shoot: %s." % str(assess["reason"]).to_lower()
	var choice: String = await ui.ask(text, [
		{"id": "shoot", "label": "Shoot", "disabled": not can_shoot},
		{"id": "pass", "label": "Hold fire"},
	], guard.team)
	return choice == "shoot"


## A Strike (or Break-off) by a locked element against its opponent.
func do_close_combat(break_off: bool) -> void:
	var unit: Unit = b.selected
	var foe: Unit = unit.locked_with
	b._begin_action(unit)
	var passive := spend_defence(foe, foe.guarding)
	var a_class := Targeting.combat_class(unit, false, false, 0, false, true)
	var b_class := Targeting.combat_class(foe, false, true, 0, false)
	if break_off:
		await damage.resolve_break_off(unit, foe, a_class, b_class)
	else:
		await damage.resolve_combat(unit, foe, a_class, b_class, passive, "Strike")
	await _finish_plain(unit)
