"""Velmora refuse truck (traffic vehicle, task 5): the cab-over lorry (lorry_box.py, imported as a module: cab,
chassis, wheels, rear lights) with the box body swapped for a rounded compactor body, a raked rear hopper tailgate
with its loading mouth, hydraulic rams, a bin lifter bar, rear steps with grab handles, amber beacons and a white
side stripe. Built under SUNWARD_GODOT/City/City_garbage_truck, exported to
assets/imported/traffic/garbage_truck.glb.

Run inside Blender (MCP execute_blender_code):
    python tools/blender/mcp_call.py call execute_blender_code --code-file tools/blender/traffic/garbage_truck.py
        --set EXPORT=true --set RENDER=true
"""
import sys
import os
import importlib

PROJECT = r"<project-dir>"
sys.path.insert(0, os.path.join(PROJECT, 'tools', 'blender'))
sys.path.insert(0, os.path.join(PROJECT, 'tools', 'blender', 'traffic'))
import car_kit as ck  # noqa: E402
importlib.reload(ck)
import traffic_common as tc  # noqa: E402
importlib.reload(tc)
from mathutils import Vector  # noqa: E402

EXPORT = globals().get('EXPORT', False)
RENDER = globals().get('RENDER', False)
KEEP_SOLO = globals().get('KEEP_SOLO', False)

base = tc.load_base('lorry_box')
base.CAR_ID = 'garbage_truck'
base.CAR_NAME = 'Velmora Refuse Truck'
base.PAINT_HEX, base.PAINT_LIN = '#2F7A3A', (0.028, 0.195, 0.042)

_base_materials = base.make_materials
_base_interior = base.interior

HW = base.HW_BOX
Y_F = base.Y_BOX_F                  # body front (behind the cab)
Y_H = base.Y_BOX_R + 1.000          # body / hopper split
Z0, Z1 = base.Z_BOX0, base.Z_BOX1 - 0.050


def make_materials():
    m = _base_materials()
    m['Panel'] = dict(base=(0.82, 0.83, 0.82), roughness=0.40)                       # white side stripe
    return m


