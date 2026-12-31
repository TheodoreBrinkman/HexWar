# HexWar architecture

A map of how the game fits together. Keep it in step with the code: when you add an autoload, a battle component, a data file or a screen, update the matching section and diagram here (and MODDING.md / HEIGHTMAP.md when mods or the height-map battlefield are affected).

HexWar is a turn-based sci-fi tactical game (Hardwar rules) in Godot 4, written in GDScript. Game code is in `res://game/`, screens in `res://ui/`, data in `res://data/`, developer tools and tests in `res://tools/`.

## Autoloads

Three game autoloads, plus engine helpers:

| Autoload | Script | Job |
|---|---|---|
| `SettingsManager` | `autoload/` | Reads and writes user settings (audio, display, input, export options) and applies them. |
| `SceneRouter` | `autoload/` | The only place that changes scene: constants `MAIN_MENU`, `LOBBY`, `BATTLE`, `FIELD_BATTLE`; `SceneRouter.is_current(path)` for checks. It also owns the one `GameSetup` Resource for the game being set up or played (`SceneRouter.setup`; `SceneRouter.new_setup()` starts a fresh one). |
| `Net` | `autoload/net.gd` | Multiplayer: lobby state, match rules, the ordered decision stream, mod sync. |
| `BootSplashPlus` | addon | Start-up splash. |
| `_mcp_game_helper` | addon (development only) | Lets the editor tooling drive a running game. |

```mermaid
flowchart LR
  Boot[BootSplashPlus] --> Menu[Main menu]
  Menu -->|SceneRouter| QP[Quick Play]
  Menu -->|SceneRouter| Lobby[Lobby]
  Menu --> Load[Load menu]
  Menu --> Settings[Settings]
  QP -->|GameSetup| B[Hex battle]
  QP -->|GameSetup| F[Field battle]
  Lobby -->|Net rules| B
  Lobby -->|Net rules| F
  Load -->|SaveGame + BattleSave| B
  Load -->|SaveGame + BattleSave| F
  Settings --- SM[(SettingsManager)]
  Lobby --- Net[(Net)]
```

Screens are scenes in `ui/` (main_menu, quick_play, lobby, load_menu, settings, pause menu, unit card). Nodes the script uses are marked as unique names (`%Name`) in the scene, and the script connects signals to them in code. Reusable look comes from theme type variations, not per-node overrides.

## Battle flow

There are two battle scenes. The **hex battle** is `game/battle/battle.gd` (scene `battle.tscn`); the **field battle** (height-map table) is `game/field/field_battle.gd` (scene `field_battle.tscn`). Both are thin coordinators that own a set of components (plain `RefCounted` scripts loaded with `preload`, each holding a reference to the battle), and both share the turn, damage and phase code.

```mermaid
flowchart TB
  subgraph hex[Hex battle: game/battle]
    HB[battle.gd] --> HA[hex_activation]
    HB --> HC[hex_combat]
    HB --> HF[hex_fire]
    HB --> HH[hex_hud]
    HB --> HI[hex_input]
    HB --> HN[hex_net]
    HB --> HCam[hex_camera]
    HB --> HS[hex_save_state]
  end
  subgraph field[Field battle: game/field]
    FB[field_battle.gd] --> FA[field_activation]
    FB --> FC[field_combat]
    FB --> FI[field_input]
    FB --> FH[field_hud]
    FB --> FM[field_move_rules / field_overlay]
    FB --> FN[field_net_bridge]
    FB --> FCam[field_camera]
    FB --> FD[field_deployment / field_layout]
    FMap[FieldMap: ground, pieces, painted terrain] --> FPaint[field_paint]
    FB --> FMap
    FB --> FS[field_save_state]
  end
  HB --> Shared
  FB --> Shared
  subgraph Shared[Shared]
    BT[BattleTurns: initiative, tokens, victory]
    BD[BattleDamage]
    TP[TurnPhase]
    BC[BattleCombatBase: defence, Guard prompt, Strike]
    AM[ActionMenu]
    BS[BattleSaveCommon]
    NS[BattleNetStream]
    UI[BattleUI scene]
  end
  Shared --> Rules[game/rules: Combat, Dice, Fire, LineOfSight, MoveRules, Targeting, BattleEnv]
  Rules --> Data[(res://data)]
```

