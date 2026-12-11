"""Shared code of the police assets (task 6, "Sunward Road Wardens").

Everything lives under SUNWARD_GODOT/Police in the master file and is exported to assets/imported/police/.

Vehicles (police_patrol / police_interceptor / police_suv) are VARIANTS of the project's own procedural player cars
(tools/blender/cars/<base>.py, imported as modules without their main block - the same pattern as the city taxi in
tools/blender/traffic/taxi_city.py): the base body, glass, interior and lamps are built unchanged in the base script's
coordinates, the police equipment and the livery are added there, and a smooth re-proportioning warp (uniform scale,
width factor, cabin / overhang stretch with the wheel-arch zones kept rigid, optional roof drop) turns the result
into a different vehicle size. Nothing of the base car's collection is touched.

    base = load_base('aurelia_sedan')
    car = build_variant(base, 'police_patrol', 'Warden Patrol', materials=..., hook=..., warp=Warp(...))

Livery: the body shell is cut along the livery planes (bmesh bisect) and the faces get the fixed materials LiveryNavy /
LiveryAmber, so the two-tone has no decal and cannot z-fight; lettering, emblem and unit numbers are thin projected
patches (car_kit Surface.patch) 3 mm above the paint.
"""
import os
import sys
import math
import json
import random
import struct
import importlib
import importlib.util

import bpy
import bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

PROJECT = r"<project-dir>"
for _sub in (('tools', 'blender'), ('tools', 'blender', 'traffic'), ('tools', 'blender', 'police')):
    _p = os.path.join(PROJECT, *_sub)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import car_kit as ck  # noqa: E402
import police_font as pf  # noqa: E402
importlib.reload(pf)

GROUP = 'Police'
GLB_DIR = os.path.join(PROJECT, 'assets', 'imported', 'police')
DOC_DIR = os.path.join(PROJECT, 'docs', 'blender_police')
QA_DIR = os.path.join(PROJECT, 'qa_output', 'police', 'blender')
MASTER = os.path.join(PROJECT, 'Opus55ForzaUltracodeEffort.blend')
VEHICLES = ['police_patrol', 'police_interceptor', 'police_suv', 'police_heli']

# ---------------------------------------------------------------------------------------------------- livery colours
NAVY = (0.020, 0.050, 0.140)
AMBER = (0.930, 0.420, 0.040)
WHITE = (0.830, 0.830, 0.810)
TEXT = (0.014, 0.034, 0.100)
PAINT_WHITE = (0.807, 0.807, 0.790)          # default of the code-paintable Paint (#E8E8E6)
PAINT_HEX = '#E8E8E6'
LIVERY_KEYS = ['LiveryNavy', 'LiveryAmber', 'LiveryWhite', 'LiveryText']


def livery_materials(m=None):
    """Fixed (not code-painted) police materials added to a car_kit material dict."""
    m = {} if m is None else m
    m['LiveryNavy'] = dict(base=NAVY, metallic=0.0, roughness=0.34, coat=0.5, coat_rough=0.06)
    m['LiveryAmber'] = dict(base=AMBER, metallic=0.0, roughness=0.36, coat=0.4, coat_rough=0.08)
    m['LiveryWhite'] = dict(base=WHITE, metallic=0.0, roughness=0.36, coat=0.4, coat_rough=0.08)
    m['LiveryText'] = dict(base=TEXT, metallic=0.0, roughness=0.78)
    m['LightbarRed'] = dict(base=(0.50, 0.012, 0.010), roughness=0.16, emission=(1.0, 0.020, 0.012), strength=1.0)
    m['LightbarBlue'] = dict(base=(0.010, 0.040, 0.55), roughness=0.16, emission=(0.010, 0.085, 1.0), strength=1.3)
    m['LightbarHousing'] = dict(base=(0.016, 0.016, 0.018), roughness=0.42)
    m['StrobeRed'] = dict(base=(0.50, 0.012, 0.010), roughness=0.16, emission=(1.0, 0.020, 0.012), strength=1.0)
    m['StrobeBlue'] = dict(base=(0.010, 0.040, 0.55), roughness=0.16, emission=(0.010, 0.085, 1.0), strength=1.3)
    return m


def flag(g, name, default=False):
    """bl.py passes KEY=value as strings; treat 1 / true / yes as True."""
    v = g.get(name, default)
    if isinstance(v, str):
        return v.strip().lower() in ('1', 'true', 'yes', 'on')
    return bool(v)


# ---------------------------------------------------------------------------------------------------- visibility
_SOLO_GROUPS = ('Cars', 'Traffic', 'City', 'Police', 'Nature', 'Roadside', 'Settlements', 'Props', 'Landmarks')


def _vl_groups():
    root = bpy.context.view_layer.layer_collection.children.get('SUNWARD_GODOT')
    if root is None:
        return []
    return [root.children.get(g) for g in _SOLO_GROUPS if root.children.get(g) is not None]


def solo(keep):
    """View-layer exclude (no datablock change) of every Cars / Traffic / City / Police child collection except the
    names in `keep` (str or list; a police id like 'police_patrol' is expanded to 'Police_police_patrol')."""
    if isinstance(keep, str):
        keep = [keep]
    names = set()
    for k in keep:
        names.add(k)
        names.add('%s_%s' % (GROUP, k))
    out = []
    for g in _vl_groups():
        for lc in g.children:
            lc.exclude = lc.name not in names
            if lc.exclude:
                out.append(lc.name)
    bpy.context.view_layer.update()
    return out


def restore_visibility():
    for g in _vl_groups():
        for lc in g.children:
            lc.exclude = False
    bpy.context.view_layer.update()


