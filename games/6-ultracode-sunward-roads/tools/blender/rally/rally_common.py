"""Shared code of the Murkholm Fen rally kit (task 7): materials, geometry helpers, scene objects, QA, export.

Geometry is built on the nature kit's bmesh builder (tools/blender/props/nature_kit.py: PB, tube, blob, pine_tier,
blade, frond, leaf / bark colour helpers), imported as a module like police_kit imports car_kit. Every prop is ONE
bmesh with a per-face material, smooth flags and the corner colour attribute "Col" (AO / tint variation, exported as
COLOR_0); UVs are box-projected at 2 m per unit (same as the nature kit) except sign faces, which get 0..1.

Names
  Blender objects / meshes  <Name>__rally_kit         (collection SUNWARD_GODOT/Rally/Rally_Kit, LODs in Rally_Lod)
  Blender materials         RK_<X>__rally_kit         (the roadside kit already owns RK_Glass / RK_Rubber / RK_Stone,
                                                       so every rally material carries the suffix in Blender)
  GLB nodes / meshes / mats  <Name> / RK_<X>           (suffix stripped in the GLB JSON chunk after the export)
"""
import os
import sys
import math
import json
import random
import struct
import importlib

import bpy
import bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

PROJECT = r"<project-dir>"
for _sub in (('tools', 'blender', 'props'), ('tools', 'blender', 'rally')):
    _p = os.path.join(PROJECT, *_sub)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import nature_kit as nk  # noqa: E402

MASTER = os.path.join(PROJECT, 'Opus55ForzaUltracodeEffort.blend')
KIT = 'rally_kit'
SUFFIX = '__' + KIT
GLB_PATH = os.path.join(PROJECT, 'assets', 'imported', 'props', 'rally_kit.glb')
META_PATH = os.path.join(PROJECT, 'assets', 'imported', 'props', 'rally_kit_meta.json')
QA_DIR = os.path.join(PROJECT, 'qa_output', 'rally', 'blender')
DOC_DIR = os.path.join(PROJECT, 'docs', 'blender_rally')
GROUP = 'Rally'
COL_KIT = 'Rally_Kit'
COL_LOD = 'Rally_Lod'
PI = math.pi
Z = Vector((0.0, 0.0, 1.0))
X = Vector((1.0, 0.0, 0.0))
Y = Vector((0.0, 1.0, 0.0))

tube, blob, blade, frond, pine_tier = nk.tube, nk.blob, nk.blade, nk.frond, nk.pine_tier
leaf_fcol, bark_vfn, lumpy, grow, dir_from, rotz = nk.leaf_fcol, nk.bark_vfn, nk.lumpy, nk.grow, nk.dir_from, nk.rotz
lerp, smoothstep, mul, clamp01 = nk.lerp, nk.smoothstep, nk.mul, nk.clamp01


def flag(g, name, default=False):
    v = g.get(name, default)
    if isinstance(v, str):
        return v.strip().lower() in ('1', 'true', 'yes', 'on')
    return bool(v)


def check_file():
    fp = bpy.data.filepath
    if os.path.normcase(os.path.abspath(fp)) != os.path.normcase(MASTER):
        raise RuntimeError('BLOCKED: wrong blend file %s' % fp)


