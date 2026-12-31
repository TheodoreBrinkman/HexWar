extends Node
## Runs every regression suite in its own Godot process and sets the exit code: 0 when all of them pass,
## 1 otherwise. Usable from a terminal or a CI job:
##
##   godot --headless --path <project folder> res://tools/run_all_tests.tscn
##
## Each suite is a scene that writes a result file ending in "RESULT: PASS" (or "RESULT: FAIL ...") and quits.
## Before a suite starts, its result file is reset to PENDING, so a stale pass from an earlier run never counts.
## The summary is printed and also written to res://tools/run_all_result.txt.

## [scene, result file, optional timeout in seconds]. The unit and integration tests are GdUnit4 suites in res://tests
## (*_test.gd), all run by tools/gdunit_run.tscn, which starts the GdUnit4 command line tool. The two export checks
## below look at the exported game, so they stay as plain scenes. Add new GdUnit suites to res://tests; they need no
## entry here.
const SUITES := [
	["res://tools/gdunit_run.tscn", "res://tools/gdunit_result.txt", 400.0],
	["res://tools/pck_check.tscn", "res://tools/pck_check_result.txt"],
	["res://tools/export_refs_test.tscn", "res://tools/export_refs_test_result.txt"],
]

const TIMEOUT_SECONDS := 120.0
const RESULT_FILE := "res://tools/run_all_result.txt"


func _ready() -> void:
	var project_dir := ProjectSettings.globalize_path("res://")
	var lines := PackedStringArray()
	var failures := 0
	for suite: Array in SUITES:
		var scene: String = suite[0]
		var result_path: String = suite[1]
		var timeout: float = suite[2] if suite.size() > 2 else TIMEOUT_SECONDS
		_write(result_path, "PENDING")
		var started := Time.get_ticks_msec()
		var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path", project_dir, scene])
		var status := ""
		if pid <= 0:
			status = "FAIL (could not start)"
		else:
			while OS.is_process_running(pid):
				if (Time.get_ticks_msec() - started) / 1000.0 > timeout:
					OS.kill(pid)
					status = "FAIL (timed out)"
					break
				await get_tree().create_timer(0.25).timeout
		if status == "":
			status = _verdict(result_path)
		if not status.begins_with("PASS"):
			failures += 1
		lines.append("%-6s %s (%.1f s)" % [status.split(" ")[0], scene.get_file(), (Time.get_ticks_msec() - started) / 1000.0])
		if status.length() > 4 and not status.begins_with("PASS"):
			lines[lines.size() - 1] += "  " + status
		print(lines[lines.size() - 1])
	var summary := "%d of %d suites passed" % [SUITES.size() - failures, SUITES.size()]
	lines.append(summary)
	print(summary)
	_write(RESULT_FILE, "\n".join(lines) + "\nRESULT: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	get_tree().quit(0 if failures == 0 else 1)


## The last "RESULT:" line of a suite's file: "PASS", "FAIL (n)", or why there is none.
func _verdict(result_path: String) -> String:
	if not FileAccess.file_exists(result_path):
		return "FAIL (no result file)"
	var text := FileAccess.get_file_as_string(result_path)
	var verdict := ""
	for line in text.split("\n"):
		if line.begins_with("RESULT:"):
			verdict = line.trim_prefix("RESULT:").strip_edges()
	if verdict == "":
		return "FAIL (the suite did not finish)"
	return verdict


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()