# ---------------------------------------------------------------------------------------------------- base + warp
def load_base(base_id):
    """Import tools/blender/cars/<base_id>.py as a module without running its main block."""
    path = os.path.join(PROJECT, 'tools', 'blender', 'cars', base_id + '.py')
    spec = importlib.util.spec_from_file_location('_police_base_' + base_id, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class Warp:
    """Re-proportioning map from the base car's coordinates to the police vehicle's:
        x' = s * kx * x
        y' = s * (y + sum add_i * smoothstep(y0_i, y1_i, y) - c)     (c keeps the origin midway between the axles)
        z' = s * (z + sum add_j * smoothstep(z0_j, z1_j, z))
    y_add zones must stay clear of the wheel arches (the arches then only scale uniformly and stay round)."""

    def __init__(self, s=1.0, kx=1.0, y_add=(), z_add=(), axles=(1.0, -1.0)):
        self.s, self.kx = float(s), float(kx)
        self.y_add = [tuple(z) for z in y_add]
        self.z_add = [tuple(z) for z in z_add]
        self.c = 0.0
        self.c = (self._y(axles[0]) + self._y(axles[1])) / 2.0

    def _y(self, y):
        out = y
        for (y0, y1, add) in self.y_add:
            out += add * ck.smoothstep(y0, y1, y)
        return out

    def y(self, y):
        return self.s * (self._y(y) - self.c)

    def z(self, z):
        out = z
        for (z0, z1, add) in self.z_add:
            out += add * ck.smoothstep(z0, z1, z)
        return self.s * out

    def x(self, x):
        return self.s * self.kx * x

    def pt(self, p):
        return Vector((self.x(p[0]), self.y(p[1]), self.z(p[2])))

    def describe(self):
        return dict(scale=self.s, width_factor=self.kx, y_add=self.y_add, z_add=self.z_add, y_shift=round(self.c, 5))


RIGID = ('Wheel_', 'Caliper_', 'SteeringWheel')


def apply_warp(car, W):
    """Warp every mesh / socket of a finalized car. Wheels, calipers and the steering wheel stay rigid (uniform
    scale about their own origin, origin moved); everything else is warped per vertex."""
    for name, ob in car.objects.items():
        if ob.type == 'MESH':
            me = ob.data
            n = len(me.vertices)
            co = [0.0] * (3 * n)
            me.vertices.foreach_get('co', co)
            if name.startswith(RIGID):
                co = [c * W.s for c in co]
                ob.location = W.pt(ob.location)
            else:
                if ob.location.length > 1e-9 or any(abs(a) > 1e-9 for a in ob.rotation_euler):
                    raise RuntimeError('apply_warp: %s is not at the root origin' % ob.name)
                for i in range(n):
                    co[3 * i] = W.x(co[3 * i])
                    co[3 * i + 1] = W.y(co[3 * i + 1])
                    co[3 * i + 2] = W.z(co[3 * i + 2])
            me.vertices.foreach_set('co', co)
            me.update()
        else:
            ob.location = W.pt(ob.location)
    bpy.context.view_layer.update()


def build_variant(base, car_id, name, materials, hook, warp=None, wheels_hook=None):
    """base.build() with: the collection under SUNWARD_GODOT/Police/Police_<car_id>, `materials(mats)` applied to the
    base material dict (returns the dict), `hook(car)` called after the base details + interior and before the wheels
    (police equipment, livery; base coordinates), `wheels_hook(car, spec)` after the wheels were added (hub caps),
    then the warp. Returns the car_kit CarAssembly."""
    base.CAR_ID, base.CAR_NAME = car_id, name
    orig_ca = ck.CarAssembly
    orig_interior = base.interior
    orig_wheels = ck.add_wheels
    n0 = len(ck.BODY_MATS)

    def add_wheels(car, spec, axles):
        out = orig_wheels(car, spec, axles)
        if wheels_hook is not None:
            wheels_hook(car, spec)
        return out

    def car_assembly(cid, nm, mats, group=None):
        mats = materials(dict(mats))
        return orig_ca(cid, nm, mats, group=GROUP)

    def interior(car):
        orig_interior(car)
        hook(car)

    ck.CarAssembly = car_assembly
    ck.add_wheels = add_wheels
    base.interior = interior
    ck.BODY_MATS.extend(LIVERY_KEYS)
    try:
        out = base.build()
    finally:
        ck.CarAssembly = orig_ca
        ck.add_wheels = orig_wheels
        base.interior = orig_interior
        del ck.BODY_MATS[n0:]
    car = out[0] if isinstance(out, tuple) else out
    car.warp = warp
    if warp is not None:
        apply_warp(car, warp)
    bpy.context.view_layer.update()
    return car


# ---------------------------------------------------------------------------------------------------- livery
class Livery:
    """Two-tone regions in base coordinates.
    lines: [((y0, z0), (y1, z1)), ...] in the side view; navy = below ANY of the lines (their upper envelope);
           amber = within `band` (perpendicular thickness) above that envelope.
    bonnet: optional dict(x=half width or (half width at y0, at y1), y=(y0, y1), z=min height) -> navy panel on the
            bonnet top (upward faces only).
    extra: optional f(center, normal) -> material key or None, evaluated first."""

    def __init__(self, lines, band=0.06, bonnet=None, extra=None, extra_planes=()):
        self.lines = []
        self.spans = []                          # y range in which each line is the envelope (first / last: open)
        for i, (a, b) in enumerate(lines):
            a, b = Vector((a[0], a[1])), Vector((b[0], b[1]))
            if b.x < a.x:
                a, b = b, a
            d = (b - a).normalized()
            nrm = Vector((-d.y, d.x))            # unit normal pointing up (d.x > 0)
            self.lines.append((a, d, nrm))
            self.spans.append((a.x, b.x))
        if self.spans:
            lo = min(range(len(self.spans)), key=lambda k: self.spans[k][0])
            hi = max(range(len(self.spans)), key=lambda k: self.spans[k][1])
            self.spans[lo] = (-1e9, self.spans[lo][1])
            self.spans[hi] = (self.spans[hi][0], 1e9)
        self.band = band
        if bonnet and not isinstance(bonnet['x'], (tuple, list)):
            bonnet = dict(bonnet, x=(bonnet['x'], bonnet['x']))
        self.bonnet = bonnet
        self.extra = extra
        self.extra_planes = list(extra_planes)

    def _h(self, y, z):
        """Signed perpendicular height above the navy envelope (min over the lines of the height above each)."""
        p = Vector((y, z))
        return min((p - a).dot(nrm) for (a, d, nrm) in self.lines)

    def planes(self):
        """[(point, normal, predicate(face centre) or None)]: the cuts, each limited to the faces it matters for."""
        out = []
        m = 0.12
        for (a, d, nrm), (ya, yb) in zip(self.lines, self.spans):
            n3 = Vector((0.0, nrm.x, nrm.y))

            def near(c, ya=ya, yb=yb):
                return ya - m < c.y < yb + m
            out.append((Vector((0.0, a.x, a.y)), n3, near))
            if self.band > 0:
                out.append((Vector((0.0, a.x, a.y)) + n3 * self.band, n3, near))
        if self.bonnet:
            b = self.bonnet

            def on_bonnet(c, b=b):
                return b['y'][0] - m < c.y < b['y'][1] + m and c.z > b['z'] - 0.03 and abs(c.x) < max(b['x']) + m
            d = Vector((b['x'][1] - b['x'][0], b['y'][1] - b['y'][0], 0.0)).normalized()
            for sx in (1, -1):                               # the two (tapering) side edges
                out.append((Vector((sx * b['x'][0], b['y'][0], 0)), Vector((d.y, -sx * d.x, 0.0)), on_bonnet))
            out.append((Vector((0, b['y'][0], 0)), Vector((0, 1, 0)), on_bonnet))
            out.append((Vector((0, b['y'][1], 0)), Vector((0, 1, 0)), on_bonnet))
        out.extend(self.extra_planes)
        return out

    def classify(self, c, n):
        if self.extra is not None:
            k = self.extra(c, n)
            if k:
                return k
        h = self._h(c.y, c.z)
        if h < 0:
            return 'LiveryNavy'
        if h < self.band:
            return 'LiveryAmber'
        b = self.bonnet
        if b and b['y'][0] < c.y < b['y'][1] and c.z > b['z'] and n.z > 0.15:
            t = (c.y - b['y'][0]) / (b['y'][1] - b['y'][0])
            if abs(c.x) < b['x'][0] + (b['x'][1] - b['x'][0]) * t:
                return 'LiveryNavy'
        return None


def paint_shell(car, livery, keys=None):
    """Cut the Paint faces of the body shell (car.shell.bm, before finalize) along the livery planes and re-assign
    them to the livery materials. Returns the face counts per material key."""
    keys = keys or (ck.BODY_MATS)
    bm = car.shell.bm
    idx = {k: i for i, k in enumerate(keys)}
    pi = idx['Paint']
    for (co, no, pred) in livery.planes():
        faces = [f for f in bm.faces if f.material_index == pi and (pred is None or pred(f.calc_center_median()))]
        if not faces:
            continue
        geom = set(faces)
        for f in faces:
            geom.update(f.edges)
            geom.update(f.verts)
        bmesh.ops.bisect_plane(bm, geom=list(geom), dist=1e-5, plane_co=co, plane_no=no, clear_inner=False,
                               clear_outer=False)
    bm.normal_update()
    count = {}
    for f in bm.faces:
        if f.material_index != pi:
            continue
        k = livery.classify(f.calc_center_median(), f.normal)
        if k:
            f.material_index = idx[k]
            count[k] = count.get(k, 0) + 1
    return count


def repaint_parts(car, livery, part_name='Body'):
    """Body-coloured detail Parts (not the shell) follow the livery by face centre (no cutting)."""
    n = 0
    for src in car.parts.get(part_name, []):
        if isinstance(src, bmesh.types.BMesh):
            continue
        for fi in range(len(src.f)):
            if src.m[fi] != 'Paint':
                continue
            k = livery.classify(src.face_center(fi), src.face_normal(fi).normalized())
            if k:
                src.m[fi] = k
                n += 1
    return n


def _sgn(view):
    """+1 if the view's first coordinate grows toward the viewer's right, -1 if it grows to the left."""
    return -1.0 if view in ('left', 'front') else 1.0


def decal_text(S_, text, view, center, px, mat, offset=0.0030, fine=0.07):
    """Lettering projected onto the shell: one patch per pixel run of the 5x7 block font, readable from the side the
    view looks from. center = (a, b) of the text block in view coordinates."""
    sg = _sgn(view)
    w, h = pf.width_px(text) * px, pf.ROWS * px
    a0, b0 = center[0] - sg * w / 2, center[1] - h / 2
    part = ck.Part()
    for (x0, y0, x1, y1) in pf.runs(text):
        pts = [(a0 + sg * x0 * px, b0 + y0 * px), (a0 + sg * x1 * px, b0 + y0 * px),
               (a0 + sg * x1 * px, b0 + y1 * px), (a0 + sg * x0 * px, b0 + y1 * px)]
        res = 0.0
        if max(abs(x1 - x0), abs(y1 - y0)) * px > fine:
            pts = ck.densify(pts, fine * 0.7)
            res = fine * 0.7
        part.extend(S_.patch(pts, view, offset=offset, depth=0.0, res=res, mat=mat, smooth=False, walls=False))
    return part


def decal_poly(S_, pts, view, mat, offset=0.0030, res=0.035):
    pts = ck.densify(pts, res) if res > 0 else pts
    return S_.patch(pts, view, offset=offset, depth=0.0, res=res, mat=mat, smooth=False, walls=False)


def emblem_polys(r):
    """Road Wardens emblem in local 2D (x right, y up, origin = centre of the sun's flat edge): a half sun disc with
    five rays over a road line with three centre dashes. Returns [(points, material key, layer)]."""
    out = []
    sun = [(r * math.cos(math.pi * k / 16), r * math.sin(math.pi * k / 16)) for k in range(17)]
    out.append((sun, 'LiveryAmber', 0))
    for k in range(5):
        a = math.radians(30 + 30 * k)
        d = Vector((math.cos(a), math.sin(a)))
        t = Vector((-d.y, d.x))
        r0, r1, w0, w1 = r * 1.20, r * 1.62, r * 0.085, r * 0.13
        out.append(([tuple(d * r0 - t * w0), tuple(d * r1 - t * w1), tuple(d * r1 + t * w1), tuple(d * r0 + t * w0)],
                    'LiveryAmber', 0))
    y1, y0 = -r * 0.16, -r * 0.52
    out.append(([(-r * 1.70, y0), (r * 1.70, y0), (r * 1.70, y1), (-r * 1.70, y1)], 'LiveryNavy', 0))
    for xc in (-r * 1.05, 0.0, r * 1.05):
        ym = (y0 + y1) / 2
        out.append(([(xc - r * 0.30, ym - r * 0.045), (xc + r * 0.30, ym - r * 0.045), (xc + r * 0.30, ym + r * 0.045),
                     (xc - r * 0.30, ym + r * 0.045)], 'LiveryWhite', 1))
    return out


def decal_emblem(S_, view, center, r, offset=0.0030):
    sg = _sgn(view)
    part = ck.Part()
    for pts, mat, layer in emblem_polys(r):
        p2 = [(center[0] + sg * x, center[1] + y) for (x, y) in pts]
        part.extend(decal_poly(S_, p2, view, mat, offset=offset + 0.0009 * layer, res=max(r * 0.35, 0.02)))
    return part


def flat_emblem(center, right, up, r, lift=0.002):
    """The emblem as flat geometry on a plane (props, helicopter)."""
    c, rt, upv = Vector(center), Vector(right).normalized(), Vector(up).normalized()
    n = rt.cross(upv).normalized()
    part = ck.Part()
    for pts, mat, layer in emblem_polys(r):
        idx = [part.vert(c + rt * x + upv * y + n * (lift + 0.0008 * layer)) for (x, y) in pts]
        if len(idx) > 4:                                    # the sun: fan from the middle of its flat edge
            cv = part.vert(c + n * lift)
            for k in range(len(idx) - 1):
                part.face((cv, idx[k], idx[k + 1]), mat)
        else:
            part.face(idx, mat)
    for fi in range(len(part.f)):
        if part.face_normal(fi).dot(n) < 0:
            part.f[fi] = tuple(reversed(part.f[fi]))
    return part


# ---------------------------------------------------------------------------------------------------- equipment
def _scaled(prof, k, c):
    return [(c[0] + (p[0] - c[0]) * k, c[1] + (p[1] - c[1]) * k) for p in prof]


def lightbar(yc, z0, width=1.16, depth=0.30, height=0.105, ribs=3, base_h=0.030, centre=0.055):
    """Roof light bar centred at x = 0, y = yc, underside at z0. Left half lens (x < 0) = LightbarRed, right half =
    LightbarBlue (separate closed pods), LightbarHousing = base rail, centre block, module ribs. Returns
    (part, socket_left, socket_right) - the sockets sit at the outer ends slightly above the bar."""
    hw = width / 2
    hl = height - base_h
    zb = z0 + base_h
    part = ck.Part()
    part.extend(ck.rbox('x', -hw + 0.012, hw - 0.012, (yc, z0 + base_h / 2 + 0.002), depth * 0.90, base_h + 0.004,
                        0.012, 'LightbarHousing', n=2))
    rad = min(0.036, hl * 0.42)
    prof = ck.rrect_pts(yc, zb + hl / 2, depth, hl, rad, n=3)
    prof = [(p[0], p[1]) for p in prof]
    foot = (yc, zb)
    xs = [centre, centre + 0.014, hw - 0.110, hw - 0.045, hw - 0.012, hw]
    ks = [0.90, 1.0, 1.0, 0.94, 0.80, 0.56]
    profs = [_scaled(prof, k, foot) for k in ks]
    pod = ck.sweep_axis('x', xs, profs, 'LightbarBlue')
    part.extend(pod)
    left = pod.mirrored_x()
    left.set_mat('LightbarRed')
    part.extend(left)
    part.extend(ck.rbox('x', -centre - 0.004, centre + 0.004, (yc, zb + hl * 0.47), depth * 0.93, hl * 0.94, rad,
                        'LightbarHousing', n=2))
    x0, x1 = centre + 0.014, hw - 0.110
    for k in range(ribs):
        x = x0 + (x1 - x0) * (k + 1) / (ribs + 1)
        rib = ck.rbox('x', x - 0.005, x + 0.005, (yc, zb + hl / 2), depth + 0.008, hl + 0.006, rad + 0.003,
                      'LightbarHousing', n=3)
        part.extend(rib, rib.mirrored_x())
    top = z0 + height + 0.030
    return part, Vector((-hw, yc, top)), Vector((hw, yc, top))


def lightbar_feet(S_, yc, z0, xs=(0.42,), w=0.085, d=0.110, mat='LightbarHousing'):
    """Clamp feet from the roof skin up to the bar underside (both sides)."""
    part = ck.Part()
    for x in xs:
        for sx in (-1, 1):
            zr = S_.snap('top', sx * x, yc)
            zr = z0 - 0.04 if zr is None else zr.z
            part.extend(ck.abox((sx * x - w / 2, yc - d / 2, zr - 0.006), (sx * x + w / 2, yc + d / 2, z0 + 0.006), mat))
    return part


def strobe(center, normal, w=0.095, h=0.030, d=0.022, mat='StrobeRed', up=(0, 0, 1), bezel=0.008):
    """Small flashing lamp at `center` (middle of its back face), shining along `normal`: returns (lens Part for the
    Strobes object, black bezel Part for the Body or None when bezel = 0)."""
    c, n = Vector(center), Vector(normal).normalized()
    lens = ck.box_between(c - n * 0.002, c + n * d, w, h, mat, up=up)
    house = None
    if bezel > 0:
        house = ck.box_between(c - n * 0.006, c + n * (d - 0.006), w + 2 * bezel, h + 2 * bezel, 'Trim', up=up)
    return lens, house


def spot_lamp(center, attach, r=0.050, length=0.085, mat='Trim', inner='Chrome'):
    """Pillar spot lamp: a short drum pointing forward (+Y) with a chrome reflector, on a stalk from `attach`."""
    c = Vector(center)
    p0, p1 = c - Vector((0, length / 2, 0)), c + Vector((0, length / 2, 0))
    part = ck.tube(p0, p1, r, r * 0.86, mat, inner, n=16, inner_depth=0.016)
    part.extend(ck.ellipsoid(p0, (r, r * 0.55, r), mat, nu=16, nv=8))
    part.extend(ck.rod(Vector(attach), c - Vector((0, 0, r * 0.55)), 0.011, mat, n=6))
    part.extend(ck.rod(c + Vector((0, -length * 0.30, -r)), c + Vector((0, -length * 0.30, -r - 0.045)), 0.008, mat, n=6))
    return part


def push_bar(yf, zb, zt, xu=0.27, xw=0.42, bars=(0.55, 0.74), depth=0.055, plate_w=0.050, lean=0.03, back=0.20,
             top_tube=0.020, mount_z=None, bar_h=0.052):
    """Push bumper ahead of the nose ('Trim', rubber strips 'Grille'): two upright plates at x = +-xu whose front
    face is at y = yf (leaning back by `lean` at the top), flat cross bars at the heights `bars` spanning +-xw, a
    top tube and two mounting arms running `back` metres into the bumper. Returns (part, y_of_front_face(z))."""
    part = ck.Part()

    def yat(z):
        return yf - depth / 2 - lean * (z - zb) / (zt - zb)
    for sx in (-1, 1):
        x = sx * xu
        part.extend(ck.box_between((x, yat(zb), zb), (x, yat(zt), zt), plate_w, depth, 'Trim', up=(0, 1, 0)))
        za, zc = zb + 0.05, zt - 0.05
        part.extend(ck.box_between((x, yat(za) + depth / 2 + 0.003, za), (x, yat(zc) + depth / 2 + 0.003, zc),
                                   plate_w * 0.56, 0.014, 'Grille', up=(0, 1, 0)))
        mz = zb + 0.05 if mount_z is None else mount_z
        part.extend(ck.box_between((x, yat(mz), mz), (x, yf - back, mz), 0.040, 0.050, 'Trim'))
    for z in bars:
        part.extend(ck.rbox('x', -xw, xw, (yat(z) - 0.004, z), depth * 0.72, bar_h, 0.012, 'Trim', n=2))
    if top_tube > 0:
        part.extend(ck.rod((-xu - 0.035, yat(zt), zt), (xu + 0.035, yat(zt), zt), top_tube, 'Trim', n=10))
    return part, (lambda z: yat(z) - 0.004 + depth * 0.36)


# ---------------------------------------------------------------------------------------------------- measuring
def world_verts(ob):
    M = ob.matrix_world
    return [M @ v.co for v in ob.data.vertices]


def mesh_objects(car):
    return [o for o in car.objects.values() if o.type == 'MESH']


def used_materials(car):
    mats = set()
    for o in mesh_objects(car):
        used = {p.material_index for p in o.data.polygons}
        mats |= {o.data.materials[i].name for i in used if i < len(o.data.materials) and o.data.materials[i]}
    return sorted(mats)


def object_materials(car):
    out = {}
    for name, o in car.objects.items():
        if o.type != 'MESH':
            continue
        used = {p.material_index for p in o.data.polygons}
        out[name] = sorted(o.data.materials[i].name.rsplit('_' + car.car_id, 1)[0] for i in used
                           if i < len(o.data.materials) and o.data.materials[i])
    return out


def measure(car, meta):
    """JSON dict with the keys of assets/imported/cars/<id>.json (Godot coordinates: x right, y up, z = -Blender Y)
    plus the police extras. meta: name / cls / drivetrain / engine / doors / seats / eye / sw_radius / width_pred /
    height_roof / length_shell / ground_clearance / rim_diameter_in / unit / base / notes."""
    G = ck.to_godot
    body = car.objects['Body']
    bv = world_verts(body)
    mn = Vector((min(v.x for v in bv), min(v.y for v in bv), min(v.z for v in bv)))
    mx = Vector((max(v.x for v in bv), max(v.y for v in bv), max(v.z for v in bv)))
    pred = meta.get('width_pred')
    width_body = 2 * max(abs(v.x) for v in bv if (pred is None or pred(v)))
    all_mn, all_mx = ck.world_aabb(mesh_objects(car))
    wheels = {k: car.objects['Wheel_' + k].matrix_world.translation.copy() for k in ('FL', 'FR', 'RL', 'RR')}

    def wdims(k):
        vs = world_verts(car.objects['Wheel_' + k])
        return (max(v.z for v in vs) - min(v.z for v in vs)) / 2, max(v.x for v in vs) - min(v.x for v in vs)
    rf, wf = wdims('FL')
    rr, wr = wdims('RL')
    sockets = {n: G(car.objects[n].matrix_world.translation) for n in car.sockets}
    sw = car.objects['SteeringWheel']
    data = {
        'id': car.car_id, 'name': car.name, 'class': meta['cls'], 'drivetrain': meta['drivetrain'],
        'engine': meta['engine'], 'doors': meta['doors'], 'seats': meta['seats'],
        'source_blend': 'Opus55ForzaUltracodeEffort.blend', 'collection': 'Police/Police_' + car.car_id,
        'coordinate_system': 'Godot: x right, y up, z = -BlenderY (car faces -z); metres; origin = ground, mid-axles',
        'length': round(meta['length_shell'], 4), 'length_overall': round(mx.y - mn.y, 4),
        'width': round(width_body, 4), 'width_with_mirrors': round(max(mx.x, all_mx.x) - min(mn.x, all_mn.x), 4),
        'height': round(meta['height_roof'], 4), 'height_overall': round(all_mx.z, 4),
        'ground_clearance': round(meta['ground_clearance'], 4), 'ground_clearance_min': round(mn.z, 4),
        'wheelbase': round(wheels['FL'].y - wheels['RL'].y, 4),
        'track_front': round(wheels['FR'].x - wheels['FL'].x, 4),
        'track_rear': round(wheels['RR'].x - wheels['RL'].x, 4),
        'wheel_radius_front': round(rf, 4), 'wheel_radius_rear': round(rr, 4),
        'wheel_width_front': round(wf, 4), 'wheel_width_rear': round(wr, 4),
        'rim_diameter_in': meta.get('rim_diameter_in'),
        'wheels': {k: G(v) for k, v in wheels.items()},
        'sockets': sockets,
        'steering_wheel': {'position': G(sw.matrix_world.translation),
                           'column_axis': G(sw.matrix_world.to_3x3() @ Vector((0, 1, 0))),
                           'radius': round(meta['sw_radius'], 4), 'spin_axis_local_godot': [0.0, 0.0, -1.0],
                           'note': 'Blender local +Y (column toward dash) becomes node-local -Z after the +Y-up glTF export'},
        'wheel_spin_axis_local_godot': [1.0, 0.0, 0.0],
        'eye_point': G(meta['eye']),
        'body_aabb': {'min': [round(mn.x, 4), round(mn.z, 4), round(-mx.y, 4)],
                      'max': [round(mx.x, 4), round(mx.z, 4), round(-mn.y, 4)]},
        'car_aabb': {'min': [round(all_mn.x, 4), round(all_mn.z, 4), round(-all_mx.y, 4)],
                     'max': [round(all_mx.x, 4), round(all_mx.z, 4), round(-all_mn.y, 4)]},
        'tris': ck.tri_counts(car),
        'materials': used_materials(car),
        'default_paint': {'hex': PAINT_HEX, 'linear_rgb': [round(c, 4) for c in PAINT_WHITE], 'finish': 'gloss'},
    }
    police = dict(meta.get('police', {}))
    police['object_materials'] = object_materials(car)
    police['dimension_notes'] = ('length = body shell nose to tail, length_overall = Body incl. push bar; height = roof '
                                 'skin, height_overall = top of the light bar / roof equipment; width = body without '
                                 'mirrors')
    lb = car.objects.get('Lightbar')
    if lb is not None:
        vs = world_verts(lb)
        police['lightbar_aabb'] = {
            'min': [round(min(v.x for v in vs), 4), round(min(v.z for v in vs), 4), round(-max(v.y for v in vs), 4)],
            'max': [round(max(v.x for v in vs), 4), round(max(v.z for v in vs), 4), round(-min(v.y for v in vs), 4)]}
    data['police'] = police
    return data


def verify_glb(path, root_name=None):
    """Parse the GLB JSON chunk: node names, hierarchy, materials, triangle count per node, bbox (Godot coords)."""
    with open(path, 'rb') as fh:
        raw = fh.read()
    magic, version, length = struct.unpack_from('<4sII', raw, 0)
    clen, ctype = struct.unpack_from('<I4s', raw, 12)
    js = json.loads(raw[20:20 + clen].decode('utf-8'))
    nodes = js.get('nodes', [])
    scene = js['scenes'][js.get('scene', 0)]
    acc = js.get('accessors', [])
    meshes = js.get('meshes', [])
    per_node = {}
    for n in nodes:
        if 'mesh' not in n:
            continue
        tris = 0
        lo, hi = [1e9] * 3, [-1e9] * 3
        for p in meshes[n['mesh']].get('primitives', []):
            tris += acc[p['indices']]['count'] // 3 if 'indices' in p else acc[p['attributes']['POSITION']]['count'] // 3
            a = acc[p['attributes']['POSITION']]
            for k in range(3):
                lo[k] = min(lo[k], a['min'][k])
                hi[k] = max(hi[k], a['max'][k])
        t = n.get('translation', [0, 0, 0])
        per_node[n['name']] = dict(tris=tris, min=[round(lo[k] + t[k], 4) for k in range(3)],
                                   max=[round(hi[k] + t[k], 4) for k in range(3)])
    out = {'magic': magic.decode(), 'version': version, 'bytes': len(raw),
           'top_level': [nodes[i]['name'] for i in scene['nodes']], 'n_nodes': len(nodes), 'n_meshes': len(meshes),
           'materials': sorted(m['name'] for m in js.get('materials', [])),
           'alpha_blend': sorted(m['name'] for m in js.get('materials', []) if m.get('alphaMode') == 'BLEND'),
           'emissive': sorted(m['name'] for m in js.get('materials', []) if any(m.get('emissiveFactor', [0, 0, 0]))),
           'textures': len(js.get('textures', [])), 'images': len(js.get('images', [])),
           'extensionsUsed': js.get('extensionsUsed', []), 'cameras': len(js.get('cameras', [])),
           'animations': len(js.get('animations', [])), 'tris_total': sum(v['tris'] for v in per_node.values()),
           'per_node': per_node}
    if root_name is not None:
        ri = next(i for i, n in enumerate(nodes) if n.get('name') == root_name)
        root = nodes[ri]
        out['root_children'] = sorted(nodes[c]['name'] for c in root.get('children', []))
        out['grandchildren'] = [nodes[c]['name'] for i in root.get('children', []) for c in nodes[i].get('children', [])]
        out['root_transform_identity'] = all(k not in root for k in ('translation', 'rotation', 'scale', 'matrix'))
        out['node_translations'] = {nodes[c]['name']: [round(v, 4) for v in nodes[c].get('translation', [0, 0, 0])]
                                    for c in root.get('children', [])}
    return out


def export_vehicle(car, meta):
    """GLB (+Y up, modifiers applied, canonical node names) + JSON into assets/imported/police/."""
    glb = os.path.join(GLB_DIR, car.car_id + '.glb')
    js = os.path.join(GLB_DIR, car.car_id + '.json')
    res, info = ck.export_car(car, glb)
    data = measure(car, meta)
    ver = verify_glb(glb, car.car_id)
    data['glb'] = {'path': 'res://assets/imported/police/%s.glb' % car.car_id, 'bytes': info['file_size'],
                   'nodes': sorted(n['name'] for n in info['nodes']), 'materials': ver['materials'],
                   'tris': ver['tris_total']}
    ck.write_car_json(car, js, data)
    return res, ver, data


# ---------------------------------------------------------------------------------------------------- QA
def qa_backfaces(car, rays=4000):
    """Random rays from outside toward the body: hits on back faces (flipped normals / holes into the inside)."""
    body = car.objects['Body']
    dg = bpy.context.evaluated_depsgraph_get()
    vs = world_verts(body)
    mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    cen = (mn + mx) / 2
    random.seed(1)
    bad, total = [], 0
    for i in range(rays):
        d = Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-0.2, 1))).normalized()
        o = cen + d * 9.0
        tgt = cen + Vector((random.uniform(-0.6, 0.6), random.uniform(-1.6, 1.6), random.uniform(-0.2, 0.3)))
        dirn = (tgt - o).normalized()
        res, loc, nor, idx, ob, mat = bpy.context.scene.ray_cast(dg, o, dirn)
        if res and ob == body:
            total += 1
            if nor.dot(dirn) > 0:
                p = body.data.polygons[idx]
                bad.append((tuple(round(c, 3) for c in loc), body.data.materials[p.material_index].name))
    return dict(hits=total, backface=len(bad), sample=bad[:8])


