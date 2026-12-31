class_name SeatRow
extends HBoxContainer
## One line of the lobby's player list: colour swatch, name (with host / you tags), faction, Class, element count and
## ready state. The lobby instances seat_row.tscn per seat and calls setup() once the row is in the tree.

const READY_COLOR := Color(0.55, 0.9, 0.6)
const WAITING_COLOR := Color(0.5, 0.65, 0.72)

@onready var swatch: ColorRect = %Swatch
@onready var name_label: Label = %NameLabel
@onready var info_label: Label = %InfoLabel
@onready var ready_label: Label = %ReadyLabel


## `index` is the seat number; `seat` is the entry in Net.seats.
func setup(index: int, seat: Dictionary) -> void:
	var faction: String = seat["faction"]
	var known := faction != "" and Factions.has_faction(faction)
	var color: Color = Factions.get_def(faction)["primary"] if known else GameSetup.DEFAULT_TEAM_COLORS[index % GameSetup.DEFAULT_TEAM_COLORS.size()]
	swatch.color = color
	var tags := ""
	if index == 0:
		tags += " (host)"
	if index == Net.local_team():
		tags += " (you)"
	name_label.text = "%s%s" % [seat["name"], tags]
	name_label.add_theme_color_override("font_color", color.lightened(0.2))
	var force: Array = seat["force"]
	info_label.text = "%s  C%d  %d el" % [Factions.display_name(faction) if known else "Generic", GameSetup.force_cost(force), force.size()]
	var is_ready := bool(seat["ready"])
	ready_label.text = "READY" if is_ready else "..."
	ready_label.add_theme_color_override("font_color", READY_COLOR if is_ready else WAITING_COLOR)
