Steelfront - Helicopters
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Fourteen low poly military helicopters - attack, scout, unmanned, transport and heavy-lift types - plus 14 weapon stores, for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (14)
Attack helicopters (5):
- SM_Air_Heli_Attack_01 - Tandem-seat attack helicopter: 4 blades, scissor tail rotor, chin gun and sensor turrets, stub wings with racks
- SM_Air_Heli_Attack_02 - Coaxial attack helicopter: two 3-blade rotors, retractable gear, fixed cannon
- SM_Air_Heli_Attack_03 - Two-blade gunship: chin turret with a rotary cannon, tube launchers
- SM_Air_Heli_Attack_04 - Five-blade attack helicopter: X-layout tail rotor, narrow nose, ducted pods, chin gun and sensor turrets
- SM_Air_Heli_Stealth_01 - Faceted stealth helicopter: 5 blades, fan tail, internal weapon bays, retractable gear, chin gun
Scout and unmanned (2):
- SM_Air_Heli_Scout_01 - Light scout on skids: mast-top sight, gun pod or rocket pod
- SM_Air_Heli_UAV_01 - Unmanned helicopter: 3 blades, shrouded tail fan, sensor ball, missile rails
Transports (4):
- SM_Air_Heli_Transport_01 - Utility transport: sliding cabin doors, crew doors, stabilator, removable stub wings with fuel tanks, door guns
- SM_Air_Heli_Transport_02 - Medium-heavy transport: 5 blades, front door, rear clamshell doors, side trusses with rocket pods
- SM_Air_Heli_Transport_03 - Compact twin-engine transport: 4 blades, sliding doors, semi-retractable gear in sponsons
- SM_Air_Heli_Assault_01 - Coaxial assault transport: twin fins, sliding doors, rocket pods, chin gun
Heavy-lift helicopters (3):
- SM_Air_Heli_Heavy_01 - Tandem-rotor heavy-lifter: rear ramp, upper rear door, crew door, door guns
- SM_Air_Heli_Heavy_02 - Super-heavy lifter: 8 blades, glazed nose, rear ramp and clamshell doors
- SM_Air_Heli_Heavy_03 - Heavy-lifter with big stub wings: 5 blades, glazed nose, twin engine nacelles, rear ramp and clamshell doors
Weapon stores (each belongs to one helicopter and fits any of its store sockets): Assault_01 rocket pod; Attack_01 missile rack and rocket pod; Attack_02 missile rack and rocket pod; Attack_03 rocket pod and tube launcher; Attack_04 rocket pod and tube launcher; Scout_01 gun pod and rocket pod; Transport_01 fuel tank; Transport_02 rocket pod; UAV_01 missile rack. In glTF the stores are LOD0 only; the FBX files have LOD0-2.

WHAT EACH ASSET COMES WITH
- Attack helicopters: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Scout and unmanned: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Transports: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Heavy-lift helicopters: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Weapon stores: <asset>_Store_<Store>.fbx with _LOD1 and _LOD2 (glTF: LOD0 only) for the 9 helicopters that carry them
- UCX_ convex collision meshes inside the LOD0 FBX files
- Socket_* empties where the weapon stores hang (Socket_Pylon_* on most helicopters, plus wing, truss and rail mounts); a store's origin is its attach point, so it hangs at zero offset; missiles on racks are separate parts you can hide when fired
- Moving parts (main and tail rotors with their *_Blur twins, wheels and castors, gear legs and doors, canopy, cabin, crew and clamshell doors, ramps, bay doors, sensor and gun turrets, gun cradles, recoiling and rotary barrels, the mast sight, the stabilator) are separate objects pivoted at their hinge or axis; the part list with parents and axes is in Animations/<asset>_Anim_rig.json
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges, loop flags and event frames are in Animations/<asset>_Anim_clips.json (12 animated assets, 34 clips)
  Clips per asset: Attack_01 2, Attack_02 2, Attack_03 2, Attack_04 2, Stealth_01 4, Scout_01 0, UAV_01 0, Transport_01 4, Transport_02 4, Transport_03 4, Assault_01 2, Heavy_01 4, Heavy_02 2, Heavy_03 2
  The scout and the unmanned helicopter have no mechanism and no clips (their Animations files hold the rest pose, the part list and the blade / blur swap). Rotors, blur discs, wheels, castors, turrets, gun aim, recoil, rotary barrels, the mast sight and the stabilator are separate pivoted parts for game code to drive.
  The animated glTF files all use T_Armour_Woodland.png, T_RotorBlur.png.

