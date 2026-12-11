"""Murkholm Fen rally kit (task 7) - main entry: build every prop into SUNWARD_GODOT/Rally, QA report, tree LODs,
optional GLB + meta export, export log, optional master save.

Run in the open Blender (from the project root):
    python tools/gfx/bl.py tools/blender/rally/rally_kit.py                 build + QA report only
    python tools/gfx/bl.py tools/blender/rally/rally_kit.py EXPORT=1        build + export GLB / meta / log
    python tools/gfx/bl.py tools/blender/rally/rally_kit.py EXPORT=1 SAVE=1 ... and save the master .blend
    ONLY=Tree_Willow,Hut_Fen   rebuild only these (no export allowed with ONLY)
Only objects named *__rally_kit inside SUNWARD_GODOT/Rally are created / replaced; nothing else is touched."""
import os
import sys
import json
import hashlib
import datetime
import importlib

import bpy
from mathutils import Vector

PROJECT = r"<project-dir>"
for _sub in (('tools', 'blender', 'props'), ('tools', 'blender', 'rally')):
    _p = os.path.join(PROJECT, *_sub)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import nature_kit  # noqa: E402
import rally_common  # noqa: E402
import rally_veg  # noqa: E402
import rally_build  # noqa: E402
for _m in (nature_kit, rally_common, rally_veg, rally_build):
    importlib.reload(_m)
rc = rally_common

G = globals()
EXPORT = rc.flag(G, 'EXPORT')
SAVE = rc.flag(G, 'SAVE')
ONLY = G.get('ONLY') or []
if isinstance(ONLY, str):
    ONLY = [ONLY]

TREES = ['Tree_Spruce_A', 'Tree_Spruce_B', 'Tree_Willow', 'Tree_Alder', 'Tree_Birch_Swamp', 'Tree_Snag']
LOD_RATIO = {'Tree_Spruce_A': 0.22, 'Tree_Spruce_B': 0.22, 'Tree_Willow': 0.22, 'Tree_Alder': 0.22,
             'Tree_Birch_Swamp': 0.22, 'Tree_Snag': 0.22}
BUDGET = {'tree': 6000, 'plant': 800, 'ground': 300}
CATEGORY = {
    'Tree_Spruce_A': 'tree', 'Tree_Spruce_B': 'tree', 'Tree_Willow': 'tree', 'Tree_Alder': 'tree',
    'Tree_Birch_Swamp': 'tree', 'Tree_Snag': 'tree', 'Stump_Roots': 'plant', 'Log_Fallen': 'plant',
    'Reeds_Tall': 'plant', 'Sedge_Tuft': 'ground', 'Moss_Hummock': 'ground', 'Lily_Pads': 'ground',
    'Fern_Clump': 'plant',
}
ORIGIN = {
    'tree': 'ground at the trunk base',
    'plant': 'ground at the footprint centre',
    'ground': 'ground at the footprint centre',
    'Lily_Pads': 'water surface level: pads float at y = 0.02, put the origin on the water plane',
    'Log_Fallen': 'ground under the log centre; log runs along Godot -Z (Blender +Y), root plate at +Z',
    'Corduroy_Section': 'road surface centre, log tops at y = 0.12, segment 4.0 m along z (tileable)',
    'Bridge_Timber_Deck': 'deck top centre (y = 0), segment 4.0 m along z (tileable), beams down to y = -0.6',
    'Bridge_Timber_Rail': 'post base on the post line (x = 0), segment 4.0 m along z (tileable)',
    'Bridge_Timber_Trestle': 'cap beam top centre (y = 0), piles down to y = -1.0; scale y to reach the bed',
    'Boardwalk_Section': 'ground centre, walking surface at y = 0.5, segment 4.0 m along z (tileable)',
    'Pier_Fishing': 'bank-level ground centre, deck top at y = 0.6, posts to y = -1.5; Godot -Z toward the water',
    'Sawmill_Wheel': 'AXLE CENTRE; axle along x, rotate about local x',
    'Service_Arch': 'road centre on the ground; road 10 m wide along z passes between the towers',
}
CAT_STRUCT = 'structure'
GROUND = {'Bridge_Timber_Deck': -0.57, 'Bridge_Timber_Trestle': -0.97, 'Sawmill_Wheel': -2.45}