def _islands(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    parent = list(range(len(bm.verts)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for e in bm.edges:
        a, b = find(e.verts[0].index), find(e.verts[1].index)
        if a != b:
            parent[a] = b
    M = ob.matrix_world
    boxes = {}
    for v in bm.verts:
        r = find(v.index)
        p = M @ v.co
        if r not in boxes:
            boxes[r] = [p.copy(), p.copy(), 0]
        mn, mx, n = boxes[r]
        for k in range(3):
            mn[k] = min(mn[k], p[k])
            mx[k] = max(mx[k], p[k])
        boxes[r][2] = n + 1
    bm.free()
    return [(ob.name, mn, mx, n) for (mn, mx, n) in boxes.values()]


def qa_islands(objs, tol=0.012, skip=('Wheel_', 'Caliper_', 'QA_')):
    """Connected mesh islands whose bounding box touches no other island (= floating parts)."""
    isl = []
    for ob in objs:
        if ob.type != 'MESH' or ob.name.startswith(skip):
            continue
        isl += _islands(ob)

    def touch(a, b):
        return all(a[1][k] - tol <= b[2][k] and b[1][k] - tol <= a[2][k] for k in range(3))
    floating = []
    for i, a in enumerate(isl):
        if not any(touch(a, b) for j, b in enumerate(isl) if j != i):
            floating.append((a[0].split('__')[0], tuple(round(c, 3) for c in a[1]), tuple(round(c, 3) for c in a[2]),
                             a[3]))
    return dict(islands=len(isl), floating=len(floating), sample=floating[:8])


def qa_steer(car, steers=(-32, -20, 0, 20, 32), bumps=(0.0, 0.03)):
    """Do the wheels hit the Body when steered +-32 deg or with 3 cm of bump? (copies only, nothing edited)"""
    dg = bpy.context.evaluated_depsgraph_get()

    def bm_local(ob):
        oe = ob.evaluated_get(dg)
        me = oe.to_mesh()
        bm = bmesh.new()
        bm.from_mesh(me)
        oe.to_mesh_clear()
        return bm
    body = car.objects['Body']
    bb = bm_local(body)
    bb.transform(body.matrix_world)
    tb = BVHTree.FromBMesh(bb)
    bb.free()
    res = {}
    for w in ('FL', 'FR', 'RL', 'RR'):
        wo = car.objects['Wheel_' + w]
        base = bm_local(wo)
        for b in bumps:
            for s in (steers if w[0] == 'F' else (0,)):
                m = (Matrix.Translation(wo.matrix_world.translation + Vector((0, 0, b))) @
                     Matrix.Rotation(math.radians(s), 4, 'Z'))
                c = base.copy()
                c.transform(m)
                n = len(tb.overlap(BVHTree.FromBMesh(c)))
                c.free()
                if n:
                    res.setdefault(w, []).append((s, b, n))
        base.free()
    return res if res else 'no contact (steer +-32 deg, bump 3 cm)'


def qa_names(col):
    """Objects / meshes with Blender's numeric duplicate suffix or without a proper name."""
    bad = []
    for ob in col.all_objects:
        tail = ob.name.rsplit('.', 1)[-1]
        if '.' in ob.name and tail.isdigit():
            bad.append(ob.name)
        if ob.name.startswith(('Cube', 'Mesh', 'Empty', 'Plane')):
            bad.append(ob.name)
    return bad


def qa_vehicle(car, wheel_R, wheel_W):
    """All numeric checks of one police car (the others are excluded while the scene ray casts run)."""
    solo(car.car_id)
    try:
        q = ck.qa_checks(car, wheel_R, wheel_W)
        q['backfaces_4000'] = qa_backfaces(car)
    finally:
        restore_visibility()
    q['islands'] = qa_islands(car.col.objects)
    q['steer'] = qa_steer(car)
    q['bad_names'] = qa_names(car.col)
    q['wheel_min_z'] = round(min(v.z for o in mesh_objects(car) if o.name.startswith('Wheel_')
                                 for v in world_verts(o)), 4)
    return q


# ---------------------------------------------------------------------------------------------------- renders
def render_hero(car_id, png, cam_loc, target, lens=50.0, **kw):
    """EEVEE still of one police asset alone (QA camera / sun / ground of car_kit, other vehicles excluded)."""
    solo(car_id)
    try:
        return ck.render_hero(None, png, cam_loc=cam_loc, target=target, lens=lens, **kw)
    finally:
        restore_visibility()


def save_master():
    restore_visibility()
    path = bpy.data.filepath
    if os.path.normcase(os.path.abspath(path)) != os.path.normcase(MASTER):
        raise RuntimeError('refusing to save: open file is %s' % path)
    bpy.ops.wm.save_mainfile()
    return path


# ---------------------------------------------------------------------------------------------------- props
def make_materials(specs, suffix):
    """{key: material} named <key>_<suffix> (Godot matches the prefix token)."""
    return {k: ck.make_material('%s_%s' % (k, suffix), **spec) for k, spec in specs.items()}


def make_object(name, part, mats, col, location=(0.0, 0.0, 0.0), sharp=30.0):
    """car_kit Part -> mesh object `name` in collection `col` (material slots in order of first use)."""
    keys = []
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in part.v]
    for f, m in zip(part.f, part.m):
        try:
            face = bm.faces.new([vs[i] for i in f])
        except ValueError:
            continue
        if m not in keys:
            keys.append(m)
        face.material_index = keys.index(m)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=2e-5)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_area() < 1e-10], context='FACES_ONLY')
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    bm.normal_update()
    old = bpy.data.objects.get(name)
    if old is not None:
        data = old.data
        bpy.data.objects.remove(old, do_unlink=True)
        if data is not None and data.users == 0:
            bpy.data.meshes.remove(data)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for k in keys:
        me.materials.append(mats[k])
    me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(sharp))
    me.update()
    ob = bpy.data.objects.new(name, me)
    ob.location = location
    col.objects.link(ob)
    return ob


