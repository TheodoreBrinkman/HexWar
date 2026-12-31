extends GdUnitTestSuite
## Host-distributed mods and dependency resolution, including a loopback fetch from a ModSync server.

const ZIP_PATH := "user://mods/example_mod.zip"


## Mods registers the zips in user://mods once, when it first loads. Other suites may have loaded it already, so write
## the example zip and make it load again.
func before() -> void:
	_example_zip()
	Mods._loaded = false
	Mods._packages.clear()
	Mods._packs.clear()
	Mods._messages.clear()
	Mods.count() # loads again, registering the zip


func after() -> void:
	DirAccess.remove_absolute(ZIP_PATH)


func after_test() -> void:
	Mods.use_local()


func _zip(path: String, files: Dictionary) -> void:
	var packer := ZIPPacker.new()
	packer.open(path)
	for name_in_zip: String in files:
		packer.start_file(name_in_zip)
		packer.write_file(files[name_in_zip])
		packer.close_file()
	packer.close()


func _example_zip() -> void:
	var files := {}
	for file_name in ["mod.json", "munitions.json", "units.json"]:
		files["mods/example_mod/" + file_name] = FileAccess.get_file_as_bytes("res://mods/example_mod/" + file_name)
	DirAccess.make_dir_recursive_absolute("user://mods")
	_zip(ZIP_PATH, files)


func test_a_mod_can_be_shared_and_its_zip_validated() -> void:
	var entry := Mods.parse_entry(Mods.share_entry("example_mod"))
	assert_bool(Mods.is_shareable("example_mod")).is_true()
	assert_bool(Mods.has_exact(entry)).is_true()
	assert_str(Mods.validate_zip(ZIP_PATH, "example_mod")).override_failure_message("a good zip validates").is_empty()


func test_unsafe_zips_are_refused() -> void:
	var bad := "user://bad_test.zip"
	_zip(bad, {"mods/evil/mod.json": "{\"id\": \"evil\"}".to_utf8_buffer(), "mods/evil/hack.gd": "extends Node".to_utf8_buffer()})
	assert_str(Mods.validate_zip(bad, "evil")).override_failure_message("a zip holding a script is refused").contains("is not an allowed file type")
	_zip(bad, {"../escape.json": "{}".to_utf8_buffer()})
	assert_str(Mods.validate_zip(bad, "evil")).override_failure_message("a zip escaping its folder is refused").contains("unsafe path")
	DirAccess.remove_absolute(bad)


func test_dependencies_resolve() -> void:
	# example_core has priority 10 (would load after example_mod) but example_mod depends on it.
	assert_array(Mods.closure(["example_mod"])).is_equal(["example_core", "example_mod"])
	assert_array(Mods.resolve(["example_mod"])["problems"]).is_empty()
	assert_int(Mods.resolve(["nope"])["order"].size()).override_failure_message("an unknown id resolves to nothing").is_equal(0)


func test_version_constraints() -> void:
	var cases := [
		["1.2.0", ">=1.0.0", true], ["1.2.0", ">=1.3", false], ["1.2.0", "<1.2", false], ["1.2.0", "=1.2.0", true],
		["1.2.0", "", true], ["2.0", ">1.9.9", true], ["1.0", "1.1", false],
	]
	for c: Array in cases:
		assert_bool(Mods._satisfies(c[0], c[1])).override_failure_message("satisfies %s '%s'" % [c[0], c[1]]).is_equal(c[2])


func test_array_dependencies_parse_and_drop_bad_ids() -> void:
	var parsed = Mods._parse_dependencies(["a_b", "c>=1.2", "BAD id"])
	var text := str(parsed)
	assert_str(text).contains("\"c\"")
	assert_str(text).contains(">=1.2")
	assert_bool(text.contains("BAD")).override_failure_message("bad ids are dropped").is_false()


func test_activating_a_mod_activates_its_dependency_and_content() -> void:
	Mods.set_active(["example_mod"])
	assert_bool(MunitionFX.has_munition("example_green_tracer")).is_true()
	assert_bool(UnitDB.has_unit("example_heavy_bike")).is_true()
	Mods.set_active(["example_core"])
	assert_str(Mods.signature()).is_equal("example_core@1.2.0")
	assert_bool(UnitDB.has_unit("example_heavy_bike")).override_failure_message("the dependency alone has no bike").is_false()


func test_the_host_serves_the_mod_and_the_client_installs_it() -> void:
	var entry_text := Mods.share_entry("example_mod")
	var entry := Mods.parse_entry(entry_text)
	var server: ModSync = auto_free(ModSync.new())
	server.allowed = [entry_text]
	add_child(server)
	server.start_server()
	var client: ModSync = auto_free(ModSync.new())
	add_child(client)
	var result := {"id": "", "error": "not finished"}
	client.finished.connect(func(id: String, error: String) -> void:
		result["id"] = id
		result["error"] = error)
	client.fetch("127.0.0.1", entry)
	await get_tree().create_timer(3.0).timeout
	assert_str(str(result["id"])).is_equal("example_mod")
	assert_str(str(result["error"])).is_empty()