ROW_Y = {'tree': 0.0, 'plant': -22.0, 'ground': -22.0, CAT_STRUCT: -44.0, 'service': -76.0}
BASE = Vector((420.0, 420.0, 0.0))
SERVICE = {'Service_Arch', 'Service_Tent', 'Recovery_Truck', 'Tape_Post', 'Tyre_Stack', 'Hay_Bale_Round',
           'Flag_Marker', 'Spectator_Stand', 'Stage_Sign', 'Ford_Gauge'}


def category(name):
    if name in CATEGORY:
        return CATEGORY[name]
    return 'service' if name in SERVICE else CAT_STRUCT


def budget_of(name):
    c = category(name)
    return BUDGET.get(c)


def main():
    rc.check_file()
    grp, kit, lod = rc.collections()
    builders = dict(rally_veg.BUILDERS)
    builders.update(rally_build.BUILDERS)
    names = list(builders)
    todo = [n for n in names if not ONLY or n in ONLY]
    if ONLY and EXPORT:
        raise RuntimeError('EXPORT needs a full build (drop ONLY)')
    built = {}
    infos = {}
    for n in todo:
        pb = builders[n]()
        infos[n] = (dict(pb.sockets), dict(pb.info))
        built[n] = rc.finish(pb, kit, (0.0, 0.0, 0.0))
    # layout (rows per category, x by footprint)
    allobs = {n: bpy.data.objects.get(n + rc.SUFFIX) for n in names}
    xcur = {}
    for n in names:
        ob = allobs[n]
        if ob is None:
            continue
        c = category(n)
        row = 'plant' if c == 'ground' else c
        bb = [Vector(v) for v in ob.bound_box]
        w = max(v.x for v in bb) - min(v.x for v in bb)
        x = xcur.get(row, 0.0)
        ob.location = BASE + Vector((x - min(v.x for v in bb), ROW_Y[c], 0.0))
        xcur[row] = x + w + 4.0
    # LODs
    lows = {}
    for n in TREES:
        src = allobs[n]
        if src is None:
            continue
        if n in built or bpy.data.objects.get(n + '_Low' + rc.SUFFIX) is None:
            lows[n] = rc.make_low(src, lod, LOD_RATIO[n])
        else:
            lows[n] = bpy.data.objects.get(n + '_Low' + rc.SUFFIX)
        lows[n].location = src.location + Vector((0.0, 11.0, 0.0))
    # report
    rep = {}
    for n in names:
        ob = allobs[n]
        if ob is None:
            continue
        a = rc.analyze(ob, ground=GROUND.get(n)) if n in built else dict(name=n, tris=rc.tris(ob))
        b = budget_of(n)
        a['budget'] = b
        a['over_budget'] = bool(b and a['tris'] > b)
        if n in lows:
            lt = rc.tris(lows[n])
            a['low_tris'] = lt
            a['low_pct'] = round(100.0 * lt / max(1, a['tris']), 1)
        rep[n] = a
    out = dict(bad_names=rc.qa_names(grp))
    for n, a in rep.items():
        print('%-22s tris %5s%s budget %s  size %s  ctr %s  isl %s open %s inv %s float %s %s deg %s  %s' % (
            n, a['tris'], (' low %s (%s%%)' % (a['low_tris'], a['low_pct'])) if 'low_tris' in a else '',
            a['budget'], a.get('size'), a.get('centre_xy'), a.get('islands'), a.get('open'), a.get('inverted'),
            a.get('floating'), a.get('floating_at', ''), a.get('degenerate'), 'OVER BUDGET' if a['over_budget'] else ''))
    out['mn_mx'] = {n: (a.get('mn'), a.get('mx')) for n, a in rep.items()}
    if EXPORT:
        out['export'] = export(allobs, lows, infos, rep)
    if SAVE:
        out['saved'] = rc.save_master()
    print(json.dumps(out, indent=None, default=str))


