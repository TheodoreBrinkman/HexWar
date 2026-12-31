extends Node
## One-shot: reads the EXCLUDE line that export_plan.gd wrote, adds the editor-only addons and loose documents, and
## writes the result into both export presets' exclude_filter. A backup of the old file goes to tools/export_presets.cfg.bak.

const PLAN := "res://tools/export_plan_result.txt"
const PRESETS := "res://export_presets.cfg"
const EXTRA := [
	"tools/*", "mods/tools/*", "addons/unused_resource_finder/*", "addons/at-icons/*",
	"addons/godot_ai/*", "addons/godot_git/*", "addons/orca/*", "addons/hexwar_export_check/*",
	"asset_audit.md", "@icons picker.html",
	"addons/GD-Sync/*", "addons/better-terrain/*", "addons/dialogue_manager/*", # plugins the game does not use
	"tests/*", "addons/gdUnit4/*", "reports/*", # the GdUnit4 tests, the framework and its reports
]


func _ready() -> void:
	var plan := FileAccess.get_file_as_string(PLAN)
	var line := ""
	for l in plan.split("\n"):
		if l.begins_with("EXCLUDE: "):
			line = l.trim_prefix("EXCLUDE: ")
	var patterns: Array = []
	for p in EXTRA:
		patterns.append(p)
	for part in line.split(", "):
		var pat := part.strip_edges()
		if pat == "" or pat.begins_with("assets/Concept Art") or pat.ends_with("/LICENSE*") or pat.ends_with("/README*"):
			continue # the asset licences ship with the game
		patterns.append(pat)
	var filter := ", ".join(PackedStringArray(patterns))
	var text := FileAccess.get_file_as_string(PRESETS)
	var backup := FileAccess.open("res://tools/export_presets.cfg.bak", FileAccess.WRITE)
	backup.store_string(text)
	backup.close()
	var out := PackedStringArray()
	var replaced := 0
	for l in text.split("\n"):
		if l.begins_with("exclude_filter="):
			out.append("exclude_filter=\"%s\"" % filter)
			replaced += 1
		else:
			out.append(l)
	var fa := FileAccess.open(PRESETS, FileAccess.WRITE)
	fa.store_string("\n".join(out))
	fa.close()
	var paste := FileAccess.open("res://tools/export_exclude_filter.txt", FileAccess.WRITE) # to paste into the Export dialog if the editor keeps its own copy
	paste.store_string(filter)
	paste.close()
	var report := FileAccess.open("res://tools/apply_export_filter_result.txt", FileAccess.WRITE)
	report.store_string("patterns: %d, presets updated: %d\nRESULT: %s\n" % [patterns.size(), replaced, "PASS" if replaced == 2 and patterns.size() > 100 else "FAIL"])
	report.close()
	get_tree().quit()
