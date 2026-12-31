# HexWar modding guide

HexWar is data-driven, so most mods need no code: you add JSON files (units, factions, munitions, sounds, 3D assets, terrain tiles) and the models, images and audio they use, and pack them into a single `.pck` or `.zip` file. Mods are **data only**: HexWar never runs a script from a mod, and mod 3D models must be glTF/FBX (not `.tscn`).

## Installing a mod (players)

1. Start the game once. It creates the mods folder:
   - Windows: `%APPDATA%\Godot\app_userdata\HexWar\mods`
   - Linux: `~/.local/share/godot/app_userdata/HexWar/mods`
   - macOS: `~/Library/Application Support/Godot/app_userdata/HexWar/mods`
   - A `mods` folder next to the game's executable is also read.
2. Drop the mod's `.pck` / `.zip` file in it (and any mods it depends on) and restart the game.
3. To turn a mod off without deleting it, list its id (one per line) in `mods/disabled.txt`. Lines starting with `#` are comments.

In multiplayer only the **host** needs the mods (see "Multiplayer: mods per game" below).

Problems (bad JSON, missing files, id clashes, missing dependencies) are printed as `Mods:` warnings in the game log.

## Mod layout

Every mod owns one namespace folder named after its id. This is what keeps mods from overwriting each other's files:

```
res://mods/<mod_id>/
    mod.json            required manifest
    units.json          your data files (any names)
    munitions.json
    terrain.json
    models/scout.glb    your assets
    sounds/zap.ogg
```

`<mod_id>` uses only lower-case letters, digits and `_`, and must equal the `"id"` in `mod.json`.

## mod.json

```json
{
  "id": "example_mod",
  "name": "Example Mod",
  "version": "1.0.0",
  "author": "You",
  "description": "What it does.",
  "min_game_version": "0.0.0",
  "priority": 0,
  "overrides": false,
  "dependencies": {"example_core": ">=1.0.0"},
  "load_after": ["some_optional_mod"],
  "factions":  ["factions.json"],
  "units":     ["units.json"],
  "faction_units": {"concord": "concord_units.json"},
  "assets":    ["assets.json"],
  "munitions": ["munitions.json"],
  "sounds":    ["sounds.json"],
  "terrain":   ["terrain.json"],
  "field_pieces": ["field_pieces.json"]
}
```

| Key | Meaning |
|---|---|
| `id` | Required. Unique, matches the folder name. |
| `name`, `version`, `author`, `description` | Shown in logs and the lobby. `version` is dotted numbers; change it whenever the mod changes. |
| `min_game_version` | Skipped (with a warning) if the game's `application/config/version` is older. |
| `priority` | Load order among mods that don't depend on each other, lowest first; ties broken by id. Later mods may override earlier ones. |
| `overrides` | `false` (default): an id that already exists is kept and a warning logged. `true`: this mod's entry replaces it. |
| `dependencies` | Mods this one needs, with optional version constraints (see below). They are loaded first, and brought into every game that uses this mod. |
| `load_after` | Mods that are *not* required, but if they are in the game this mod loads after them (to override or extend them). |
| `factions`, `units`, `assets`, `munitions`, `sounds`, `terrain`, `field_pieces` | A file name or list of file names (relative to the mod folder), in the same format as the game's own `res://data/*.json`. |
| `faction_units` | `{faction key: file(s)}`: adds units to an existing faction (a `units` file format, see below). |

Paths in data files are relative to your mod folder (or a full `res://` path). `..` is refused.

## Dependencies

A mod that uses another mod's units, assets, munitions, sounds or terrain tiles (or adds units to a faction that mod defines) lists it under `dependencies`, either as an object `{"id": "constraint"}` or as a list of strings `["id", "other>=1.2"]`. A constraint is `>=1.2`, `>1`, `<=2`, `<2`, `=1.0.0`, a bare version (meaning "that or newer"), or empty / `*` for any version.

- **Automatic inclusion.** Turning on a mod turns on everything it depends on, transitively. In the multiplayer lobby, ticking a mod ticks its dependencies and locks them while something needs them.
- **Load order.** Dependencies always load before the mods that need them, whatever their `priority`. Mods that don't depend on each other load by `priority`, then id. `load_after` adds an order-only link.
- **Unmet dependencies.** If a dependency isn't installed, is the wrong version, or the dependencies form a cycle, the mods affected are left out (a `Mods:` warning says why; the lobby greys them out), the rest still load.
- **Multiplayer.** The host's mod list includes the dependencies, so players download those too.

## Data formats

See the `_comment` entries in the game's `res://data/` files for every field. Summary:

