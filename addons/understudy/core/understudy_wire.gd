class_name UnderstudyWire
extends RefCounted
## Wire format. Every message starts with a u8 type; fields are little-endian (StreamPeerBuffer).
##
##   HELLO    u16 id, u64 address, u32 build              joiner -> any member: who hosts, and in what order?
##   ASSIGN   u16 epoch, u16 host, u8 n, n x (u16 id, u64 address)   member -> joiner: the succession order
##   REJECT   u32 build, u8 why                            why: 0 another build, 1 id taken (pick another), 2 full
##   LINK     u16 id, u64 address, u32 build              first message on every link between members
##   JOIN     u16 id, u32 build                            joiner -> host
##   ROSTER   same body as ASSIGN                          host -> everyone: succession order host, shadow, standby, ...
##   INPUT    u16 id, u16 epoch, u16 auth, u16 silence_ms, u16 shadow_silence_ms (65535 = unknown),
##            u32 ack (newest STATE tick decoded from this authority), u8 n, n x input   player -> host, shadow
##            input: u32 tick, u16 length, bytes
##   STATE    u16 epoch, u16 sender, u8 flags, u32 your newest input tick, [applied block], snapshot
##            host -> everyone, 30 Hz; to each player a delta against the newest tick it acked, or full
##   FULL     same as STATE                                host -> standby, 1 Hz, always full
##   VIEW     same as STATE                                shadow -> players while the host is quiet, display only
##   HANDOFF  u16 epoch, u32 final_tick, u8 stay           planned host exit (stay = 1: its player stays)
##   BYE      u16 id
##   PING     f64 sent_usec   /  PONG echoes it
##   BEAT     u16 epoch                                    shadow -> standby (60 Hz) and players (30 Hz), liveness
##   ASK      u16 epoch, u16 host, u64 sent_usec           cut-off host -> shadow: do you still hear me?
##   ANSWER   u16 epoch, u16 auth, u16 silence_ms (65535 = unknown), u64 sent_usec echoed   shadow -> host
##
## Snapshot: u32 base tick (0 = full), u32 raw length, compressed bytes. The raw bytes are the world envelope
## (UnderstudyRunner.envelope()); a delta is that XORed with the base snapshot (zero-padded to the longer), which
## compresses to almost nothing where little changed.

const HELLO := 20
const ASSIGN := 21
const REJECT := 22
const LINK := 1
const JOIN := 2
const ROSTER := 3
const INPUT := 4
const STATE := 5
const FULL := 6
const HANDOFF := 7
const BYE := 8
const PING := 9
const PONG := 10
const BEAT := 11
const VIEW := 12
const ASK := 13
const ANSWER := 14

const STATE_FINAL := 1
## STATE to the shadow only (the trailing check): after the header, the inputs the host applied:
## u8 ticks, per tick: u32 tick, u8 n, n x (u16 id, u8 back, u16 checksum); back 0 = that player's input for the
## tick, k = a repeat of their input for tick - k, 255 = none; checksum of the input bytes as applied.
const STATE_APPLIED := 2

const REJECT_BUILD := 0
const REJECT_ID := 1
const REJECT_FULL := 2

const COMPRESSION := FileAccess.COMPRESSION_ZSTD


static func begin(type: int) -> StreamPeerBuffer:
	var b := StreamPeerBuffer.new()
	b.put_u8(type)
	return b


static func reader(data: PackedByteArray) -> StreamPeerBuffer:
	var b := StreamPeerBuffer.new()
	b.data_array = data
	return b


static func roster_body(b: StreamPeerBuffer, epoch: int, host: int, ids: Array, addrs: Dictionary) -> void:
	b.put_u16(epoch)
	b.put_u16(host)
	var n := mini(ids.size(), 255)
	b.put_u8(n)
	for id in ids.slice(0, n):
		b.put_u16(id)
		b.put_u64(addrs.get(id, 0))


static func read_roster(b: StreamPeerBuffer) -> Dictionary:
	var e := b.get_u16()
	var h := b.get_u16()
	var n := b.get_u8()
	var ids: Array = []
	var addrs := {}
	for i in n:
		var id := b.get_u16()
		ids.append(id)
		addrs[id] = b.get_u64()
	return {"epoch": e, "host": h, "ids": ids, "addrs": addrs}


static func put_input(b: StreamPeerBuffer, tick: int, data: PackedByteArray) -> void:
	b.put_u32(tick)
	b.put_u16(data.size())
	b.put_data(data)


## [tick, bytes], or [] if the packet is cut short.
static func get_input(b: StreamPeerBuffer) -> Array:
	if b.get_available_bytes() < 6:
		return []
	var t := b.get_u32()
	var n := b.get_u16()
	if b.get_available_bytes() < n:
		return []
	var r: Array = b.get_data(n)
	return [t, r[1] if r[0] == OK else PackedByteArray()]


## A 16-bit checksum of an input's bytes (the trailing check compares what host and shadow applied).
static func input_sum(data: PackedByteArray) -> int:
	return hash(data) & 0xFFFF


## A 64-bit hash of a world envelope, for logs and consistency checks across machines.
static func state_hash(raw: PackedByteArray) -> int:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if not raw.is_empty():
		h.update(raw)
	return h.finish().decode_s64(0)


## Snapshot bytes for `raw`, as a delta against `base` (its tick base_tick) when given.
static func encode_snapshot(raw: PackedByteArray, base_tick: int, base: PackedByteArray) -> PackedByteArray:
	var body := raw
	if base_tick != 0:
		body = xor_bytes(raw, base)
	var b := StreamPeerBuffer.new()
	b.put_u32(base_tick)
	b.put_u32(raw.size())
	b.put_data(body.compress(COMPRESSION) if not body.is_empty() else PackedByteArray())
	return b.data_array


## The raw envelope from snapshot bytes at `offset`; `base_of(tick) -> PackedByteArray` (empty if unknown) supplies a
## delta's base. Returns {"tick_base": int, "raw": PackedByteArray}, or {} if the base is missing or the data broken.
static func decode_snapshot(data: PackedByteArray, offset: int, base_of: Callable) -> Dictionary:
	if data.size() < offset + 8:
		return {}
	var base_tick := data.decode_u32(offset)
	var n := data.decode_u32(offset + 4)
	if n > 16 * 1024 * 1024:
		return {}  # (a broken or hostile length)
	var body := data.slice(offset + 8)
	var raw := body.decompress(n, COMPRESSION) if n > 0 else PackedByteArray()
	if raw.size() != n:
		return {}
	if base_tick != 0:
		var base: PackedByteArray = base_of.call(base_tick) if base_of.is_valid() else PackedByteArray()
		if base.is_empty():
			return {}
		raw = xor_bytes(raw, base).slice(0, n)
	return {"tick_base": base_tick, "raw": raw}


## a XOR b, the shorter zero-padded; as long as a.
static func xor_bytes(a: PackedByteArray, b: PackedByteArray) -> PackedByteArray:
	var out := a.duplicate()
	var n := mini(a.size(), b.size())
	# Eight bytes at a time where both have them.
	var i := 0
	while i + 8 <= n:
		out.encode_s64(i, a.decode_s64(i) ^ b.decode_s64(i))
		i += 8
	while i < n:
		out[i] = a[i] ^ b[i]
		i += 1
	return out