A turn: initiative decides the team order; each element on the active team takes one action (move, shoot, charge, guard and so on); the combat code rolls dice through the seeded `Dice` generator; `BattleTurns` checks for victory and advances. What the battle is waiting for (a path, a target, a shot, a facing) is a `TurnPhase.Phase` value, one per battle, instead of separate boolean flags. The question itself (the facing after a move, the target of a shot) is a `PendingChoice` (`game/battle/pending_choice.gd`): the activation calls `begin()` then `await choice.wait()`, and whoever answers (a click, the keyboard, the network stream) calls `resolve(value)`; an answer with no question open is dropped. Both battles hold a `_facing_choice` and a `_target_choice`, which replaced the per-battle done-signals and picked-target variables. `BattleUI` (`battle_ui.tscn`) is the HUD scene both battles use; the pause menu, unit card and unit card popup are scenes too.

What is the same rule on both tables lives once, in a shared piece; what differs legitimately (hexes against metres, line of sight, movement) stays in each battle's own component:

| Shared piece | Used by | What it holds |
|---|---|---|
| `BattleCombatBase` (`game/battle/battle_combat_base.gd`) | `HexCombat`, `FieldCombat` extend it | the battle handle, the damage component, how a defender spends a Guard or token (`spend_defence`), the Guard reaction prompt (`ask_reaction`) and the Strike / Break-off sequence (`do_close_combat`). The subclasses keep shooting, charge geometry, reaction line of sight and step-away. |
| `ActionMenu` (`game/battle/action_menu.gd`) | `HexHud`, `FieldActionMenu` | the 14-slot action list, with enabled state and tooltip text. |
| `BattleSaveCommon` (`game/save/battle_save_common.gd`) | `HexSaveState`, `FieldSaveState` | header, unit capture, lock linking and turn restore; each save-state class adds only its own geometry (hex shape and fire, field layout and positions). |
| `BattleNetStream` (`game/battle/battle_net_stream.gd`) | `HexNet`, `FieldNetBridge` extend it | waiting / dead state, sending, and gating each queued decision on the right `TurnPhase`. Decision formats stay separate: the hex table names hexes, the field table names ids and points. |

Ordinary combat and animations are coroutines (`await`), so one action reads top to bottom. The network pump runs once per frame and applies the next decision only when the battle has reached the state it is for.

## Rules and units

- `game/rules/` is the rules engine and has no scene dependencies: `rules.gd` (constants such as `METERS_PER_INCH`), `combat.gd`, `dice.gd`, `fire.gd`, `line_of_sight.gd`, `move_rules.gd`, `targeting.gd`, `battle_env.gd`.
- `game/units/` holds the `Unit` node (model, movement animation, sound), plus the databases that read the data files: `UnitDB`, `Factions`, `AssetDB`, `Movement`, `MunitionFX`, `SoundFX`, and the model code (`unit_model`, `procedural_model`).
- `game/hex/` is the hex map (`hex_grid`, `hex_map`, `hex_map_factory`, `terrain`, `biome`). `HexMapFactory` builds the one (GDScript) map implementation.
- `game/setup/` holds what the player chooses before a battle: `GameSetup` (a Resource: forces, factions, shape, biome, environment, map kind, field layout; read and written as `SceneRouter.setup`, with no static state), `MapKind`, the force editor and deployment.

## Data files

All game content is JSON in `res://data/`, merged with each active mod's files at load (see MODDING.md).

```mermaid
flowchart LR
  subgraph data[res://data]
    U[units/concord, generic, reavers .json]
    F[factions.json + factions/*.svg]
    A[assets.json]
    M[munitions.json]
    S[sounds.json]
    T[terrain.json + terrain_los.json]
    MV[movement_types.json]
    FP[field_pieces.json]
  end
  Mods[Mods: mod.json + data files] --> DBs
  U --> UnitDB
  F --> Factions
  A --> AssetDB
  M --> MunitionFX
  S --> SoundFX
  T --> Terrain
  MV --> Movement
  FP --> FieldPieces
  subgraph DBs[Databases, each with reset]
    UnitDB
    Factions
    AssetDB
    MunitionFX
    SoundFX
    Terrain
    Movement
    FieldPieces
  end
```

`Mods.set_active()` resets every database after the active mod list changes.

Each entry is checked against a schema when it loads: `game/data/data_schema.gd` (`DataSchema`) describes the fields of units, munitions, assets, factions and field pieces (type, range, allowed values) and reports misspelt or invalid fields as `Data:` warnings naming the entry. It only reports; the databases still normalize and fall back as before. `data_schema_test` fails if the game's own data or the example mods have a problem.

## Saving

