extends Node3D
## Builds every sound in sounds.json (checks length / level / loop flags) and plays each one in turn.

func _ready() -> void:
	var cam := Camera3D.new()
	add_child(cam)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SoundFX.PATH))
	var bad := 0
	var ids: Array = data["sounds"].keys()
	for id: String in ids:
		var s := SoundFX.stream(id)
		if s == null:
			print("SND|%s|MISSING" % id)
			bad += 1
			continue
		var wav := s as AudioStreamWAV
		var peak := 0
		if wav != null:
			for i in range(0, wav.data.size(), 2):
				peak = maxi(peak, absi(wav.data.decode_s16(i)))
		var looping := wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
		print("SND|%s|%.2fs|peak %d|%s" % [id, s.get_length(), peak, "loop" if looping else "once"])
		if peak < 3000:
			bad += 1
	# every table entry must point at a real sound
	for key: String in data["movement"]:
		if not ids.has(data["movement"][key]):
			print("SND|movement %s -> unknown sound" % key)
			bad += 1
	for key: String in data["munitions"]:
		if not MunitionFX.has_munition(key):
			print("SND|munition %s unknown" % key)
			bad += 1
		for slot: String in data["munitions"][key]:
			if not ids.has(data["munitions"][key][slot]):
				print("SND|munition %s %s -> unknown sound" % [key, slot])
				bad += 1
	print("SND|result|%s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
	for id: String in ids:
		if id.begins_with("engine") or id.begins_with("foot") or id == "hover":
			continue
		SoundFX.play_at(self, id, Vector3(0, 0, 10))
		await get_tree().create_timer(1.2).timeout
	print("SND|played")
