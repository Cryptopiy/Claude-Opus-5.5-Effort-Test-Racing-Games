"""Velmora city bus, line 1 "Station Loop" (traffic vehicle, task 5): the 12 m coach body (bus_coach.py, imported as
a module) in the city livery (red skirt, light grey upper body) with a dark destination display whose amber
dot-matrix text reads "1 STATION LOOP", and a route number box above the rear window.
Built under SUNWARD_GODOT/City/City_bus_city, exported to assets/imported/traffic/bus_city.glb.

Run inside Blender (MCP execute_blender_code):
    python tools/blender/mcp_call.py call execute_blender_code --code-file tools/blender/traffic/bus_city.py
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
import sign_font as sf  # noqa: E402
importlib.reload(sf)

EXPORT = globals().get('EXPORT', False)
RENDER = globals().get('RENDER', False)
KEEP_SOLO = globals().get('KEEP_SOLO', False)
ROUTE_TEXT = '1 STATION LOOP'

base = tc.load_base('bus_coach')
base.CAR_ID = 'bus_city'
base.CAR_NAME = 'Velmora City Bus'
base.PAINT_HEX, base.PAINT_LIN = '#B8322A', (0.479, 0.032, 0.023)
base.CREAM_LIN = (0.62, 0.64, 0.66)

_base_materials = base.make_materials
_base_interior = base.interior


def make_materials():
    m = _base_materials()
    m['Sign'] = dict(base=(0.010, 0.010, 0.012), roughness=0.35)                    # unlit display face
    m['SignText'] = dict(base=(0.40, 0.20, 0.01), roughness=0.4, emission=(1.0, 0.55, 0.08), strength=2.2)
    return m


def displays():
    p = ck.Part()
    # front: text on the dark display box behind the upper screen (box face y = 5.330, z 2.645 .. 2.780)
    p.extend(sf.centered(ROUTE_TEXT, (0.0, 5.330, 2.7125), (-1, 0, 0), (0, 0, 1), 0.0182, 'SignText', lift=0.002))
    # rear: route number box between the rear window top (z 2.80) and the roof edge
    y = -5.905
    p.extend(ck.abox((-0.220, y, 2.845), (0.220, -5.800, 2.995), 'Sign'))
    p.extend(sf.centered('1', (0.0, y, 2.920), (1, 0, 0), (0, 0, 1), 0.018, 'SignText', lift=0.002))
    return p


def interior(car):
    _base_interior(car)
    car.add('Body', displays())


base.make_materials = make_materials
base.interior = interior

META = dict(base.META)
META.update(cls='city bus, line 1 Station Loop (2 axles, dual rear tyres, front + middle door)',
            paint_hex=base.PAINT_HEX, paint_lin=base.PAINT_LIN,
            livery='Paint = red skirt + pinstripe (repaintable, the traffic data keeps it red); Trim = light grey '
                   'upper body (fixed); Seal = black window band; SignText = amber route display (emissive)',
            notes='Variant of bus_coach (same body, wheels, interior). Route display "1 STATION LOOP" front, route '
                  'number box at the rear; both are part of Body.')
RENDER_KW = dict(cam_loc=(12.6, 15.8, 3.6), target=(0.0, -0.6, 1.55), lens=50.0, world_strength=0.9,
                 sun_energy=3.8, exposure=-0.5, sun_rot=(0.80, 0.0, 2.30))

if __name__ == '__main__':
    tc.run_variant(base, META, base.WHEEL_R, base.W_FRONT, RENDER_KW, export_glb=EXPORT, render=RENDER,
                   keep_solo=KEEP_SOLO)
