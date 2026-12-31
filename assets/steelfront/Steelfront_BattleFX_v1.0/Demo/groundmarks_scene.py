"""Group 4 in Blender: crater meshes (export) and in-use renders. One Blender at a time:
  blender -b --factory-startup --python groundmarks_scene.py -- export     -> FBX\\ + glTF\\ SM_FX_Crater_*_01
  blender -b --factory-startup --python groundmarks_scene.py -- tracks     -> _tmp\\g4\\inuse_tracks.png
  blender -b --factory-startup --python groundmarks_scene.py -- base       -> _tmp\\g4\\inuse_base.png
  blender -b --factory-startup --python groundmarks_scene.py -- closeup    -> _tmp\\g4\\inuse_closeup.png
The vehicle / building FBX files are only READ (imported into an empty scene; nothing is written back).
Decals in the renders = textured planes 4 - 12 mm above the ground (Cycles has no depth buffer; in an engine use a
decal projector). Crater meshes are real geometry sitting on the flat ground.
"""
import bpy, bmesh, math, sys, json, random
from pathlib import Path
from mathutils import Vector, Matrix

HERE = Path(__file__).resolve().parent; PACK = HERE.parent
sys.path.insert(0, str(HERE))
A = Path(r'D:\BLENDER\ASSETS')
TEX = PACK / 'Textures'
RC = 16 / math.pi

# crater meshes: name, mesh radius, bowl (rim) radius, rim height, segments, decal (texture, size m, centre in it)
CRATERS = {
    'Small': ('SM_FX_Crater_Small_01', 0.80, 0.42, 0.15, 12, ('Crater_Small_Atlas_01_2x2', 4.0, (-1.0, 1.0))),
    'Medium': ('SM_FX_Crater_Medium_01', 1.65, 1.00, 0.35, 20, ('Crater_Medium_01', 4.0, (0.0, 0.0))),
    'Large': ('SM_FX_Crater_Large_01', 3.30, 2.10, 0.60, 28, ('Crater_Large_01', 8.0, (0.0, 0.0))),
}
FLOOR = 0.04      # bowl floor above the ground
SINK = -0.05      # outer edge below the ground


def crater_mesh(key, seed=11):
    name, Rm, Rb, rim, seg, (tex, size, (cx, cy)) = CRATERS[key]
    rnd = random.Random(seed)
    ph = [rnd.uniform(0, 6.283) for _ in range(4)]
    def wob(t): return 1 + 0.05 * math.sin(2 * t + ph[0]) + 0.035 * math.sin(3 * t + ph[1]) + 0.02 * math.sin(5 * t + ph[2])
    # ring radii (fraction of Rb up to the rim, then out to Rm) and heights
    rings = [(0.45, None), (0.78, None), (1.0, None), (None, 0.35), (None, 0.7), (None, 1.0)]
    me = bpy.data.meshes.new(name); bm = bmesh.new()
    uv = bm.loops.layers.uv.new('UVMap')
    centre = bm.verts.new((0, 0, FLOOR))
    vring = []
    for fr, to in rings:
        row = []
        for i in range(seg):
            t = 2 * math.pi * i / seg; w = wob(t)
            if fr is not None:
                r = Rb * fr * w; z = FLOOR + (rim - FLOOR) * fr ** 2.4
            else:
                r = (Rb + (Rm - Rb) * to) * (w if to < 1 else 1.0); z = SINK + (rim - SINK) * (1 - to) ** 1.7
            if fr == 1.0: z += rnd.uniform(-0.15, 0.1) * rim
            row.append(bm.verts.new((r * math.cos(t), r * math.sin(t), z)))
        vring.append(row)
    faces = []
    for i in range(seg):
        faces.append(bm.faces.new((centre, vring[0][i], vring[0][(i + 1) % seg])))
    for a, b in zip(vring[:-1], vring[1:]):
        for i in range(seg):
            faces.append(bm.faces.new((a[i], b[i], b[(i + 1) % seg], a[(i + 1) % seg])))
    for f in faces:
        for lp in f.loops:
            co = lp.vert.co
            lp[uv].uv = ((co.x + cx + size / 2) / size, (co.y + cy + size / 2) / size)
    bm.normal_update(); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    return o, tex


