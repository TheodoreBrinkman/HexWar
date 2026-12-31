# The height-map battlefield

An alternate map type to the hex map: smooth ground in continuous space, like the tabletop. Code is in `res://game/field/`. Play it from **Quick Play** (the **Battlefield** dropdown picks the map kind; it defaults to the height-map table, and "Edit table..." opens the table editor) or from a **multiplayer lobby** (the host ticks "Height-map table"). Try the sandbox with `res://game/field/field_demo.tscn`.

The map kind is a setting, not a branch scattered through the code: `MapKind` (`game/setup/map_kind.gd`) names the kinds (hex or height-map table) and `SceneRouter.setup.map_kind` holds the choice (`SceneRouter.setup` is the one `GameSetup` Resource for the game being set up or played). Screens ask `MapKind` which scene to load and which options to show.

Regression tests (all run by `res://tools/run_all_tests.tscn`, which writes `tools/run_all_result.txt`; each suite writes its own `tools/*_result.txt`): `map_kind_test`, `hex_activation_test`, `field_battle_test`, `field_net_test`, `field_reach_test`, `save_test`, `screens_test`, `ui_layout_test`, `input_actions_test`, `pck_check`, `export_refs_test`. Older checks `field_test.tscn` and `field_editor_check.tscn` can still be run on their own. A test that raises a script error inside its coroutine still ends with PASS, so `field_battle_test` and `field_net_test` carry an `EXPECTED_CHECKS` guard that fails them if too few checks ran.

## Units and space

- Meters: `x` across the table, `z` down it, `y` up. The default table is 540 x 360 m (72 x 48 inches). One inch of the tabletop rules is 7.5 m (`Rules.METERS_PER_INCH`); ranges and movement are converted with `Rules.meters_to_inches` (rounded up).
- The ground is a height grid (2 m cells) read with bilinear interpolation (`HeightField.height_at`), so heights, slopes and normals exist everywhere.

## Setting up a table

1. **Surface.** `FieldMap.generate(preset, seed)`. Presets (`HeightField.PRESETS`): `flat`, `gentle`, `rolling`, `ridge`, `valley`, `plateau`, `craters`, or `image:res://picture.png` (brightness is height). Same preset and seed give the same ground on every machine.
2. **Pieces.** `FieldMap.add_piece(id, Vector2(x, z), yaw)` returns the index (-1 if refused); `remove_piece(index)`. Hills reshape the ground; foliage and structures stand on it.
3. **Layout.** `FieldMap.layout()` is a JSON-safe Dictionary `{preset, seed, width, depth, cell, pieces: [{id, x, z, yaw}]}`, plus `paint: [[id, ax, az, bx, bz, radius]]` when terrain has been painted; `load_layout()` rebuilds the identical table. Unknown ids (a missing mod) are skipped with a warning.

**Painted terrain.** Any `foliage`-kind piece can also be painted with a brush (`FieldMap.paint_stroke(id, a, b, radius)`, then `refresh_paint()`; `FieldPaint` holds the strokes). A spot holds one painted type (the latest stroke wins; id `""` erases). Each painted type answers the same `piece_*` queries as a placed piece (indices `pieces.size()` to `piece_count() - 1`), so line of sight, paths and reach treat it like one. Painted and placed foliage that overlap both count. At most 1000 strokes (`FieldLayout.MAX_STROKES`), radius 1 to 60 m.
4. **Table editor** (`FieldEditor`, a full-screen overlay): choose the surface and seed, pick a piece, left click places, right click removes, Q/E turn, wheel zooms, WASD or middle drag pans, Esc cancels. With **Brush** ticked, left drag paints the selected foliage type and right drag erases; the spin box is the brush radius in inches. Emits `finished(layout, accepted)`. Used by Quick Play and the lobby.

## Playing on the table (`FieldBattle`, `field_battle.tscn`)

Skirmish using the normal HUD (`BattleUI`) and the existing rules code (`Combat`, `MoveRules`, `Targeting.combat_class`, `BattleEnv`, `MunitionFX`). Hot-seat from Quick Play, or over the network (below). It loads `SceneRouter.setup.field_layout` (or a random demo table when empty and offline) and the forces from `SceneRouter.setup.current_forces()`, deploying them on opposite sides, avoiding blocked pieces, steep slopes and overlaps.

- Camera: WASD pan, Q/E rotate, right-drag orbit, wheel zoom.
- Turn flow as the hex battle: initiative, tokens, victory check.

### Actions

