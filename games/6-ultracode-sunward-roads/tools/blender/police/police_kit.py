"""Road Wardens roadblock kit (police asset #5, task 6): Barrier, Cone, SpikeStrip, Sign.

Four top-level props, each ONE joined mesh with its origin on the ground at the centre of its footprint and its front
facing Blender +Y (Godot -Z), the conventions of tools/blender/props/roadside_kit.py:

    Barrier     road barricade, 2.4 m wide x ~1.0 m high: two posts on flat feet, a navy / white striped top board,
                a navy ROAD WARDENS board, two amber lamps (KitLamp, emissive)
    Cone        0.7 m traffic cone, orange with two white bands, rubber base
    SpikeStrip  ONE segment 1.0 m (X) x 0.35 m (Y), origin at its centre, tileable along X (spike pitch 0.125 m,
                the pattern repeats exactly every 1.0 m): rubber mat, amber edges, three steel rails with spikes
    Sign        folding sandwich board: ROAD / CLOSED, hazard stripes, navy header with the emblem + SRW

Objects '<Name>__police_kit' in SUNWARD_GODOT/Police/Police_police_kit; the GLB node names are the plain names.
Materials '<Key>_police_kit': KitWhite, KitNavy, KitAmber, KitOrange, KitRubber, KitSteel, KitLamp.

    python tools/gfx/bl.py tools/blender/police/police_kit.py [EXPORT=1]
"""
import sys
import os
import math
import json
import importlib

PROJECT = r"<project-dir>"
for _sub in (('tools', 'blender'), ('tools', 'blender', 'police')):
    _p = os.path.join(PROJECT, *_sub)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import bpy  # noqa: E402
import car_kit as ck  # noqa: E402
import police_common as pc  # noqa: E402
importlib.reload(pc)
import police_font as pf  # noqa: E402
from mathutils import Vector  # noqa: E402

G = globals()
EXPORT = pc.flag(G, 'EXPORT')

KIT_ID = 'police_kit'
NAMES = ['Barrier', 'Cone', 'SpikeStrip', 'Sign']
SLOTS = {'Barrier': (-2.30, 0.0, 0.0), 'Cone': (-0.45, 0.0, 0.0), 'SpikeStrip': (0.75, 0.0, 0.0),
         'Sign': (2.20, 0.0, 0.0)}
GLB_PATH = os.path.join(pc.GLB_DIR, KIT_ID + '.glb')
META_PATH = os.path.join(pc.GLB_DIR, KIT_ID + '_meta.json')

MATS = dict(
    KitWhite=dict(base=(0.80, 0.80, 0.78), roughness=0.45),
    KitNavy=dict(base=pc.NAVY, roughness=0.40),
    KitAmber=dict(base=pc.AMBER, roughness=0.45),
    KitOrange=dict(base=(0.95, 0.17, 0.02), roughness=0.50),
    KitRubber=dict(base=(0.022, 0.022, 0.024), roughness=0.85),
    KitSteel=dict(base=(0.60, 0.62, 0.64), metallic=0.9, roughness=0.34),
    KitLamp=dict(base=(0.90, 0.40, 0.03), roughness=0.30, emission=(1.0, 0.45, 0.03), strength=1.2),
)
EMBLEM_MAP = {'LiveryAmber': 'KitAmber', 'LiveryNavy': 'KitWhite', 'LiveryWhite': 'KitNavy'}
UP = Vector((0.0, 0.0, 1.0))


def circ(r, n, c=(0.0, 0.0)):
    return [(c[0] + r * math.cos(2 * math.pi * k / n), c[1] + r * math.sin(2 * math.pi * k / n)) for k in range(n)]


def lathe(zr, mats, n=16, c=(0.0, 0.0), cap0=False, cap1=True):
    """Stack of round frustums about a vertical axis: zr = [(z, r), ...] rising, mats = key or one key per segment."""
    p = ck.Part()
    last = len(zr) - 2
    for i in range(last + 1):
        (z0, r0), (z1, r1) = zr[i], zr[i + 1]
        m = mats[i] if isinstance(mats, (list, tuple)) else mats
        p.extend(ck.sweep_axis('z', [z0, z1], [circ(r0, n, c), circ(r1, n, c)], m, cap0=cap0 and i == 0,
                               cap1=cap1 and i == last))
    return p


