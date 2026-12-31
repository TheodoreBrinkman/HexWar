extends RefCounted
## The action buttons offered for an element on the height-map table. The list itself is shared with the hex battle
## (ActionMenu); the field battle only adds the environment's say on Rapid moves.

const ActionMenu = preload("res://game/battle/action_menu.gd")


## `can` = the element may act now (its turn, tokens left, nothing else acting); `armed` = the armed action id.
static func actions_for(unit: Node3D, can: bool, armed: String) -> Array:
	return ActionMenu.actions_for(unit, can, armed, BattleEnv.allows_rapid())