| Action | How it works on the table |
|---|---|
| Cautious / Patrol / Rapid | Multi-click path. The line is cyan within the allowance, red beyond. Right click undoes a point, Enter confirms, Esc cancels. Too-long paths are refused ("Too long: x of y inches"), as is ending in contact with an enemy or on another unit, or passing through enemies. Afterwards you pick a facing (click, Enter keeps, Esc restores). Rapid is one straight line. The movement layer comes from the steepest grade on the path. |
| Jump | One straight leap of up to M inches ignoring the terrain in between (only the landing spot is checked). Needs `jump_jets` and ready jets; the jets are spent. |
| Reload | Roll D dice; any die above the Damage Bar total recharges the jets. |
| Shoot / Aimed shot / Move & Shoot | `FieldTargeting.assess`: disarmed, close combat, arc of fire and `FieldLOS` (eye 0.85 x height, aim 0.5 x height). Range is the 3D distance in inches minus 1, plus the height difference for aircraft; cover of 6 or more, or no line, means no shot. |
| Charge | Click an enemy in sight. The element runs in a straight line to base contact (6.5 m from the target), at Rapid or Patrol allowance, with nobody else in the way. Guards (the target included) may fire first. The defender spends a token (or counter-charges from Guard, or is passive with none left), then both roll a Combat Roll with the usual Class modifiers (`Targeting.combat_class`, distance in inches). |
| Strike / Break off | For elements locked in close combat (they can't move, shoot or be shot). The winner of a Combat Roll chooses to stay locked or break off; a break-off steps the element 9 m directly away onto free ground. A draw separates both. |
| Guard | Last action only. After an enemy action, a guard that saw the enemy at any point (path sampled every 14 m) may shoot at it. Cleared at the end of the turn. |
| Dig In / Do Nothing / Hover | As in the hex battle. |

Not supported yet: the AI.

### Reach shading

While an element is choosing a path, `FieldReach` works out where it can get to and `FieldOverlay` paints it on the ground: shaded ground is reachable, and the yellow and orange bands mark rough and difficult going. A click beyond the allowance is shortened to the farthest legal point ("Shortened..."), and with nothing left the hint reads "No movement left". The movement rules themselves live in `FieldMoveRules`; `field_reach_test` covers them.

### Code layout

`FieldBattle` (`game/field/field_battle.gd`) is a coordinator. The work is split into components that each hold a reference to it (plain `RefCounted` scripts loaded with `preload`, no `class_name`): `field_camera`, `field_input` (clicks, by phase), `field_activation` (the action flow), `field_combat`, `field_move_rules`, `field_overlay`, `field_hud`, `field_action_menu`, `field_deployment`, `field_layout`, `field_net_bridge` (the decisions below) and `field_save_state`. What the battle is waiting for is a `TurnPhase.Phase` (`IDLE`, `PICK_PATH`, `PICK_TARGET`, `PICK_SHOT`, `PICK_FACING`, in `game/battle/turn_phase.gd`), shared with the hex battle. Turn order and damage use `BattleTurns` and `BattleDamage`, also shared. See ARCHITECTURE.md.

## Saving and loading

Both battles use the same named-save store, `SaveGame` (`res://game/save/save_game.gd`): any number of saves, one JSON file each in `user://saves/`, the player's own name kept inside the file (same name, ignoring case, replaces the save; a name that would clash on disk gets its own file). The old single `user://savegame.json` is imported once as "Old save".

- **Saving:** Esc opens the pause menu. "Save Game" (and "Save and exit" under Main Menu) opens a page with a name box (it offers the last name used, or "Save N"), a list of existing saves (click one to replace it) and Save / Cancel. Saving over an existing name asks for a second press. Saving is refused in a network game, after the battle is over, and while an action, a facing, a target or a prompt is open.
- **Loading:** the main menu's "Load Game" button (shown when any save exists) opens a list, newest first, with each save's name, table type, turn and time; click to load, Delete (asked twice) to remove. A save's `kind` (`hex` or `field`) picks the scene.
- **What a field save holds:** the table (`layout`), the forces, factions and names, every element (`Unit.export_state()` plus its x and z, spawn number and close-combat partner), the turn number, whose go it is, the initiative order and the dice generator's seed and state. After loading, play carries on exactly as it would have, including the next dice rolls.
- **Format:** both battles capture into one typed object, `BattleSave` (`game/save/battle_save.gd`), which converts to and from the JSON dictionary. Every save carries a `version`; `BattleSave.migrate()` upgrades older files and refuses newer ones. A change to the save format means bumping `BattleSave.VERSION` and adding a migration step. `FieldSaveState` and `HexSaveState` do the capture and restore for each battle.

`tools/save_test.tscn` checks the store (names, overwrite, delete, listing) and a save / load round trip for a field battle and a hex battle.

## Multiplayer

**Lobby.** The layout travels in the match rules as `rules["field"]` (`{}` = hex map). The lobby leader has a "Height-map table" checkbox and an "Edit table..." button (others get "View table...") and calls `Net.set_field(layout)`. The `field` command in `HexWarMatch` accepts it from seat 0 only, cleans it with `FieldLayout.sanitize()` (numbers clamped, junk, more than 400 pieces and more than 1000 paint strokes dropped), unreadies all seats, and ignores unusable layouts. At battle start `SceneRouter.setup.field_layout` holds it on every machine, and the lobby loads `FIELD_BATTLE` instead of the hex battle when it is not empty.

**Battle.** Same model as the hex battle: every machine runs the same seeded simulation (`Net.game_seed`) and feeds it the same ordered stream of decisions (`Net.submit_input` / `peek_input` / `pop_input`); the host never simulates for anyone. Offline, the same entry points act directly. `FieldBattle._pump_net` applies the next item only once the battle has reached the state it is for (not busy, a facing or target being awaited, a prompt open). Decisions:

| Kind | Arguments |
|---|---|
| `do` | `[unit number, action id, target unit number or -1, path corners]` |
| `face` | `["keep" / "restore" / "turn", point]` |
| `target` | `[unit number or -1]` (-1 holds fire; Move & Shoot) |
| `prompt` | `[option id]` (hit allocation, stay locked or break off, guard reactions) |
| `left` | `[player name]`; queued by `Net` when a seat leaves. The seat's elements are removed (a forfeit) and play carries on, or the battle ends if one force is left. |

A decision can only carry whole numbers, strings, bools, Vector2i and arrays of at most 16 items (`HexWarMatch._clean`), so path corners and points are sent as `Vector2i` in tenths of a metre and a path in a network game is limited to 15 corners (`FieldBattle.MAX_NET_POINTS`). Elements are named by their spawn number (meta `fid`), the same on every machine. Every decision is re-validated when applied (right team, element able to act, action enabled, path legal, target in sight), so a stale or invalid one is simply ignored. `Net.BUILD_TAG` is `hexwar-net-7`. (The hex battle still keeps a leaver's elements on the table; it ignores the `left` item.)

`tools/field_net_test.tscn` runs one battle that makes decisions, records the stream, then runs a second battle (same seed) fed only the recorded stream; both must end in exactly the same state. It also checks that bad decisions are dropped and that a leaving seat forfeits. It does not open a real connection, so a test across two machines is still worth doing.

## Piece catalogue (`res://data/field_pieces.json`)

| Key | Meaning |
|---|---|
| `kind` | `hill` reshapes the ground; `foliage` (can also be painted; `los: open` gives movement-only ground such as Rubble and Bog); `structure`. |
| `footprint` | `circle` (`radius`) or `box` (`size: [x, z]`, turned by yaw). |
| `height` | Hill: peak raise in metres (negative digs a crater). Foliage: height. Structure: roof height. |
| `edge` | Hill boxes: width of the smooth falloff. |
| `los` | `solid`, `foliage`, `structure` or `open`. |
| `grade` | Movement grade (0 impassable, 1 plain, 2 rough, 3 difficult). |
| `cover` | Extra range added to shots through it. |
| `color` | Colour of the building block. |
| `decor` | Props: `{shape, scatter or count, fill, radius, height, color}` or `{model, scale, yaw}`. |

Mods add pieces with a `field_pieces` data file (listed in `mod.json` as `"field_pieces": ["field_pieces.json"]`); `example_mod` has a Crystal Spire.

## Line of sight (`FieldLOS.check(map, eye, aim)`)

Sampled every metre along the 3D line:

- **Ground** blocks whenever it rises above the line.
- **Foliage** is see-through; each inch inside it adds 1 inch of range, and 6 inches or more blocks (`Rules.FOLIAGE_BLOCK_INCHES`). Above the treetops is clear.
- **Solid structures** block below their roof.
- **Open structures** never block but give partial cover (`LineOfSight.PARTIAL_COVER_RANGE`, 3 inches).

Result: `{los, cover, foliage_inches, partial_cover, blocked_by}`.

## Drawing paths (`FieldPath`)

`FieldPath.new(map, max_slope_deg = 40)`: `add_point(xz)` returns `""` or the refusal reason (`off the table`, `too steep (N degrees)`, `blocked by <piece>`); `blocked_by(xz)` tests a spot; `undo()`, `clear()`; `measure()` gives length along the ground, worst grade and steepest slope; `truncate(max_inches)`; `polyline()`.

## Not done yet

- AI.
- Dragging placed pieces, saving table layouts on their own, surface-type splat, TreeGen Studio models as decor.
