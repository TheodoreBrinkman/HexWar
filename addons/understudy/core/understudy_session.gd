class_name UnderstudySession
extends Node
@warning_ignore_start("integer_division")  # whole-number division is intended here
## One player's end of a match, with no server: one player's machine hosts (runs the real match), the next in line
## shadows it (a warm copy that takes over within a few hundred milliseconds if the host disappears), the third is a
## standby with a 1 Hz cold copy for when both go at once. Everyone else is a player who predicts their own moves.
##
## Succession order (the roster): roster[0] host, [1] shadow, [2] standby, then everyone else. Authority is ranked by
## (epoch, then lower player id); peers accept state only from the highest-ranked authority they have seen, and a
## host that sees a higher rank steps down and rejoins as a player.
##
## Use: add it to the scene tree, set game_factory and input_source, then host() or join(). Physics must run at 60
## ticks a second (Project Settings > Physics > Common > Physics Ticks per Second), the default.

signal role_changed(role: String)  # "host", "shadow" or "client"
signal authority_changed(host_id: int, gap_ms: float, planned: bool)  # a new host's first state reached us
signal joined_match  # our player is in the host's state
signal player_joined(id: int)  # host only
signal player_left(id: int)  # host only
signal desync(tick: int, detail: String)  # shadow: the host's state differs from ours (strict mode games)
signal rejected(reason: int)  # UnderstudyWire.REJECT_BUILD or REJECT_FULL: we can't join this match
signal left  # we left (leave() or quit_gracefully() finished)

## Settings: set before host() or join().
var game_factory: Callable  # () -> a new UnderstudyGame
var input_source: Callable  # (tick: int) -> PackedByteArray: this player's input for that tick
var transport: UnderstudyTransport = null  # null: UnderstudyENetTransport
var player_id := 0  # 0: pick a random one
## Players must run the same game logic. Set this to something that changes whenever your rules change (a version
## string, a hash of your scripts); a joiner with another one is turned away.
var build_tag := ""
var detect_ms := 170.0  # the shadow takes over after this much host silence, confirmed by a majority
var max_players := 16
var view_on := true  # the shadow streams its own states while the host is quiet (display only)
var log_path := ""  # a JSON-lines event log (for tests and debugging); "" = none
var record_path := ""  # while this machine hosts, record the match here (UnderstudyRecorder, the replay tool)
var ctl_dir := ""  # tests: files in this folder ask this peer to quit (<id>.quit) or fake network faults

## Detection and voting. Each constant here fixed a real failover bug; see LESSONS.md before changing one.
const MAX_PLAYERS_HARD := 64
const EPOCH_JUMP_MAX := 8  # a newer epoch more than this far ahead of ours is never believed
const REPORT_FRESH_MS := 80.0  # votes older than this are stale: the player may have heard the host since
const HEARING_MS := 40.0  # decide only while the newest vote is this fresh: we must be hearing players right now
const REPORT_EARLY_MS := 100.0
const VOTE_OWN_MIN := 0.5  # a "host dead" vote needs the voter's own reported silence >= this share of the threshold
## A host stops sending once it has heard no inputs for detect_ms minus this margin. The shadow's silence clock
## starts at the host's last snapshot (up to one interval earlier), so without the margin a host back from a
## dropout just under the threshold can still send state after the shadow has decided to take over.
const CUTOFF_MARGIN_MS := 60.0
## A cut-off host resumes at once when its shadow provably can't take over: the host asks the shadow every frame
## (ASK) and the shadow answers with its silence. The answer came after the ask was sent, so the shadow's silence
## now is at most answer + time since that ask left; if that plus the trip our next snapshot takes is under
## detect_ms - this margin, our snapshot reaches the shadow before it could decide. A late packet only makes the
## bound worse, never better. (Aging the shadow's input reports by arrival time instead let a report held up in the
## network look fresh, and the host resumed after the shadow had taken over.) If our link died both ways, answers
## don't come and we wait as before; resuming then would show players state the shadow never had. Without a quick
## resume, one Wi-Fi spike on the host's incoming traffic is a certain takeover.
const QUICK_RESUME_MARGIN_MS := 20.0
## A host that cuts off again within this long of its previous cut-off has a shaky link: it hands its seat to the
## shadow as a planned handoff at once and stays in the match as a player (one flickering host link otherwise froze
## players for up to 0.66 s at a time).
const SHAKY_WINDOW_MS := 3000.0
## Links kept open ahead of need, down the succession order: Steam connections take 1-2 s to open, so the peers
## that may soon be host, shadow or standby must already be connected when roles move.
const PREOPEN := 5
const PLAYER_TIMEOUT_MS := 2000.0
## A player who just joined loads the game for the first time (shaders compile on the first frames: 1-2 s is
## common), so for JOIN_GRACE_MS after joining it may be silent this long.
const JOIN_GRACE_MS := 15000.0
const JOIN_TIMEOUT_MS := 6000.0
## A shadow silent this long hands the role to the next peer in line (its player stays in the match; silent players
## are only removed after PLAYER_TIMEOUT_MS). Short, because until the next shadow is warm a host crash can only go
## to the standby's older copy.
const SHADOW_SWAP_MS := 400.0
## After this long with host and shadow both silent, the standby's slow path (_nobody_hears) may take over.
const STANDBY_SLOW_MS := 500.0
## The standby waits this much longer when the shadow went silent clearly before the host (by more than this): the
## shadow was already gone, so this isn't a simultaneous failure, and a host Wi-Fi hiccup is the likelier cause.
const STANDBY_EXTRA_MS := 100.0
const HANDOFF_WAIT_MS := 150.0
const STATS_TICKS := 300
## The host's own player acts HOST_LEAD ticks ahead, like a remote player with a small buffer, so its inputs reach
## the shadow before the shadow simulates them. It also removes the listen-server input advantage.
const HOST_LEAD := 2
## The shadow sits at the host's last state and checks each host tick with the host's own inputs instead of running
## ahead. After two snapshot intervals plus measured jitter without one (so a single lost packet doesn't trigger it)
## it catches up to the present and runs ahead, streaming its view. When the host speaks again it rewinds to the last
## checked state and checks the gap.
const TRAIL_EXTRA_MS := 10.0
const APPLIED_TICKS := 8  # ticks of applied inputs per correction: covers three lost corrections
const QUIT_DELAY_US := 300000  # a leaving peer keeps its links this long so its last reliable messages get out

var my_id := 0
var port := 0
var net: UnderstudyTransport
var seed_link := -1  # joining: the link to the member we asked
var seed_addr := 0
var hosting := false
var link_of := {}  # player id -> link
var pid_of := {}  # link -> player id
var addrs := {}  # player id -> transport address

var epoch := 0
var auth_id := 0
var roster: Array = []
var role := "client"  # "client" | "shadow" | "host"
var runner: UnderstudyRunner = null  # host: the match; shadow: the warm copy
var shadow_warm := false
var corr_tick := -1
var corr_us := 0
var cold := PackedByteArray()  # standby: the host's newest full state (1 Hz)
var cold_us := 0
var client: UnderstudyClient

var st_view_bytes := 0
var shadow_since_us := 0
var last_auth_us := 0
var last_input_any_us := 0  # host: newest input from any other player
var paused_us := 0  # host: cut off from every player since, so no longer sending state
var host_catchup := 0  # host: ticks to simulate extra after a quick resume
var ask_heard := -1  # cut-off host: latest moment (our clock) the shadow is known to have heard us, from ANSWERs
var ask_trip_ms := 0.0  # ...and half that answer's round trip: how long our next snapshot takes to reach it
var answers: Array = []  # [link, data] ANSWERs made on arrival of an ASK, sent right after the poll
var cutoff_hist: Array = []  # host: when it cut off, recently (SHAKY_WINDOW_MS)
var handing_off := false  # host: sent a staying HANDOFF; waits to be replaced instead of resuming
var planned_stay := false  # shadow: the planned handoff keeps the old host in the match
var resume_us := 0
var resume_sends := 0
var last_shadow_us := 0  # standby: newest packet from the shadow
var roster_us := 0  # when the roster last changed hands
var reports := {}  # player id -> [silence_ms, received_usec, shadow_silence_ms]
var last_shadow_rx_us := 0  # player: newest packet of any kind from the shadow
var bad_links := {}  # links from peers running another build (REJECT sent)
var vote_tally := {}
var standby_log_us := 0
var rx_ring := {}  # tick -> raw envelope from ring_owner: baselines for deltas
var rx_ack := 0
var ring_owner := Vector2i(-1, -1)  # (epoch, sender) the ring's states came from; tick numbers are per authority
var sent_raw := {}  # host: tick -> raw envelope sent (delta baselines)
var acked := {}  # host: player id -> newest tick that player acked
var sent_us := {}  # host: tick -> when its snapshot went out (round trips from acks)
var forged := {}  # packets dropped because they claimed another identity or an unbelievable authority
var newer_says := {}  # host: player id -> [epoch, authority, usec] a newer authority its inputs name
var ping_sent: Array = []  # our last PING times: a PONG counts only if it echoes one of them
var last_heard := {}  # player id -> usec
var joined_us := {}  # host: player id -> when it joined here
var ever_joined := {}  # host: ids that were in this match (never reused: links are bound to them)
var planned_final := -1
var handoff_us := 0
var join_pending := false
var join_sent_us := 0
var hello_us := 0
var frame := 0
var quit_at := 0
var trail_live := false  # trailing shadow that caught up because the host went quiet
var trail_base := -1  # last host-checked tick before catching up
var pending_corr: Array = []  # shadow: host states received this frame, applied after dispatch
var _log_file: FileAccess = null
var _signalled_role := "client"
var _build := -1

