class_name UnderstudyClient
extends RefCounted
## This machine's player. Remote mode: inputs from the game's input source, prediction (a copy of the match stepped
## ahead with our own inputs and everyone else's last ones, corrected on every host state), and failover
## measurements (snapshot gap, stalls). Local mode (this machine hosts): inputs go straight to the runner.

## Snapshots are spaced 2 ticks. Remote players can be drawn interp_ticks behind the newest snapshot, sized to the
## measured jitter: one snapshot interval + the jitter's 95th percentile + 1 tick, between 3 and 8 ticks. Our inputs
## aim to arrive slack_lo..slack_lo+2 ticks early, slack_lo growing with the same jitter.
const INTERP_MIN := 3.0
const INTERP_MAX := 8.0
const TICK_MS := 1000.0 / 60.0
const MAX_RESIM := 60  # ticks of prediction re-run per correction at most (beyond that: re-sync)

var session  # the owning UnderstudySession
var my_id := 0
var local := false
var runner: UnderstudyRunner = null  # the host's runner, in local mode
var pred: UnderstudyRunner = null  # our prediction, in remote mode
var tick := 0
var synced := false
var inputs := {}  # tick -> PackedByteArray
var others_last := {}  # player id -> their last input, from the newest host state
var snapshots: Array = []  # [tick, raw envelope] of recent host states, oldest first (for drawing others smoothly)
var newest_tick := -1
var render_clock := 0.0
var interp_ticks := 6.0
var jit95 := 0.0
var slack_lo := 1
var view_switch_ms := 70.0
var arrivals: Array = []
var slack := 0
var rtt_ms := 0.0
var planned := false  # a HANDOFF announced the next authority change

var view_mode := false  # showing the shadow's states because the host went quiet
var view_used := 0
var prev_tick := -1
var prev_epoch := 0
var prev_auth := 0
var prev_us := 0
var stall_start := 0
var stale_drops := 0

# stats, reset by the session each report
var stall_ms: Array = []
var recon_n := 0
var resim_ticks := 0
var pred_right := 0  # corrections where our prediction for that tick matched the host's state exactly (logging on)
var pred_wrong := 0
var pred_us: Array = []  # microseconds per predicted tick
var _pred_env := {}  # tick -> our predicted envelope (only while logging, to measure the above)


func _init(s, id: int) -> void:
	session = s
	my_id = id


func set_local(r: UnderstudyRunner) -> void:
	local = true
	runner = r
	pred = null
	prev_tick = -1
	snapshots.clear()
	newest_tick = -1
	stall_start = 0


func set_remote() -> void:
	local = false
	runner = null
	synced = false


func _make_input(t: int) -> PackedByteArray:
	var data = session.input_source.call(t) if session.input_source.is_valid() else PackedByteArray()
	return data if data is PackedByteArray else PackedByteArray()


## Local mode: the runner asks for our input for tick t.
func local_input(t: int) -> PackedByteArray:
	if inputs.has(t):
		return inputs[t]
	var data := _make_input(t)
	inputs[t] = data
	if inputs.size() > 180:
		_trim(t)
	return data


## Remote mode, once per physics frame. Returns true when new inputs were made.
func remote_tick(frame: int) -> bool:
	if local or not synced:
		return false
	var steps := 1
	if frame % 4 == 0:
		if slack < slack_lo:
			steps = 2
		elif slack > slack_lo + 2:
			steps = 0
	for i in steps:
		tick += 1
		inputs[tick] = _make_input(tick)
		_predict_step(tick)
	_trim(tick)
	render_clock += 0.85 if newest_tick >= 0 and render_clock + 1.0 > newest_tick else 1.0
	if newest_tick >= 0 and render_clock > newest_tick and stall_start == 0:
		stall_start = Time.get_ticks_usec()
	return steps > 0


func _predict_step(t: int) -> void:
	var use := others_last.duplicate()
	if inputs.has(t):
		use[my_id] = inputs[t]
	for id in use.keys():
		if not pred.players.has(id):
			use.erase(id)
	var t0 := Time.get_ticks_usec()
	pred.step_with(t, use)
	pred_us.append(Time.get_ticks_usec() - t0)
	if session.log_path != "":
		_pred_env[t] = pred.envelope()
		_pred_env.erase(t - 120)


func input_packet_inputs(newest: int) -> Array:
	var a: Array = []
	for t in [newest - 2, newest - 1, newest]:
		if inputs.has(t):
			a.append([t, inputs[t]])
	return a


## A host state: raw envelope for tick t, from authority (e, sender); `your_latest`: the newest input tick the host
## had from us.
func on_state(raw: PackedByteArray, t: int, e: int, sender: int, now_us: int, your_latest: int) -> void:
	if prev_tick >= 0 and (e != prev_epoch or sender != prev_auth):
		_log_switch(t, e, sender, now_us)
	if prev_tick >= 0 and e == prev_epoch and sender == prev_auth and t > prev_tick:
		_measure_jitter((now_us - prev_us) / 1000.0, (t - prev_tick) * TICK_MS)
	prev_tick = t
	prev_epoch = e
	prev_auth = sender
	prev_us = now_us
	if view_mode:
		view_mode = false
		session._log({"ev": "view_off", "epoch": e, "auth": sender})
	_display(raw, t, now_us)
	var target: float = t - interp_ticks
	if absf(target - render_clock) > 20.0:
		render_clock = target
	else:
		render_clock += (target - render_clock) * 0.1
	if local:
		return
	var env := UnderstudyRunner.read_envelope(raw)
	if env.is_empty() or not env.players.has(my_id):
		return
	others_last = env.last.duplicate()
	others_last.erase(my_id)
	slack = your_latest - t
	if not synced:
		_sync(raw, t)
		return
	if absi(slack) > 40:
		synced = false
		return
	_reconcile(raw, t)


