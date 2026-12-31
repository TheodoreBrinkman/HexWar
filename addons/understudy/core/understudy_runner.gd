class_name UnderstudyRunner
extends RefCounted
## Input buffering around one UnderstudyGame instance. On the host this is the real match. On the shadow it runs the
## same match from the same player inputs, checks each host state against its own, and adopts it.
##
## The world envelope (what snapshots carry): u32 tick, u8 n, n x (u16 player id, u16 length, that player's last
## applied input), then the game's save_state() bytes. The last inputs let players predict everyone else.

var game: UnderstudyGame
var tick := 0
var players: Array = []  # player ids, in join order
var inputs := {}  # player id -> {tick: PackedByteArray}
var latest := {}  # player id -> newest input tick received
var last_used := {}  # player id -> [tick, bytes] applied on the previous tick (repeated when the next one is late)
var fresh := 0  # distinct inputs received
var late := 0  # ...of which arrived after their tick had already been simulated
var keep_states := false  # the shadow keeps its recent envelopes, to check the host's and to rewind
var states := {}  # tick -> envelope bytes (keep_states)
var step_us: Array = []
## Where each player's input for a tick came from: 0 = their input for that tick, k = a repeat of their input for
## tick - k, 255 = none yet, plus a checksum of its bytes (a player that re-syncs can send two different inputs under
## one tick number, and host and shadow may each keep a different one). The host sends these to the shadow, which
## re-runs the host's ticks exactly.
var applied := {}  # tick -> {id: [back, checksum]}
var host_applied := {}  # shadow: the host's `applied`, from its corrections
var recorder: UnderstudyRecorder = null  # the host's recording, if any (UnderstudySession.record_path)
var check := {"n": 0, "same": 0, "differ": 0, "unverifiable": 0}  # the shadow's tick-by-tick check of the host
var differences: Array = []  # [tick, detail] since the session last read them
## Inputs further ahead of the match than this are dropped (players run a few ticks ahead; the trailing shadow sits
## a few ticks behind the host; 4 s covers a shadow catching up), and at most MAX_BUFFERED are kept per player.
const MAX_LEAD := 240
const MAX_BUFFERED := 400
const MAX_INPUT_BYTES := 1024
const KEEP_TICKS := 90


func _init(g: UnderstudyGame) -> void:
	game = g


func add_player(id: int) -> void:
	if players.has(id):
		return
	players.append(id)
	game.add_player(id)
	if recorder != null:
		recorder.player(true, id)


func remove_player(id: int) -> void:
	if not players.has(id):
		return
	players.erase(id)
	game.remove_player(id)
	last_used.erase(id)
	if recorder != null:
		recorder.player(false, id)


func has_player(id: int) -> bool:
	return players.has(id)


func receive_input(id: int, t: int, data: PackedByteArray) -> void:
	var buf: Dictionary
	if inputs.has(id):
		buf = inputs[id]
	else:
		buf = {}
		inputs[id] = buf
	# Only inputs near now: far-future ticks would pile up for ever and could take over another tick's input.
	if buf.has(t) or t <= tick - 60 or t > tick + MAX_LEAD or buf.size() >= MAX_BUFFERED \
			or data.size() > MAX_INPUT_BYTES:
		return
	buf[t] = data
	fresh += 1
	if t <= tick:
		late += 1
	if t > latest.get(id, -1):
		latest[id] = t


func step() -> void:
	var t0 := Time.get_ticks_usec()
	var t := tick + 1
	var use := {}
	var src := {}
	for id in players:
		var buf = inputs.get(id)
		var back := 255
		var data = null
		if buf != null and buf.has(t):
			data = buf[t]
			last_used[id] = [t, data]
			back = 0
		elif last_used.has(id):
			data = last_used[id][1]
			back = clampi(t - last_used[id][0], 1, 254)
		src[id] = [back, UnderstudyWire.input_sum(data) if data != null else 0]
		if data != null:
			use[id] = data
	game.step(t, use)
	tick = t
	applied[t] = src
	if keep_states:
		states[t] = envelope()
	if recorder != null:
		recorder.tick(t, use, envelope())
	_prune(t)
	step_us.append(Time.get_ticks_usec() - t0)


## Step with exactly these inputs (player id -> bytes), as a player's prediction does.
func step_with(t: int, use: Dictionary) -> void:
	game.step(t, use)
	tick = t


func envelope() -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u32(tick)
	b.put_u8(players.size())
	for id in players:
		b.put_u16(id)
		var lu = last_used.get(id)
		var data: PackedByteArray = lu[1] if lu != null else PackedByteArray()
		b.put_u16(data.size())
		b.put_data(data)
	b.put_data(game.save_state())
	return b.data_array