`SaveGame` (`game/save/save_game.gd`) is the store: one JSON file per named save in `user://saves/`. Each battle captures its state into a typed `BattleSave` (`game/save/battle_save.gd`) through `HexSaveState` or `FieldSaveState`; `BattleSave.migrate()` upgrades old versions. The save's `kind` (`hex` or `field`) picks the scene to load. Saving is refused during a network game, after the battle ends, and while an action is half-way through.

## Input

`game/input/game_input.gd` registers every rebindable control as an InputMap action in code: camera `cam_*`, battle commands (`battle_confirm`, `battle_cancel`, `battle_next_unit`, `toggle_log`) and the action buttons `battle_<id>`. Scripts use `Input.is_action_*` and never read raw keys for these. Bindings are text specs (`key:87`, `mouse:4`, `pad:0`, `axis:1:-`); each control has two keyboard/mouse slots and one gamepad slot. The Controls tab of Settings (`ui/settings/controls_panel.gd`, one `ControlsRow` per control) rebinds them: click a slot, press the new input (Esc cancels, Delete clears); an input already used by another control is taken from it and the screen says so. Bindings are saved in the `[controls]` section of `settings.cfg` and are part of the settings snapshot, so Revert undoes them. Fixed on purpose: left click selects, right button turns the camera. Menus still use the built-in `ui_*` actions. Map picking and targeting need the mouse (no gamepad cursor yet).

## Battle messages

`BattleUI` has one message path: `log_message(text, kind)` writes a coloured line to the collapsible BATTLE LOG (toggle with L; the state persists between battles), `notify(text, kind, seconds)` also shows a toast (at most four at a time), and `warn(text)` shows a red line in the turn panel that clears at the next click or key. Kinds are `info`, `good`, `warn` and `danger`. Rejected clicks (no target in sight, out of range, bad path) call `warn` instead of failing silently.

In the field battle a path being drawn is coloured by what each stretch costs (`FieldOverlay.show_path`: cyan within the move, yellow rough going, orange difficult going, red beyond the allowance) with a Label3D of the length in inches on each leg (`FieldPath.segment_inches`, `grade_at`). The hint line names the live keys; right click or the rebindable `battle_undo_point` key (Z, pad X) takes the last point back.

## Networking

Every machine runs the same seeded simulation and feeds it the same ordered stream of decisions; nobody simulates for someone else.

```mermaid
sequenceDiagram
  participant P as Player
  participant B as Battle
  participant N as Net
  participant O as Other machines
  P->>B: click (action)
  B->>N: submit_input(decision)
  N->>O: ordered decision stream
  N-->>B: peek / pop next decision
  O-->>O: same seed, same decisions, same state
  B->>B: validate and apply
```

`HexWarMatch` (`game/net/hexwar_match.gd`) is the replicated match state (rules, seats, ready flags). Its `step()` must not read local data, because installed mods differ per machine. The host also serves mod files (`ModSync`, TCP). The stream and the rules stay plain Dictionaries because that is what is replicated and saved; the code reads them through typed views: `Decision` (`game/net/decision.gd`: team, kind, args, with `int_arg` / `str_arg` / `vec_arg` that fall back instead of crashing on a bad type, plus the kind names) for each item of the stream, taken by `BattleNetStream.take_next`, and `MatchRules` (`game/net/match_rules.gd`: shape, biome, env, budget, min / max elements, field layout, mods; `from_dict` / `to_dict`) for the lobby rules, used by `HexWarMatch` and the lobby. `HexNet.apply_do` ignores a malformed decision (they come from other machines). Decision formats for the field battle are in HEIGHTMAP.md.

## Mods

`Mods` (`game/mods/mods.gd`) mounts packs, reads `mod.json`, resolves dependencies and exposes the data files per kind (`Mods.KINDS`). `ModSync` (`game/mods/mod_sync.gd`) sends and validates mods in multiplayer. Mods are data only.

## Tests and tooling

