Steelfront - Battle FX
Part of the Steelfront series by Bluefrost Lowpoly
Version 1.0

Battlefield effects for strategy, top-down and other stylised military games: explosion, smoke, fire, dust and muzzle-flash flipbook sheets, ground-mark decals, and low poly crater, debris, rubble and wreck meshes.
Flipbook sheets and decals are PNG with JSON frame data; meshes are standard FBX and glTF 2.0.

CONTENTS (71 assets: 21 flipbook effects, 17 ground-mark decals, 3 crater meshes, 30 debris / rubble / wreck meshes)
Explosions (7) - Textures/:
- T_FX_Explosion_Hit_Small_01_4x4.png - 4x4 = 16 frames, 30 fps, 0.53 s, one-shot, 1.4 m quad - MG / autocannon round hitting dirt, one per impact
- T_FX_Explosion_Tank_01_8x8.png - 8x8 = 64 frames, 30 fps, 2.13 s, one-shot, 8 m quad - tank-gun or artillery shell on open ground
- T_FX_Explosion_Vehicle_01_8x8.png - 8x8 = 64 frames, 30 fps, 2.13 s, one-shot, 12 m quad - vehicle destroyed: fireball, then black smoke
- T_FX_Explosion_Tank_02_8x8.png - 8x8 = 64 frames, 30 fps, 2.13 s, one-shot, 8 m quad - second shell impact with heavier, leaning dirt jets
- T_FX_Explosion_Vehicle_02_8x8.png - 8x8 = 64 frames, 30 fps, 2.13 s, one-shot, 12 m quad - turret-pop: fire column, then a mushroom top
- T_FX_Explosion_Large_01_8x8.png - 8x8 = 64 frames, 20 fps, 3.20 s, one-shot, 24 m quad - building, fuel dump or ammo store
- T_FX_Explosion_Airburst_01_8x8.png - 8x8 = 64 frames, 30 fps, 2.13 s, one-shot, 10 m quad - flak / proximity-fused shell in the air
Smoke, fire, dust and trails (10) - Textures/:
- T_FX_Smoke_Screen_Loop_01_8x8.png - 8x8 = 64 frames, 16 fps, 4.00 s, loop, 12 m quad - white smoke-screen bank, 2-4 side by side
- T_FX_Dust_Puff_01_8x4.png - 8x4 = 32 frames, 20 fps, 1.60 s, one-shot, 4 m quad - one-shot dust puff: landing, wheel hit, small impact
- T_FX_Trail_Missile_Puff_01_8x4.png - 8x4 = 32 frames, 20 fps, 1.60 s, one-shot, 2 m quad - missile exhaust trail: one puff every 0.15-0.25 m
- T_FX_Smoke_Gun_Wisp_01_8x4.png - 8x4 = 32 frames, 20 fps, 1.60 s, one-shot, 4 m quad - gun smoke at the muzzle after a shot
- T_FX_Fire_Wreck_Loop_01_8x4.png - 8x4 = 32 frames, 24 fps, 1.33 s, loop, 3 m quad - small fire on a wreck's hatch or engine deck
- T_FX_Dust_Kickup_Loop_01_8x4.png - 8x4 = 32 frames, 24 fps, 1.33 s, loop, 6 m quad - dust behind a moving tracked vehicle, one per track
- T_FX_Fire_Fuel_Loop_01_8x8.png - 8x8 = 64 frames, 24 fps, 2.67 s, loop, 8 m quad - large fuel / pool fire on the ground
- T_FX_Smoke_Wreck_Loop_01_8x8.png - 8x8 = 64 frames, 16 fps, 4.00 s, loop, 12 m quad - burning wreck, rising black smoke
- T_FX_Smoke_Wreck_Smoulder_Loop_01_8x8.png - 8x8 = 64 frames, 16 fps, 4.00 s, loop, 12 m quad - thin grey wisp over a burnt-out wreck
- T_FX_Fire_Wreck_Large_Loop_01_8x4.png - 8x4 = 32 frames, 24 fps, 1.33 s, loop, 6 m quad - large wreck fire, about 4 m wide
Muzzle flashes (4, each as _Add and _Alpha sheets plus a crossed-card mesh) - Textures/, FBX/, glTF/:
- T_FX_Muzzle_Tank_01_4x2_Add / _Alpha.png - 4x2, 1 variant x 8 frames, 30 fps, 7.5 m - tank main gun; mesh SM_FX_Muzzle_Tank_01
- T_FX_Muzzle_Autocannon_01_4x2_Add / _Alpha.png - 4x2, 2 variants x 4 frames, 30 fps, 1.6 m - autocannon, two variants to alternate; mesh SM_FX_Muzzle_Autocannon_01
- T_FX_Muzzle_MG_01_4x4_Add / _Alpha.png - 4x4, 4 variants x 4 frames, 30 fps, 0.8 m - machine gun, four variants to pick at random; mesh SM_FX_Muzzle_MG_01
- T_FX_Muzzle_Backblast_01_4x4_Add / _Alpha.png - 4x4, 1 variant x 16 frames, 24 fps, 7 m - rocket / missile launcher back-blast; mesh SM_FX_Muzzle_Backblast_01
Ground marks (17 decals, _D = albedo + alpha, _N = normal map) - Textures/:
- T_FX_Crater_Small_Atlas_01_2x2_D / _N.png - 4 x 4 m (1024x1024 px), 4 cells - 4 small craters (mortar / small shell), 2 x 2 m cells, bowl 0.6 - 1.0 m
- T_FX_Crater_Medium_01_D / _N.png - 4 x 4 m (1024x1024 px) - shell crater, bowl ~2 m, rim + ejecta to ~3.7 m
- T_FX_Crater_Medium_02_D / _N.png - 4 x 4 m (1024x1024 px) - scorched shell crater (same size)
- T_FX_Crater_Old_01_D / _N.png - 4 x 4 m (1024x1024 px) - old weathered crater (same size), eroded rim, some regrowth
- T_FX_Crater_Large_01_D / _N.png - 8 x 8 m (2048x2048 px) - bomb / heavy shell crater, bowl ~4.2 m, ejecta to ~7.5 m
- T_FX_Scorch_Round_01_D / _N.png - 4 x 4 m (1024x1024 px) - blast scorch with soot rays
- T_FX_Scorch_Round_02_D / _N.png - 4 x 4 m (1024x1024 px) - burnt patch with ash (fire, burnt-out wreck)
- T_FX_Scorch_Large_01_D / _N.png - 8 x 8 m (2048x2048 px) - large blast scorch (vehicle / big explosion)
- T_FX_Scorch_Directional_01_D / _N.png - 4 x 4 m (1024x1024 px) - angled-impact fan, blast towards +V, impact point at V = 0.175
- T_FX_Scorch_Directional_02_D / _N.png - 4 x 4 m (1024x1024 px) - glancing streak, towards +V, impact point at V = 0.125
- T_FX_Scorch_Backblast_01_D / _N.png - 8 x 4 m (2048x1024 px) - rocket back-blast burn, blast towards +U, launcher end at U = 0.05
- T_FX_Pocks_Atlas_01_4x4_D / _N.png - 4 x 4 m (1024x1024 px), 16 cells - 16 pocks, 1 x 1 m cells: 0-7 splinter impacts, 8-11 bullet clusters, 12-15 glancing gouges
- T_FX_Stain_Oil_01_D / _N.png - 4 x 4 m (1024x1024 px) - oil / fuel stain (use smoothness ~0.8 inside the alpha)
- T_FX_Track_Tank_Straight_01_D / _N.png - 4 x 8 m (1024x2048 px), tiles along V - heavy-tank tracks: 0.62 m wide, gauge 2.78 m; tiles along V every 8 m
- T_FX_Track_Tank_Turn_01_D / _N.png - 8 x 8 m (2048x2048 px) - 90 deg right turn of the tank strip, R 5.09 m (mirror U for left)
- T_FX_Track_Tyre_Straight_01_D / _N.png - 4 x 4 m (1024x1024 px), tiles along V - utility-4x4 tyres: 0.32 m wide, track 1.83 m; tiles along V every 4 m
- T_FX_Track_Tyre_Turn_01_D / _N.png - 8 x 8 m (2048x2048 px) - 90 deg right turn of the tyre strip, R 5.09 m (mirror U for left)
Crater meshes (3) - FBX/, glTF/ (opaque textures T_FX_Crater_*_Mesh_D.png):
- SM_FX_Crater_Large_01 - large crater mesh (8 m), use with Crater_Large_01, 308 tris
- SM_FX_Crater_Medium_01 - medium crater mesh, use with Crater_Medium_01, 220 tris
- SM_FX_Crater_Small_01 - small crater mesh, use with the small-crater decal, 132 tris
Flying debris (14) - FBX/, glTF/:
- SM_FX_Debris_Barrel_Stub_01 - broken gun barrel, 1.46 x 0.20 x 0.20 m, 124 tris
- SM_FX_Debris_Engine_Chunk_01 - engine chunk, 0.85 x 0.64 x 0.61 m, 112 tris
- SM_FX_Debris_Hatch_01 - blown-off hatch, 0.81 x 0.70 x 0.12 m, 116 tris
- SM_FX_Debris_Pipe_01 - bent pipe, 1.02 x 0.35 x 0.46 m, 104 tris
- SM_FX_Debris_Plate_Bent_01 - bent armour plate, 1.14 x 0.82 x 0.30 m, 60 tris
- SM_FX_Debris_Plate_Bent_02 - bent armour plate, 0.89 x 0.60 x 0.28 m, 52 tris
- SM_FX_Debris_Plate_Bent_03 - long bent plate, 1.60 x 0.55 x 0.26 m, 72 tris
- SM_FX_Debris_Rotor_Tip_01 - broken rotor-blade tip, 1.67 x 0.45 x 0.11 m, 64 tris
- SM_FX_Debris_Strip_Torn_01 - torn metal strip, 1.07 x 0.16 x 0.29 m, 60 tris
- SM_FX_Debris_Strip_Torn_02 - torn metal strip, 0.73 x 0.28 x 0.35 m, 68 tris
- SM_FX_Debris_Strut_01 - broken strut, 1.25 x 0.23 x 0.38 m, 44 tris
- SM_FX_Debris_Track_Run_01 - broken run of track links, 0.66 x 0.63 x 0.18 m, 124 tris
- SM_FX_Debris_Tyre_Burning_01 - burning tyre (ember cracks), 1.10 x 0.35 x 1.07 m, 160 tris
- SM_FX_Debris_Wheel_Road_01 - road wheel, 0.24 x 0.75 x 0.75 m, 152 tris
Rubble (11):
- SM_FX_Rubble_Block_Clump_01 - block clump, 0.79 x 0.21 x 0.40 m, 96 tris
- SM_FX_Rubble_Brick_Clump_01 - brick clump, 0.67 x 0.14 x 0.23 m, 108 tris
- SM_FX_Rubble_Concrete_Rebar_01 - concrete chunk with rebar, 1.35 x 0.68 x 0.56 m, 64 tris
- SM_FX_Rubble_Concrete_Rebar_02 - concrete slab piece with rebar, 1.58 x 1.20 x 0.35 m, 92 tris
- SM_FX_Rubble_Concrete_Rebar_03 - small concrete chunk with rebar, 0.49 x 0.37 x 0.57 m, 48 tris
- SM_FX_Rubble_IBeam_Twisted_01 - twisted steel I-beam, 2.89 x 0.46 x 0.76 m, 116 tris
- SM_FX_Rubble_Pile_Large_01 - large rubble pile (LOD1 too), 9.27 x 7.12 x 2.33 m, 856 / 354 tris (LOD0 / LOD1)
- SM_FX_Rubble_Pile_Small_01 - small rubble pile (LOD1 too), 4.50 x 3.74 x 1.03 m, 342 / 160 tris (LOD0 / LOD1)
- SM_FX_Rubble_Roof_Corrugated_01 - crumpled corrugated roof sheet, 1.20 x 1.77 x 0.45 m, 152 tris
- SM_FX_Rubble_Roof_Corrugated_02 - crumpled corrugated roof sheet, 0.94 x 1.48 x 0.43 m, 140 tris
- SM_FX_Rubble_Wall_Slab_01 - broken wall slab (stands upright), 2.65 x 0.32 x 2.13 m, 124 tris
Wrecks (5):
- SM_FX_Wreck_Aircraft_Fragment_01 - crashed aircraft fuselage with a torn-off wing (LOD1 too), 7.19 x 5.33 x 1.90 m, 742 / 318 tris (LOD0 / LOD1)
- SM_FX_Wreck_Crate_Drum_Cluster_01 - burnt crates and drums (LOD1 too), 2.69 x 2.15 x 0.92 m, 494 / 264 tris (LOD0 / LOD1)
- SM_FX_Wreck_Heli_Tailboom_01 - helicopter tail-boom wreck (LOD1 too), 1.70 x 6.59 x 2.38 m, 408 / 228 tris (LOD0 / LOD1)
- SM_FX_Wreck_Tracked_Husk_01 - burnt-out tracked-vehicle husk (LOD1 too), 4.64 x 7.82 x 2.11 m, 856 / 528 tris (LOD0 / LOD1)
- SM_FX_Wreck_Wheeled_Husk_01 - burnt-out truck husk (LOD1 too), 4.81 x 7.29 x 2.49 m, 892 / 528 tris (LOD0 / LOD1)