def quad(part, o, r, u, a0, a1, b0, b1, mat):
    """Rectangle in the plane (origin o, right r, up u); faces r x u."""
    o, r, u = Vector(o), Vector(r), Vector(u)
    part.face([part.vert(o + r * a + u * b) for (a, b) in ((a0, b0), (a1, b0), (a1, b1), (a0, b1))], mat)


def _clip_a(poly, lim, keep_less):
    out = []
    n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        pin = (p[0] <= lim) if keep_less else (p[0] >= lim)
        qin = (q[0] <= lim) if keep_less else (q[0] >= lim)
        if pin:
            out.append(p)
        if pin != qin:
            t = (lim - p[0]) / (q[0] - p[0])
            out.append((lim, p[1] + (q[1] - p[1]) * t))
    return out


def stripes(part, o, r, u, a0, a1, b0, b1, sw, mat_a, mat_b, slant=1.0):
    """Diagonal hazard stripes filling the rectangle [a0, a1] x [b0, b1] of the plane (o, r, u) exactly (no overlap):
    stripe width sw along r, leaning by slant * height."""
    o, r, u = Vector(o), Vector(r), Vector(u)
    h = b1 - b0
    sh = slant * h
    k0 = int(math.floor((a0 - max(sh, 0.0)) / sw)) - 1
    k1 = int(math.ceil((a1 - min(sh, 0.0)) / sw)) + 1
    for k in range(k0, k1):
        poly = [(k * sw, b0), ((k + 1) * sw, b0), ((k + 1) * sw + sh, b1), (k * sw + sh, b1)]
        poly = _clip_a(_clip_a(poly, a0, False), a1, True)
        if len(poly) < 3:
            continue
        area = sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1]
                   for i in range(len(poly)))
        if abs(area) < 1e-9:
            continue
        part.face([part.vert(o + r * a + u * b) for (a, b) in poly], mat_a if k % 2 == 0 else mat_b)


