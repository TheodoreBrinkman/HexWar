class_name UnderstudyGame
extends RefCounted
## Your game's rules, the way Understudy runs them. Extend this class and override the methods below; give the
## session a function that makes a fresh instance (UnderstudySession.game_factory), because it keeps several: the
## host's (the real match), the shadow's (a warm copy ready to take over), and each player's own prediction.
##
## The contract:
## - The match advances only through step(), one tick (1/60 s) at a time. Never read the clock, the scene tree,
##   Input or a random number generator you don't save in the state from inside step().
## - save_state() returns everything step() depends on as bytes; load_state() of those bytes gives back an instance
##   that steps exactly like the one that saved them.
## - Inputs are bytes you define (make them small: a few bytes a tick). A player's input can be missing for a tick
##   (late or lost): step() then gets a repeat of their last one.
##
## Failover works with ordinary game code. Making step() give bit-identical results on every machine (strict
## mode) adds one thing: the shadow then checks the host tick by tick and reports any difference, which catches a
## host that cheats or a bug that makes machines disagree. See UnderstudyMath and the README for the rules.


## A player joins the match. The host calls this; the result travels to everyone in the state. Decide their team,
## spawn point and so on here.
func add_player(_id: int) -> void:
	pass


## A player leaves the match (quit, dropped, or replaced).
func remove_player(_id: int) -> void:
	pass


## Advance the match by one tick. `inputs`: player id -> that player's input bytes for this tick (a repeat of their
## last input if this one is late). A player who has never sent an input has no entry.
func step(_tick: int, _inputs: Dictionary) -> void:
	push_error("UnderstudyGame.step() is not implemented")


## Everything step() depends on, as bytes.
func save_state() -> PackedByteArray:
	push_error("UnderstudyGame.save_state() is not implemented")
	return PackedByteArray()


## Replace this instance's state with bytes from save_state().
func load_state(_data: PackedByteArray) -> void:
	push_error("UnderstudyGame.load_state() is not implemented")


## Optional, for desync reports: a readable description of how two saved states differ ("player 7 x: 3.25 vs
## 3.2500001"). The default only says that they differ.
func describe_difference(a: PackedByteArray, b: PackedByteArray) -> String:
	if a == b:
		return ""
	var n := mini(a.size(), b.size())
	for i in n:
		if a[i] != b[i]:
			return "states differ from byte %d (of %d and %d bytes)" % [i, a.size(), b.size()]
	return "states differ in length (%d and %d bytes)" % [a.size(), b.size()]
