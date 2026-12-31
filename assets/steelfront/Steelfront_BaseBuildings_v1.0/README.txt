Steelfront - Base Buildings
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Nine low poly military base buildings with construction, damaged and ruin states, plus a modular runway kit and a wall-and-gate kit, for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (23)
Buildings (9):
- SM_Bld_Barracks_A_01 - Barracks, 12 x 12 m
- SM_Bld_Supply_Depot_A_01 - Supply depot with two telescoping roller doors, a hut and a barrier arm, 16 x 16 m
- SM_Bld_Generator_A_01 - Generator with sliding doors, fans and a yard gate, 12 x 8 m
- SM_Bld_Radar_A_01 - Radar station with a turning, tilting radar, 16 x 16 m
- SM_Bld_Comms_Centre_A_01 - Comms centre HQ with two dishes, an antenna rotor and a barrier arm, 20 x 16 m
- SM_Bld_Oil_Shaft_A_01 - Oil shaft with a pump-jack, loading arm and gates, 16 x 12 m
- SM_Bld_Landing_Zone_A_01 - Landing zone with a hut, wind sock and land / rearm / refuel points, 16 x 16 m
- SM_Bld_Airport_A_01 - Airport hangar with telescoping hangar doors, an ops door and a radar head, 36 x 24 m
- SM_Bld_Jammer_A_01 - Jammer with a turning head and a shelter, 8 x 8 m
Runway kit (5):
- SM_Bld_Runway_Straight_A_01 - Runway straight, 24 x 16 m
- SM_Bld_Runway_End_A_01 - Runway end, 24 x 16 m
- SM_Bld_Taxiway_Straight_A_01 - Taxiway straight, 16 x 16 m
- SM_Bld_Taxiway_T_A_01 - Taxiway T-junction, 16 x 16 m
- SM_Bld_Apron_Tile_A_01 - Apron tile, 16 x 16 m
Wall and gate kit (9):
- SM_Bld_Wall_Concrete_Straight_4m_A_01 - Concrete wall, straight 4 m
- SM_Bld_Wall_Concrete_Corner_A_01 - Concrete wall corner
- SM_Bld_Wall_Concrete_End_A_01 - Concrete wall end
- SM_Bld_Wall_Pillar_Light_A_01 - Wall pillar with lights
- SM_Bld_Wall_Fence_ChainLink_Straight_4m_A_01 - Chain-link fence, straight 4 m
- SM_Bld_Wall_Fence_ChainLink_Corner_A_01 - Chain-link fence corner
- SM_Bld_Wall_Gate_Main_8m_A_01 - Main gate, 8 m, two leaves
- SM_Bld_Wall_Gate_Small_4m_A_01 - Small gate, 4 m
- SM_Bld_Wall_Guard_Post_A_01 - Guard post with a barrier arm

STATES (file name suffix)
- (no suffix) = complete / clean LOD0; _LOD1, _LOD2 = lower detail
- _Con1, _Con2 = construction stage 1 (early) and stage 2 (later), each with _LOD1
- _Damaged = damaged (with _LOD1, _LOD2); _Cratered = runway piece with craters (with _LOD1)
- _Destroyed = ruin. Buildings: glTF/Destroyed with the burnt texture. Wall pieces: in the colour folders with the damaged texture.
Per family:
- Buildings: LOD0-2, construction 1 and 2 (LOD0-1), damaged (LOD0-2), ruin
- Runway kit: clean and cratered, LOD0-1 each
- Wall and gate kit: LOD0-2, damaged (LOD0-1), destroyed

WHAT EACH ASSET COMES WITH
- UCX_ convex collision meshes inside the clean LOD0 FBX files
- Socket_* empties for gameplay points: flag, rally, spawn, lights, damage smoke, and Socket_Snap_* points where kit pieces join (not every asset has every socket)
- Moving parts (doors, gates, barrier arms, radar and jammer heads, fans, dishes, the pump-jack, flags) are separate objects pivoted at their hinge or axis; the part list with parents and axes is in Animations/<asset>_Anim_rig.json
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges and loop flags are in Animations/<asset>_Anim_clips.json (12 animated assets; the runway pieces and plain wall pieces have no animation)
  Clips per asset: Airport 6, Barracks 5, Comms_Centre 6, Generator 8, Jammer 4, Landing_Zone 3, Oil_Shaft 6, Radar 6, Supply_Depot 9, Wall_Gate_Main_8m 2, Wall_Gate_Small_4m 2, Wall_Guard_Post 2