# ---------------------------------------------------------------------------------------------------- materials
# name: (sRGB 0-255, roughness, metallic, double_sided, emission sRGB or None, emission strength)
MATS = {
    # foliage (the game applies wind + tint to names containing leaf/needle/reed/grass/bush/frond/canopy)
    'RK_Needle_Spruce': ((40, 64, 42), 0.86, 0.0, False, None, 0.0),
    'RK_Leaf_Willow': ((116, 134, 74), 0.80, 0.0, True, None, 0.0),
    'RK_Leaf_Alder': ((50, 80, 40), 0.82, 0.0, False, None, 0.0),
    'RK_Leaf_Birch': ((128, 150, 68), 0.78, 0.0, False, None, 0.0),
    'RK_Reed': ((128, 128, 76), 0.85, 0.0, True, None, 0.0),
    'RK_Grass_Sedge': ((108, 118, 60), 0.85, 0.0, True, None, 0.0),
    'RK_Frond_Fern': ((72, 112, 46), 0.80, 0.0, True, None, 0.0),
    'RK_Leaf_Lily': ((60, 94, 46), 0.55, 0.0, True, None, 0.0),
    'RK_Lily_Flower': ((238, 236, 226), 0.60, 0.0, True, None, 0.0),
    'RK_Cattail': ((92, 62, 40), 0.90, 0.0, False, None, 0.0),
    # bark / wood
    'RK_Bark_Spruce': ((80, 64, 52), 0.92, 0.0, False, None, 0.0),
    'RK_Bark_Birch': ((226, 222, 210), 0.75, 0.0, False, None, 0.0),
    'RK_Bark_Dark': ((52, 45, 40), 0.92, 0.0, False, None, 0.0),
    'RK_Bark_Dead': ((150, 147, 140), 0.88, 0.0, False, None, 0.0),
    'RK_Wood_Plank': ((124, 98, 72), 0.85, 0.0, False, None, 0.0),
    'RK_Wood_Log': ((94, 76, 58), 0.90, 0.0, False, None, 0.0),
    'RK_Wood_Weathered': ((124, 117, 106), 0.90, 0.0, False, None, 0.0),
    'RK_Wood_Cut': ((198, 162, 114), 0.85, 0.0, False, None, 0.0),
    # ground / misc
    'RK_Moss': ((88, 102, 44), 0.95, 0.0, False, None, 0.0),
    'RK_Mud': ((62, 48, 36), 0.95, 0.0, False, None, 0.0),
    'RK_Stone': ((116, 114, 108), 0.90, 0.0, False, None, 0.0),
    'RK_Steel': ((140, 144, 148), 0.40, 0.8, False, None, 0.0),
    'RK_Rust': ((128, 66, 40), 0.85, 0.3, False, None, 0.0),
    'RK_Tarp_Red': ((168, 34, 30), 0.70, 0.0, False, None, 0.0),
    'RK_Tarp_Blue': ((36, 74, 140), 0.70, 0.0, False, None, 0.0),
    'RK_Canvas': ((210, 204, 184), 0.80, 0.0, False, None, 0.0),
    'RK_Paint_Yellow': ((232, 182, 26), 0.50, 0.0, False, None, 0.0),
    'RK_Paint_White': ((228, 228, 222), 0.50, 0.0, False, None, 0.0),
    'RK_Paint_Red': ((186, 32, 28), 0.50, 0.0, False, None, 0.0),
    'RK_Rubber': ((26, 26, 28), 0.88, 0.0, False, None, 0.0),
    'RK_Glass': ((44, 56, 62), 0.08, 0.0, False, None, 0.0),
    'RK_Lamp': ((255, 176, 48), 0.30, 0.0, False, (255, 150, 30), 3.0),
    'RK_Sign_Face': ((240, 196, 24), 0.55, 0.0, False, None, 0.0),
}


def mat_name(key):
    return key + SUFFIX


def _sock(node, ident, out=False):
    return next(s for s in (node.outputs if out else node.inputs) if s.identifier == ident)


def make_mat(key):
    """Principled material RK_<X>__rally_kit: flat base colour x corner colour "Col" (only rally materials are
    created / rebuilt here)."""
    rgb, rough, metal, double, emis, estr = MATS[key]
    lin = nk.srgb2lin(rgb)
    name = mat_name(key)
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    try:
        mat.use_nodes = True
    except Exception:
        pass
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    out.location = (420, 0)
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    bsdf.location = (120, 0)
    mix = nt.nodes.new('ShaderNodeMix')
    mix.data_type = 'RGBA'
    mix.blend_type = 'MULTIPLY'
    mix.location = (-140, 80)
    vc = nt.nodes.new('ShaderNodeVertexColor')
    vc.layer_name = 'Col'
    vc.location = (-400, -40)
    _sock(mix, 'Factor_Float').default_value = 1.0
    _sock(mix, 'A_Color').default_value = (lin[0], lin[1], lin[2], 1.0)
    nt.links.new(_sock(vc, 'Color', True), _sock(mix, 'B_Color'))
    nt.links.new(_sock(mix, 'Result_Color', True), _sock(bsdf, 'Base Color'))
    _sock(bsdf, 'Roughness').default_value = rough
    _sock(bsdf, 'Metallic').default_value = metal
    if emis is not None:
        el = nk.srgb2lin(emis)
        _sock(bsdf, 'Emission Color').default_value = (el[0], el[1], el[2], 1.0)
        _sock(bsdf, 'Emission Strength').default_value = estr
    else:
        _sock(bsdf, 'Emission Strength').default_value = 0.0
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    mat.use_backface_culling = not double
    mat.diffuse_color = (lin[0], lin[1], lin[2], 1.0)
    mat.roughness = rough
    mat.metallic = metal
    return mat