## A state from the shadow while the host is quiet: shown instead (display only; authority moves by promotion).
func on_view(raw: PackedByteArray, t: int, now_us: int, silence_ms: float) -> void:
	if local or silence_ms < view_switch_ms:
		return
	if not view_mode:
		view_mode = true
		view_used += 1
		session._log({"ev": "view_on", "silence_ms": silence_ms, "newest": newest_tick, "view_tick": t})
	if t > newest_tick:
		_display(raw, t, now_us)
		if synced:
			var env := UnderstudyRunner.read_envelope(raw)
			if not env.is_empty():
				others_last = env.last.duplicate()
				others_last.erase(my_id)
				_reconcile(raw, t)


func _measure_jitter(interval_ms: float, expected_ms: float) -> void:
	arrivals.append(absf(interval_ms - expected_ms))
	if arrivals.size() > 90:
		arrivals.pop_front()
	if arrivals.size() < 20:
		return
	var s := arrivals.duplicate()
	s.sort()
	jit95 = s[int(s.size() * 0.95)]
	var want := clampf(2.0 + ceilf(jit95 / TICK_MS) + 1.0, INTERP_MIN, INTERP_MAX)
	interp_ticks = move_toward(interp_ticks, want, 0.05)
	slack_lo = maxi(1, ceili(jit95 / TICK_MS))
	view_switch_ms = clampf(2.0 * TICK_MS + jit95 + 10.0, 45.0, 100.0)


func _display(raw: PackedByteArray, t: int, now_us: int) -> void:
	if t > newest_tick:
		newest_tick = t
		snapshots.append([t, raw])
		if snapshots.size() > 10:
			snapshots.pop_front()
	if stall_start > 0 and newest_tick >= render_clock:
		var ms := (now_us - stall_start) / 1000.0
		stall_ms.append(ms)
		stall_start = 0
		if ms >= 17.0:
			session._log({"ev": "stall", "ms": ms})


func on_pong(sent_us: float) -> void:
	var r := (Time.get_ticks_usec() - sent_us) / 1000.0
	if not is_finite(r) or r < 0.0 or r > 2000.0:
		return
	rtt_ms = r if rtt_ms == 0.0 else lerpf(rtt_ms, r, 0.2)


## Where the authority's tick is right now, from the newest snapshot and our link latency.
func est_auth_tick() -> int:
	if prev_tick < 0:
		return 0
	var elapsed := (Time.get_ticks_usec() - prev_us) / 1000.0
	return prev_tick + int((elapsed + rtt_ms * 0.5) / TICK_MS)


func _sync(raw: PackedByteArray, t: int) -> void:
	tick = t + int(ceil(rtt_ms * 0.5 / TICK_MS)) + 3
	pred = UnderstudyRunner.new(session.game_factory.call())
	pred.load_envelope(raw)
	inputs.clear()
	for k in range(t + 1, tick + 1):
		_predict_step(k)
	synced = true
	render_clock = t - interp_ticks


## Back to the host's state for tick t, then forward again to our tick with our own inputs.
func _reconcile(raw: PackedByteArray, t: int) -> void:
	if t > tick or tick - t > MAX_RESIM:
		synced = false
		return
	if _pred_env.has(t):
		# (the envelope's input bytes are the host's, ours aren't known for t yet: compare the game part only)
		var ours := UnderstudyRunner.read_envelope(_pred_env[t])
		var theirs := UnderstudyRunner.read_envelope(raw)
		if not ours.is_empty() and not theirs.is_empty() and ours.game == theirs.game:
			pred_right += 1
		else:
			pred_wrong += 1
	pred.load_envelope(raw)
	for k in range(t + 1, tick + 1):
		_predict_step(k)
	recon_n += 1
	resim_ticks += tick - t


func _trim(t: int) -> void:
	for k in inputs.keys():
		if k < t - 120:
			inputs.erase(k)


## First state from a new authority: log the gap.
func _log_switch(t: int, e: int, sender: int, now_us: int) -> void:
	var gap := (now_us - prev_us) / 1000.0
	session._log({"ev": "switch", "from_e": prev_epoch, "to_e": e, "from": prev_auth, "to": sender, "gap_ms": gap,
		"last_tick": prev_tick, "first_tick": t, "planned": planned})
	session.authority_changed.emit(sender, gap, planned)
	planned = false
	while not snapshots.is_empty() and snapshots[-1][0] >= t:
		snapshots.pop_back()
	newest_tick = snapshots[-1][0] if not snapshots.is_empty() else -1
