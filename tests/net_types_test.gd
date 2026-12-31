extends GdUnitTestSuite
## The typed views over the replicated network data: Decision (one stream item) and MatchRules (the lobby rules).

const Decision = preload("res://game/net/decision.gd")
const MatchRules = preload("res://game/net/match_rules.gd")


func test_a_decision_round_trips_through_its_dictionary() -> void:
	var d: RefCounted = Decision.make(1, Decision.DO, [Vector2i(2, 3), "shoot", Vector2i(4, 5)])
	var back: RefCounted = Decision.from_dict(d.to_dict())
	assert_int(back.team).is_equal(1)
	assert_str(back.kind).is_equal("do")
	assert_array(back.args).is_equal([Vector2i(2, 3), "shoot", Vector2i(4, 5)])


func test_stream_items_with_extra_keys_are_read() -> void:
	var d: RefCounted = Decision.from_dict({"tick": 12, "team": 0, "kind": "target", "args": [Vector2i(1, 1)]})
	assert_str(d.kind).is_equal(Decision.TARGET)
	assert_that(d.vec_arg(0)).is_equal(Vector2i(1, 1))


func test_bad_arguments_fall_back_instead_of_crashing() -> void:
	var d: RefCounted = Decision.from_dict({"team": "x", "kind": 5, "args": "not an array"})
	assert_int(d.team).is_equal(0)
	assert_array(d.args).is_empty()
	var e: RefCounted = Decision.make(0, Decision.FACE, ["turn", 7])
	assert_str(e.str_arg(0)).is_equal("turn")
	assert_that(e.vec_arg(1, Vector2i(-1, -1))).is_equal(Vector2i(-1, -1)) # an int, not a hex
	assert_int(e.int_arg(9, 42)).is_equal(42) # missing
	assert_bool(e.has_args(2)).is_true()
	assert_bool(e.has_args(3)).is_false()


func test_default_rules_match_the_match_defaults() -> void:
	var rules: Dictionary = HexWarMatch.default_rules()
	assert_dict(rules).is_equal(MatchRules.new().to_dict())
	var typed: RefCounted = MatchRules.from_dict(rules)
	assert_str(typed.shape).is_equal("rectangle")
	assert_int(typed.budget).is_equal(GameSetup.DEFAULT_BUDGET)
	assert_bool(typed.uses_field()).is_false()


func test_rules_with_wrong_types_are_repaired() -> void:
	var typed: RefCounted = MatchRules.from_dict({"budget": "30", "field": "oops", "mods": 5, "min": 2.0})
	assert_int(typed.budget).is_equal(30)
	assert_dict(typed.field).is_empty()
	assert_array(typed.mods).is_empty()
	assert_int(typed.min_elements).is_equal(2)


func test_a_pending_choice_waits_for_its_answer() -> void:
	var choice: RefCounted = load("res://game/battle/pending_choice.gd").new()
	choice.begin()
	var got: Array = []
	var waiter := func() -> void:
		got.append(await choice.wait())
	waiter.call()
	assert_array(got).is_empty() # still waiting
	choice.resolve("answer")
	assert_array(got).is_equal(["answer"])
	assert_bool(choice.open).is_false()


func test_an_answer_with_no_question_open_is_dropped() -> void:
	var choice: RefCounted = load("res://game/battle/pending_choice.gd").new()
	choice.resolve("stray")
	choice.begin()
	assert_that(choice.value).is_null() # begin() clears; the stray answer never counted
	choice.resolve(null) # hold fire
	assert_that(await choice.wait()).is_null() # already answered: returns at once


func test_a_malformed_do_from_the_network_is_ignored() -> void:
	var net: RefCounted = load("res://game/battle/hex_net.gd").new(null)
	net.apply_do(0, []) # would index args[0] on an empty array
	net.apply_do(0, ["x", 1, 2])
	assert_bool(true).is_true() # reaching here is the check
