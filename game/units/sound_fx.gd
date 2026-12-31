class_name SoundFX
extends RefCounted
## Sound effects, driven by res://data/sounds.json. Every sound can name an audio "file" (wav / ogg / mp3 under res://assets/...)
## and/or a "synth" recipe; a file wins when it exists, otherwise the recipe is synthesized once and cached, so the game has
## sound before any recordings are added. Drop real files in and point "file" at them - no code changes.
##
## synth = {length, loop, layers: [{type: sine|square|saw|noise, f0, f1 (pitch sweep Hz), sweep (seconds of the sweep),
## lp / lp0 / lp1 (noise low-pass Hz, swept), gain, attack, decay (exp. time constant, 0 = sustained), delay,
## repeat (restart the envelope every N seconds), am_hz / am_depth}]}. Loops are cross-faded so they join seamlessly.

const DataSchema = preload("res://game/data/data_schema.gd")
const PATH := "res://data/sounds.json"
const RATE := 22050
const MAX_VOICES := 24 # one-shots playing at once
const DEFAULT_MAX_DISTANCE := 500.0
const DEFAULT_UNIT_SIZE := 30.0
const DEFAULT_PITCH_VAR := 0.05 # one-shots vary their pitch by up to this share
const DEFAULT_LOOP_DISTANCE := 300.0 # loops carry less far than one-shots
const DEFAULT_LOOP_UNIT_SIZE := 25.0
const SILENT_DB := -80.0 # a loop that is not playing

# Synthesis.
const PEAK_LEVEL := 0.9 # every synthesized sound is scaled so its loudest sample is this
const MIN_PEAK := 0.0001 # a mix quieter than this is left as it is
const LOOP_CROSSFADE := 0.05 # seconds of the tail blended into the head of a loop
const FADE_OUT := 0.01 # seconds a one-shot is faded to silence at its end
const DEFAULT_LENGTH := 0.5
const DEFAULT_LAYER_F0 := 100.0
const DEFAULT_ATTACK := 0.002
const MIN_ATTACK := 0.0001
const MIN_SWEEP := 0.001
const SILENT_ENV := 0.0001 # an envelope below this is skipped
const SQUARE_LEVEL := 0.6 # square waves are quieter than the others
const NOISE_MAKEUP := 0.6 # keeps the level up as the noise filter closes
const AM_HALF := 0.5 # amplitude modulation runs between 1 and 1 - am_depth

## Master switch and trim (dB) for all effects - hook these to an options menu.
static var enabled := true
static var volume_db := 0.0

## Audio channels (buses, see SettingsManager.BUS_NAMES). A sound names its own with "bus" in sounds.json; otherwise
## looping sounds go to Vehicles, EFFECT_SOUNDS to Effects and everything else to Weapons.
const DEFAULT_ONESHOT_BUS := "Weapons"
const DEFAULT_LOOP_BUS := "Vehicles"
const EFFECT_BUS := "Effects"
const EFFECT_SOUNDS: Array[String] = ["explosion", "crash"]
## What the Test button of each channel in the audio settings plays.
const PREVIEW_SOUNDS := {"Master": "impact_large", "Weapons": "tank_cannon", "Vehicles": "engine_tracked", "Effects": "explosion"}
const PREVIEW_LOOP_SECONDS := 1.6

static var _sounds: Dictionary = {}
static var _movement: Dictionary = {}
static var _munitions: Dictionary = {}
static var _streams: Dictionary = {}
static var _voices := 0
static var _mutex := Mutex.new()
static var _warm_thread: Thread


static func has_sound(id: String) -> bool:
	_ensure_loaded()
	return _sounds.has(id)


## The loop a unit plays while moving: `override` (unit json "move_sound"; "none" = silent) or the movement type's default.
static func movement_sound_for(movement_type: String, override: String) -> String:
	_ensure_loaded()
	if override == "none":
		return ""
	if override != "":
		return override
	return str(_movement.get(movement_type, ""))


## Sound at the muzzle for a munition definition (MunitionFX.get_def): its own "fire_sound", else the table in sounds.json.
static func fire_sound_for(munition_def: Dictionary) -> String:
	_ensure_loaded()
	var own: String = munition_def.get("fire_sound", "")
	return own if own != "" else str(_munitions.get(munition_def.get("id", ""), {}).get("fire", ""))


static func impact_sound_for(munition_def: Dictionary) -> String:
	_ensure_loaded()
	var own: String = munition_def.get("impact_sound", "")
	return own if own != "" else str(_munitions.get(munition_def.get("id", ""), {}).get("impact", ""))


## Forgets everything loaded, so the next use reloads (the active mods changed).
static func reset() -> void:
	if _warm_thread != null:
		_warm_thread.wait_to_finish()
		_warm_thread = null
	_mutex.lock()
	_sounds = {}
	_movement = {}
	_munitions = {}
	_streams = {}
	_mutex.unlock()


