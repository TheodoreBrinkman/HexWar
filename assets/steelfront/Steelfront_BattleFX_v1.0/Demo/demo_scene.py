"""Pack21 Battle FX - group 6 DEMO SCENE: the whole pack in use on one small battlefield (Blender, Cycles).

  blender -b --factory-startup --python demo_scene.py -- stills [names] [++res W H] [++samples N] [++out DIR]
  blender -b --factory-startup --python demo_scene.py -- anim [++res W H] [++samples N] [++frames A B] [++out DIR]
  blender -b --factory-startup --python demo_scene.py -- coverage          (prints the effect -> place table, no render)
  blender -b --factory-startup --python demo_scene.py -- save              (writes the built scene to <out>/FX_Demo.blend)
Still names: rts_a, rts_b, wrecks, base, strike (default: all). Output default: ..\\_tmp\\g6\\<name>.png / anim\\f_###.png

How the effects are set up (the same way a game engine would use them):
- Flipbook sheets (explosions, smoke, fire, dust, trail puffs) -> camera-facing cards, size = quad_m, pivot = the
  sheet's pivot_from_bottom / pivot_from_left (all read from the shipped Textures\\FX_*_flipbooks.json). Unlit:
  colour = texture, coverage = straight alpha. Each card is pushed towards the camera along the view direction
  (ortho camera: this does not move it on screen) just far enough that the ground / the wreck under it does not cut
  it - the same job as an engine's "camera offset" or soft particles.
- Muzzle flashes -> the shipped crossed-card meshes glTF\\SM_FX_Muzzle_*.gltf at the real barrel tips (found from the
  barrel mesh), UV0 offset by the frame's cell. _Add sheets for MG / autocannon, _Alpha for tank gun / back-blast.
- Ground marks -> textured planes a few mm above the ground (_D + _N), crater meshes glTF\\SM_FX_Crater_*_01 with
  their decal underneath. Debris / rubble / wrecks -> glTF\\SM_FX_Debris_* / Rubble_* / Wreck_*.
- Vehicles and buildings are the sister packs' FBX, imported READ ONLY (nothing is written to those packs). If a
  sister pack is missing, that model is skipped and the effects still show.
- One timeline (seconds) drives everything: each one-shot has a start time, each loop a random start frame; the
  stills are single moments of the same 64-frame animation (24 fps), so a still is a true frame of the sequence.
"""
import bpy, bmesh, math, sys, json, random
from pathlib import Path
from mathutils import Vector, Matrix, Euler

HERE = Path(__file__).resolve().parent; PACK = HERE.parent
sys.path.insert(0, str(HERE))
import groundmarks_scene as GS          # ground, decal planes, read-only FBX import, render setup (group 4)

A = PACK.parent                          # the asset library root (sister packs live next to Pack21)
TEX = PACK / 'Textures'
FPS = 24.0
G = 9.81
rnd = random.Random(2106)
LOOP = None              # seconds: when set (store hero loop), every one-shot repeats with this period
T_END = 2.67             # last time the timeline is shown (track strips are made long enough for it)
MED_WRECKED = False      # store loop: the medium tank is the destroyed model all the time (no swap back at the seam)
HIDE = set()             # sheet / muzzle keys / light tags hidden on purpose (store 'aftermath' still)
TANK_V, CAR_V = 3.0, 5.0 # driving speeds (m/s) of the heavy tank and the 4x4


def mod(a):
    return a % LOOP if LOOP else a

# ------------------------------------------------------------------ sheet table from the shipped JSONs
SHEETS = {}


def load_sheets():
    for fn in ('FX_Explosions_flipbooks.json', 'FX_SmokeFire_flipbooks.json'):
        for k, v in json.loads((TEX / fn).read_text()).items():
            if not isinstance(v, dict) or 'cols' not in v: continue
            f = k if k.endswith('.png') else k + '.png'
            short = f[5:].rsplit('_', 1)[0]                      # T_FX_Smoke_Wreck_Loop_01_8x8.png -> Smoke_Wreck_Loop_01
            SHEETS[short] = dict(file=TEX / f, cols=v['cols'], rows=v['rows'], frames=v['frames'], fps=v['fps'],
                                 loop=bool(v.get('loop')), quad=v['quad_m'], pb=v['pivot_from_bottom'],
                                 pl=v.get('pivot_from_left', 0.5))
    for k, v in json.loads((TEX / 'FX_MuzzleFlash_flipbooks.json').read_text()).items():
        if not isinstance(v, dict) or 'cols' not in v: continue
        SHEETS[k[3:]] = dict(file={ver: TEX / f"T_{k}_{v['cols']}x{v['rows']}_{ver}.png" for ver in ('Add', 'Alpha')},
                             cols=v['cols'], rows=v['rows'], frames=v['frames'], fps=v['fps'], loop=False,
                             quad=v['quad_m'], pb=0.5, pl=v['pivot_from_left'])


USED = {}                                # coverage: asset -> list of places


def used(asset, where):
    USED.setdefault(asset, []).append(where)


# ------------------------------------------------------------------ materials
def flip_material(img_path, cols, rows, add=False, strength=1.0, uvname='UVMap'):
    m = bpy.data.materials.new(f'M_{Path(img_path).stem}'); m.use_nodes = True; nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    uv = nt.nodes.new('ShaderNodeUVMap'); uv.uv_map = uvname
    mp = nt.nodes.new('ShaderNodeMapping'); mp.name = 'FRAME'
    nt.links.new(uv.outputs['UV'], mp.inputs['Vector'])
    im = nt.nodes.new('ShaderNodeTexImage'); im.extension = 'EXTEND'
    img = bpy.data.images.load(str(img_path), check_existing=True); img.alpha_mode = 'STRAIGHT'; im.image = img
    nt.links.new(mp.outputs['Vector'], im.inputs['Vector'])
    em = nt.nodes.new('ShaderNodeEmission'); em.inputs['Strength'].default_value = strength
    nt.links.new(im.outputs['Color'], em.inputs['Color'])
    tr = nt.nodes.new('ShaderNodeBsdfTransparent')
    if add:
        sh = nt.nodes.new('ShaderNodeAddShader'); nt.links.new(em.outputs[0], sh.inputs[0]); nt.links.new(tr.outputs[0], sh.inputs[1])
    else:
        sh = nt.nodes.new('ShaderNodeMixShader'); nt.links.new(im.outputs['Alpha'], sh.inputs[0])
        nt.links.new(tr.outputs[0], sh.inputs[1]); nt.links.new(em.outputs[0], sh.inputs[2])
    nt.links.new(sh.outputs[0], out.inputs['Surface'])
    try: m.surface_render_method = 'BLENDED'
    except Exception: pass
    return m


def fx_only(o):
    """Effect geometry is seen by the camera only: it does not light, shadow or reflect into the scene."""
    for a in ('visible_diffuse', 'visible_glossy', 'visible_transmission', 'visible_volume_scatter', 'visible_shadow'):
        setattr(o, a, False)


# ------------------------------------------------------------------ timeline objects
class Anchor:
    """A world point, optionally attached to an object (moves with it)."""
    def __init__(self, p, obj=None):
        self.obj = obj
        self.p = Vector(p) if obj is None else obj.matrix_world.inverted() @ Vector(p)

    def world(self):
        return self.p.copy() if self.obj is None else self.obj.matrix_world @ self.p


CARDS = []