- **units** `{"units": {id: {name, model, c, m, f, a, d, abilities, height, squad_size, barrel, asset, munition, move_sound}}, "squads": {name: [ids]}}`. A `units` file may also set a top-level `"faction": "<key>"` to make all its units that faction's; without it the units are generic (any faction may field them).
- **factions** `{"factions": {key: {name, description, symbol (res:// svg/png), colors: {primary, secondary}}}}`. Add its units with `faction_units`.
- **assets** `{"assets": {id: {scene, destroyed, scale, animations{state: clip}, loop, turret, rotors, track_u_per_m, move_ref_mps}}}`. `scene` is required and must be a `.gltf/.glb/.fbx` in your folder. Reference an asset from a unit with `"asset": "<id>"`.
- **munitions** `{"munitions": {id: {kind: bolt|tracer|model, file, length_m, speed, arc, trail, color, impact, salvo, ...}}}`. For `kind: "model"`, `file` is your model path.
- **sounds** `{"sounds": {id: {file or synth, volume_db, bus, loop,...}}, "movement": {movement type: sound id}, "munitions": {munition id: {fire, impact}}}`. `file` is a `.wav/.ogg/.mp3` in your folder; without one the `synth` recipe is used.
- **terrain** see "Terrain tiles" below.
- **field_pieces** `{"pieces": {id: {...}}}`: the props and structures scattered on the height-map battlefield (see HEIGHTMAP.md). The example mod adds a Crystal Spire.

Units, munitions and sounds can reference each other across mods and the base game by id; if a mod does so with another mod's ids, declare the dependency.

## Terrain tiles

The hex and the terrain on it are separate. Every hex is the same prism, coloured by its terrain type and shaded by elevation. The things standing on it (trees, rocks, crystals, model props) are **decor** listed per terrain type in `res://data/terrain.json`. A mod adds a whole new terrain tile (its rules, its look, and where the map generator puts it) with a `terrain` data file:

```json
{
  "tiles": {
    "example_crystal_field": {
      "name": "Crystal Field",
      "like": "rubble",
      "color": [0.45, 0.35, 0.6],
      "grade": 2,
      "cover": 1,
      "movement": {"hover": 1},
      "decor": [
        {"shape": "cone", "count": 4, "spread": [0.5, 0.45], "radius": 0.1, "height": [0.3, 0.7], "color": [0.7, 0.5, 0.95]},
        {"model": "models/crystal.glb", "count": 1, "scale": 1.0, "yaw": "random"}
      ],
      "placement": [
        {"biomes": ["badlands", "desert"], "on": ["rubble", "badlands"], "chance": 120}
      ]
    }
  },
  "visuals": {
    "forest": {"decor": [ ...replaces the decor of an existing terrain type... ]}
  }
}
```

**Tile fields** (all optional except the key, which is the tile id: lower-case letters, digits, `_`, and not a built-in id):

| Field | Meaning |
|---|---|
| `name` | Display name. |
| `like` | The existing terrain (built-in or an earlier mod tile) whose rules this tile copies: default `plains`. Everything below overrides the copy. |
| `color` | `[r, g, b]` (0-1) or an HTML colour: the colour of the hex prism. |
| `grade` | Default mobility grade: 0 impassable, 1 plain, 2 rough, 3 difficult. |
| `movement` | `{movement type id: grade}` overrides per movement type (ids as in `res://data/movement_types.json`, such as `hover`). Without an entry the tile uses the grade its `like` terrain has for that movement type. |
| `defense`, `cover`, `armor`, `foliage_m`, `flammable`, `hazard`, `los` | The rules fields of the built-in terrain (see `game/hex/terrain.gd`): defense modifier, partial cover, destructibility, foliage depth in metres, burns, hazard (`dangerous` / `hazardous` / `treacherous`), line-of-sight class (`open` / `foliage` / `structure`). |
| `fuel` | Turns a flammable tile burns. |
| `destroyed` | The terrain id it turns into when destroyed. |
| `decor` | The props standing on the hex (below). |
| `placement` | Where the map generator puts the tile (below). |

**Decor.** Each entry draws `count` props. Lengths are fractions of the hex size (a hex is 7.5 m across). `spread: [x, z]` scatters the props at random within that fraction of the hex; `lift` raises them. A **cone** has `radius`, `height` (one number, or `[min, max]`) and `color`. A **model** names a glTF/FBX in your mod folder with `scale` and `yaw` (degrees, or `"random"`). Decor is drawn with MultiMeshes per chunk of map, so a map with thousands of decorated hexes costs a handful of draw calls, and decor is hidden beyond 400 m. Keep models light: every mesh in a model is drawn once per prop.