## The parts of an envelope without loading it: {"tick", "players": [ids], "last": {id: bytes}, "game": bytes}.
static func read_envelope(raw: PackedByteArray) -> Dictionary:
	if raw.size() < 5:
		return {}
	var b := StreamPeerBuffer.new()
	b.data_array = raw
	var t := b.get_u32()
	var n := b.get_u8()
	var ids: Array = []
	var last := {}
	for i in n:
		if b.get_available_bytes() < 4:
			return {}
		var id := b.get_u16()
		var k := b.get_u16()
		if b.get_available_bytes() < k:
			return {}
		ids.append(id)
		last[id] = b.get_data(k)[1] if k > 0 else PackedByteArray()
	return {"tick": t, "players": ids, "last": last, "game": raw.slice(b.get_position())}


func load_envelope(raw: PackedByteArray) -> bool:
	var e := read_envelope(raw)
	if e.is_empty():
		return false
	tick = e.tick
	players = e.players
	for id in last_used.keys():
		if not players.has(id):
			last_used.erase(id)
	for id in e.last:
		if e.last[id].is_empty():
			last_used.erase(id)
		else:
			last_used[id] = [tick, e.last[id]]
	game.load_state(e.game)
	return true


func _prune(t: int) -> void:
	if t % 60 != 0:
		return
	for k in applied.keys():
		if k < t - 60:
			applied.erase(k)
	for k in host_applied.keys():
		if k < t - 60:
			host_applied.erase(k)
	for k in states.keys():
		if k < t - KEEP_TICKS:
			states.erase(k)
	for id in inputs:
		var buf: Dictionary = inputs[id]
		for k in buf.keys():
			if k < t - KEEP_TICKS:
				buf.erase(k)
	for id in inputs.keys():
		if not players.has(id) and latest.get(id, 0) < t - 600:
			inputs.erase(id)
			latest.erase(id)


## Shadow, trailing check: our match sits at the host's last state. Re-run the host's ticks up to this one with
## exactly the inputs the host applied and compare. "Same" is the normal case for a game that follows the strict
## rules; a difference means the host computed something else (cheating, or a bug that makes machines disagree).
## Then adopt the host's state, which costs nothing when it matched.
func check_and_adopt(host_tick: int, host_raw: PackedByteArray) -> void:
	var ok := host_tick > tick
	while ok and tick < host_tick:
		ok = _step_applied(tick + 1)
	if ok:
		check.n += 1
		var ours: PackedByteArray = states.get(host_tick, PackedByteArray())
		if ours == host_raw:
			check.same += 1
			return  # nothing to adopt
		check.differ += 1
		var e_ours := read_envelope(ours)
		var e_host := read_envelope(host_raw)
		var detail := game.describe_difference(e_ours.get("game", ours), e_host.get("game", host_raw)) \
				if not e_ours.is_empty() and not e_host.is_empty() else "envelopes differ"
		if detail == "" and e_ours.get("players", []) != e_host.get("players", []):
			detail = "player lists differ: %s vs %s" % [e_ours.get("players"), e_host.get("players")]
		elif detail == "" and e_ours.get("tick") != e_host.get("tick"):
			detail = "ticks differ: %s vs %s" % [e_ours.get("tick"), e_host.get("tick")]
		elif detail == "":
			for id in e_host.get("last", {}):
				if e_ours.get("last", {}).get(id) != e_host.last[id]:
					detail = "player %d's last input differs: %s vs %s" % [id, e_ours.get("last", {}).get(id),
						e_host.last[id]]
					break
		differences.append([host_tick, detail])
	else:
		check.unverifiable += 1
	load_envelope(host_raw)  # (its last inputs are the host's: ours may include one the host never had)
	if keep_states:
		states[host_tick] = host_raw


## Shadow: return to an earlier tick we computed (kept in `states`), dropping everything after it.
func rewind_to(t: int) -> bool:
	if not states.has(t):
		return false
	load_envelope(states[t])
	for k in states.keys():
		if k > t:
			states.erase(k)
	return true


## One tick with the host's applied inputs. False (and no step) if we lack one of them or the player sets differ.
func _step_applied(t: int) -> bool:
	var src = host_applied.get(t)
	if src == null or src.size() != players.size():
		return false
	var use := {}
	for id in players:
		var e = src.get(id)
		if e == null:
			return false
		if e[0] == 255:
			continue
		var data = inputs.get(id, {}).get(t - e[0])
		if data == null or UnderstudyWire.input_sum(data) != e[1]:
			return false
		use[id] = data
	for id in use:
		last_used[id] = [t - src[id][0], use[id]]
	game.step(t, use)
	tick = t
	applied[t] = src
	if keep_states:
		states[t] = envelope()
	_prune(t)
	return true
