extends "res://game/battle/battle_net_stream.gd"
## The height-map battle's side of network play (see autoload/net.gd). The flags, `send` and the rule for when the next
## item of the stream may be applied are shared with the hex battle (BattleNetStream); this applies what an item means
## here: decisions name elements by id and paths by points. Offline, the battle never calls it: the same entry points act
## directly.


## Applies the next decision of the shared stream once the battle `b` has reached the state it is for.
func pump(b) -> void:
	var item := take_next(b, b._phase)
	if item == null:
		return
	match item.kind:
		Decision.DO:
			b._apply_do(item.team, item.args)
		Decision.LEFT:
			b._forfeit(item.team)
		Decision.FACE:
			if item.args.size() == 2 and item.args[1] is Vector2i:
				b._apply_facing(item.str_arg(0), item.vec_arg(1))
			else:
				b._apply_facing("keep", Vector2i.ZERO)
		Decision.TARGET:
			var chosen = b._unit_by_id(item.int_arg(0)) if item.has_args(1) else null
			if chosen != null and (b.acting == null or not b._shot_targets(b.acting).has(chosen)):
				chosen = null
			b._target_choice.resolve(chosen)