class Card:
    """Camera-facing flipbook card. t0 = time (s) of frame 0 for one-shots; loops use a start frame.
    period / variants: repeat a one-shot (MG bursts) every 'period' s cycling through variant offsets."""
    def __init__(self, sheet, anchor, t0=0.0, scale=1.0, flip=False, extra=0.0, spin=0.0, strength=1.0,
                 start=None, where='', period=None, nplay=None, variants=(0,), window=None):
        S = SHEETS[sheet]; self.S = S; self.sheet = sheet
        self.window = window             # (t_from, t_to): only shown inside this time window (e.g. fire on a new wreck)
        self.anchor = anchor if isinstance(anchor, Anchor) else Anchor(anchor)
        self.t0 = t0; self.scale = scale; self.extra = extra; self.spin = spin
        self.start = rnd.randrange(S['frames']) if start is None else start
        self.period = period; self.nplay = nplay or S['frames']; self.variants = variants
        Q = S['quad'] * scale; pl, pb = S['pl'], S['pb']
        if flip: pl = 1 - pl
        me = bpy.data.meshes.new('FXCard_' + sheet); bm = bmesh.new(); uv = bm.loops.layers.uv.new('UVMap')
        vs = [bm.verts.new(((u - pl) * Q, (v - pb) * Q, 0)) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))]
        f = bm.faces.new(vs)
        for lp, (u, v) in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))): lp[uv].uv = ((1 - u) if flip else u, v)
        bm.to_mesh(me); bm.free()
        self.o = bpy.data.objects.new('FX_' + sheet, me); bpy.context.scene.collection.objects.link(self.o)
        self.o.data.materials.append(flip_material(S['file'], S['cols'], S['rows'], strength=strength))
        fx_only(self.o)
        self.mp = self.o.data.materials[0].node_tree.nodes['FRAME']
        self.mp.inputs['Scale'].default_value = (1 / S['cols'], 1 / S['rows'], 1)
        self.Q = Q; self.pb = pb
        CARDS.append(self); used(sheet, where)

    def frame_at(self, t):
        S = self.S
        w = getattr(self, 'window', None)
        if w and not (w[0] <= t < w[1]): return None
        if S['loop']:
            return int(math.floor(self.start + t * S['fps'] + 1e-6)) % S['frames']
        if self.period:
            a = mod(t - self.t0)
            k = math.floor(a / self.period + 1e-9)
            if k < 0: return None
            fl = int(math.floor((a - k * self.period) * S['fps'] + 1e-6))
            return self.variants[k % len(self.variants)] + fl if fl < self.nplay else None
        fl = int(math.floor(mod(t - self.t0) * S['fps'] + 1e-6))
        return fl if 0 <= fl < S['frames'] else None

    def update(self, t, cam):
        fr = None if self.sheet in HIDE else self.frame_at(t)
        self.o.hide_render = fr is None
        if fr is None: return
        c, r = fr % self.S['cols'], fr // self.S['cols']
        self.mp.inputs['Location'].default_value = (c / self.S['cols'], 1 - (r + 1) / self.S['rows'], 0)
        R = cam.matrix_world.to_3x3(); tocam = R @ Vector((0, 0, 1))
        pa = self.anchor.world(); k = 1.0
        persp = cam.data.type == 'PERSP'
        if persp:                        # perspective: push along the ray to the camera, shrink to keep the screen size
            tocam = cam.matrix_world.translation - pa; dist = tocam.length; tocam.normalize()
        el = max(math.asin(max(min(tocam.z, 1), -1)), math.radians(10))
        # move along the view direction until the bottom edge clears the ground: the edge sits pb Q cos(el)
        # below the anchor, each metre towards the camera lifts it by sin(el)
        off = (self.pb * self.Q * math.cos(el) + 0.25) / max(math.sin(el), 0.17) + self.extra
        if persp:
            off = min(off, dist * 0.6); k = (dist - off) / dist
        rot = R.to_4x4() @ Matrix.Rotation(self.spin, 4, 'Z') @ Matrix.Scale(k, 4)
        self.o.matrix_world = Matrix.Translation(pa + tocam * off) @ rot


MESHFX = []


class MeshFX:
    """Shipped crossed-card muzzle mesh at a barrel tip; frame from the timeline (one-shot or repeated bursts)."""
    def __init__(self, key, ver, barrel, rear=False, t0=0.0, period=None, nplay=None, variants=(0,), where='', window=None):
        S = SHEETS[key]; self.S = S; self.window = window; self.key = key
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(PACK / 'glTF' / f'SM_FX_{key}.gltf'))
        o = [x for x in bpy.data.objects if x not in before and x.type == 'MESH'][0]
        if key == 'Muzzle_Backblast_01':
            # muzzle handover: the ground skirt is only right on the vertical plane; the 60 / 120 deg planes show it
            # as slanted streaks, so a clean setup uses the vertical plane only (the plane whose normal is horizontal)
            bm = bmesh.new(); bm.from_mesh(o.data)
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if abs(f.normal.z) > 0.3], context='FACES')
            bm.to_mesh(o.data); bm.free()
        o.data.materials.clear()
        o.data.materials.append(flip_material(S['file'][ver], S['cols'], S['rows'], add=(ver == 'Add'),
                                              uvname=o.data.uv_layers[0].name))
        fx_only(o)
        self.mp = o.data.materials[0].node_tree.nodes['FRAME']
        p, d = barrel_tip(barrel, rear)
        o.matrix_world = Matrix.Translation(p) @ (-d).to_track_quat('Y', 'Z').to_matrix().to_4x4()
        o.parent = barrel; o.matrix_parent_inverse = barrel.matrix_world.inverted()
        self.o = o; self.t0 = t0; self.period = period; self.nplay = nplay or S['frames']; self.variants = variants
        self.tip = (p, d)
        MESHFX.append(self); used(key + '_' + ver, where)
        print('TIP', key, [round(x, 2) for x in p], [round(x, 2) for x in d])

    frame_at = Card.frame_at

    def update(self, t, cam):
        fr = None if self.key in HIDE else self.frame_at(t)
        self.o.hide_render = fr is None
        if fr is None: return
        c, r = fr % self.S['cols'], fr // self.S['cols']
        self.mp.inputs['Location'].default_value = (c / self.S['cols'], -r / self.S['rows'], 0)


LIGHTS = []


class FXLight:
    """Point light: kind 'fire' (flicker, always on) or 'flash' (peak at t0, decays with tau)."""
    def __init__(self, p, power, colour=(1.0, 0.55, 0.22), kind='fire', t0=0.0, tau=0.3, life=2.0, radius=0.6, window=None, tag=''):
        L = bpy.data.lights.new('FXL', 'POINT'); L.color = colour; L.shadow_soft_size = radius
        self.window = window; self.tag = tag
        self.o = bpy.data.objects.new('FXL', L); bpy.context.scene.collection.objects.link(self.o)
        self.anchor = p if isinstance(p, Anchor) else Anchor(p)
        self.power, self.kind, self.t0, self.tau, self.life = power, kind, t0, tau, life
        self.ph = [rnd.uniform(0, 6.283) for _ in range(3)]
        LIGHTS.append(self)

    def update(self, t, cam):
        self.o.location = self.anchor.world()
        w = getattr(self, 'window', None)
        if (w and not (w[0] <= t < w[1])) or self.tag in HIDE:
            e = 0.0
        elif self.kind == 'fire':
            # 3.0 / 7.25 Hz: whole cycles in a 4 s store loop
            f = 1 + 0.18 * math.sin(2 * math.pi * 3.0 * t + self.ph[0]) + 0.12 * math.sin(2 * math.pi * 7.25 * t + self.ph[1])
            e = self.power * f
        else:
            a = mod(t - self.t0)
            e = self.power * math.exp(-a / self.tau) if 0 <= a < self.life else 0.0
        self.o.data.energy = e
        self.o.hide_render = e <= 0


MOVERS = []
MIS = []
FWD = {}                                 # vehicle root name -> world forward (from the heading it was placed with)


class Ballistic:
    """A debris mesh thrown by an explosion at t0: hidden before, flies, spins, lands and stops (dust puff)."""
    def __init__(self, obj, p0, v, w, t0, rest_z):
        self.o, self.p0, self.v, self.w, self.t0, self.rz = obj, Vector(p0), Vector(v), Vector(w), t0, rest_z
        self.r0 = obj.rotation_euler.copy()
        # landing time: p0.z + vz t - g t^2 / 2 = rest_z
        a, b, c = -G / 2, self.v.z, self.p0.z - rest_z
        self.tl = (-b - math.sqrt(b * b - 4 * a * c)) / (2 * a)
        MOVERS.append(self)

    def land_point(self):
        return self.p0 + self.v * self.tl + Vector((0, 0, -G / 2 * self.tl * self.tl))

    def update(self, t, cam):
        a = mod(t - self.t0)
        self.o.hide_render = a < 0
        if a < 0: return
        a = min(a, self.tl)
        self.o.location = self.p0 + self.v * a + Vector((0, 0, -G / 2 * a * a))
        self.o.rotation_euler = Euler((self.r0.x + self.w.x * a, self.r0.y + self.w.y * a, self.r0.z + self.w.z * a))


