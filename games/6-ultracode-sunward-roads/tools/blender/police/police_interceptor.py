"""Warden Interceptor - low, wide pursuit coupe of the Sunward Road Wardens (police asset #2, task 6).

Variant of the project's own Sora S2 body (tools/blender/cars/sora_s2.py, imported as a module, nothing of
Cars/Car_sora_s2 is touched): the same loft, glass, interior and lamps, re-proportioned (+3 % overall, another +3 % in
width, cabin and rear overhang stretched, roof dropped 3.5 cm) and fitted with police equipment: slim low-profile roof
light bar, deep front splitter, strobes in the nose slot, on the mirrors and on the rear deck, the Road Wardens livery
(navy lower body sweeping up over the rear haunch, one amber band, navy bonnet panel, black roof), ROAD WARDENS
lettering on the doors, emblem on the front wings, unit number on the roof and the deck.

Built under SUNWARD_GODOT/Police/Police_police_interceptor, exported to assets/imported/police/police_interceptor.glb
+ .json.

    python tools/gfx/bl.py tools/blender/police/police_interceptor.py [EXPORT=1] [RENDER=1] [KEEP_SOLO=1] [QA=0]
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

CAR_ID = 'police_interceptor'
CAR_NAME = 'Warden Interceptor'
UNIT = '07'

base = pc.load_base('sora_s2')
WARP = pc.Warp(s=1.03, kx=1.03, y_add=[(-2.12, -1.72, 0.05), (-0.62, 0.58, 0.05)], z_add=[(0.95, 1.25, -0.035)],
               axles=(base.YF, base.YR))

# ---------------------------------------------------------------- livery (base coordinates: y forward, z up)
LIVERY = pc.Livery(lines=[((2.25, 0.455), (-0.70, 0.575)), ((-0.70, 0.575), (-2.25, 0.900))], band=0.055,
                   bonnet=dict(x=(0.50, 0.38), y=(0.70, 1.88), z=0.70))
TEXT_PX, TEXT_C = 0.0135, (0.205, 0.760)         # ROAD WARDENS on the doors (side view centre y, z)
EMB_C, EMB_R = (0.925, 0.722), 0.066             # emblem on the front wing, above the wing vent
ROOF_NUM = ((0.0, -0.545), 0.034)                # unit number on the black roof (white), antenna between the digits
BOOT_NUM = ((0.0, -1.930), 0.026)
BAR_Y = -0.240                                   # slim light bar just behind the windscreen header


def materials(m):
    m['Paint'] = dict(base=pc.PAINT_WHITE, metallic=0.0, roughness=0.30, coat=0.7, coat_rough=0.04)
    m['Rim'] = dict(base=(0.035, 0.036, 0.040), metallic=0.85, roughness=0.34)       # black alloys
    m['Caliper'] = dict(base=pc.AMBER, roughness=0.40)
    m['InteriorAccent'] = dict(base=pc.NAVY, roughness=0.62)
    return pc.livery_materials(m)


def splitter(S_):
    """Deep gloss-black splitter blade under the base car's carbon lip, following the plan outline of the nose."""
    xs = [-0.82 + 1.64 * k / 32 for k in range(33)]
    front = []
    for x in xs:
        p = S_.snap('front', x, 0.282)                  # beside the nose the ray would run on to the wheel arch
        yn = max(p.y, 1.76) if p is not None else 1.76
        front.append((x, yn + 0.070 - 0.026 * max(0.0, 1.0 - abs(x) / 0.45)))
    prof = front + [(0.74, 1.66), (-0.74, 1.66)]
    prof = list(reversed(prof)) if ck.poly_area(prof) < 0 else prof
    part = ck.sweep_axis('z', [0.234, 0.252], prof, 'Trim')
    for sx in (-1, 1):                                   # two short stays up to the bumper
        part.extend(ck.rod((sx * 0.36, front[16][1] - 0.035, 0.250), (sx * 0.36, front[16][1] - 0.075, 0.305), 0.006,
                           'Chrome', n=6))
    return part


