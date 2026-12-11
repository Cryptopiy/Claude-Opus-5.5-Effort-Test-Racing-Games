"""Warden Skyeye - light patrol helicopter of the Sunward Road Wardens (police asset #4, task 6).

An original design built from scratch with the car_kit primitives: an egg-shaped cabin pod lofted into a slim tail
boom, engine cowling with the rotor mast, swept fin with a ventral fin, stabiliser with end plates, skid landing gear,
four-blade main rotor, two-blade tail rotor, navigation lights and a gimbal searchlight under the nose. Livery of the
Road Wardens: white upper body, navy belly sweeping up behind the cabin, one amber band, navy fin with the emblem,
ROAD WARDENS along the tail boom, unit number on the belly and on the engine cowling.

Root Empty `police_heli` = centre of the cabin floor, nose toward Blender +Y (Godot -Z). Objects: Body, Glass, Skids,
Rotor_Main (origin at the hub, blades in the local XY plane, spins about local Z = Godot Y), Rotor_Tail (origin at its
hub, spins about local X), Lights_Nav (NavRed / NavGreen / NavWhite), Searchlight (origin at the gimbal pivot,
SearchlightLens), Socket_Searchlight (at the lens), Socket_Tail (tail light).

Built under SUNWARD_GODOT/Police/Police_police_heli, exported to assets/imported/police/police_heli.glb + .json.

    python tools/gfx/bl.py tools/blender/police/police_heli.py [EXPORT=1] [KEEP_SOLO=1] [QA=0]
"""
import sys
import os
import math
import bisect
import importlib
import types

PROJECT = r"<project-dir>"
for _sub in (('tools', 'blender'), ('tools', 'blender', 'police')):
    _p = os.path.join(PROJECT, *_sub)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import bpy  # noqa: E402
import bmesh  # noqa: E402
import car_kit as ck  # noqa: E402
import police_common as pc  # noqa: E402
importlib.reload(pc)
from mathutils import Vector, Matrix  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

G = globals()
EXPORT, KEEP_SOLO, QA = pc.flag(G, 'EXPORT'), pc.flag(G, 'KEEP_SOLO'), pc.flag(G, 'QA', True)

HELI_ID = 'police_heli'
HELI_NAME = 'Warden Skyeye'
UNIT = '01'

# ---------------------------------------------------------------- layout (metres; origin = centre of the cabin floor)
# fuselage stations tail -> nose: y, top, bottom, half width, height of the widest point, superellipse exponent
FUSE = [
    (-7.60, 1.250, 1.130, 0.028, 1.190, 2.0),
    (-7.30, 1.320, 1.060, 0.105, 1.190, 2.0),
    (-6.00, 1.310, 0.950, 0.170, 1.130, 2.0),
    (-4.50, 1.290, 0.830, 0.220, 1.060, 2.0),
    (-3.20, 1.280, 0.720, 0.270, 1.000, 2.0),
    (-2.70, 1.320, 0.520, 0.340, 0.940, 2.0),
    (-2.20, 1.400, 0.160, 0.520, 0.780, 2.2),
    (-1.70, 1.470, -0.140, 0.720, 0.620, 2.4),
    (-1.10, 1.520, -0.260, 0.840, 0.560, 2.6),
    (-0.40, 1.540, -0.280, 0.870, 0.540, 2.6),
    (0.30, 1.530, -0.280, 0.870, 0.520, 2.6),
    (0.90, 1.480, -0.280, 0.850, 0.480, 2.5),
    (1.35, 1.360, -0.270, 0.790, 0.420, 2.4),
    (1.75, 1.170, -0.230, 0.690, 0.360, 2.3),
    (2.05, 0.950, -0.160, 0.550, 0.320, 2.2),
    (2.25, 0.720, -0.050, 0.380, 0.300, 2.1),
    (2.36, 0.520, 0.100, 0.200, 0.300, 2.0),
    (2.39, 0.430, 0.180, 0.110, 0.300, 2.0),
    (2.40, 0.360, 0.240, 0.045, 0.300, 2.0),
]
# engine cowling on the roof (its lower half is buried in the pod)
COWL = [
    (-3.25, 1.335, 1.200, 0.060, 1.270, 2.0),
    (-3.00, 1.420, 1.200, 0.160, 1.300, 2.0),
    (-2.50, 1.660, 1.250, 0.300, 1.380, 2.3),
    (-1.90, 1.840, 1.300, 0.420, 1.420, 2.8),
    (-1.20, 1.900, 1.340, 0.480, 1.420, 3.0),
    (-0.25, 1.900, 1.340, 0.480, 1.420, 3.0),
    (0.25, 1.800, 1.340, 0.420, 1.420, 2.8),
    (0.55, 1.620, 1.340, 0.260, 1.420, 2.3),
    (0.72, 1.500, 1.360, 0.100, 1.430, 2.0),
]
N_FUSE, N_COWL = 36, 24
NOSE_Y, BOOM_END_Y = FUSE[-1][0], FUSE[0][0]
Y_COLLAR = -2.95                 # behind this the tail boom stays white (lettering)
Y_BULK = -1.20                   # rear bulkhead of the cabin
SHELL_D = 0.030                  # cabin wall thickness (inner shell inset)
HUB = Vector((0.0, -0.25, 2.24))             # main rotor hub
ROTOR_R, ROTOR_CHORD, BLADES = 5.20, 0.29, 4
TR_HUB = Vector((-0.21, -7.42, 1.62))        # tail rotor hub (left side of the fin)
TR_R = 0.80
LAMP = Vector((0.0, 1.45, -0.485))           # searchlight gimbal pivot
LAMP_TILT = 32.0                             # deg below the horizon, pointing forward
FIN = [(-6.55, 1.26), (-7.19, 2.42), (-7.757, 2.42), (-7.62, 1.20), (-7.50, 0.62), (-7.18, 0.62), (-6.75, 1.02)]
FIN_CAP = [(-7.19, 2.42), (-7.30, 2.62), (-7.78, 2.62), (-7.757, 2.42)]
FIN_T = 0.035                                # fin half thickness
STAB_Y, STAB_Z, STAB_X = -5.75, 1.135, 1.00  # horizontal stabiliser: chord centre, height, half span
SKID_X, SKID_Z, SKID_R = 1.08, -0.82, 0.045
CROSS_Y = (0.95, -1.00)

