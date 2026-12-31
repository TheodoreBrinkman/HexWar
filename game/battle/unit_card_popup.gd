class_name UnitCardPopup
extends Control
## A floating UnitCard that can be shown next to any point on screen (the pointer, a list entry...)
## and hidden again. It never takes mouse input, so showing it can't steal hover from what it
## describes. Reusable anywhere a unit needs a quick look: instance unit_card_popup.tscn (or UnitCardPopup.create()),
## then call show_near() / hide_card().

const GAP := 14.0 ## distance from the anchor point
const EDGE := 8.0 ## minimum distance from the screen edge
const SCENE_PATH := "res://game/battle/unit_card_popup.tscn" # loaded lazily: the scene uses this script

@onready var _card: UnitCard = $Card


static func create() -> UnitCardPopup:
	return (load(SCENE_PATH) as PackedScene).instantiate() as UnitCardPopup


## Shows `unit`'s card with its top-left corner at `anchor` (screen coordinates), shifted so that the
## whole card stays on screen. `prefer_left` puts it to the left of the anchor instead of the right.
func show_near(unit: Node3D, anchor: Vector2, prefer_left := false) -> void:
	if unit == null or not is_instance_valid(unit):
		hide_card()
		return
	_card.show_unit(unit)
	var screen := get_viewport_rect().size
	var pos := anchor + Vector2(GAP, GAP)
	if prefer_left:
		pos.x = anchor.x - GAP - UnitCard.CARD_SIZE.x
	# Flip to the other side of the anchor rather than cover it, then clamp.
	if pos.x + UnitCard.CARD_SIZE.x > screen.x - EDGE:
		pos.x = anchor.x - GAP - UnitCard.CARD_SIZE.x
	if pos.y + UnitCard.CARD_SIZE.y > screen.y - EDGE:
		pos.y = anchor.y - GAP - UnitCard.CARD_SIZE.y
	position = Vector2(
		clampf(pos.x, EDGE, maxf(EDGE, screen.x - UnitCard.CARD_SIZE.x - EDGE)),
		clampf(pos.y, EDGE, maxf(EDGE, screen.y - UnitCard.CARD_SIZE.y - EDGE)))
	visible = true


func hide_card() -> void:
	visible = false