def mat_decal(tex, rough=0.95, normal=True, alpha=True, vrep=1.0, cell=None):
    m = bpy.data.materials.new(f'M_{tex}_{random.random():.5f}'); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    uv = nt.nodes.new('ShaderNodeUVMap'); uv.uv_map = 'UVMap'
    mp = nt.nodes.new('ShaderNodeMapping'); nt.links.new(uv.outputs['UV'], mp.inputs['Vector'])
    if cell:      # (cols, rows, col, row from the top)
        cols, rows, c, r = cell
        mp.inputs['Scale'].default_value = (1 / cols, 1 / rows, 1); mp.inputs['Location'].default_value = (c / cols, 1 - (r + 1) / rows, 0)
    else:
        mp.inputs['Scale'].default_value = (1, vrep, 1)
    im = nt.nodes.new('ShaderNodeTexImage'); img = bpy.data.images.load(str(TEX / f'T_FX_{tex}_D.png'), check_existing=True)
    img.alpha_mode = 'STRAIGHT'; im.image = img; im.extension = 'REPEAT' if vrep != 1.0 else 'EXTEND'
    nt.links.new(mp.outputs['Vector'], im.inputs['Vector'])
    nt.links.new(im.outputs['Color'], b.inputs['Base Color'])
    if alpha: nt.links.new(im.outputs['Alpha'], b.inputs['Alpha'])
    b.inputs['Roughness'].default_value = rough
    try: b.inputs['Specular IOR Level'].default_value = 0.3 if rough > 0.5 else 0.6
    except Exception: pass
    if normal:
        nm = nt.nodes.new('ShaderNodeTexImage'); ni = bpy.data.images.load(str(TEX / f'T_FX_{tex}_N.png'), check_existing=True)
        ni.colorspace_settings.name = 'Non-Color'; nm.image = ni; nm.extension = im.extension
        nt.links.new(mp.outputs['Vector'], nm.inputs['Vector'])
        nn = nt.nodes.new('ShaderNodeNormalMap'); nn.uv_map = 'UVMap'
        nt.links.new(nm.outputs['Color'], nn.inputs['Color']); nt.links.new(nn.outputs['Normal'], b.inputs['Normal'])
    return m


_Z = [0.004]


def decal(tex, w, h, loc, rot=0.0, vrep=1.0, cell=None, rough=0.95):
    """Textured plane w x h m centred at loc (x, y), local +V = rotated +Y. Stacked a little above the last one."""
    me = bpy.data.meshes.new(tex); bm = bmesh.new(); uv = bm.loops.layers.uv.new('UVMap')
    vs = [bm.verts.new((x, y, 0)) for x, y in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]
    f = bm.faces.new(vs)
    for lp, (u, v) in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))): lp[uv].uv = (u, v)
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(tex, me); bpy.context.scene.collection.objects.link(o)
    _Z[0] += 0.0008
    o.location = (loc[0], loc[1], _Z[0]); o.rotation_euler = (0, 0, math.radians(rot))
    o.data.materials.append(mat_decal(tex, rough=rough, vrep=vrep, cell=cell))
    o.visible_shadow = False
    return o


def render_setup(res=(1800, 1100), samples=64):
    sc = bpy.context.scene; sc.render.engine = 'CYCLES'
    try:
        cp = bpy.context.preferences.addons['cycles'].preferences
        cp.compute_device_type = 'OPTIX'; cp.get_devices()
        for d in cp.devices: d.use = d.type in ('OPTIX', 'CUDA')
        sc.cycles.device = 'GPU'
    except Exception as e: print(e)
    sc.cycles.samples = samples; sc.cycles.use_denoising = True
    sc.cycles.transparent_max_bounces = 32
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.view_settings.view_transform = 'Standard'
    w = bpy.data.worlds.new('W'); sc.world = w; w.use_nodes = True
    bg = w.node_tree.nodes['Background']; bg.inputs[0].default_value = (0.62, 0.70, 0.82, 1); bg.inputs[1].default_value = 0.8
    sun = bpy.data.lights.new('Sun', 'SUN'); sun.energy = 3.6; sun.angle = math.radians(2)
    so = bpy.data.objects.new('Sun', sun); sc.collection.objects.link(so)
    L = Vector((-0.5, 0.45, 0.74)).normalized(); so.rotation_euler = (-L).to_track_quat('-Z', 'Y').to_euler()


def ground():
    gm = bpy.data.meshes.new('G'); bm = bmesh.new(); bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=300)
    bm.to_mesh(gm); bm.free()
    go = bpy.data.objects.new('Ground', gm); bpy.context.scene.collection.objects.link(go)
    m = bpy.data.materials.new('Ground'); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); b.inputs['Roughness'].default_value = 1.0
    tc = nt.nodes.new('ShaderNodeTexCoord')
    nz = nt.nodes.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 0.09; nz.inputs['Detail'].default_value = 8
    nt.links.new(tc.outputs['Object'], nz.inputs['Vector'])
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].position = 0.40; ramp.color_ramp.elements[0].color = (0.13, 0.16, 0.06, 1)   # dry grass
    ramp.color_ramp.elements[1].position = 0.66; ramp.color_ramp.elements[1].color = (0.27, 0.22, 0.14, 1)   # dusty soil
    nt.links.new(nz.outputs['Fac'], ramp.inputs['Fac']); nt.links.new(ramp.outputs['Color'], b.inputs['Base Color'])
    gm.materials.append(m)