# side view (y, z) outlines of the glass; every edge is a cutting plane, so they must be convex
WINDSCREEN = [(2.60, 0.455), (2.60, 1.90), (1.06, 1.90), (1.16, 0.585)]
DOOR_WIN = [(1.045, 0.630), (0.995, 1.300), (0.080, 1.300), (0.080, 0.717)]
REAR_WIN = [(-0.030, 0.727), (-0.030, 1.300), (-0.780, 1.300), (-0.960, 1.120), (-0.960, 0.810)]
POST_X = 0.032                               # half width of the windscreen centre post
LIVERY = pc.Livery(lines=[((2.60, 0.045), (-1.00, 0.215)), ((-1.00, 0.215), (-2.70, 1.950))], band=0.085)
KEYS = ['Paint', 'LiveryNavy', 'LiveryAmber', 'Glass']
BODY_KEYS = ['Paint', 'LiveryNavy', 'LiveryAmber', 'LiveryWhite', 'Trim', 'Interior', 'RotorHub']
DECAL = 0.005                                # decal lift: the helicopter is seen from 40 m and more


def materials():
    m = pc.livery_materials({})
    for k in ('LightbarRed', 'LightbarBlue', 'LightbarHousing', 'StrobeRed', 'StrobeBlue', 'LiveryText'):
        m.pop(k, None)
    m['Paint'] = dict(base=pc.PAINT_WHITE, metallic=0.0, roughness=0.30, coat=0.7, coat_rough=0.04)
    m['Trim'] = dict(base=(0.018, 0.018, 0.020), roughness=0.45)
    m['Interior'] = dict(base=(0.050, 0.052, 0.058), roughness=0.85)
    m['Glass'] = dict(base=(0.008, 0.011, 0.014), roughness=0.04, alpha=0.55, double_sided=True)
    m['Rotor'] = dict(base=(0.040, 0.041, 0.045), metallic=0.2, roughness=0.50)
    m['RotorHub'] = dict(base=(0.34, 0.35, 0.37), metallic=0.9, roughness=0.42)
    m['NavRed'] = dict(base=(0.50, 0.012, 0.010), roughness=0.2, emission=(1.0, 0.030, 0.020), strength=2.0)
    m['NavGreen'] = dict(base=(0.010, 0.45, 0.060), roughness=0.2, emission=(0.030, 1.0, 0.120), strength=2.0)
    m['NavWhite'] = dict(base=(0.80, 0.80, 0.80), roughness=0.2, emission=(1.0, 1.0, 1.0), strength=2.0)
    m['SearchlightLens'] = dict(base=(0.85, 0.90, 1.0), roughness=0.1, emission=(0.86, 0.93, 1.0), strength=3.0)
    return m


