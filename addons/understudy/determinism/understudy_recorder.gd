class_name UnderstudyRecorder
extends RefCounted
## Records a match as the host ran it: the starting state, every player joining or leaving, the inputs applied each
## tick, a hash of the state after each tick, and the full state every 60 ticks. Replay it on another machine with
## tools/understudy_replay.gd to prove (or disprove) that your game computes the same match there.
## Turn it on with UnderstudySession.record_path (the host records while it hosts).
##
## File: "USR1", then records: u8 kind. 'S': u32 length + envelope (start or checkpoint); 'J'/'L': u16 player id;
## 'T': u32 tick, u8 n, n x (u16 id, u16 length, input bytes), u64 hash of the envelope after the tick.

var _f: FileAccess


func _init(path: String) -> void:
	_f = FileAccess.open(path, FileAccess.WRITE)
	if _f == null:
		push_error("UnderstudyRecorder: cannot write %s" % path)
		return
	_f.store_buffer("USR1".to_ascii_buffer())


func is_open() -> bool:
	return _f != null


func state(env: PackedByteArray) -> void:
	if _f == null:
		return
	_f.store_8(83)  # 'S'
	_f.store_32(env.size())
	_f.store_buffer(env)


func player(joined: bool, id: int) -> void:
	if _f == null:
		return
	_f.store_8(74 if joined else 76)  # 'J' / 'L'
	_f.store_16(id)


func tick(t: int, used: Dictionary, env: PackedByteArray) -> void:
	if _f == null:
		return
	_f.store_8(84)  # 'T'
	_f.store_32(t)
	_f.store_8(used.size())
	for id in used:
		_f.store_16(id)
		_f.store_16(used[id].size())
		_f.store_buffer(used[id])
	_f.store_64(UnderstudyWire.state_hash(env))
	if t % 60 == 0:
		state(env)
	if t % 300 == 0:
		_f.flush()


func close() -> void:
	if _f != null:
		_f.close()
		_f = null
