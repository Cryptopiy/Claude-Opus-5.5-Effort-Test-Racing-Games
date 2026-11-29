"""Velmora city taxi (traffic vehicle, task 5): the City Hatch body (hatch_small.py, imported as a module) with a lit
roof sign reading TAXI front and back, a two-row checker band along both flanks and a taxi-yellow paint default.
Built under SUNWARD_GODOT/City/City_taxi_city, exported to assets/imported/traffic/taxi_city.glb.

Run inside Blender (MCP execute_blender_code), see tools/blender/traffic/run.sh:
    tools/blender/traffic/run.sh taxi_city.py "'EXPORT': True, 'RENDER': True"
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
import sign_font as sf  # noqa: E402
importlib.reload(sf)

EXPORT = globals().get('EXPORT', False)
RENDER = globals().get('RENDER', False)
KEEP_SOLO = globals().get('KEEP_SOLO', False)

base = tc.load_base('hatch_small')
base.CAR_ID = 'taxi_city'
base.CAR_NAME = 'Velmora Taxi'
base.PAINT_HEX, base.PAINT_LIN = '#E8B414', (0.807, 0.456, 0.007)

_base_materials = base.make_materials
_base_interior = base.interior


def make_materials():
    m = _base_materials()
    m['TaxiSign'] = dict(base=(0.95, 0.90, 0.70), roughness=0.30, emission=(1.0, 0.86, 0.52), strength=1.4)
    m['Check'] = dict(base=(0.86, 0.86, 0.84), roughness=0.40)
    return m


def roof_sign(S_):
    """Lit sign box on two feet across the roof, TAXI in black dot-matrix letters on the front and rear faces."""
    p = ck.Part()
    yc = -0.400
    zr = S_.snap('top', 0.0, yc).z
    z0, h, d, w = zr + 0.030, 0.160, 0.200, 0.640
    p.extend(ck.rbox('x', -w / 2, w / 2, (yc, z0 + h / 2), d, h, 0.045, 'TaxiSign', n=2))
    p.extend(ck.rbox('x', -w / 2 - 0.004, w / 2 + 0.004, (yc, z0 + 0.012), d + 0.010, 0.024, 0.008, 'Trim', n=1))
    for x in (-0.20, 0.20):
        zf = S_.snap('top', x, yc).z
        p.extend(ck.abox((x - 0.035, yc - 0.060, zf - 0.010), (x + 0.035, yc + 0.060, z0 + 0.004), 'Trim'))
    zt = z0 + h / 2 + 0.006
    p.extend(sf.centered('TAXI', (0.0, yc + d / 2, zt), (-1, 0, 0), (0, 0, 1), 0.016, 'Trim', lift=0.002))
    p.extend(sf.centered('TAXI', (0.0, yc - d / 2, zt), (1, 0, 0), (0, 0, 1), 0.016, 'Trim', lift=0.002))
    return p


def checker_band(S_):
    """Right flank: white strip with two staggered rows of black squares (mirrored for the left flank)."""
    p = ck.Part()
    y0, y1, z0, z1 = -1.400, 1.350, 0.645, 0.725
    strip = ck.densify([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], 0.03)
    p.extend(S_.patch(strip, 'right', offset=0.0040, depth=0.004, res=0.03, mat='Check', smooth=False))
    sq = (z1 - z0) / 2
    for row in range(2):
        za = z0 + row * sq
        y = y0 + row * sq
        while y + sq <= y1 + 1e-6:
            pts = ck.densify([(y, za), (y + sq, za), (y + sq, za + sq), (y, za + sq)], 0.02)
            p.extend(S_.patch(pts, 'right', offset=0.0052, depth=0.004, res=0.0, mat='Trim', smooth=False))
            y += 2 * sq
    return p


def interior(car):
    _base_interior(car)
    S_ = car.shell.surface
    band = checker_band(S_)
    car.add('Body', roof_sign(S_), band, band.mirrored_x())


base.make_materials = make_materials
base.interior = interior

META = dict(base.META)
META.update(cls='city taxi (5-door hatchback, roof sign, checker band)', paint_hex=base.PAINT_HEX,
            paint_lin=base.PAINT_LIN, finish='gloss', height_overall_note='roof sign top ~1.69 m',
            livery='Paint = taxi yellow (repaintable, the traffic data keeps it yellow); TaxiSign = lit roof sign '
                   '(emissive, fixed); Check = white band with black squares (Trim)',
            notes='Variant of hatch_small (same body, wheels, interior); roof sign and checker band are part of Body.')
RENDER_KW = dict(cam_loc=(5.0, 5.6, 1.9), target=(0.0, 0.0, 0.80), lens=50.0, world_strength=0.9, sun_energy=3.8,
                 exposure=-0.3, sun_rot=(0.80, 0.0, 2.30))

if __name__ == '__main__':
    tc.run_variant(base, META, base.WHEEL_R, base.WHEEL_W, RENDER_KW, export_glb=EXPORT, render=RENDER,
                   keep_solo=KEEP_SOLO)