def import_read_only(fbx, tex, loc=(0, 0, 0), rot=0.0):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=str(fbx))                       # READ ONLY
    names = [o.name for o in bpy.data.objects if o not in before]
    for nm in [n for n in names if n.startswith('UCX_')]: bpy.data.objects.remove(bpy.data.objects[nm])
    new = [bpy.data.objects[n] for n in names if n in bpy.data.objects]
    img = bpy.data.images.load(str(tex), check_existing=True)
    for o in new:
        for s in getattr(o, 'material_slots', []):
            if s.material and s.material.node_tree:
                for n in s.material.node_tree.nodes:
                    if n.type == 'TEX_IMAGE': n.image = img
    roots = [o for o in new if o.parent is None]
    for o in roots:
        o.matrix_world = Matrix.Translation(Vector(loc)) @ Matrix.Rotation(math.radians(rot), 4, 'Z') @ o.matrix_world
    bpy.context.view_layer.update()
    return new


def camera(target, az, el, osc):
    sc = bpy.context.scene
    cam = bpy.data.cameras.new('C'); cam.type = 'ORTHO'; cam.ortho_scale = osc; cam.clip_end = 1000
    co = bpy.data.objects.new('C', cam); sc.collection.objects.link(co); sc.camera = co
    a, e = math.radians(az), math.radians(el); t = Vector(target)
    co.location = t + Vector((math.cos(a) * math.cos(e), math.sin(a) * math.cos(e), math.sin(e))) * 150
    co.rotation_euler = (t - co.location).to_track_quat('-Z', 'Y').to_euler()


def crater_placed(key, loc, rot=0.0, with_decal=True):
    o, tex = crater_mesh(key)
    o.location = (loc[0], loc[1], 0); o.rotation_euler = (0, 0, math.radians(rot))
    name, Rm, Rb, rim, seg, (tx, size, (cx, cy)) = CRATERS[key]
    m = mat_decal(tx + '_Mesh', normal=False, alpha=False); o.data.materials.append(m)
    if with_decal:
        if key == 'Small':
            decal(tx, 2.0, 2.0, loc, rot, cell=(2, 2, 0, 0))
        else:
            decal(tx, size, size, loc, rot)
    return o


def track_path(kind, origin_x, end_y):
    """Straight strip ending at end_y (vehicle front contact), 16 m long, travel -Y; a right turn before it
    (vehicle came from -X heading +X, turned right to -Y)."""
    straight, turn, L = {'tank': ('Track_Tank_Straight_01', 'Track_Tank_Turn_01', 8.0),
                         'tyre': ('Track_Tyre_Straight_01', 'Track_Tyre_Turn_01', 4.0)}[kind]
    y0 = end_y + 16.0
    decal(straight, 4.0, 16.0, (origin_x, (y0 + end_y) / 2), rot=180, vrep=16.0 / L)
    # turn tile: local +U -> world -Y, local +V -> world +X ; exit (8, RC) local = (origin_x, y0)
    P0 = Vector((origin_x - RC, y0 + 8.0))
    c = P0 + Vector((4.0, -4.0))
    decal(turn, 8.0, 8.0, (c.x, c.y), rot=-90)


def scene_tracks():
    bpy.ops.wm.read_factory_settings(use_empty=True); render_setup(); ground()
    import_read_only(A / 'Pack01_Tanks_Armour/FBX/SM_Veh_Tank_Heavy_01.fbx', A / 'Pack01_Tanks_Armour/Textures/T_Armour_Woodland.png')
    track_path('tank', 0.0, -2.76)
    import_read_only(A / 'Pack02_Light_Vehicles/FBX/SM_Veh_Utility_4x4_01.fbx', A / 'Pack02_Light_Vehicles/Textures/T_LightVeh_Woodland.png',
                     loc=(13.0, 0, 0))
    track_path('tyre', 13.0, -2.04)
    decal('Scorch_Directional_01', 4, 4, (-9.0, -6.0), rot=20)
    decal('Pocks_Atlas_01_4x4', 1, 1, (6.5, -6.5), cell=(4, 4, 0, 2))
    decal('Pocks_Atlas_01_4x4', 1, 1, (7.4, -7.3), cell=(4, 4, 1, 0))
    camera((3.0, 5.0, 0), az=-35, el=52, osc=42)
    out(f'inuse_tracks')