# ---------------------------------------------------------------- loft helpers
def pchip(xs, ys):
    """Monotone cubic interpolation (no overshoot between the stations)."""
    n = len(xs)
    h = [xs[i + 1] - xs[i] for i in range(n - 1)]
    d = [(ys[i + 1] - ys[i]) / h[i] for i in range(n - 1)]
    m = [0.0] * n
    m[0], m[-1] = d[0], d[-1]
    for i in range(1, n - 1):
        if d[i - 1] * d[i] > 0:
            w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])

    def f(x):
        i = max(0, min(n - 2, bisect.bisect_right(xs, x) - 1))
        t = (x - xs[i]) / h[i]
        t2, t3 = t * t, t * t * t
        return ((2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h[i] * m[i] + (-2 * t3 + 3 * t2) * ys[i + 1] +
                (t3 - t2) * h[i] * m[i + 1])
    return f


def table(keys):
    ys = [k[0] for k in keys]
    fs = [pchip(ys, [k[j] for k in keys]) for j in range(1, 6)]
    return lambda y: tuple(f(y) for f in fs)          # top, bottom, half width, widest height, exponent


def stations(keys, step):
    out = []
    for a, b in zip(keys[:-1], keys[1:]):
        n = max(1, int(round((b[0] - a[0]) / step((a[0] + b[0]) / 2))))
        out.extend(a[0] + (b[0] - a[0]) * i / n for i in range(n))
    out.append(keys[-1][0])
    return out


def section(zt, zb, a, zc, e, n, inset=0.0):
    """Closed (x, z) outline: superellipse with separate upper / lower half heights; point 0 = top centre."""
    a, zt, zb = a - inset, zt - inset, zb + inset
    pts = []
    for k in range(n):
        th = 2 * math.pi * k / n
        s, c = math.sin(th), math.cos(th)
        b = (zt - zc) if c >= 0 else (zc - zb)
        pts.append((a * math.copysign(abs(s) ** (2.0 / e), s), zc + b * math.copysign(abs(c) ** (2.0 / e), c)))
    return pts


def half_width(par, z, inset=0.0):
    """Half width of a section at height z (0 outside its height range)."""
    zt, zb, a, zc, e = par
    a, zt, zb = a - inset, zt - inset, zb + inset
    b = (zt - zc) if z >= zc else (zc - zb)
    q = abs(z - zc) / b
    return 0.0 if q >= 1.0 else a * (1.0 - q ** e) ** (1.0 / e)


FUSE_AT, COWL_AT = table(FUSE), table(COWL)


def loft(keys, at, n, step):
    ys = stations(keys, step)
    return ck.sweep_axis('y', ys, [section(*at(y), n) for y in ys], 'Paint')


def to_bm(part):
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in part.v]
    for f, m in zip(part.f, part.m):
        try:
            face = bm.faces.new([vs[i] for i in f])
        except ValueError:
            continue
        face.material_index = KEYS.index(m)
    bm.normal_update()
    return bm


def from_bm(bm, pick, mat=None, flip=False, offset=0.0):
    """Faces of a bmesh for which pick(face) is true -> Part (shared vertices, material by index or `mat`)."""
    part = ck.Part()
    vmap = {}
    for f in bm.faces:
        if not pick(f):
            continue
        idx = []
        for v in f.verts:
            if v.index not in vmap:
                vmap[v.index] = part.vert(v.co - v.normal * offset)
            idx.append(vmap[v.index])
        part.face(tuple(reversed(idx)) if flip else idx, mat or KEYS[f.material_index])
    return part


# ---------------------------------------------------------------- windows + livery of the lofted skins
def _inside(poly, y, z):
    s = 0
    for a, b in zip(poly, poly[1:] + poly[:1]):
        cr = (b[0] - a[0]) * (z - a[1]) - (b[1] - a[1]) * (y - a[0])
        if abs(cr) < 1e-9:
            continue
        if s == 0:
            s = 1 if cr > 0 else -1
        elif (cr > 0) != (s > 0):
            return False
    return True


