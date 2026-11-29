"""Sunward Roads - NATURE kit detail levels (Blender side, fully procedural bpy/bmesh).

Adds, next to the nature kit props (SUNWARD_GODOT/Nature/NatureKit, built by nature_kit.py and left untouched),
the collection SUNWARD_GODOT/Nature/NatureLod with two derived objects per vegetation prop:

  <Prop>_Cards  leaf cards for the near view: folded quads scattered over the exposed faces of the prop's solid
                foliage shells, UV-mapped to one cell of a 2 x 2 leaf atlas (assets/textures/pbr/leaves_*_leaf.png),
                with "puffed" custom normals (pointing away from the crown centre, so a crown shades as one soft
                volume) and the colour attribute "Col" = tint / AO of the shell face under the card,
                Col alpha = a random value per card (flutter phase, hue variation).
  <Prop>_Low    the prop collapsed to a fraction of its triangles (Decimate) for the mid distance.

The game draws <Prop> + <Prop>_Cards close to the camera, <Prop> alone in the middle distance, <Prop>_Low beyond
that and the generated far stand-in last (scripts/world/dressing.gd). Both objects share the prop's origin.

Run inside Blender through the project MCP client:
    python tools/gfx/bl.py tools/blender/props/nature_lod.py "'STEP': 'build'"
STEP: build (ONLY=[prop names] optional) | report | export | save | all
  export  assets/imported/props/nature_lod.glb (objects moved to the origin for the export, then restored; no
          images are written: the game binds the atlases itself). Afterwards: Godot --headless --import, then
          res://tools/bake_props.tscn.
"""
import bpy
import bmesh
import json
import math
import os
import random
import struct
from mathutils import Vector
from mathutils.bvhtree import BVHTree

EXPECTED_BLEND = (r"<local-path>"
                  r"\6.-opus-5.5-forza-ultracode-effort\Opus55ForzaUltracodeEffort.blend")
PROJECT = os.path.dirname(EXPECTED_BLEND)
GLB_PATH = os.path.join(PROJECT, 'assets', 'imported', 'props', 'nature_lod.glb')
ATLAS_DIR = os.path.join(PROJECT, 'assets', 'textures', 'pbr')
COLL = 'NatureLod'
Z = Vector((0.0, 0.0, 1.0))

# kind: atlas ('broad' / 'needle'); size: card edge range in metres; cover: card area per exposed shell area;
# dens: cards per m2 of shell (default cover / mean card area); lift: card centre offset along the shell normal (in card sizes); tilt: random lean of a card off the shell;
# low: Decimate ratio of the <Prop>_Low level (None = no low level); max: card cap.
SPECS = {
    'Tree_Oak_A': dict(kind='broad', size=(1.8, 2.5), cover=2.6, dens=0.95, lift=0.3, tilt=0.6, low=0.3, max=420),
    'Tree_Oak_B': dict(kind='broad', size=(1.75, 2.4), cover=2.6, dens=0.95, lift=0.3, tilt=0.6, low=0.3, max=420),
    'Tree_Poplar': dict(kind='broad', size=(1.2, 1.7), cover=2.4, lift=0.26, tilt=0.5, low=0.3, max=380),
    'Tree_Birch': dict(kind='broad', size=(1.1, 1.5), cover=2.6, lift=0.3, tilt=0.65, low=0.28, max=340),
    'Tree_Olive': dict(kind='broad', size=(0.95, 1.3), cover=2.5, lift=0.3, tilt=0.65, low=0.4, max=280),
    'Tree_Pine_A': dict(kind='needle', size=(2.0, 2.8), cover=2.6, dens=1.3, lift=0.1, tilt=0.25, low=0.55, max=300),
    'Tree_Pine_B': dict(kind='needle', size=(1.9, 2.7), cover=2.6, dens=1.3, lift=0.1, tilt=0.3, low=0.55, max=260),
    'Tree_Palm': dict(kind=None, low=0.5),
    'Tree_Dead': dict(kind=None, low=0.5),
    'Bush_A': dict(kind='broad', size=(0.65, 0.9), cover=2.6, lift=0.25, tilt=0.6, low=None, max=110),
    'Bush_B': dict(kind='broad', size=(0.6, 0.85), cover=2.6, lift=0.25, tilt=0.6, low=None, max=110),
}
CARD_MATS = {'broad': 'NK_Cards_Broad', 'needle': 'NK_Cards_Needle'}
ATLAS = {'broad': 'leaves_broad_leaf.png', 'needle': 'leaves_needle_leaf.png'}
UV_MARGIN = 0.012