def export(allobs, lows, infos, rep):
    props = [allobs[n] for n in allobs]
    if any(o is None for o in props):
        raise RuntimeError('missing props: %s' % [n for n in allobs if allobs[n] is None])
    objs = props + [lows[n] for n in TREES]
    res, dropped, ver = rc.export_glb(objs, rc.GLB_PATH)
    expected = [n for n in allobs] + [n + '_Low' for n in TREES]
    top = ver['top_level']
    problems = []
    if sorted(top) != sorted(expected):
        problems.append('top-level mismatch: missing %s extra %s' % (sorted(set(expected) - set(top)),
                                                                     sorted(set(top) - set(expected))))
    for nm, p in ver['per_node'].items():
        if p['transform'] or p['children']:
            problems.append('%s has transform/children %s %s' % (nm, p['transform'], p['children']))
    meta = dict(kit='rally_kit', zone='Murkholm Fen', glb='assets/imported/props/rally_kit.glb',
                generated=datetime.datetime.now().strftime('%Y-%m-%d %H:%M:%S'),
                generator='tools/blender/rally/rally_kit.py',
                coordinates='Godot (x right, y up, -z = prop front = Blender +Y); metres; aabb in node space',
                materials=ver['materials'], emissive=ver['emissive'], double_sided=ver['double_sided'],
                objects={})
    for n in list(allobs) + [t + '_Low' for t in TREES]:
        p = ver['per_node'][n]
        mn, mx = p['min'], p['max']
        base = n[:-4] if n.endswith('_Low') else n
        e = dict(category=category(base), tris=p['tris'], aabb_min=mn, aabb_max=mx,
                 size=[round(mx[k] - mn[k], 3) for k in range(3)], materials=p['materials'],
                 origin=ORIGIN.get(base, ORIGIN.get(category(base), 'ground at the footprint centre')))
        if n.endswith('_Low'):
            e['lod_of'] = base
            e['use'] = 'far LOD and shadow caster of %s' % base
            e['tri_pct_of_high'] = round(100.0 * p['tris'] / max(1, ver['per_node'][base]['tris']), 1)
        else:
            b = budget_of(n)
            if b:
                e['budget'] = b
            if n in lows:
                e['lod'] = n + '_Low'
            socks, info = infos.get(n, ({}, {}))
            if socks:
                e['sockets'] = {s: rc.to_godot(v) for s, v in socks.items()}
            if info:
                e.update(info)
        meta['objects'][n] = e
    os.makedirs(os.path.dirname(rc.META_PATH), exist_ok=True)
    with open(rc.META_PATH, 'w', encoding='utf-8') as fh:
        json.dump(meta, fh, indent=1)
    with open(rc.GLB_PATH, 'rb') as fh:
        md5 = hashlib.md5(fh.read()).hexdigest()[:12]
    total = sum(meta['objects'][n]['tris'] for n in allobs)
    line = ('- %s  rally_kit.glb %d bytes md5 %s  %d props + %d LODs  %d tris (props)  %d materials  %s\n'
            % (meta['generated'], ver['bytes'], md5, len(allobs), len(TREES), total, len(ver['materials']),
               'OK' if not problems else 'PROBLEMS: ' + '; '.join(problems)))
    os.makedirs(rc.DOC_DIR, exist_ok=True)
    logp = os.path.join(rc.DOC_DIR, 'EXPORT_LOG.md')
    if not os.path.exists(logp):
        with open(logp, 'w', encoding='utf-8') as fh:
            fh.write('# Rally kit export log (Murkholm Fen)\n\n'
                     'One line per export of `assets/imported/props/rally_kit.glb` (+ `rally_kit_meta.json`), '
                     'written by `tools/blender/rally/rally_kit.py EXPORT=1`.\n\n')
    with open(logp, 'a', encoding='utf-8') as fh:
        fh.write(line)
    return dict(result=list(res), dropped_kwargs=dropped, problems=problems, bytes=ver['bytes'], md5=md5,
                top_level=top, materials=ver['materials'], emissive=ver['emissive'],
                double_sided=ver['double_sided'], images=ver['images'], cameras=ver['cameras'],
                attrs=sorted({a for p in ver['per_node'].values() for a in p['attrs']}), log_line=line.strip())


main()
