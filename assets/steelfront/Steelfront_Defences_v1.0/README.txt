Steelfront - Defences
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Six low poly defence emplacements and an 11-piece wall kit, each with construction, complete, damaged and destroyed states, for strategy, tower-defence, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (17)
Emplacements (6):
- SM_Def_MG_Nest_A_01 - Machine-gun nest with sandbag walls, a roof and a turning gun, 4 x 4 m
- SM_Def_AT_Gun_A_01 - Anti-tank gun in a low concrete casemate buried in an earth mound, 8 x 8 m
- SM_Def_AA_Turret_A_01 - Twin anti-aircraft gun with shields in a gabion ring, 8 x 8 m
- SM_Def_AA_Tower_A_01 - Concrete anti-aircraft tower, 13 m tall, with a four-barrel gun and a turning radar, 8 x 8 m
- SM_Def_Long_Range_Gun_A_01 - Long-range heavy gun on a round concrete emplacement with an open armoured shield, 12 x 12 m
- SM_Def_Missile_Defence_A_01 - Surface-to-air missile battery: four launch canisters, a radar panel and outrigger jacks, 12 x 12 m
Wall, gate and obstacle kit (11):
- SM_Def_Wall_Sandbag_Straight_4m_01 - Sandbag wall, straight 4 m
- SM_Def_Wall_Sandbag_Corner_01 - Sandbag wall corner
- SM_Def_Wall_Sandbag_End_01 - Sandbag wall end
- SM_Def_Wall_Sandbag_Gap_01 - Sandbag wall with a firing slit
- SM_Def_Wall_Gabion_Straight_4m_01 - Gabion wall, straight 4 m
- SM_Def_Wall_Gabion_Corner_01 - Gabion wall corner
- SM_Def_Wall_Concrete_Barrier_Straight_01 - Concrete T-wall barrier, straight, 3 m high
- SM_Def_Wall_Concrete_Barrier_Corner_01 - Concrete T-wall barrier corner
- SM_Def_Wall_Wire_Coil_4m_01 - Concertina wire coil, 4 m
- SM_Def_Wall_Tank_Trap_01 - Pair of steel anti-tank hedgehogs
- SM_Def_Wall_Gate_Bar_01 - Barrier gate with a lifting arm between sandbag piers

STATES (file name suffix)
- (no suffix) = complete LOD0; _LOD1, _LOD2 = lower detail
- _Construction = construction stage, with _LOD1 and _LOD2 (static meshes)
- _Damaged = damaged, with _LOD1 and _LOD2; it keeps every moving part and socket, so a damaged gun still aims
- _Destroyed = destroyed, one merged mesh with the burnt texture, with _LOD2; in glTF these are in glTF/Destroyed
Every asset has every state. State changes are mesh swaps: construction -> complete -> damaged -> destroyed.

WHAT EACH ASSET COMES WITH
- UCX_ convex collision meshes inside the LOD0 FBX files
- Socket_* empties: muzzle, shell eject, missile, smoke, flag and light points on the emplacements (the muzzle and eject sockets follow the moving guns); Socket_Snap_W / _E / _N joint points on the kit pieces (the tank trap has none); Socket_Arm_Tip on the gate arm
- Moving parts (turrets, guns, recoiling barrels, the missile launcher, missiles, canister covers and outrigger jacks, radars, the gate arm) and removable ammo and supply props are separate objects pivoted at their hinge or axis; the part list with parents and axes is in Animations/<asset>_Anim_rig.json (only MG_Nest_A_01, AT_Gun_A_01, AA_Turret_A_01, AA_Tower_A_01, Long_Range_Gun_A_01, Missile_Defence_A_01, Wall_Gate_Bar_01)
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges, loop flags and event frames are in Animations/<asset>_Anim_clips.json (7 animated assets, 30 clips)
  Clips per asset: MG_Nest_A_01 4, AT_Gun_A_01 4, AA_Turret_A_01 4, AA_Tower_A_01 5, Long_Range_Gun_A_01 4, Missile_Defence_A_01 7, Wall_Gate_Bar_01 2
  The animated glTF files all use T_Def_Woodland.png.

glTF COLOUR SETS (one folder per set; every set uses the same UV layout)
- glTF/Woodland - complete, construction and damaged states: all assets
- glTF/Desert - complete, construction and damaged states: all assets
- glTF/Winter - complete, construction and damaged states: all assets
- glTF/Destroyed - burnt texture: the destroyed versions of all assets