TEXTURES (one shared atlas for every asset in the pack)
- Textures/T_Base_Burnt.png (2048x2048) - burnt, for the building ruins
- Textures/T_Base_Desert.png (2048x2048) - Desert colour set, clean and construction states
- Textures/T_Base_Desert_Damaged.png (2048x2048) - Desert colour set, damaged / cratered / destroyed-wall states
- Textures/T_Base_Emissive.png (2048x2048) - emission map for lamps and lights
- Textures/T_Base_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_Base_Winter.png (2048x2048) - Winter colour set, clean and construction states
- Textures/T_Base_Winter_Damaged.png (2048x2048) - Winter colour set, damaged / cratered / destroyed-wall states
- Textures/T_Base_Woodland.png (2048x2048) - Woodland colour set, clean and construction states
- Textures/T_Base_Woodland_Damaged.png (2048x2048) - Woodland colour set, damaged / cratered / destroyed-wall states
The glTF folders carry their own copy of the textures they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, root at the origin with no rotation or scale
- Buildings: origin at the centre of the footprint, at ground level
- Runway kit: pieces join along their Socket_Snap_* empties
- Wall kit: pieces sit on a 4 m grid with the wall line through the origin; run pieces carry a half post at each end so two neighbours form one post; the pillar and gate piers sit on the grid nodes
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_Bld_<Name>_A_01.fbx = LOD0; suffixes as listed under STATES
- UCX_<asset>_<NN> = collision mesh
- <asset>_<Part> = separate moving part, e.g. _Door_Hut, _Gate_Leaf_L, _Barrier_Arm
- <asset>_Anim.fbx / .gltf = animated version; T_Base_<Set>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_BaseBuildings_v1.0/)
- Steelfront_BaseBuildings_v1.0_FBX_Textures_A.zip - FBX models in the clean and construction states (clean LOD0 with UCX collision) and the clean, emissive and team-mask textures; textures: T_Base_Desert.png, T_Base_Emissive.png, T_Base_TeamMask.png
- Steelfront_BaseBuildings_v1.0_FBX_Textures_B.zip - FBX models in the clean and construction states (clean LOD0 with UCX collision) and the clean, emissive and team-mask textures; textures: T_Base_Winter.png, T_Base_Woodland.png
- Steelfront_BaseBuildings_v1.0_FBX_Damaged_Ruins_A.zip - FBX models in the damaged, cratered and ruin states and the damaged and burnt textures; textures: T_Base_Burnt.png
- Steelfront_BaseBuildings_v1.0_FBX_Damaged_Ruins_B.zip - FBX models in the damaged, cratered and ruin states and the damaged and burnt textures; textures: T_Base_Desert_Damaged.png, T_Base_Winter_Damaged.png
- Steelfront_BaseBuildings_v1.0_FBX_Damaged_Ruins_C.zip - FBX models in the damaged, cratered and ruin states and the damaged and burnt textures; textures: T_Base_Woodland_Damaged.png
- Steelfront_BaseBuildings_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland colour set, clean and construction states
- Steelfront_BaseBuildings_v1.0_glTF_Woodland_Damaged_Ruins.zip - glTF 2.0 models in the Woodland colour set, damaged and cratered states and the destroyed wall pieces
- Steelfront_BaseBuildings_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert colour set, clean and construction states
- Steelfront_BaseBuildings_v1.0_glTF_Desert_Damaged_Ruins.zip - glTF 2.0 models in the Desert colour set, damaged and cratered states and the destroyed wall pieces
- Steelfront_BaseBuildings_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter colour set, clean and construction states
- Steelfront_BaseBuildings_v1.0_glTF_Winter_Damaged_Ruins.zip - glTF 2.0 models in the Winter colour set, damaged and cratered states and the destroyed wall pieces
- Steelfront_BaseBuildings_v1.0_glTF_Ruins.zip - glTF 2.0 building ruins with the burnt texture (one set for all colour variants); assets: Barracks, Supply_Depot, Generator, Radar, Comms_Centre, Oil_Shaft, Landing_Zone, Airport, Jammer
- Steelfront_BaseBuildings_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json; assets: Barracks, Supply_Depot, Generator, Radar, Comms_Centre, Oil_Shaft, Landing_Zone, Airport, Jammer, Wall_Gate_Main_8m, Wall_Gate_Small_4m, Wall_Guard_Post

Licence: see LICENSE.txt. Credit is appreciated but not required.