class Scheme:
    """Cut planes + material of every skin face (duck-types pc.Livery for pc.paint_shell)."""

    def __init__(self, windows, collar=True):
        self.windows = windows
        self.collar = collar                 # False: the navy wedge runs on to the end of the part (cowling tail)

    def planes(self):
        out = list(LIVERY.planes())
        if self.collar:
            out.append((Vector((0, Y_COLLAR, 0)), Vector((0, 1, 0)), lambda c: abs(c.y - Y_COLLAR) < 0.6))
        if self.windows:
            out.append((Vector((0, Y_BULK, 0)), Vector((0, 1, 0)), lambda c: abs(c.y - Y_BULK) < 0.4))
        for poly in self.windows:
            y0, y1 = min(p[0] for p in poly) - 0.2, max(p[0] for p in poly) + 0.2
            z0, z1 = min(p[1] for p in poly) - 0.2, max(p[1] for p in poly) + 0.2

            def near(c, y0=y0, y1=y1, z0=z0, z1=z1):
                return y0 < c.y < y1 and z0 < c.z < z1
            for a, b in zip(poly, poly[1:] + poly[:1]):
                out.append((Vector((0, a[0], a[1])), Vector((0, -(b[1] - a[1]), b[0] - a[0])).normalized(), near))
        if self.windows:
            for sx in (-1, 1):
                out.append((Vector((sx * POST_X, 0, 0)), Vector((1, 0, 0)),
                            lambda c: _inside(WINDSCREEN, c.y, c.z) and abs(c.x) < 0.3))
        return out

    def classify(self, c, n):
        for poly in self.windows:
            if _inside(poly, c.y, c.z) and not (poly is WINDSCREEN and abs(c.x) < POST_X):
                return 'Glass'
        if self.collar and c.y < Y_COLLAR:
            return None
        return LIVERY.classify(c, n)


def paint(bm, windows, collar=True):
    return pc.paint_shell(types.SimpleNamespace(shell=types.SimpleNamespace(bm=bm)), Scheme(windows, collar), keys=KEYS)


def project_text(tree, text, center, right, up, px, mat, direction, cell=0.07):
    """Lettering projected onto the skin along `direction` (the viewer looks along it); right x up = -direction."""
    r, u, d = Vector(right).normalized(), Vector(up).normalized(), Vector(direction).normalized()
    o = Vector(center) - r * (pc.pf.width_px(text) * px / 2) - u * (pc.pf.ROWS * px / 2)
    part = ck.Part()

    def hit(a, b):
        loc = tree.ray_cast(o + r * a + u * b - d * 6.0, d)[0]
        return None if loc is None else loc - d * DECAL
    for (x0, y0, x1, y1) in pc.pf.runs(text):
        nx = max(1, int(math.ceil((x1 - x0) * px / cell)))
        ny = max(1, int(math.ceil((y1 - y0) * px / cell)))
        grid = [[hit((x0 + (x1 - x0) * i / nx) * px, (y0 + (y1 - y0) * j / ny) * px) for i in range(nx + 1)]
                for j in range(ny + 1)]
        for j in range(ny):
            for i in range(nx):
                q = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
                if all(p is not None for p in q):
                    part.face([part.vert(p) for p in q], mat)
    for fi in range(len(part.f)):
        if part.face_normal(fi).dot(d) > 0:
            part.f[fi] = tuple(reversed(part.f[fi]))
    return part


# ---------------------------------------------------------------- parts
def skins(info):
    """Fuselage + cowling skins with the windows and the livery cut in. Returns (body Part, glass Part, BVH)."""
    fuse = to_bm(loft(FUSE, FUSE_AT, N_FUSE, lambda y: 0.45 if y < -3.2 else (0.13 if y < 2.2 else 0.05)))
    info['fuselage_faces'] = paint(fuse, [WINDSCREEN, DOOR_WIN, REAR_WIN])
    cowl = to_bm(loft(COWL, COWL_AT, N_COWL, lambda y: 0.16))
    info['cowl_faces'] = paint(cowl, [], collar=False)
    gi = KEYS.index('Glass')
    for bm in (fuse, cowl):
        bm.verts.index_update()
        bm.normal_update()
    body = from_bm(fuse, lambda f: f.material_index != gi)
    body.extend(from_bm(cowl, lambda f: True))
    glass = from_bm(fuse, lambda f: f.material_index == gi, mat='Glass')
    # cabin lining: the painted skin of the cabin again, 3 cm inside, facing inward
    body.extend(from_bm(fuse, lambda f: f.material_index != gi and f.calc_center_median().y > Y_BULK,
                        mat='Interior', flip=True, offset=SHELL_D))
    both = bmesh.new()
    for bm in (fuse, cowl):
        tmp = bpy.data.meshes.new('_tmp_heli')
        bm.to_mesh(tmp)
        both.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
        bm.free()
    tree = BVHTree.FromBMesh(both)
    both.free()
    return body, glass, tree


