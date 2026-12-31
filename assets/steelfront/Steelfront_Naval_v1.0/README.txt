Steelfront - Naval
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Three low poly boats, a floating bridge kit and two surfaced submarines for docks, for strategy, top-down and other stylised military games.
Exported as standard FBX and glTF 2.0.

ASSETS (7)
Boats (3):
- SM_Veh_Patrol_Boat_01 - Armed patrol boat with a gun turret, a machine gun and radar, 21.8 m
- SM_Veh_Police_Boat_01 - Police launch with a searchlight and tilting stern drives, 12.8 m
- SM_Veh_Civilian_Boat_01 - Fishing / work boat with a boom, an A-frame and a net drum, 15.3 m
Floating bridge kit (2):
- SM_Prop_Pontoon_Bridge_01 - Floating bridge section, 8 m, tiles end to end
- SM_Prop_Pontoon_Bridge_01_Ramp - Bridge ramp end: 6 m pontoon with a 4 m hinged ramp leaf
Submarine dock props (2):
- SM_Prop_Submarine_01 - Large ballistic-missile submarine, surfaced, 130.5 m, with 16 opening missile hatches
- SM_Prop_Submarine_02 - Attack submarine, surfaced, 73.8 m, with 6 opening launch hatches

WHAT EACH ASSET COMES WITH
- Boats: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Floating bridge kit: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- Submarine dock props: LOD0-2 in FBX and glTF; a destroyed version in FBX and glTF (burnt texture)
- UCX_ convex collision meshes inside the LOD0 FBX files
- Moving parts (gun turret and cradle, recoiling barrel, machine gun, radars, rudders, propellers, stern drives, searchlight, boom, A-frame, net drum, whip aerials, the ramp leaf, hatches, masts and diving planes) are separate objects pivoted at their hinge or axis; the part list with parents and axes is in Animations/<asset>_Anim_rig.json
- Animation clips at 30 fps: Animations/<asset>_Anim.fbx holds the model with one FBX take per clip, and Animations/glTF/<asset>_Anim.gltf holds the same clips; clip names, frame ranges, loop flags and event frames are in Animations/<asset>_Anim_clips.json (5 animated assets, 15 clips)
  Clips per asset: Patrol_Boat_01 0, Police_Boat_01 2, Civilian_Boat_01 2, Pontoon_Bridge_01 0, Pontoon_Bridge_01_Ramp 2, Submarine_01 5, Submarine_02 4
  The patrol boat and the bridge section have no clips: the patrol boat's turret, guns, radar, propellers and rudders are separate pivoted parts for game code to drive (its Animations files hold the rest pose and the part list), and the bridge section has no moving parts. Steering, propellers, radars, rudders, diving planes and the searchlight on the other models are game-driven too.
  The animated glTF files all use T_Armour_Naval.png.

glTF COLOUR SETS (one folder per set; every set uses the same UV layout)
- glTF/Naval - grey: all assets
- glTF/Dark - dark grey: all assets
- glTF/Riverine - olive: all assets
- glTF/Destroyed - burnt texture: the destroyed versions of all assets

TEXTURES (one shared atlas layout for every asset in the pack)
- Textures/T_Armour_Burnt.png (2048x2048) - burnt, for the wrecks
- Textures/T_Armour_Dark.png (2048x2048) - Dark colour set
- Textures/T_Armour_Naval.png (2048x2048) - Naval colour set (grey)
- Textures/T_Armour_Riverine.png (2048x2048) - Riverine colour set (olive)
- Textures/T_Armour_TeamMask.png (2048x2048) - team-colour mask (team zones on the patrol and police boats only)
The glTF folders carry their own copy of the textures they use.

TECHNICAL
- Scale: 1 unit = 1 metre
- FBX: Y-up, bow (front) faces +Z, root at the origin with no rotation or scale
- Origin at the waterline centre: height 0 is the waterline on every asset. The full hulls are modelled below the water (no wakes, foam or spray in any mesh), so a water plane at height 0 hides the underwater part; the draft is the same in every LOD
- Wrecks are posed half sunk (rolled and pitched, 25-75 % of the mesh under water) with height 0 still the waterline
- Textures: the camouflage field uses UVs outside 0-1, so set texture wrapping to Repeat
- Bridge kit: sections are exactly 8.000 m long with the same profile at both ends - place them every 8 m, either way round; put the ramp end's centre 7.000 m from the first section's centre and turn it 180 degrees for the far bank
- glTF 2.0: .gltf + .bin + .png per folder

NAMING
- SM_Veh_<Type>_<NN>.fbx (boats) and SM_Prop_<Type>_<NN>.fbx (bridge pieces, submarines) = LOD0; _LOD1, _LOD2 = lower detail; _Destroyed = wreck
- UCX_<asset>_<NN> = collision mesh
- <asset>_<Part> = separate moving part, e.g. _Gun_Turret, _Drive_L, _Boom, _Ramp, _Hatch_L_01, _Mast_Periscope
- <asset>_Anim.fbx / .gltf = animated version; T_Armour_<Set>.png = textures

DOWNLOAD FILES (all unpack into the same folder Steelfront_Naval_v1.0/)
- Steelfront_Naval_v1.0_FBX_Textures.zip - FBX models (LOD0 with UCX collision, LOD1, LOD2, Destroyed) and the textures; textures: T_Armour_Burnt.png, T_Armour_Dark.png, T_Armour_Naval.png, T_Armour_Riverine.png, T_Armour_TeamMask.png
- Steelfront_Naval_v1.0_glTF_Naval.zip - glTF 2.0 models in the Naval colour set (grey); all assets
- Steelfront_Naval_v1.0_glTF_Dark.zip - glTF 2.0 models in the Dark colour set (dark grey); all assets
- Steelfront_Naval_v1.0_glTF_Riverine.zip - glTF 2.0 models in the Riverine colour set (olive); all assets
- Steelfront_Naval_v1.0_glTF_Destroyed.zip - glTF 2.0 destroyed models with the burnt texture (one set for every colour)
- Steelfront_Naval_v1.0_Animations.zip - animated models: FBX with one take per clip, glTF with the same clips, plus *_clips.json and *_rig.json

Licence: see LICENSE.txt. Credit is appreciated but not required.