static func _ensure_loaded() -> void:
	if not _sounds.is_empty():
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("SoundFX: could not read %s" % PATH)
		_sounds = {"_none": {}}
		return
	_sounds = parsed.get("sounds", {})
	_movement = parsed.get("movement", {})
	_munitions = parsed.get("munitions", {})
	for id: String in _sounds:
		if not id.begins_with("_"):
			_check_sound(id, _sounds[id])
	for id: String in _munitions:
		if not id.begins_with("_"):
			DataSchema.check("munition sound", id, _munitions[id])
	for mod_file in Mods.files("sounds"):
		var data := Mods.read_json(mod_file["path"])
		var incoming: Dictionary = data.get("sounds", {})
		for id: String in incoming:
			if id.begins_with("_") or typeof(incoming[id]) != TYPE_DICTIONARY:
				continue
			var sound: Dictionary = (incoming[id] as Dictionary).duplicate()
			_check_sound(id, sound)
			if sound.has("file"):
				sound["file"] = Mods.mod_path(mod_file, str(sound["file"]))
			Mods.merge(_sounds, {id: sound}, mod_file["mod"], "sound", mod_file["overrides"])
		Mods.merge(_movement, data.get("movement", {}), mod_file["mod"], "movement sound", mod_file["overrides"])
		Mods.merge(_munitions, data.get("munitions", {}), mod_file["mod"], "munition sound", mod_file["overrides"])


## Checks one sound definition, its synth recipe and each layer of it against the data schema (warnings only).
static func _check_sound(id: String, def: Variant) -> void:
	if DataSchema.check("sound", id, def) > 0 or typeof(def) != TYPE_DICTIONARY:
		return
	var synth: Variant = (def as Dictionary).get("synth")
	if typeof(synth) != TYPE_DICTIONARY:
		return
	DataSchema.check("sound synth", id, synth)
	var layers: Variant = (synth as Dictionary).get("layers")
	if layers is Array:
		for i in (layers as Array).size():
			DataSchema.check("sound layer", "%s, layer %d" % [id, i + 1], layers[i])


## The channel a sound plays on ("Master" when the project has no such bus).
static func bus_for(id: String) -> String:
	_ensure_loaded()
	var def: Dictionary = _sounds.get(id, {})
	var is_loop := bool(def.get("loop", def.get("synth", {}).get("loop", false)))
	var bus := str(def.get("bus", DEFAULT_LOOP_BUS if is_loop else (EFFECT_BUS if EFFECT_SOUNDS.has(id) else DEFAULT_ONESHOT_BUS)))
	return bus if AudioServer.get_bus_index(bus) != -1 else "Master"


## The sound the Test button of a channel plays ("" = none).
static func preview_sound_for(bus_name: String) -> String:
	return PREVIEW_SOUNDS.get(bus_name, "")


