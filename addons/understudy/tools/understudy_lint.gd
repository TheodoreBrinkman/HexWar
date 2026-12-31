extends SceneTree
## Strict-mode lint: lists calls in your game's rules that can make two machines compute different matches.
##
##   godot --headless --path . -s addons/understudy/tools/understudy_lint.gd -- res://game/rules.gd [more files or folders]
##
## Point it at the scripts step() runs (not your drawing or UI code). A line ending in "# understudy: ok" is skipped.
## It reads text only: it can't see what a called function does, so a clean result is a good sign, not a proof.
## The proof is the replay tool (tools/understudy_replay.gd) run on each kind of machine you support.

const RULES := [
	["\\b(sin|cos|tan|asin|acos|atan|atan2|sinh|cosh|tanh|pow|exp|log|fmod|fposmod)\\s*\\(",
		"C library math: its last bits differ between systems. Use UnderstudyMath (dsin, dcos, datan2) or whole numbers"],
	["\\.(length|length_squared|normalized|dot|cross|angle|angle_to|angle_to_point|rotated|lerp|slerp|cubic_interpolate|distance_to|distance_squared_to|direction_to|move_toward|limit_length|bounce|reflect|slide|project)\\s*\\(",
		"engine vector math: may be compiled with fused multiply-add on some CPUs. Write it out on plain floats (UnderstudyMath.dlength)"],
	["\\b(Basis|Quaternion|Transform2D|Transform3D|Projection)\\b",
		"engine rotation types: fused multiply-add and C library trig inside"],
	["\\b(randf|randi|randf_range|randi_range|randfn|randomize)\\s*\\(",
		"the global random generator: not part of your saved state. Keep a seed in the state and step your own generator"],
	["\\bRandomNumberGenerator\\b",
		"a random generator: fine only if its seed and state are saved in save_state() and restored by load_state()"],
	["\\b(Time|OS)\\.",
		"the clock or the system: differs between machines. Step only on the tick number and inputs"],
	["\\bInput\\.",
		"reading the keyboard or mouse inside the rules: inputs must come through step()'s inputs"],
	["\\b(get_tree|get_node|get_viewport|get_world_2d|get_world_3d)\\s*\\(|\\$[A-Za-z_]",
		"the scene tree: physics bodies and nodes step on their own clock; keep the match in plain data"],
	["\\b(move_and_slide|move_and_collide|intersect_ray|intersect_shape|PhysicsServer[23]D|PhysicsDirectSpaceState)\\b",
		"Godot physics: not deterministic across machines and can't be rewound. Use your own collision on plain data"],
	["\\bfloat\\s*\\(\\s*[A-Za-z_]+\\.size\\(\\)\\s*\\)|\\b(snapped|snappedf|step_decimals)\\s*\\(",
		"check this float conversion or rounding: fine on plain floats, but keep it out of anything engine-side"],
]


func _init() -> void:
	var targets := OS.get_cmdline_user_args()
	if targets.is_empty():
		print("usage: understudy_lint.gd -- res://path/rules.gd [more files or folders]")
		quit(2)
		return
	var regs: Array = []
	for r in RULES:
		var re := RegEx.new()
		re.compile(r[0])
		regs.append([re, r[1]])
	var files: PackedStringArray = []
	for t in targets:
		_collect(t, files)
	var found := 0
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		var n := 0
		for line in text.split("\n"):
			n += 1
			var code := line.strip_edges()
			if code.begins_with("#") or code.ends_with("# understudy: ok"):
				continue
			var hash_at := code.find("#")
			if hash_at > 0 and code.count("\"", 0, hash_at) % 2 == 0:
				code = code.substr(0, hash_at)
			for r in regs:
				var m: RegExMatch = r[0].search(code)
				if m != null:
					print("%s:%d: %s\n    %s" % [path, n, r[1], line.strip_edges()])
					found += 1
	print("%d finding(s) in %d file(s)" % [found, files.size()])
	quit(1 if found > 0 else 0)


func _collect(path: String, out: PackedStringArray) -> void:
	if DirAccess.dir_exists_absolute(path):
		for d in DirAccess.get_directories_at(path):
			if not d.begins_with("."):
				_collect(path.path_join(d), out)
		for f in DirAccess.get_files_at(path):
			if f.get_extension() == "gd":
				out.append(path.path_join(f))
	elif FileAccess.file_exists(path):
		out.append(path)
