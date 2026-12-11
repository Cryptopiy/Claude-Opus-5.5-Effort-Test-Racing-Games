"""QA renders of the Murkholm Fen rally kit (daylight, EEVEE, material shading).

    python tools/gfx/bl.py tools/blender/rally/rally_render.py                        contact sheet + lineup
    python tools/gfx/bl.py tools/blender/rally/rally_render.py NAMES=Hut_Fen,Tree_Willow VIEW=back TAG=hut
VIEW: front (default, from +Y), back (from -Y), side (from +X), top. TAG: suffix of the sheet file name.
Rendering uses a temporary view layer (only SUNWARD_GODOT/Rally + a temporary QA collection) plus a temporary
world / camera / sun / ground; render settings are restored and every temporary datablock is removed afterwards.
Outputs: qa_output/rally/blender/rally_sheet[_TAG].png, rally_lineup.png, tiles/*.png"""
import os
import sys
import math
import json
import importlib

import bpy
import bmesh
from mathutils import Vector, Matrix

PROJECT = r"<project-dir>"
for _sub in (('tools', 'blender', 'props'), ('tools', 'blender', 'rally')):
    _p = os.path.join(PROJECT, *_sub)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import nature_kit  # noqa: E402
import rally_common  # noqa: E402
importlib.reload(rally_common)
rc = rally_common

G = globals()
NAMES = G.get('NAMES') or []
if isinstance(NAMES, str):
    NAMES = [NAMES]
VIEW = G.get('VIEW', 'front')
TAG = G.get('TAG', '')
TILE = int(G.get('TILE', 400))
LINEUP = rc.flag(G, 'LINEUP', default=not NAMES)
COLS = int(G.get('COLS', 7))
TILE_DIR = os.path.join(rc.QA_DIR, 'tiles')
VIEWS = {'front': Vector((0.5, 0.82, 0.32)), 'back': Vector((-0.5, -0.82, 0.32)), 'side': Vector((0.85, -0.3, 0.35)),
         'top': Vector((0.05, 0.35, 1.0))}
LOW_GROUND = {'Bridge_Timber_Deck', 'Bridge_Timber_Trestle', 'Sawmill_Wheel', 'Pier_Fishing', 'Corduroy_Section'}
ORDER = ['Tree_Spruce_A', 'Tree_Spruce_A_Low', 'Tree_Spruce_B', 'Tree_Spruce_B_Low', 'Tree_Willow',
         'Tree_Willow_Low', 'Tree_Alder', 'Tree_Alder_Low', 'Tree_Birch_Swamp', 'Tree_Birch_Swamp_Low', 'Tree_Snag',
         'Tree_Snag_Low', 'Stump_Roots', 'Log_Fallen', 'Reeds_Tall', 'Sedge_Tuft', 'Moss_Hummock', 'Lily_Pads',
         'Fern_Clump', 'Corduroy_Section', 'Bridge_Timber_Deck', 'Bridge_Timber_Rail', 'Bridge_Timber_Trestle',
         'Boardwalk_Section', 'Pier_Fishing', 'Sawmill_Shed', 'Sawmill_Wheel', 'Sawmill_Flume', 'Log_Stack',
         'Hut_Fen', 'Ford_Gauge', 'Stage_Sign', 'Service_Arch', 'Service_Tent', 'Recovery_Truck', 'Tape_Post',
         'Tyre_Stack', 'Hay_Bale_Round', 'Flag_Marker', 'Spectator_Stand']
QA_COL = '_RallyQA'
QA_LAYER = 'RallyQA_tmp'


def _mat(name, rgb, rough=0.9):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (rgb[0], rgb[1], rgb[2], 1.0)
    try:
        m.use_nodes = True
        b = next(nd for nd in m.node_tree.nodes if nd.type == 'BSDF_PRINCIPLED')
        rc._sock(b, 'Base Color').default_value = (rgb[0], rgb[1], rgb[2], 1.0)
        rc._sock(b, 'Roughness').default_value = rough
    except Exception:
        pass
    return m


def _mesh_obj(name, bm, mat, col):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    col.objects.link(ob)
    return ob


