"""Warden Patrol - 4-door patrol sedan of the Sunward Road Wardens (police asset #1, task 6).

Variant of the project's own Aurelia Saloon body (tools/blender/cars/aurelia_sedan.py, imported as a module, nothing
of Cars/Car_aurelia_sedan is touched): the same loft, glass, interior and lamps, re-proportioned (+1.5 % overall,
cabin stretched) and fitted with police equipment: full-width roof light bar, push bar with two strobes, rear-deck
and mirror strobes, black steel wheels with chrome hub caps, the Road Wardens livery (navy lower body sweeping up
over the rear arch, one amber band, navy bonnet panel), ROAD WARDENS lettering + emblem on the doors, unit number on
the roof and the boot lid.

Built under SUNWARD_GODOT/Police/Police_police_patrol, exported to assets/imported/police/police_patrol.glb + .json.

Run inside the open Blender (project root on the PC):
    python tools/gfx/bl.py tools/blender/police/police_patrol.py [EXPORT=1] [RENDER=1] [KEEP_SOLO=1] [QA=0]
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
import car_kit as ck  # noqa: E402
import police_common as pc  # noqa: E402
importlib.reload(pc)
from mathutils import Vector  # noqa: E402

G = globals()
EXPORT, RENDER, KEEP_SOLO, QA = pc.flag(G, 'EXPORT'), pc.flag(G, 'RENDER'), pc.flag(G, 'KEEP_SOLO'), pc.flag(G, 'QA', True)

CAR_ID = 'police_patrol'
CAR_NAME = 'Warden Patrol'
UNIT = '12'

base = pc.load_base('aurelia_sedan')
WARP = pc.Warp(s=1.015, kx=1.0, y_add=[(-0.92, 0.84, 0.05)], axles=(base.YF, base.YR))

# ---------------------------------------------------------------- livery (base coordinates: y forward, z up)
LIVERY = pc.Livery(lines=[((2.45, 0.455), (-1.05, 0.625)), ((-1.05, 0.625), (-2.20, 1.035))], band=0.065,
                   bonnet=dict(x=(0.455, 0.350), y=(1.13, 2.17), z=0.80))
TEXT_PX, TEXT_C = 0.0165, (-0.275, 0.775)        # ROAD WARDENS on the doors (side view centre y, z)
EMB_C, EMB_R = (0.600, 0.745), 0.095             # emblem on the front door
ROOF_NUM = ((0.0, -0.620), 0.062)                # unit number on the roof (top view centre x, y) / pixel
BOOT_NUM = ((0.0, -1.950), 0.030)
BAR_Y = -0.120                                   # light bar above the B-pillar
PUSH_Y = base.NOSE_Y + 0.085                     # front face of the push bar

base.WHEEL_SPEC = dict(R=base.WHEEL_R, W=base.WHEEL_W, rim_d_in=16, spokes=8, style='disc', segs=48,
                       spoke_dish=-0.016, hub_r=0.066, nuts=0, brake=False,
                       disc=dict(hole_r=0.017, ring_f=0.66, hole_mat='Rubber', rings=4),
                       disc_r=0.150, caliper_angle=150.0, caliper_span=40.0, rear=dict(disc_r=0.140, caliper_span=36.0))


def materials(m):
    m['Paint'] = dict(base=pc.PAINT_WHITE, metallic=0.0, roughness=0.30, coat=0.7, coat_rough=0.04)
    m['Rim'] = dict(base=(0.030, 0.031, 0.034), metallic=0.75, roughness=0.42)       # black steel wheels
    m['Caliper'] = dict(base=(0.10, 0.10, 0.105), roughness=0.4)
    return pc.livery_materials(m)


def hubcaps(car, spec):
    """Chrome dog-dish hub cap over the wheel centre."""
    lip_x = spec['W'] / 2.0 - 0.012
    x0 = lip_x - 0.040
    cap = ck.revolve([(x0 - 0.006, 0.106), (x0 + 0.010, 0.102), (x0 + 0.024, 0.080), (x0 + 0.032, 0.042),
                      (x0 + 0.035, 0.0)], 24, 'Chrome')
    cap.orient(0, ref=Vector((x0 - 0.06, 0.0, 0.0)))
    for k in ('FR', 'RR'):
        car.add('Wheel_' + k, cap)
    for k in ('FL', 'RL'):
        car.add('Wheel_' + k, cap.mirrored_x())


def hook(car):
    """Police equipment + livery, in the Aurelia's coordinates, before the meshes are finalized."""
    S_ = car.shell.surface
    car.info['livery_faces'] = pc.paint_shell(car, LIVERY)
    car.info['livery_part_faces'] = pc.repaint_parts(car, LIVERY)
    B = ck.Part()
    ST = ck.Part()
    strobes = []

    # ---- lettering, emblem, unit numbers (thin patches 3 mm above the paint)
    for view in ('right', 'left'):
        B.extend(pc.decal_text(S_, 'ROAD WARDENS', view, TEXT_C, TEXT_PX, 'LiveryText'))
        B.extend(pc.decal_emblem(S_, view, EMB_C, EMB_R))
    B.extend(pc.decal_text(S_, UNIT, 'top', ROOF_NUM[0], ROOF_NUM[1], 'LiveryText'))
    B.extend(pc.decal_text(S_, UNIT, 'top', BOOT_NUM[0], BOOT_NUM[1], 'LiveryText'))
    B.extend(pc.decal_text(S_, 'ROAD WARDENS', 'rear', (0.0, 0.953), 0.0075, 'LiveryWhite'))

    # ---- roof light bar on two clamp feet
    z0 = S_.snap('top', 0.0, BAR_Y).z + 0.042
    bar, sl, sr = pc.lightbar(BAR_Y, z0, width=1.18, depth=0.30, height=0.108, ribs=3)
    bar.extend(pc.lightbar_feet(S_, BAR_Y, z0, xs=(0.46,), w=0.090, d=0.130))
    car.add('Lightbar', bar, mats=['LightbarHousing', 'LightbarRed', 'LightbarBlue'])
    car.socket('Socket_LightbarL', sl)
    car.socket('Socket_LightbarR', sr)

    # ---- push bar with two strobes on its upper cross bar
    pb, y_face = pc.push_bar(PUSH_Y, 0.330, 0.850, xu=0.265, xw=0.430, bars=(0.550, 0.735), depth=0.055, lean=0.035,
                             back=0.21)
    B.extend(pb)
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        c = Vector((sx * 0.130, y_face(0.735), 0.735))
        lens, house = pc.strobe(c, (0, 1, 0), w=0.125, h=0.028, d=0.016, mat=mat, bezel=0.006)
        ST.extend(lens)
        B.extend(house)
        strobes.append(('push_bar', mat, c + Vector((0, 0.016, 0))))
    # ---- mirror strobes (front face of the mirror caps)
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        c = Vector((sx * 0.978, 0.940, 1.046))
        lens, house = pc.strobe(c, (0, 1, 0), w=0.100, h=0.020, d=0.010, mat=mat, bezel=0.0)
        ST.extend(lens)
        strobes.append(('mirror', mat, c + Vector((0, 0.010, 0))))
    # ---- rear deck strobes (boot lid edge under the rear window)
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        zd = S_.snap('top', sx * 0.330, -1.790).z
        c = Vector((sx * 0.330, -1.780, zd + 0.022))
        lens, house = pc.strobe(c, (0, -1, 0), w=0.200, h=0.030, d=0.022, mat=mat, bezel=0.007)
        ST.extend(lens)
        B.extend(house)
        strobes.append(('rear_deck', mat, c + Vector((0, -0.022, 0))))

    # ---- A-pillar spot lamp on the driver's side
    B.extend(pc.spot_lamp((-0.820, 0.700, 1.205), (-0.700, 0.690, 1.150)))

    car.add('Body', B)
    car.add('Strobes', ST, mats=['StrobeRed', 'StrobeBlue'])
    car.info['strobes'] = strobes


