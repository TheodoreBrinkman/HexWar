Steelfront - Fixed-Wing Aircraft
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Six low poly military aircraft - two fighters, two bombers and two cargo transports - plus six weapon stores, for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (12)
Aircraft (6):
- SM_Air_Plane_Fighter_01 - Twin-engine, twin-fin air-superiority fighter, 19.9 m long, 13.0 m span
- SM_Air_Plane_Fighter_02 - Light twin-engine, twin-fin fighter with a blended body, 17.0 m long, 11.5 m span
- SM_Air_Plane_Bomber_Stealth_01 - Flying-wing stealth bomber with two weapon bays, 21.0 m long, 52.4 m span
- SM_Air_Plane_Bomber_Heavy_01 - Swing-wing supersonic heavy bomber with a rotary launcher and an aft weapon bay, 43.4 m long, 37.7 m span (23.8 m swept)
- SM_Air_Plane_Transport_01 - Tactical transport with four turboprops, a rear ramp and a cargo hold, 30.4 m long, 39.1 m span
- SM_Air_Plane_Transport_Heavy_01 - Strategic jet airlifter with four turbofans, clamshell rear doors, a ramp and a cargo hold, 57.8 m long, 52.1 m span
Weapon stores (6):
- SM_Wep_Air_Missile_IR_01 - Heat-seeking air-to-air missile (fighter 1)
- SM_Wep_Air_Missile_IR_02 - Heat-seeking air-to-air missile (fighter 2)
- SM_Wep_Air_Missile_Radar_01 - Radar-guided air-to-air missile (both fighters)
- SM_Wep_Air_Tank_Drop_01 - Wing drop tank (fighter 1)
- SM_Wep_Air_Tank_Centre_01 - Centreline fuel tank (fighter 2)
- SM_Wep_Air_Bomb_01 - General-purpose bomb (both bombers)
The heavy bomber's rotary launcher has 8 stations sized for the cruise missile of the Steelfront Missiles & Munitions pack (not included here). In glTF the six stores come as LOD0 only; the FBX files have LOD0-2.

WHAT EACH ASSET COMES WITH
- Aircraft: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Weapon stores: LOD0-2 in FBX, LOD0 in glTF; no destroyed version
- UCX_ convex collision meshes inside the LOD0 FBX files (not: Missile_IR_01, Missile_IR_02, Missile_Radar_01, Tank_Drop_01, Tank_Centre_01, Bomb_01)
- Socket_* empties to hang the stores: Socket_Pylon_* on the fighters, the stealth bomber's bay racks and the heavy bomber's aft-bay racks, Socket_Launcher_01-08 on the heavy bomber's rotary launcher (they turn with it); a store's origin is its attach point, so it hangs at zero offset
- Moving parts (landing gear legs, bogies, gear doors, wheels, canopies, swing wings, bay doors, the rotary launcher, ramps and cargo doors, flaps, ailerons, elevators, rudders, propellers and engine nozzles) are separate objects pivoted at their hinge or axis; the part list with parents and axes is in Animations/<asset>_Anim_rig.json (not: Missile_IR_01, Missile_IR_02, Missile_Radar_01, Tank_Drop_01, Tank_Centre_01, Bomb_01)
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges, loop flags and event frames are in Animations/<asset>_Anim_clips.json (6 animated assets, 29 clips)
  Clips per asset: Fighter_01 4, Fighter_02 4, Bomber_Stealth_01 4, Bomber_Heavy_01 9, Transport_01 4, Transport_Heavy_01 4
  Flaps, ailerons, rudders, elevators, air brakes, nozzles, wheels and propellers are separate pivoted parts with no clips: game code drives them. The gear clips carry hide / show events for the aircraft whose gear is hidden in flight.
  Texture of each animated glTF file: Fighter_01 T_Armour_Grey.png, Fighter_02 T_Armour_Eastern.png, Bomber_Stealth_01 T_Armour_Stealth.png, Bomber_Heavy_01 T_Armour_AntiFlash.png, Transport_01 T_Armour_Transport.png + T_RotorBlur.png, Transport_Heavy_01 T_Armour_StratGrey.png.

glTF COLOUR SCHEMES (one folder per set; every set uses the same UV layout)
- glTF/Woodland - camouflage: all assets
- glTF/Desert - camouflage: all assets
- glTF/Winter - camouflage: all assets
- glTF/Grey - air-force grey: all assets
- glTF/Eastern - two-tone grey-green / blue-grey camouflage: Fighter_02, Missile_IR_02, Missile_Radar_01, Tank_Centre_01
- glTF/Stealth - dark charcoal: Bomber_Stealth_01, Bomb_01
- glTF/AntiFlash - pale anti-flash white: Bomber_Heavy_01, Bomb_01
- glTF/Transport - dull grey-green: Transport_01
- glTF/StratGrey - cool grey: Transport_Heavy_01
- glTF/Destroyed - burnt texture: the destroyed versions of Fighter_01, Fighter_02, Bomber_Stealth_01, Bomber_Heavy_01, Transport_01, Transport_Heavy_01