# stats since the last report
var st_state_bytes: Array = []
var st_full_bytes: Array = []
var st_corrections := 0
var st_bytes_sent := 0
var st_bytes_recv := 0
var st_frame_us: Array = []
var st_decode_us: Array = []
var baseline_miss := 0


# --- public ----------------------------------------------------------------------------------------

## Start a new match on this machine, listening on `listen_port`.
func host(listen_port: int = 7000) -> Error:
	hosting = true
	return _start(listen_port)


## Join the match that the member at `address` is in (any member will do; it tells us who hosts). ENet addresses:
## UnderstudyENetTransport.address_of(ip, port). Steam: the member's SteamID.
func join(address: int, listen_port: int = 7001) -> Error:
	hosting = false
	seed_addr = address
	return _start(listen_port)


## Leave at once, without handing over (the match carries on through the shadow if we hosted).
func leave() -> void:
	_log({"ev": "leave", "role": role, "epoch": epoch})
	_shutdown()


## Leave cleanly: a host hands the match to its shadow first (no hitch for anyone), a player says goodbye.
func quit_gracefully() -> void:
	if net == null or quit_at > 0:
		return
	_log({"ev": "quit", "role": role, "epoch": epoch})
	if role == "host":
		# Final state first, then the handoff, both reliable on the same channel so they arrive in order.
		_send_state(true)
		var b := UnderstudyWire.begin(UnderstudyWire.HANDOFF)
		b.put_u16(epoch)
		b.put_u32(runner.tick)
		b.put_u8(0)
		for pid in link_of:
			_send(pid, b.data_array, true)
	else:
		var b := UnderstudyWire.begin(UnderstudyWire.BYE)
		b.put_u16(my_id)
		_send(auth_id, b.data_array, true)
		if roster.size() > 1:
			_send(roster[1], b.data_array, true)
	quit_at = Time.get_ticks_usec() + QUIT_DELAY_US


## The match as this machine should draw it: the real one if we host, else our prediction (null until synced).
func display_game() -> UnderstudyGame:
	if role == "host" and runner != null:
		return runner.game
	if client != null and client.synced and client.pred != null:
		return client.pred.game
	return null


## The tick display_game() is at.
func display_tick() -> int:
	if role == "host" and runner != null:
		return runner.tick
	return client.tick if client != null else 0


func is_host() -> bool:
	return role == "host"


## This build's id (from build_tag, Godot's version and the plugin's version).
func build_id() -> int:
	if _build < 0:
		var s := "%s|%s|%s" % [build_tag, Engine.get_version_info().get("hash", ""), UnderstudyVersion.VERSION]
		_build = UnderstudyWire.state_hash(s.to_utf8_buffer()) & 0xFFFFFFFF
	return _build


# --- setup -----------------------------------------------------------------------------------------

func _start(listen_port: int) -> Error:
	if not game_factory.is_valid():
		push_error("UnderstudySession: set game_factory before host() or join()")
		return ERR_UNCONFIGURED
	if Engine.physics_ticks_per_second != 60:
		push_warning("UnderstudySession: physics runs at %d ticks a second; Understudy assumes 60" % Engine.physics_ticks_per_second)
	port = listen_port
	my_id = player_id if player_id > 0 else _random_id()
	if log_path != "":
		_log_file = FileAccess.open(log_path, FileAccess.WRITE)
	net = transport if transport != null else UnderstudyENetTransport.new()
	net.peek = _peek
	net.connected.connect(_on_connected)
	net.disconnected.connect(_on_disconnected)
	net.packet.connect(_on_packet)
	net.outage.connect(func(ms: float) -> void: _log({"ev": "outage", "ms": ms, "role": role}))
	net.ready.connect(_on_net_ready)
	client = UnderstudyClient.new(self, my_id)
	var err := net.listen(port)
	if err != OK:
		push_error("UnderstudySession: cannot listen on %d (%s)" % [port, error_string(err)])
		net = null
		return err
	_log({"ev": "start", "id": my_id, "port": port, "pid": OS.get_process_id(), "build": "%08x" % build_id(),
		"host": hosting, "detect_ms": detect_ms})
	return OK


static func _random_id() -> int:
	return 1 + (Crypto.new().generate_random_bytes(2).decode_u16(0) % 65000)


## The transport can make connections (at once for ENet; after logon and relay setup for Steam).
func _on_net_ready() -> void:
	addrs[my_id] = net.local_address()
	_log({"ev": "net_ready", "addr": str(net.local_address())})
	if hosting:
		_start_as_host()
	else:
		seed_link = net.connect_to(seed_addr)
		hello_us = Time.get_ticks_usec()


func _shutdown() -> void:
	if runner != null and runner.recorder != null:
		runner.recorder.close()
	if role == "shadow" and runner != null:
		_log({"ev": "check_final", "check": runner.check.duplicate(), "why": "left"})
	if net != null:
		net.close()
		net = null
	if _log_file != null:
		_log_file.flush()
	left.emit()


func _log(d: Dictionary) -> void:
	if _log_file == null:
		return
	d["t"] = Time.get_unix_time_from_system()
	_log_file.store_line(JSON.stringify(d))


## Receive at the render rate so arrival times and failure detection aren't tied to the 60 Hz tick. Messages are
## still handled on the physics tick (dispatch), where the match steps.
func _process(_d: float) -> void:
	if net == null:
		return
	net.poll()
	_send_answers()
	_check_failover(Time.get_ticks_usec())
	if net != null:
		net.flush()
	_role_check()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and net != null:
		net.close()
		net = null


func _physics_process(_d: float) -> void:
	if net == null:
		return
	frame += 1
	var t0 := Time.get_ticks_usec()
	var was: String = role
	net.poll()
	_send_answers()
	net.dispatch()
	var now := Time.get_ticks_usec()
	if quit_at > 0:
		if now >= quit_at:
			_shutdown()
		return
	var step_host := role == "host" and _host_main(now)
	if client.remote_tick(frame):
		_send_input(now)
	elif role == "client" and not client.synced:
		_send_join_report(now)
	_check_failover(now)
	_check_join(now)
	if frame % 30 == 0:
		_ping()
		if ctl_dir != "":
			_ctl()
		if _log_file != null:
			_log_file.flush()  # (a crash loses at most half a second of log)
	if frame % STATS_TICKS == 0:
		_report()
	if step_host and role == "host":
		for i in 1 + mini(host_catchup, 10):
			runner.step()
		host_catchup = 0
		var t: int = runner.tick
		if t % 2 == 0:
			_send_state(false)
		if t % 60 == 0:
			_send_full()
	elif role == "shadow":
		var corrs := pending_corr
		pending_corr = []
		for c in corrs:
			_shadow_correction(c[0], c[1], c[2], c[3])
		_shadow_tick(now)
	if was != "client" and role == was:
		st_frame_us.append(Time.get_ticks_usec() - t0)
	_role_check()
	if net != null:
		net.flush()


## Tests: <ctl_dir>/<id>.quit leaves gracefully; <id>.fault holds "flicker <ms>", "flicker_in <ms>" or
## "hold <ms> <drain_ms>" (UnderstudyTransport); <id>.overload holds "<extra ms> <seconds>".
func _role_check() -> void:
	if role != _signalled_role:
		_signalled_role = role
		role_changed.emit(role)