def hook(car):
    """Police equipment + livery, in the Sora's coordinates, before the meshes are finalized."""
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
    B.extend(pc.decal_text(S_, UNIT, 'top', ROOF_NUM[0], ROOF_NUM[1], 'LiveryWhite'))
    B.extend(pc.decal_text(S_, UNIT, 'top', BOOT_NUM[0], BOOT_NUM[1], 'LiveryText'))
    B.extend(pc.decal_text(S_, 'ROAD WARDENS', 'rear', (0.0, 0.820), 0.0072, 'LiveryWhite'))

    # ---- slim low-profile roof bar
    z0 = S_.snap('top', 0.0, BAR_Y).z + 0.026
    bar, sl, sr = pc.lightbar(BAR_Y, z0, width=1.06, depth=0.230, height=0.068, ribs=3, base_h=0.022, centre=0.050)
    bar.extend(pc.lightbar_feet(S_, BAR_Y, z0, xs=(0.40,), w=0.080, d=0.100))
    car.add('Lightbar', bar, mats=['LightbarHousing', 'LightbarRed', 'LightbarBlue'])
    car.socket('Socket_LightbarL', sl)
    car.socket('Socket_LightbarR', sr)

    # ---- front splitter
    B.extend(splitter(S_))

    # ---- strobes in the black slot between the head lamps
    F = S_.frame('front')
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        loc, nor = S_.hit(F, sx * 0.190, 0.6025)
        c = loc + nor * 0.004
        lens, house = pc.strobe(c, nor, w=0.150, h=0.020, d=0.010, mat=mat, bezel=0.005)
        ST.extend(lens)
        B.extend(house)
        strobes.append(('nose', mat, c + nor * 0.010))
    # ---- mirror strobes (front face of the mirror caps)
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        c = Vector((sx * 0.952, 0.522, 0.968))
        lens, house = pc.strobe(c, (0, 1, 0), w=0.100, h=0.020, d=0.010, mat=mat, bezel=0.0)
        ST.extend(lens)
        strobes.append(('mirror', mat, c + Vector((0, 0.010, 0))))
    # ---- rear deck strobes (just behind the base of the rear window)
    for sx, mat in ((-1, 'StrobeRed'), (1, 'StrobeBlue')):
        zd = S_.snap('top', sx * 0.300, -1.750).z
        c = Vector((sx * 0.300, -1.740, zd + 0.019))
        lens, house = pc.strobe(c, (0, -1, 0), w=0.200, h=0.026, d=0.020, mat=mat, bezel=0.006)
        ST.extend(lens)
        B.extend(house)
        strobes.append(('rear_deck', mat, c + Vector((0, -0.020, 0))))

    car.add('Body', B)
    car.add('Strobes', ST, mats=['StrobeRed', 'StrobeBlue'])
    car.info['strobes'] = strobes


def meta(car):
    W = WARP
    zc = max(base.BODY.params_at(y)['zc'] for y in car.shell.ys)
    return dict(
        cls='police pursuit coupe (2+2)', drivetrain='RWD', engine='front-mid', doors=2, seats=4, rim_diameter_in=18,
        eye=W.pt(base.EYE), sw_radius=base.SW_R * W.s,
        width_pred=lambda v: v.z < W.z(0.92) and abs(v.y - W.y(0.47)) > 0.14 * W.s,
        length_shell=W.y(base.NOSE_Y) - W.y(base.TAIL_Y), height_roof=W.z(zc),
        ground_clearance=W.z(base.BODY.params_at(0.0)['zb']),
        police=dict(
            force='Sunward Road Wardens', unit=UNIT, role='interceptor',
            base_body='sora_s2 (project catalog car, re-proportioned)', warp=W.describe(),
            livery='Paint (code-paintable, default white) upper body; LiveryNavy lower body sweeping up over the rear '
                   'haunch + bonnet panel + tail; LiveryAmber band; black (Carbon) roof with the unit number in '
                   'LiveryWhite; LiveryText lettering / deck number; LiveryWhite tail text',
            lightbar='Lightbar object: LightbarRed = left half (x < 0), LightbarBlue = right half, LightbarHousing',
            strobes=[dict(where=w, material=m, position=ck.to_godot(W.pt(p))) for (w, m, p) in car.info['strobes']],
        ))


RENDER_KW = dict(cam_loc=(5.4, 6.0, 1.50), target=(0.0, 0.10, 0.58), lens=50.0)

if __name__ == '__main__':
    CAR = pc.build_variant(base, CAR_ID, CAR_NAME, materials, hook, warp=WARP)
    import bpy
    bpy.context.view_layer.update()
    R, Wd = base.WHEEL_R * WARP.s, base.WHEEL_W_R * WARP.s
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