def cabin():
    """Bulkhead, floor, seats and instrument console behind the glass."""
    P = ck.Part()
    ring = [P.vert((x, Y_BULK, z)) for (x, z) in section(*FUSE_AT(Y_BULK), N_FUSE, inset=SHELL_D)]
    P.face(ring, 'Interior')
    if P.face_normal(len(P.f) - 1).y < 0:
        P.f[-1] = tuple(reversed(P.f[-1]))
    ys = [Y_BULK + (2.00 - Y_BULK) * k / 14 for k in range(15)]
    rows = []
    for y in ys:
        w = half_width(FUSE_AT(y), 0.0, SHELL_D) - 0.004
        rows.append((P.vert((-w, y, 0.0)), P.vert((w, y, 0.0))))
    s = len(P.f)
    for a, b in zip(rows[:-1], rows[1:]):
        P.face((a[0], a[1], b[1], b[0]), 'Interior')
    for fi in range(s, len(P.f)):
        if P.face_normal(fi).z < 0:
            P.f[fi] = tuple(reversed(P.f[fi]))
    for sx in (-1, 1):                                    # two front seats
        x = sx * 0.37
        P.extend(ck.rbox('x', x - 0.23, x + 0.23, (0.62, 0.300), 0.50, 0.14, 0.04, 'Trim', n=2))
        P.extend(ck.rbox('x', x - 0.23, x + 0.23, (0.345, 0.760), 0.12, 0.84, 0.04, 'Trim', n=2))
    P.extend(ck.rbox('x', -0.66, 0.66, (-0.56, 0.300), 0.46, 0.14, 0.04, 'Trim', n=2))       # rear bench
    P.extend(ck.rbox('x', -0.66, 0.66, (-0.83, 0.720), 0.12, 0.76, 0.04, 'Trim', n=2))
    P.extend(ck.rbox('x', -0.50, 0.50, (1.62, 0.480), 0.26, 0.34, 0.05, 'Trim', n=2))         # instrument console
    P.extend(ck.abox((-0.11, 1.05, 0.0), (0.11, 1.62, 0.34), 'Trim'))                         # centre pedestal
    return P


def top_gear():
    """Rotor mast, swash plate, exhaust and the two side intakes of the cowling."""
    P = ck.Part()
    c = (HUB.x, HUB.y)
    P.extend(pc.frustum(1.86, HUB.z - 0.08, 0.062, 0.052, 'Trim', n=12, center=c))
    P.extend(pc.frustum(1.99, 2.03, 0.170, 0.170, 'RotorHub', n=16, cap0=True, cap1=True, center=c))
    P.extend(pc.frustum(1.90, 1.99, 0.110, 0.150, 'Trim', n=16, center=c))
    P.extend(ck.tube((0.0, -2.05, 1.700), (0.0, -2.74, 1.815), 0.090, 0.074, 'RotorHub', 'Trim', n=14, inner_depth=0.12))
    for sx in (-1, 1):
        P.extend(ck.abox((sx * 0.36, -0.12, 1.38), (sx * 0.525, 0.30, 1.72), 'Trim'))
    return P


def tail():
    """Fin with ventral fin and tail skid, stabiliser with end plates, tail rotor gearbox, emblem on the fin."""
    P = ck.Part()
    P.extend(ck.sweep_axis('x', [-FIN_T, FIN_T], FIN, 'LiveryNavy'))
    P.extend(ck.sweep_axis('x', [-FIN_T, FIN_T], FIN_CAP, 'LiveryAmber'))
    P.extend(ck.rod((0.0, -7.26, 0.660), (0.0, -7.64, 0.480), 0.018, 'Trim', n=6))
    P.extend(ck.rbox('x', -STAB_X, STAB_X, (STAB_Y, STAB_Z), 0.42, 0.046, 0.020, 'Paint', n=2))
    plate = [(-5.47, 0.90), (-5.52, 1.37), (-5.96, 1.41), (-6.05, 0.86)]
    for sx in (-1, 1):
        P.extend(ck.sweep_axis('x', [sx * STAB_X - 0.018, sx * STAB_X + 0.018], plate, 'LiveryNavy'))
    P.extend(ck.ellipsoid((TR_HUB.x + 0.11, TR_HUB.y, TR_HUB.z), (0.10, 0.17, 0.12), 'Trim', nu=12, nv=6))
    P.extend(ck.rod((TR_HUB.x + 0.10, TR_HUB.y, TR_HUB.z), (TR_HUB.x - 0.03, TR_HUB.y, TR_HUB.z), 0.030, 'RotorHub', n=8))
    remap = {'LiveryNavy': 'LiveryWhite', 'LiveryWhite': 'LiveryNavy'}
    for sx in (-1, 1):
        emb = pc.flat_emblem((sx * FIN_T, -7.31, 1.88), (0, sx, 0), (0, 0, 1), 0.150, lift=0.008)
        emb.m = [remap.get(k, k) for k in emb.m]
        P.extend(emb)
    return P