func _ctl() -> void:
	var base := "%s/%d" % [ctl_dir, my_id]
	if FileAccess.file_exists(base + ".quit"):
		quit_gracefully()
		return
	for kind in ["fault", "overload"]:
		var path: String = "%s.%s" % [base, kind]
		if not FileAccess.file_exists(path):
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		var parts := f.get_as_text().strip_edges().split(" ") if f != null else PackedStringArray()
		f = null
		DirAccess.remove_absolute(path)
		if kind == "overload" and parts.size() == 2:
			net.overload_ms = float(parts[0])
			net.overload_until = Time.get_ticks_usec() + int(float(parts[1]) * 1e6)
		elif parts.size() >= 2 and parts[0] in ["flicker", "flicker_in"]:
			net.plan_flicker(float(parts[1]), my_id * 7 + frame, parts[0] == "flicker_in")
		elif parts.size() >= 3 and parts[0] == "hold":
			net.hold_inbound(float(parts[1]), float(parts[2]))
		_log({"ev": kind, "args": parts, "role": role, "epoch": epoch})


# --- roles -----------------------------------------------------------------------------------------

func _new_runner(keep_states: bool) -> UnderstudyRunner:
	var r := UnderstudyRunner.new(game_factory.call())
	r.keep_states = keep_states
	return r


func _start_as_host() -> void:
	role = "host"
	epoch = 1
	auth_id = my_id
	runner = _new_runner(false)
	_start_recording()
	runner.add_player(my_id)
	ever_joined[my_id] = true
	last_input_any_us = Time.get_ticks_usec()
	roster = [my_id]
	client.set_local(runner)
	join_pending = false
	_log({"ev": "host_start", "epoch": epoch})
	joined_match.emit()
	_broadcast_roster()


func _become_shadow() -> void:
	role = "shadow"
	pending_corr = []
	runner = _new_runner(true)
	shadow_warm = false
	trail_live = false
	shadow_since_us = Time.get_ticks_usec()
	reports.clear()
	_log({"ev": "shadow", "epoch": epoch, "host": auth_id})


func _stop_shadow() -> void:
	_log({"ev": "check_final", "check": runner.check.duplicate() if runner != null else {}, "why": "unshadow"})
	pending_corr = []
	role = "client"
	runner = null
	shadow_warm = false
	_log({"ev": "unshadow", "epoch": epoch})


func _promote(reason: String, silence: float) -> void:
	# Host states that arrived this frame from the old host are applied first.
	for c in pending_corr:
		_shadow_correction(c[0], c[1], c[2], c[3])
	pending_corr = []
	var old := auth_id
	var old_epoch := epoch
	# A shaky host handing over stays in the match as a player, last in line.
	var stay: bool = reason == "planned" and planned_stay and runner.has_player(old)
	_log({"ev": "check_final", "check": runner.check.duplicate(), "why": "promote"})
	epoch += 1
	auth_id = my_id
	role = "host"
	runner.keep_states = false
	runner.states.clear()
	if not stay:
		runner.remove_player(old)
		runner.inputs.erase(old)
	roster.erase(old)
	roster.erase(my_id)
	roster.push_front(my_id)
	if stay:
		roster.append(old)
	planned_final = -1
	planned_stay = false
	_after_promote("planned_stay" if stay else reason, old, old_epoch, silence,
			(Time.get_ticks_usec() - corr_us) / 1000.0)


## Double failure: host and shadow both gone. Resume from the 1 Hz cold copy on the current tick timeline.
func _promote_cold(silence: float) -> void:
	var old := auth_id
	var old_shadow: int = roster[1]
	var old_epoch := epoch
	if cold.is_empty():
		# No 1 Hz copy yet (we only just became standby): our own newest state from the host.
		cold = rx_ring[rx_ack] if rx_ring.has(rx_ack) else rx_ring[rx_ring.keys().max()]
		cold_us = last_auth_us
	var r := _new_runner(false)
	r.load_envelope(cold)
	var cold_tick: int = r.tick
	r.tick = maxi(r.tick, client.est_auth_tick())
	runner = r
	for id in [old, old_shadow]:
		r.remove_player(id)
		roster.erase(id)
	epoch += 1
	auth_id = my_id
	role = "host"
	roster.erase(my_id)
	roster.push_front(my_id)
	if not r.has_player(my_id):
		r.add_player(my_id)
	_log({"ev": "cold_state", "cold_tick": cold_tick, "resume_tick": r.tick,
		"cold_age_ms": (Time.get_ticks_usec() - cold_us) / 1000.0})
	_after_promote("cold", old, old_epoch, silence, (Time.get_ticks_usec() - cold_us) / 1000.0)


func _after_promote(reason: String, old: int, old_epoch: int, silence: float, since_corr: float) -> void:
	var now := Time.get_ticks_usec()
	reports.clear()
	shadow_warm = false
	sent_raw.clear()
	acked.clear()
	last_input_any_us = now
	paused_us = 0
	cutoff_hist.clear()
	handing_off = false
	client.set_local(runner)
	_start_recording()
	for id in runner.players:
		last_heard[id] = now
		ever_joined[id] = true
	runner.late = 0
	runner.fresh = 0
	_broadcast_roster()
	_send_state(false)
	_log({"ev": "promote", "reason": reason, "from_e": old_epoch, "epoch": epoch, "old": old,
		"tick": runner.tick, "silence_ms": silence, "since_corr_ms": since_corr,
		"players": runner.players.size(), "roster": roster})


func _start_recording() -> void:
	if record_path == "" or runner == null:
		return
	var path := record_path if epoch <= 1 else "%s.%d" % [record_path, epoch]
	runner.recorder = UnderstudyRecorder.new(path)
	runner.recorder.state(runner.envelope())


func _demote(why: String, new_epoch: int, new_auth: int) -> void:
	if runner != null and runner.recorder != null:
		runner.recorder.close()
	_log({"ev": "demote", "why": why, "epoch": epoch, "new_epoch": new_epoch, "new_auth": new_auth,
		"since_resume_ms": (Time.get_ticks_usec() - resume_us) / 1000.0 if resume_us > 0 else -1.0,
		"sent_since_resume": resume_sends})
	resume_us = 0
	role = "client"
	paused_us = 0
	cutoff_hist.clear()
	handing_off = false
	runner = null
	client.set_remote()
	epoch = new_epoch
	auth_id = new_auth
	rx_ring.clear()
	rx_ack = 0
	join_pending = true
	join_sent_us = 0


# --- per-tick --------------------------------------------------------------------------------------

## The host's per-tick work before stepping. False: don't step (cut off).
func _host_main(now: int) -> bool:
	if _host_cut_off(now):
		return false
	var t: int = runner.tick + 1
	runner.receive_input(my_id, t + HOST_LEAD, client.local_input(t + HOST_LEAD))
	# The host is a player too: its inputs go to the shadow like everyone else's.
	if roster.size() > 1:
		_send(roster[1], _input_packet(t + HOST_LEAD, 0.0), false)
	if t % 60 == 0:
		_broadcast_roster()
	# A silent shadow hands the role on quickly so succession recovers; silent players are removed much later.
	var shadow_id: int = roster[1] if roster.size() > 1 else -1
	if shadow_id >= 0 and roster.size() > 2 and (now - last_heard.get(shadow_id, now)) / 1000.0 > SHADOW_SWAP_MS \
			and (now - last_heard.get(roster[2], 0)) / 1000.0 < detect_ms:  # the next in line must be reachable
		roster.erase(shadow_id)
		roster.append(shadow_id)
		_log({"ev": "shadow_swap", "old": shadow_id, "new": roster[1], "roster": roster})
		_broadcast_roster()
	for id in runner.players.duplicate():
		if id == my_id:
			continue
		var limit := JOIN_TIMEOUT_MS if (now - joined_us.get(id, 0)) / 1000.0 < JOIN_GRACE_MS else PLAYER_TIMEOUT_MS
		if (now - last_heard.get(id, now)) / 1000.0 > limit:
			_drop_player(id, "timeout")
	return role == "host"


