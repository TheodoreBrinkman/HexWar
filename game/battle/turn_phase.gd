extends RefCounted
## What a battle is waiting for from the player, as one value instead of several flags. Both battles keep a `phase`
## and change it only when an activation starts waiting for a click or finishes waiting. Animations and dice prompts
## are not phases: they are engine-timed (`await` on a tween or a button) and the battle is `busy` meanwhile.

enum Phase {
	IDLE, ## nothing pending: the player may pick an element or an action
	PICK_PATH, ## height-map table: drawing the move path with clicks
	PICK_TARGET, ## an armed Shoot / Aimed / Charge is waiting for a click on a target
	PICK_SHOT, ## Move & Shoot: the move is done, the shot target is being picked
	PICK_FACING, ## after a move: choosing which way the element faces
}


## True while the battle needs a click or key from the player to carry on with an action already under way
## (a facing or a Move & Shoot target), so it can't be saved or interrupted. Planning (path / armed target) is not that.
static func is_mid_action(phase: Phase) -> bool:
	return phase == Phase.PICK_FACING or phase == Phase.PICK_SHOT


static func label(phase: Phase) -> String:
	return Phase.keys()[phase].to_lower()