glTF COLOUR SETS (one folder per set; every set uses the same UV layout)
- glTF/Woodland - camouflage: all assets
- glTF/Desert - camouflage: all assets
- glTF/Winter - camouflage: all assets
- glTF/Destroyed - burnt texture: the destroyed versions of all assets

TEXTURES (one shared atlas layout for every asset in the pack)
- Textures/T_Armour_Burnt.png (2048x2048) - burnt, for the destroyed helicopters
- Textures/T_Armour_Desert.png (2048x2048) - Desert camouflage
- Textures/T_Armour_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_Armour_Winter.png (2048x2048) - Winter camouflage
- Textures/T_Armour_Woodland.png (2048x2048) - Woodland camouflage
- Textures/T_RotorBlur.png (512x512) - rotor blur disc with alpha, on its own material for the *_Blur parts
The glTF folders carry their own copy of the textures they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, nose faces +Z, root at the origin with no rotation or scale
- Origin on the ground under the helicopter: wheels or skids at height 0 with the gear down
- Rest pose = parked: blades shown, blur discs hidden, gear down, doors closed. In flight show the *_Blur parts and hide the blades (the state_swaps block in each *_Anim_clips.json lists the swaps); Attack_02, Stealth_01 and Transport_03 also raise their gear
- Blur discs use their own material with T_RotorBlur.png (alpha): set it to alpha blend
- Chin guns: game code should clamp the gun's depression while the helicopter is on the ground (limits in the rig file)
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_Air_Heli_<Type>_<NN>.fbx = helicopter LOD0; _LOD1, _LOD2 = lower detail; _Destroyed = wreck
- <asset>_Store_<Store>.fbx = weapon store for that helicopter (LOD0; _LOD1, _LOD2 in FBX)
- UCX_<asset>_<NN> = collision mesh
- <asset>_<Part> = separate moving part, e.g. _Rotor_Main, _Rotor_Main_Blur, _Canopy_Door_Front_R, _Ramp, _Gear_Leg_Nose
- <asset>_Anim.fbx / .gltf = animated version; T_Armour_<Set>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_Helicopters_v1.0/)
- Steelfront_Helicopters_v1.0_FBX_Textures_A.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed, weapon stores) and the textures; assets: Attack_01, Attack_02, Attack_03, Attack_04, Stealth_01, Scout_01, UAV_01, Transport_01, Transport_02, Transport_03, Assault_01, Heavy_01, Heavy_02, Heavy_03; textures: T_Armour_Burnt.png, T_Armour_Desert.png, T_Armour_TeamMask.png, T_RotorBlur.png
- Steelfront_Helicopters_v1.0_FBX_Textures_B.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed, weapon stores) and the textures; textures: T_Armour_Winter.png, T_Armour_Woodland.png
- Steelfront_Helicopters_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland colour set (camouflage); all assets
- Steelfront_Helicopters_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert colour set (camouflage); all assets
- Steelfront_Helicopters_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter colour set (camouflage); all assets
- Steelfront_Helicopters_v1.0_glTF_Destroyed.zip - glTF 2.0 destroyed models with the burnt texture (one set for every colour)
- Steelfront_Helicopters_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json

Licence: see LICENSE.txt. Credit is appreciated but not required.