def frustum(z0, z1, r0, r1, mat, n=16, cap0=False, cap1=False, center=(0.0, 0.0)):
    """Round frustum about the vertical axis."""
    def circ(rad):
        return [(center[0] + rad * math.cos(2 * math.pi * k / n), center[1] + rad * math.sin(2 * math.pi * k / n))
                for k in range(n)]
    return ck.sweep_axis('z', [z0, z1], [circ(r0), circ(r1)], mat, cap0=cap0, cap1=cap1)


def rename_glb_names(path, fn):
    """Rewrite the node / mesh names of a GLB in place (JSON chunk only; the binary chunk is untouched)."""
    with open(path, 'rb') as fh:
        raw = fh.read()
    magic, version, length = struct.unpack_from('<4sII', raw, 0)
    clen, ctype = struct.unpack_from('<I4s', raw, 12)
    js = json.loads(raw[20:20 + clen].decode('utf-8'))
    rest = raw[20 + clen:]
    for key in ('nodes', 'meshes'):
        for n in js.get(key, []):
            if 'name' in n:
                n['name'] = fn(n['name'])
    out = json.dumps(js, separators=(',', ':')).encode('utf-8')
    out += b' ' * ((4 - len(out) % 4) % 4)
    with open(path, 'wb') as fh:
        fh.write(struct.pack('<4sII', magic, version, 12 + 8 + len(out) + len(rest)))
        fh.write(struct.pack('<I4s', len(out), ctype))
        fh.write(out)
        fh.write(rest)
    return [n.get('name') for n in js.get('nodes', [])]


def export_props(objs, glb_path):
    """Selection-only GLB of top-level props, each moved to the origin for the export (then put back). Object names
    '<Name>__<kit>' become node names '<Name>'."""
    props = bpy.ops.export_scene.gltf.get_rna_type().properties
    names = {p.identifier for p in props}
    saved = [(o, o.location.copy()) for o in objs]
    try:
        for o in objs:
            o.location = (0.0, 0.0, 0.0)
        bpy.context.view_layer.update()
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        kw = dict(filepath=glb_path, export_format='GLB', use_selection=True, export_apply=True, export_yup=True,
                  export_materials='EXPORT', export_texcoords=True, export_normals=True, export_cameras=False,
                  export_lights=False, export_animations=False, export_draco_mesh_compression_enable=False,
                  export_extras=False, export_tangents=False)
        kw = {k: v for k, v in kw.items() if k in names or k == 'filepath'}
        os.makedirs(os.path.dirname(glb_path), exist_ok=True)
        res = bpy.ops.export_scene.gltf(**kw)
    finally:
        for o, loc in saved:
            o.location = loc
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        bpy.context.view_layer.update()
    rename_glb_names(glb_path, lambda n: n.split('__')[0])
    return res, verify_glb(glb_path)