# ---------------------------------------------------------------------------------------------------- builder
class PB(nk.PB):
    """nature_kit PB + explicit UVs for some faces (sign faces) and sockets (local positions)."""

    def __init__(self, name, seed):
        super().__init__(name, seed)
        self.uv_override = []        # (face, [uv per loop])
        self.sockets = {}            # name -> Vector (Blender local)
        self.info = {}               # extra meta


def jit(R, lo=0.82, hi=1.0):
    """Per-face colour: constant random grey in [lo, hi]."""
    def f(c, n):
        k = R.uniform(lo, hi)
        return (k, k, k)
    return f


def ao(R, z0=0.0, z1=1.0, lo=0.65, j=(0.88, 1.0), tint=(1.0, 1.0, 1.0)):
    """Per-face colour: darker toward z0 (ground AO / damp), random jitter, optional tint."""
    def f(c, n):
        k = lerp(lo, 1.0, smoothstep(z0, z1, c.z)) * R.uniform(*j) * (0.9 + 0.1 * max(0.0, n.z))
        return (tint[0] * k, tint[1] * k, tint[2] * k)
    return f


def const(k):
    if isinstance(k, (int, float)):
        k = (k, k, k)
    return lambda c, n: k


def _signed_volume(faces):
    vol = 0.0
    for f in faces:
        vs = [v.co for v in f.verts]
        for i in range(1, len(vs) - 1):
            vol += vs[0].dot(vs[i].cross(vs[i + 1])) / 6.0
    return vol


def orient(pb, faces):
    """Flip a closed part whose faces are consistently wound but inside-out (negative signed volume)."""
    faces = [f for f in faces if f.is_valid]
    if faces and _signed_volume(faces) < 0.0:
        bmesh.ops.reverse_faces(pb.bm, faces=faces)
        for f in faces:
            f.normal_update()
    return faces


def prism(pb, poly, o, eu, ew, ev, L, mat, fcol=None, smooth=False, cap_mat=None, side_mats=None):
    """Closed prism: 2D polygon poly [(u, w)] in the plane (o, eu, ew), extruded by L along ev."""
    o, eu, ew, ev = Vector(o), Vector(eu), Vector(ew), Vector(ev)
    n = len(poly)
    a = [o + eu * u + ew * w for (u, w) in poly]
    verts = a + [p + ev * L for p in a]
    faces, mats = [], []
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
        mats.append(side_mats[i] if side_mats else mat)
    faces.append(tuple(range(n - 1, -1, -1)))
    mats.append(cap_mat or mat)
    faces.append(tuple(range(n, 2 * n)))
    mats.append(cap_mat or mat)
    return orient(pb, pb.add(verts, faces, mats, smooth=smooth, fcol=fcol))


def obox(pb, c, ex, ey, ez, hx, hy, hz, mat, fcol=None, mats=None):
    """Oriented box (centre, right-handed axes, half sizes). mats: optional (bottom, top, -y, +y, -x, +x)."""
    c, ex, ey, ez = Vector(c), Vector(ex), Vector(ey), Vector(ez)
    vs = []
    for (sx, sy, sz) in ((-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1),
                         (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)):
        vs.append(c + ex * (sx * hx) + ey * (sy * hy) + ez * (sz * hz))
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (3, 0, 4, 7), (1, 2, 6, 5)]
    return orient(pb, pb.add(vs, faces, list(mats) if mats else mat, smooth=False, fcol=fcol))


def box(pb, p0, p1, mat, fcol=None, mats=None):
    p0, p1 = Vector(p0), Vector(p1)
    c = (p0 + p1) / 2
    h = (p1 - p0) / 2
    return obox(pb, c, X, Y, Z, abs(h.x), abs(h.y), abs(h.z), mat, fcol, mats)


