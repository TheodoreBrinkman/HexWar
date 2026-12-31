extends Node
## Diagnostic: exports a .pck for each preset with the project's own export filters (godot --export-pack), reads the
## pack's file table and reports its size and contents, so a filter that drops something the game loads shows up.
## Writes tools/pck_check_result.txt. Run it from the editor build: it needs the preset names below.

const PRESETS := ["Windows Desktop", "macOS"]
const OUT := "res://tools/pck_check_result.txt"
const TIMEOUT := 400.0


func _ready() -> void:
	var lines := PackedStringArray()
	var failures := 0
	var project := ProjectSettings.globalize_path("res://")
	for preset: String in PRESETS:
		var pck := ProjectSettings.globalize_path("user://check_%s.pck" % preset.replace(" ", "_"))
		if FileAccess.file_exists(pck):
			DirAccess.remove_absolute(pck)
		var started := Time.get_ticks_msec()
		var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path", project, "--export-pack", preset, pck])
		while pid > 0 and OS.is_process_running(pid):
			if (Time.get_ticks_msec() - started) / 1000.0 > TIMEOUT:
				OS.kill(pid)
				break
			await get_tree().create_timer(0.5).timeout
		lines.append("== %s: export took %.0f s" % [preset, (Time.get_ticks_msec() - started) / 1000.0])
		if not FileAccess.file_exists(pck):
			lines.append("FAIL no pack was written")
			failures += 1
			continue
		failures += _report(pck, lines)
	lines.append("RESULT: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	var fa := FileAccess.open(OUT, FileAccess.WRITE)
	fa.store_string("\n".join(lines) + "\n")
	fa.close()
	get_tree().quit()


func _report(pck: String, lines: PackedStringArray) -> int:
	var f := FileAccess.open(pck, FileAccess.READ)
	lines.append("pack size: %d KB" % (f.get_length() / 1024))
	var magic := f.get_32()
	var version := f.get_32()
	f.get_32(); f.get_32(); f.get_32() # engine version
	var flags := f.get_32()
	var base := f.get_64()
	var dir_offset := 0
	if version >= 2:
		dir_offset = f.get_64()
		for i in 16:
			f.get_32()
	else:
		for i in 16:
			f.get_32()
	if magic != 0x43504447:
		lines.append("FAIL not a pck (magic %x)" % magic)
		return 1
	lines.append("format %d flags %d" % [version, flags])
	if dir_offset > 0:
		f.seek(dir_offset)
	var count := f.get_32()
	if count <= 0 or count > 500000:
		lines.append("FAIL implausible file count %d" % count)
		return 1
	var entries: Array = []
	var by_top := {}
	for i in count:
		var len := f.get_32()
		var path := f.get_buffer(len).get_string_from_utf8()
		var ofs := f.get_64()
		var size := f.get_64()
		f.get_buffer(16)
		f.get_32()
		entries.append([path, size])
		var top := path.trim_prefix("res://").split("/")[0]
		by_top[top] = int(by_top.get(top, 0)) + size
	lines.append("files: %d" % count)
	lines.append("-- bytes by top folder (KB)")
	var keys: Array = by_top.keys()
	keys.sort_custom(func(a, b) -> bool: return by_top[a] > by_top[b])
	for k in keys.slice(0, 12):
		lines.append("%8d  %s" % [by_top[k] / 1024, k])
	entries.sort_custom(func(a, b) -> bool: return a[1] > b[1])
	lines.append("-- 25 largest entries (KB)")
	for e: Array in entries.slice(0, 25):
		lines.append("%8d  %s" % [int(e[1]) / 1024, e[0]])
	var models := PackedStringArray()
	var textures := PackedStringArray()
	var junk := PackedStringArray()
	for e: Array in entries:
		var p: String = e[0]
		if p.contains(".gltf-") and p.ends_with(".scn"):
			models.append(p.get_file().split(".gltf-")[0])
		elif p.contains(".png-") and p.ends_with(".ctex") and p.get_file().begins_with("T_"):
			textures.append("%s (%d KB)" % [p.get_file().split(".png-")[0], int(e[1]) / 1024])
		if p.contains("addons/godot_ai") or p.contains("addons/orca") or p.contains("addons/godot_git") or p.contains("addons/hexwar_export_check") or p.begins_with("res://tools/") or p.begins_with("res://tests/") or p.contains("addons/gdUnit4") or p.begins_with("res://reports/") or p.contains("res://mods/tools/") or p.contains("MLRS_") or p.contains("Steelfront_Naval"):
			junk.append(p)
	models.sort()
	# Every model the data files name must be in the pack, and no other model may be.
	var expected := PackedStringArray()
	var assets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/assets.json")).get("assets", {})
	for id: String in assets:
		expected.append("%s_Anim" % assets[id]["file"])
		expected.append("%s_Destroyed" % assets[id]["file"])
	var munitions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/munitions.json")).get("munitions", {})
	for id: String in munitions:
		if munitions[id].get("kind", "") == "model":
			expected.append(str(munitions[id]["file"]))
	var bad := 0
	for name in expected:
		if not models.has(name):
			lines.append("FAIL model missing from the pack: " + name)
			bad += 1
	for name in models:
		if not expected.has(name):
			lines.append("FAIL unexpected model in the pack: " + name)
			bad += 1
	if f.get_length() > 120 * 1024 * 1024:
		lines.append("FAIL pack is larger than 120 MB")
		bad += 1
	textures.sort()
	lines.append("-- glTF scenes in the pack: %d" % models.size())
	lines.append(", ".join(models))
	lines.append("-- T_ textures in the pack: %d" % textures.size())
	lines.append(", ".join(textures))
	if not junk.is_empty():
		lines.append("FAIL excluded paths found in the pack: " + ", ".join(junk.slice(0, 10)))
		bad += 1
	return bad