def rim(P, x0, x1, y0, y1, z0, z1, mat):
    """The four edge faces of an upright board (its two big faces are filled by the caller)."""
    s = len(P.f)
    i = [P.vert(v) for v in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                             (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
    for q in ((0, 1, 2, 3), (4, 5, 6, 7), (0, 3, 7, 4), (1, 2, 6, 5)):
        P.face([i[k] for k in q], mat)
    P.orient(s, ref=Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)))


# ---------------------------------------------------------------------------------------------------- Barrier
def barrier():
    P = ck.Part()
    HW = 1.20                                   # half width of the boards
    YB0, YB1 = 0.026, 0.048                     # back / front face of the boards (bolted to the front of the posts)
    for sx in (-1, 1):
        x = sx * 0.92
        P.extend(ck.abox((x - 0.025, -0.025, 0.020), (x + 0.025, 0.025, 0.915), 'KitSteel'))        # post
        P.extend(ck.abox((x - 0.034, -0.360, 0.000), (x + 0.034, 0.360, 0.045), 'KitSteel'))        # foot bar
        for sy in (-1, 1):
            P.extend(ck.abox((x - 0.046, sy * 0.365 - 0.055, 0.0), (x + 0.046, sy * 0.365 + 0.055, 0.054),
                             'KitRubber'))                                                           # end pads
            P.extend(ck.box_between((x, sy * 0.300, 0.040), (x, sy * 0.020, 0.350), 0.030, 0.020, 'KitSteel',
                                    up=(1, 0, 0)))                                                   # struts
    # top board: diagonal navy / white stripes on both faces
    z0, z1 = 0.730, 0.940
    rim(P, -HW, HW, YB0, YB1, z0, z1, 'KitWhite')
    pc.stripes(P, (0, YB1, 0), (-1, 0, 0), UP, -HW, HW, z0, z1, 0.20, 'KitNavy', 'KitWhite', slant=1.0)
    pc.stripes(P, (0, YB0, 0), (1, 0, 0), UP, -HW, HW, z0, z1, 0.20, 'KitNavy', 'KitWhite', slant=1.0)
    # lower board: navy with amber edges and white ROAD WARDENS on both faces
    z0, z1, e = 0.400, 0.630, 0.026
    rim(P, -HW, HW, YB0, YB1, z0, z1, 'KitNavy')
    for (y, r) in ((YB1, (-1, 0, 0)), (YB0, (1, 0, 0))):
        o = (0.0, y, 0.0)
        pc.quad(P, o, r, UP, -HW, HW, z0, z0 + e, 'KitAmber')
        pc.quad(P, o, r, UP, -HW, HW, z0 + e, z1 - e, 'KitNavy')
        pc.quad(P, o, r, UP, -HW, HW, z1 - e, z1, 'KitAmber')
        P.extend(pf.flat_text('ROAD WARDENS', (0.0, y, (z0 + z1) / 2), r, UP, 0.021, 'KitWhite', lift=0.003))
    # amber lamps on the ends of the top board
    for sx in (-1, 1):
        c = (sx * 1.06, (YB0 + YB1) / 2)
        P.extend(lathe([(0.940, 0.034), (0.962, 0.034)], 'KitRubber', n=12, c=c, cap1=False))
        P.extend(lathe([(0.962, 0.046), (1.010, 0.046), (1.034, 0.030)], 'KitLamp', n=12, c=c, cap0=True))
    return P


# ---------------------------------------------------------------------------------------------------- Cone
def cone():
    P = ck.Part()
    P.extend(ck.rbox('z', 0.0, 0.030, (0.0, 0.0), 0.40, 0.40, 0.055, 'KitRubber', n=2))

    def r_at(z):
        return 0.130 - (z - 0.045) * (0.100 / 0.655)
    zs = [0.045, 0.330, 0.460, 0.530, 0.610, 0.700]
    zr = [(0.028, 0.160), (0.045, 0.130)] + [(z, r_at(z)) for z in zs[1:]] + [(0.708, 0.020)]
    mats = ['KitOrange', 'KitOrange', 'KitWhite', 'KitOrange', 'KitWhite', 'KitOrange', 'KitOrange']
    P.extend(lathe(zr, mats, n=20))
    return P


