class_name GameSetup
extends Resource
## The settings for the next skirmish: map, number of players and each player's force. The Quick Play
## screen (or the network lobby, or a loaded save) fills these in; the battle reads them (and falls back to
## the default two squads when it is started on its own, e.g. by the tests).
##
## This is a Resource instance, not static state: there is exactly one in play, owned by the SceneRouter
## autoload (SceneRouter.setup), which is replaced with SceneRouter.new_setup() to start from defaults. The
## constants and the pure map helpers (map_args, hexes, map_center...) stay static.
##
## Scale: 1 hex = 1 inch of the tabletop game, so a 4' x 6' table is 55 x 72 hexes and a 3' hexagonal
## table is a hexagon of radius 20 (about 36 inches flat to flat).

const HexGrid = preload("res://game/hex/hex_grid.gd")

const MIN_PLAYERS := 2
const MAX_PLAYERS := 6

const SHAPES: Array[String] = ["rectangle", "hexagon", "skirmish"]
const SHAPE_LABELS := {
	"rectangle": "Table 4' x 6' (72 x 55 hexes)",
	"hexagon": "Hexagon 3' (radius 20)",
	"skirmish": "Small skirmish (radius 5)",
}
## Rectangle: 72 inches wide; 48 inches deep is 55 rows because rows are only 0.866 hex apart.
const RECT_COLS := 72
const RECT_ROWS := 55
const HEX_RADIUS := 20
const SKIRMISH_RADIUS := 5

const DEFAULT_BUDGET := 12 # total Class per force
const DEFAULT_MIN_ELEMENTS := 3
const DEFAULT_MAX_ELEMENTS := 8

## Colors and names used when a player has no faction (or shares one with another player).
const DEFAULT_TEAM_COLORS: Array[Color] = [
	Color(0.2, 0.55, 1.0), Color(1.0, 0.4, 0.2), Color(0.3, 0.85, 0.35),
	Color(0.75, 0.4, 1.0), Color(1.0, 0.5, 0.78), Color(0.88, 0.92, 0.96),
]
const DEFAULT_TEAM_NAMES: Array[String] = [
	"Blue Squadron", "Red Squadron", "Green Squadron", "Violet Squadron", "Pink Squadron", "White Squadron",
]

@export_group("Players")
@export var player_factions: Array = [] ## per player: faction key, or "" for none
@export var player_names: Array = [] ## per player: the person's name (network games only)
@export_group("Battlefield")
@export var shape := "rectangle"
@export var biome := "temperate" ## see Biome: "random" picks one from the battle's seed
@export var environment := "||" ## BattleEnv.encode() of the optional environmental conditions / off-world setting
@export var map_kind := "" ## this game's battlefield (MapKind.HEX / TABLE); "" = follow the setting (SettingsManager.map_kind)
@export var field_layout: Dictionary = {} ## the table's layout (FieldMap.layout()) when the kind is TABLE; empty = a demo table
@export_group("Forces")
@export var forces: Array = [] ## one Array of unit ids per player; empty = use the default squads


## Arguments for HexMap.generate(): {cols, rows, radius}.
static func map_args(map_shape: String) -> Dictionary:
	match map_shape:
		"hexagon":
			return {"cols": 0, "rows": 0, "radius": HEX_RADIUS}
		"skirmish":
			return {"cols": 0, "rows": 0, "radius": SKIRMISH_RADIUS}
	return {"cols": RECT_COLS, "rows": RECT_ROWS, "radius": 0}


static func hexes(map_shape: String) -> Array[Vector2i]:
	var args := map_args(map_shape)
	if int(args["cols"]) > 0:
		return HexGrid.rectangle(int(args["cols"]), int(args["rows"]))
	return HexGrid.within_radius(int(args["radius"]))


## Center of the map in world meters.
static func map_center(map_shape: String) -> Vector3:
	var args := map_args(map_shape)
	if int(args["cols"]) > 0:
		# The rectangle starts at the world origin and extends toward +x and +z.
		var half := map_half_extent(map_shape)
		return Vector3(half.x, 0.0, half.y)
	return Vector3.ZERO


## Half the width and depth of the map in world meters (hex centers).
static func map_half_extent(map_shape: String) -> Vector2:
	var args := map_args(map_shape)
	if int(args["cols"]) > 0:
		return Vector2(
			(int(args["cols"]) - 1) * HexGrid.HEX_WIDTH * 0.5 + HexGrid.HEX_WIDTH * 0.25,
			(int(args["rows"]) - 1) * HexGrid.SIZE * 1.5 * 0.5
		)
	var radius := float(args["radius"])
	return Vector2(radius * HexGrid.HEX_WIDTH, radius * HexGrid.SIZE * 1.5)


## The forces to field: the configured ones, or the two default squads.
func current_forces() -> Array:
	if not forces.is_empty():
		return forces
	return [Array(UnitDB.squad("alpha")), Array(UnitDB.squad("bravo"))]


## The faction key of a player's force ("" when none).
func faction_of(team: int) -> String:
	return str(player_factions[team]) if team >= 0 and team < player_factions.size() else ""


## The name of the person playing a seat in a network game, or "" in local games.
func player_name(team: int) -> String:
	return str(player_names[team]) if team >= 0 and team < player_names.size() else ""


## True when another player picked the same faction, so colors and names must stay distinguishable.
func _faction_shared(team: int) -> bool:
	var key := faction_of(team)
	for other in player_factions.size():
		if other != team and faction_of(other) == key:
			return true
	return false


## The color of a player's units: the faction's primary color, or the default color for the seat.
func team_color(team: int) -> Color:
	var key := faction_of(team)
	if key != "" and Factions.has_faction(key) and not _faction_shared(team):
		return Factions.get_def(key)["primary"]
	return DEFAULT_TEAM_COLORS[team % DEFAULT_TEAM_COLORS.size()]


## The name of a player's force: the faction name, or "Blue Squadron" etc.
func team_name(team: int) -> String:
	var seat := DEFAULT_TEAM_NAMES[team % DEFAULT_TEAM_NAMES.size()]
	var key := faction_of(team)
	if key == "" or not Factions.has_faction(key):
		return seat
	var faction_name := Factions.display_name(key)
	return "%s (%s)" % [faction_name, seat.replace(" Squadron", "")] if _faction_shared(team) else faction_name


## Class value (cost) of a list of unit ids.
static func force_cost(unit_ids: Array) -> int:
	var total := 0
	for id: String in unit_ids:
		total += int(UnitDB.get_def(id)["c"])
	return total
