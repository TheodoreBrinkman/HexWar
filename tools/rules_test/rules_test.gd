extends Node
## Checks the D12 rules engine against worked examples from the rulebook plus statistics.
## Run res://tools/rules_test/rules_test.tscn and look for RULES| lines (RULES|result|PASS at the end).

const HexGrid = preload("res://game/hex/hex_grid.gd")
const HexMap = preload("res://game/hex/hex_map.gd")
const Terrain = preload("res://game/hex/terrain.gd")
const MoveRules = preload("res://game/rules/move_rules.gd")

var _failures := 0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101

	# Rulebook crit example: F4 rolls 6,6,4,5 at effective range 10. 6&6 is a critical hit and 4&5 falls
	# short, but 6&4 plus 6&5 gives two plain hits - and two hits is the better split.
	var g := Dice.best_groups([6, 6, 4, 5], 10)
	_check("crit example: best split has 2 hits", g["hits"] == 2, str(g))
	_check("crit example: ...and no critical", g["crits"] == 0, str(g))

	# Rulebook shooting example: 11, 7, 4 vs a defence 11 -> 7+4 = 11 meets range 11.
	g = Dice.best_groups([7, 4], 11)
	_check("shooting example: 7+4 is one hit", g["hits"] == 1, str(g))
	# Had the 11 survived: 11 alone and 7+4 make two hits.
	g = Dice.best_groups([11, 7, 4], 11)
	_check("shooting example: 11 and 7+4 are two hits", g["hits"] == 2, str(g))

	_check("single die meeting the range is a hit", Dice.best_groups([12], 12)["hits"] == 1)
	_check("nothing reaches a huge range", Dice.best_groups([12, 12, 12], 40)["hits"] == 0)
	_check("all dice together can reach a range", Dice.best_groups([6, 6, 6, 6], 24)["hits"] == 1)
	_check("empty pool", Dice.best_groups([], 5)["hits"] == 0)

	# A spare die may join a group to complete a twin pair (critical) without costing the hit.
	g = Dice.best_groups([9, 2, 2], 9)
	_check("spare dice make a critical", g["hits"] == 1 and g["crits"] == 1, str(g))
	# ...but never at the cost of a hit.
	g = Dice.best_groups([6, 6, 4, 6], 6)
	_check("hits come before criticals", g["hits"] == 4 - 1 or g["hits"] == 3, str(g))

	# Cancelling: equal dice vanish, and a cancelled 12 does not explode.
	var r := Dice.resolve([12, 5, 5, 3], [12, 5], rng)
	_check("cancelled 12s do not augment", r["attack_rolled"].size() == 4 and r["defence_rolled"].size() == 2, str(r))
	_check("cancel pairs removed from both pools", r["attack"] == [5, 3] and r["defence"] == [] and r["cancelled"] == 2, str(r))

	# An uncancelled 12 rolls an Augment Die that joins the pool.
	r = Dice.resolve([12, 4], [3], rng)
	_check("a 12 rolls an Augment Die", r["attack_rolled"].size() >= 3, str(r))

	# Statistics: every die has a 1/12 chance to explode, so a pool of N grows to N*12/11 dice.
	var total := 0
	var trials := 4000
	for i in trials:
		total += Dice.resolve(Dice.roll(10, rng), [] as Array[int], rng)["attack_rolled"].size()
	var mean := float(total) / trials
	_check("augment dice average (expected %.2f)" % (10.0 * 12.0 / 11.0), absf(mean - 10.0 * 12.0 / 11.0) < 0.15, "got %.3f" % mean)

	# Water: 11s explode too.
	r = Dice.resolve([11, 2], [] as Array[int], rng, Rules.WATER_EXPLODE_AT)
	_check("11 explodes in water", r["attack_rolled"].size() >= 3, str(r))

	# Defence dice cut the expected hits.
	var hits_open := 0
	var hits_defended := 0
	for i in 1500:
		hits_open += Combat.shoot(5, 0, 10, rng)["hits"]
		hits_defended += Combat.shoot(5, 4, 10, rng)["hits"]
	_check("defence dice reduce hits", hits_defended < hits_open, "%d vs %d" % [hits_defended, hits_open])

	# Speed check on a worst-case pool.
	var t0 := Time.get_ticks_msec()
	Dice.best_groups([12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 1, 12], 14)
	var elapsed := Time.get_ticks_msec() - t0
	_check("largest pool groups quickly (%d ms)" % elapsed, elapsed < 1500)

	# Unit conversions.
	_check("adjacent hexes are in base contact (0 in)", Rules.range_inches(1) == 0)
	_check("3 hexes apart = %d in" % Rules.range_inches(3), Rules.range_inches(3) == 2)
	_check("patrol of M4 = %d hexes" % Rules.inches_to_hexes(8), Rules.inches_to_hexes(8) == 8)

	_test_fire(rng)

	print("RULES|result|%s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))


## Burning terrain: only flammable terrain ignites, burning is Dangerous, fires burn down to burnt-out hexes.
func _test_fire(rng: RandomNumberGenerator) -> void:
	var map := HexMapFactory.create()
	add_child(map)
	map.generate(7, 0, 0, 12, [], "forested_hills")
	Fire.reset()
	var forest := HexMap.INVALID
	var plains := HexMap.INVALID
	for hex: Vector2i in HexGrid.range_around(Vector2i.ZERO, 12):
		if not map.has_hex(hex):
			continue
		var data: Dictionary = map.info(hex)
		if forest == HexMap.INVALID and bool(data["flammable"]) and data["type"] == Terrain.Type.FOREST:
			forest = hex
		if plains == HexMap.INVALID and data["type"] == Terrain.Type.PLAINS:
			plains = hex
	_check("fire: found forest and plains", forest != HexMap.INVALID and plains != HexMap.INVALID)
	_check("fire: plains cannot ignite", not Fire.ignite(map, plains))
	_check("fire: forest ignites", Fire.ignite(map, forest) and Fire.is_burning(forest))
	_check("fire: cannot ignite twice", not Fire.ignite(map, forest))
	var risk := MoveRules.hazard_risk(map, Movement.profile("walker"), [forest], "patrol", 20, rng)
	_check("fire: burning terrain is Dangerous", risk["hits"] == 1 and risk["rolls"].size() >= 1, str(risk))
	var turns := 0
	while Fire.is_burning(forest) and turns < 10:
		Fire.end_of_turn(map, rng)
		turns += 1
	_check("fire: forest burns out in %d turns" % turns, turns == int(Fire.FUEL[Terrain.Type.FOREST]) and Fire.is_burnt(forest), str(turns))
	_check("fire: burnt-out terrain cannot reignite", not Fire.ignite(map, forest))
	Fire.reset()
	map.queue_free()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_failures += 1
	print("RULES|%s|%s%s" % [label, "ok" if ok else "FAIL", "" if ok or detail.is_empty() else " - " + detail])
