extends SceneTree
## Desync checker: replays a recording (UnderstudyRecorder) on this machine and compares the state after every tick
## with the hash the recording machine wrote. Identical everywhere = your game is safe for strict mode on both.
##
##   godot --headless --path . -s addons/understudy/tools/understudy_replay.gd -- RECORDING res://path/your_game.gd [RESULT]
##
## RESULT (optional): a file to write the verdict to as well (where the console isn't visible).
##
## The game script must extend UnderstudyGame and be creatable with new() and no arguments.
## Exit code: 0 identical, 1 a difference (the first differing tick is printed, with your game's
## describe_difference() at the next full state), 2 bad arguments or file.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("usage: understudy_replay.gd -- RECORDING res://your_game.gd")
		quit(2)
		return
	var f := FileAccess.open(args[0], FileAccess.READ)
	var script = load(args[1])
	if f == null or script == null or f.get_buffer(4).get_string_from_ascii() != "USR1":
		print("cannot read the recording or the game script")
		quit(2)
		return
	var runner: UnderstudyRunner = null
	var ticks := 0
	var first_bad := -1
	var bad_detail := ""
	while f.get_position() < f.get_length():
		var kind := f.get_8()
		if kind == 83:  # 'S'
			var env := f.get_buffer(f.get_32())
			if runner == null:
				runner = UnderstudyRunner.new(script.new())
				runner.load_envelope(env)
			elif first_bad >= 0 and bad_detail == "" and UnderstudyRunner.read_envelope(env).tick >= first_bad:
				var ours := UnderstudyRunner.read_envelope(runner.envelope())
				var theirs := UnderstudyRunner.read_envelope(env)
				if ours.tick == theirs.tick:
					bad_detail = runner.game.describe_difference(ours.game, theirs.game)
		elif kind == 74 or kind == 76:  # 'J' / 'L'
			var id := f.get_16()
			if kind == 74:
				runner.add_player(id)
			else:
				runner.remove_player(id)
		elif kind == 84:  # 'T'
			var t := f.get_32()
			var n := f.get_8()
			for i in n:
				var id := f.get_16()
				var data := f.get_buffer(f.get_16())
				if not runner.inputs.has(id):
					runner.inputs[id] = {}
				runner.inputs[id][t] = data
			var want := f.get_64()
			if runner.tick != t - 1:
				runner.tick = t - 1
			runner.step()
			ticks += 1
			if first_bad < 0 and UnderstudyWire.state_hash(runner.envelope()) != want:
				first_bad = t
				print("first difference at tick %d" % t)
		else:
			print("broken recording at byte %d" % f.get_position())
			quit(2)
			return
	var verdict := "identical: %d ticks replayed, every state matches the recording" % ticks if first_bad < 0 else \
			"DIFFERENT from tick %d (of %d replayed): %s" % [first_bad, ticks, bad_detail if bad_detail != "" \
			else "(no full state after it to describe)"]
	print(verdict)
	if args.size() > 2:
		var out := FileAccess.open(args[2], FileAccess.WRITE)
		if out != null:
			out.store_line(verdict)
	quit(0 if first_bad < 0 else 1)
