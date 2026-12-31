Steelfront - Artillery & Rockets
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Ten low poly artillery models - rocket launchers, missile launchers and self-propelled guns - for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (10)
- SM_Veh_SPG_01 - tracked self-propelled howitzer, western style
- SM_Veh_SPG_02 - tracked self-propelled howitzer, eastern style
- SM_Veh_MLRS_Truck_01 - 6x6 truck with a 40-tube rocket launcher
- SM_Veh_MLRS_Truck_02 - heavy 6x6 truck with a pod rocket launcher
- SM_Veh_MLRS_Light_01 - towed 12-tube rocket launcher on a two-wheeled carriage
- SM_Veh_MLRS_Light_01_Pedestal - pedestal-mounted version of the 12-tube rocket launcher
- SM_Veh_Missile_TEL_01 - large wheeled missile transporter-erector-launcher, missile loaded
- SM_Veh_Missile_TEL_01_Empty - the same launcher without its missile
- SM_Veh_Missile_TEL_02 - improvised road-trailer missile launcher, missile loaded
- SM_Veh_Missile_TEL_02_Empty - the same trailer launcher without its missile

WHAT EACH ASSET COMES WITH
- LOD0, LOD1 and LOD2 meshes in FBX and glTF
- A destroyed version in FBX and glTF, using the burnt texture
- UCX_ convex collision meshes inside the LOD0 FBX files
- Moving parts (turrets, guns, launchers, wheels, hatches and so on) are separate objects with their own pivots; the part list with parents and rotation axes is in Animations/<asset>_Anim_rig.json
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges and loop flags are in Animations/<asset>_Anim_clips.json
  Clips per asset: SM_Veh_MLRS_Light_01 13, SM_Veh_MLRS_Light_01_Pedestal 8, SM_Veh_MLRS_Truck_01 16, SM_Veh_MLRS_Truck_02 23, SM_Veh_Missile_TEL_01 18, SM_Veh_Missile_TEL_01_Empty 17, SM_Veh_Missile_TEL_02 16, SM_Veh_Missile_TEL_02_Empty 15, SM_Veh_SPG_01 25, SM_Veh_SPG_02 25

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

DOWNLOAD FILES (all unpack into the same folder Steelfront_ArtilleryRockets_v1.0/)
- Steelfront_ArtilleryRockets_v1.0_FBX_Textures.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed) and the textures
- Steelfront_ArtilleryRockets_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland texture set (LOD0, LOD1, LOD2)
- Steelfront_ArtilleryRockets_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert texture set (LOD0, LOD1, LOD2)
- Steelfront_ArtilleryRockets_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter texture set (LOD0, LOD1, LOD2)
- Steelfront_ArtilleryRockets_v1.0_glTF_Destroyed.zip - glTF 2.0 destroyed models (burnt texture)
- Steelfront_ArtilleryRockets_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json

Licence: see LICENSE.txt. Credit is appreciated but not required.