def decals(tree):
    P = ck.Part()
    # ROAD WARDENS along the tail boom, both sides, following the boom axis
    y0, y1 = -3.45, -5.25
    z0, z1 = FUSE_AT(y0)[3], FUSE_AT(y1)[3]
    fwd = Vector((0.0, y0 - y1, z0 - z1)).normalized()
    upv = Vector((0.0, -fwd.z, fwd.y))
    c = Vector((0.0, (y0 + y1) / 2, (z0 + z1) / 2))
    P.extend(project_text(tree, 'ROAD WARDENS', c, fwd, upv, 0.0300, 'LiveryNavy', (-1, 0, 0)))
    P.extend(project_text(tree, 'ROAD WARDENS', c, -fwd, upv, 0.0300, 'LiveryNavy', (1, 0, 0)))
    # unit number: big on the belly (read from below with the nose away from the viewer), small on the cowling
    P.extend(project_text(tree, UNIT, (0.0, 0.05, 0.0), (-1, 0, 0), (0, 1, 0), 0.120, 'LiveryWhite', (0, 0, 1)))
    P.extend(project_text(tree, UNIT, (0.0, -0.80, 1.665), (0, 1, 0), (0, 0, 1), 0.030, 'LiveryNavy', (-1, 0, 0)))
    P.extend(project_text(tree, UNIT, (0.0, -0.80, 1.665), (0, -1, 0), (0, 0, 1), 0.030, 'LiveryNavy', (1, 0, 0)))
    return P


def skids():
    P = ck.Part()
    for sx in (-1, 1):
        x = sx * SKID_X
        ra, a1 = 0.42, math.radians(48.0)                     # upturned tip: an arc, then the straight runner
        path = [(x, 1.56 + ra * math.sin(a1 * k / 5), SKID_Z + ra * (1.0 - math.cos(a1 * k / 5))) for k in range(5, 0, -1)]
        path += [(x, 1.56, SKID_Z), (x, -1.62, SKID_Z)]
        P.extend(ck.rod_path(path, SKID_R, 'Trim', n=8))
        P.extend(ck.box_between((x, 0.20, SKID_Z + SKID_R + 0.012), (x, 0.90, SKID_Z + SKID_R + 0.012), 0.13, 0.016,
                                'Trim'))                                                      # step plate
    for y in CROSS_Y:
        zb = FUSE_AT(y)[1]
        pts = [(-SKID_X, y, SKID_Z), (-SKID_X + 0.07, y, SKID_Z + 0.13), (-0.80, y, zb - 0.20), (-0.46, y, zb + 0.035),
               (0.46, y, zb + 0.035), (0.80, y, zb - 0.20), (SKID_X - 0.07, y, SKID_Z + 0.13), (SKID_X, y, SKID_Z)]
        P.extend(ck.rod_path(ck.cr_resample(pts, closed=False, sub=3), 0.040, 'Trim', n=8))
    return P


def main_rotor():
    """Local coordinates: origin = hub centre, blades in the XY plane."""
    P = ck.Part()
    P.extend(pc.frustum(-0.085, 0.070, 0.150, 0.150, 'RotorHub', n=16, cap0=True, cap1=True))
    P.extend(pc.frustum(0.070, 0.130, 0.150, 0.060, 'RotorHub', n=16, cap1=True))
    blade = ck.Part()
    blade.extend(ck.box_between((0.10, 0.0, 0.0), (0.62, 0.0, 0.0), 0.100, 0.050, 'RotorHub'))
    blade.extend(ck.box_between((0.58, 0.025, 0.0), (ROTOR_R - 0.45, 0.025, 0.0), ROTOR_CHORD, 0.030, 'Rotor'))
    blade.extend(ck.box_between((ROTOR_R - 0.45, 0.025, 0.0), (ROTOR_R, 0.025, 0.0), ROTOR_CHORD, 0.030, 'LiveryAmber'))
    for k in range(BLADES):
        P.extend(blade.transformed(Matrix.Rotation(math.radians(45.0 + 360.0 * k / BLADES), 4, 'Z')))
    return P


def tail_rotor():
    """Local coordinates: origin = hub centre, blades in the YZ plane (spin axis X)."""
    P = ck.Part()
    P.extend(ck.rod((-0.050, 0.0, 0.0), (0.050, 0.0, 0.0), 0.055, 'RotorHub', n=10))
    for sg in (-1, 1):
        P.extend(ck.box_between((0.0, 0.0, sg * 0.040), (0.0, 0.0, sg * (TR_R - 0.14)), 0.130, 0.022, 'Rotor',
                                up=(1, 0, 0)))
        P.extend(ck.box_between((0.0, 0.0, sg * (TR_R - 0.14)), (0.0, 0.0, sg * TR_R), 0.130, 0.022, 'LiveryAmber',
                                up=(1, 0, 0)))
    return P


