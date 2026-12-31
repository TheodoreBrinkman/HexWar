extends Node
## Runs the GdUnit4 test suites in res://tests/ in a child Godot process (the same command a CI job uses) and writes
## the console output and a verdict to tools/gdunit_result.txt, so run_all_tests can treat the whole GdUnit4 run as one suite.
##
##   godot --headless --path <project> -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests -c --ignoreHeadlessMode
##
## Exit codes of GdUnit4: 0 all passed, 100 failures or errors, 101 passed with orphan nodes (reported as a warning),
## 103/104 could not start (headless check / script errors while loading the tests). HTML and JUnit reports go to res://reports/.
## An optional tools/gdunit_filter.txt (first line: a suite path or name, e.g. res://tests/controls_test.gd) runs only that suite.

const RESULT := "res://tools/gdunit_result.txt"
const FILTER := "res://tools/gdunit_filter.txt"
const REPORT_DIR := "res://reports"


func _ready() -> void:
	var target := "res://tests"
	if FileAccess.file_exists(FILTER):
		var first := FileAccess.get_file_as_string(FILTER).split("\n")[0].strip_edges()
		if first != "":
			target = first
	var args := PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd",
		"-a", target, "-c", "--ignoreHeadlessMode", "-rd", REPORT_DIR,
	])
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), args, output, true)
	var ansi := RegEx.create_from_string("\u001b\\[[0-9;]*[A-Za-z]")
	var text := ansi.sub(str(output[0]) if not output.is_empty() else "", "", true)
	var verdict := "PASS" if code == 0 else ("PASS (orphan nodes, see the report)" if code == 101 else "FAIL (exit code %d)" % code)
	var f := FileAccess.open(RESULT, FileAccess.WRITE)
	f.store_string(text + "\n\nRESULT: %s\n" % verdict)
	f.close()
	get_tree().quit(0 if code == 0 or code == 101 else 1)
