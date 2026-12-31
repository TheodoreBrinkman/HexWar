class_name HexWarMatch
extends UnderstudyGame
## What Understudy replicates for HexWar: the lobby (seats, rules, ready flags) and, once the battle starts, the
## ordered log of every player decision. The battle itself is not stepped from here (it animates and awaits, which a
## 60 Hz tick function can't); every machine's battle replays the same log through the same seeded rules instead.
##
## Because this log is the whole state, the shadow / standby copies Understudy keeps always hold everything a new
## host needs: when the host dies the next player takes over with the full log, and nobody's battle notices.
##
## step() only appends and validates; it is pure (no clock, scene tree or random numbers) as Understudy requires.

const MatchRules = preload("res://game/net/match_rules.gd")

const MAX_NAME := 20
const MAX_ARG_ITEMS := 16

var version := 0 # bumped on every change, so the UI knows when to redraw
var started := false
var seed_value := 0
var rules: Dictionary = {}
var seats: Array = [] # {id, name, faction, force (comma separated unit ids), ready, left}
var log: Array = [] # {tick, team, kind, args}: decisions in the order the host applied them
var seqs: Dictionary = {} # player id -> newest command number applied (commands are resent until sure; repeats are ignored)
var last_tick := 0


func _init() -> void:
	rules = default_rules()


static func default_rules() -> Dictionary:
	return MatchRules.new().to_dict() # replicated as plain data; MatchRules is the typed view


## True for a plain unit / faction id. step() may not look at local data (the mods installed differ per machine), so it
## only checks the shape of ids; the host checks the forces against the real data before starting.
static func id_ok(text: String) -> bool:
	if text == "" or text.length() > 48:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 65 and c <= 90) or (c >= 48 and c <= 57) or c == 95 or c == 45):
			return false
	return true


## A player's command as the bytes that travel (one per tick at most; the same seq is repeated until it is sure).
static func encode(seq: int, kind: String, args: Array) -> PackedByteArray:
	return var_to_bytes([seq, kind, args])


## Empty when `ids` is a legal force for `faction` under `rules`, otherwise why not.
static func force_problem(rules_in: Dictionary, faction: String, ids: Array) -> String:
	var cost := GameSetup.force_cost(ids)
	if ids.size() < int(rules_in["min"]):
		return "needs at least %d elements." % int(rules_in["min"])
	if ids.size() > int(rules_in["max"]):
		return "has more than %d elements." % int(rules_in["max"])
	if cost > int(rules_in["budget"]):
		return "is over budget (Class %d > %d)." % [cost, int(rules_in["budget"])]
	var available := UnitDB.ids_for(faction)
	for id: String in ids:
		if not available.has(id):
			return "uses a unit that is not allowed."
	return ""


static func split_force(csv: String) -> Array:
	var out: Array = []
	for part in csv.split(",", false):
		out.append(part)
	return out


# --- UnderstudyGame ---------------------------------------------------------------------
func add_player(id: int) -> void:
	if started or seats.size() >= GameSetup.MAX_PLAYERS or _seat_of(id) >= 0:
		return
	seats.append({"id": id, "name": "Player %d" % (seats.size() + 1), "faction": "", "force": "", "ready": false, "left": false})
	version += 1


func remove_player(id: int) -> void:
	var team := _seat_of(id)
	if team < 0:
		return
	if not started:
		seats.remove_at(team) # in the lobby the seat simply goes away (everyone ready-ing up again is not needed)
	elif not bool(seats[team]["left"]):
		seats[team]["left"] = true
		log.append({"tick": last_tick, "team": team, "kind": "left", "args": [str(seats[team]["name"])]})
	version += 1


func step(tick: int, inputs: Dictionary) -> void:
	last_tick = tick
	var ids: Array = inputs.keys()
	ids.sort()
	for id in ids:
		var data: PackedByteArray = inputs[id]
		if data.is_empty():
			continue
		var msg = bytes_to_var(data) # (without objects: safe on untrusted bytes)
		if not (msg is Array) or (msg as Array).size() != 3:
			continue
		if not (msg[0] is int) or not (msg[1] is String) or not (msg[2] is Array):
			continue
		var seq: int = msg[0]
		if seq <= int(seqs.get(id, 0)):
			continue # a repeat of a command already applied
		seqs[id] = seq
		version += 1
		_apply(tick, int(id), msg[1], msg[2])


func save_state() -> PackedByteArray:
	return var_to_bytes({
		"v": version, "s": started, "seed": seed_value, "r": rules, "p": seats, "l": log, "q": seqs, "t": last_tick,
	})


func load_state(data: PackedByteArray) -> void:
	var d = bytes_to_var(data)
	if not (d is Dictionary):
		return
	version = int(d.get("v", 0))
	started = bool(d.get("s", false))
	seed_value = int(d.get("seed", 0))
	rules = d.get("r", default_rules())
	seats = d.get("p", [])
	log = d.get("l", [])
	seqs = d.get("q", {})
	last_tick = int(d.get("t", 0))


