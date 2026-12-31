Steelfront - Special Buildings
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Eight low poly super-weapon and special buildings - a missile silo, two bomb commands, two air attack controls, a spy centre, a drone flight centre and a saboteur base - each with construction, complete, damaged and ruin states, for strategy, base-building and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (8)
Special buildings (8):
- SM_Bld_Rocket_Control_A_01 - Strategic missile site: turf-covered bunker with a sliding silo hatch, a rising launch tube and missile, and a tracking dish, 20 x 20 m
- SM_Bld_Bomb_Control_01_A_01 - Bomb store, western style: arched concrete vault with sliding blast doors, a bomb trolley on rails and a loading gantry crane, 20 x 16 m
- SM_Bld_Bomb_Control_02_A_01 - Strike command, eastern style: stepped three-tier concrete tower with sliding window shutters and a turning yagi mast, 16 x 16 m
- SM_Bld_Air_Attack_Control_01_A_01 - Air attack control, western style: raised glazed hexagonal cab on four concrete legs with two tracking dishes and a radar bar, 20 x 16 m
- SM_Bld_Air_Attack_Control_02_A_01 - Air attack control, eastern style: earth-bermed operations room with a big tilting flat-panel radar on a turntable and an observation post, 16 x 16 m
- SM_Bld_Spy_Center_A_01 - Intelligence centre: three-storey block with three radomes and a row of whips on the roof, a ground dish and a lifting barrier arm, 20 x 20 m
- SM_Bld_Spy_Flight_Center_A_01 - Recon drone flight centre: curved-roof hangar with a sliding door, an inclined catapult ramp with a removable drone, a tracking dish and a wind sock, 24 x 16 m
- SM_Bld_Saboteur_Base_A_01 - Covert saboteur compound: camouflage nets over dugouts, sandbag and gabion walls, a tent, a radio whip and a trapdoor into a tunnel, 16 x 16 m

STATES (file name suffix)
- (no suffix) = complete LOD0; _LOD1, _LOD2 = lower detail
- _Con1, _Con2 = two construction stages, each with _LOD1 (static meshes)
- _Damaged = damaged, with _LOD1 and _LOD2; it keeps the moving parts and sockets (some parts are jammed or drooped)
- _Destroyed = ruin, one burnt mesh with no team colour and no moving parts; in glTF these are in glTF/Destroyed
Every building has every state. State changes are mesh swaps: construction 1 -> construction 2 -> complete -> damaged -> ruin.

WHAT EACH ASSET COMES WITH
- UCX_ convex collision meshes inside the LOD0 FBX files
- Socket_* empties for gameplay points: Socket_Spawn and Socket_Rally in front of every building, Socket_Flag, Socket_Light_* lamp points and Socket_Smoke_Dmg_* damage smoke, plus missile launch, drone launch, payload / hook / set-down, tunnel, dish-feed, radar and whip-tip points (sockets on moving parts follow them)
- Moving parts (silo hatch, launch tube and missile, blast doors, bomb trolley, gantry crane, hoist and hook, window shutters, catapult shuttle and drone, trapdoor, barrier arm, hangar and personnel doors, dishes, radars, the yagi mast, antennas, flags and the wind sock) are separate objects pivoted at their hinge or axis; the part list with parents and axes is in Animations/<asset>_Anim_rig.json
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges, loop flags and event frames are in Animations/<asset>_Anim_clips.json (6 animated assets, 14 clips)
  Clips per asset: Rocket_Control_A_01 2, Bomb_Control_01_A_01 4, Bomb_Control_02_A_01 2, Air_Attack_Control_01_A_01 0, Air_Attack_Control_02_A_01 0, Spy_Center_A_01 2, Spy_Flight_Center_A_01 2, Saboteur_Base_A_01 2
  The two air attack control buildings have no clips: their dishes, radar bar and panel radar turn under game code (their Animations files hold the rest pose and the part list). On every building the dishes, radars, the yagi mast, antennas, flags, the wind sock, the radio whip and the single doors are separate pivoted parts for game code to drive. Clips are made for the complete state only.
  The animated glTF files all use T_Base_Emissive.png, T_Base_Woodland.png.