def main():
    import numpy as np
    rc.check_file()
    sc = bpy.context.scene
    r = sc.render
    vs = sc.view_settings
    ee = sc.eevee
    names = [n for n in (NAMES or ORDER) if bpy.data.objects.get(n + rc.SUFFIX)]
    kit = [o for o in bpy.data.collections[rc.GROUP].all_objects if o.type == 'MESH']
    stamp_props = [p.identifier for p in r.bl_rna.properties if p.identifier.startswith('use_stamp')]
    saved = dict(engine=r.engine, rx=r.resolution_x, ry=r.resolution_y, pct=r.resolution_percentage, fp=r.filepath,
                 fmt=r.image_settings.file_format, cam=sc.camera, world=sc.world, transparent=r.film_transparent,
                 vt=vs.view_transform, look=vs.look, exposure=vs.exposure, gamma=vs.gamma,
                 stamps={p: getattr(r, p) for p in stamp_props}, note=r.stamp_note_text, fsize=r.stamp_font_size,
                 sfg=tuple(r.stamp_foreground), sbg=tuple(r.stamp_background),
                 samples=getattr(ee, 'taa_render_samples', None), hr={o.name: o.hide_render for o in kit},
                 comp=r.use_compositing, seq=r.use_sequencer, single=r.use_single_layer,
                 vl_use={vl.name: vl.use for vl in sc.view_layers})
    made_obs, made_data = [], []
    qa = bpy.data.collections.new(QA_COL)
    sc.collection.children.link(qa)
    vl = sc.view_layers.new(QA_LAYER)
    tiles = []
    out = {}
    try:
        for lc in vl.layer_collection.children:
            if lc.collection.name not in ('SUNWARD_GODOT', QA_COL):
                lc.exclude = True
        god = vl.layer_collection.children.get('SUNWARD_GODOT')
        for lc in god.children:
            if lc.collection.name != rc.GROUP:
                lc.exclude = True
        loose = [o for o in sc.collection.objects]
        saved['loose_hr'] = {o.name: o.hide_render for o in loose}
        for o in loose:
            o.hide_render = True
        for v in sc.view_layers:
            v.use = (v.name == QA_LAYER)
        r.use_compositing = False
        r.use_sequencer = False
        r.use_single_layer = False
        world = bpy.data.worlds.new('QA_RallyWorld')
        made_data.append(world)
        try:
            world.use_nodes = True
        except Exception:
            pass
        bg = next((nd for nd in world.node_tree.nodes if nd.type == 'BACKGROUND'), None)
        if bg is not None:
            bg.inputs[0].default_value = (0.52, 0.6, 0.7, 1.0)
            bg.inputs[1].default_value = 0.9
        gmat = _mat('QA_RallyGroundMat', (0.1, 0.11, 0.07))
        rmat = _mat('QA_RallyRefMat', (0.6, 0.12, 0.08))
        made_data += [gmat, rmat]
        gbm = bmesh.new()
        bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=400.0)
        ground = _mesh_obj('QA_RallyGround', gbm, gmat, qa)
        rbm = bmesh.new()
        bmesh.ops.create_cone(rbm, cap_ends=True, segments=10, radius1=0.2, radius2=0.16, depth=1.8,
                              matrix=Matrix.Translation((0, 0, 0.9)))
        ref = _mesh_obj('QA_RallyRef', rbm, rmat, qa)
        cam = bpy.data.objects.new('QA_RallyCam', bpy.data.cameras.new('QA_RallyCam'))
        cam.data.lens = 50.0
        cam.data.clip_end = 2000.0
        qa.objects.link(cam)
        sun = bpy.data.objects.new('QA_RallySun', bpy.data.lights.new('QA_RallySun', 'SUN'))
        sun.data.energy = 3.6
        try:
            sun.data.angle = math.radians(3.0)
        except Exception:
            pass
        Ls = Vector((-0.35, 0.75, 0.62)).normalized() if VIEW != 'back' else Vector((0.35, -0.75, 0.62)).normalized()
        sun.rotation_euler = Ls.to_track_quat('Z', 'Y').to_euler()
        qa.objects.link(sun)
        made_obs += [ground, ref, cam, sun]
        r.engine = 'BLENDER_EEVEE'
        r.resolution_percentage = 100
        r.image_settings.file_format = 'PNG'
        r.film_transparent = False
        vs.view_transform = 'Standard'
        vs.look = 'None'
        vs.exposure = 0.0
        vs.gamma = 1.0
        if saved['samples'] is not None:
            ee.taa_render_samples = 32
        for p in stamp_props:
            setattr(r, p, False)
        r.use_stamp = True
        r.use_stamp_note = True
        r.stamp_font_size = 15
        r.stamp_foreground = (1.0, 1.0, 1.0, 1.0)
        r.stamp_background = (0.0, 0.0, 0.0, 0.55)
        sc.camera = cam
        sc.world = world
        os.makedirs(TILE_DIR, exist_ok=True)
        fov = 2 * math.atan(18.0 / 50.0)
        # warm-up render
        r.resolution_x = r.resolution_y = 64
        r.filepath = os.path.join(TILE_DIR, '_warmup.png')
        cam.location = Vector((420.0, 300.0, 120.0))
        cam.rotation_euler = (Vector((440.0, 380.0, 0.0)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        bpy.ops.render.render(write_still=False)
        r.resolution_x = r.resolution_y = TILE
        view = VIEWS.get(VIEW, VIEWS['front']).normalized()
        for name in names:
            ob = bpy.data.objects[name + rc.SUFFIX]
            for o in kit:
                o.hide_render = (o is not ob)
            M = ob.matrix_world
            ws = [M @ v.co for v in ob.data.vertices]
            zmin = min(p.z for p in ws)
            gz = zmin - 0.002 if name in LOW_GROUND else ob.location.z - 0.002
            ground.location = (ob.location.x, ob.location.y, gz)
            mn = Vector((min(p.x for p in ws), min(p.y for p in ws), max(gz, zmin)))
            mx = Vector((max(p.x for p in ws), max(p.y for p in ws), max(p.z for p in ws)))
            ref.hide_render = False
            ref.location = (mn.x - 0.45, mn.y + 0.2, gz)
            mn.x -= 0.7
            mx.z = max(mx.z, gz + 1.8)
            c = (mn + mx) / 2
            rad = (mx - mn).length / 2
            dist = rad / math.sin(fov / 2) * 0.92
            cam.location = c + view * dist
            cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
            cam.data.clip_start = max(0.01, dist * 0.02)
            tri = rc.tris(ob)
            r.stamp_note_text = '%s  %.2f x %.2f x %.2f m  %d tris' % (
                name, mx.x - mn.x - 0.7, mx.y - mn.y, max(p.z for p in ws) - zmin, tri)
            png = os.path.join(TILE_DIR, name + ('_' + VIEW if VIEW != 'front' else '') + '.png')
            r.filepath = png
            bpy.ops.render.render(write_still=True)
            tiles.append((name, png))
        cols = min(COLS, max(1, len(tiles)))
        rows = (len(tiles) + cols - 1) // cols
        gap = 4
        W = cols * TILE + (cols + 1) * gap
        H = rows * TILE + (rows + 1) * gap
        sheet = np.full((H, W, 4), 0.12, dtype=np.float32)
        sheet[:, :, 3] = 1.0
        for k, (name, png) in enumerate(tiles):
            img = bpy.data.images.load(png, check_existing=False)
            px = np.empty(TILE * TILE * 4, dtype=np.float32)
            img.pixels.foreach_get(px)
            row, colk = divmod(k, cols)
            y0 = H - gap - (row + 1) * TILE - row * gap
            x0 = gap + colk * (TILE + gap)
            sheet[y0:y0 + TILE, x0:x0 + TILE, :] = px.reshape((TILE, TILE, 4))
            bpy.data.images.remove(img)
        sheet_path = os.path.join(rc.QA_DIR, 'rally_sheet%s.png' % (('_' + TAG) if TAG else ''))
        img = bpy.data.images.new('QA_RallySheet', W, H, alpha=False)
        img.pixels.foreach_set(sheet.ravel())
        img.filepath_raw = sheet_path
        img.file_format = 'PNG'
        img.save()
        bpy.data.images.remove(img)
        out['sheet'] = sheet_path
        if LINEUP:
            out['lineup'] = lineup(kit, cam, ground, ref)
    finally:
        r.engine = saved['engine']
        r.resolution_x, r.resolution_y = saved['rx'], saved['ry']
        r.resolution_percentage = saved['pct']
        r.filepath = saved['fp']
        r.image_settings.file_format = saved['fmt']
        r.film_transparent = saved['transparent']
        vs.view_transform = saved['vt']
        vs.look = saved['look']
        vs.exposure = saved['exposure']
        vs.gamma = saved['gamma']
        for p, v in saved['stamps'].items():
            try:
                setattr(r, p, v)
            except Exception:
                pass
        r.stamp_note_text = saved['note']
        r.stamp_font_size = saved['fsize']
        r.stamp_foreground = saved['sfg']
        r.stamp_background = saved['sbg']
        if saved['samples'] is not None:
            ee.taa_render_samples = saved['samples']
        r.use_compositing = saved['comp']
        r.use_sequencer = saved['seq']
        r.use_single_layer = saved['single']
        sc.camera = saved['cam']
        sc.world = saved['world']
        for o in kit:
            o.hide_render = saved['hr'][o.name]
        for nm, hr in saved.get('loose_hr', {}).items():
            if bpy.data.objects.get(nm):
                bpy.data.objects[nm].hide_render = hr
        for v in sc.view_layers:
            if v.name in saved['vl_use']:
                v.use = saved['vl_use'][v.name]
        try:
            sc.view_layers.remove(vl)
        except Exception as e:
            out['view_layer_remove_error'] = str(e)
        for o in made_obs:
            data = o.data
            bpy.data.objects.remove(o, do_unlink=True)
            if data is not None and data.users == 0:
                if isinstance(data, bpy.types.Mesh):
                    bpy.data.meshes.remove(data)
                elif isinstance(data, bpy.types.Camera):
                    bpy.data.cameras.remove(data)
                elif isinstance(data, bpy.types.Light):
                    bpy.data.lights.remove(data)
        for d in made_data:
            if isinstance(d, bpy.types.World):
                bpy.data.worlds.remove(d)
            elif isinstance(d, bpy.types.Material):
                bpy.data.materials.remove(d)
        bpy.data.collections.remove(qa)
    out['tiles'] = len(tiles)
    print(json.dumps(out))


ROWS = [('trees', ['Tree_Spruce_A', 'Tree_Spruce_B', 'Tree_Willow', 'Tree_Alder', 'Tree_Birch_Swamp', 'Tree_Snag']),
        ('lods', ['Tree_Spruce_A_Low', 'Tree_Spruce_B_Low', 'Tree_Willow_Low', 'Tree_Alder_Low',
                  'Tree_Birch_Swamp_Low', 'Tree_Snag_Low']),
        ('plants', ['Stump_Roots', 'Log_Fallen', 'Reeds_Tall', 'Sedge_Tuft', 'Moss_Hummock', 'Lily_Pads',
                    'Fern_Clump']),
        ('structures', ['Corduroy_Section', 'Bridge_Timber_Deck', 'Bridge_Timber_Rail', 'Bridge_Timber_Trestle',
                        'Boardwalk_Section', 'Pier_Fishing', 'Sawmill_Shed', 'Sawmill_Wheel', 'Sawmill_Flume',
                        'Log_Stack', 'Hut_Fen']),
        ('service', ['Ford_Gauge', 'Stage_Sign', 'Service_Arch', 'Service_Tent', 'Recovery_Truck', 'Tape_Post',
                     'Tyre_Stack', 'Hay_Bale_Round', 'Flag_Marker', 'Spectator_Stand'])]


def lineup(kit, cam, ground, ref):
    """One 1920 x 820 daylight shot per layout row (only that row visible), seen from the front (+Y)."""
    sc = bpy.context.scene
    r = sc.render
    ref.hide_render = True
    r.resolution_x, r.resolution_y = 1920, 820
    cam.data.lens = 50.0
    paths = []
    for tag, names in ROWS:
        obs = [bpy.data.objects.get(n + rc.SUFFIX) for n in names]
        obs = [o for o in obs if o is not None]
        if not obs:
            continue
        for o in kit:
            o.hide_render = o not in obs
        ws = [o.matrix_world @ Vector(cb) for o in obs for cb in o.bound_box]
        mn = Vector((min(p.x for p in ws), min(p.y for p in ws), 0.0))
        mx = Vector((max(p.x for p in ws), max(p.y for p in ws), max(p.z for p in ws)))
        c = (mn + mx) / 2
        ground.location = (c.x, c.y, -0.002)
        ground.hide_render = (tag == 'structures')   # deck / trestle / wheel sit below z = 0
        hfov = 2 * math.atan(18.0 / 50.0)
        vfov = 2 * math.atan(18.0 * 820 / 1920 / 50.0)
        w = (mx.x - mn.x) * 1.08
        h = (mx.z - mn.z) * 1.25
        dist = max(w / 2 / math.tan(hfov / 2), h / 2 / math.tan(vfov / 2)) + (mx.y - mn.y) / 2
        view = Vector((0.0, 1.0, 0.28)).normalized()
        cam.location = c + view * dist
        cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
        cam.data.clip_start = 0.5
        r.stamp_note_text = 'Murkholm Fen rally kit - %s (left to right: %s)' % (tag, ', '.join(
            n for n in reversed(names) if bpy.data.objects.get(n + rc.SUFFIX)))
        path = os.path.join(rc.QA_DIR, 'rally_lineup_%s.png' % tag)
        r.filepath = path
        bpy.ops.render.render(write_still=True)
        paths.append(path)
    ground.hide_render = False
    return paths


main()