def nav_lights():
    """[(material, position, radii, where)] in root coordinates."""
    xs = half_width(FUSE_AT(-1.15), 0.58)
    zb = FUSE_AT(-1.35)[1]
    out = []
    for sx, mat in ((-1, 'NavRed'), (1, 'NavGreen')):
        out.append((mat, Vector((sx * (STAB_X + 0.030), -5.62, 1.150)), (0.030, 0.065, 0.035), 'stabiliser tip'))
        out.append((mat, Vector((sx * xs, -1.15, 0.58)), (0.035, 0.075, 0.040), 'cabin side'))
    out.append(('NavRed', Vector((0.0, -7.54, 2.635)), (0.040, 0.055, 0.040), 'beacon on the fin'))
    out.append(('NavWhite', Vector((0.0, -7.665, 1.360)), (0.042, 0.060, 0.036), 'tail light'))
    out.append(('NavWhite', Vector((0.0, -1.35, zb - 0.005)), (0.050, 0.050, 0.035), 'belly strobe'))
    return out


def lamp_dir():
    a = math.radians(LAMP_TILT)
    return Vector((0.0, math.cos(a), -math.sin(a)))


def searchlight():
    """Local coordinates: origin = gimbal pivot. Drum pointing forward-down in a yoke hanging from the belly."""
    P = ck.Part()
    d = lamp_dir()
    P.extend(ck.tube(-d * 0.13, d * 0.15, 0.150, 0.132, 'Trim', 'Trim', n=20, inner_depth=0.030))
    P.extend(ck.ellipsoid(-d * 0.13, (0.150, 0.150, 0.150), 'Trim', nu=20, nv=8))
    P.extend(ck.disc(d * 0.135, d, 0.131, 'SearchlightLens', n=20))
    top = 0.195
    for sx in (-1, 1):
        P.extend(ck.box_between((sx * 0.185, 0.0, -0.030), (sx * 0.185, 0.0, top), 0.060, 0.026, 'Trim', up=(1, 0, 0)))
        P.extend(ck.rod((sx * 0.140, 0.0, 0.0), (sx * 0.200, 0.0, 0.0), 0.026, 'Trim', n=8))
    P.extend(ck.box_between((-0.198, 0.0, top), (0.198, 0.0, top), 0.060, 0.026, 'Trim'))
    P.extend(ck.rod((0.0, 0.0, top), (0.0, 0.0, top + 0.075), 0.040, 'Trim', n=10))
    return P


# ---------------------------------------------------------------- assembly
def build():
    car = ck.CarAssembly(HELI_ID, HELI_NAME, materials(), group=pc.GROUP)
    body, glass, tree = skins(car.info)
    body.extend(cabin(), top_gear(), tail(), decals(tree))
    car.add('Body', body, mats=list(BODY_KEYS))
    car.add('Glass', glass, mats=['Glass'])
    car.add('Skids', skids(), mats=['Trim'])
    car.add('Rotor_Main', main_rotor(), location=HUB, mats=['Rotor', 'RotorHub', 'LiveryAmber'])
    car.add('Rotor_Tail', tail_rotor(), location=TR_HUB, mats=['Rotor', 'RotorHub', 'LiveryAmber'])
    nav = ck.Part()
    car.info['nav'] = nav_lights()
    for mat, pos, radii, where in car.info['nav']:
        nav.extend(ck.ellipsoid(pos, radii, mat, nu=10, nv=6))
    car.add('Lights_Nav', nav, mats=['NavRed', 'NavGreen', 'NavWhite'])
    car.add('Searchlight', searchlight(), location=LAMP, mats=['Trim', 'SearchlightLens'])
    car.socket('Socket_Searchlight', LAMP + lamp_dir() * 0.150)
    car.socket('Socket_Tail', (0.0, -7.725, 1.360))
    car.finalize()
    return car


