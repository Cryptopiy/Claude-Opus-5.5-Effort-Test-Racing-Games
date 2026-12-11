"""Warden Bulwark - heavy off-road SUV of the Sunward Road Wardens (police asset #3, task 6).

Variant of the project's own Ridgeback SX body (tools/blender/cars/ridgeback_sx.py, imported as a module, nothing of
Cars/Car_ridgeback_sx is touched): the same loft, glass, interior, lamps, flares and running gear, re-proportioned
(+4 % overall, cabin stretched 12 cm) and re-equipped: the expedition parts (roof basket, snorkel, steel bull bar,
ladder, bare spare wheel) are left out and replaced by a tall push bar with a ram frame and head-lamp guards, a
full-width roof light bar, a row of four roof spot lamps, strobes on the push bar, the mirrors and the top of the
tailgate, a hard spare-wheel cover with the emblem, the Road Wardens livery (navy lower body sweeping up over the rear
quarter, one amber band, navy bonnet panel), ROAD WARDENS lettering on the doors and the spare cover, unit number on
the roof and the tailgate.

Built under SUNWARD_GODOT/Police/Police_police_suv, exported to assets/imported/police/police_suv.glb + .json.

    python tools/gfx/bl.py tools/blender/police/police_suv.py [EXPORT=1] [RENDER=1] [KEEP_SOLO=1] [QA=0]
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

CAR_ID = 'police_suv'
CAR_NAME = 'Warden Bulwark'
UNIT = '31'

base = pc.load_base('ridgeback_sx')
# kx stays 1: the spare-wheel cover is part of Body and has to stay round. The stretch zone lies between the flares.
WARP = pc.Warp(s=1.04, kx=1.0, y_add=[(-0.80, 0.80, 0.12)], axles=(base.YF, base.YR))

# ---------------------------------------------------------------- livery (base coordinates: y forward, z up)
LIVERY = pc.Livery(lines=[((2.30, 0.780), (-0.95, 0.850)), ((-0.95, 0.850), (-2.20, 1.180))], band=0.065,
                   bonnet=dict(x=(0.560, 0.520), y=(1.06, 2.12), z=1.15))
TEXT_PX, TEXT_Z = 0.0170, 0.986                  # ROAD WARDENS on the doors, under the door handles
TEXT_Y = dict(right=0.052, left=-0.253)          # the word gap sits on the exposed B-pillar hinge (y = -0.10)
EMB_C, EMB_R = (1.400, 1.030), 0.075             # emblem on the front wing above the flare
ROOF_NUM = ((0.0, -0.850), 0.100)                # unit number on the roof (top view centre x, y) / pixel
GATE_NUM = ((0.540, 1.325), 0.020)               # unit number on the tailgate beside the spare (rear view x, z)
BAR_Y = 0.350                                    # roof light bar above the front seats
SPOT_Y = 0.690                                   # row of roof spot lamps behind the windscreen header
SPOT_X = (-0.520, -0.200, 0.200, 0.520)


# ---------------------------------------------------------------- base parts left out
def _mute(fn, patches):
    """Run a base detail function with some car_kit builders replaced (name -> wrapper factory)."""
    def wrapped(*a, **k):
        saved = {n: getattr(ck, n) for n in patches}
        for n, make in patches.items():
            setattr(ck, n, make(saved[n]))
        try:
            return fn(*a, **k)
        finally:
            for n, f in saved.items():
                setattr(ck, n, f)
    return wrapped


def _no_mat(mat, idx):
    """Wrapper factory: the builder returns an empty Part when its material argument (position idx) is `mat`."""
    def make(fn):
        def builder(*a, **k):
            m = k.get('mat', a[idx] if len(a) > idx else None)
            return ck.Part() if m == mat else fn(*a, **k)
        return builder
    return make


def _no_wheel(fn):
    return lambda *a, **k: (ck.Part(), ck.Part())


base.roof_rack = lambda S_, C: None
base.snorkel = lambda R: None
# steel bull bar (hoop, uprights, tabs) -> replaced by the push bar
base.front_details = _mute(base.front_details, dict(rod_path=_no_mat('Steel', 2), rod=_no_mat('Steel', 3),
                                                    box_between=_no_mat('Steel', 4)))
# ladder (it hooked onto the roof basket) and the bare spare wheel (a hard cover takes its place)
base.rear_details = _mute(base.rear_details, dict(rod_path=_no_mat('Steel', 2), rod=_no_mat('Steel', 3),
                                                  build_wheel=_no_wheel))


def materials(m):
    m['Paint'] = dict(base=pc.PAINT_WHITE, metallic=0.0, roughness=0.30, coat=0.7, coat_rough=0.04)
    m['Rim'] = dict(base=(0.026, 0.027, 0.030), metallic=0.60, roughness=0.50)       # black steel wheels
    m['Caliper'] = dict(base=(0.10, 0.10, 0.105), roughness=0.4)
    m['Interior'] = dict(m['Interior'], base=(0.052, 0.054, 0.060))                  # dark grey trim
    return pc.livery_materials(m)


def spare_cover():
    """Hard spare-wheel cover on the tailgate carrier: black drum, navy face with the emblem and the lettering."""
    R, W2 = base.WHEEL_R, base.WHEEL_W / 2
    c = base.SPARE
    prof = [(-W2 + 0.010, 0.0), (-W2 + 0.010, R + 0.012), (W2 - 0.020, R + 0.012), (W2 + 0.006, R - 0.006),
            (W2 + 0.014, R - 0.040), (W2 + 0.014, 0.0)]
    part = base.lathe_neg_y(prof, 32, ['Trim', 'Trim', 'Trim', 'LiveryNavy', 'LiveryNavy'], c)
    face = Vector((c.x, c.y - (W2 + 0.014), c.z))
    rt, up = (1, 0, 0), (0, 0, 1)
    emb = pc.flat_emblem(face + Vector((0, 0, 0.010)), rt, up, 0.085, lift=0.003)
    emb.m = [{'LiveryNavy': 'LiveryWhite', 'LiveryWhite': 'LiveryNavy'}.get(k, k) for k in emb.m]
    part.extend(emb)
    part.extend(pc.pf.flat_text('ROAD WARDENS', face + Vector((0, 0, -0.128)), rt, up, 0.0080, 'LiveryWhite',
                                lift=0.003))
    return part


def push_frame(S_, B, ST, strobes):
    """Tall push bar with a ram frame: two uprights, three cross bars, wrap-round head-lamp guard hoops."""
    yb0 = S_.snap('front', 0.0, 0.60).y + 0.075          # bumper face
    yf = yb0 + 0.115
    depth, xw = 0.060, 0.500
    bars = (0.600, 0.840, 1.050)
    pb, y_face = pc.push_bar(yf, 0.470, 1.160, xu=0.300, xw=xw, bars=bars, depth=depth, plate_w=0.060, lean=0.040,
                             back=0.220, top_tube=0.024, bar_h=0.060)
    B.extend(pb)

    def yc(z):                                           # centre line of the cross bars
        return y_face(z) - 0.36 * depth
    xi = xw - 0.020
    for sx in (-1, 1):
        hoop = [(xi, yc(1.050), 1.050), (0.700, yc(1.050) - 0.015, 1.076), (0.800, yc(1.050) - 0.050, 1.040),
                (0.835, yc(0.945) - 0.075, 0.945), (0.800, yc(0.840) - 0.050, 0.850), (0.700, yc(0.840) - 0.015, 0.814),
                (xi, yc(0.840), 0.840)]
        hoop = [Vector((sx * p[0], p[1], p[2])) for p in hoop]
        B.extend(ck.rod_path(ck.cr_resample(hoop, closed=True, sub=3, corners=(0, 6)), 0.018, 'Trim', n=8,
                             closed=True))
        for z in (0.905, 0.985):                         # two guard bars across the lamp
            B.extend(ck.rod((sx * xi, yc(z), z), (sx * 0.828, yc(z) - 0.070, z), 0.010, 'Trim', n=6))
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        c = Vector((sx * 0.160, y_face(1.050), 1.050))
        lens, house = pc.strobe(c, (0, 1, 0), w=0.150, h=0.032, d=0.016, mat=mat, bezel=0.006)
        ST.extend(lens)
        B.extend(house)
        strobes.append(('push_bar', mat, c + Vector((0, 0.016, 0))))
    return yf


def roof_spots(S_, B, LH):
    """Four round spot lamps on a cross tube behind the windscreen header (lenses belong to Lights_Head)."""
    zr = S_.snap('top', 0.0, SPOT_Y).z
    zt = zr + 0.030
    B.extend(ck.rod((-0.640, SPOT_Y, zt), (0.640, SPOT_Y, zt), 0.013, 'Trim', n=8))
    for sx in (-1, 1):
        zf = S_.snap('top', sx * 0.620, SPOT_Y).z
        B.extend(ck.abox((sx * 0.620 - 0.030, SPOT_Y - 0.040, zf - 0.006), (sx * 0.620 + 0.030, SPOT_Y + 0.040, zt + 0.004),
                         'Trim'))
    r, hl = 0.068, 0.050
    for x in SPOT_X:
        c = Vector((x, SPOT_Y, zt + 0.012 + r))
        p0, p1 = c - Vector((0, hl, 0)), c + Vector((0, hl, 0))
        B.extend(ck.tube(p0, p1, r, r * 0.87, 'Trim', 'Chrome', n=16, inner_depth=0.022))
        B.extend(ck.ellipsoid(p0, (r, r * 0.50, r), 'Trim', nu=16, nv=6))
        B.extend(ck.abox((x - 0.016, SPOT_Y - 0.020, zt - 0.004), (x + 0.016, SPOT_Y + 0.020, c.z - r + 0.010), 'Trim'))
        LH.extend(ck.disc(p1 - Vector((0, 0.012, 0)), (0, 1, 0), r * 0.86, 'HeadlightLens', n=16))
    return zt + 0.012 + r


def hook(car):
    """Police equipment + livery, in the Ridgeback's coordinates, before the meshes are finalized."""
    S_ = car.shell.surface
    car.info['livery_faces'] = pc.paint_shell(car, LIVERY)
    car.info['livery_part_faces'] = pc.repaint_parts(car, LIVERY)
    B = ck.Part()
    ST = ck.Part()
    LH = ck.Part()
    strobes = []

    # ---- lettering, emblem, unit numbers (thin patches 3 mm above the paint)
    for view in ('right', 'left'):
        B.extend(pc.decal_text(S_, 'ROAD WARDENS', view, (TEXT_Y[view], TEXT_Z), TEXT_PX, 'LiveryText'))
        B.extend(pc.decal_emblem(S_, view, EMB_C, EMB_R))
    B.extend(pc.decal_text(S_, UNIT, 'top', ROOF_NUM[0], ROOF_NUM[1], 'LiveryText'))
    B.extend(pc.decal_text(S_, UNIT, 'rear', GATE_NUM[0], GATE_NUM[1], 'LiveryText'))
    B.extend(spare_cover())

    # ---- roof light bar on two clamp feet
    z0 = S_.snap('top', 0.0, BAR_Y).z + 0.050
    bar, sl, sr = pc.lightbar(BAR_Y, z0, width=1.34, depth=0.32, height=0.125, ribs=4, base_h=0.034, centre=0.060)
    bar.extend(pc.lightbar_feet(S_, BAR_Y, z0, xs=(0.560,), w=0.100, d=0.150))
    car.add('Lightbar', bar, mats=['LightbarHousing', 'LightbarRed', 'LightbarBlue'])
    car.socket('Socket_LightbarL', sl)
    car.socket('Socket_LightbarR', sr)

    # ---- roof spot lamps, push bar with ram frame
    car.info['spot_z'] = roof_spots(S_, B, LH)
    car.info['push_y'] = push_frame(S_, B, ST, strobes)

    # ---- mirror strobes (front face of the mirror heads)
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        c = Vector((sx * 1.025, 0.834, 1.335))
        lens, house = pc.strobe(c, (0, 1, 0), w=0.110, h=0.030, d=0.012, mat=mat, bezel=0.0)
        ST.extend(lens)
        strobes.append(('mirror', mat, c + Vector((0, 0.012, 0))))
    # ---- rear strobes at the top of the tailgate, either side of the third brake lamp
    F = S_.frame('rear')
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        loc, nor = S_.hit(F, sx * 0.420, 1.812)
        c = Vector((sx * 0.420, loc.y - 0.002, 1.812))
        lens, house = pc.strobe(c, (0, -1, 0), w=0.300, h=0.026, d=0.016, mat=mat, bezel=0.006)
        ST.extend(lens)
        B.extend(house)
        strobes.append(('tailgate', mat, c + Vector((0, -0.016, 0))))

    car.add('Body', B)
    car.add('Lights_Head', LH)
    car.add('Strobes', ST, mats=['StrobeRed', 'StrobeBlue'])
    car.info['strobes'] = strobes