class Driver:
    """Moves a vehicle root along a straight line: at time t_ref it is at its layout position."""
    def __init__(self, root, vel, t_ref, mask=None):
        self.o, self.vel, self.tr, self.p = root, Vector(vel), t_ref, root.location.copy()
        self.mask = mask                 # (value node, strip start point, strip direction, front offset)
        MOVERS.append(self)

    def update(self, t, cam):
        self.o.location = self.p + self.vel * (t - self.tr)
        if self.mask:
            node, s0, sd, front = self.mask
            node.outputs[0].default_value = (self.o.location.to_2d() - s0).dot(sd) + front


class Missile:
    """The launcher's own missile mesh flies from the tube along a gentle arc; trail puffs (one every 'gap' m) are
    born as it passes, each card playing FX_Trail_Missile_Puff_01 from its birth time."""
    def __init__(self, obj, p0, target, t0, d0, speed=40.0, gap=0.2, arc=1.2):
        self.o, self.p0, self.T, self.t0, self.v = obj, Vector(p0), Vector(target), t0, speed
        self.L = (self.T - self.p0).length; self.arc = arc; self.home = obj.matrix_world.copy()
        self.d0 = Vector(d0).normalized()        # the tube direction the mesh points along at home (FBX axes vary)
        obj.parent = None; obj.matrix_world = self.home
        self.cards = []
        n = int(self.L / gap)
        for k in range(1, n):
            s = k * gap
            c = Card('Trail_Missile_Puff_01', self.at(s), t0=t0 + s / speed, spin=rnd.choice((0, 1.571, 3.142, 4.712)),
                     flip=rnd.random() < 0.5, extra=0.0, scale=rnd.uniform(0.85, 1.15), where='ATGM trail (one puff / 0.2 m)')
            self.cards.append(c)
        MOVERS.append(self)

    def at(self, s):
        u = s / self.L
        return self.p0 + (self.T - self.p0) * u + Vector((0, 0, self.arc * math.sin(math.pi * u)))

    def update(self, t, cam):
        s = mod(t - self.t0) * self.v
        if s < 0:
            self.o.matrix_world = self.home; self.o.hide_render = False; return
        if s >= self.L:
            self.o.hide_render = True; return
        self.o.hide_render = False
        p = self.at(s); d = (self.at(min(s + 0.5, self.L)) - p).normalized()
        R = self.d0.rotation_difference(d).to_matrix() @ self.home.to_3x3()
        self.o.matrix_world = Matrix.Translation(p) @ R.to_4x4()


class Swap:
    """Intact model -> destroyed model at t_swap (the frame the hit explosion starts; the fireball covers the change)."""
    def __init__(self, intact_objs, wreck_objs, t_swap):
        self.a, self.b, self.ts = list(intact_objs), list(wreck_objs), t_swap
        MOVERS.append(self)

    def update(self, t, cam):
        gone = MED_WRECKED or t >= self.ts
        for o in self.a: o.hide_render = gone
        for o in self.b: o.hide_render = not gone


def emit_material(name, colour, strength, alpha_node=False):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    out = nt.nodes.new('ShaderNodeOutputMaterial'); em = nt.nodes.new('ShaderNodeEmission')
    em.inputs['Color'].default_value = (*colour, 1); em.inputs['Strength'].default_value = strength
    nt.links.new(em.outputs[0], out.inputs['Surface'])
    return m


class Tracer:
    """Autocannon rounds as glowing streaks flying from the barrel tips up to the flak bursts (the height cue).
    shots: list of (fire time, barrel tip, target point). Each round is a thin emissive rod 'length' m long."""
    def __init__(self, shots, speed=80.0, length=3.0, radius=0.06):
        self.rods = []
        me = bpy.data.meshes.new('Tracer'); bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=radius, radius2=radius * 0.5, depth=length)
        bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, -length / 2))      # nose at the origin, tail along -Z
        bm.to_mesh(me); bm.free()
        mat = emit_material('M_Tracer', (1.0, 0.5, 0.16), 9.0)
        me.materials.append(mat)
        for tf, p0, p1 in shots:
            o = bpy.data.objects.new('FX_Tracer', me); bpy.context.scene.collection.objects.link(o); fx_only(o)
            d = (Vector(p1) - Vector(p0)); L = d.length; d.normalize()
            self.rods.append((o, tf, Vector(p0), d, L))
        self.v, self.len = speed, length
        MOVERS.append(self)

    def update(self, t, cam):
        for o, tf, p0, d, L in self.rods:
            s = mod(t - tf) * self.v
            vis = 0 <= s <= L
            o.hide_render = not vis
            if vis:
                o.matrix_world = Matrix.Translation(p0 + d * s) @ d.to_track_quat('Z', 'Y').to_matrix().to_4x4()


class FlakShadow:
    """Soft dark blob on the ground right under a flak burst (the classic RTS height cue for things in the air).
    Strength follows the burst: up in 0.15 s, held, faded out by the end of the sheet (64 frames at 30 fps)."""
    def __init__(self, burst_xy, t0, radius=4.6, peak=0.8, life=64 / 30.0):
        me = bpy.data.meshes.new('FlakShadow'); bm = bmesh.new()
        bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=1.0)
        ra = max(abs(v.co.x) for v in bm.verts)
        for v in bm.verts: v.co.x, v.co.y = v.co.x / ra * radius, v.co.y / ra * radius
        uv = bm.loops.layers.uv.new('UVMap')
        for f in bm.faces:
            for lp in f.loops: lp[uv].uv = (lp.vert.co.x / (2 * radius) + 0.5, lp.vert.co.y / (2 * radius) + 0.5)
        bm.to_mesh(me); bm.free()
        m = bpy.data.materials.new('M_FlakShadow'); m.use_nodes = True; nt = m.node_tree
        for n in list(nt.nodes): nt.nodes.remove(n)
        out = nt.nodes.new('ShaderNodeOutputMaterial'); uvn = nt.nodes.new('ShaderNodeUVMap'); uvn.uv_map = 'UVMap'
        mp = nt.nodes.new('ShaderNodeMapping'); mp.inputs['Location'].default_value = (-1.0, -1.0, 0)
        mp.inputs['Scale'].default_value = (2, 2, 1)
        nt.links.new(uvn.outputs['UV'], mp.inputs['Vector'])
        gr = nt.nodes.new('ShaderNodeTexGradient'); gr.gradient_type = 'SPHERICAL'
        nt.links.new(mp.outputs['Vector'], gr.inputs['Vector'])
        pw = nt.nodes.new('ShaderNodeMath'); pw.operation = 'POWER'; pw.inputs[1].default_value = 0.85
        nt.links.new(gr.outputs['Fac'], pw.inputs[0])
        self.val = nt.nodes.new('ShaderNodeValue')
        mul = nt.nodes.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'
        nt.links.new(pw.outputs[0], mul.inputs[0]); nt.links.new(self.val.outputs[0], mul.inputs[1])
        em = nt.nodes.new('ShaderNodeEmission'); em.inputs['Color'].default_value = (0, 0, 0, 1); em.inputs['Strength'].default_value = 0
        tr = nt.nodes.new('ShaderNodeBsdfTransparent'); mix = nt.nodes.new('ShaderNodeMixShader')
        nt.links.new(mul.outputs[0], mix.inputs[0]); nt.links.new(tr.outputs[0], mix.inputs[1]); nt.links.new(em.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs['Surface'])
        try: m.surface_render_method = 'BLENDED'
        except Exception: pass
        me.materials.append(m)
        self.o = bpy.data.objects.new('FX_FlakShadow', me); bpy.context.scene.collection.objects.link(self.o); fx_only(self.o)
        # each blob at its own height: two coplanar transparent planes that overlap make Cycles skip the second one
        # (a hard-edged light rectangle where the blobs of bursts 1 and 2 overlap)
        n = sum(isinstance(m, FlakShadow) for m in MOVERS)
        self.o.location = (burst_xy[0], burst_xy[1], 0.05 + 0.015 * n)
        self.t0, self.peak, self.life, self.r = t0, peak, life, radius
        MOVERS.append(self)

    def update(self, t, cam):
        a = mod(t - self.t0)
        if not (0 <= a < self.life):
            self.o.hide_render = True; return
        self.o.hide_render = False
        k = min(a / 0.15, 1.0) * (1 - max(0.0, (a - 0.5) / (self.life - 0.5)) ** 1.5)
        self.val.outputs[0].default_value = self.peak * k
        s = 0.8 + 0.5 * a / self.life                    # the smoke ball grows, so does its shadow
        self.o.scale = (s, s, 1)