## A host that has heard no player for detect_ms - CUTOFF_MARGIN_MS has probably been replaced. It stops sending
## state, so its stale view never reaches players. It steps down when it sees the higher epoch (a snapshot, a roster,
## an input, or the shadow's ANSWER); it resumes at once when the shadow's answers prove it can't have taken over; if
## players are still following it after a second (nobody took over), it resumes. A second cut-off within
## SHAKY_WINDOW_MS hands the seat to the shadow instead.
func _host_cut_off(now: int) -> bool:
	if paused_us > 0:
		var paused_ms := (now - paused_us) / 1000.0
		_ask_shadow(now)
		var sh := _shadow_silence_bound(now)
		if not handing_off and last_input_any_us > paused_us and sh >= 0.0 \
				and sh + ask_trip_ms < detect_ms - QUICK_RESUME_MARGIN_MS:
			host_catchup = int(paused_ms / (1000.0 / 60.0))
			_log({"ev": "resume", "quick": true, "epoch": epoch, "paused_ms": paused_ms, "shadow_silence": sh,
				"trip_ms": ask_trip_ms})
			paused_us = 0
			resume_us = now
			resume_sends = 0
			return false
		if paused_ms > 1000.0 and (now - last_input_any_us) / 1000.0 < 100.0:
			var skipped := int((now - paused_us) / 1000.0 / (1000.0 / 60.0))
			runner.tick += skipped
			_log({"ev": "resume", "epoch": epoch, "paused_ms": paused_ms, "handing_off": handing_off})
			paused_us = 0
			handing_off = false
			resume_us = now
			resume_sends = 0
			return false
		return true
	# Only once another player has actually sent inputs: a fresh joiner needs a round trip before its first one.
	var heard := false
	for id in runner.latest:
		if id != my_id and runner.has_player(id):
			heard = true
			break
	if heard and (now - last_input_any_us) / 1000.0 >= detect_ms - CUTOFF_MARGIN_MS:
		paused_us = now
		ask_heard = -1
		var recent := cutoff_hist.filter(func(c: int) -> bool: return (now - c) / 1000.0 < SHAKY_WINDOW_MS)
		cutoff_hist = recent + [now]
		_log({"ev": "cutoff", "epoch": epoch, "tick": runner.tick})
		if not recent.is_empty() and roster.size() > 1:
			_shaky_handoff(now, recent)
		return true
	return false


## Cut off twice within SHAKY_WINDOW_MS: hand the seat to the shadow like a planned quit (final state, then
## HANDOFF, both reliable), but stay in the match. If our outgoing traffic still works the shadow takes over within a
## trip; if not, whichever comes first wins: the HANDOFF when the link returns, or the ordinary takeover (the late
## HANDOFF then carries an old epoch and is ignored).
func _shaky_handoff(now: int, recent: Array) -> void:
	handing_off = true
	_log({"ev": "shaky_handoff", "epoch": epoch, "tick": runner.tick, "to": roster[1],
		"since_prev_ms": (now - recent[-1]) / 1000.0})
	_send_state(true)
	var b := UnderstudyWire.begin(UnderstudyWire.HANDOFF)
	b.put_u16(epoch)
	b.put_u32(runner.tick)
	b.put_u8(1)
	for pid in link_of:
		_send(pid, b.data_array, true)


## Cut-off host: ask the shadow whether it still hears us (tiny, every frame, only while cut off, so an ASK never
## stands in for the snapshots whose silence the shadow is measuring).
func _ask_shadow(now: int) -> void:
	if roster.size() < 2:
		return
	var b := UnderstudyWire.begin(UnderstudyWire.ASK)
	b.put_u16(epoch)
	b.put_u16(my_id)
	b.put_u64(now)
	_send(roster[1], b.data_array, false)


## Cut-off host: the most the shadow's silence can be right now, from its best answer to an ask sent during this
## cut-off; -1 without one.
func _shadow_silence_bound(now: int) -> float:
	return (now - ask_heard) / 1000.0 if ask_heard >= 0 else -1.0


## Anyone: an ASK arrived. Answer from the arrival moment with our silence of the authority we follow; queued, sent
## right after the poll (not from inside the receive callback).
func _answer(link: int, data: PackedByteArray, at: int) -> void:
	if data.size() < 13:
		return
	var b := UnderstudyWire.begin(UnderstudyWire.ANSWER)
	b.put_u16(epoch)
	b.put_u16(auth_id)
	b.put_u16(mini(int((at - last_auth_us) / 1000), 65534) if last_auth_us > 0 else 65535)
	b.put_u64(data.decode_u64(5))
	answers.append([link, b.data_array])


func _send_answers() -> void:
	if answers.is_empty() or net == null:
		return
	var a := answers
	answers = []
	for m in a:
		net.send(m[0], m[1], false)


## Host: the shadow's answer. A newer authority demotes us at once; otherwise keep the best bound from answers to
## asks sent during this cut-off.
func _on_answer(r: StreamPeerBuffer, pid: int, now: int) -> void:
	var e := r.get_u16()
	var a := r.get_u16()
	var silence := r.get_u16()
	var sent := r.get_u64()
	if role != "host":
		return
	if _outranks(e, a, epoch, my_id):
		if roster.size() > 1 and pid == roster[1] and _credible(e, a, now):
			_demote("answer", e, a)  # only our own shadow's answer counts
		return
	if paused_us == 0 or e != epoch or a != my_id or roster.size() < 2 or pid != roster[1] or sent < paused_us \
			or silence >= 65535:
		return
	var heard := sent - silence * 1000
	if heard > ask_heard:
		ask_heard = heard
		ask_trip_ms = (now - sent) / 2000.0


func _shadow_tick(now: int) -> void:
	if not shadow_warm:
		return
	if not trail_live:
		if (now - corr_us) / 1000.0 < 4.0 * 1000.0 / 60.0 + client.jit95 + TRAIL_EXTRA_MS:
			_trail_idle(now)
			return
		trail_live = true
		trail_base = runner.tick
		var n := _catch_up(now)
		_log({"ev": "catchup", "ticks": n, "quiet_ms": (now - corr_us) / 1000.0})
	# Track the host's tick: newest correction + time since + one-way latency.
	var est := corr_tick + int(((now - corr_us) / 1000.0 + client.rtt_ms * 0.5) / (1000.0 / 60.0))
	var diff: int = est - runner.tick
	var steps := 1
	if diff > 30:
		runner.tick = est - 1
	elif diff > 2:
		steps = 2
	elif diff < -2:
		steps = 0
	for i in steps:
		runner.step()
	if view_on and steps > 0 and runner.tick % 2 == 1:
		var raw := runner.envelope()
		var pkt := _state_packet(UnderstudyWire.VIEW, 0, 0, PackedByteArray(), raw, 0, PackedByteArray())
		for pid in link_of:
			if pid != my_id and pid != auth_id:
				_send(pid, pkt, false)
				st_view_bytes += pkt.size()
	if roster.size() > 2:
		var b := UnderstudyWire.begin(UnderstudyWire.BEAT)
		b.put_u16(epoch)
		_send(roster[2], b.data_array, false)
	if planned_final >= 0 and (corr_tick >= planned_final or (now - handoff_us) / 1000.0 > HANDOFF_WAIT_MS):
		_promote("planned", (now - last_auth_us) / 1000.0)


## Trailing shadow while corrections arrive: nothing to simulate until the next one. Keep players and the standby
## hearing us, and take over at a planned handoff.
func _trail_idle(now: int) -> void:
	var b := UnderstudyWire.begin(UnderstudyWire.BEAT)
	b.put_u16(epoch)
	if roster.size() > 2:
		_send(roster[2], b.data_array, false)
	if frame % 2 == 0:
		for pid in link_of:
			if pid != my_id and pid != auth_id and (roster.size() <= 2 or pid != roster[2]):
				_send(pid, b.data_array, false)
	if planned_final >= 0 and (corr_tick >= planned_final or (now - handoff_us) / 1000.0 > HANDOFF_WAIT_MS):
		trail_live = true
		_catch_up(now)
		_promote("planned", (now - last_auth_us) / 1000.0)


## Simulate from the last host state up to the host's estimated present with our own inputs.
func _catch_up(now: int) -> int:
	var est := corr_tick + int(((now - corr_us) / 1000.0 + client.rtt_ms * 0.5) / (1000.0 / 60.0))
	var n := clampi(est - runner.tick, 0, 30)
	for i in n:
		runner.step()
	return n