def meta(car):
    W = WARP
    zc = max(st['zc'] for st in base.S)
    return dict(
        cls='police off-road SUV (5-door)', drivetrain='AWD', engine='front', doors=5, seats=5, rim_diameter_in=17,
        eye=W.pt(base.EYE), sw_radius=base.SW_R * W.s, width_pred=lambda v: v.z < 0.85 * W.s,
        length_shell=W.y(base.NOSE_Y) - W.y(base.TAIL_Y), height_roof=W.z(zc),
        ground_clearance=W.z(base.BODY.params_at(0.0)['zb']),
        police=dict(
            force='Sunward Road Wardens', unit=UNIT, role='heavy / roadblock',
            base_body='ridgeback_sx (project catalog car, re-proportioned)', warp=W.describe(),
            livery='Paint (code-paintable, default white) upper body; LiveryNavy lower body sweeping up over the rear '
                   'quarter + bonnet panel + lower tailgate + spare cover face; LiveryAmber band; LiveryText lettering '
                   '/ numbers; LiveryWhite text on the spare cover',
            lightbar='Lightbar object: LightbarRed = left half (x < 0), LightbarBlue = right half, LightbarHousing',
            roof_spots=[ck.to_godot(W.pt((x, SPOT_Y + 0.040, car.info['spot_z']))) for x in SPOT_X],
            spare_cover_center=ck.to_godot(W.pt(base.SPARE)),
            body_floor_note='ground_clearance = body floor; ground_clearance_min = lowest Body vertex (axle housings, '
                            'mud flaps)',
            strobes=[dict(where=w, material=m, position=ck.to_godot(W.pt(p))) for (w, m, p) in car.info['strobes']],
        ))


RENDER_KW = dict(cam_loc=(6.0, 6.8, 1.90), target=(0.0, 0.10, 0.88), lens=50.0)

if __name__ == '__main__':
    CAR = pc.build_variant(base, CAR_ID, CAR_NAME, materials, hook, warp=WARP)
    CAR.objects['Socket_CamBumper'].location = WARP.pt((0.0, CAR.info['push_y'] + 0.045, 0.700))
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