def beam(pb, a, b, w, h, mat, up=(0, 0, 1), fcol=None, ext=0.0):
    """Rectangular timber from a to b (width w across, height h along `up`), optionally extended at both ends."""
    a, b = Vector(a), Vector(b)
    d = (b - a)
    L = d.length
    ey = d / L
    ez = Vector(up)
    ez = ez - ey * ez.dot(ey)
    if ez.length < 1e-6:
        ez = Vector((1, 0, 0)) - ey * ey.x
    ez.normalize()
    ex = ey.cross(ez)
    return obox(pb, (a + b) / 2, ex, ey, ez, w / 2, L / 2 + ext, h / 2, mat, fcol)


def rod(pb, a, b, r, mat, sides=6, fcol_k=None, cap_mat=None, R=None):
    """Round bar / log a -> b with flat caps (cap_mat = end grain)."""
    R = R or pb.R
    k = fcol_k
    vfn = (lambda i, j, p: (k, k, k)) if k is not None else (lambda i, j, p: (R.uniform(0.85, 1.0),) * 3)
    return tube(pb, [Vector(a), Vector(b)], [r, r], mat, sides=sides, smooth=True, vfn=vfn, cap_mat=cap_mat)


def log(pb, a, b, r, mat='RK_Wood_Log', end='RK_Wood_Cut', sides=8, r1=None, bumpy=0.05, ao_z=None):
    """Bark log with end grain caps; the end caps get a lighter centre (growth rings feel) via vertex colours."""
    R = pb.R
    a, b = Vector(a), Vector(b)
    n = 4
    pts = [a.lerp(b, t / (n - 1)) for t in range(n)]
    r1 = r if r1 is None else r1
    rr = [lerp(r, r1, t / (n - 1)) for t in range(n)]

    def vfn(i, j, p):
        if j < 0:
            return (1.0, 0.98, 0.94)
        k = R.uniform(0.78, 1.0)
        if ao_z is not None:
            k *= lerp(0.7, 1.0, smoothstep(ao_z[0], ao_z[1], p.z))
        return (k, k, k)
    return tube(pb, pts, rr, mat, sides=sides, smooth=True, vfn=vfn, cap_mat=end, phase=R.uniform(0, PI),
                rfn=(lambda i, j, a_: 1.0 + bumpy * math.sin(3 * a_ + i * 1.7)) if bumpy else None)


def revolve(pb, c, axis, prof, sides, mat, fcol=None, closed=True, smooth=True, phase=0.0, mats=None):
    """Surface of revolution of the profile [(a, r)] (a along axis, r radius) about `axis` through c.
    closed=True: the profile is a closed loop (torus topology). Points with r == 0 collapse to the axis.
    mats: optional material per profile segment."""
    c, ax = Vector(c), Vector(axis).normalized()
    p1 = (Vector((1, 0, 0)) if abs(ax.x) < 0.9 else Vector((0, 1, 0)))
    p1 = (p1 - ax * p1.dot(ax)).normalized()
    p2 = ax.cross(p1)
    verts, rings = [], []
    for (a, r) in prof:
        if r < 1e-7:
            rings.append([len(verts)] * sides)
            verts.append(c + ax * a)
            continue
        ring = []
        for k in range(sides):
            t = phase + 2 * PI * k / sides
            ring.append(len(verts))
            verts.append(c + ax * a + (p1 * math.cos(t) + p2 * math.sin(t)) * r)
        rings.append(ring)
    faces, fm = [], []
    m = len(prof)
    segs = m if closed else m - 1
    for i in range(segs):
        A, B = rings[i], rings[(i + 1) % m]
        for k in range(sides):
            k1 = (k + 1) % sides
            f = [A[k], A[k1], B[k1], B[k]]
            ff = []
            for v in f:
                if v not in ff:
                    ff.append(v)
            if len(ff) >= 3:
                faces.append(tuple(ff))
                fm.append(mats[i] if mats else mat)
    return orient(pb, pb.add(verts, faces, fm, smooth=smooth, fcol=fcol))


def cyl(pb, c, axis, r, L, mat, sides=12, fcol=None, cap_mat=None):
    """Closed cylinder centred at c along axis."""
    h = L / 2
    mats = [cap_mat or mat, mat, cap_mat or mat]
    return revolve(pb, c, axis, [(-h, 0.0), (-h, r), (h, r), (h, 0.0)], sides, mat, fcol=fcol, closed=False,
                   smooth=False, mats=mats)