func _check_failover(now: int) -> void:
	if last_auth_us == 0 or quit_at > 0 or net == null:
		return
	var silence := (now - last_auth_us) / 1000.0
	if role == "shadow":
		if shadow_warm and silence >= detect_ms and _majority(detect_ms, now):
			_promote("unplanned", silence)
	elif role == "client" and roster.size() > 2 and roster[2] == my_id:
		var shadow_silence := (now - maxi(last_shadow_us, roster_us)) / 1000.0
		var wait := detect_ms + (STANDBY_EXTRA_MS if shadow_silence - silence > STANDBY_EXTRA_MS else 0.0)
		if silence >= wait and shadow_silence >= detect_ms:
			var have_state: bool = not cold.is_empty() or not rx_ring.is_empty()
			var slow := minf(silence, shadow_silence) >= STANDBY_SLOW_MS
			if have_state and (_majority(detect_ms, now, true) or (slow and _nobody_hears(now))):
				_log({"ev": "standby_vote", "silence_ms": silence, "shadow_silence_ms": shadow_silence,
					"tally": vote_tally, "slow": slow})
				_promote_cold(silence)
			elif now - standby_log_us > 500000:
				standby_log_us = now
				_log({"ev": "standby_wait", "silence_ms": silence, "shadow_silence_ms": shadow_silence,
					"cold": not cold.is_empty(), "tally": vote_tally})


## Do most players also miss the authority? Players piggyback their silence on inputs to the shadow.
## Hearing no player at all means we are the one cut off, unless the match really has no other players.
## A report is aged to now: its silence plus the time since it arrived plus its trip here.
## Players that can't hear the shadow either have a local problem, so they abstain (Lifeguard's local health).
## The standby asks a different question, "are host and shadow both gone?": there a player that hears neither is a
## yes, and the majority is of every other player in the roster. Players only report to the standby once they lose
## the host, so one that isn't reporting still hears it (a no), as does one that still hears the shadow (the shadow
## will take over). Counting only the reporters let one player back from its own dropout outvote the rest. Votes
## must stay yes once they are yes: when "can't hear the shadow" meant abstain, every player's newest report dropped
## out a few ms after a double failure and a standby checking just after that never promoted.
func _majority(threshold: float, now: int, standby := false) -> bool:
	var n := 0
	var yes := 0
	var newest := 1e9
	var skipped := 0
	var trip: float = client.rtt_ms * 0.5
	for id in reports:
		if id == auth_id or id == my_id:
			continue
		var r: Array = reports[id]
		var age: float = (now - r[1]) / 1000.0
		newest = minf(newest, age)
		if age > REPORT_FRESH_MS:
			continue
		if standby:
			if r[2] >= 65535.0 or id == roster[1] or not roster.has(id):
				skipped += 1  # no shadow to judge, the shadow itself, or gone
				continue
			n += 1
			if _dead_vote(r[0], age, trip, threshold) and _dead_vote(r[2], age, trip, threshold):
				yes += 1
			continue
		if r[2] < 65535.0 and r[2] >= threshold:
			skipped += 1
			continue
		n += 1
		if _dead_vote(r[0], age, trip, threshold):
			yes += 1
	if standby:
		n = 0
		for id in roster:
			if id != auth_id and id != my_id and id != roster[1]:
				n += 1
	vote_tally = {"n": n, "yes": yes, "skipped": skipped, "newest_ms": newest}
	if n == 0:
		var others := 0
		for id in roster:
			if id != auth_id and id != my_id:
				others += 1
		return others == 0
	# During our own dropout the last votes only "age"; wait until we hear players again.
	if newest > HEARING_MS:
		return false
	return yes * 2 > n


## Slow path for the standby, after both have been silent to it for STANDBY_SLOW_MS: take over unless some player
## still hears the host or the shadow. The fast majority can be unreachable for good: a player still rejoining (a
## demoted host, for 1-2 s on Steam) sends no reports and counts as a no. Any fresh reporter counts here, even one
## missing from the roster. We must be hearing players now and at least one must say "both gone", or our own dropout
## would look like everyone's.
func _nobody_hears(now: int) -> bool:
	var trip: float = client.rtt_ms * 0.5
	var dead := 0
	var newest := 1e9
	for id in reports:
		if id == auth_id or id == my_id or id == roster[1]:
			continue
		var r: Array = reports[id]
		var age: float = (now - r[1]) / 1000.0
		newest = minf(newest, age)
		if age > REPORT_FRESH_MS:
			continue
		if not _dead_vote(r[0], age, trip, detect_ms):
			return false  # hears the host
		if r[2] < 65535.0 and not _dead_vote(r[2], age, trip, detect_ms):
			return false  # hears the shadow
		dead += 1  # hears neither (never having heard this shadow counts, a second in)
	return newest <= HEARING_MS and dead > 0


## A reported silence aged to now. Aging assumes the silence went on; that's only fair if the voter had itself seen
## a real gap. Otherwise at high ping (trip ~150 ms) every vote from a player who heard the host 15 ms ago reads as
## "dead".
func _dead_vote(silence: float, age: float, trip: float, threshold: float) -> bool:
	return silence >= threshold * VOTE_OWN_MIN and silence + age + trip >= threshold


func _check_join(now: int) -> void:
	if role == "host" or not (join_pending or auth_id == 0):
		return
	if join_pending and link_of.has(auth_id) and net.is_live(link_of[auth_id]) \
			and (now - join_sent_us) / 1000.0 > 1000.0:
		_send_join()
	if (now - hello_us) / 1000.0 > 4000.0:
		_hello()


# --- sending ---------------------------------------------------------------------------------------

func _send(pid: int, data: PackedByteArray, reliable: bool) -> void:
	if net != null and link_of.has(pid):
		net.send(link_of[pid], data, reliable)


func _hello() -> void:
	if seed_link < 0 or net == null:
		return
	hello_us = Time.get_ticks_usec()
	var b := UnderstudyWire.begin(UnderstudyWire.HELLO)
	b.put_u16(my_id)
	b.put_u64(net.local_address())
	b.put_u32(build_id())
	net.send(seed_link, b.data_array, true)


func _send_join() -> void:
	join_sent_us = Time.get_ticks_usec()
	_log({"ev": "join_sent"})
	var b := UnderstudyWire.begin(UnderstudyWire.JOIN)
	b.put_u16(my_id)
	b.put_u32(build_id())
	_send(auth_id, b.data_array, true)


func _send_input(now: int) -> void:
	var silence := 0.0 if last_auth_us == 0 else (now - last_auth_us) / 1000.0
	var data := _input_packet(client.tick, silence)
	_send(auth_id, data, false)
	if roster.size() > 1 and roster[1] != my_id:
		_send(roster[1], data, false)
	# Once the authority goes quiet the standby needs our silence reports to confirm a double failure.
	# Start early so fresh reports are already there when its own timer runs out.
	if silence >= REPORT_EARLY_MS and roster.size() > 2 and roster[2] != my_id:
		_send(roster[2], data, false)
	if role == "shadow":
		for inp in client.input_packet_inputs(client.tick):
			runner.receive_input(my_id, inp[0], inp[1])


## A player still joining (no synced inputs yet) reports its silence to the standby like everyone else, as an INPUT
## without inputs, once the authority has been quiet REPORT_EARLY_MS: without it a double failure while someone
## rejoins had no fast majority and waited for the slow path.
func _send_join_report(now: int) -> void:
	if last_auth_us == 0 or roster.size() < 3 or roster[2] == my_id:
		return
	var silence := (now - last_auth_us) / 1000.0
	if silence >= REPORT_EARLY_MS:
		_send(roster[2], _input_packet(client.tick, silence, false), false)


func _input_packet(newest: int, silence: float, with_inputs := true) -> PackedByteArray:
	var ins: Array = client.input_packet_inputs(newest) if with_inputs else []
	var b := UnderstudyWire.begin(UnderstudyWire.INPUT)
	b.put_u16(my_id)
	b.put_u16(epoch)
	b.put_u16(auth_id)
	b.put_u16(mini(int(silence), 65534))
	var shadow_silence := 65535
	if last_shadow_rx_us > 0 and roster.size() > 1 and roster[1] != my_id:
		shadow_silence = mini(int((Time.get_ticks_usec() - last_shadow_rx_us) / 1000), 65534)
	b.put_u16(shadow_silence)
	# Only ack snapshots from the authority we're addressing: a new host reuses the old host's tick numbers.
	b.put_u32(rx_ack if ring_owner == Vector2i(epoch, auth_id) else 0)
	b.put_u8(ins.size())
	for inp in ins:
		UnderstudyWire.put_input(b, inp[0], inp[1])
	return b.data_array