The tests are [GdUnit4](https://github.com/MikeSchulze/gdUnit4) suites (addon in `res://addons/gdUnit4`) in `res://tests/`, one `*_test.gd` file per area, each `extends GdUnitTestSuite` with `test_*` functions, `before_test` / `after_test` for set-up and clean-up, `auto_free(node)` for nodes, `await await_idle_frame()` for frames and `assert_*(...)` for checks. There are 22 suites and 133 test cases: `net_types` (Decision and MatchRules), `map_kind`, `hex_activation`, `field_battle`, `field_net`, `field_reach`, `save`, `screens`, `ui_layout`, `input_actions`, `data_schema`, `ui_feedback` (log, toasts, warnings, settings snapshot), `controls` (rebinding, saving, the Controls panel), `field` (height field, pieces, paths, layouts), `field_paint` (brush strokes, painted terrain in the rules, the editor brush), `contrast` (theme contrast), `battle` (hex battle: charge, close combat, jump, reload, dig in, victory), `mod_sync` (mod zips, dependencies, versions, host-to-client transfer), `terrain_mod` (mod terrain tile), `terrain_render` (every biome builds the same map twice) and `facing` (turning across the +/-PI seam). The files are named `*_test.gd`, not `test_*.gd`, so the godot_ai plugin's own `test_run` tool does not pick them up. To add a test, add a function or a new `*_test.gd` file; nothing needs registering.

Running them: from the editor use the GdUnit4 panel, or run `res://tools/gdunit_run.tscn`, which starts the GdUnit4 command line tool in a child process (`godot --headless --path <project> -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests -c --ignoreHeadlessMode -rd res://reports`), writes the console output and a final `RESULT:` line to `tools/gdunit_result.txt`, and quits with 0 for pass. Put one suite path on the first line of `tools/gdunit_filter.txt` to run only that suite. The tool's exit codes are 0 pass, 100 test failures, 101 pass with orphan-node warnings (the runner counts that as a pass; a few field tests still report orphans) and 103/104 start-up errors. HTML and JUnit XML reports are written to `res://reports/report_N/` (kept out of the export). Scene tests that need real frames (`await`, `get_tree().create_timer`) work in headless mode; tests that rely on real input events do not, so the controls tests call the panel's handlers directly.

`res://tools/run_all_tests.tscn` runs three entries as child processes and writes `tools/run_all_result.txt`: the whole GdUnit4 run, `pck_check` (a real export of each preset) and `export_refs`. The two export checks look at the exported game, so they stay plain scenes outside GdUnit4. A test with conditional steps (`battle`, dice dependent; `field_battle`, `field_net`) counts its checks and fails below a minimum, because a script error inside a coroutine could otherwise end quietly. `uid_test` is a one-off addon check and stays outside the runner. There is no CI config in the project; a CI job only needs `godot --headless --path <project> res://tools/run_all_tests.tscn` and its exit code.

Other tools: `grep_audit` (regex search of the game's text files; reads `tools/grep_query.txt`), `apply_export_filter` (rewrites both presets' exclude filters), `text_patch` (exact-text edits of non-script files such as these docs; reads `tools/text_patch.txt`) and `code_replace` (regex replace across the .gd files; reads `tools/code_replace.txt`).

## Export

Both presets export all resources with an exclude filter (`tools/apply_export_filter.gd` builds it): unused model packs, textures, tools, tests (`tests/*`, `reports/*`) and the editor-only addons (godot_ai, orca, godot_git, GD-Sync, better-terrain, dialogue_manager, gdUnit4) are left out. `pck_check` exports each preset and fails if a model the data names is missing, an unexpected model is present, an excluded path (tools, tests, reports, an editor-only addon) leaked in, or the pack exceeds 120 MB. The pack is about 63 MB (the exe is about 180 MB with the export template and GodotSteam). The open editor keeps its own copy of the export presets and can overwrite `export_presets.cfg` and lose the filters (exports then reach 400-700 MB): after running `apply_export_filter`, use Project > Reload Current Project before exporting, and do not open the Export dialog first. Fallback: paste `tools/export_exclude_filter.txt` into the preset's Resources > Filters to exclude field.

## Conventions

- New scripts are loaded with `const X = preload(...)` and have no `class_name`, so they don't depend on the global class table. Exceptions: scripts used as scene roots or types elsewhere, including the two battle coordinators (`HexBattle`, `FieldBattle`). Components still hold the battle as `Node3D` to avoid a dependency cycle. Battle components `extend RefCounted`, keep `var b: Node3D` and take the battle in `_init(battle)`.
- Put a `const` before the code that uses it.
- `_process` is for things that really change every frame (unit animation and engine audio follow the speed the unit travels at, the field camera, the network pump, which depends on battle state). Work that only happens now and then switches processing off when idle (`HexMap` rewrites its highlights on the frame after a mark changes; `ModSync` polls its sockets only while serving or downloading) or uses a one-shot timer (the lobby shows the replicated rules again a moment after the leader's last edit). Input is read through InputMap actions (`GameInput`), never raw keys.
- Typed variables and return types on new code; named constants instead of magic numbers (see `Unit`).
- The window stretches (`canvas_items`, aspect `expand`, base 1152x648); screens lay out with containers and anchors.