# ---------------------------------------------------------------------------------------------------- SpikeStrip
SPIKE_PITCH = 0.125
SPIKE_ROWS = ((-0.085, 0.03125), (0.0, 0.09375), (0.085, 0.03125))     # (y, x offset of the first spike)


def spike_strip():
    P = ck.Part()
    prof = [(-0.175, 0.0), (0.175, 0.0), (0.175, 0.006), (0.140, 0.016), (-0.140, 0.016), (-0.175, 0.006)]
    mats = ['KitRubber', 'KitAmber', 'KitAmber', 'KitRubber', 'KitAmber', 'KitAmber']
    P.extend(ck.sweep_axis('x', [-0.5, 0.5], prof, mats, cap_mat='KitRubber'))
    for (y, x0) in SPIKE_ROWS:
        P.extend(ck.abox((-0.5, y - 0.017, 0.014), (0.5, y + 0.017, 0.021), 'KitSteel'))            # rail
        for i in range(8):
            c = (-0.5 + x0 + SPIKE_PITCH * i, y)
            P.extend(lathe([(0.019, 0.0115), (0.027, 0.0085), (0.066, 0.0016)], 'KitSteel', n=6, c=c))
    return P


# ---------------------------------------------------------------------------------------------------- Sign
def sign():
    P = ck.Part()
    Wd, Ls, T = 0.80, 1.12, 0.022               # panel width, slant length, thickness
    ang = math.radians(15.0)
    HW = Wd / 2
    inner = {}
    for sy in (1, -1):
        u = Vector((0.0, -sy * math.sin(ang), math.cos(ang)))        # up the panel
        r = Vector((-sy, 0.0, 0.0))                                   # reading direction seen from outside
        nrm = r.cross(u)                                              # outward
        o = Vector((0.0, sy * (Ls * math.sin(ang) + T), 0.0))         # ground line of the outer face
        b0 = 0.100                                                    # the panel starts above two short legs
        # outer face
        pc.quad(P, o, r, u, -HW, HW, b0, 0.150, 'KitWhite')
        pc.stripes(P, o, r, u, -HW, HW, 0.150, 0.310, 0.16, 'KitAmber', 'KitNavy', slant=1.0)
        pc.quad(P, o, r, u, -HW, HW, 0.310, 0.860, 'KitWhite')
        pc.quad(P, o, r, u, -HW, HW, 0.860, 1.080, 'KitNavy')
        pc.quad(P, o, r, u, -HW, HW, 1.080, Ls, 'KitWhite')
        P.extend(pf.flat_text('ROAD', o + u * 0.715, r, u, 0.019, 'KitNavy', lift=0.003))
        P.extend(pf.flat_text('CLOSED', o + u * 0.490, r, u, 0.019, 'KitNavy', lift=0.003))
        P.extend(pf.flat_text('SRW', o + r * 0.105 + u * 0.970, r, u, 0.017, 'KitWhite', lift=0.003))
        emb = pc.flat_emblem(o + r * -0.215 + u * 0.935, r, u, 0.050, lift=0.003)
        emb.m = [EMBLEM_MAP[m] for m in emb.m]
        P.extend(emb)
        # inner face + edges
        s = len(P.f)
        oi = o - nrm * T
        c = [oi + r * a + u * b for (a, b) in ((-HW, b0), (HW, b0), (HW, Ls), (-HW, Ls))]
        f = [o + r * a + u * b for (a, b) in ((-HW, b0), (HW, b0), (HW, Ls), (-HW, Ls))]
        ci = [P.vert(v) for v in c]
        fi = [P.vert(v) for v in f]
        P.face(ci, 'KitSteel')
        for k in range(4):
            k2 = (k + 1) % 4
            P.face((fi[k], fi[k2], ci[k2], ci[k]), 'KitNavy')
        P.orient(s, ref=o - nrm * (T / 2) + u * ((b0 + Ls) / 2))
        # legs
        for a in (-0.31, 0.31):
            p0 = o - nrm * (T / 2) + r * a
            P.extend(ck.box_between(p0, p0 + u * (b0 + 0.01), 0.070, T, 'KitNavy', up=nrm))
        inner[sy] = oi
        last_u = u
    # spreader bars + hinge
    for sx in (-1, 1):
        x = sx * (HW - 0.014)
        pa = inner[1] + Vector((0.0, -math.sin(ang), math.cos(ang))) * 0.42
        pb = inner[-1] + Vector((0.0, math.sin(ang), math.cos(ang))) * 0.42
        P.extend(ck.box_between((x, pa.y, pa.z), (x, pb.y, pb.z), 0.022, 0.006, 'KitSteel'))
    ztop = Ls * math.cos(ang)
    P.extend(ck.rod((-HW - 0.004, 0.0, ztop), (HW + 0.004, 0.0, ztop), 0.013, 'KitSteel', n=8))
    return P


