class_name UnderstudyTransport
extends RefCounted
@warning_ignore_start("integer_division")  # whole-number division is intended here
## Packet transport, shared part. Backends (UnderstudyENetTransport for LAN, direct IP and local tests;
## UnderstudySteamTransport for Steam Datagram Relay) extend it and implement listen, local_address, connect_to,
## _service, _raw, _backend_flush and close; everything above them (impairment, arrival stamps, dispatch) is shared.
##
## Links are local handles to one remote process. The session maps links to player ids with a LINK message.
## An address is a 64-bit number the backend can dial: IPv4 and port for ENet, a SteamID for Steam.
## Optional simulated one-way latency, jitter and loss are applied on send, so local runs can model a real
## network. Loss applies to unreliable packets only; reliable packets keep their order.
## Burst outages model a Wi-Fi dropout on this machine's link: at random times the link goes dead both ways for
## a log-normal duration. Unreliable packets are lost; reliable ones are held until it comes back.

signal connected(link: int)
signal disconnected(link: int)
signal packet(link: int, data: PackedByteArray, at_us: int)
signal outage(ms: float)
signal ready  # the backend can accept and make connections (Steam: after logon and relay setup)

var latency_ms := 0.0
var jitter_ms := 0.0
var loss := 0.0
var rng := RandomNumberGenerator.new()
var bytes_sent := 0
var bytes_recv := 0
var burst_every_s := 0.0  # mean seconds between outages, 0 = off
var burst_median_ms := 80.0
var burst_sigma := 0.9
var burst_rng := RandomNumberGenerator.new()
## Wi-Fi-like jitter: 90% of packets within 5 ms, 9% 5-40 ms, 0.9% 40-100 ms, 0.1% 100-150 ms, instead of
## uniform 0..jitter_ms.
var jitter_tail := false
## Host upload overloaded (someone else in the house saturating it): every send waits this much longer until then.
var overload_ms := 0.0
var overload_until := 0

var _live := {}  # link -> true once connected
var _next := 1
var _q: Array = []  # [release_usec, link, data, reliable]
var _rel_last := {}  # link -> release_usec of last queued reliable packet
var _out_until := 0
var _next_outage := 0
var _rx_hold: Array = []  # [link, data] reliable packets received during an outage
## Test faults (tests/harness.py). Planned outages:
## [start_usec, end_usec, inbound_only]: the link dead both ways like a burst, or only its incoming half. Inbound hold: every received packet waits until the hold ends, then the
## queue drains in order over drain_us, like a Wi-Fi link that buffered traffic instead of dropping it.
var _plan: Array = []
var _in_dead_until := 0  # incoming half dead (planned inbound-only outage)
var _in_hold_until := 0
var _in_drain_us := 0
var _in_held: Array = []  # [link, data] waiting for the hold to end
var _in_rel: Array = []  # [release_usec, link, data] draining
var _inbox: Array = []  # [link, data, arrival_usec] waiting for dispatch()
var peek: Callable  # called on arrival with (link, data, arrival_usec), before dispatch


func listen(_addr: int) -> Error:
	return ERR_UNAVAILABLE


## The address other peers dial to reach us.
func local_address() -> int:
	return 0


func connect_to(_addr: int) -> int:
	return -1


## Who is on the other end of a link, as the backend itself knows it (Steam: the SteamID Steam authenticated), or
## 0 if the backend can't tell (ENet). Sessions check a LINK's claimed address against it.
func remote_id(_link: int) -> int:
	return 0


func is_ready() -> bool:
	return true


func is_live(link: int) -> bool:
	return _live.has(link)


func in_outage() -> bool:
	return Time.get_ticks_usec() < _out_until


func send(link: int, data: PackedByteArray, reliable: bool) -> void:
	if not _live.has(link):
		return
	if not reliable and loss > 0.0 and rng.randf() < loss:
		return
	var now := Time.get_ticks_usec()
	var down := now < _out_until
	if down and not reliable:
		return
	var loaded := now < overload_until
	if latency_ms <= 0.0 and jitter_ms <= 0.0 and not down and not loaded and not jitter_tail:
		_raw(link, data, reliable)
		return
	var delay := latency_ms + (overload_ms if loaded else 0.0)
	if not reliable:
		delay += _jitter()
	var at := now + int(delay * 1000.0)
	if down:
		at = maxi(at, _out_until)
	if reliable:
		at = maxi(at, _rel_last.get(link, 0))
		_rel_last[link] = at
	_q.append([at, link, data, reliable])


func _jitter() -> float:
	if not jitter_tail:
		return rng.randf() * jitter_ms
	var r := rng.randf()
	if r < 0.9:
		return rng.randf() * 5.0
	if r < 0.99:
		return 5.0 + rng.randf() * 35.0
	if r < 0.999:
		return 40.0 + rng.randf() * 60.0
	return 100.0 + rng.randf() * 50.0


func poll() -> void:
	_tick_outage()
	flush()
	_service()


