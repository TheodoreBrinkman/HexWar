class_name MapKind
extends RefCounted
## The two kinds of battlefield and every decision that depends on which one is in use, in one place:
##   HEX   - the hex map (game/battle), shaped by SceneRouter.setup.shape and biome.
##   TABLE - the height-map table (game/field), described by a FieldMap layout (SceneRouter.setup.field_layout).
## The configuration setting is SettingsManager.map_kind (Settings > Gameplay). A game set-up screen may override it for
## one game by setting SceneRouter.setup.map_kind; MapKind.current() answers with whichever applies.

const HEX := "hex"
const TABLE := "table"
const ALL: Array[String] = [HEX, TABLE]
const LABELS := {HEX: "Hex map", TABLE: "Height-map table"}
const DEFAULT := TABLE


static func is_valid(kind: String) -> bool:
	return ALL.has(kind)


## The configured kind (the setting), HEX when it is missing or unknown.
static func configured() -> String:
	var kind := str(SettingsManager.map_kind)
	return kind if is_valid(kind) else DEFAULT


## The kind for the next game: this game's choice when one was made, otherwise the configured kind.
static func current() -> String:
	return SceneRouter.setup.map_kind if is_valid(SceneRouter.setup.map_kind) else configured()


static func uses_table() -> bool:
	return current() == TABLE


## The battle scene that plays a kind.
static func battle_scene(kind: String) -> String:
	return SceneRouter.FIELD_BATTLE if kind == TABLE else SceneRouter.BATTLE


## A table layout means a table game; none means the hex map (how a network game's rules carry the kind).
static func of_layout(layout: Dictionary) -> String:
	return TABLE if not layout.is_empty() else HEX


## Saved games record the table as "field" (the name the save format has always used).
static func of_save(save_kind: String) -> String:
	return TABLE if save_kind == "field" else HEX


static func save_kind(kind: String) -> String:
	return "field" if kind == TABLE else "hex"


## A fresh, flat 72" x 48" table with no pieces (the table editor starts from this).
static func default_layout() -> Dictionary:
	return {"preset": "flat", "seed": 0, "width": FieldMap.DEFAULT_WIDTH, "depth": FieldMap.DEFAULT_DEPTH, "cell": FieldMap.DEFAULT_CELL, "pieces": []}
