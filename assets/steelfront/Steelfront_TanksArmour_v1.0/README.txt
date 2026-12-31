Steelfront - Tanks & Armour
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Low poly tanks and armoured vehicles for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (11)
- SM_Veh_Tank_Heavy_02 - heavy main battle tank, eastern style
- SM_Veh_Tank_Medium_01 - modern 3-crew medium tank, western style
- SM_Veh_Tank_Medium_02 - older 3-crew medium tank, eastern style
- SM_Veh_Tank_Light_01 - small reconnaissance light tank
- SM_Veh_IFV_01 - tracked infantry fighting vehicle
- SM_Veh_APC_Tracked_01 - tracked armoured personnel carrier
- SM_Veh_APC_Wheeled_01 - 8x8 amphibious wheeled armoured carrier
- SM_Veh_APC_Wheeled_02 - 6x6 wheeled armoured personnel carrier
- SM_Veh_Tank_Decoy_01 - inflatable decoy tank
- SM_Veh_Tank_Decoy_01_Half_Deflated - the decoy tank, half deflated
- SM_Veh_Tank_Decoy_01_Deflated - the decoy tank, fully deflated

WHAT EACH ASSET COMES WITH
- LOD0, LOD1 and LOD2 meshes in FBX and glTF
- A destroyed version in FBX and glTF, using the burnt texture (not: SM_Veh_Tank_Decoy_01_Deflated, SM_Veh_Tank_Decoy_01_Half_Deflated)
- UCX_ convex collision meshes inside the LOD0 FBX files
- Moving parts (turrets, guns, launchers, wheels, hatches and so on) are separate objects with their own pivots; the part list with parents and rotation axes is in Animations/<asset>_Anim_rig.json (not: SM_Veh_Tank_Decoy_01_Deflated, SM_Veh_Tank_Decoy_01_Half_Deflated)
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges and loop flags are in Animations/<asset>_Anim_clips.json (not: SM_Veh_Tank_Decoy_01_Deflated, SM_Veh_Tank_Decoy_01_Half_Deflated)
  Clips per asset: SM_Veh_APC_Tracked_01 22, SM_Veh_APC_Wheeled_01 35, SM_Veh_APC_Wheeled_02 37, SM_Veh_IFV_01 28, SM_Veh_Tank_Decoy_01 1, SM_Veh_Tank_Heavy_02 21, SM_Veh_Tank_Light_01 18, SM_Veh_Tank_Medium_01 22, SM_Veh_Tank_Medium_02 21

TEXTURES (one shared atlas for every asset in the pack)
- Textures/T_Armour_Burnt.png (2048x2048) - burnt, for the destroyed models
- Textures/T_Armour_Desert.png (2048x2048) - Desert camouflage
- Textures/T_Armour_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_Armour_Winter.png (2048x2048) - Winter camouflage
- Textures/T_Armour_Woodland.png (2048x2048) - Woodland camouflage
The glTF folders carry their own copy of the texture they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, vehicle front faces +Z, root at the origin with no rotation or scale
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_<Category>_<Type>_<NN>.fbx = LOD0; _LOD1, _LOD2 = lower detail; _Destroyed = wreck
- UCX_<mesh name>_<NN> = collision mesh for that mesh or part
- <asset>_<Part> = separate part, e.g. _Turret, _Wheel_L_01, _Hatch_Driver
- <asset>_Anim.fbx / .gltf = animated version; T_<Set>_<Variant>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_TanksArmour_v1.0/)
- Steelfront_TanksArmour_v1.0_FBX_Textures.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed) and the textures
- Steelfront_TanksArmour_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland texture set (LOD0, LOD1, LOD2)
- Steelfront_TanksArmour_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert texture set (LOD0, LOD1, LOD2)
- Steelfront_TanksArmour_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter texture set (LOD0, LOD1, LOD2)
- Steelfront_TanksArmour_v1.0_glTF_Destroyed.zip - glTF 2.0 destroyed models (burnt texture); assets: Tank_Heavy_02, Tank_Medium_01, Tank_Medium_02, Tank_Light_01, IFV_01, APC_Tracked_01, APC_Wheeled_01, APC_Wheeled_02, Tank_Decoy_01
- Steelfront_TanksArmour_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json; assets: Tank_Heavy_02, Tank_Medium_01, Tank_Medium_02, Tank_Light_01, IFV_01, APC_Tracked_01, APC_Wheeled_01, APC_Wheeled_02, Tank_Decoy_01

Licence: see LICENSE.txt. Credit is appreciated but not required.