## Plays a channel's test sound (not positional) on that channel, so the slider can be judged by ear.
static func preview(host: Node, bus_name: String) -> void:
	var id := preview_sound_for(bus_name)
	var audio := stream(id)
	if audio == null or host == null or not host.is_inside_tree():
		return
	var player := AudioStreamPlayer.new()
	player.stream = audio
	player.bus = bus_name if AudioServer.get_bus_index(bus_name) != -1 else "Master"
	host.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	if (audio as AudioStreamWAV) != null and (audio as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED:
		host.get_tree().create_timer(PREVIEW_LOOP_SECONDS).timeout.connect(func() -> void:
			if is_instance_valid(player):
				player.queue_free())


## The audio stream of a sound (null for "" / unknown ids).
static func stream(id: String) -> AudioStream:
	_ensure_loaded()
	if id == "" or id == "none" or not _sounds.has(id):
		return null
	_mutex.lock()
	var cached := _streams.has(id)
	var found: AudioStream = _streams.get(id)
	_mutex.unlock()
	if cached:
		return found
	var def: Dictionary = _sounds[id]
	var result: AudioStream = null
	var file := str(def.get("file", ""))
	if file != "" and ResourceLoader.exists(file):
		result = load(file) as AudioStream
	if result == null and def.has("synth"):
		result = _synthesize(id, def["synth"])
	_mutex.lock()
	_streams[id] = result
	_mutex.unlock()
	return result


## Synthesizes every sound on a background thread so none of them hitches the game the first time it plays.
## Safe to call repeatedly; a sound needed before it is ready is just built on the spot.
static func warm_up() -> void:
	_ensure_loaded()
	if _warm_thread != null:
		return
	_warm_thread = Thread.new()
	_warm_thread.start(_warm_all)


static func _warm_all() -> void:
	for id: String in _sounds.keys():
		stream(id)


## Plays a one-shot at a world position (spatial; fades with distance). `host` is any node in the scene tree.
static func play_at(host: Node, id: String, pos: Vector3, extra_db := 0.0) -> void:
	if not enabled or host == null or not host.is_inside_tree() or _voices >= MAX_VOICES:
		return
	var audio := stream(id)
	if audio == null:
		return
	var def: Dictionary = _sounds[id]
	var player := AudioStreamPlayer3D.new()
	player.stream = audio
	player.bus = bus_for(id)
	player.volume_db = float(def.get("volume_db", 0.0)) + volume_db + extra_db
	player.pitch_scale = 1.0 + randf_range(-1.0, 1.0) * float(def.get("pitch_var", DEFAULT_PITCH_VAR))
	player.max_distance = float(def.get("max_distance", DEFAULT_MAX_DISTANCE))
	player.unit_size = float(def.get("unit_size", DEFAULT_UNIT_SIZE))
	host.add_child(player)
	player.global_position = pos
	_voices += 1
	player.finished.connect(func() -> void:
		_voices -= 1
		player.queue_free())
	player.play()


## A looping 3D player for a sound (not started). Null when the sound is unknown. The caller owns its volume/pitch;
## `base_db` is the volume to play it at, `idle_db` > -80 means the loop never fully stops (helicopter rotors).
static func make_loop(id: String) -> Dictionary:
	var audio := stream(id)
	if audio == null:
		return {}
	var def: Dictionary = _sounds[id]
	var player := AudioStreamPlayer3D.new()
	player.stream = audio
	player.bus = bus_for(id)
	player.max_distance = float(def.get("max_distance", DEFAULT_LOOP_DISTANCE))
	player.unit_size = float(def.get("unit_size", DEFAULT_LOOP_UNIT_SIZE))
	player.volume_db = SILENT_DB
	return {"player": player, "base_db": float(def.get("volume_db", 0.0)), "idle_db": float(def.get("idle_db", SILENT_DB))}


# --- Synthesis ----------------------------------------------------------------------------------------
static func _synthesize(id: String, spec: Dictionary) -> AudioStreamWAV:
	var length := float(spec.get("length", DEFAULT_LENGTH))
	var loop := bool(spec.get("loop", false))
	var n := maxi(int(length * RATE), 1)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id) # same sound every run and on every machine
	for layer: Dictionary in spec.get("layers", []):
		_add_layer(mix, layer, rng)
	var peak := 0.0
	for v in mix:
		peak = maxf(peak, absf(v))
	var norm := PEAK_LEVEL / peak if peak > MIN_PEAK else 1.0
	var out_n := n
	if loop:
		# Blend the tail into the head so the loop point is inaudible, then drop the tail.
		var xf := mini(int(LOOP_CROSSFADE * RATE), n / 4)
		for i in xf:
			var w := float(i) / xf
			mix[i] = mix[i] * w + mix[n - xf + i] * (1.0 - w)
		out_n = n - xf
	else:
		var fade := mini(int(FADE_OUT * RATE), n)
		for i in fade:
			mix[n - 1 - i] *= float(i) / fade
	var bytes := PackedByteArray()
	bytes.resize(out_n * 2)
	for i in out_n:
		bytes.encode_s16(i * 2, int(clampf(mix[i] * norm, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = out_n
	return wav


static func _add_layer(mix: PackedFloat32Array, layer: Dictionary, rng: RandomNumberGenerator) -> void:
	var n := mix.size()
	var kind := str(layer.get("type", "noise"))
	var f0 := float(layer.get("f0", DEFAULT_LAYER_F0))
	var f1 := float(layer.get("f1", f0))
	var gain := float(layer.get("gain", 1.0))
	var attack := maxf(float(layer.get("attack", DEFAULT_ATTACK)), MIN_ATTACK)
	var decay := float(layer.get("decay", 0.0))
	var delay := float(layer.get("delay", 0.0))
	var repeat := float(layer.get("repeat", 0.0))
	var sweep := maxf(float(layer.get("sweep", float(n) / RATE)), MIN_SWEEP)
	var lp0 := float(layer.get("lp0", layer.get("lp", 0.0)))
	var lp1 := float(layer.get("lp1", lp0))
	var am_hz := float(layer.get("am_hz", 0.0))
	var am_depth := float(layer.get("am_depth", 0.0))
	var phase := 0.0
	var y := 0.0
	for i in n:
		var t := float(i) / RATE - delay
		if t < 0.0:
			continue
		var local := fposmod(t, repeat) if repeat > 0.0 else t
		var k := clampf(local / sweep, 0.0, 1.0)
		var env := minf(local / attack, 1.0)
		if decay > 0.0:
			env *= exp(-local / decay)
		if am_depth > 0.0:
			env *= 1.0 - am_depth * AM_HALF * (1.0 - cos(TAU * am_hz * t))
		if env < SILENT_ENV:
			continue
		var s := 0.0
		if kind == "noise":
			var x := rng.randf_range(-1.0, 1.0)
			if lp0 > 0.0:
				var cutoff := lp0 * pow(lp1 / lp0, k) if lp1 > 0.0 else lp0
				var a := 1.0 - exp(-TAU * cutoff / RATE)
				y += a * (x - y)
				s = y * sqrt((2.0 - a) / a) * NOISE_MAKEUP # keep the level up as the filter closes
			else:
				s = x
		else:
			var f := f0 * pow(f1 / f0, k) if f0 > 0.0 and f1 > 0.0 else f0
			phase = fposmod(phase + TAU * f / RATE, TAU)
			match kind:
				"square":
					s = SQUARE_LEVEL if phase < PI else -SQUARE_LEVEL
				"saw":
					s = phase / PI - 1.0
				_:
					s = sin(phase)
		mix[i] += s * env * gain # (sum of layers)
