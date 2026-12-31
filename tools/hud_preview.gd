extends Node
## Opens a hex skirmish with a unit selected and stays running, so the HUD can be looked at (screenshot or by eye).
## Run res://tools/hud_preview.tscn. Not part of the regression suites.

func _ready() -> void:
	var battle: Node3D = (load("res://game/battle/battle.tscn") as PackedScene).instantiate()
	battle.skip_facing = true
	SceneRouter.setup.shape = "skirmish"
	SceneRouter.setup.biome = "temperate"
	SceneRouter.setup.player_factions = []
	SceneRouter.setup.forces = [
		["medium_combat_bot", "light_troopers", "heavy_troopers"],
		["jump_troopers", "heavy_troopers", "light_skirmish_bot"],
	]
	add_child(battle)
	await get_tree().create_timer(1.0).timeout
	for unit: Node3D in battle.units:
		unit.begin_turn()
	battle.active_team = 0
	battle._select(battle.units[0])
	battle.ui.log_message("Skirmish begins: Concord vs Reavers.")
	battle.ui.log_message("Medium Combat Bot moves 6 inches.")
	var foe: Node3D = null
	for unit: Node3D in battle.units:
		if unit.team == 1:
			foe = unit
			break
	if foe != null:
		battle.ui.show_target_card(foe)
		battle.ui.show_tile("Open ground", "Cover: none\nMove cost: 1")
