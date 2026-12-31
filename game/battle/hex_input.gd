extends RefCounted
## The mouse on the hex table: what a click does (pick a target, face a direction, take the armed action, select) and the
## hover read-out (terrain, unit card, shot odds). The state it works on (`action`, `_plan`, `_targets`, the pending
## facing / target) stays on the battle.

const HexMap = preload("res://game/hex/hex_map.gd")
const Unit = preload("res://game/units/unit.gd")

const SHOT_ACTIONS: Array[String] = ["shoot", "aimed", "move_shoot", "charge"] # actions that pick an enemy

var b: Node3D # the hex battle


func _init(battle: Node3D) -> void:
	b = battle


func on_click(hex: Vector2i) -> void:
	if b._picking_target:
		if b._pending_targets.has(hex):
			b._submit_target(hex)
		elif hex != HexMap.INVALID:
			b.ui.warn("Not a valid target: click one of the highlighted elements (Esc holds fire).")
		return
	if b._facing_unit != null:
		if hex != HexMap.INVALID and hex != b._facing_unit.hex and is_instance_valid(b._facing_unit):
			b._submit_facing(false, hex)
		return
	if b.busy or b.game_over or hex == HexMap.INVALID:
		return
	var occupant: Unit = b.unit_at.get(hex)
	var selected: Unit = b.selected
	if selected != null and b._i_can_control(selected):
		match b.action:
			"cautious", "patrol", "rapid", "jump":
				if b._plan.has("dest") and b._plan["dest"].has(hex):
					b._commit(b.action, hex)
					return
				if occupant == null or occupant.team != selected.team:
					b.ui.warn("That hex is out of reach for this move: click a highlighted hex (Esc cancels).")
					return
			"shoot", "aimed", "charge":
				if b._targets.has(hex):
					b._commit(b.action, hex)
					return
				if occupant == null or occupant.team != selected.team:
					var why := "Not a valid target: click a highlighted element (Esc cancels)."
					if occupant != null:
						var assess := Targeting.assess(b.map, selected, occupant)
						if not assess["ok"]:
							why = "%s: %s." % [occupant.display_name, str(assess["reason"])]
					b.ui.warn(why)
					return
			"move_shoot":
				# Declare the movement first; facing and the target are chosen after arriving.
				if hex != selected.hex and b._plan.has("dest") and b._plan["dest"].has(hex):
					b._commit(b.action, hex)
					return
				if hex != selected.hex and (occupant == null or occupant.team != selected.team):
					b.ui.warn("That hex is out of reach for this move: click a highlighted hex (Esc cancels).")
					return
	if occupant == null and b.acting != null:
		return # keep the activating element selected
	b._select(occupant)


func update_hover(hex: Vector2i) -> void:
	if hex == b._hover_hex:
		return
	b._hover_hex = hex
	b.map.set_hover(hex)
	var facing_unit: Unit = b._facing_unit
	if facing_unit != null and is_instance_valid(facing_unit) and Net.controls(facing_unit.team) and hex != HexMap.INVALID and hex != facing_unit.hex:
		facing_unit.face_toward(b.map.standing_position(hex, 0.0)) # live preview of the new facing
	if hex == HexMap.INVALID:
		b.ui.show_tile("", "")
		b.ui.hide_target_card()
		return
	# A valid target (armed shot / charge, or the Move & Shoot target pick) shows its unit card in the
	# top-right tile panel, in place of the plain-text stat line.
	var target_unit: Unit = b.unit_at.get(hex)
	var card_shown: bool = target_unit != null and not b.busy and (b._targets.has(hex) or (b._picking_target and b._pending_targets.has(hex)))
	if card_shown:
		b.ui.show_target_card(target_unit)
	else:
		b.ui.hide_target_card()
	var data: Dictionary = b.map.info(hex)
	var grade_name := ""
	var selected: Unit = b.selected
	if selected != null:
		grade_name = "Terrain for %s: %s" % [selected.move_profile["label"], Movement.grade_name(Movement.grade_for(selected.move_profile, data["type"]))]
	var details := grade_name
	var occupant: Unit = b.unit_at.get(hex)
	if occupant != null:
		if not card_shown:
			details += "\n%s  %s" % [occupant.display_name, occupant.stat_line()]
		if selected != null and occupant.team != selected.team and (b.action in SHOT_ACTIONS) and b.action != "move_shoot":
			var assess := Targeting.assess(b.map, selected, occupant)
			if assess["ok"]:
				details += "\nRange %d + A%d + cover %d = %d per hit  (defence D%d)" % [assess["range_in"], occupant.a, assess["cover"], assess["effective"], assess["defence_dice"]]
			else:
				details += "\n" + str(assess["reason"])
	b.ui.show_tile(data["name"], details)