BUILDERS = {'Barrier': barrier, 'Cone': cone, 'SpikeStrip': spike_strip, 'Sign': sign}


def build():
    col = ck.reset_car_collection(KIT_ID, pc.GROUP)
    mats = pc.make_materials(MATS, KIT_ID)
    objs = []
    for name in NAMES:
        part = BUILDERS[name]()
        for v in part.v:
            v.z = max(v.z, 0.0)
        ob = pc.make_object('%s__%s' % (name, KIT_ID), part, mats, col, location=SLOTS[name])
        objs.append(ob)
    bpy.context.view_layer.update()
    return col, objs


def report(objs):
    out = {}
    for ob in objs:
        me = ob.data
        xs = [v.co for v in me.vertices]
        lo = [min(v[k] for v in xs) for k in range(3)]
        hi = [max(v[k] for v in xs) for k in range(3)]
        out[ob.name.split('__')[0]] = dict(
            tris=sum(len(p.vertices) - 2 for p in me.polygons),
            size=[round(hi[k] - lo[k], 4) for k in range(3)],
            lo=[round(v, 4) for v in lo], hi=[round(v, 4) for v in hi],
            materials=[m.name for m in me.materials])
    return out


def export(objs, rep):
    res, ver = pc.export_props(objs, GLB_PATH)
    props = {}
    for name in NAMES:
        n = ver['per_node'][name]
        props[name] = dict(
            aabb_min=n['min'], aabb_max=n['max'],
            size=[round(n['max'][k] - n['min'][k], 4) for k in range(3)],
            tris=n['tris'], materials=rep[name]['materials'])
    props['SpikeStrip'].update(tile_axis='x', tile_length=1.0, spike_pitch=SPIKE_PITCH,
                               spike_rows_z=[-y for (y, _x) in SPIKE_ROWS], spike_tip_height=0.066)
    props['Barrier'].update(lamps=[[-1.06, 0.99, -0.037], [1.06, 0.99, -0.037]], lamp_material='KitLamp_' + KIT_ID)
    meta = dict(
        file='res://assets/imported/police/%s.glb' % KIT_ID, generator='tools/blender/police/police_kit.py',
        axes='Godot coordinates (+Y up); every prop has its origin on the ground at the centre of its footprint and '
             'its front facing -Z (Blender +Y); the barrier and the sign are lettered on both faces',
        nodes=NAMES, material_suffix='_' + KIT_ID, glb_bytes=ver['bytes'], tris_total=ver['tris_total'], props=props)
    with open(META_PATH, 'w', encoding='utf-8') as fh:
        json.dump(meta, fh, indent=2)
    return res, ver, meta


if __name__ == '__main__':
    COL, OBJS = build()
    REP = report(OBJS)
    for k in NAMES:
        print(k, REP[k])
    print('names', pc.qa_names(COL))
    if EXPORT:
        RES, VER, META = export(OBJS, REP)
        print('export', RES, VER['bytes'], 'top', VER['top_level'], 'tris', VER['tris_total'])
        print('materials', VER['materials'], 'emissive', VER['emissive'])
        for k in NAMES:
            print(k, VER['per_node'][k])