def scene_base():
    bpy.ops.wm.read_factory_settings(use_empty=True); render_setup(); ground()
    import_read_only(A / 'Pack10_Base_Buildings/FBX/SM_Bld_Barracks_A_01.fbx', A / 'Pack10_Base_Buildings/Textures/T_Base_Woodland.png')
    import_read_only(A / 'Pack01_Tanks_Armour/FBX/SM_Veh_Tank_Heavy_01_Destroyed.fbx', A / 'Pack01_Tanks_Armour/Textures/T_Armour_Burnt.png',
                     loc=(-15.0, -12.0, 0), rot=35)
    decal('Scorch_Large_01', 8, 8, (-13.0, -10.5), rot=10)
    decal('Stain_Oil_01', 4, 4, (-10.6, -16.2), rot=35)
    crater_placed('Large', (13.0, -6.0), rot=20)
    crater_placed('Medium', (-12.0, 7.0), rot=70)
    decal('Crater_Medium_02', 4, 4, (2.0, -11.5), rot=140)
    decal('Crater_Old_01', 4, 4, (14.0, 9.0), rot=10)
    decal('Crater_Small_Atlas_01_2x2', 2, 2, (-4.0, -9.0), cell=(2, 2, 1, 0))
    decal('Crater_Small_Atlas_01_2x2', 2, 2, (8.5, -12.0), cell=(2, 2, 1, 1))
    crater_placed('Small', (6.0, -9.0), rot=40)
    decal('Scorch_Round_01', 4, 4, (-7.5, 0.5))
    decal('Scorch_Round_02', 4, 4, (8.5, 1.0), rot=60)
    decal('Scorch_Directional_02', 4, 4, (-2.0, 9.5), rot=-30)
    decal('Scorch_Backblast_01', 8, 4, (-20.0, 4.0), rot=180)
    for i, (x, y, c) in enumerate(((6.8, 6.6, (4, 4, 0, 2)), (7.6, 7.4, (4, 4, 1, 2)), (-6.7, -6.8, (4, 4, 2, 0)),
                                   (-1.0, -7.0, (4, 4, 0, 3)), (3.0, -7.2, (4, 4, 3, 0)))):
        decal('Pocks_Atlas_01_4x4', 1, 1, (x, y), rot=i * 40, cell=c)
    camera((-2.0, -2.0, 0), az=-40, el=50, osc=46)
    out('inuse_base')


def scene_closeup():
    bpy.ops.wm.read_factory_settings(use_empty=True); render_setup(res=(1800, 900)); ground()
    crater_placed('Large', (0.0, 0.0), rot=0)
    crater_placed('Medium', (6.0, -3.5), rot=50)
    crater_placed('Small', (3.6, 3.0), rot=0)
    decal('Crater_Medium_01', 4, 4, (-6.5, -4.0), rot=30)          # decal only, for comparison
    import_read_only(A / 'Pack02_Light_Vehicles/FBX/SM_Veh_Utility_4x4_01.fbx', A / 'Pack02_Light_Vehicles/Textures/T_LightVeh_Woodland.png',
                     loc=(-6.0, 4.0, 0), rot=60)
    camera((0.0, 0.0, 0), az=-60, el=28, osc=21)
    out('inuse_closeup')


def out(name):
    d = PACK / '_tmp' / 'g4'; d.mkdir(parents=True, exist_ok=True)
    bpy.context.scene.render.filepath = str(d / f'{name}.png')
    bpy.ops.render.render(write_still=True)
    print('RENDERED', name, flush=True)


def export_all():
    import exporter_fx as EX
    rep = {}
    for key in CRATERS:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        o, tex = crater_mesh(key)
        m = bpy.data.materials.new('M_' + CRATERS[key][0][3:]); m.use_nodes = True
        o.data.materials.append(m)
        name = o.name
        EX.export_fbx([o], PACK / 'FBX' / f'{name}.fbx')
        EX.export_gltf([o], PACK / 'glTF' / f'{name}.gltf')
        zs = [v.co.z for v in o.data.vertices]
        rep[name] = dict(verts=len(o.data.vertices), tris=sum(len(p.vertices) - 2 for p in o.data.polygons),
                         z_min=round(min(zs), 3), z_max=round(max(zs), 3), texture=f'T_FX_{tex}_D.png',
                         fbx=EX.fbx_raw(PACK / 'FBX' / f'{name}.fbx', [name]))
    print('EXPORT_REPORT', json.dumps(rep))
    (PACK / '_tmp' / 'g4').mkdir(parents=True, exist_ok=True)
    (PACK / '_tmp' / 'g4' / 'export_report.json').write_text(json.dumps(rep, indent=1))


if __name__ == '__main__':
    argv = sys.argv[sys.argv.index('--') + 1:]
    for a in argv:
        {'export': export_all, 'tracks': scene_tracks, 'base': scene_base, 'closeup': scene_closeup}[a]()