func _service() -> void:
	pass


## Backends report received packets here.
func _received(link: int, data: PackedByteArray, reliable: bool) -> void:
	bytes_recv += data.size()
	var now := Time.get_ticks_usec()
	if now < _in_hold_until:
		_in_held.append([link, data])
		return
	if not _in_rel.is_empty():
		_in_rel.append([maxi(now, _in_rel[-1][0]), link, data])  # behind the queue that is still draining
		return
	if now < _out_until or now < _in_dead_until:
		if reliable:
			_rx_hold.append([link, data])
		return
	_arrive(link, data, now)


## Packets are received (and timestamped) whenever poll() runs, but handed to the game only by dispatch(),
## so handlers can run on the physics tick while liveness is judged on true arrival times.
func _arrive(link: int, data: PackedByteArray, at: int) -> void:
	if peek.is_valid():
		peek.call(link, data, at)
	_inbox.append([link, data, at])


## A peer sending faster than this per frame gets the rest next frame, and more than INBOX_PER_LINK waiting are
## dropped (one flooding link must not stall every frame). Honest links send a few packets a frame; a
## drained Wi-Fi hold delivers tens at once.
const DISPATCH_PER_LINK := 64
const INBOX_PER_LINK := 1024
var dropped_flood := 0


func dispatch() -> void:
	var box := _inbox
	_inbox = []
	var n := {}
	for m in box:
		var k: int = n.get(m[0], 0) + 1
		n[m[0]] = k
		if k <= DISPATCH_PER_LINK:
			packet.emit(m[0], m[1], m[2])
		elif k <= INBOX_PER_LINK:
			_inbox.append(m)
		else:
			dropped_flood += 1


## Tests: the link flickers for total_ms, starting dead. Both ways: dead 150-250 ms, alive 80-200 ms. Inbound
## only (we can send, can't hear): dead 120-200 ms, alive 100-250 ms, so the host cuts off and may resume.
func plan_flicker(total_ms: float, seed: int, inbound_only := false) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var t := Time.get_ticks_usec()
	var end := t + int(total_ms * 1000.0)
	while t < end:
		var dead := r.randf_range(120.0, 200.0) if inbound_only else r.randf_range(150.0, 250.0)
		_plan.append([t, t + int(dead * 1000.0), inbound_only])
		t += int((dead + (r.randf_range(100.0, 250.0) if inbound_only else r.randf_range(80.0, 200.0))) * 1000.0)


## Tests: hold every incoming packet for ms, then let them arrive in order over drain_ms.
func hold_inbound(ms: float, drain_ms: float) -> void:
	_in_hold_until = Time.get_ticks_usec() + int(ms * 1000.0)
	_in_drain_us = int(drain_ms * 1000.0)


func _tick_faults(now: int) -> void:
	while not _plan.is_empty() and now >= _plan[0][0]:
		var w: Array = _plan.pop_front()
		if w[2] and w[1] > now:
			_in_dead_until = maxi(_in_dead_until, w[1])
			outage.emit((w[1] - now) / 1000.0)
		elif w[1] > now and w[1] > _out_until:
			_out_until = w[1]
			outage.emit((w[1] - now) / 1000.0)
	if now >= _in_hold_until and not _in_held.is_empty():
		var n := _in_held.size()
		for i in n:
			_in_rel.append([_in_hold_until + _in_drain_us * i / n, _in_held[i][0], _in_held[i][1]])
		_in_held = []
	while not _in_rel.is_empty() and _in_rel[0][0] <= now:
		var m: Array = _in_rel.pop_front()
		if _live.has(m[1]):
			_arrive(m[1], m[2], now)


func _tick_outage() -> void:
	var now := Time.get_ticks_usec()
	_tick_faults(now)
	if now >= _out_until and now >= _in_dead_until and not _rx_hold.is_empty():
		var held := _rx_hold
		_rx_hold = []
		for h in held:
			if _live.has(h[0]):
				_arrive(h[0], h[1], now)
	if burst_every_s <= 0.0:
		return
	if _next_outage == 0:
		_next_outage = now + int(-log(1.0 - burst_rng.randf()) * burst_every_s * 1e6)
	if now >= _next_outage and now >= _out_until:
		var ms := burst_median_ms * exp(burst_sigma * burst_rng.randfn())
		_out_until = now + int(ms * 1000.0)
		_next_outage = _out_until + int(-log(1.0 - burst_rng.randf()) * burst_every_s * 1e6)
		outage.emit(ms)


func flush() -> void:
	if not _q.is_empty():
		var now := Time.get_ticks_usec()
		var keep: Array = []
		for e in _q:
			if e[0] <= now:
				_raw(e[1], e[2], e[3])
			else:
				keep.append(e)
		_q = keep
	_backend_flush()


func _backend_flush() -> void:
	pass


func close() -> void:
	pass


func _raw(_link: int, _data: PackedByteArray, _reliable: bool) -> void:
	pass