def measure(car):
    Gd = ck.to_godot
    objs = [o for o in car.objects.values() if o.type == 'MESH']
    body = car.objects['Body']

    def aabb(obs):
        mn, mx = ck.world_aabb(obs)
        return {'min': [round(mn.x, 4), round(mn.z, 4), round(-mx.y, 4)], 'max': [round(mx.x, 4), round(mx.z, 4), round(-mn.y, 4)]}
    bmn, bmx = ck.world_aabb([body])
    amn, amx = ck.world_aabb(objs)
    smn, smx = ck.world_aabb([car.objects['Skids']])
    d = lamp_dir()
    return {
        'id': HELI_ID, 'name': HELI_NAME, 'class': 'light police patrol helicopter (single engine, skid gear)',
        'source_blend': 'Opus55ForzaUltracodeEffort.blend', 'collection': 'Police/Police_' + HELI_ID,
        'coordinate_system': 'Godot: x right, y up, z = -BlenderY (nose toward -z); metres; origin = centre of the '
                             'cabin floor',
        'length_fuselage': round(bmx.y - bmn.y, 4), 'length_overall': round(amx.y - amn.y, 4),
        'width_fuselage': round(2 * max(k[3] for k in FUSE), 4), 'width_skids': round(smx.x - smn.x, 4),
        'width_stabiliser': round(2 * STAB_X + 0.036, 4),
        'height': round(amx.z - amn.z, 4), 'skid_bottom_y': round(smn.z, 4), 'top_y': round(amx.z, 4),
        'rotor_main': {'node': 'Rotor_Main', 'position': Gd(HUB), 'radius': ROTOR_R, 'diameter': 2 * ROTOR_R,
                       'blades': BLADES, 'chord': ROTOR_CHORD, 'spin_axis_local_godot': [0.0, 1.0, 0.0]},
        'rotor_tail': {'node': 'Rotor_Tail', 'position': Gd(TR_HUB), 'radius': TR_R, 'blades': 2,
                       'spin_axis_local_godot': [1.0, 0.0, 0.0]},
        'searchlight': {'node': 'Searchlight', 'pivot': Gd(LAMP), 'lens': Gd(LAMP + d * 0.150),
                        'rest_direction': Gd(d), 'lens_radius': 0.131, 'lens_material': 'SearchlightLens'},
        'sockets': {n: Gd(car.objects[n].matrix_world.translation) for n in car.sockets},
        'nav_lights': [dict(material=m, position=Gd(p), where=w) for (m, p, r, w) in car.info['nav']],
        'body_aabb': aabb([body]), 'aabb': aabb(objs),
        'tris': ck.tri_counts(car),
        'materials': pc.used_materials(car),
        'default_paint': {'hex': pc.PAINT_HEX, 'linear_rgb': [round(c, 4) for c in pc.PAINT_WHITE], 'finish': 'gloss'},
        'police': dict(
            force='Sunward Road Wardens', unit=UNIT, role='air support',
            livery='Paint (code-paintable, default white) upper body, boom and stabiliser; LiveryNavy belly sweeping up '
                   'behind the cabin, fin, end plates and lettering; LiveryAmber band, fin cap and blade tips; '
                   'LiveryWhite belly number and emblem road line',
            lettering='ROAD WARDENS on both sides of the tail boom; unit number on the belly (read from below, nose '
                      'away from the viewer) and on both sides of the engine cowling',
            object_materials=pc.object_materials(car)),
    }


def export(car):
    glb = os.path.join(pc.GLB_DIR, HELI_ID + '.glb')
    js = os.path.join(pc.GLB_DIR, HELI_ID + '.json')
    res, info = ck.export_car(car, glb)
    ver = pc.verify_glb(glb, HELI_ID)
    data = measure(car)
    data['glb'] = {'path': 'res://assets/imported/police/%s.glb' % HELI_ID, 'bytes': info['file_size'],
                   'nodes': sorted(n['name'] for n in info['nodes']), 'materials': ver['materials'],
                   'tris': ver['tris_total'], 'node_translations': ver.get('node_translations')}
    ck.write_car_json(car, js, data)
    return res, ver, data


def qa(car):
    pc.solo(HELI_ID)
    try:
        q = {'backfaces_4000': pc.qa_backfaces(car)}
    finally:
        pc.restore_visibility()
    q['islands'] = pc.qa_islands(car.col.objects)
    q['bad_names'] = pc.qa_names(car.col)
    q['degenerate'] = {n: sum(1 for p in o.data.polygons if p.area < 1e-9) for n, o in car.objects.items()
                       if o.type == 'MESH'}
    return q


if __name__ == '__main__':
    HELI = build()
    bpy.context.view_layer.update()
    print('faces', HELI.info['fuselage_faces'], HELI.info['cowl_faces'])
    print('tris', ck.tri_counts(HELI))
    M = measure(HELI)
    print('dims fuselage %.3f overall %.3f width %.3f / skids %.3f height %.3f (skids %.3f .. top %.3f)'
          % (M['length_fuselage'], M['length_overall'], M['width_fuselage'], M['width_skids'], M['height'],
             M['skid_bottom_y'], M['top_y']))
    if QA:
        print('qa', qa(HELI))
    if EXPORT:
        RES, VER, DATA = export(HELI)
        print('export', RES, VER['bytes'], 'tris', VER['tris_total'], 'nodes', VER['root_children'])
        print('materials', VER['materials'], 'emissive', VER['emissive'])
        print('translations', VER['node_translations'])
        print('sockets', DATA['sockets'])
    if KEEP_SOLO:
        pc.solo(HELI_ID)
    else:
        pc.restore_visibility()