def add_oriented(pb, verts, faces, mat, ref, fcol=None, smooth=False, away=True):
    """Add faces, each flipped if needed so its normal points away from (or toward) the point ref."""
    ref = Vector(ref)
    out = []
    for f in faces:
        ps = [Vector(verts[i]) for i in f]
        n = (ps[1] - ps[0]).cross(ps[2] - ps[0])
        if len(ps) > 3:
            n = Vector()
            for i in range(len(ps)):
                n += ps[i].cross(ps[(i + 1) % len(ps)])
        cen = sum(ps, Vector()) / len(ps)
        if (n.dot(cen - ref) < 0) == away:
            f = tuple(reversed(f))
        out.append(f)
    return pb.add(verts, out, mat, smooth=smooth, fcol=fcol)


def moss_up(pb, faces, thresh=0.45, mat='RK_Moss', chance=1.0, zmax=None):
    """Re-material the upward-facing faces of a part (moss on logs / stumps / roofs)."""
    R = pb.R
    mi = pb.mi(mat)
    for f in faces:
        if not f.is_valid:
            continue
        if f.normal.z > thresh and R.random() < chance and (zmax is None or f.calc_center_median().z < zmax):
            f.material_index = mi


def set_uv01(pb, face, corners_uv):
    pb.uv_override.append((face, corners_uv))