glTF COLOUR SETS (one folder per set; every set uses the same UV layout)
- glTF/Woodland - complete, construction and damaged states: all assets
- glTF/Desert - complete, construction and damaged states: all assets
- glTF/Winter - complete, construction and damaged states: all assets
- glTF/Destroyed - burnt texture: the destroyed versions of all assets

TEXTURES (one shared atlas layout for every asset in the pack)
- Textures/T_Base_Burnt.png (2048x2048) - burnt, for the ruins
- Textures/T_Base_Desert.png (2048x2048) - Desert colour set, complete and construction states
- Textures/T_Base_Desert_Damaged.png (2048x2048) - Desert colour set, damaged state
- Textures/T_Base_Emissive.png (2048x2048) - emission map for lamps and lights
- Textures/T_Base_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_Base_Winter.png (2048x2048) - Winter colour set, complete and construction states
- Textures/T_Base_Winter_Damaged.png (2048x2048) - Winter colour set, damaged state
- Textures/T_Base_Woodland.png (2048x2048) - Woodland colour set, complete and construction states
- Textures/T_Base_Woodland_Damaged.png (2048x2048) - Woodland colour set, damaged state
The glTF folders carry their own copy of the textures they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, entrance side faces +Z, root at the origin with no rotation or scale
- Origin at the centre of the footprint, at ground level; footprints are multiples of 4 m (16 x 16 to 24 x 16 m)
- Units do not enter these buildings: interiors are only as deep as the open doors show
- At LOD2 most small moving parts are merged into the building and do not animate; their sockets fall back to the root
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_Bld_<Name>_A_01.fbx = building LOD0; suffixes as listed under STATES
- UCX_<asset>_<NN> = collision mesh
- <asset>_<Part> = separate moving part, e.g. _Silo_Hatch, _Door_Blast_L, _Trolley, _Catapult_Shuttle, _Trapdoor, _Flag
- <asset>_Anim.fbx / .gltf = animated version; T_Base_<Set>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_SpecialBuildings_v1.0/)
- Steelfront_SpecialBuildings_v1.0_FBX_Textures_A.zip - FBX models in the complete and construction states (complete LOD0 with UCX collision) and the clean, emissive and team-mask textures; assets: Rocket_Control_A_01, Bomb_Control_01_A_01, Bomb_Control_02_A_01, Air_Attack_Control_01_A_01, Air_Attack_Control_02_A_01, Spy_Center_A_01, Spy_Flight_Center_A_01, Saboteur_Base_A_01; textures: T_Base_Desert.png, T_Base_Emissive.png, T_Base_TeamMask.png, T_Base_Winter.png
- Steelfront_SpecialBuildings_v1.0_FBX_Textures_B.zip - FBX models in the complete and construction states (complete LOD0 with UCX collision) and the clean, emissive and team-mask textures; textures: T_Base_Woodland.png
- Steelfront_SpecialBuildings_v1.0_FBX_Damaged_Ruins_A.zip - FBX models in the damaged and ruin states and the damaged and burnt textures; assets: Rocket_Control_A_01, Bomb_Control_01_A_01, Bomb_Control_02_A_01, Air_Attack_Control_01_A_01, Air_Attack_Control_02_A_01, Spy_Center_A_01, Spy_Flight_Center_A_01, Saboteur_Base_A_01; textures: T_Base_Burnt.png, T_Base_Desert_Damaged.png
- Steelfront_SpecialBuildings_v1.0_FBX_Damaged_Ruins_B.zip - FBX models in the damaged and ruin states and the damaged and burnt textures; textures: T_Base_Winter_Damaged.png, T_Base_Woodland_Damaged.png
- Steelfront_SpecialBuildings_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland colour set (complete, construction and damaged states); all assets
- Steelfront_SpecialBuildings_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert colour set (complete, construction and damaged states); all assets
- Steelfront_SpecialBuildings_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter colour set (complete, construction and damaged states); all assets
- Steelfront_SpecialBuildings_v1.0_glTF_Ruins.zip - glTF 2.0 destroyed models with the burnt texture (one set for every colour)
- Steelfront_SpecialBuildings_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json

Licence: see LICENSE.txt. Credit is appreciated but not required.
