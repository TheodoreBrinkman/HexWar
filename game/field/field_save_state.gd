extends RefCounted
## Saving and loading a height-map battle (see SaveGame for the files themselves): what a save holds, when saving is
## allowed, and how a saved battle is put back. The data is a BattleSave; the parts shared with the hex battle are in
## BattleSaveCommon. The battle passes itself in; nothing here keeps state, so the format lives in one place and can be
## tested apart from the scene.

const Unit = preload("res://game/units/unit.gd")
const BattleSave = preload("res://game/save/battle_save.gd")
const Common = preload("res://game/save/battle_save_common.gd")
const TurnPhase = preload("res://game/battle/turn_phase.gd")

const KIND := BattleSave.KIND_FIELD


## Why saving isn't possible right now ("" = possible).
static func blocker(b) -> String:
	if Net.is_online():
		return "Saving isn't available in multiplayer games."
	if b.game_over:
		return "The battle is over."
	if b.busy or b.acting != null or (b._phase != TurnPhase.Phase.IDLE and b._phase != TurnPhase.Phase.PICK_PATH) or b.ui.is_asking():
		return "Finish the current action first."
	return ""


## Everything needed to rebuild the battle as it stands, as the dictionary written to the save file.
static func capture(b) -> Dictionary:
	var save := Common.capture_header(b, KIND)
	save.layout = b.map.layout()
	Common.capture_units(b, save, func(unit: Node3D, entry: Dictionary) -> void:
		entry["x"] = unit.position.x
		entry["z"] = unit.position.z
		entry["fid"] = unit.fid)
	return save.to_dict()


## Makes the game setup (forces, table, environment) match the save, before the table is built.
static func apply_setup(data: Dictionary) -> void:
	var save := BattleSave.from_dict(data) as BattleSave
	Common.apply_setup_header(save)
	SceneRouter.setup.field_layout = save.layout
	SceneRouter.setup.map_kind = MapKind.TABLE


## Puts the saved elements back on the freshly built table.
static func restore_units(b, data: Dictionary) -> void:
	var save := BattleSave.from_dict(data) as BattleSave
	var entries: Array = []
	for entry: Dictionary in save.units:
		var kind := str(entry.get("kind", ""))
		if not UnitDB.has_unit(kind):
			continue
		var unit := Unit.new()
		unit.setup(kind, int(entry.get("team", 0)), Vector2i.ZERO)
		unit.died.connect(b._on_unit_died)
		unit.fid = int(entry.get("fid", b.units.size()))
		b.add_child(unit)
		unit.import_state(entry)
		unit.position = b.map.standing_position(Vector2(float(entry.get("x", 0.0)), float(entry.get("z", 0.0))), unit.fly_height)
		b.units.append(unit)
		entries.append(entry)
	Common.link_locks(b, entries)


## The turn, the dice and whose go it is, instead of starting a fresh turn.
static func finish_restore(b, data: Dictionary) -> void:
	Common.restore_turn(b, BattleSave.from_dict(data) as BattleSave, data)
