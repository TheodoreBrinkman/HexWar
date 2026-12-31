extends RefCounted
## Saving and loading a hex battle: what is captured (seed, dice, turn, every element, the fires) and how a saved game is
## put back on the freshly rebuilt table. The data is a BattleSave; the parts shared with the height-map battle are in
## BattleSaveCommon. The battle decides WHEN a save is allowed (see its `_save_blocker`).

const Unit = preload("res://game/units/unit.gd")
const BattleSave = preload("res://game/save/battle_save.gd")
const Common = preload("res://game/save/battle_save_common.gd")


## The battle as it stands, as the dictionary written to the save file.
static func capture(b: Node3D) -> Dictionary:
	var save := Common.capture_header(b, BattleSave.KIND_HEX)
	save.shape = SceneRouter.setup.shape
	Common.capture_units(b, save)
	for hex: Vector2i in Fire.burning:
		save.burning.append([hex.x, hex.y, int(Fire.burning[hex])])
	for hex: Vector2i in Fire.burnt:
		save.burnt.append([hex.x, hex.y])
	return save.to_dict()


## Makes the game setup (forces, table, environment) match the save, before the table is built.
static func apply_setup(data: Dictionary) -> void:
	var save := BattleSave.from_dict(data) as BattleSave
	SceneRouter.setup.shape = save.shape if save.shape != "" else SceneRouter.setup.shape
	Common.apply_setup_header(save)


## Puts a saved game's units, fire, turn and dice back on the freshly rebuilt table.
static func restore(b: Node3D, data: Dictionary) -> void:
	var save := BattleSave.from_dict(data) as BattleSave
	var spawned_for: Array = [] # the saved entries that became units, in order
	for entry: Dictionary in save.units:
		var kind := str(entry.get("kind", ""))
		if not UnitDB.has_unit(kind):
			continue
		var hex_pair: Array = entry.get("hex", [0, 0])
		var unit: Unit = b._spawn_unit(kind, int(entry.get("team", 0)), Vector2i(int(hex_pair[0]), int(hex_pair[1])))
		unit.import_state(entry)
		unit.position = b.map.standing_position(unit.hex, unit.fly_height)
		spawned_for.append(entry)
	Common.link_locks(b, spawned_for)
	Fire.reset()
	for item: Array in save.burning:
		Fire.burning[Vector2i(int(item[0]), int(item[1]))] = int(item[2])
	for item: Array in save.burnt:
		Fire.burnt[Vector2i(int(item[0]), int(item[1]))] = true
	b._sync_fire_visuals()
	Common.restore_turn(b, save, data)