HOW TO USE THE FLIPBOOKS
- Frames run left to right, top to bottom; frame 0 is top-left. Straight (not premultiplied) alpha, sRGB colour.
- Draw each effect on a camera-facing quad of quad_m metres; pivot_from_bottom / pivot_from_left in the JSON say where the ground or the burst centre sits on the quad. Frame = floor(time x fps); loops wrap with modulo frames.
- Every sheet's grid, frame count, fps, loop flag, quad size, pivot, blend mode and drift direction are in Textures/FX_Explosions_flipbooks.json, FX_SmokeFire_flipbooks.json and FX_MuzzleFlash_flipbooks.json. 'drift' says whether a random U flip is safe (explosions yes; smoke and dust have one wind direction).
- Push the quads a little towards the camera (or use soft particles) so the ground or the wreck under them does not cut them.
- Muzzle flashes: _Add = additive (black background, for an additive material), _Alpha = straight alpha (for engines without an additive pass, and where the smoke must show). The meshes are 3 crossed quads around the travel axis; origin = the muzzle (back-blast: the tube's rear opening), the flash travels along +Z in the file. UV0 = frame 0's cell (offset it per frame), UV1 = 0..1 per quad for engine flipbook nodes. glTF: unlit, alpha blend, double sided; FBX has a placeholder material.

HOW TO USE THE GROUND MARKS
- Every texture: _D = albedo (sRGB) + straight alpha, _N = tangent-space normal map, OpenGL convention (green = +V; flip green for DirectX / Unreal). 256 px per metre everywhere. Project top-down (decal projector or a quad just above the ground). Strips tile along V.
- Atlas decals hold several marks in cells (sizes and cells in Textures/FX_GroundMarks.json); the 90-degree turn tiles join the straight track tiles seamlessly.

MESHES
- Scale: 1 unit = 1 metre. FBX: Y-up, root at the origin with no rotation or scale; UCX_<name>_<NN> convex collision meshes in the LOD0 FBX of every debris, rubble and wreck mesh (the crater and muzzle meshes have none); glTF has no collision meshes.
- Origin: flying debris and loose rubble at the centre of mass (to throw them with physics); piles, wrecks and craters at ground level in the middle of the footprint.
- Debris, rubble and wrecks share one 1024 x 512 colour atlas (Textures/T_FX_Debris_Atlas_01.png, cells listed in T_FX_Debris_Atlas_01_cells.json); the crater meshes use their own opaque T_FX_Crater_*_Mesh_D.png. The glTF files link these textures as ../Textures/<file>, so keep the Textures and glTF folders side by side.
- Wrecks and rubble piles have a LOD1 (<name>_LOD1).

DEMO SCENE SCRIPT (Demo/)
- Demo/demo_scene.py builds one small battlefield in Blender with every effect, decal and mesh of this pack placed and timed the way a game would use them (cards, frame timing, decals, debris), and renders stills or an animation: blender -b --factory-startup --python Demo/demo_scene.py -- stills (or -- anim). Demo/groundmarks_scene.py is its helper; both need Blender (written for 5.2).
- It reads this pack's Textures and glTF folders from the folder above Demo/, so unpack every zip into the same folder first.
- Vehicles and buildings come from other Steelfront packs (Tanks & Armour, Light Vehicles, Air Defence Vehicles, Base Buildings), which are not included: set A at the top of Demo/groundmarks_scene.py to the folder that holds them and name their folders as in the script (or edit the names). Any model that is not found is skipped and the effects still show; the heavy tank the script uses is not part of a released Steelfront pack, so it is always skipped.

NAMING
- T_FX_<Effect>_<NN>_<cols>x<rows>.png = flipbook sheet (_Add / _Alpha for the muzzle flashes)
- T_FX_<Mark>_<NN>_D.png / _N.png = ground-mark decal (albedo + alpha / normal); _Mesh_D = opaque crater-mesh texture
- SM_FX_<Family>_<Name>_<NN>.fbx / .gltf = mesh; _LOD1 = lower detail; UCX_<name>_<NN> = collision mesh

DOWNLOAD FILES (all unpack into the same folder Steelfront_BattleFX_v1.0/)
- Steelfront_BattleFX_v1.0_Explosions_A.zip - explosion flipbook sheets and FX_Explosions_flipbooks.json; Explosion_Hit_Small_01_4x4, Explosion_Tank_01_8x8, Explosion_Vehicle_01_8x8, Explosion_Tank_02_8x8
- Steelfront_BattleFX_v1.0_Explosions_B.zip - explosion flipbook sheets and FX_Explosions_flipbooks.json; Explosion_Vehicle_02_8x8, Explosion_Large_01_8x8, Explosion_Airburst_01_8x8
- Steelfront_BattleFX_v1.0_Smoke_Fire_A.zip - smoke, fire, dust and trail flipbook sheets and FX_SmokeFire_flipbooks.json; Smoke_Screen_Loop_01_8x8, Dust_Puff_01_8x4, Trail_Missile_Puff_01_8x4, Smoke_Gun_Wisp_01_8x4, Fire_Wreck_Loop_01_8x4, Dust_Kickup_Loop_01_8x4, Smoke_Wreck_Smoulder_Loop_01_8x8
- Steelfront_BattleFX_v1.0_Smoke_Fire_B.zip - smoke, fire, dust and trail flipbook sheets and FX_SmokeFire_flipbooks.json; Fire_Fuel_Loop_01_8x8, Smoke_Wreck_Loop_01_8x8, Fire_Wreck_Large_Loop_01_8x4
- Steelfront_BattleFX_v1.0_Muzzle_Flashes.zip - muzzle-flash sheets (_Add and _Alpha), the crossed-card meshes (FBX + glTF) and FX_MuzzleFlash_flipbooks.json
- Steelfront_BattleFX_v1.0_Ground_Marks_A.zip - ground-mark decals (_D albedo + alpha, _N normal) and FX_GroundMarks.json; Crater_Small_Atlas_01_2x2, Crater_Medium_01, Crater_Medium_02, Crater_Old_01, Scorch_Round_01
- Steelfront_BattleFX_v1.0_Ground_Marks_B.zip - ground-mark decals (_D albedo + alpha, _N normal) and FX_GroundMarks.json; Crater_Large_01, Scorch_Directional_02
- Steelfront_BattleFX_v1.0_Ground_Marks_C.zip - ground-mark decals (_D albedo + alpha, _N normal) and FX_GroundMarks.json; Scorch_Round_02, Scorch_Large_01, Scorch_Directional_01
- Steelfront_BattleFX_v1.0_Ground_Marks_D.zip - ground-mark decals (_D albedo + alpha, _N normal) and FX_GroundMarks.json; Scorch_Backblast_01, Pocks_Atlas_01_4x4, Stain_Oil_01, Track_Tank_Straight_01
- Steelfront_BattleFX_v1.0_Ground_Marks_E.zip - ground-mark decals (_D albedo + alpha, _N normal) and FX_GroundMarks.json; Track_Tank_Turn_01, Track_Tyre_Straight_01, Track_Tyre_Turn_01
- Steelfront_BattleFX_v1.0_Meshes.zip - crater, debris, rubble and wreck meshes (FBX with UCX collision + glTF) with the debris atlas, its cell list and the crater mesh textures
- Steelfront_BattleFX_v1.0_Demo_Script.zip - the demo scene script for Blender (Demo/demo_scene.py + its helper Demo/groundmarks_scene.py)

Licence: see LICENSE.txt. Credit is appreciated but not required.
