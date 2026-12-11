"""EEVEE stills of police assets through execute_blender_code (a real render, so it does not depend on the viewport
redrawing the way the MCP `look` tool does - `look` stalls while other programs hold the GPU / the foreground).

    python tools/gfx/bl.py tools/blender/police/shot.py SOLO=police_kit TARGET=police_kit PREFIX=kit1 VIEWS=f34,r34
        [RES=1280x800] [LENS=50] [ZOOM=1.0] [KEEP=1] [SUN=az/el] [EXPOSURE=0] [NIGHT=1] [GROUND=z] [DOC=1]

SOLO    police ids (or collection names) left visible; everything else under Cars / Traffic / City / Police is excluded
TARGET  object names and / or police ids (all meshes of Police_<id>) the camera frames
VIEWS   names from VIEW_DIRS or x/y/z direction vectors (target -> eye); 'chase' = 9 m behind, 2.5 m up, 30 mm lens;
        'heli' = helicopter view from 45 m; 'below' / 'belly' = looking up at the helicopter
GROUND  height of the QA ground plane for these shots (the helicopter's origin is its cabin floor: GROUND=-0.866
        stands it on its skids, GROUND=-60 puts it in the air); restored to its old height afterwards
DOC     write docs/blender_police/<PREFIX>.png (one view) instead of the QA folder: the hero renders
Images: qa_output/police/blender/<PREFIX>_<view>.png. The camera far clip is pulled in to 300 m for the shot (the kit
library of the city stands a kilometre away on the same ground plane), then restored.
"""
import sys
import os
import math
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
from mathutils import Vector  # noqa: E402

G = globals()
VIEW_DIRS = {
    'f34': (0.7, 1, 0.45), 'r34': (-0.7, -1, 0.45), 'fl34': (-0.7, 1, 0.45), 'rl34': (0.7, -1, 0.45),
    'side': (1, 0, 0.05), 'lside': (-1, 0, 0.05), 'top': (0, 0.02, 1), 'front': (0, 1, 0.10), 'rear': (0, -1, 0.10),
    'low': (0.8, 1, 0.12), 'high': (0.6, 1, 0.9), 'under': (0.5, 1, -0.6),
    'below': (0.30, 0.62, -0.78), 'belly': (0, 0.02, -1), 'rbelow': (-0.45, -0.75, -0.55),
}


def _list(v):
    return list(v) if isinstance(v, (list, tuple)) else [v]


def targets(names):
    out = []
    for n in names:
        col = bpy.data.collections.get('%s_%s' % (pc.GROUP, n)) or bpy.data.collections.get(n)
        ob = bpy.data.objects.get(n) if col is None else None
        if ob is not None:
            out.extend([ob] if ob.type == 'MESH' else [o for o in ob.children_recursive if o.type == 'MESH'])
            continue
        if col is None:
            raise RuntimeError('shot: no object / collection %r' % n)
        out.extend(o for o in col.all_objects if o.type == 'MESH')
    return out


def bbox(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    lo = Vector([min(p[k] for p in pts) for k in range(3)])
    hi = Vector([max(p[k] for p in pts) for k in range(3)])
    return lo, hi


def shoot():
    solo_ = _list(G['SOLO']) if 'SOLO' in G else None
    objs = targets(_list(G['TARGET']))
    prefix = G.get('PREFIX', 'shot')
    views = _list(G.get('VIEWS', 'f34'))
    res = tuple(int(v) for v in str(G.get('RES', '1280x800')).split('x'))
    lens = float(G.get('LENS', 50))
    zoom = float(G.get('ZOOM', 1.0))
    kw = dict(res=res, world_strength=1.15)
    if 'SUN' in G:
        az, el = [math.radians(float(v)) for v in str(G['SUN']).split('/')]
        kw['sun_rot'] = (math.pi / 2 - el, 0.0, az)
    if 'EXPOSURE' in G:
        kw['exposure'] = float(G['EXPOSURE'])
    if pc.flag(G, 'NIGHT'):
        kw.update(world_rgb=(0.010, 0.014, 0.030), sun_energy=0.05, world_strength=1.0)
    if solo_ is not None:
        pc.solo(solo_)
    cam = bpy.data.objects.get('QA_Camera')
    clip = cam.data.clip_end if cam is not None else None
    if cam is not None:
        cam.data.clip_end = 300.0
    doc = pc.flag(G, 'DOC')
    ground = bpy.data.objects.get('QA_Ground')
    ground_z = ground.location.z if ground is not None else 0.0
    if ground is not None and 'GROUND' in G:
        ground.location.z = float(G['GROUND'])
    out = []
    try:
        lo, hi = bbox(objs)
        c = (lo + hi) / 2
        rad = (hi - lo).length / 2
        for name in views:
            png = os.path.join(pc.QA_DIR, '%s_%s.png' % (prefix, str(name).replace('/', '_')))
            if doc:
                png = os.path.join(pc.DOC_DIR, prefix + ('.png' if len(views) == 1 else '_%s.png' % str(name).replace('/', '_')))
            if name == 'chase':
                base = Vector((c.x, c.y, 0.0))
                ck.render_hero(None, png, cam_loc=base + Vector((0.0, -9.0, 2.5)), target=base + Vector((0, 0, 0.9)),
                               lens=30.0, **kw)
            elif name == 'heli':
                base = Vector((c.x, c.y, 0.0))
                ck.render_hero(None, png, cam_loc=base + Vector((-12.0, -22.0, 38.0)), target=base, lens=85.0, **kw)
            else:
                d = Vector(VIEW_DIRS[name] if name in VIEW_DIRS else [float(v) for v in str(name).split('/')]).normalized()
                half = math.atan(18.0 * min(1.0, res[1] / res[0]) / lens)
                dist = rad / math.sin(half) * 0.92 / zoom
                ck.render_hero(None, png, cam_loc=c + d * dist, target=c, lens=lens, **kw)
            out.append((name, os.path.getsize(png)))
    finally:
        if cam is not None:
            cam.data.clip_end = clip
        if ground is not None:
            ground.location.z = ground_z
        if solo_ is not None and not pc.flag(G, 'KEEP'):
            pc.restore_visibility()
    return out


if __name__ == '__main__':
    print('shots', shoot())