def compactor_body(B, LT):
    zc, h = (Z0 + Z1) / 2, Z1 - Z0
    B.extend(ck.rbox('y', Y_H, Y_F, (0.0, zc), 2 * HW, h, 0.240, 'Paint', n=3))
    B.extend(ck.abox((-HW + 0.03, Y_H + 0.02, Z0 - 0.015), (HW - 0.03, Y_F - 0.02, Z0 + 0.001), 'Underbody'))
    # seam between body and hopper, front frame ring
    for y0, y1 in ((Y_H - 0.025, Y_H + 0.025), (Y_F - 0.060, Y_F)):
        B.extend(ck.rbox('y', y0, y1, (0.0, zc), 2 * HW + 0.024, h + 0.024, 0.250, 'Trim', n=3))
    for sx in (1, -1):
        # vertical stiffener ribs, white stripe, side marker lamps
        for k in range(1, 6):
            yy = Y_F - k * (Y_F - Y_H) / 6.0
            B.extend(ck.abox((sx * (HW - 0.004), yy - 0.035, Z0 + 0.260), (sx * (HW + 0.030), yy + 0.035, Z1 - 0.260),
                             'Paint'))
        B.extend(ck.abox((sx * (HW - 0.002), Y_H + 0.08, 1.520), (sx * (HW + 0.034), Y_F - 0.10, 1.720), 'Panel'))
        for yy in (0.95, -0.55, -2.05):
            B.extend(ck.abox((sx * (HW - 0.002), yy - 0.040, Z0 + 0.300), (sx * (HW + 0.036), yy + 0.040, Z0 + 0.340),
                             'Amber'))
    # hopper tailgate: raked profile (y, z) swept across the width
    prof = [(Y_H, Z1 - 0.040), (Y_H - 0.550, Z1 - 0.200), (Y_H - 1.050, Z0 + 1.050), (Y_H - 1.120, Z0 + 0.400),
            (Y_H - 0.850, Z0 - 0.100), (Y_H, Z0 - 0.100)]
    B.extend(ck.sweep_axis('x', [-HW + 0.030, HW - 0.030], [prof, prof], 'Paint'))
    # loading mouth (dark) on the lower raked face, lip bar
    d, e = Vector((0.0, prof[3][0], prof[3][1])), Vector((0.0, prof[4][0], prof[4][1]))
    t = (e - d).normalized()
    n = Vector((0.0, -t.z, t.y)) if t.z < 0 else Vector((0.0, t.z, -t.y))
    if n.y > 0:
        n = -n
    a, b = d + t * 0.06 + n * 0.006, e - t * 0.06 + n * 0.006
    B.extend(ck.box_between(a, b, 2 * HW - 0.280, 0.010, 'Trim', up=tuple(n)))
    B.extend(ck.rbox('x', -HW + 0.10, HW - 0.10, (e.y - 0.02, e.z + 0.02), 0.080, 0.080, 0.015, 'Steel', n=1))
    # side rams from the body top to the tailgate
    for sx in (1, -1):
        x = sx * (HW + 0.040)
        B.extend(ck.rod((x, Y_H + 0.150, Z1 - 0.350), (x, Y_H - 0.700, Z0 + 0.800), 0.050, 'Steel', n=10))
        B.extend(ck.rod((x, Y_H - 0.300, Z0 + 1.250), (x, Y_H - 0.700, Z0 + 0.800), 0.032, 'Alu', n=10))
        for (yy, zz) in ((Y_H + 0.150, Z1 - 0.350), (Y_H - 0.700, Z0 + 0.800)):
            B.extend(ck.abox((sx * (HW - 0.010), yy - 0.060, zz - 0.060), (x + sx * 0.050, yy + 0.060, zz + 0.060),
                             'Steel'))
        # rear steps and grab handles
        B.extend(ck.abox((sx * 0.520, -4.500, 0.600), (sx * 1.100, -4.230, 0.650), 'Steel'))
        B.extend(ck.abox((sx * 0.540, -4.300, 0.650), (sx * 0.580, -4.240, 0.950), 'Steel'))
        B.extend(ck.rod((sx * (HW - 0.060), Y_H - 1.090, Z0 + 0.500), (sx * (HW - 0.060), Y_H - 1.000, Z0 + 1.300),
                        0.018, 'Alu', n=8))
        # tail marker lamps high on the hopper corners, amber beacons on the body top
        LT.extend(ck.abox((sx * (HW - 0.200), Y_H - 1.070, Z0 + 1.000), (sx * (HW - 0.060), Y_H - 1.060, Z0 + 1.080),
                          'TaillightLens'))
        B.extend(ck.rod((sx * 0.850, Y_H + 0.300, Z1 - 0.010), (sx * 0.850, Y_H + 0.300, Z1 + 0.050), 0.060, 'Trim',
                        n=12))
        B.extend(ck.ellipsoid((sx * 0.850, Y_H + 0.300, Z1 + 0.100), (0.065, 0.065, 0.070), 'Amber', nu=12, nv=8))
    # bin lifter bar and arms under the mouth
    B.extend(ck.abox((-0.900, -4.330, 0.980), (0.900, -4.250, 1.060), 'Steel'))
    for x in (-0.500, 0.500):
        B.extend(ck.abox((x - 0.040, -4.290, 1.060), (x + 0.040, -4.150, Z0 + 0.050), 'Steel'))
    # cab roof beacon
    zr = base.Z_CAB_ROOF
    B.extend(ck.abox((-0.300, 2.450, zr - 0.020), (0.300, 2.650, zr + 0.040), 'Trim'))
    B.extend(ck.ellipsoid((0.0, 2.550, zr + 0.100), (0.080, 0.080, 0.075), 'Amber', nu=12, nv=8))


base.make_materials = make_materials
base.box_body = compactor_body

META = dict(base.META)
META.update(cls='refuse truck (cab-over day cab, compactor body, rear hopper, 2 axles, dual rear tyres)',
            paint_hex=base.PAINT_HEX, paint_lin=base.PAINT_LIN, height_roof=Z1,
            livery='Paint = cab and compactor body (repaintable); Panel = white side stripe (fixed)',
            cargo={'body': 'compactor %.2f m long, rear hopper with loading mouth and bin lifter' % (Y_F - Y_H)},
            notes='Variant of lorry_box (same cab, chassis, wheels, interior); compactor body and hopper are part of '
                  'Body.')
RENDER_KW = dict(cam_loc=(-9.0, -11.6, 3.4), target=(0.0, -0.8, 1.55), lens=50.0, world_strength=0.9,
                 sun_energy=3.8, exposure=-0.4, sun_rot=(0.80, 0.0, 2.30))

if __name__ == '__main__':
    tc.run_variant(base, META, base.WHEEL_R, base.W_FRONT, RENDER_KW, export_glb=EXPORT, render=RENDER,
                   keep_solo=KEEP_SOLO)
