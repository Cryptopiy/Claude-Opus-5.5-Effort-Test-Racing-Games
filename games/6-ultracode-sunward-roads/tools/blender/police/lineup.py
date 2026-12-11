"""Line-up render of the police assets: the three cars, the helicopter on its skids behind them and the four props of
the kit in front. The roots / props are moved for the render only and put back afterwards (in the master file every
asset stands at the origin of its own collection, the props in a row).

    python tools/gfx/bl.py tools/blender/police/lineup.py [NIGHT=1] [NAME=lineup] [RES=1920x1080]

Image: docs/blender_police/<NAME>.png (NIGHT=1: dim moonlight so the emissive lamps carry the picture)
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

G = globals()
IDS = ['police_interceptor', 'police_patrol', 'police_suv', 'police_heli', 'police_kit']
# object -> ((x, y, z), heading in degrees about +Z; negative turns the nose toward the camera on the +X side)
LAYOUT = {
    'police_interceptor': ((-3.30, 0.30, 0.0), -16.0),
    'police_patrol': ((0.30, 0.00, 0.0), -13.0),
    'police_suv': ((4.40, -0.40, 0.0), -10.0),
    'police_heli': ((-0.90, -10.50, 0.866), -18.0),
    'Barrier__police_kit': ((0.30, 7.00, 0.0), -14.0),
    'Cone__police_kit': ((2.45, 7.35, 0.0), 0.0),
    'SpikeStrip__police_kit': ((3.75, 7.30, 0.0), -14.0),
    'Sign__police_kit': ((5.55, 6.90, 0.0), -20.0),
}
CAM, TARGET, LENS = (8.0, 20.0, 4.2), (0.3, -1.2, 0.40), 55.0


def lineup():
    name = G.get('NAME', 'lineup')
    res = tuple(int(v) for v in str(G.get('RES', '1920x1080')).split('x'))
    kw = dict(res=res, world_strength=1.15)
    if pc.flag(G, 'NIGHT'):
        kw.update(world_rgb=(0.012, 0.018, 0.040), sun_energy=0.25, world_strength=1.0, exposure=1.2)
    png = os.path.join(pc.DOC_DIR, name + '.png')
    saved = []
    cam = bpy.data.objects.get('QA_Camera')
    ground = bpy.data.objects.get('QA_Ground')
    clip = cam.data.clip_end if cam is not None else None
    gscale = ground.scale.copy() if ground is not None else None
    pc.solo(IDS)
    try:
        for oname, (loc, deg) in LAYOUT.items():
            ob = bpy.data.objects[oname]
            saved.append((ob, ob.location.copy(), ob.rotation_euler.copy()))
            ob.location = loc
            ob.rotation_euler = (0.0, 0.0, math.radians(deg))
        if cam is not None:
            cam.data.clip_end = 300.0
        if ground is not None:
            ground.scale = (5.0, 5.0, 1.0)
        bpy.context.view_layer.update()
        ck.render_hero(None, png, cam_loc=CAM, target=TARGET, lens=LENS, **kw)
    finally:
        for ob, loc, rot in saved:
            ob.location = loc
            ob.rotation_euler = rot
        if cam is not None:
            cam.data.clip_end = clip
        if ground is not None:
            ground.scale = gscale
        pc.restore_visibility()
        bpy.context.view_layer.update()
    return png, os.path.getsize(png)


if __name__ == '__main__':
    print('lineup', lineup())