TEXTURES (one shared atlas layout for every asset in the pack)
- Textures/T_Def_Burnt.png (2048x2048) - burnt, for the destroyed state
- Textures/T_Def_Desert.png (2048x2048) - Desert colour set, complete and construction states
- Textures/T_Def_Desert_Damaged.png (2048x2048) - Desert colour set, damaged state
- Textures/T_Def_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_Def_Winter.png (2048x2048) - Winter colour set, complete and construction states
- Textures/T_Def_Winter_Damaged.png (2048x2048) - Winter colour set, damaged state
- Textures/T_Def_Woodland.png (2048x2048) - Woodland colour set, complete and construction states
- Textures/T_Def_Woodland_Damaged.png (2048x2048) - Woodland colour set, damaged state
The glTF folders carry their own copy of the textures they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, front (weapon at rest) faces +Z, root at the origin with no rotation or scale
- Emplacements: origin at the pad centre on the ground; footprints are multiples of 4 m
- Wall kit: every piece is one 4 x 4 m cell with its origin at the cell centre on the ground. The wall runs on the cell centre line and joins its neighbour at the middle of a cell edge (Socket_Snap_*); turn pieces in 90-degree steps. Pieces of one family (sandbag, gabion, T-wall, wire) join with matching sections; families do not join each other; the gate's piers are sandbag sections, so it goes in a sandbag line; a ruined piece still meets intact neighbours
- Rest rotations: the AA gun (-35), missile launcher (-35), long-range gun (-12) and AA tower gun (-30 degrees) are exported already raised; their ranges in the rig file are absolute
- Collision: UCX hulls are static; the gate arm's hull is in the down position, so move or disable it with the arm
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_Def_<Name>_A_01.fbx = emplacement LOD0; SM_Def_Wall_<Piece>_01.fbx = kit piece LOD0; suffixes as listed under STATES
- UCX_<asset>_<NN> = collision mesh
- <asset>_<Part> = separate moving or removable part, e.g. _Turret, _Gun, _Barrel_Tube, _Ammo_Box_L, _Arm
- <asset>_Anim.fbx / .gltf = animated version; T_Def_<Set>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_Defences_v1.0/)
- Steelfront_Defences_v1.0_FBX_Textures_A.zip - FBX models in the complete and construction states (complete LOD0 with UCX collision) and the clean and team-mask textures; assets: MG_Nest_A_01, AT_Gun_A_01, AA_Turret_A_01, AA_Tower_A_01, Long_Range_Gun_A_01, Missile_Defence_A_01, Wall_Sandbag_Straight_4m_01, Wall_Sandbag_Corner_01, Wall_Sandbag_End_01, Wall_Sandbag_Gap_01, Wall_Gabion_Straight_4m_01, Wall_Gabion_Corner_01, Wall_Concrete_Barrier_Straight_01, Wall_Concrete_Barrier_Corner_01, Wall_Wire_Coil_4m_01, Wall_Tank_Trap_01, Wall_Gate_Bar_01; textures: T_Def_Desert.png, T_Def_TeamMask.png, T_Def_Winter.png
- Steelfront_Defences_v1.0_FBX_Textures_B.zip - FBX models in the complete and construction states (complete LOD0 with UCX collision) and the clean and team-mask textures; textures: T_Def_Woodland.png
- Steelfront_Defences_v1.0_FBX_Damaged_Ruins_A.zip - FBX models in the damaged and destroyed states and the damaged and burnt textures; assets: MG_Nest_A_01, AT_Gun_A_01, AA_Turret_A_01, AA_Tower_A_01, Long_Range_Gun_A_01, Missile_Defence_A_01, Wall_Sandbag_Straight_4m_01, Wall_Sandbag_Corner_01, Wall_Sandbag_End_01, Wall_Sandbag_Gap_01, Wall_Gabion_Straight_4m_01, Wall_Gabion_Corner_01, Wall_Concrete_Barrier_Straight_01, Wall_Concrete_Barrier_Corner_01, Wall_Wire_Coil_4m_01, Wall_Tank_Trap_01, Wall_Gate_Bar_01; textures: T_Def_Burnt.png, T_Def_Desert_Damaged.png, T_Def_Woodland_Damaged.png
- Steelfront_Defences_v1.0_FBX_Damaged_Ruins_B.zip - FBX models in the damaged and destroyed states and the damaged and burnt textures; textures: T_Def_Winter_Damaged.png
- Steelfront_Defences_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland colour set (complete, construction and damaged states); all assets
- Steelfront_Defences_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert colour set (complete, construction and damaged states); all assets
- Steelfront_Defences_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter colour set (complete, construction and damaged states); all assets
- Steelfront_Defences_v1.0_glTF_Ruins.zip - glTF 2.0 destroyed models with the burnt texture (one set for every colour)
- Steelfront_Defences_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json; assets: MG_Nest_A_01, AT_Gun_A_01, AA_Turret_A_01, AA_Tower_A_01, Long_Range_Gun_A_01, Missile_Defence_A_01, Wall_Gate_Bar_01

Licence: see LICENSE.txt. Credit is appreciated but not required.