## STATE / FULL / VIEW: header, then (shadow only) the applied block, then the snapshot.
func _state_packet(type: int, flags: int, your_latest: int, applied: PackedByteArray, raw: PackedByteArray,
		base_tick: int, base: PackedByteArray, snap := PackedByteArray()) -> PackedByteArray:
	var b := UnderstudyWire.begin(type)
	b.put_u16(epoch)
	b.put_u16(my_id)
	b.put_u8(flags)
	b.put_u32(your_latest)
	b.put_data(applied)
	b.put_data(snap if not snap.is_empty() else UnderstudyWire.encode_snapshot(raw, base_tick, base))
	return b.data_array


func _applied_block(t: int) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	var ticks: Array = []
	for k in range(t - APPLIED_TICKS + 1, t + 1):
		if runner.applied.has(k):
			ticks.append(k)
	b.put_u8(ticks.size())
	for k in ticks:
		var src: Dictionary = runner.applied[k]
		b.put_u32(k)
		b.put_u8(src.size())
		for id in src:
			b.put_u16(id)
			b.put_u8(src[id][0])
			b.put_u16(src[id][1])
	return b.data_array


## Each player gets a delta against the newest snapshot it acked, or a full one; players with the same baseline share
## one encoding. The shadow's copy also carries the inputs the host applied (the trailing check).
func _send_state(final: bool) -> void:
	var raw := runner.envelope()
	var t: int = runner.tick
	sent_us[t] = Time.get_ticks_usec()
	sent_raw[t] = raw
	if t % 16 == 0:
		for k in sent_us.keys():
			if k < t - 64:
				sent_us.erase(k)
		for k in sent_raw.keys():
			if k < t - 64:
				sent_raw.erase(k)
	var shadow_id: int = roster[1] if roster.size() > 1 else -1
	var cache := {}
	var to := link_of.keys()
	for k in to.size():
		var pid: int = to[(k + t / 2) % to.size()]
		if pid == my_id:
			continue
		var bt: int = 0 if final else acked.get(pid, 0)
		if bt != 0 and (t - bt > 60 or not sent_raw.has(bt)):
			bt = 0
		if not cache.has(bt):
			cache[bt] = UnderstudyWire.encode_snapshot(raw, bt, sent_raw.get(bt, PackedByteArray()))
		var flags := UnderstudyWire.STATE_FINAL if final else 0
		var applied := PackedByteArray()
		if pid == shadow_id:
			flags |= UnderstudyWire.STATE_APPLIED
			applied = _applied_block(t)
		var pkt := _state_packet(UnderstudyWire.STATE, flags, runner.latest.get(pid, 0), applied, raw, bt,
				PackedByteArray(), cache[bt])
		_send(pid, pkt, final)
		if bt == 0:
			st_full_bytes.append(pkt.size())
		else:
			st_state_bytes.append(pkt.size())
	if resume_us > 0:
		resume_sends += 1
	if t % 120 == 0:
		_log({"ev": "h", "tick": t, "e": epoch, "a": my_id, "h": UnderstudyWire.state_hash(raw)})


func _send_full() -> void:
	if roster.size() > 2:
		_send(roster[2], _state_packet(UnderstudyWire.FULL, 0, 0, PackedByteArray(), runner.envelope(), 0,
				PackedByteArray()), true)


func _broadcast_roster() -> void:
	var b := UnderstudyWire.begin(UnderstudyWire.ROSTER)
	UnderstudyWire.roster_body(b, epoch, my_id, roster, addrs)
	var data := b.data_array
	for pid in link_of:
		_send(pid, data, true)


func _ping() -> void:
	if role == "host" or auth_id == 0:
		return
	var b := UnderstudyWire.begin(UnderstudyWire.PING)
	var t := float(Time.get_ticks_usec())
	ping_sent.append(t)
	if ping_sent.size() > 8:
		ping_sent.pop_front()
	b.put_double(t)
	_send(auth_id, b.data_array, false)


func _drop_player(id: int, why: String) -> void:
	if runner.has_player(id):
		runner.remove_player(id)
		player_left.emit(id)
	roster.erase(id)
	_log({"ev": "drop", "id": id, "why": why, "roster": roster})
	_broadcast_roster()


func _ensure_links() -> void:
	for i in mini(roster.size(), PREOPEN):
		var pid: int = roster[i]
		if pid != my_id and not link_of.has(pid) and addrs.has(pid):
			var link: int = net.connect_to(addrs[pid])
			if link >= 0:
				link_of[pid] = link
				pid_of[link] = pid


# --- receiving -------------------------------------------------------------------------------------

func _on_connected(link: int) -> void:
	if link == seed_link:
		_hello()
		return
	if pid_of.has(link):
		var b := UnderstudyWire.begin(UnderstudyWire.LINK)
		b.put_u16(my_id)
		b.put_u64(net.local_address())
		b.put_u32(build_id())
		net.send(link, b.data_array, true)
		if pid_of[link] == auth_id and join_pending:
			_send_join()


## A peer running another build: tell it, and ignore everything else it sends on this link.
func _reject(link: int, id: int, build: int, why: int) -> void:
	if why == UnderstudyWire.REJECT_BUILD:
		bad_links[link] = true
	var b := UnderstudyWire.begin(UnderstudyWire.REJECT)
	b.put_u32(build_id())
	b.put_u8(why)
	net.send(link, b.data_array, true)
	_log({"ev": "reject", "id": id, "why": why, "theirs": "%08x" % build, "mine": "%08x" % build_id()})


func _on_disconnected(link: int) -> void:
	var pid: int = pid_of.get(link, -1)
	pid_of.erase(link)
	if pid >= 0 and link_of.get(pid, -1) == link:
		link_of.erase(pid)


## Runs the moment a packet arrives, before dispatch: liveness only, from a few header bytes.
func _peek(link: int, data: PackedByteArray, at: int) -> void:
	if data.is_empty() or quit_at > 0 or bad_links.has(link):
		return
	var pid: int = pid_of.get(link, -1)
	if roster.size() > 1 and pid == roster[1] and pid != my_id:
		# Anything from the shadow shows it's alive: once promoted it sends snapshots instead of BEATs.
		last_shadow_rx_us = at
		last_shadow_us = at
	if data.size() < 5:
		return
	match data[0]:
		UnderstudyWire.ASK:
			_answer(link, data, at)
		UnderstudyWire.STATE:
			var e := data.decode_u16(1)
			var s := data.decode_u16(3)
			if s == pid and ((e == epoch and s == auth_id) or _outranks(e, s, epoch, auth_id) and _credible(e, s, at)):
				last_auth_us = at  # an authority is alive, possibly a newer one we haven't adopted yet
		UnderstudyWire.INPUT:
			if data.size() >= 16 and pid > 0 and data.decode_u16(1) == pid:
				reports[pid] = [float(data.decode_u16(7)), at, float(data.decode_u16(9))]