**Placement.** The generator first picks the base game's terrain for a hex, then walks every active mod's placement rules in load order; the first that matches takes the hex. A rule matches when the hex's biome is in `biomes` (empty = any), its elevation is within `levels: [lo, hi]`, the base terrain is in `on` (empty = any dry land), the `moisture`, `detail` and `coast` noise values are inside their `[min, max]` ranges, and a deterministic per-hex roll is under `chance` (out of 1024). Water, spawn areas and the connection between the teams are never blocked: an impassable tile is replaced by open ground where it would cut the start areas apart. The roll is a pure hash of the hex and the map seed, so every machine with the same mods makes the same map.

**`visuals`** replaces the decor of an existing terrain type (a retexture of forests, say) without changing its rules. As with other data, a visual that already exists is only replaced when the mod sets `"overrides": true`.

**Limitations.** Mod tiles get type ids after the 18 built-ins, in mod load order, which is the host's mod list, so everyone in a game agrees. Tiles are placed only at map generation; terrain that changes in play (burning, destruction) follows the `destroyed` field and the built-in rules.

## Load order and conflicts

Base game data loads first, then the active mods in dependency order (see above). New ids are always added. An existing id is only replaced when the mod sets `"overrides": true`. Keys starting with `_` are comments and ignored.

## Data validation

Every unit, munition, asset, faction and field piece, every sound (with its synth recipe and each layer of it, and the munition sound table), every terrain tile (with each decoration and placement rule), every movement type (with its terrain grades) and every `mod.json` is checked against a schema when it loads (`game/data/data_schema.gd`, `DataSchema`), the game's own data and mods alike. A mistake is logged as a `Data:` warning that names the entry and the field, for example `Data: unit 'scout_bike': unknown field 'squadsize' (did you mean 'squad_size'?)`, or `field 'm' must be a number`, `field 'c' must be at least 1`, `field 'model' must be one of mech, tank, ...`, or `asset 'x': needs a "scene" or a "pack" and "file"`. Checking never changes what loads: the game still falls back to its defaults as before, so a warning means "fix this", not "the mod is refused". Keys starting with `_` are comments and are not checked. The schemas list every field the game reads, so run the game once with your mod enabled and read the log. `res://data/terrain_los.json` is documentation only (the game reads the line-of-sight class from `terrain.gd`) and is not checked.

## Building a mod (developers)

The standard Godot way: a mod is a resource pack made with the Godot editor.

1. Make a Godot project (or use a copy of HexWar) containing only `res://mods/<mod_id>/`.
2. Project > Export > add a preset (any platform). In *Resources* choose **Export selected resources (and dependencies)** and tick your mod folder; under *Filters to export non-resource files* add `*.json, *.md`.
3. Click **Export PCK/ZIP** and save `<mod_id>.zip` (use a `.zip` if you want the host to be able to send it to other players; a `.pck` works locally). Exporting (rather than zipping the folder by hand) is required so that imported models, textures and audio include their `.import` data.
4. Put it in the mods folder.

Packs are mounted with `ProjectSettings.load_resource_pack(path, false)`, so a pack can add files but cannot replace the game's own files.

**Developing inside the HexWar project:** simply create `res://mods/<mod_id>/` with a `mod.json`; loose folders are loaded exactly like packs. When you ship the game, exclude `res://mods/*` (or keep only the samples) in the export filters.

### The mod export check

Because nothing in a scene points at the files a mod's JSON names, an export preset can easily leave one out (a model, a sound, a data file), and the mod then loads with missing models or silence. `res://mods/tools/mod_export_check.gd` is an export plugin that checks for this every time you export a pack. It is one self-contained file: it needs nothing from the game.

- **In the HexWar project** it is registered by the *HexWar Export Check* plugin (Project > Project Settings > Plugins > enable).
- **In your own mod project** copy `mod_export_check.gd` into the project and register it from an editor plugin: `add_export_plugin(preload("mod_export_check.gd").new())` in `_enter_tree()` (and `remove_export_plugin` in `_exit_tree()`).

For every mod in `res://mods/<id>/` that the preset exports, it follows `mod.json` to the data files it lists, then those files to the models, destroyed models, munition models, terrain decor models, sounds and faction symbols they name, and the textures the models use. Then it:

- **adds** anything the preset would leave out to the pack (imported models with their `.import` data) and lists it in the export log with the filter to put in the preset (such as `res://mods/<id>/*`);
- **reports an error** for a reference to a file that does not exist or lies outside the mod folder, a `mod.json` id that doesn't match the folder, an exclude filter that removes a needed file, a file that could not be added, and any file type the game will not load from a mod (scripts, scenes, libraries);
- **skips** a mod the preset doesn't export.

Set the project setting `hexwar/export/auto_include_mod_assets` to `false` to only report and not add files.

## Multiplayer: mods per game

Mods are chosen **per game**. In the lobby the host ticks the installed mods the game should use (dependencies are added automatically); that list (id, version and SHA-256 of each mod, in load order) travels with the match rules. Every other player:

1. compares the list with what they have installed;
2. downloads anything missing or different straight from the host (TCP port **24679**, next to the UDP game port, so forward both on a direct connection), checks the SHA-256, and validates it;
3. activates exactly the host's mods and none of their own, so every machine plays with identical data, loaded in dependency order;
4. can only press Ready once all of the mods are in place. The host cannot start before then.

When the player leaves the lobby, their own mods are active again. Downloaded mods are kept in `user://mods_cache` (delete the folder to clear it) and are only used while a host's game asks for them. A downloaded copy of a mod you already have installed with different contents takes precedence until you restart the game.

**What can be sent:** only mods installed from a **`.zip`** pack. Loose folders and `.pck` packs work for you locally but can't be sent; the lobby marks them, and other players have to install them by hand. Downloads only work on a direct connection; Steam relay connections can't carry them yet, so with Steam everyone installs the mods first.

**Safety:** a mod received from another player is data only. Before anything is mounted the zip is checked: every file must be inside `mods/<id>/` (or the editor's `.godot/imported` cache), have an allowed type (json, models, images, audio and imported resources; never scripts, scenes or libraries), stay within the size limits in `Mods`, and imported binary resources may not reference scripts. A zip that fails is refused and the lobby says why.

Because the game rules run identically on every machine, a mod that changes how units behave must be in the host's list. Anything not in the list is inactive for that game.

## The example mods

`res://mods/example_core/` is a small library mod (version 1.2.0) that provides the green tracer munition. `res://mods/example_mod/` adds Scout Bike and Heavy Bike units to Concord and the Crystal Field terrain tile (placed in badlands and deserts), and depends on `example_core >= 1.0.0`. Copy a folder, rename it and change `id` to begin your own mod. `res://mods/tools/` holds developer tools, not a mod (it has no `mod.json`, so the game ignores it).

## For engine developers

`game/mods/mods.gd` (`Mods`) mounts packs and discovers manifests; `Mods.resolve()` adds dependencies, drops mods with unmet ones and orders the rest; `Mods.set_active()` picks the mods a game uses and resets the databases (each has a `reset()`). `game/mods/mod_sync.gd` (`ModSync`) is the host's file server and the client's downloader; `autoload/net.gd` compares the host's list in the rules with the local mods and drives it. `HexWarMatch.step()` must not read local data (installed mods differ per machine), so it only checks the shape of ids. To make a new data kind moddable, add its key to `Mods.KINDS` and merge it in that database's loader and give it a `reset()`. Add its fields to a table in `DataSchema` and call `DataSchema.check(kind, id, entry)` from the loader; when you add a field to an existing kind, add it to that kind's table too (`tools/data_schema_test.tscn` fails if the game's own data has a field the schema doesn't know). `tools/mod_sync_test.tscn` is a loopback test of the transfer and the dependency resolver. `addons/hexwar_export_check/` checks the game's own export, and `mods/tools/mod_export_check.gd` does the same for mods: keep both in step with the path rules in `Mods` (`ZIP_ALLOWED_EXTENSIONS`, `KINDS`), `AssetDB`, `MunitionFX`, `SoundFX` and the terrain decor in `Terrain`.

**Terrain.** `game/hex/terrain.gd` (`Terrain`) holds the built-in rows plus a registry loaded lazily from `res://data/terrain.json` and every active mod's `terrain` files (`Terrain.reset()` is called by `Mods.set_active`). Code that indexes by terrain type must size by `Terrain.count()` (not `Terrain.Type.size()`): see `Movement`. `HexMap._collect_decoration` draws `Terrain.visual(type)` into per-chunk MultiMeshes, and `Terrain.placed()` is the generator hook. There is a single map implementation (GDScript, built by `HexMapFactory`); the former C# map and its parity test were retired. `FieldPieces` (`game/field/field_pieces.gd`) is the matching registry for the height-map battlefield and is reset by `Mods.set_active` too.

See ARCHITECTURE.md for how the autoloads, battle scenes and data files fit together.
