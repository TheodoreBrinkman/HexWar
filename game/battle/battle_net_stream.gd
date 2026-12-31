extends RefCounted
## The part of network play both battles share (see autoload/net.gd): every decision goes through Net's ordered stream
## and is applied identically on every machine. This holds the two flags that stop a machine sending while its last
## decision is still on its way, and decides WHEN the next item of the stream may be applied (the battle has to have
## reached the state the item is for). What an item means is up to each battle: the hex battle names hexes, the
## height-map battle names elements and points, so each keeps its own apply code (HexNet, FieldNetBridge).

const TurnPhase = preload("res://game/battle/turn_phase.gd")
const Decision = preload("res://game/net/decision.gd")

## A decision of ours is on its way through the host; don't send another.
var waiting := false
## The host is gone.
var dead := false


func can_send() -> bool:
	return not waiting and not dead


## Puts one decision of `team` on the stream.
func send(team: int, kind: String, args: Array) -> void:
	waiting = true
	Net.submit_input(team, kind, args)


## The next decision of the stream, taken off it, once battle `b` (whose turn phase is `phase`) has reached the state it
## is for; null when it has to wait, or when the item was dealt with here (a prompt answer) or dropped (an unknown kind).
func take_next(b: Node3D, phase: int) -> Decision:
	if not Net.is_online() or not Net.has_input():
		return null
	var item: Decision = Decision.from_dict(Net.peek_input())
	match item.kind:
		Decision.DO:
			if b.busy or b.game_over or TurnPhase.is_mid_action(phase) or b.ui.is_asking():
				return null
			_pop()
			return item
		Decision.LEFT:
			if b.busy or TurnPhase.is_mid_action(phase) or b.ui.is_asking():
				return null
			_pop()
			return item
		Decision.PROMPT:
			if not b.ui.is_asking():
				return null
			_pop()
			if item.team == b.ui.prompt_team() and item.has_args(1):
				b.ui.answer(item.str_arg(0))
			return null
		Decision.FACE:
			if phase != TurnPhase.Phase.PICK_FACING or b._facing_unit == null or not is_instance_valid(b._facing_unit):
				return null
			_pop()
			return item
		Decision.TARGET:
			if phase != TurnPhase.Phase.PICK_SHOT:
				return null
			_pop()
			return item
		_:
			_pop() # unknown: drop it
			return null


func _pop() -> void:
	Net.pop_input()
	waiting = false