def meta(car):
    W = WARP
    zc = max(base.BODY.params_at(y)['zc'] for y in car.shell.ys)
    return dict(
        cls='police patrol sedan', drivetrain='RWD', engine='front', doors=4, seats=5, rim_diameter_in=16,
        eye=W.pt(base.EYE), sw_radius=base.SW_R * W.s, width_pred=lambda v: v.z < 0.95 * W.s,
        length_shell=W.y(base.NOSE_Y) - W.y(base.TAIL_Y), height_roof=W.z(zc),
        ground_clearance=W.z(base.BODY.params_at(0.0)['zb']),
        police=dict(
            force='Sunward Road Wardens', unit=UNIT, role='patrol',
            base_body='aurelia_sedan (project catalog car, re-proportioned)', warp=W.describe(),
            livery='Paint (code-paintable, default white) upper body; LiveryNavy lower body sweeping up over the rear '
                   'arch + bonnet panel + tail; LiveryAmber band; LiveryText lettering / numbers; LiveryWhite tail text',
            lightbar='Lightbar object: LightbarRed = left half (x < 0), LightbarBlue = right half, LightbarHousing',
            strobes=[dict(where=w, material=m, position=ck.to_godot(W.pt(p))) for (w, m, p) in car.info['strobes']],
        ))


RENDER_KW = dict(cam_loc=(5.6, 6.2, 1.60), target=(0.0, 0.10, 0.66), lens=50.0)

if __name__ == '__main__':
    CAR = pc.build_variant(base, CAR_ID, CAR_NAME, materials, hook, warp=WARP, wheels_hook=hubcaps)
    CAR.objects['Socket_CamBumper'].location = WARP.pt((0.0, PUSH_Y + 0.045, 0.50))
    import bpy
    bpy.context.view_layer.update()
    R, Wd = base.WHEEL_R * WARP.s, base.WHEEL_W * WARP.s
    M = meta(CAR)
    print('livery faces', CAR.info['livery_faces'], 'detail faces', CAR.info['livery_part_faces'])
    print('tris', ck.tri_counts(CAR))
    D = pc.measure(CAR, M)
    print('dims L %.3f (overall %.3f) W %.3f (mirrors %.3f) H %.3f (overall %.3f) wb %.3f track %.3f/%.3f R %.3f gc %.3f'
          % (D['length'], D['length_overall'], D['width'], D['width_with_mirrors'], D['height'], D['height_overall'],
             D['wheelbase'], D['track_front'], D['track_rear'], D['wheel_radius_front'], D['ground_clearance']))
    if QA:
        print('qa', pc.qa_vehicle(CAR, R, Wd))
    if RENDER:
        print('render', pc.render_hero(CAR_ID, os.path.join(pc.DOC_DIR, CAR_ID + '.png'), **RENDER_KW))
    if EXPORT:
        RES, VER, DATA = pc.export_vehicle(CAR, M)
        print('export', RES, VER['bytes'], 'tris', VER['tris_total'], 'nodes', VER['root_children'])
        print('materials', VER['materials'])
        print('sockets', DATA['sockets'])
    if KEEP_SOLO:
        pc.solo(CAR_ID)
    else:
        pc.restore_visibility()
