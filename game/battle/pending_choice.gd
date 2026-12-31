extends RefCounted
## A question the battle has put to the player and is waiting on (the facing after a move, the target of a shot), shared by
## both battles. The activation calls begin(), then `await choice.wait()`; whoever answers (a click, the keyboard, the network
## stream) calls resolve(value). Replaces a done-signal plus a separate "picked" variable per question.
##
## begin() opens the question; resolve() while nothing is open does nothing (an answer for a question nobody asked is
## dropped); wait() returns at once with the last answer when the question was already answered.

signal resolved

var open := false
var value: Variant = null


func begin() -> void:
	open = true
	value = null


func resolve(answer: Variant = null) -> void:
	if not open:
		return
	open = false
	value = answer
	resolved.emit()


## Waits for the answer and returns it (null = no answer, e.g. "hold fire").
func wait() -> Variant:
	if open:
		await resolved
	return value