func describe_difference(a: PackedByteArray, b: PackedByteArray) -> String:
	var x = bytes_to_var(a)
	var y = bytes_to_var(b)
	if x is Dictionary and y is Dictionary:
		for key in x:
			if x[key] != y.get(key):
				return "HexWar match differs in '%s'" % key
	return super.describe_difference(a, b)


# --- Commands ---------------------------------------------------------------------------------
func _seat_of(id: int) -> int:
	for i in seats.size():
		if int(seats[i]["id"]) == id:
			return i
	return -1


func _apply(tick: int, id: int, kind: String, args: Array) -> void:
	var team := _seat_of(id)
	if team < 0:
		return
	match kind:
		"hello":
			if not started and args.size() == 1 and args[0] is String:
				var cleaned := (args[0] as String).strip_edges().left(MAX_NAME)
				seats[team]["name"] = cleaned if cleaned != "" else "Player %d" % (team + 1)
		"rules":
			# Only the first seat (the lobby leader) sets the rules; everyone has to ready up again.
			if started or team != 0 or args.size() != 7:
				return
			if not (args[6] is Array) or (args[6] as Array).size() > 16:
				return
			var mod_entries: Array = []
			for entry in args[6]:
				if not (entry is String) or not Mods.is_valid_entry(entry) or mod_entries.has(entry):
					return
				mod_entries.append(entry)
			if not (args[0] is String) or not GameSetup.SHAPES.has(args[0]):
				return
			if not (args[4] is String) or not Biome.is_valid(args[4]):
				return
			if not (args[5] is String):
				return
			var low := clampi(int(args[2]), 1, 30)
			var new_rules: RefCounted = MatchRules.from_dict(rules)
			new_rules.shape = args[0]
			new_rules.biome = args[4]
			new_rules.env = BattleEnv.encode(BattleEnv.decode(args[5]))
			new_rules.budget = clampi(int(args[1]), 1, 99)
			new_rules.min_elements = low
			new_rules.max_elements = clampi(int(args[3]), low, 30)
			new_rules.mods = mod_entries # the table layout (field) is kept
			rules = new_rules.to_dict()
			for seat: Dictionary in seats:
				seat["ready"] = false
		"field":
			# The lobby leader sets the height-map table (an empty layout goes back to the hex map).
			if started or team != 0 or args.size() != 1 or not (args[0] is Dictionary):
				return
			var cleaned_layout := FieldLayout.sanitize(args[0]) if not (args[0] as Dictionary).is_empty() else {}
			if cleaned_layout.is_empty() and not (args[0] as Dictionary).is_empty():
				return # unusable layout: keep the old one
			rules["field"] = cleaned_layout
			for seat: Dictionary in seats:
				seat["ready"] = false
		"seat":
			if started or args.size() != 3 or not (args[0] is String) or not (args[1] is String):
				return
			var faction: String = args[0]
			if faction != "" and not id_ok(faction):
				faction = ""
			var ids: Array = []
			for unit_id: String in split_force(args[1]):
				if id_ok(unit_id) and ids.size() < 30:
					ids.append(unit_id)
			seats[team]["faction"] = faction
			seats[team]["force"] = ",".join(ids)
			# Only the shape of the force is checked here (see id_ok); costs and unit availability are checked by the
			# player before readying and by the leader before starting.
			seats[team]["ready"] = bool(args[2]) and ids.size() >= int(rules["min"]) and ids.size() <= int(rules["max"])
		"start":
			if started or team != 0 or seats.size() < GameSetup.MIN_PLAYERS or args.size() != 1:
				return
			for seat: Dictionary in seats:
				if not bool(seat["ready"]):
					return
			started = true
			seed_value = int(args[0])
		"input":
			# One decision of the battle: [kind, args]. Only the seat's own player can make it (team = their seat).
			if not started or bool(seats[team]["left"]) or args.size() != 2 or not (args[0] is String):
				return
			var payload = _clean(args[1], 0)
			if not (payload is Array):
				return
			log.append({"tick": tick, "team": team, "kind": args[0], "args": payload})


## Only plain, small values are allowed in a decision (they come from other machines).
func _clean(value, depth: int):
	match typeof(value):
		TYPE_INT, TYPE_BOOL, TYPE_VECTOR2I:
			return value
		TYPE_STRING:
			return value if (value as String).length() <= 64 else null
		TYPE_ARRAY:
			if depth > 2 or (value as Array).size() > MAX_ARG_ITEMS:
				return null
			var out: Array = []
			for item in value:
				var cleaned = _clean(item, depth + 1)
				if cleaned == null and item != null:
					return null
				out.append(cleaned)
			return out
		TYPE_NIL:
			return null
	return null
