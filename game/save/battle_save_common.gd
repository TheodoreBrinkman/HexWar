extends RefCounted
## The parts of saving and loading that the hex battle and the height-map battle do the same way: the header (seeds,
## dice, turn, order, setup), the close-combat locks and putting the turn back. HexSaveState and FieldSaveState call
## these and add only what is particular to their table. The battle is passed in; nothing here keeps state.

const BattleSave = preload("res://game/save/battle_save.gd")


## A BattleSave holding everything both battles share. The caller adds the units' positions and its own extras.
static func capture_header(b: Node3D, kind: String) -> BattleSave:
	var save := BattleSave.new()
	save.kind = kind
	save.seed_value = int(b._seed)
	save.rng_seed = b.rng.seed
	save.rng_state = b.rng.state
	save.turn_number = b.turn_number
	save.active_team = b.active_team
	save.turn_order.assign(b.turn_order)
	save.team_count = b.team_count
	save.biome = SceneRouter.setup.biome
	save.environment = SceneRouter.setup.environment
	save.forces = SceneRouter.setup.current_forces()
	save.factions = SceneRouter.setup.player_factions
	save.names = SceneRouter.setup.player_names
	return save


## One saved entry per element (Unit.export_state plus the close-combat partner's place in the list). `extra` is called
## with (unit, entry) so a battle can add its own fields (a hex battle needs none; the field battle adds x, z and id).
static func capture_units(b: Node3D, save: BattleSave, extra: Callable = Callable()) -> void:
	var index := {}
	for i in b.units.size():
		index[b.units[i]] = i
	for unit in b.units:
		var entry: Dictionary = unit.export_state()
		if extra.is_valid():
			extra.call(unit, entry)
		entry["lock"] = int(index.get(unit.locked_with, -1)) if unit.locked_with != null else -1
		save.units.append(entry)


## The setup fields both battles take from a save, before the table is built.
static func apply_setup_header(save: BattleSave) -> void:
	SceneRouter.setup.biome = save.biome if save.biome != "" else SceneRouter.setup.biome
	SceneRouter.setup.environment = save.environment if save.environment != "" else SceneRouter.setup.environment
	SceneRouter.setup.forces = save.forces
	SceneRouter.setup.player_factions = save.factions
	SceneRouter.setup.player_names = save.names


## Close-combat locks refer to elements by their place in the saved list; `entries` are the saved entries that became
## units, in the order the units were added to the battle.
static func link_locks(b: Node3D, entries: Array) -> void:
	for i in entries.size():
		var partner := int((entries[i] as Dictionary).get("lock", -1))
		if partner >= 0 and partner < b.units.size():
			b.units[i].locked_with = b.units[partner]


## The turn, the dice and whose go it is, instead of starting a fresh turn.
static func restore_turn(b: Node3D, save: BattleSave, data: Dictionary) -> void:
	b.rng.seed = save.rng_seed if data.has("rng_seed") else b.rng.seed
	b.rng.state = save.rng_state if data.has("rng_state") else b.rng.state
	b.turn_number = save.turn_number
	b.turn_order.clear()
	b.turn_order.append_array(save.turn_order)
	if b.turn_order.is_empty():
		b.turn_order.assign(b._alive_teams())
	b.active_team = save.active_team if data.has("active_team") else (b.turn_order[0] if not b.turn_order.is_empty() else 0)
	b.acting = null
	b.ui.notify("Saved game loaded - turn %d, %s to activate." % [b.turn_number, SceneRouter.setup.team_name(b.active_team)], "good")
	b._select(null)