func _on_packet(link: int, data: PackedByteArray, at: int) -> void:
	if quit_at > 0 or bad_links.has(link) or net == null or data.is_empty():
		return
	var r := UnderstudyWire.reader(data)
	var type := r.get_u8()
	var pid: int = pid_of.get(link, -1)
	var now := at
	if pid > 0:
		last_heard[pid] = now
	match type:
		UnderstudyWire.HELLO:
			_on_hello(r, link)
		UnderstudyWire.ASSIGN:
			if link == seed_link:
				_on_assign(UnderstudyWire.read_roster(r))
		UnderstudyWire.LINK:
			var id := r.get_u16()
			var addr := r.get_u64()
			var build := r.get_u32()
			if build != build_id():
				_reject(link, id, build, UnderstudyWire.REJECT_BUILD)
				return
			# A link's player is set once, and on Steam only to the SteamID Steam saw connect (a LINK claiming someone
			# else's id would take over their connection).
			var who: int = net.remote_id(link)
			if id <= 0 or id == my_id or pid_of.get(link, id) != id or (who != 0 and addr != who) \
					or addrs.get(id, addr) != addr:
				_forged("link")
				return
			if not pid_of.has(link):
				_log({"ev": "link", "id": id, "verified": who != 0})
			addrs[id] = addr
			pid_of[link] = id
			link_of[id] = link
			last_heard[id] = now
		UnderstudyWire.ROSTER:
			var ro := UnderstudyWire.read_roster(r)
			if pid <= 0 or ro.host != pid:
				_forged("roster")  # only an authority sends its own roster
				return
			_on_roster(ro, now)
		UnderstudyWire.JOIN:
			var id := r.get_u16()
			var build := r.get_u32()
			if build != build_id():
				_reject(link, id, build, UnderstudyWire.REJECT_BUILD)
				return
			if id != pid:
				_forged("join")
				return
			_on_join(id, link, now)
		UnderstudyWire.REJECT:
			# Only the member we asked, or the host we are joining, can turn us away.
			if link != seed_link and not (join_pending and pid > 0 and pid == auth_id):
				_forged("reject")
				return
			var theirs := r.get_u32()
			var why := r.get_u8() if r.get_available_bytes() > 0 else UnderstudyWire.REJECT_BUILD
			_log({"ev": "rejected", "why": why, "mine": "%08x" % build_id(), "theirs": "%08x" % theirs})
			if why == UnderstudyWire.REJECT_ID and not client.synced and role == "client":
				_new_identity()
				return
			push_warning("UnderstudySession: rejected by the match (reason %d)" % why)
			rejected.emit(why)
			_shutdown()
		UnderstudyWire.INPUT:
			_on_input(r, now, pid)
		UnderstudyWire.STATE:
			_on_state(r, link, now, pid)
		UnderstudyWire.FULL:
			var fe := r.get_u16()
			var fs := r.get_u16()
			r.get_u8()
			r.get_u32()
			if fs != pid:
				_forged("full")
				return
			if fs != auth_id or fe != epoch:
				return  # stale: from an authority we've left
			if roster.size() > 2 and roster[2] == my_id:
				var d := UnderstudyWire.decode_snapshot(data, r.get_position(), Callable())
				if not d.is_empty():
					cold = d.raw
					cold_us = now
		UnderstudyWire.HANDOFF:
			var e := r.get_u16()
			var final := r.get_u32()
			var stay := r.get_u8() == 1
			if pid == auth_id and e == epoch:
				client.planned = true
				_log({"ev": "handoff_rx", "epoch": e, "final": final, "stay": stay})
				if role == "shadow":
					planned_final = final
					planned_stay = stay
					handoff_us = now
		UnderstudyWire.BYE:
			var id := r.get_u16()
			if id != pid:
				_forged("bye")
			elif role == "host":
				_drop_player(id, "bye")
		UnderstudyWire.PING:
			var b := UnderstudyWire.begin(UnderstudyWire.PONG)
			b.put_double(r.get_double())
			net.send(link, b.data_array, false)
		UnderstudyWire.PONG:
			var t := r.get_double()
			if pid > 0 and pid == auth_id and ping_sent.has(t):
				ping_sent.erase(t)
				client.on_pong(t)
			elif pid <= 0 or pid == auth_id:
				_forged("pong")  # (a late answer from an authority we've since left is just stale)
		UnderstudyWire.BEAT, UnderstudyWire.ASK:
			pass  # handled on arrival in _peek
		UnderstudyWire.ANSWER:
			_on_answer(r, pid, now)
		UnderstudyWire.VIEW:
			var e := r.get_u16()
			var sender := r.get_u16()
			r.get_u8()
			r.get_u32()
			if role == "client" and e == epoch and roster.size() > 1 and sender == roster[1] and sender == pid:
				var d := UnderstudyWire.decode_snapshot(data, r.get_position(), Callable())
				if not d.is_empty() and d.raw.size() >= 4:
					client.on_view(d.raw, d.raw.decode_u32(0), now,
							(Time.get_ticks_usec() - last_auth_us) / 1000.0 if last_auth_us > 0 else 0.0)


## Our id is taken in this match: pick another and ask again.
func _new_identity() -> void:
	var old := my_id
	my_id = _random_id()
	client.my_id = my_id
	addrs.erase(old)
	addrs[my_id] = net.local_address()
	join_pending = false
	auth_id = 0
	epoch = 0
	roster = []
	_log({"ev": "new_id", "old": old, "id": my_id})
	_hello()


## Any member: a joiner asks who hosts. Answer with our roster if we're in a match.
func _on_hello(r: StreamPeerBuffer, link: int) -> void:
	var id := r.get_u16()
	var addr := r.get_u64()
	var build := r.get_u32()
	if build != build_id():
		_reject(link, id, build, UnderstudyWire.REJECT_BUILD)
		return
	if auth_id == 0 or roster.is_empty():
		return  # not in a match (yet): the joiner asks again
	if id == 0 or (roster.has(id) and addrs.get(id, addr) != addr) or (role == "host" and ever_joined.has(id) \
			and not roster.has(id) and addrs.get(id, addr) != addr):
		_reject(link, id, build, UnderstudyWire.REJECT_ID)
		return
	var b := UnderstudyWire.begin(UnderstudyWire.ASSIGN)
	UnderstudyWire.roster_body(b, epoch, auth_id, roster, addrs)
	net.send(link, b.data_array, true)


## Rank authorities by epoch, then by lower player id, so two same-epoch claimants resolve identically everywhere.
static func _outranks(e1: int, a1: int, e2: int, a2: int) -> bool:
	return e1 > e2 or (e1 == e2 and a1 != a2 and (a2 == 0 or a1 < a2))


## May authority (e, a), heard on a's own link and outranking ours, replace ours? Only someone who could have been
## promoted: the shadow or standby (seats 1-2) for the next epoch or a same-epoch tie; after k failovers we missed,
## anyone in seats 1..2k, and only if we ourselves have heard nothing from our authority for the detection time (a
## host: no inputs). A player further down can't take a match that is still running.
func _credible(e: int, a: int, now: int) -> bool:
	var jump := e - epoch
	if jump < 0 or jump > EPOCH_JUMP_MAX:
		return false
	var seat := roster.find(a)
	if seat < 1:
		return false
	if seat <= 2 and jump <= 1:
		return true
	if seat > 2 * maxi(jump, 1):
		return false
	var quiet_from: int = last_input_any_us if role == "host" else last_auth_us
	return quiet_from == 0 or (now - quiet_from) / 1000.0 > detect_ms


func _forged(kind: String) -> void:
	forged[kind] = forged.get(kind, 0) + 1
	if forged[kind] == 1:
		_log({"ev": "forged", "kind": kind})


func _on_assign(r: Dictionary) -> void:
	if role == "host" or auth_id != 0 and not join_pending:
		return
	if r.ids.is_empty():
		return
	if not _outranks(r.epoch, r.host, epoch, auth_id) and not (r.epoch == epoch and r.host == auth_id):
		return
	epoch = r.epoch
	auth_id = r.host
	roster = r.ids
	addrs.merge(r.addrs, true)
	addrs[my_id] = net.local_address()
	join_pending = true
	join_sent_us = 0
	_apply_roster_roles()
	_ensure_links()
	_log({"ev": "assign", "epoch": epoch, "host": auth_id, "roster": roster})


func _on_roster(r: Dictionary, now: int) -> void:
	var same: bool = r.epoch == epoch and r.host == auth_id
	if not same and not _outranks(r.epoch, r.host, epoch, auth_id):
		return
	if not same and not _credible(r.epoch, r.host, now):
		_forged("roster_epoch")
		return
	if role == "host" and r.host != my_id:
		_demote("roster", r.epoch, r.host)
	var old_shadow: int = roster[1] if roster.size() > 1 else -1
	epoch = r.epoch
	auth_id = r.host
	roster = r.ids
	addrs.merge(r.addrs, true)
	addrs[my_id] = net.local_address()
	if not same:
		last_auth_us = Time.get_ticks_usec()
	if roster.size() > 1 and roster[1] != old_shadow:
		roster_us = Time.get_ticks_usec()
	if role == "client" and not roster.has(my_id) and not join_pending:
		# Dropped by an authority that thought we were gone (a cold takeover drops the silent shadow): join again, or
		# we'd watch the match without being in it.
		join_pending = true
		join_sent_us = 0
		_log({"ev": "rejoin", "epoch": epoch, "host": auth_id})
	_apply_roster_roles()
	_ensure_links()


func _apply_roster_roles() -> void:
	var want_shadow: bool = roster.size() > 1 and roster[1] == my_id
	if role == "client" and want_shadow:
		_become_shadow()
	elif role == "shadow" and not want_shadow:
		_stop_shadow()
	if roster.size() <= 2 or roster[2] != my_id:
		cold = PackedByteArray()


func _on_join(id: int, link: int, now: int) -> void:
	if role != "host":
		return
	if not runner.has_player(id):
		# Full at max_players heard from within the last second: a crashed player's seat (kept until it times out)
		# doesn't turn its replacement away; never more than 4 over.
		var live := 0
		for pid in runner.players:
			if pid == my_id or now - int(last_heard.get(pid, 0)) < 1000000:
				live += 1
		var cap := mini(max_players, MAX_PLAYERS_HARD - 4)
		if live >= cap or runner.players.size() >= cap + 4:
			_forged("join_full")
			_reject(link, id, build_id(), UnderstudyWire.REJECT_FULL)
			return
		runner.add_player(id)
		ever_joined[id] = true
		joined_us[id] = now
		_log({"ev": "join", "id": id, "tick": runner.tick})
		player_joined.emit(id)
	last_heard[id] = now
	last_input_any_us = now
	if not roster.has(id):
		roster.append(id)
	_broadcast_roster()