def check_file():
    fp = bpy.data.filepath
    if os.path.normcase(os.path.abspath(fp)) != os.path.normcase(EXPECTED_BLEND):
        raise RuntimeError('BLOCKED: wrong blend file %s' % fp)


def ensure_child(name, parent):
    col = bpy.data.collections.get(name)
    if col is None:
        col = bpy.data.collections.new(name)
    if col.name not in [c.name for c in parent.children]:
        parent.children.link(col)
    return col


def lod_collection():
    root = bpy.data.collections.get('SUNWARD_GODOT')
    if root is None:
        raise RuntimeError('SUNWARD_GODOT collection missing')
    return ensure_child(COLL, ensure_child('Nature', root))


def _sock(node, ident, out=False):
    return next(s for s in (node.outputs if out else node.inputs) if s.identifier == ident)


def card_material(kind):
    """Viewport material of the cards: atlas colour x "Col", alpha from the atlas. (The game replaces it.)"""
    name = CARD_MATS[kind]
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
    vc.location = (-400, -60)
    tex = nt.nodes.new('ShaderNodeTexImage')
    tex.location = (-460, 240)
    path = os.path.join(ATLAS_DIR, ATLAS[kind])
    if os.path.exists(path):
        img = bpy.data.images.load(path, check_existing=True)
        img.filepath = bpy.path.relpath(path)
        tex.image = img
    _sock(mix, 'Factor_Float').default_value = 1.0
    nt.links.new(_sock(tex, 'Color', True), _sock(mix, 'A_Color'))
    nt.links.new(_sock(vc, 'Color', True), _sock(mix, 'B_Color'))
    nt.links.new(_sock(mix, 'Result_Color', True), _sock(bsdf, 'Base Color'))
    nt.links.new(_sock(tex, 'Alpha', True), _sock(bsdf, 'Alpha'))
    _sock(bsdf, 'Roughness').default_value = 0.8
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    mat.use_backface_culling = False
    mat.diffuse_color = (0.25, 0.4, 0.15, 1.0)
    mat.roughness = 0.8
    return mat


def _replace(name, coll):
    old = bpy.data.objects.get(name)
    if old is not None:
        if old.name not in coll.objects:
            raise RuntimeError('object %s exists outside %s' % (name, COLL))
        me = old.data
        bpy.data.objects.remove(old, do_unlink=True)
        if me is not None and me.users == 0:
            bpy.data.meshes.remove(me)
    oldme = bpy.data.meshes.get(name)
    if oldme is not None and oldme.users == 0:
        bpy.data.meshes.remove(oldme)


def _inside(bvh, p):
    d = Vector((0.2113, 0.3361, 0.9178)).normalized()
    o = p.copy()
    n = 0
    for _ in range(64):
        hit, nrm, idx, dist = bvh.ray_cast(o, d)
        if hit is None:
            break
        n += 1
        o = hit + d * 1e-4
    return n % 2 == 1


def _rand_unit(R):
    while True:
        v = Vector((R.uniform(-1, 1), R.uniform(-1, 1), R.uniform(-1, 1)))
        if 0.05 < v.length < 1.0:
            return v.normalized()


def _perp(n, R):
    a = _rand_unit(R)
    u = a - n * a.dot(n)
    if u.length < 1e-4:
        return _perp(n, R)
    return u.normalized()


