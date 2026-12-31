Steelfront - Light Vehicles
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Four low poly light military vehicles and three weapon mounts for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (7)
- SM_Veh_Jeep_01 - small open quarter-ton jeep, 1940s style
- SM_Veh_Jeep_02 - open tube-frame fast attack buggy
- SM_Veh_Utility_4x4_01 - wide, low four-door military utility vehicle
- SM_Veh_Utility_4x4_02 - compact, tall light 4x4 of an older style
- SM_Wep_Mount_AA_01 - weapon mount: anti-aircraft gun
- SM_Wep_Mount_AT_01 - weapon mount: anti-tank launcher
- SM_Wep_Mount_MG_01 - weapon mount: machine gun

WHAT EACH ASSET COMES WITH
- LOD0, LOD1 and LOD2 meshes in FBX and glTF
- A destroyed version in FBX and glTF, using the burnt texture (not: SM_Wep_Mount_AA_01, SM_Wep_Mount_AT_01, SM_Wep_Mount_MG_01)
- UCX_ convex collision meshes inside the LOD0 FBX files (not: SM_Wep_Mount_AA_01, SM_Wep_Mount_AT_01, SM_Wep_Mount_MG_01)
- Moving parts (turrets, guns, launchers, wheels, hatches and so on) are separate objects with their own pivots; the part list with parents and rotation axes is in Animations/<asset>_Anim_rig.json
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges and loop flags are in Animations/<asset>_Anim_clips.json
  Clips per asset: SM_Veh_Jeep_01 15, SM_Veh_Jeep_02 13, SM_Veh_Utility_4x4_01 28, SM_Veh_Utility_4x4_02 24, SM_Wep_Mount_AA_01 10, SM_Wep_Mount_AT_01 4, SM_Wep_Mount_MG_01 4

TEXTURES (one shared atlas for every asset in the pack)
- Textures/T_LightVeh_Burnt.png (2048x2048) - burnt, for the destroyed models
- Textures/T_LightVeh_Desert.png (2048x2048) - Desert camouflage
- Textures/T_LightVeh_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_LightVeh_Winter.png (2048x2048) - Winter camouflage
- Textures/T_LightVeh_Woodland.png (2048x2048) - Woodland camouflage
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

DOWNLOAD FILES (all unpack into the same folder Steelfront_LightVehicles_v1.0/)
- Steelfront_LightVehicles_v1.0_FBX_Textures.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed) and the textures
- Steelfront_LightVehicles_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland texture set (LOD0, LOD1, LOD2)
- Steelfront_LightVehicles_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert texture set (LOD0, LOD1, LOD2)
- Steelfront_LightVehicles_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter texture set (LOD0, LOD1, LOD2)
- Steelfront_LightVehicles_v1.0_glTF_Destroyed.zip - glTF 2.0 destroyed models (burnt texture); assets: Jeep_01, Jeep_02, Utility_4x4_01, Utility_4x4_02
- Steelfront_LightVehicles_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json

Licence: see LICENSE.txt. Credit is appreciated but not required.