func _on_input(r: StreamPeerBuffer, now: int, pid: int) -> void:
	if r.get_available_bytes() < 15:
		return
	var id := r.get_u16()
	var e := r.get_u16()
	var a := r.get_u16()
	var silence := r.get_u16()
	var shadow_silence := r.get_u16()
	var ack := r.get_u32()
	var n := r.get_u8()
	if id != pid:
		_forged("input")  # inputs under another player's id would drive that player
		return
	if role == "host" and _outranks(e, a, epoch, my_id):
		# A player following a newer authority: step down once two players name the same one (one can lie), or one
		# when there is no second to ask.
		if not _credible(e, a, now):
			_forged("input_epoch")
			return
		newer_says[id] = [e, a, now]
		var n_say := 0
		for k in newer_says:
			var w: Array = newer_says[k]
			if w[0] == e and w[1] == a and now - w[2] < 1000000:
				n_say += 1
		if n_say >= mini(2, maxi(runner.players.size() - 2, 1)):
			_demote("input", e, a)
			return
	if role == "host" and id != my_id:
		last_input_any_us = now
		if e == epoch and a == my_id and ack > acked.get(id, 0):
			acked[id] = ack
	reports[id] = [float(silence), now, float(shadow_silence)]
	if runner == null:
		return
	for i in n:
		var inp := UnderstudyWire.get_input(r)
		if inp.is_empty():
			return
		runner.receive_input(id, inp[0], inp[1])


func _on_state(r: StreamPeerBuffer, link: int, now: int, pid: int) -> void:
	if r.get_available_bytes() < 9:
		return
	var e := r.get_u16()
	var sender := r.get_u16()
	if sender != pid:
		_forged("state")  # a snapshot naming someone else as its sender
		return
	var flags := r.get_u8()
	var your_latest := r.get_u32()
	var host_applied := {}
	if flags & UnderstudyWire.STATE_APPLIED:
		for i in r.get_u8():
			var k := r.get_u32()
			var src := {}
			for j in r.get_u8():
				var id := r.get_u16()
				var back := r.get_u8()
				src[id] = [back, r.get_u16()]
			host_applied[k] = src
	if _outranks(e, sender, epoch, auth_id) and not _credible(e, sender, now):
		_forged("state_epoch")
		return
	if _outranks(e, sender, epoch, auth_id):
		if role == "host":
			_demote("state", e, sender)
		elif role == "shadow" and sender != auth_id:
			_log({"ev": "foreign_authority", "epoch": e, "from": sender})
		epoch = e
		auth_id = sender
		rx_ring.clear()
		rx_ack = 0
	elif not (e == epoch and sender == auth_id):
		client.stale_drops += 1
		if role == "host":
			# A stale authority is still talking. Tell it who holds authority now so it steps down.
			var b := UnderstudyWire.begin(UnderstudyWire.ROSTER)
			UnderstudyWire.roster_body(b, epoch, my_id, roster, addrs)
			net.send(link, b.data_array, true)
		return
	last_auth_us = maxi(last_auth_us, now)
	if ring_owner != Vector2i(e, sender):
		rx_ring.clear()
		rx_ack = 0
		ring_owner = Vector2i(e, sender)
	var d0 := Time.get_ticks_usec()
	var d := UnderstudyWire.decode_snapshot(r.data_array, r.get_position(),
			func(bt: int) -> PackedByteArray: return rx_ring.get(bt, PackedByteArray()))
	st_decode_us.append(Time.get_ticks_usec() - d0)
	if d.is_empty() or d.raw.size() < 5:
		baseline_miss += 1
		return
	var raw: PackedByteArray = d.raw
	var t := raw.decode_u32(0)
	rx_ring[t] = raw
	if t > rx_ack:
		rx_ack = t
	if rx_ring.size() > 40:
		for k in rx_ring.keys():
			if k < t - 64:
				rx_ring.erase(k)
	if role == "shadow":
		pending_corr.append([raw, t, host_applied, now])
		if not shadow_warm:
			_log({"ev": "warm", "ms": (now - shadow_since_us) / 1000.0, "tick": t})
		shadow_warm = true
		corr_tick = t
		corr_us = now
	client.on_state(raw, t, e, sender, now, your_latest)
	if join_pending and UnderstudyRunner.read_envelope(raw).get("players", []).has(my_id):
		join_pending = false
		_log({"ev": "joined", "epoch": e, "host": sender, "tick": t})
		joined_match.emit()
	if t % 120 == 0:
		_log({"ev": "h", "tick": t, "e": e, "a": sender, "h": UnderstudyWire.state_hash(raw), "for": my_id})
	if flags & UnderstudyWire.STATE_FINAL:
		_log({"ev": "final_rx", "tick": t})


## Shadow: adopt one host state. Check the host's ticks up to it first (or come back from running ahead).
func _shadow_correction(raw: PackedByteArray, t: int, host_applied: Dictionary, now: int) -> void:
	runner.host_applied.merge(host_applied, true)
	if trail_live:
		# The host is back: drop our run-ahead, return to the last checked state and check the gap.
		var back: bool = t > trail_base and runner.rewind_to(trail_base)
		_log({"ev": "trail_resume", "tick": t, "was": runner.tick, "rewound": back,
			"quiet_ms": (now - corr_us) / 1000.0})
		if not back:
			runner.load_envelope(raw)
		trail_live = false
	if t > runner.tick:
		runner.check_and_adopt(t, raw)
		for diff in runner.differences:
			_log({"ev": "mismatch", "tick": diff[0], "detail": diff[1], "epoch": epoch, "host": auth_id})
			desync.emit(diff[0], diff[1])
		runner.differences.clear()
	st_corrections += 1


# --- stats -----------------------------------------------------------------------------------------

func _report() -> void:
	if _log_file == null:
		return
	var d := {"ev": "stats", "role": role, "epoch": epoch, "auth": auth_id, "roster": roster,
		"up_kbps": (net.bytes_sent - st_bytes_sent) * 8.0 / 1000.0 / (STATS_TICKS / 60.0),
		"down_kbps": (net.bytes_recv - st_bytes_recv) * 8.0 / 1000.0 / (STATS_TICKS / 60.0),
		"rtt_ms": client.rtt_ms, "slack": client.slack, "stale_drops": client.stale_drops,
		"interp_ms": client.interp_ticks * 1000.0 / 60.0, "jitter_ms": client.jit95, "baseline_miss": baseline_miss,
		"view_on": client.view_used, "view_kbps": st_view_bytes * 8.0 / 1000.0 / (STATS_TICKS / 60.0),
		"stalls": client.stall_ms, "recon": client.recon_n, "resim_ticks": client.resim_ticks,
		"pred": {"right": client.pred_right, "wrong": client.pred_wrong, "step_us": _pct(client.pred_us)},
		"forged": forged, "players": runner.players.size() if runner != null else -1,
		"state_bytes": _pct(st_state_bytes), "full_bytes": _pct(st_full_bytes), "decode_us": _pct(st_decode_us),
		"frame_us": _pct(st_frame_us), "corrections": st_corrections,
		"check": runner.check.duplicate() if runner != null and role == "shadow" else {},
		"step_us": _pct(runner.step_us) if runner != null else {}}
	_log(d)
	if runner != null:
		runner.step_us = []
	client.stall_ms = []
	client.recon_n = 0
	client.resim_ticks = 0
	client.pred_right = 0
	client.pred_wrong = 0
	client.pred_us = []
	st_bytes_sent = net.bytes_sent
	st_bytes_recv = net.bytes_recv
	st_view_bytes = 0
	st_state_bytes = []
	st_full_bytes = []
	st_decode_us = []
	st_frame_us = []
	st_corrections = 0
	baseline_miss = 0


static func _pct(a: Array) -> Dictionary:
	if a.is_empty():
		return {}
	var s := a.duplicate()
	s.sort()
	var sum := 0.0
	for v in s:
		sum += v
	return {"n": s.size(), "avg": sum / s.size(), "p50": s[s.size() / 2], "p99": s[mini(s.size() - 1,
		int(s.size() * 0.99))], "max": s[-1]}