def build_cards(name, coll):
    spec = SPECS[name]
    kind = spec['kind']
    src = bpy.data.objects[name]
    R = random.Random('cards_' + name)
    bm = bmesh.new()
    bm.from_mesh(src.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.faces.ensure_lookup_table()
    cl = bm.loops.layers.float_color.get('Col')
    leaf_idx = {i for i, m in enumerate(src.data.materials) if m is not None and 'Leaf' in m.name}
    faces = [f for f in bm.faces if f.material_index in leaf_idx and f.calc_area() > 1e-5]
    if not faces:
        bm.free()
        raise RuntimeError('%s has no leaf faces' % name)
    verts, tris = [], []
    vmap = {}
    for f in faces:
        t = []
        for v in f.verts:
            if v.index not in vmap:
                vmap[v.index] = len(verts)
                verts.append(v.co.copy())
            t.append(vmap[v.index])
        tris.append(t)
    bvh = BVHTree.FromPolygons(verts, tris)
    lo = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    hi = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    cc = (lo + hi) * 0.5
    rad = (hi - lo) * 0.5
    rad = Vector((max(rad.x, 0.2), max(rad.y, 0.2), max(rad.z, 0.2)))

    def puff(p):
        d = p - cc
        g = Vector((d.x / (rad.x * rad.x), d.y / (rad.y * rad.y), d.z / (rad.z * rad.z)))
        return g.normalized() if g.length > 1e-6 else Z.copy()

    s0, s1 = spec['size']
    mean_s2 = ((s0 + s1) * 0.5) ** 2
    dens = spec.get('dens') or spec['cover'] / mean_s2
    cands = []
    for f in faces:
        n = f.normal
        area = f.calc_area()
        k = dens
        if kind == 'needle':
            if n.z < -0.25:
                continue
        elif n.z < -0.35:
            k *= 0.45
        e = area * k
        cnt = int(e) + (1 if R.random() < e - int(e) else 0)
        col = Vector((1.0, 1.0, 1.0))
        if cl is not None:
            col = Vector((0.0, 0.0, 0.0))
            for lp in f.loops:
                col += Vector(lp[cl][:3])
            col /= len(f.loops)
        a, b, c = [v.co for v in f.verts]
        for _ in range(cnt):
            r1, r2 = R.random(), R.random()
            if r1 + r2 > 1.0:
                r1, r2 = 1.0 - r1, 1.0 - r2
            p = a + (b - a) * r1 + (c - a) * r2
            if _inside(bvh, p + n * 0.3):
                continue
            cands.append((p, n.copy(), col))
    R.shuffle(cands)
    cands = cands[:spec['max']]
    out = bmesh.new()
    ocl = out.loops.layers.float_color.new('Col')
    ouv = out.loops.layers.uv.new('UVMap')
    normals = []
    m = UV_MARGIN
    for (p, n, col) in cands:
        s = R.uniform(s0, s1)
        if kind == 'needle':
            # spray lying on the tier, twig base up-slope (top edge of the atlas cell), tip hanging out and down
            t = -Z - n * (-Z).dot(n)
            if t.length < 0.15:
                t = _perp(n, R)
            t.normalize()
            vdir = -(t + n * R.uniform(0.15, 0.45) + _rand_unit(R) * spec['tilt']).normalized()
            u = n.cross(vdir)
            if u.length < 1e-4:
                continue
            u.normalize()
            nc = u.cross(vdir).normalized()
            w, h = s * R.uniform(0.8, 0.95), s
            c = p + n * spec['lift'] * s - vdir * h * 0.22
            rows = (0.5, 0.0, -0.5)
            arch = (0.0, 0.07 * h, -0.05 * h)
        else:
            nc = (n + _rand_unit(R) * spec['tilt']).normalized()
            u = _perp(nc, R)
            vdir = nc.cross(u).normalized()
            w, h = s, s * R.uniform(0.85, 1.0)
            c = p + n * spec['lift'] * s
            rows = (0.5, -0.5)
            arch = (0.0, 0.0)
        lowz = c.z - abs(vdir.z) * h * 0.5 - abs(u.z) * w * 0.5
        if lowz < 0.3:
            c = c + Z * (0.3 - lowz)                  # keep the card off the ground
        fold = R.uniform(0.08, 0.16) * w
        cx, cy = R.randrange(2), R.randrange(2)
        flip = R.random() < 0.5
        seed = R.random()
        inner = min(1.0, ((c - cc).x / rad.x) ** 2 + ((c - cc).y / rad.y) ** 2 + ((c - cc).z / rad.z) ** 2)
        ao = 0.72 + 0.28 * min(1.0, max(0.0, (inner - 0.25) / 0.6))
        tone = R.uniform(0.9, 1.08) * ao
        colr = (min(1.0, col.x * tone), min(1.0, col.y * tone), min(1.0, col.z * tone), seed)
        nco = nc if nc.dot(puff(c)) >= 0.0 else -nc
        grid = []
        for ri, y in enumerate(rows):
            row = []
            for x in (-0.5, 0.0, 0.5):
                pos = c + u * (x * w) + vdir * (y * h) + nc * ((fold if x == 0.0 else 0.0) + arch[ri])
                bv = out.verts.new(pos)
                normals.append((puff(pos) * 0.62 + nco * 0.3 + Z * 0.14).normalized())
                uu = (0.5 - x) if flip else (x + 0.5)
                uvx = (cx + m + uu * (1.0 - 2.0 * m)) * 0.5
                uvy = 1.0 - (cy + m + (0.5 - y) * (1.0 - 2.0 * m)) * 0.5
                row.append((bv, (uvx, uvy)))
            grid.append(row)
        for ri in range(len(rows) - 1):
            for ci in range(2):
                quad = [grid[ri + 1][ci], grid[ri + 1][ci + 1], grid[ri][ci + 1], grid[ri][ci]]
                face = out.faces.new([q[0] for q in quad])
                face.smooth = True
                for lp, q in zip(face.loops, quad):
                    lp[ocl] = colr
                    lp[ouv].uv = q[1]
    bm.free()
    nm = name + '_Cards'
    _replace(nm, coll)
    me = bpy.data.meshes.new(nm)
    out.to_mesh(me)
    out.free()
    me.materials.append(card_material(kind))
    ca = me.color_attributes.get('Col')
    try:
        me.color_attributes.active_color = ca
        me.color_attributes.render_color_index = list(me.color_attributes).index(ca)
    except Exception:
        pass
    me.normals_split_custom_set_from_vertices([tuple(v) for v in normals])
    me.update()
    ob = bpy.data.objects.new(nm, me)
    coll.objects.link(ob)
    ob.location = src.location.copy()
    return ob


def build_low(name, coll):
    ratio = SPECS[name].get('low')
    if not ratio:
        return None
    src = bpy.data.objects[name]
    nm = name + '_Low'
    _replace(nm, coll)
    tmp_me = src.data.copy()
    tmp = bpy.data.objects.new('_tmp_low', tmp_me)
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


def build(only=None):
    coll = lod_collection()
    out = []
    for name, spec in SPECS.items():
        if only and name not in only:
            continue
        if spec.get('kind'):
            out.append(build_cards(name, coll).name)
        low = build_low(name, coll)
        if low is not None:
            out.append(low.name)
    return out


def lod_objects():
    coll = lod_collection()
    names = []
    for name, spec in SPECS.items():
        if spec.get('kind'):
            names.append(name + '_Cards')
        if spec.get('low'):
            names.append(name + '_Low')
    return [coll.objects[n] for n in names]


def report(only=None):
    rows = []
    for ob in lod_objects():
        base = ob.name.rsplit('_', 1)[0]
        if only and base not in only:
            continue
        me = ob.data
        me.calc_loop_triangles()
        src = bpy.data.objects[base].data
        src.calc_loop_triangles()
        zs = [v.co.z for v in me.vertices] or [0.0]
        rows.append(dict(name=ob.name, tris=len(me.loop_triangles), src_tris=len(src.loop_triangles),
                         cards=len(me.polygons) // (4 if SPECS[base].get('kind') == 'needle' else 2) if ob.name.endswith('_Cards') else None,
                         z=(round(min(zs), 2), round(max(zs), 2)), mats=[m.name for m in me.materials],
                         col='Col' in me.color_attributes, uv=len(me.uv_layers)))
    return rows


def export():
    obs = lod_objects()
    names = {p.identifier for p in bpy.ops.export_scene.gltf.get_rna_type().properties}
    kw = dict(filepath=GLB_PATH, export_format='GLB', use_selection=True, export_apply=True, export_yup=True,
              export_materials='EXPORT', export_texcoords=True, export_normals=True, export_tangents=False,
              export_vertex_color='ACTIVE', export_all_vertex_colors=False,
              export_active_vertex_color_when_no_material=True, export_cameras=False, export_lights=False,
              export_animations=False, export_draco_mesh_compression_enable=False, export_extras=False,
              export_morph=False, export_skins=False, export_image_format='NONE')
    kw = {k: v for k, v in kw.items() if k in names or k == 'filepath'}
    saved_loc = {ob.name: ob.location.copy() for ob in obs}
    sel = [o for o in bpy.context.view_layer.objects if o.select_get()]
    active = bpy.context.view_layer.objects.active
    try:
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        for ob in obs:
            ob.location = (0.0, 0.0, 0.0)
            ob.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        bpy.context.view_layer.update()
        res = bpy.ops.export_scene.gltf(**kw)
    finally:
        for ob in obs:
            ob.location = saved_loc[ob.name]
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        for o in sel:
            try:
                o.select_set(True)
            except Exception:
                pass
        bpy.context.view_layer.objects.active = active
        bpy.context.view_layer.update()
    return res, verify_glb(GLB_PATH, [o.name for o in obs])


def verify_glb(path, expect):
    with open(path, 'rb') as fh:
        raw = fh.read()
    clen, ctype = struct.unpack_from('<I4s', raw, 12)
    js = json.loads(raw[20:20 + clen].decode('utf-8'))
    nodes = js.get('nodes', [])
    top = [nodes[i] for i in js['scenes'][js.get('scene', 0)]['nodes']]
    meshes = js.get('meshes', [])
    acc = js.get('accessors', [])
    per = {}
    for nd in top:
        prims = meshes[nd['mesh']]['primitives'] if 'mesh' in nd else []
        per[nd.get('name')] = dict(tris=sum(acc[p['indices']]['count'] // 3 for p in prims if 'indices' in p),
                                   attrs=sorted({a for p in prims for a in p['attributes']}),
                                   xf=[k for k in ('translation', 'rotation', 'scale', 'matrix') if k in nd])
    return dict(bytes=len(raw), names_ok=sorted(per) == sorted(expect), images=len(js.get('images', [])),
                materials=[m['name'] for m in js.get('materials', [])], nodes=per)


def save():
    check_file()
    bpy.ops.wm.save_mainfile()
    return bpy.data.filepath


if __name__ == '__main__':
    check_file()
    STEP_ = globals().get('STEP', 'build')
    ONLY_ = globals().get('ONLY')
    if STEP_ in ('build', 'all'):
        print('built', build(ONLY_))
    if STEP_ in ('build', 'report', 'all'):
        for d in report(ONLY_):
            print(d)
    if STEP_ in ('export', 'all'):
        res, info = export()
        nodes = info.pop('nodes')
        print('export', res, info)
        for k in nodes:
            print(k, nodes[k])
    if STEP_ in ('save', 'all'):
        print('saved', save())