def face_quad(pb, o, r, u, a0, a1, b0, b1, mat, fcol=None, uv01=True):
    """Single quad in the plane (o, right r, up u), normal r x u; UV 0..1 over the quad (sign faces)."""
    o, r, u = Vector(o), Vector(r), Vector(u)
    vs = [o + r * a + u * b for (a, b) in ((a0, b0), (a1, b0), (a1, b1), (a0, b1))]
    f = pb.add(vs, [(0, 1, 2, 3)], mat, smooth=False, fcol=fcol or const(1.0))
    if uv01 and f:
        set_uv01(pb, f[0], [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
    return f


# ---------------------------------------------------------------------------------------------------- collections
def _child(name, parent):
    col = bpy.data.collections.get(name)
    if col is None:
        col = bpy.data.collections.new(name)
    if col.name not in [c.name for c in parent.children]:
        parent.children.link(col)
    return col


def collections():
    root = bpy.data.collections.get('SUNWARD_GODOT')
    if root is None:
        raise RuntimeError('SUNWARD_GODOT collection missing')
    grp = _child(GROUP, root)
    return grp, _child(COL_KIT, grp), _child(COL_LOD, grp)


def _remove_rally_object(name, coll):
    old = bpy.data.objects.get(name)
    if old is None:
        return
    if not name.endswith(SUFFIX) or (old.users_collection and coll not in old.users_collection):
        raise RuntimeError('refusing to replace %s (not a rally kit object in %s)' % (name, coll.name))
    for ch in list(old.children):
        if ch.name.endswith(SUFFIX):
            bpy.data.objects.remove(ch, do_unlink=True)
    data = old.data
    bpy.data.objects.remove(old, do_unlink=True)
    if data is not None and data.users == 0:
        bpy.data.meshes.remove(data)


def finish(pb, coll, location):
    """bmesh -> object '<Name>__rally_kit' (mesh same name), box UVs (2 m / unit), materials, sockets as empties."""
    name = pb.name + SUFFIX
    _remove_rally_object(name, coll)
    oldme = bpy.data.meshes.get(name)
    if oldme is not None and oldme.users == 0:
        bpy.data.meshes.remove(oldme)
    bm = pb.bm
    uv = bm.loops.layers.uv.new('UVMap')
    over = {}
    for f, uvs in pb.uv_override:
        if f.is_valid:
            over[f] = uvs
    for f in bm.faces:
        if f in over:
            for lp, t in zip(f.loops, over[f]):
                lp[uv].uv = t
            continue
        n = f.normal
        axk = max(range(3), key=lambda i: abs(n[i]))
        for lp in f.loops:
            co = lp.vert.co
            if axk == 0:
                lp[uv].uv = (co.y * 0.5, co.z * 0.5)
            elif axk == 1:
                lp[uv].uv = (co.x * 0.5, co.z * 0.5)
            else:
                lp[uv].uv = (co.x * 0.5, co.y * 0.5)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in pb.mats:
        me.materials.append(make_mat(m))
    ca = me.color_attributes.get('Col')
    try:
        me.color_attributes.active_color = ca
        me.color_attributes.render_color_index = list(me.color_attributes).index(ca)
    except Exception:
        pass
    me.update()
    ob = bpy.data.objects.new(name, me)
    coll.objects.link(ob)
    if ob.name != name or me.name != name:
        raise RuntimeError('name clash: %s / %s' % (ob.name, me.name))
    ob.location = location
    for sname, pos in pb.sockets.items():
        e = bpy.data.objects.new(sname + SUFFIX, None)
        e.empty_display_type = 'ARROWS'
        e.empty_display_size = 0.15
        coll.objects.link(e)
        e.parent = ob
        e.location = pos
    return ob


def make_low(src, coll, ratio):
    """<Name>_Low__rally_kit: Decimate (collapse) copy of a tree, same origin / location."""
    base = src.name[:-len(SUFFIX)]
    nm = base + '_Low' + SUFFIX
    _remove_rally_object(nm, coll)
    tmp_me = src.data.copy()
    tmp = bpy.data.objects.new('_rally_tmp_low', tmp_me)
    coll.objects.link(tmp)
    try:
        mod = tmp.modifiers.new('dec', 'DECIMATE')
        mod.decimate_type = 'COLLAPSE'
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    finally:
        bpy.data.objects.remove(tmp, do_unlink=True)
        bpy.data.meshes.remove(tmp_me)
    old = bpy.data.meshes.get(nm)
    if old is not None and old.users == 0:
        bpy.data.meshes.remove(old)
    me.name = nm
    ca = me.color_attributes.get('Col')
    try:
        me.color_attributes.active_color = ca
        me.color_attributes.render_color_index = list(me.color_attributes).index(ca)
    except Exception:
        pass
    ob = bpy.data.objects.new(nm, me)
    coll.objects.link(ob)
    ob.location = src.location.copy()
    return ob


def tris(ob):
    me = ob.data
    me.calc_loop_triangles()
    return len(me.loop_triangles)


# ---------------------------------------------------------------------------------------------------- QA
def analyze(ob, tol=0.03, ground=None):
    """Islands, inside-out closed shells, floating islands (not connected - within tol or interpenetrating - to an
    island that touches the lowest level of the prop), degenerate faces, bbox."""
    me = ob.data
    ntri = tris(ob)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bm.verts.ensure_lookup_table()
    comps = nk._islands(bm)
    vs_all = [v.co for v in me.vertices]
    zmin = min(p.z for p in vs_all)
    if ground is None:   # z = 0 is the ground; props wholly above it (lily pads) count from their lowest point
        ground = 0.03 if zmin < 0.03 else zmin + 0.03
    info = []
    for comp in comps:
        vset = {}
        for f in comp:
            for v in f.verts:
                if v.index not in vset:
                    vset[v.index] = len(vset)
        vco = [None] * len(vset)
        for vi, k in vset.items():
            vco[k] = bm.verts[vi].co.copy()
        polys = [[vset[v.index] for v in f.verts] for f in comp]
        fs = set(f.index for f in comp)
        closed = all(len([g for g in e.link_faces if g.index in fs]) == 2 for f in comp for e in f.edges)
        vol = _signed_volume(comp)
        mn = Vector((min(p.x for p in vco), min(p.y for p in vco), min(p.z for p in vco)))
        mx = Vector((max(p.x for p in vco), max(p.y for p in vco), max(p.z for p in vco)))
        step = max(1, len(vco) // 80)
        info.append(dict(bvh=BVHTree.FromPolygons(vco, polys), pts=vco[::step], closed=closed, vol=vol, mn=mn, mx=mx))
    degen = sum(1 for f in bm.faces if f.calc_area() < 1e-8)
    bm.free()
    n = len(info)
    parent = list(range(n + 1))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    def union(a, b):
        parent[find(a)] = find(b)
    for i, a in enumerate(info):
        if a['mn'].z <= ground:
            union(i, n)
    order = sorted(range(n), key=lambda i: info[i]['mn'].z)
    for ii in range(n):
        i = order[ii]
        A = info[i]
        for jj in range(ii + 1, n):
            j = order[jj]
            B = info[j]
            if find(i) == find(j):
                continue
            if any(A['mn'][k] - tol > B['mx'][k] or B['mn'][k] - tol > A['mx'][k] for k in range(3)):
                continue
            hit = False
            for p in A['pts']:
                r = B['bvh'].find_nearest(p)
                if r[0] is not None and r[3] <= tol:
                    hit = True
                    break
            if not hit:
                for p in B['pts']:
                    r = A['bvh'].find_nearest(p)
                    if r[0] is not None and r[3] <= tol:
                        hit = True
                        break
            if not hit and B['closed']:
                hit = any(nk._inside(B['bvh'], p) for p in A['pts'][:40])
            if not hit and A['closed']:
                hit = any(nk._inside(A['bvh'], p) for p in B['pts'][:40])
            if not hit:
                hit = bool(A['bvh'].overlap(B['bvh']))
            if hit:
                union(i, j)
    # second pass (unions found late can connect earlier pairs)
    for _ in range(3):
        changed = False
        for i in range(n):
            for j in range(i + 1, n):
                if find(i) == find(j):
                    continue
                A, B = info[i], info[j]
                if any(A['mn'][k] - tol > B['mx'][k] or B['mn'][k] - tol > A['mx'][k] for k in range(3)):
                    continue
                hit = any((lambda r: r[0] is not None and r[3] <= tol)(B['bvh'].find_nearest(p)) for p in A['pts'])
                if not hit and B['closed']:
                    hit = any(nk._inside(B['bvh'], p) for p in A['pts'][:40])
                if not hit and A['closed']:
                    hit = any(nk._inside(A['bvh'], p) for p in B['pts'][:40])
                if not hit:
                    hit = bool(A['bvh'].overlap(B['bvh']))
                if hit:
                    union(i, j)
                    changed = True
        if not changed:
            break
    floating = [i for i in range(n) if find(i) != find(n)]
    mn = Vector((min(p.x for p in vs_all), min(p.y for p in vs_all), min(p.z for p in vs_all)))
    mx = Vector((max(p.x for p in vs_all), max(p.y for p in vs_all), max(p.z for p in vs_all)))
    return dict(name=ob.name[:-len(SUFFIX)], tris=ntri, islands=n, open=sum(1 for a in info if not a['closed']),
                inverted=sum(1 for a in info if a['closed'] and a['vol'] < 0), floating=len(floating),
                floating_at=[tuple(round(c, 2) for c in (info[i]['mn'] + info[i]['mx']) / 2) for i in floating[:4]],
                degenerate=degen, mn=[round(c, 3) for c in mn], mx=[round(c, 3) for c in mx],
                size=[round(mx[k] - mn[k], 3) for k in range(3)],
                centre_xy=[round((mn.x + mx.x) / 2, 3), round((mn.y + mx.y) / 2, 3)],
                mats=[m.name[:-len(SUFFIX)] for m in me.materials])


def qa_names(col):
    bad = []
    for ob in col.all_objects:
        if not ob.name.endswith(SUFFIX):
            bad.append(ob.name)
        tail = ob.name.rsplit('.', 1)[-1]
        if '.' in ob.name and tail.isdigit():
            bad.append(ob.name)
    return bad


# ---------------------------------------------------------------------------------------------------- export
def to_godot(v):
    return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]


def rename_glb(path):
    """Strip '__rally_kit' from node / mesh / material names in the GLB JSON chunk (binary chunk untouched)."""
    with open(path, 'rb') as fh:
        raw = fh.read()
    magic, version, length = struct.unpack_from('<4sII', raw, 0)
    clen, ctype = struct.unpack_from('<I4s', raw, 12)
    js = json.loads(raw[20:20 + clen].decode('utf-8'))
    rest = raw[20 + clen:]
    for key in ('nodes', 'meshes', 'materials'):
        for n in js.get(key, []):
            if 'name' in n:
                n['name'] = n['name'].replace(SUFFIX, '')
    out = json.dumps(js, separators=(',', ':')).encode('utf-8')
    out += b' ' * ((4 - len(out) % 4) % 4)
    with open(path, 'wb') as fh:
        fh.write(struct.pack('<4sII', magic, version, 12 + 8 + len(out) + len(rest)))
        fh.write(struct.pack('<I4s', len(out), ctype))
        fh.write(out)
        fh.write(rest)


def read_glb(path):
    with open(path, 'rb') as fh:
        raw = fh.read()
    magic, version, length = struct.unpack_from('<4sII', raw, 0)
    clen, ctype = struct.unpack_from('<I4s', raw, 12)
    return json.loads(raw[20:20 + clen].decode('utf-8')), len(raw), magic


def verify_glb(path):
    js, nbytes, magic = read_glb(path)
    nodes = js.get('nodes', [])
    scene = js['scenes'][js.get('scene', 0)]
    acc = js.get('accessors', [])
    meshes = js.get('meshes', [])
    mats = js.get('materials', [])
    per = {}
    for i in scene['nodes']:
        nd = nodes[i]
        prims = meshes[nd['mesh']]['primitives'] if 'mesh' in nd else []
        t = sum(acc[p['indices']]['count'] // 3 for p in prims if 'indices' in p)
        lo = [min(acc[p['attributes']['POSITION']]['min'][k] for p in prims) for k in range(3)] if prims else None
        hi = [max(acc[p['attributes']['POSITION']]['max'][k] for p in prims) for k in range(3)] if prims else None
        per[nd.get('name')] = dict(
            tris=t, min=[round(v, 4) for v in lo] if lo else None, max=[round(v, 4) for v in hi] if hi else None,
            transform=[k for k in ('translation', 'rotation', 'scale', 'matrix') if k in nd],
            children=len(nd.get('children', [])), prims=len(prims),
            attrs=sorted({a for p in prims for a in p['attributes']}),
            materials=sorted({mats[p['material']]['name'] for p in prims if 'material' in p}))
    return dict(magic=magic.decode(), bytes=nbytes, top_level=[nodes[i].get('name') for i in scene['nodes']],
                n_nodes=len(nodes), n_meshes=len(meshes), materials=sorted(m['name'] for m in mats),
                emissive=sorted(m['name'] for m in mats if any(m.get('emissiveFactor', [0, 0, 0]))),
                double_sided=sorted(m['name'] for m in mats if m.get('doubleSided')),
                cameras=len(js.get('cameras', [])), animations=len(js.get('animations', [])),
                images=len(js.get('images', [])), extensions=js.get('extensionsUsed', []), per_node=per)


def export_glb(objs, path=GLB_PATH):
    """Selection-only GLB: each object moved to the world origin for the export (then put back)."""
    for ob in objs:
        if ob.parent is not None or tuple(ob.rotation_euler) != (0.0, 0.0, 0.0) or tuple(ob.scale) != (1.0, 1.0, 1.0):
            raise RuntimeError('%s must be unparented with identity rotation / scale' % ob.name)
    names = {p.identifier for p in bpy.ops.export_scene.gltf.get_rna_type().properties}
    kw = dict(filepath=path, export_format='GLB', use_selection=True, export_apply=True, export_yup=True,
              export_materials='EXPORT', export_texcoords=True, export_normals=True, export_tangents=False,
              export_vertex_color='ACTIVE', export_all_vertex_colors=False,
              export_active_vertex_color_when_no_material=True, export_cameras=False, export_lights=False,
              export_animations=False, export_draco_mesh_compression_enable=False, export_extras=False,
              export_morph=False, export_skins=False, export_image_format='AUTO')
    dropped = [k for k in kw if k not in names and k != 'filepath']
    kw = {k: v for k, v in kw.items() if k in names or k == 'filepath'}
    saved = [(o, o.location.copy()) for o in objs]
    sel = [o for o in bpy.context.view_layer.objects if o.select_get()]
    active = bpy.context.view_layer.objects.active
    os.makedirs(os.path.dirname(path), exist_ok=True)
    try:
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        for o in objs:
            o.location = (0.0, 0.0, 0.0)
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.context.view_layer.update()
        res = bpy.ops.export_scene.gltf(**kw)
    finally:
        for o, loc in saved:
            o.location = loc
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        for o in sel:
            try:
                o.select_set(True)
            except Exception:
                pass
        bpy.context.view_layer.objects.active = active
        bpy.context.view_layer.update()
    rename_glb(path)
    return res, dropped, verify_glb(path)


def save_master():
    check_file()
    bpy.ops.wm.save_mainfile()
    return bpy.data.filepath