# ------------------------------------------------------------------ geometry helpers
def root_of(o):
    while o.parent: o = o.parent
    return o


def barrel_tip(o, rear=False):
    """Barrel tip (world) and the direction the effect travels. The bore = the barrel mesh's longest local axis
    (FBX objects carry an axis rotation, so local Y is not always the bore); the front end is the one further
    along the vehicle's forward (-Y of its root)."""
    vs = [v.co for v in o.data.vertices]
    ext = [max(v[i] for v in vs) - min(v[i] for v in vs) for i in range(3)]; ax = ext.index(max(ext))
    lo = min(v[ax] for v in vs); hi = max(v[ax] for v in vs)
    def centre(sel):
        pts = [v for v in vs if sel(v[ax])]; return o.matrix_world @ (sum(pts, Vector()) / len(pts))
    P1 = centre(lambda x: x < lo + 0.04); P2 = centre(lambda x: x > hi - 0.04)
    fwd = FWD[root_of(o).name]
    F, B = (P1, P2) if P1.dot(fwd) > P2.dot(fwd) else (P2, P1)
    d = (F - B).normalized()
    return (B - d * 0.02, -d) if rear else (F + d * 0.02, d)


def top_at(x, y, objs, z0=30.0):
    """Highest surface point of the given objects under (x, y) (ray down); None if nothing."""
    dg = bpy.context.evaluated_depsgraph_get(); best = None
    for o in objs:
        if o.type != 'MESH': continue
        mi = o.matrix_world.inverted()
        ok, loc, nor, idx = o.evaluated_get(dg).ray_cast(mi @ Vector((x, y, z0)), (mi.to_3x3() @ Vector((0, 0, -1))).normalized())
        if ok:
            w = o.matrix_world @ loc
            if best is None or w.z > best.z: best = w
    return best


def heading(dx, dy):
    """Z rotation (deg) that turns a model's front (-Y) towards (dx, dy)."""
    return math.degrees(math.atan2(dx, -dy))


def fbx(pack, name, tex, loc, rot=0.0, where=''):
    p = A / pack / 'FBX' / f'{name}.fbx'
    if not p.exists():
        print('MISSING sister model (skipped):', p); return None, []
    new = GS.import_read_only(p, A / pack / 'Textures' / tex, loc=loc, rot=rot)
    root = [o for o in new if o.parent is None and o.type == 'MESH']
    if root: FWD[root[0].name] = Matrix.Rotation(math.radians(rot), 3, 'Z') @ Vector((0, -1, 0))
    used(f'{pack}/{name}', where)
    return (root[0] if root else None), new


def obj_named(objs, suffix):
    for o in objs:
        if o.name.endswith(suffix) or o.name.split('.')[0].endswith(suffix): return o
    return None


def gltf(name, loc=(0, 0, 0), rot=(0, 0, 0), where='', ground=False):
    """Import a shipped Pack21 glTF. ground=True: drop it so its lowest vertex touches z = loc z (loose pieces)."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(PACK / 'glTF' / f'{name}.gltf'))
    new = [o for o in bpy.data.objects if o not in before]
    o = [x for x in new if x.type == 'MESH'][0]
    for x in new:
        if x.parent is None and x is not o and x.type != 'MESH': pass
    o.location = loc; o.rotation_euler = Euler([math.radians(a) for a in rot])
    bpy.context.view_layer.update()
    if ground:
        zmin = min((o.matrix_world @ v.co).z for v in o.data.vertices)
        o.location.z += loc[2] - zmin
    used(name, where)
    return o


def half_height(o):
    bpy.context.view_layer.update()
    zs = [(o.matrix_world @ v.co).z for v in o.data.vertices]
    return (max(zs) - min(zs)) / 2


def decal(tex, w, h, loc, rot=0.0, where='', **kw):
    o = GS.decal(tex, w, h, loc, rot, **kw)
    used(tex, where)
    return o


def track_strip(kind, exit_pt, travel_deg, length, where):
    """Straight strip from exit_pt along the travel direction (deg, 0 = +X) for 'length' m, plus the right-turn
    tile it came out of. Returns (strip object, reveal value node, strip start, unit direction).
    The strip's alpha is masked to 'already driven over' with a value node (animated by the Driver)."""
    straight, turn, tile = {'tank': ('Track_Tank_Straight_01', 'Track_Tank_Turn_01', 8.0),
                            'tyre': ('Track_Tyre_Straight_01', 'Track_Tyre_Turn_01', 4.0)}[kind]
    a = math.radians(travel_deg); D = Vector((math.cos(a), math.sin(a))); E = Vector(exit_pt)
    c = E + D * length / 2
    # decal local +V = rotated +Y; we need +V = D  ->  rot = travel - 90
    o = decal(straight, 4.0, length, (c.x, c.y), rot=travel_deg - 90, vrep=length / tile, where=where)
    # turn tile: local +V = heading before the turn (D rotated left 90), local +U = D; exit (8, RC) local -> E
    Vd = Vector((-D.y, D.x)); Ud = D
    Ol = E - Ud * 8.0 - Vd * GS.RC                      # local (0, 0)
    tc = Ol + Ud * 4.0 + Vd * 4.0
    decal(turn, 8.0, 8.0, (tc.x, tc.y), rot=math.degrees(math.atan2(Vd.y, Vd.x)) - 90, where=where + ' (turn tile)')
    # reveal mask
    nt = o.data.materials[0].node_tree
    b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); im = next(n for n in nt.nodes if n.type == 'TEX_IMAGE' and n.image.name.endswith('_D.png'))
    uv = nt.nodes.new('ShaderNodeUVMap'); uv.uv_map = 'UVMap'
    sep = nt.nodes.new('ShaderNodeSeparateXYZ'); nt.links.new(uv.outputs['UV'], sep.inputs[0])
    mul = nt.nodes.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = length
    nt.links.new(sep.outputs['Y'], mul.inputs[0])
    val = nt.nodes.new('ShaderNodeValue'); val.outputs[0].default_value = length
    lt = nt.nodes.new('ShaderNodeMath'); lt.operation = 'LESS_THAN'
    nt.links.new(mul.outputs[0], lt.inputs[0]); nt.links.new(val.outputs[0], lt.inputs[1])
    m2 = nt.nodes.new('ShaderNodeMath'); m2.operation = 'MULTIPLY'
    nt.links.new(im.outputs['Alpha'], m2.inputs[0]); nt.links.new(lt.outputs[0], m2.inputs[1])
    nt.links.new(m2.outputs[0], b.inputs['Alpha'])
    return o, val, E, D