TEXTURES (one shared atlas layout for every asset in the pack)
- Textures/T_Armour_AntiFlash.png (2048x2048) - AntiFlash scheme (pale anti-flash white)
- Textures/T_Armour_Burnt.png (2048x2048) - burnt, for the destroyed aircraft
- Textures/T_Armour_Desert.png (2048x2048) - Desert camouflage
- Textures/T_Armour_Eastern.png (2048x2048) - Eastern scheme (two-tone grey-green / blue-grey camouflage)
- Textures/T_Armour_Grey.png (2048x2048) - Grey scheme (air-force grey)
- Textures/T_Armour_Stealth.png (2048x2048) - Stealth scheme (dark charcoal)
- Textures/T_Armour_StratGrey.png (2048x2048) - StratGrey scheme (cool grey)
- Textures/T_Armour_TeamMask.png (2048x2048) - team-colour mask (marks the team-colour areas, same UV layout)
- Textures/T_Armour_Transport.png (2048x2048) - Transport scheme (dull grey-green)
- Textures/T_Armour_Winter.png (2048x2048) - Winter camouflage
- Textures/T_Armour_Woodland.png (2048x2048) - Woodland camouflage
- Textures/T_RotorBlur.png (512x512) - propeller blur disc, used by the tactical transport
The glTF folders carry their own copy of the textures they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, aircraft nose faces +Z, root at the origin with no rotation or scale
- Origin: on the ground under the aircraft, wheels at height 0 with the gear down
- Rest pose = parked: gear down with the gear doors hanging open, canopies, bays and ramps closed, wings spread
- Afterburner flames and propeller blur discs are in the files as separate parts for the game to show or hide; the flames need an emissive / additive material
- LOD1 and LOD2 have closed bellies (no bays); the gear legs stay separate so the gear can still retract
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_Air_Plane_<Type>_<NN>.fbx = aircraft LOD0; _LOD1, _LOD2 = lower detail; _Destroyed = wreck
- SM_Wep_Air_<Type>_<NN>.fbx = weapon store (LOD0; _LOD1, _LOD2 in FBX)
- UCX_<asset>_<NN> = collision mesh
- <asset>_<Part> = separate moving part, e.g. _Canopy, _Gear_Leg_Nose, _Wing_L, _Ramp
- <asset>_Anim.fbx / .gltf = animated version; T_Armour_<Scheme>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_FixedWing_v1.0/)
- Steelfront_FixedWing_v1.0_FBX_Textures_A.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed) and the textures; assets: Fighter_01, Fighter_02, Bomber_Stealth_01, Bomber_Heavy_01, Transport_01, Transport_Heavy_01, Missile_IR_01, Missile_IR_02, Missile_Radar_01, Tank_Drop_01, Tank_Centre_01, Bomb_01; textures: T_Armour_AntiFlash.png, T_Armour_Burnt.png, T_Armour_Desert.png, T_Armour_Eastern.png, T_Armour_TeamMask.png, T_RotorBlur.png
- Steelfront_FixedWing_v1.0_FBX_Textures_B.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed) and the textures; textures: T_Armour_Grey.png, T_Armour_Stealth.png, T_Armour_StratGrey.png, T_Armour_Transport.png, T_Armour_Winter.png, T_Armour_Woodland.png
- Steelfront_FixedWing_v1.0_glTF_Woodland.zip - glTF 2.0 models in the Woodland colour scheme (camouflage); all assets
- Steelfront_FixedWing_v1.0_glTF_Desert.zip - glTF 2.0 models in the Desert colour scheme (camouflage); all assets
- Steelfront_FixedWing_v1.0_glTF_Winter.zip - glTF 2.0 models in the Winter colour scheme (camouflage); all assets
- Steelfront_FixedWing_v1.0_glTF_Grey.zip - glTF 2.0 models in the Grey colour scheme (air-force grey); all assets
- Steelfront_FixedWing_v1.0_glTF_Eastern.zip - glTF 2.0 models in the Eastern colour scheme (two-tone grey-green / blue-grey camouflage); Fighter_02, Missile_IR_02, Missile_Radar_01 and Tank_Centre_01
- Steelfront_FixedWing_v1.0_glTF_Stealth.zip - glTF 2.0 models in the Stealth colour scheme (dark charcoal); Bomber_Stealth_01 and Bomb_01
- Steelfront_FixedWing_v1.0_glTF_AntiFlash.zip - glTF 2.0 models in the AntiFlash colour scheme (pale anti-flash white); Bomber_Heavy_01 and Bomb_01
- Steelfront_FixedWing_v1.0_glTF_Transport.zip - glTF 2.0 models in the Transport colour scheme (dull grey-green); Transport_01
- Steelfront_FixedWing_v1.0_glTF_StratGrey.zip - glTF 2.0 models in the StratGrey colour scheme (cool grey); Transport_Heavy_01
- Steelfront_FixedWing_v1.0_glTF_Destroyed.zip - glTF 2.0 destroyed models with the burnt texture (one set for every colour); assets: Fighter_01, Fighter_02, Bomber_Stealth_01, Bomber_Heavy_01, Transport_01, Transport_Heavy_01
- Steelfront_FixedWing_v1.0_Animations_A.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json; assets: Fighter_01, Fighter_02, Bomber_Stealth_01, Bomber_Heavy_01, Transport_01
- Steelfront_FixedWing_v1.0_Animations_B.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json; assets: Transport_Heavy_01

Licence: see LICENSE.txt. Credit is appreciated but not required.