# ------------------------------------------------------------------ the battlefield
T_RTS_A = 1.25            # main RTS still (anim frame 30)
T_STRIKE = 2.23           # ATGM hit on the medium tank (anim frame ~53)
STILLS = {   # name: (time s, target, azimuth deg (camera on that side), elevation deg, ortho scale m, (W, H))
    'rts_a': (T_RTS_A, (0.0, 2.0, 0), -90, 52, 74, (1920, 1080)),
    'rts_b': (T_STRIKE, (0.0, 2.0, 0), -90, 52, 74, (1920, 1080)),
    'wrecks': (T_RTS_A, (13.0, -8.0, 2.0), -62, 32, 30, (1920, 1080)),
    'base': (T_RTS_A, (-13.0, -6.0, 2.0), -118, 34, 34, (1920, 1080)),
    'strike': (T_STRIKE, (19.0, 7.0, 3.5), -72, 30, 36, (1920, 1080)),
}


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    load_sheets()
    GS.render_setup(res=(1920, 1080), samples=64); GS.ground()
    sc = bpy.context.scene; sc.cycles.transparent_max_bounces = 96
    sc.render.film_transparent = False

    # ---------------- BASE (left): destroyed barracks, wall, rubble, ATGM jeep, MG jeep, smoke screen
    bar, bar_objs = fbx('Pack10_Base_Buildings', 'SM_Bld_Barracks_A_01_Destroyed', 'T_Base_Burnt.png', (-24, 10, 0), 0, 'base: destroyed barracks')
    for i, x in enumerate((-30, -26, -22, -18, -14)):
        nm = 'SM_Bld_Wall_Concrete_Straight_4m_A_01' + ('_Destroyed' if i in (2, 4) else '')
        fbx('Pack10_Base_Buildings', nm, 'T_Base_Woodland.png', (x, -1.0, 0), 0, 'base: perimeter wall')
    gltf('SM_FX_Rubble_Pile_Large_01', (-14.0, 12.0, 0), (0, 0, 20), 'base: beside the destroyed barracks')
    gltf('SM_FX_Rubble_Pile_Small_01', (-22.0, -3.6, 0), (0, 0, -10), 'base: in front of the broken wall segment')
    for nm, x, y, yaw, tilt in (('SM_FX_Rubble_Concrete_Rebar_01', -12.0, 6.8, 30, 0), ('SM_FX_Rubble_Concrete_Rebar_02', -15.8, 6.4, -20, 0),
                                ('SM_FX_Rubble_Concrete_Rebar_03', -11.2, 9.6, 75, 0), ('SM_FX_Rubble_Brick_Clump_01', -13.3, 5.2, 10, 0),
                                ('SM_FX_Rubble_Block_Clump_01', -17.6, 4.4, -35, 0), ('SM_FX_Rubble_Wall_Slab_01', -19.6, 2.6, 15, 78),
                                ('SM_FX_Rubble_IBeam_Twisted_01', -12.4, 15.8, 50, 0), ('SM_FX_Rubble_Roof_Corrugated_01', -29.4, -3.4, 25, 0),
                                ('SM_FX_Rubble_Roof_Corrugated_02', -13.6, -4.0, -40, 0)):
        gltf(nm, (x, y, 0), (tilt, 0, yaw), 'base: loose rubble round the barracks / wall', ground=True)
    gltf('SM_FX_Wreck_Crate_Drum_Cluster_01', (-9.0, 13.0, 0), (0, 0, 15), 'base: supply crates by the barracks')
    # Large explosion: the base ammo store behind the barracks goes up
    Card('Explosion_Large_01', (-24.0, 10.0, 0), t0=T_RTS_A - 12 / 20.0, extra=7.0, where='the barracks blowing up (building explosion)')
    FXLight((-24.0, 10.0, 6.0), 14000, (1.0, 0.6, 0.3), 'flash', T_RTS_A - 0.6, tau=0.7, life=3.0, radius=3.0)

    # ATGM jeep: Pack02 Jeep_01 + AT mount on its pintle
    tgt = Vector((26.0, 3.0, 1.6))                                    # the medium tank it shoots at
    jp = Vector((-6.0, -7.0, 0)); hd = heading(tgt.x - jp.x, tgt.y - jp.y)
    jeep, jeep_objs = fbx('Pack02_Light_Vehicles', 'SM_Veh_Jeep_01', 'T_LightVeh_Woodland.png', tuple(jp), hd, 'ATGM jeep (carrier)')
    t_launch = T_RTS_A - 0.30
    if jeep:
        cr = obj_named(jeep_objs, 'Pintle_Cradle'); bpy.context.view_layer.update()
        top = Vector((cr.matrix_world.translation.x, cr.matrix_world.translation.y, max((cr.matrix_world @ Vector(c)).z for c in cr.bound_box)))
        at, at_objs = fbx('Pack02_Light_Vehicles', 'SM_Wep_Mount_AT_01', 'T_LightVeh_Woodland.png', tuple(top), hd, 'ATGM mount on the jeep')
        tube = obj_named(at_objs, 'Launch_Tube'); mis = obj_named(at_objs, 'Missile_01')
        MeshFX('Muzzle_Backblast_01', 'Alpha', tube, rear=True, t0=t_launch, where='ATGM launch from the jeep (tube rear)')
        p_rear, d_rear = barrel_tip(tube, rear=True); p_front, d_front = barrel_tip(tube)
        # back-blast scorch on the ground behind the jeep (+U = blast direction, launcher end at U = 0.05)
        g = Vector((p_rear.x, p_rear.y)); dd = Vector((d_rear.x, d_rear.y)).normalized()
        c = g + dd * (0.45 * 8.0)
        decal('Scorch_Backblast_01', 8, 4, (c.x, c.y), rot=math.degrees(math.atan2(dd.y, dd.x)), where='ground behind the ATGM jeep')
        Card('Dust_Puff_01', (g.x + dd.x * 2.5, g.y + dd.y * 2.5, 0), t0=t_launch, where='back-blast dust on the ground behind the jeep')
        MIS.append(Missile(mis, p_front, tgt, t_launch, d_front))
        FXLight(Anchor(p_rear), 3000, (1.0, 0.7, 0.4), 'flash', t_launch, tau=0.12, life=0.5)
        used('ATGM missile in flight', 'from the jeep towards the medium tank')

    # MG jeep: Jeep_01 + MG mount, firing at the heavy tank's flank
    mp_ = Vector((-8.5, 4.0, 0)); mtg = Vector((14.5, -11.0, 0)); hd2 = heading(mtg.x - mp_.x, mtg.y - mp_.y)
    jeep2, j2 = fbx('Pack02_Light_Vehicles', 'SM_Veh_Jeep_01', 'T_LightVeh_Woodland.png', tuple(mp_), hd2, 'MG jeep')
    if jeep2:
        cr = obj_named(j2, 'Pintle_Cradle'); bpy.context.view_layer.update()
        top = Vector((cr.matrix_world.translation.x, cr.matrix_world.translation.y, max((cr.matrix_world @ Vector(c)).z for c in cr.bound_box)))
        mg, mg_objs = fbx('Pack02_Light_Vehicles', 'SM_Wep_Mount_MG_01', 'T_LightVeh_Woodland.png', tuple(top), hd2, 'MG mount on the jeep')
        MeshFX('Muzzle_MG_01', 'Add', obj_named(mg_objs, 'Barrel_Tube'), t0=T_RTS_A - 0.005, period=0.1333, nplay=3,
               variants=(0, 8, 4, 12), where='MG jeep firing (4 variants, 3 frames per shot)')
        FXLight(Anchor(barrel_tip(obj_named(mg_objs, 'Barrel_Tube'))[0]), 150, (1.0, 0.75, 0.4), 'fire', tag='mg')
    # its rounds land round the heavy tank: small hits + bullet pocks
    for k, (x, y) in enumerate(((13.4, -11.6), (15.6, -10.4), (12.6, -10.0), (16.4, -12.2), (14.2, -12.8))):
        Card('Explosion_Hit_Small_01', (x, y, 0), t0=T_RTS_A - 0.06 - 0.11 * k, flip=k % 2 == 1, period=0.5,
             where='MG rounds hitting the dirt by the heavy tank')
        decal('Pocks_Atlas_01_4x4', 1, 1, (x + 0.3, y - 0.2), rot=k * 47, cell=(4, 4, k % 4, 2), where='bullet pocks (cells 8-11) by the heavy tank')

    # smoke screen: 3 banks in front of the base (drift +U = to the right); kept ~5 m left of / in front of the
    # truck husk so its smoulder column reads on its own (lead review: the two merged)
    for k, x in enumerate((-35.0, -29.5, -24.0)):
        Card('Smoke_Screen_Loop_01', (x, -18.0 + 0.6 * (k % 2), 0), start=(k * 23) % 64, where='smoke screen wall in front of the base (3 copies)')

    # burnt-out wheeled husk + burning tyre in front of the wall
    gltf('SM_FX_Wreck_Wheeled_Husk_01', (-14.0, -9.5, 0), (0, 0, 32), 'burnt-out truck in front of the wall')
    decal('Scorch_Round_02', 4, 4, (-14.0, -9.5), rot=60, where='under the burnt-out truck')
    Card('Smoke_Wreck_Smoulder_Loop_01', (-14.4, -9.0, 1.6), extra=2.5, where='smouldering truck husk')
    gltf('SM_FX_Debris_Tyre_Burning_01', (-11.2, -11.8, 0), (0, 90, 20), 'tyre lying by the truck husk', ground=True)

    # ---------------- MIDDLE: craters, scorches, shell impacts
    gltf('SM_FX_Crater_Large_01', (1.0, 11.0, 0), (0, 0, 20), 'middle field (mesh + decal)')
    decal('Crater_Large_01', 8, 8, (1.0, 11.0), rot=20, where='under the large crater mesh')
    gltf('SM_FX_Crater_Medium_01', (-1.5, -15.0, 0), (0, 0, 70), 'front field (mesh + decal)')
    decal('Crater_Medium_01', 4, 4, (-1.5, -15.0), rot=70, where='under the medium crater mesh')
    gltf('SM_FX_Crater_Small_01', (9.0, -1.0, 0), (0, 0, 0), 'middle field (mesh + atlas cell 0)')
    decal('Crater_Small_Atlas_01_2x2', 2, 2, (9.0, -1.0), cell=(2, 2, 0, 0), where='under the small crater mesh (cell 0)')
    decal('Crater_Medium_02', 4, 4, (-6.5, 19.0), rot=140, where='back field, scorched crater')
    decal('Crater_Old_01', 4, 4, (12.0, 21.0), rot=10, where='back field, old crater')
    decal('Crater_Old_01', 4, 4, (-1.0, 23.0), rot=200, where='back field, old crater (2nd)')
    for (x, y, cell) in ((4.0, 4.5, (2, 2, 1, 0)), (-6.0, 7.0, (2, 2, 0, 1)), (13.0, -3.0, (2, 2, 1, 1)), (-9.0, -18.0, (2, 2, 1, 0))):
        decal('Crater_Small_Atlas_01_2x2', 2, 2, (x, y), rot=rnd.uniform(0, 360), cell=cell, where='small craters (cells 1-3) across the field')
    decal('Scorch_Round_01', 4, 4, (-1.0, 2.2), rot=35, where='under the tank-shell impact by the jeeps')
    decal('Scorch_Directional_01', 4, 4, (-7.5, 11.0), rot=60, where='angled hit near the barracks')
    decal('Scorch_Directional_02', 4, 4, (10.0, 7.5), rot=-110, where='glancing hit by the IFV')
    for k, (x, y) in enumerate(((0.6, 3.6), (-2.6, 1.0), (1.2, 0.4), (-2.0, 3.8), (6.0, 12.5), (-4.0, -12.0), (-3.6, -9.6), (7.5, 9.0))):
        decal('Pocks_Atlas_01_4x4', 1, 1, (x, y), rot=k * 53, cell=(4, 4, k % 4, k // 4), where='splinter pocks (cells 0-7) round shell impacts')
    for k, (x, y) in enumerate(((2.5, 6.5), (-8.5, 4.5), (11.5, 1.5), (-10.5, -6.0))):
        decal('Pocks_Atlas_01_4x4', 1, 1, (x, y), rot=-60 + k * 30, cell=(4, 4, k, 3), where='glancing gouges (cells 12-15)')
    # tank-gun shells landing (the heavy tank's shot is in the air: impacts from earlier shots)
    Card('Explosion_Tank_01', (-1.0, 2.2, 0), t0=T_RTS_A - 6 / 30.0, where='tank shell hitting by the jeeps')
    FXLight((-1.0, 2.2, 1.5), 2500, (1.0, 0.6, 0.3), 'flash', T_RTS_A - 0.2, tau=0.12, life=0.8)
    Card('Explosion_Tank_02', (6.5, 14.0, 0), t0=T_RTS_A - 10 / 30.0, flip=True, where='shell hitting by the large crater')
    FXLight((6.5, 14.0, 1.5), 2500, (1.0, 0.6, 0.3), 'flash', T_RTS_A - 0.33, tau=0.12, life=0.8)
    # burnt-out tracked husk at the back, smouldering
    gltf('SM_FX_Wreck_Tracked_Husk_01', (-4.0, 17.5, 0), (0, 0, -25), 'burnt-out tank husk, back field')
    Card('Smoke_Wreck_Smoulder_Loop_01', (-4.0, 18.0, 1.9), extra=3.0, where='smouldering tank husk')

    # ---------------- ATTACKERS (right): heavy tank driving + firing, medium tank (MG), SPAAG, wrecks
    tank, tank_objs = fbx('Pack01_Tanks_Armour', 'SM_Veh_Tank_Heavy_01', 'T_Armour_Woodland.png', (17.0, -8.0, 0), -90, 'heavy tank advancing (drives -X 3 m/s)')
    if tank:
        strip, val, E, D = track_strip('tank', (27.0, -8.0), 180.0, 27.0 - (17.0 - 2.76 - TANK_V * (T_END - T_RTS_A)) + 0.5,
                                       'heavy tank tracks behind it')
        Driver(tank, (-TANK_V, 0, 0), T_RTS_A, mask=(val, E, D, 2.5))
        tur = obj_named(tank_objs, 'Tank_Heavy_01_Turret'); bpy.context.view_layer.update()
        bc = sum((tur.matrix_world @ Vector(c) for c in tur.bound_box), Vector()) / 8
        tur.matrix_world = Matrix.Translation(bc) @ Matrix.Rotation(math.radians(-25), 4, 'Z') @ Matrix.Translation(-bc) @ tur.matrix_world
        bpy.context.view_layer.update()
        barrel = obj_named(tank_objs, 'Tank_Heavy_01_Barrel')
        MeshFX('Muzzle_Tank_01', 'Alpha', barrel, t0=T_RTS_A - 1 / 30.0 - 0.001, where='heavy tank main gun')
        tip, dv = barrel_tip(barrel)
        Card('Smoke_Gun_Wisp_01', Anchor(tip, barrel), t0=T_RTS_A - 0.05, flip=True, extra=0.5, where='heavy tank muzzle after the shot')
        FXLight(Anchor(tip + dv * 1.5, barrel), 2500, (1.0, 0.7, 0.4), 'flash', T_RTS_A - 0.03, tau=0.06, life=0.3)
        for side in (-1, 1):   # one kick-up per track, at the rear of the track contact; vehicle drives screen-left -> mirror U
            Card('Dust_Kickup_Loop_01', Anchor((17.0 + 3.9, -8.0 + side * 1.39, 0), tank), flip=True, extra=0.3 + (side + 1) * 0.6,
                 where='dust behind the heavy tank (one per track)')
        mgun = obj_named(tank_objs, 'Tank_Heavy_01_MG_Gun')
    med, med_objs = fbx('Pack01_Tanks_Armour', 'SM_Veh_Tank_Medium_01', 'T_Armour_Woodland.png', (26.0, 3.0, 0), heading(-32, -10), 'medium tank (ATGM target)')
    t_hit = t_launch + (MIS[0].L / MIS[0].v if MIS else 0.85)
    med_mg = None
    if med:
        mgm = obj_named(med_objs, 'Tank_Medium_01_MG_Gun')
        med_mg = MeshFX('Muzzle_MG_01', 'Add', mgm, t0=T_RTS_A - 0.05, period=0.1333, nplay=3, variants=(4, 12, 0, 8),
                        where='medium tank turret MG', window=(0.0, 0.0) if MED_WRECKED else (-99.0, t_hit))
        # lead review: swap to the destroyed model on the hit frame (the turret-pop fireball covers the change)
        mw, mw_objs = fbx('Pack01_Tanks_Armour', 'SM_Veh_Tank_Medium_01_Destroyed', 'T_Armour_Burnt.png', (26.0, 3.0, 0),
                          heading(-32, -10), 'medium tank after the ATGM hit (destroyed model)')
        if mw:
            Swap(med_objs, mw_objs, t_hit)
            bpy.context.view_layer.update()
            p = mw.matrix_world @ Vector((0.0, 0.6, 0)); top = top_at(p.x, p.y, mw_objs) or Vector((p.x, p.y, 1.8))
            win = None if MED_WRECKED else (t_hit + 0.45, 99.0)
            Card('Fire_Wreck_Loop_01', top, extra=2.6, window=win, where='medium tank burning after the ATGM hit')
            Card('Smoke_Wreck_Smoulder_Loop_01', top + Vector((0, 0, 0.3)), extra=2.4, window=None if MED_WRECKED else (t_hit + 1.1, 99.0),
                 where='smoke from the knocked-out medium tank')
            FXLight(top + Vector((0, 0, 0.8)), 700, (1.0, 0.5, 0.18), 'fire', window=win)
    # its MG rounds land round the ATGM jeep (they stop when the tank is knocked out)
    for k, (x, y) in enumerate(((-7.6, -9.4), (-4.4, -9.8), (-8.4, -5.0), (-3.6, -5.6))):
        Card('Explosion_Hit_Small_01', (x, y, 0), t0=T_RTS_A - 0.2 - 0.13 * k, flip=k % 2 == 0, period=4 / 7.0,
             where='MG rounds hitting round the ATGM jeep', window=(0.0, 0.0) if MED_WRECKED else (-99.0, t_hit + 0.1))
        decal('Pocks_Atlas_01_4x4', 1, 1, (x, y - 0.3), rot=k * 70, cell=(4, 4, (k + 2) % 4, 2), where='bullet pocks round the ATGM jeep')
    # ATGM hit on the medium tank
    Card('Explosion_Vehicle_02', (26.0, 3.0, 0), t0=t_hit, extra=3.0, where='ATGM hit on the medium tank (turret-pop)')
    FXLight((26.0, 3.0, 3.0), 8000, (1.0, 0.55, 0.25), 'flash', t_hit, tau=0.6, life=2.0, radius=1.5)
    for nm in ('SM_FX_Debris_Strip_Torn_02', 'SM_FX_Debris_Plate_Bent_02', 'SM_FX_Debris_Hatch_01', 'SM_FX_Debris_Strut_01'):
        o = gltf(nm, (26.0, 3.0, 2.4), (rnd.uniform(0, 360), rnd.uniform(0, 360), rnd.uniform(0, 360)), 'thrown by the ATGM hit (in the air)')
        a = rnd.uniform(0, 6.283); sp = rnd.uniform(3, 6)
        Ballistic(o, (26.0, 3.0, 2.4), (math.cos(a) * sp, math.sin(a) * sp, rnd.uniform(8, 13)),
                  (rnd.uniform(-9, 9), rnd.uniform(-9, 9), rnd.uniform(-5, 5)), t_hit + 0.05, half_height(o))
    # SPAAG firing at the sky; airbursts above the middle field
    # flak bursts: (point, start time); the SPAAG's rounds fly up to them as tracers, a soft blob shadow lies on the
    # ground right under each (lead review: without a height cue they read as ground blasts)
    BURSTS = [((9.0, 9.0, 19.0), T_RTS_A - 6 / 30.0, False), ((16.0, 13.0, 23.0), T_RTS_A - 21 / 30.0, True),
              ((5.0, 13.5, 21.0), T_RTS_A + 1.30, True)]
    sp_, sp_objs = fbx('Pack04_Mobile_Air_Defence', 'SM_Veh_SPAAG_01', 'T_Armour_Woodland.png', (23.0, 17.0, 0), heading(-14.0, -8.0), 'SPAAG firing at aircraft')
    if sp_:
        guns = obj_named(sp_objs, 'SPAAG_01_Guns'); bl = obj_named(sp_objs, 'Barrel_Tube_L')
        side = FWD[root_of(guns).name].cross(Vector((0, 0, 1))); c = guns.matrix_world.translation.copy()
        aim = Vector(BURSTS[0][0]) - c
        pitch = math.degrees(math.atan2(aim.z, aim.to_2d().length))    # lay the guns on the first burst
        for sgn in (1, -1):              # pick the rotation sign that lifts the muzzles
            old = guns.matrix_world.copy()
            guns.matrix_world = Matrix.Translation(c) @ Matrix.Rotation(math.radians(pitch) * sgn, 4, side.normalized()) @ Matrix.Translation(-c) @ old
            bpy.context.view_layer.update()
            if barrel_tip(bl)[1].z > 0.4: break
            guns.matrix_world = old; bpy.context.view_layer.update()
        print('SPAAG barrel dir', [round(x, 2) for x in barrel_tip(bl)[1]], 'pitch', round(pitch, 1))
        tL, tR = T_RTS_A - 0.01, T_RTS_A - 0.11
        MeshFX('Muzzle_Autocannon_01', 'Add', obj_named(sp_objs, 'Barrel_Tube_L'), t0=tL, period=0.2, nplay=4, variants=(0,), where='SPAAG left barrel (variant A)')
        MeshFX('Muzzle_Autocannon_01', 'Add', obj_named(sp_objs, 'Barrel_Tube_R'), t0=tR, period=0.2, nplay=4, variants=(4,), where='SPAAG right barrel (variant B)')
        # tracers: every round fired in the 0.9 s before a burst flies to it (rounds in between have no tracer)
        tips = (barrel_tip(obj_named(sp_objs, 'Barrel_Tube_L'))[0], barrel_tip(obj_named(sp_objs, 'Barrel_Tube_R'))[0])
        shots = []; jr = random.Random(77)
        lo, hi = (0.0, LOOP) if LOOP else (-1.0, T_END + 1.0)
        for b, (tf0, tip) in enumerate(((tL, tips[0]), (tR, tips[1]))):
            k0 = math.floor((lo - tf0) / 0.2)
            for k in range(k0, k0 + int((hi - lo) / 0.2) + 2):
                tf = tf0 + k * 0.2
                if not (lo <= tf < hi): continue
                for pt, tb, _ in BURSTS:
                    fl = (Vector(pt) - tip).length / 80.0
                    lead = mod(tb - (tf + fl))           # how long before the burst this round arrives
                    if 0.0 <= lead <= 0.9:
                        j = Vector((jr.uniform(-0.7, 0.7), jr.uniform(-0.7, 0.7), jr.uniform(-0.5, 0.5)))
                        shots.append((tf, tip, Vector(pt) + j)); break
        Tracer(shots)
        used('tracers (demo only)', f'{len(shots)} autocannon rounds flying up to the flak bursts')
    for k, (pt, tb, fl) in enumerate(BURSTS):
        Card('Explosion_Airburst_01', pt, t0=tb, flip=fl, where=('flak burst over the middle field', 'older flak burst (dispersing)',
                                                                  'next flak burst (end of the animation)')[k])
        FlakShadow(pt[:2], tb)

    # destroyed heavy tank: fire on the engine deck, black smoke, scorch, oil, debris
    wk, wk_objs = fbx('Pack01_Tanks_Armour', 'SM_Veh_Tank_Heavy_01_Destroyed', 'T_Armour_Burnt.png', (6.0, -12.5, 0), 195, 'destroyed heavy tank (burning)')
    decal('Scorch_Large_01', 8, 8, (6.6, -12.0), rot=40, where='under the burning destroyed tank')
    decal('Stain_Oil_01', 4, 4, (9.6, -15.6), rot=15, where='oil leaking from the destroyed tank')
    if wk:
        deck = None
        for ly in (2.8, 2.4, 3.2, 2.0):
            p = wk.matrix_world @ Vector((0.3, ly, 0)); deck = top_at(p.x, p.y, wk_objs)
            if deck: break
        deck = deck or Vector((6.0, -10.0, 1.6))
        Card('Fire_Wreck_Loop_01', deck, extra=2.6, where='engine deck of the destroyed tank')
        Card('Smoke_Wreck_Loop_01', deck + Vector((0, 0, 0.3)), extra=2.4, where='rising from the destroyed tank deck')
        FXLight(deck + Vector((0, 0, 0.8)), 900, (1.0, 0.5, 0.18), 'fire')
    for nm, x, y in (('SM_FX_Debris_Track_Run_01', 2.4, -15.4), ('SM_FX_Debris_Barrel_Stub_01', 11.6, -10.6),
                     ('SM_FX_Debris_Engine_Chunk_01', 1.8, -10.2), ('SM_FX_Debris_Plate_Bent_01', 8.4, -17.0), ('SM_FX_Debris_Pipe_01', 4.0, -17.2)):
        gltf(nm, (x, y, 0), (rnd.uniform(-10, 10), rnd.uniform(-10, 10), rnd.uniform(0, 360)), 'lying round the destroyed tank', ground=True)

    # destroyed IFV: large wreck fire + smoke
    ifv, ifv_objs = fbx('Pack01_Tanks_Armour', 'SM_Veh_IFV_01_Destroyed', 'T_Armour_Burnt.png', (15.0, 5.0, 0), -100, 'destroyed IFV (burning hard)')
    if ifv:
        p = ifv.matrix_world @ Vector((0.4, 0.5, 0)); top = top_at(p.x, p.y, ifv_objs) or Vector((p.x, p.y, 2.0))
        Card('Fire_Wreck_Large_Loop_01', top, extra=3.0, where='destroyed IFV (hull)')
        Card('Smoke_Wreck_Loop_01', top + Vector((0, 0, 0.6)), scale=1.3, extra=2.8, where='above the destroyed IFV (x1.3)')
        FXLight(top + Vector((0, 0, 1.2)), 2500, (1.0, 0.5, 0.18), 'fire', radius=1.2, tag='Fire_Wreck_Large_Loop_01')

    # destroyed jeep being hit right now: vehicle explosion + flying debris + dust where a wheel lands
    dj, dj_objs = fbx('Pack02_Light_Vehicles', 'SM_Veh_Jeep_01_Destroyed', 'T_LightVeh_Burnt.png', (24.0, -15.0, 0), 70, 'jeep hit by a tank shell')
    t_v1 = T_RTS_A - 14 / 30.0
    Card('Explosion_Vehicle_01', (24.0, -15.0, 0), t0=t_v1, extra=2.5, where='jeep blowing up (front right)')
    FXLight((24.0, -15.0, 2.0), 7000, (1.0, 0.55, 0.25), 'flash', t_v1, tau=0.5, life=2.0, radius=1.5)
    decal('Scorch_Round_01', 4, 4, (24.0, -15.0), rot=110, where='under the exploding jeep')
    landers = []
    for nm in ('SM_FX_Debris_Plate_Bent_03', 'SM_FX_Debris_Strip_Torn_01', 'SM_FX_Debris_Wheel_Road_01', 'SM_FX_Debris_Hatch_01',
               'SM_FX_Debris_Plate_Bent_01', 'SM_FX_Debris_Strut_01'):
        o = gltf(nm, (24.0, -15.0, 1.2), (rnd.uniform(0, 360), rnd.uniform(0, 360), rnd.uniform(0, 360)), 'thrown by the jeep explosion (in the air)')
        a = rnd.uniform(0, 6.283); sp = rnd.uniform(3, 6.5)
        vz = 4.0 if 'Wheel' in nm else rnd.uniform(7, 12)
        b = Ballistic(o, (24.0, -15.0, 1.2), (math.cos(a) * sp, math.sin(a) * sp, vz), (rnd.uniform(-10, 10), rnd.uniform(-10, 10), rnd.uniform(-6, 6)),
                      t_v1 + 0.04, half_height(o))
        landers.append(b)
    for b in landers:
        lp = b.land_point()
        Card('Dust_Puff_01', (lp.x, lp.y, 0), t0=b.t0 + b.tl, where='dust where a thrown piece lands')

    # utility 4x4 driving left with tyre tracks; dust puff where it bounces over a crater edge
    ut, ut_objs = fbx('Pack02_Light_Vehicles', 'SM_Veh_Utility_4x4_01', 'T_LightVeh_Woodland.png', (5.0, -21.0, 0), -90, 'utility 4x4 driving (-X 5 m/s)')
    if ut:
        strip, val, E, D = track_strip('tyre', (16.0, -21.0), 180.0, 16.0 - (5.0 - 2.04 - CAR_V * (T_END - T_RTS_A)) + 0.5, 'tyre tracks behind the 4x4')
        Driver(ut, (-CAR_V, 0, 0), T_RTS_A, mask=(val, E, D, 1.4))
        Card('Dust_Puff_01', Anchor((5.0 + 1.6, -21.0 + 0.9, 0), ut), t0=T_RTS_A - 0.30, flip=True, where='dust puff from the 4x4 rear wheel')

    # crashed aircraft + fuel fire, helicopter tail boom (right back)
    gltf('SM_FX_Wreck_Aircraft_Fragment_01', (31.0, 9.0, 0), (0, 0, -30), 'crashed aircraft, right back')
    decal('Stain_Oil_01', 4, 4, (28.6, 7.0), rot=-60, where='spilled fuel under the fuel fire')
    Card('Fire_Fuel_Loop_01', (28.6, 7.0, 0), extra=0.5, where='fuel pool fire beside the crashed aircraft')
    Card('Smoke_Wreck_Loop_01', (28.6, 7.0, 2.0), scale=1.6, extra=0.4, where='tall smoke over the fuel fire (x1.6)')
    FXLight((28.6, 7.0, 2.0), 3500, (1.0, 0.5, 0.18), 'fire', radius=2.0, tag='Fire_Fuel_Loop_01')
    gltf('SM_FX_Wreck_Heli_Tailboom_01', (32.0, 20.0, 0), (0, 0, 65), 'helicopter tail boom, right back')
    gltf('SM_FX_Debris_Rotor_Tip_01', (29.4, 21.6, 0), (0, 0, 20), 'rotor tip by the tail boom', ground=True)
    return sc


def update(t, cam):
    for x in MOVERS: x.update(t, cam)
    bpy.context.view_layer.update()
    for x in CARDS + MESHFX + LIGHTS: x.update(t, cam)


def camera(target, az, el, osc):
    sc = bpy.context.scene
    cam = bpy.data.cameras.new('C'); cam.type = 'ORTHO'; cam.ortho_scale = osc; cam.clip_end = 1000
    co = bpy.data.objects.new('C', cam); sc.collection.objects.link(co); sc.camera = co
    a, e = math.radians(az), math.radians(el); tg = Vector(target)
    co.location = tg + Vector((math.cos(a) * math.cos(e), math.sin(a) * math.cos(e), math.sin(e))) * 200
    co.rotation_euler = (tg - co.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.view_layer.update()
    return co


def opts(argv):
    o = dict(res=None, samples=None, out=PACK / '_tmp' / 'g6', frames=(0, 63))
    i = 0; rest = []
    while i < len(argv):
        a = argv[i]
        if a == '++res': o['res'] = (int(argv[i + 1]), int(argv[i + 2])); i += 3
        elif a == '++samples': o['samples'] = int(argv[i + 1]); i += 2
        elif a == '++out': o['out'] = Path(argv[i + 1]).resolve(); i += 2
        elif a == '++frames': o['frames'] = (int(argv[i + 1]), int(argv[i + 2])); i += 3
        else: rest.append(a); i += 1
    return o, rest


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    mode = argv[0] if argv else 'stills'
    o, rest = opts(argv[1:])
    import time
    t_start = time.time()
    sc = build()
    print('BUILD_DONE', round(time.time() - t_start, 1), 's, cards', len(CARDS), 'meshfx', len(MESHFX), flush=True)
    o['out'].mkdir(parents=True, exist_ok=True)
    if mode == 'coverage' or mode == 'stills' or mode == 'anim':
        (o['out'] / 'coverage.json').write_text(json.dumps(USED, indent=1))
    if mode == 'stills':
        for nm in (rest or list(STILLS)):
            t, tg, az, el, osc, res = STILLS[nm]
            res = o['res'] or res
            sc.render.resolution_x, sc.render.resolution_y = res
            if o['samples']: sc.cycles.samples = o['samples']
            cam = camera(tg, az, el, osc)
            update(t, cam)
            t0 = time.time()
            sc.render.filepath = str(o['out'] / f'{nm}.png')
            bpy.ops.render.render(write_still=True)
            print('RENDERED', nm, 't =', t, round(time.time() - t0, 1), 's', flush=True)
    elif mode == 'anim':
        t, tg, az, el, osc, res = STILLS['rts_a']
        sc.render.resolution_x, sc.render.resolution_y = o['res'] or (960, 540)
        sc.cycles.samples = o['samples'] or 24
        cam = camera(tg, az, el, osc)
        d = o['out'] / 'anim'; d.mkdir(parents=True, exist_ok=True)
        for f in range(o['frames'][0], o['frames'][1] + 1):
            pth = d / f'f_{f:03d}.png'
            if pth.exists(): continue                    # resumable after a shutdown
            update(f / FPS, cam)
            t0 = time.time()
            sc.render.filepath = str(pth)
            bpy.ops.render.render(write_still=True)
            print('FRAME', f, round(time.time() - t0, 1), 's', flush=True)
        print('ANIM_DONE', flush=True)
    elif mode == 'save':
        t, tg, az, el, osc, res = STILLS['rts_a']
        update(t, camera(tg, az, el, osc))
        bpy.ops.wm.save_as_mainfile(filepath=str(o['out'] / 'FX_Demo.blend'))
    print('ALL_DONE', round(time.time() - t_start, 1), 's', flush=True)


if __name__ == '__main__':
    main()
