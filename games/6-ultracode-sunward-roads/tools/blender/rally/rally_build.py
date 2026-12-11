"""Murkholm Fen rally kit - structures (bridges, causeway, sawmill, service park, course furniture).

Every builder returns a rally_common.PB; Blender +Z up, +Y = front, origin on the ground at the footprint centre
unless the spec says otherwise (Bridge_* / Trestle: deck top; Sawmill_Wheel: axle centre). pb.info holds extra meta
(Blender coordinates; rally_kit.py converts them to Godot coordinates)."""
import math
from mathutils import Vector, Matrix, noise

import rally_common as rc
from rally_common import PB, tube, blob, box, beam, obox, prism, log, rod, revolve, cyl, add_oriented, X, Y, Z, PI
from rally_common import lerp, smoothstep, mul


def wc(R, lo=0.74, hi=1.0):
    """Constant per-part wood shade."""
    return rc.const(R.uniform(lo, hi))


def plank_x(pb, x0, x1, y, w, z0, z1, mat='RK_Wood_Plank', lo=0.72):
    return box(pb, (x0, y - w / 2, z0), (x1, y + w / 2, z1), mat, fcol=wc(pb.R, lo))


def plank_y(pb, y0, y1, x, w, z0, z1, mat='RK_Wood_Plank', lo=0.72):
    return box(pb, (x - w / 2, y0, z0), (x + w / 2, y1, z1), mat, fcol=wc(pb.R, lo))


def post(pb, x, y, z0, z1, s, mat='RK_Wood_Weathered', lo=0.72):
    return box(pb, (x - s / 2, y - s / 2, z0), (x + s / 2, y + s / 2, z1), mat, fcol=rc.ao(pb.R, z0, z0 + 1.0, lo))


def pile(pb, x, y, z0, z1, r, mat='RK_Wood_Log', sides=8):
    R = pb.R
    return tube(pb, [Vector((x, y, z0)), Vector((x, y, (z0 + z1) / 2)), Vector((x, y, z1))], [r, r * 0.97, r * 0.94],
                mat, sides=sides, cap_mat='RK_Wood_Cut',
                vfn=lambda i, j, p: (lerp(0.55, 1.0, smoothstep(z0, z0 + 1.5, p.z)) * R.uniform(0.85, 1.0),) * 3)


def uv_rect(pb, face, o, r, u, w, h):
    """UV 0..1 over a sign face: o = lower-left corner seen from the front, r = reading direction, u = up."""
    o, r, u = Vector(o), Vector(r), Vector(u)
    pb.uv_override.append((face, [((lp.vert.co - o).dot(r) / w, (lp.vert.co - o).dot(u) / h) for lp in face.loops]))


def wheel(pb, c, axis, Rt, W, r_rim, sides=16, tyre='RK_Rubber', rim='RK_Steel', rim_mat2=None, fcol=None):
    """Tyre (closed torus-like profile) + rim disc filling the hole."""
    h = W / 2
    prof = [(-h, r_rim), (-h, Rt - 0.06), (-h + 0.035, Rt), (h - 0.035, Rt), (h, Rt - 0.06), (h, r_rim)]
    revolve(pb, c, axis, prof, sides, tyre, closed=True, smooth=False, fcol=fcol or rc.const(0.9))
    if rim:
        hr = h - 0.03
        revolve(pb, c, axis, [(-hr, 0.0), (-hr, r_rim + 0.012), (hr, r_rim + 0.012), (hr, 0.0)], sides, rim,
                closed=False, smooth=False, fcol=fcol or rc.const(0.8))


def truss(pb, A, B, corners, bay, r_ch=0.04, r_d=0.017, mat='RK_Steel', every=2):
    """Square lattice truss from A to B: 4 chords (corners = 4 offset vectors around the axis), zig-zag diagonals
    on each face, cross bars every `every` bays."""
    A, B = Vector(A), Vector(B)
    n = max(1, round((B - A).length / bay))
    d = (B - A) / n
    for o in corners:
        rod(pb, A + o, B + o, r_ch, mat, sides=6, fcol_k=0.9)
    for f in range(4):
        o1, o2 = corners[f], corners[(f + 1) % 4]
        for k in range(n):
            p, q = A + d * k, A + d * (k + 1)
            if (k + f) % 2 == 0:
                rod(pb, p + o1, q + o2, r_d, mat, sides=4, fcol_k=0.85)
            else:
                rod(pb, p + o2, q + o1, r_d, mat, sides=4, fcol_k=0.85)
        for k in range(0, n + 1, every):
            rod(pb, A + d * k + o1, A + d * k + o2, r_d, mat, sides=4, fcol_k=0.85)


# ---------------------------------------------------------------------------------------------------- road pieces
def corduroy_section():
    pb = PB('Corduroy_Section', 1101)
    R = pb.R
    TOP = 0.12
    for k in range(16):
        y = -1.875 + 0.25 * k
        r = R.uniform(0.108, 0.118)
        zc = TOP - r * 1.03 - R.uniform(0.0, 0.012)
        log(pb, (-3.2 + R.uniform(-0.1, 0.06), y, zc), (3.2 + R.uniform(-0.06, 0.1), y, zc), r, sides=8, bumpy=0.03,
            ao_z=(-0.1, 0.12))
    for x in (-2.55, 2.55):
        log(pb, (x, -2.0, -0.215), (x, 2.0, -0.215), 0.13, sides=8, bumpy=0.0)
    pb.info = dict(tile_axis='z', tile_length=4.0, road_width=6.4, top_y=0.12, log_pitch=0.25,
                   note='16 cross logs at 0.25 m pitch, the pattern repeats exactly every 4.0 m; two stringer logs '
                        'under the cross logs at x = +-2.55 (mostly below y = 0)')
    return pb


def bridge_deck():
    pb = PB('Bridge_Timber_Deck', 1111)
    R = pb.R
    for k in range(16):
        y = -1.875 + 0.25 * k
        plank_x(pb, -3.5 + R.uniform(0.0, 0.03), 3.5 - R.uniform(0.0, 0.03), y, 0.235, -0.09, -R.uniform(0.0, 0.004))
    for x in (-2.4, 2.4):
        box(pb, (x - 0.16, -2.0, -0.6), (x + 0.16, 2.0, -0.09), 'RK_Wood_Log', fcol=rc.ao(R, -0.6, -0.1, 0.7))
    for x in (-0.8, 0.8):
        box(pb, (x - 0.11, -2.0, -0.33), (x + 0.11, 2.0, -0.09), 'RK_Wood_Weathered', fcol=wc(R, 0.6, 0.8))
    for y in (-1.0, 1.0):
        box(pb, (-2.6, y - 0.1, -0.45), (2.6, y + 0.1, -0.33), 'RK_Wood_Weathered', fcol=wc(R, 0.6, 0.8))
    pb.info = dict(tile_axis='z', tile_length=4.0, deck_width=7.0, top_y=0.0, beam_bottom_y=-0.6,
                   note='origin = deck top centre; planks across x at 0.25 m pitch; main beams at x = +-2.4 '
                        '(0.32 wide, down to y = -0.6); rails go at x = +-3.42 (Bridge_Timber_Rail, rotate 180 deg '
                        'for the other side is not needed: the rail is symmetric)')
    return pb


def bridge_rail():
    pb = PB('Bridge_Timber_Rail', 1121)
    R = pb.R
    for y in (-1.0, 1.0):
        post(pb, 0.0, y, 0.0, 1.04, 0.16, lo=0.8)
        beam(pb, (0.0, y - 0.6, 0.28), (0.0, y - 0.06, 0.88), 0.09, 0.05, 'RK_Wood_Weathered', up=(1, 0, 0),
             fcol=wc(R, 0.7, 0.9))
        beam(pb, (0.0, y + 0.6, 0.28), (0.0, y + 0.06, 0.88), 0.09, 0.05, 'RK_Wood_Weathered', up=(1, 0, 0),
             fcol=wc(R, 0.7, 0.9))
    box(pb, (-0.11, -2.0, 1.04), (0.11, 2.0, 1.1), 'RK_Wood_Plank', fcol=wc(R, 0.8, 0.95))         # cap rail
    box(pb, (-0.045, -2.0, 0.52), (0.045, 2.0, 0.66), 'RK_Wood_Plank', fcol=wc(R, 0.75, 0.9))       # mid rail
    box(pb, (-0.05, -2.0, 0.0), (0.05, 2.0, 0.22), 'RK_Wood_Weathered', fcol=wc(R, 0.6, 0.75))      # kick board
    pb.info = dict(tile_axis='z', tile_length=4.0, height=1.1, post_pitch=2.0,
                   note='one side, symmetric about x = 0 (posts at z = +-1.0); place the post line at the deck edge')
    return pb


def bridge_trestle():
    pb = PB('Bridge_Timber_Trestle', 1131)
    R = pb.R
    xs = (-2.7, -0.9, 0.9, 2.7)
    for x in xs:
        pile(pb, x, 0.0, -1.0, -0.12, 0.16)
    box(pb, (-3.7, -0.19, -0.3), (3.7, 0.19, 0.0), 'RK_Wood_Log', fcol=rc.ao(R, -0.3, 0.0, 0.8))
    beam(pb, (-2.7, 0.2, -0.32), (2.7, 0.2, -0.95), 0.2, 0.06, 'RK_Wood_Weathered', up=(0, 1, 0), fcol=wc(R, 0.7, 0.9))
    beam(pb, (2.7, -0.2, -0.32), (-2.7, -0.2, -0.95), 0.2, 0.06, 'RK_Wood_Weathered', up=(0, 1, 0),
         fcol=wc(R, 0.7, 0.9))
    pb.info = dict(width=7.4, top_y=0.0, bottom_y=-1.0,
                   note='pile bent across the deck: origin = cap beam top centre, piles reach y = -1.0; the game '
                        'scales it along y so the piles reach the ground (put it under the deck beams, y = -0.6 '
                        'below the deck top)')
    return pb


def boardwalk():
    pb = PB('Boardwalk_Section', 1141)
    R = pb.R
    for k in range(20):
        y = -1.9 + 0.2 * k
        plank_x(pb, -1.0 + R.uniform(0, 0.04), 1.0 - R.uniform(0, 0.04), y, 0.18, 0.45, 0.5 - R.uniform(0, 0.006),
                lo=0.65)
    for x in (-0.7, 0.7):
        plank_y(pb, -2.0, 2.0, x, 0.1, 0.27, 0.45, 'RK_Wood_Weathered', lo=0.6)
    for y in (-1.0, 1.0):
        box(pb, (-0.95, y - 0.07, 0.15), (0.95, y + 0.07, 0.27), 'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.75))
        for x in (-0.85, 0.85):
            pile(pb, x, y, -0.4, 0.27, 0.075, sides=6)
    pb.info = dict(tile_axis='z', tile_length=4.0, width=2.0, top_y=0.5)
    return pb


def pier():
    pb = PB('Pier_Fishing', 1151)
    R = pb.R
    for k in range(40):
        y = -3.9 + 0.2 * k
        plank_x(pb, -1.0 + R.uniform(0, 0.05), 1.0 - R.uniform(0, 0.05), y, 0.18, 0.55, 0.6 - R.uniform(0, 0.006),
                lo=0.62)
    for x in (-0.75, 0.75):
        plank_y(pb, -4.0, 4.0, x, 0.12, 0.35, 0.55, 'RK_Wood_Weathered', lo=0.55)
    for y in (-3.7, -1.4, 0.9, 3.2):
        box(pb, (-1.05, y - 0.08, 0.21), (1.05, y + 0.08, 0.35), 'RK_Wood_Weathered', fcol=wc(R, 0.5, 0.7))
        for x in (-0.95, 0.95):
            top = 1.05 if y > 3.0 else 0.35
            pile(pb, x, y, -1.5, top, 0.1, sides=7)
    # ladder at the water end
    for x in (-0.28, 0.28):
        beam(pb, (x, 4.08, -1.1), (x, 4.02, 0.58), 0.06, 0.08, 'RK_Wood_Weathered', up=(0, 1, 0), fcol=wc(R, 0.5, 0.7))
    for k in range(5):
        z = -0.85 + 0.3 * k
        rod(pb, (-0.3, 4.06 - 0.004 * k, z), (0.3, 4.06 - 0.004 * k, z), 0.022, 'RK_Wood_Weathered', sides=5)
    box(pb, (-0.3, 3.9, 0.35), (0.3, 4.0, 0.55), 'RK_Wood_Weathered', fcol=wc(R, 0.5, 0.7))
    pb.info = dict(length=8.0, width=2.0, top_y=0.6, post_bottom_y=-1.5, note='+Y (Godot -Z) points to the water')
    return pb


# ---------------------------------------------------------------------------------------------------- sawmill
ROOF_S = 2.1 / 4.9          # rafter slope
RIDGE_Z = 7.0               # underside of the roof sheets at the ridge


def roof_z(y):
    return RIDGE_Z - ROOF_S * abs(y)


def corrugated(pb, x0, x1, side, y_end, pitch=0.5, amp=0.05, t=0.025, mat='RK_Rust'):
    """Corrugated sheet roof slope from the ridge (y = 0) to |y| = y_end on side +1 / -1 (closed slab)."""
    R = pb.R
    ang = math.atan(ROOF_S)
    ev = Vector((0.0, side * math.cos(ang), -math.sin(ang)))
    ew = Vector((0.0, side * math.sin(ang), math.cos(ang)))
    n = int(round((x1 - x0) / (pitch / 2)))
    top = [(x0 + (x1 - x0) * k / n, amp if k % 2 else 0.0) for k in range(n + 1)]
    poly = top + [(u, w - t) for (u, w) in reversed(top)]
    L = y_end / math.cos(ang)
    off = rc.nk.rv(R)

    def fcol(c, nn):
        k = 0.72 + 0.28 * (0.5 + 0.5 * noise.noise(Vector((c.x * 0.35, c.y * 0.35, 0.0)) + off))
        k *= R.uniform(0.92, 1.0)
        return (k, k * 0.95, k * 0.9)
    o = Vector((0.0, 0.0, RIDGE_Z + 0.002))
    return prism(pb, poly, o, X, ew, ev, L, mat, fcol=fcol)


def sawmill_shed():
    pb = PB('Sawmill_Shed', 1201)
    R = pb.R
    xs = (-9.0, -3.0, 3.0, 9.0)
    EAVE = 4.4
    for x in xs:
        for y in (-4.5, 4.5):
            box(pb, (x - 0.3, y - 0.3, -0.12), (x + 0.3, y + 0.3, 0.14), 'RK_Stone', fcol=rc.jit(R, 0.75, 0.95))
            post(pb, x, y, 0.14, EAVE + 0.02, 0.26, lo=0.62)
            for dx in (-1, 1):
                if abs(x + dx * 0.8) <= 9.1:
                    beam(pb, (x, y, EAVE - 0.9), (x + dx * 0.85, y, EAVE + 0.05), 0.14, 0.14, 'RK_Wood_Weathered',
                         up=(0, 1, 0), fcol=wc(R, 0.6, 0.8))
    for y in (-4.5, 4.5):
        box(pb, (-9.35, y - 0.16, EAVE), (9.35, y + 0.16, EAVE + 0.3), 'RK_Wood_Weathered', fcol=wc(R, 0.65, 0.8))
    # trusses
    for x in xs:
        box(pb, (x - 0.12, -4.85, EAVE + 0.02), (x + 0.12, 4.85, EAVE + 0.27), 'RK_Wood_Weathered',
            fcol=wc(R, 0.62, 0.8))
        for side in (-1, 1):
            beam(pb, (x, side * 5.0, EAVE + 0.32), (x, 0.0, RIDGE_Z - 0.2), 0.18, 0.22, 'RK_Wood_Weathered',
                 up=(0, 0, 1), fcol=wc(R, 0.62, 0.8))
            beam(pb, (x, 0.0, EAVE + 0.35), (x, side * 2.5, roof_z(2.5) - 0.15), 0.12, 0.12, 'RK_Wood_Weathered',
                 up=(1, 0, 0), fcol=wc(R, 0.62, 0.8))
        box(pb, (x - 0.1, -0.1, EAVE + 0.2), (x + 0.1, 0.1, RIDGE_Z - 0.12), 'RK_Wood_Weathered', fcol=wc(R, 0.62, 0.8))
    # purlins (top touches the sheet underside)
    for y in (0.35, 1.6, 2.9, 4.2):
        for side in (-1, 1):
            zt = roof_z(y)
            box(pb, (-9.5, side * y - 0.07, zt - 0.15), (9.5, side * y + 0.07, zt + 0.01), 'RK_Wood_Weathered',
                fcol=wc(R, 0.55, 0.75))
    # roof sheets + ridge cap
    for side in (-1, 1):
        corrugated(pb, -9.7, 9.7, side, 5.4)
    ridge = [(-0.34, -0.34 * ROOF_S + 0.02), (0.0, 0.1), (0.34, -0.34 * ROOF_S + 0.02), (0.0, 0.06)]
    prism(pb, ridge, (-9.75, 0.0, RIDGE_Z + 0.03), Y, Z, X, 19.5, 'RK_Rust', fcol=rc.const(0.7))
    # gable cladding (vertical boards, a few missing)
    for gx in (-9.0, 9.0):
        sx = 1 if gx > 0 else -1
        y = -4.35
        while y < 4.36:
            w = R.uniform(0.24, 0.32)
            if R.random() > 0.1:
                ztop = roof_z(abs(y) + w / 2) - 0.02 if abs(y) > w / 2 else RIDGE_Z - 0.1
                box(pb, (gx + sx * 0.13, y - w / 2 + 0.01, EAVE + 0.02), (gx + sx * 0.17, y + w / 2 - 0.01, ztop),
                    'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.85))
            y += w
    # ---- interior: carriage rails + sleepers
    for x in [k * 1.0 for k in range(-8, 9)]:
        box(pb, (x - 0.1, -2.15, -0.03), (x + 0.1, -0.85, 0.12), 'RK_Wood_Weathered', fcol=wc(R, 0.5, 0.7))
    for y in (-1.8, -1.2):
        box(pb, (-8.6, y - 0.035, 0.12), (8.6, y + 0.035, 0.22), 'RK_Steel', fcol=rc.const(0.55))
    # log carriage with a log
    CX0, CX1 = -5.2, -1.8
    for y in (-1.8, -1.2):
        box(pb, (CX0, y - 0.07, 0.36), (CX1, y + 0.07, 0.5), 'RK_Wood_Plank', fcol=wc(R, 0.55, 0.7))
        for x in (CX0 + 0.4, CX1 - 0.4):
            cyl(pb, (x, y, 0.42), Y, 0.2, 0.06, 'RK_Steel', sides=12, fcol=rc.const(0.5))
    box(pb, (CX0, -2.0, 0.5), (CX1, -1.0, 0.62), 'RK_Wood_Plank', fcol=wc(R, 0.6, 0.75))
    for x in (CX0 + 0.3, (CX0 + CX1) / 2, CX1 - 0.3):
        box(pb, (x - 0.08, -2.0, 0.62), (x + 0.08, -1.82, 1.25), 'RK_Steel', fcol=rc.const(0.45))
    log(pb, (CX0 - 0.5, -1.42, 1.0), (CX1 + 0.4, -1.42, 1.0), 0.38, sides=10, r1=0.34)
    # saw bench: timber table, big blade through the slot, arbor, pulley + belt to an old engine
    BX0, BX1 = 0.6, 3.8
    box(pb, (BX0, -1.0, 0.9), (BX1, 0.4, 1.0), 'RK_Wood_Plank', fcol=wc(R, 0.7, 0.85))
    for x in (BX0 + 0.15, BX1 - 0.15):
        for y in (-0.85, 0.25):
            post(pb, x, y, 0.0, 0.9, 0.18, 'RK_Wood_Plank', lo=0.6)
    for y in (-0.85, 0.25):
        box(pb, (BX0 + 0.1, y - 0.06, 0.25), (BX1 - 0.1, y + 0.06, 0.37), 'RK_Wood_Plank', fcol=wc(R, 0.6, 0.75))
    teeth = 40
    blade_c = Vector((2.2, -0.9, 0.78))
    poly = []
    for k in range(teeth):
        a0 = 2 * PI * k / teeth
        a1 = 2 * PI * (k + 0.55) / teeth
        poly.append((math.cos(a0) * 0.74, math.sin(a0) * 0.74))
        poly.append((math.cos(a1) * 0.80, math.sin(a1) * 0.80))
    prism(pb, poly, blade_c + Vector((0, -0.007, 0)), X, Z, Y, 0.014, 'RK_Steel', fcol=rc.const(0.85))
    cyl(pb, blade_c, Y, 0.16, 0.08, 'RK_Steel', sides=10, fcol=rc.const(0.5))
    cyl(pb, (2.2, 0.1, 0.78), Y, 0.06, 2.0, 'RK_Steel', sides=8, fcol=rc.const(0.5))
    for y in (-0.5, 0.25):
        box(pb, (2.0, y - 0.1, 0.0), (2.4, y + 0.1, 0.72), 'RK_Wood_Weathered', fcol=wc(R, 0.5, 0.7))
        box(pb, (2.05, y - 0.08, 0.68), (2.35, y + 0.08, 0.88), 'RK_Rust', fcol=rc.const(0.7))
    PY = 0.95
    cyl(pb, (2.2, PY, 0.78), Y, 0.34, 0.24, 'RK_Rust', sides=14, fcol=rc.const(0.8))
    EXC = Vector((5.8, PY, 0.95))
    cyl(pb, EXC, Y, 0.6, 0.16, 'RK_Rust', sides=16, fcol=rc.const(0.65))
    for s in (1, -1):
        beam(pb, (2.2, PY, 0.78 + s * 0.35), (EXC.x, PY, EXC.z + s * 0.61), 0.2, 0.025, 'RK_Rubber', up=(0, 0, 1),
             fcol=rc.const(0.8))
    box(pb, (5.2, PY + 0.12, 0.0), (6.6, PY + 1.5, 1.35), 'RK_Rust', fcol=rc.ao(R, 0.0, 1.3, 0.6))
    cyl(pb, (5.8, PY + 0.12, 0.95), Y, 0.1, 0.3, 'RK_Steel', sides=8, fcol=rc.const(0.5))
    box(pb, (5.0, PY + 0.05, 0.0), (6.8, PY + 1.6, 0.12), 'RK_Stone', fcol=rc.const(0.8))
    rod(pb, (6.3, PY + 1.2, 1.3), (6.3, PY + 1.2, 3.6), 0.08, 'RK_Rust', sides=8, fcol_k=0.6)
    # sawdust piles + a stack of sawn boards
    for (c, r) in (((2.4, -1.4, -0.12), (0.9, 0.55, 0.32)), ((3.9, -0.4, -0.1), (0.6, 0.6, 0.24)),
                   ((7.3, -3.3, -0.3), (1.5, 1.2, 0.85))):
        blob(pb, c, r, 'RK_Wood_Cut', sub=1, amp=0.12, squash=0.0, fcol=rc.jit(R, 0.86, 1.0))
    for sx in (-7.6, -5.6):
        box(pb, (sx - 0.09, 1.3, 0.0), (sx + 0.09, 3.5, 0.08), 'RK_Wood_Log', fcol=wc(R, 0.45, 0.6))
    for layer in range(6):
        z0 = 0.12 + layer * 0.1
        for sx in (-7.6, -5.6):
            box(pb, (sx - 0.05, 1.4, z0 - 0.056), (sx + 0.05, 3.4, z0 + 0.004), 'RK_Wood_Weathered', fcol=wc(R, 0.5, 0.65))
        for k in range(5):
            y = 1.6 + k * 0.4
            box(pb, (-8.0 + R.uniform(-0.05, 0.05), y - 0.17, z0), (-5.2 + R.uniform(-0.05, 0.05), y + 0.17, z0 + 0.05),
                'RK_Wood_Cut', fcol=wc(R, 0.8, 1.0))
    pb.info = dict(footprint=[18.0, 9.0], ridge_y=7.1,
                   note='open-sided shed, ridge along x; saw blade centre (2.2, 0.78, 0.9) Godot, plane xy; log '
                        'carriage on rails at z = 1.2 / 1.8 (Godot) from x = -8.6 to 8.6')
    pb.sockets['Socket_SawBlade'] = blade_c.copy()
    return pb


def sawmill_wheel():
    pb = PB('Sawmill_Wheel', 1211)
    R = pb.R
    RO, W = 2.5, 1.2
    wet = rc.ao(R, -2.5, 2.5, 0.55)
    for s in (-1, 1):
        a0, a1 = s * 0.6, s * 0.48
        revolve(pb, (0, 0, 0), X, [(min(a0, a1), 2.18), (min(a0, a1), RO), (max(a0, a1), RO), (max(a0, a1), 2.18)],
                32, 'RK_Wood_Weathered', closed=True, smooth=False, fcol=wet)
        for k in range(8):
            a = 2 * PI * k / 8 + (PI / 8 if s > 0 else 0.0)
            d = Vector((0.0, math.cos(a), math.sin(a)))
            beam(pb, Vector((s * 0.54, 0, 0)) + d * 0.3, Vector((s * 0.54, 0, 0)) + d * 2.25, 0.1, 0.12,
                 'RK_Wood_Weathered', up=(1, 0, 0), fcol=wet)
    revolve(pb, (0, 0, 0), X, [(-0.49, 1.86), (-0.49, 1.93), (0.49, 1.93), (0.49, 1.86)], 32, 'RK_Wood_Weathered',
            closed=True, smooth=False, fcol=wet)
    for k in range(24):
        a = 2 * PI * k / 24
        d = Vector((0.0, math.cos(a), math.sin(a)))
        tdir = Vector((0.0, -math.sin(a), math.cos(a)))
        c = d * 2.2 + tdir * 0.0
        obox(pb, c, X, d, tdir, 0.49, 0.3, 0.025, 'RK_Wood_Plank', fcol=wet)
        c2 = d * 2.33 + tdir * 0.12
        obox(pb, c2, X, tdir, -d, 0.49, 0.12, 0.022, 'RK_Wood_Plank', fcol=wet)
    cyl(pb, (0, 0, 0), X, 0.36, 1.3, 'RK_Wood_Log', sides=12, cap_mat='RK_Wood_Cut', fcol=wet)
    cyl(pb, (0, 0, 0), X, 0.11, 1.9, 'RK_Steel', sides=10, fcol=rc.const(0.55))
    for s in (-1, 1):
        cyl(pb, (s * 0.67, 0, 0), X, 0.2, 0.05, 'RK_Rust', sides=10, fcol=rc.const(0.7))
    pb.info = dict(diameter=5.0, width=1.2, axle='x', origin='axle centre (rotate about local x)',
                   note='overshot wheel: place the axle about 0.4 m beyond the flume outflow (Sawmill_Flume socket '
                        'Socket_Outflow) and 2.6 m below it')
    return pb


def sawmill_flume():
    pb = PB('Sawmill_Flume', 1221)
    R = pb.R
    ZB = 1.2
    box(pb, (-0.46, -5.0, ZB), (0.46, 5.0, ZB + 0.06), 'RK_Wood_Plank', fcol=rc.ao(R, ZB, ZB + 0.3, 0.7))
    for s in (-1, 1):
        box(pb, (s * 0.4 - 0.03, -5.0, ZB + 0.06), (s * 0.4 + 0.03, 5.0, 1.55), 'RK_Wood_Plank', fcol=wc(R, 0.65, 0.85))
        for y in [-4.6 + 1.15 * k for k in range(9)]:
            box(pb, (s * 0.45 - 0.035, y - 0.04, ZB - 0.05), (s * 0.45 + 0.035, y + 0.04, 1.58), 'RK_Wood_Weathered',
                fcol=wc(R, 0.55, 0.75))
    box(pb, (-0.46, -5.06, ZB + 0.06), (0.46, -5.0, 1.5), 'RK_Wood_Plank', fcol=wc(R, 0.6, 0.8))
    for y in (-4.5, -2.25, 0.0, 2.25, 4.5):
        box(pb, (-0.7, y - 0.08, ZB - 0.14), (0.7, y + 0.08, ZB), 'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.75))
        for s in (-1, 1):
            beam(pb, (s * 0.62, y, ZB - 0.1), (s * 0.82, y, -0.25), 0.12, 0.12, 'RK_Wood_Weathered', up=(0, 1, 0),
                 fcol=rc.ao(R, 0.0, 1.2, 0.55))
        beam(pb, (-0.7, y + 0.1, 0.25), (0.62, y + 0.1, ZB - 0.15), 0.12, 0.04, 'RK_Wood_Weathered', up=(0, 1, 0),
             fcol=wc(R, 0.55, 0.7))
    pb.sockets['Socket_Outflow'] = Vector((0.0, 5.0, ZB + 0.06))
    pb.info = dict(length=10.0, height=1.55, channel_bottom_y=ZB + 0.06, channel_width=0.74,
                   note='open trough, water runs toward +Y (Godot -Z) and falls off the open end '
                        '(Socket_Outflow); suggested wheel axle relative to the flume origin: '
                        'Godot (0, -1.35, -5.4)')
    return pb


def log_stack():
    pb = PB('Log_Stack', 1231)
    R = pb.R
    rows = [14, 13, 12, 11, 10]
    placed = []
    for ri, cnt in enumerate(rows):
        for k in range(cnt):
            r = R.uniform(0.18, 0.205)
            x = (-(cnt - 1) / 2 + k) * 0.4 + R.uniform(-0.015, 0.015)
            z = r * 0.97
            for (x2, z2, r2) in placed:
                dmax = (r + r2) * 0.94
                if abs(x - x2) < dmax:
                    z = max(z, z2 + math.sqrt(dmax * dmax - (x - x2) ** 2))
            placed.append((x, z, r))
            L = R.uniform(2.4, 2.5)
            y0 = R.uniform(-0.05, 0.05)
            log(pb, (x, y0 - L / 2, z), (x, y0 + L / 2, z), r, sides=8, bumpy=0.03, ao_z=(0.0, 1.0))
    for x in (-2.93, 2.93):
        for y in (-0.8, 0.8):
            tube(pb, [Vector((x, y, -0.3)), Vector((x + (0.04 if x > 0 else -0.04), y, 1.75))], [0.07, 0.06],
                 'RK_Wood_Log', sides=6, cap_mat='RK_Wood_Cut', vfn=lambda i, j, p: (R.uniform(0.7, 0.9),) * 3)
    pb.info = dict(note='cut logs along z (end grain faces Godot -Z / +Z)')
    return pb


def hut_fen():
    pb = PB('Hut_Fen', 1241)
    R = pb.R
    HX, HY = 2.0, 1.5
    Z0, ZE, ZR = 0.3, 2.3, 3.25
    for (x, y) in ((-1.9, -1.4), (1.9, -1.4), (-1.9, 1.4), (1.9, 1.4), (0.0, -1.4), (0.0, 1.4)):
        blob(pb, (x, y, 0.02), (0.26, 0.24, 0.22), 'RK_Stone', sub=0, amp=0.15, squash=0.3, fcol=rc.jit(R, 0.7, 0.95))
    for y in (-HY + 0.08, HY - 0.08):
        box(pb, (-HX - 0.08, y - 0.1, 0.16), (HX + 0.08, y + 0.1, Z0), 'RK_Wood_Log', fcol=wc(R, 0.5, 0.65))
    for k in range(6):
        x = -1.75 + 0.7 * k
        box(pb, (x - 0.08, -HY + 0.02, 0.2), (x + 0.08, HY - 0.02, 0.32), 'RK_Wood_Log', fcol=wc(R, 0.5, 0.65))
    for (x, y) in ((-HX, -HY), (HX, -HY), (-HX, HY), (HX, HY)):
        post(pb, x, y, 0.2, ZE + 0.02, 0.15, lo=0.6)
    DOOR = (-0.45, 0.45, 2.0)
    WIN = (-0.4, 0.4, 1.05, 1.6)
    nb = 9
    hb = (ZE - Z0) / nb
    for k in range(nb):
        z0 = Z0 + k * hb - 0.012
        z1 = Z0 + (k + 1) * hb + 0.012
        f = wc(R, 0.55, 0.9)
        o = 0.012 * (k % 2)
        # back (-Y) and left (-X): full boards
        box(pb, (-HX - 0.03, -HY - 0.06 - o, z0), (HX + 0.03, -HY - 0.01, z1), 'RK_Wood_Weathered', fcol=f)
        box(pb, (-HX - 0.06 - o, -HY - 0.03, z0), (-HX - 0.01, HY + 0.03, z1), 'RK_Wood_Weathered',
            fcol=wc(R, 0.55, 0.9))
        # front (+Y) with the door opening
        if z0 < DOOR[2]:
            box(pb, (-HX - 0.03, HY + 0.01, z0), (DOOR[0], HY + 0.06 + o, z1), 'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.9))
            box(pb, (DOOR[1], HY + 0.01, z0), (HX + 0.03, HY + 0.06 + o, z1), 'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.9))
        else:
            box(pb, (-HX - 0.03, HY + 0.01, z0), (HX + 0.03, HY + 0.06 + o, z1), 'RK_Wood_Weathered', fcol=f)
        # right (+X) with the window
        if WIN[2] - hb < z0 < WIN[3]:
            box(pb, (HX + 0.01, -HY - 0.03, z0), (HX + 0.06 + o, WIN[0], z1), 'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.9))
            box(pb, (HX + 0.01, WIN[1], z0), (HX + 0.06 + o, HY + 0.03, z1), 'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.9))
        else:
            box(pb, (HX + 0.01, -HY - 0.03, z0), (HX + 0.06 + o, HY + 0.03, z1), 'RK_Wood_Weathered',
                fcol=wc(R, 0.55, 0.9))
    # door, frame, handle
    box(pb, (DOOR[0], HY - 0.02, Z0), (DOOR[1], HY + 0.03, DOOR[2]), 'RK_Wood_Plank', fcol=rc.const(0.55))
    for k in range(3):
        box(pb, (DOOR[0] + 0.05, HY + 0.03, 0.55 + 0.65 * k), (DOOR[1] - 0.05, HY + 0.06, 0.65 + 0.65 * k),
            'RK_Wood_Plank', fcol=rc.const(0.5))
    box(pb, (DOOR[0] - 0.07, HY + 0.01, DOOR[2]), (DOOR[1] + 0.07, HY + 0.09, DOOR[2] + 0.1), 'RK_Wood_Weathered',
        fcol=rc.const(0.6))
    box(pb, (0.3, HY + 0.03, 1.08), (0.36, HY + 0.1, 1.14), 'RK_Rust', fcol=rc.const(0.6))
    box(pb, (-0.6, HY + 0.02, 0.0), (0.6, HY + 0.5, 0.2), 'RK_Stone', fcol=rc.jit(R, 0.75, 0.9))
    # window
    box(pb, (HX - 0.02, WIN[0], WIN[2]), (HX + 0.03, WIN[1], WIN[3]), 'RK_Glass', fcol=rc.const(1.0))
    for (a, b, c, d) in ((WIN[0] - 0.06, WIN[1] + 0.06, WIN[2] - 0.07, WIN[2]), (WIN[0] - 0.06, WIN[1] + 0.06, WIN[3], WIN[3] + 0.07),
                         (WIN[0] - 0.06, WIN[0], WIN[2], WIN[3]), (WIN[1], WIN[1] + 0.06, WIN[2], WIN[3]),
                         (-0.025, 0.025, WIN[2], WIN[3])):
        box(pb, (HX + 0.01, a, c), (HX + 0.09, b, d), 'RK_Wood_Weathered', fcol=rc.const(0.75))
    # gables (triangular plank infill)
    for gx in (-HX, HX):
        sx = 1 if gx > 0 else -1
        tri = [(-HY - 0.06, ZE), (HY + 0.06, ZE), (0.0, ZR - 0.02)]
        prism(pb, tri, (gx - 0.0 if sx < 0 else gx + 0.0, 0, 0), Y, Z, X * sx, 0.06, 'RK_Wood_Weathered',
              fcol=wc(R, 0.6, 0.8))
    # roof: boards + moss layer + moss lumps + ridge roll
    slope = (ZR - ZE) / HY
    ang = math.atan(slope)
    for side in (-1, 1):
        ev = Vector((0.0, side * math.cos(ang), -math.sin(ang)))
        ew = Vector((0.0, side * math.sin(ang), math.cos(ang)))
        L = (HY + 0.45) / math.cos(ang)
        o = Vector((-HX - 0.35, 0.0, ZR + 0.02))
        prism(pb, [(0.0, 0.0), (2 * HX + 0.7, 0.0), (2 * HX + 0.7, 0.07), (0.0, 0.07)], o, X, ew, ev, L,
              'RK_Wood_Weathered', fcol=rc.const(0.6))
        prism(pb, [(0.05, 0.06), (2 * HX + 0.62, 0.06), (2 * HX + 0.62, 0.15), (0.05, 0.15)], o, X, ew, ev, L - 0.05,
              'RK_Moss', fcol=rc.jit(R, 0.75, 0.95))
        rot = Matrix.Rotation(-side * ang, 3, 'X')
        for k in range(7):
            u = R.uniform(0.3, 2 * HX + 0.4)
            v = R.uniform(0.25, L - 0.35)
            c = o + X * u + ev * v + ew * 0.14
            blob(pb, c, (R.uniform(0.35, 0.6), R.uniform(0.25, 0.4), R.uniform(0.06, 0.1)), 'RK_Moss', sub=0,
                 amp=0.15, squash=0.6, fcol=rc.jit(R, 0.8, 1.0), rot=rot)
    rod(pb, (-HX - 0.35, 0.0, ZR + 0.12), (HX + 0.35, 0.0, ZR + 0.12), 0.14, 'RK_Moss', sides=7, fcol_k=0.85)
    # stove pipe through the roof
    px, py = 1.2, -0.65
    rod(pb, (px, py, 2.0), (px, py, 3.95), 0.075, 'RK_Rust', sides=10, fcol_k=0.65)
    revolve(pb, (px, py, 3.95), Z, [(0.0, 0.0), (0.06, 0.17), (0.2, 0.0)], 10, 'RK_Rust', closed=False, smooth=False,
            fcol=rc.const(0.6))
    for s in (-1, 1):
        rod(pb, (px + s * 0.08, py, 3.93), (px + s * 0.08, py, 4.03), 0.008, 'RK_Rust', sides=4)
    return pb


# ---------------------------------------------------------------------------------------------------- course furniture
def ford_gauge():
    pb = PB('Ford_Gauge', 1301)
    R = pb.R
    post(pb, 0.0, 0.0, -0.5, 1.64, 0.1, 'RK_Wood_Weathered', lo=0.7)
    for k in range(16):
        m = 'RK_Paint_Red' if k % 2 == 0 else 'RK_Paint_White'
        box(pb, (-0.1, -0.065, 0.1 * k), (0.1, 0.065, 0.1 * (k + 1)), m, fcol=rc.ao(R, 0.0, 0.6, 0.6, j=(0.92, 1.0)))
    for k in range(1, 4):
        z = 0.5 * k
        box(pb, (-0.11, -0.072, z - 0.012), (0.11, 0.072, z + 0.012), 'RK_Rubber', fcol=rc.const(1.0))
    box(pb, (-0.12, -0.08, 1.6), (0.12, 0.08, 1.64), 'RK_Paint_White', fcol=rc.const(0.9))
    pb.info = dict(height=1.6, marks='0.1 m red / white bands from y = 0 (bottom band red), black ticks every 0.5 m')
    return pb


def stage_sign():
    pb = PB('Stage_Sign', 1311)
    R = pb.R
    for x in (-0.95, 0.95):
        post(pb, x, 0.0, -0.5, 2.28, 0.1, 'RK_Wood_Plank', lo=0.7)
    W, H, Z0 = 2.4, 1.2, 1.0
    f = obox(pb, (0.0, 0.075, Z0 + H / 2), X, Y, Z, W / 2, 0.025, H / 2, 'RK_Paint_White',
             mats=('RK_Paint_White', 'RK_Paint_White', 'RK_Paint_White', 'RK_Sign_Face', 'RK_Paint_White',
                   'RK_Paint_White'), fcol=rc.const(1.0))
    face = next(fc for fc in f if fc.normal.y > 0.9)
    uv_rect(pb, face, (W / 2, 0.1, Z0), (-1, 0, 0), (0, 0, 1), W, H)
    for (a, b, c, d) in ((-W / 2, W / 2, Z0 - 0.04, Z0), (-W / 2, W / 2, Z0 + H, Z0 + H + 0.04),
                         (-W / 2 - 0.04, -W / 2, Z0 - 0.04, Z0 + H + 0.04), (W / 2, W / 2 + 0.04, Z0 - 0.04, Z0 + H + 0.04)):
        box(pb, (a, 0.045, c), (b, 0.11, d), 'RK_Rubber', fcol=rc.const(1.0))
    pb.info = dict(text_face=dict(centre=[0.0, Z0 + H / 2, -0.1001], size=[W, H], normal=[0.0, 0.0, -1.0],
                                  uv='0..1 over the face, u along Godot +X... reading direction', material='RK_Sign_Face'),
                   note='blank yellow face toward Godot -Z (Blender +Y); the game writes the stage text')
    pb.info['text_face']['uv'] = 'u = 0..1 left to right as read from the front, v = 0..1 bottom to top'
    return pb


def service_arch():
    pb = PB('Service_Arch', 1321)
    R = pb.R
    HT = 0.25
    corners = [Vector((-HT, -HT, 0)), Vector((HT, -HT, 0)), Vector((HT, HT, 0)), Vector((-HT, HT, 0))]
    for sx in (-1, 1):
        x = sx * 5.38
        box(pb, (x - 0.55, -0.55, 0.0), (x + 0.55, 0.55, 0.4), 'RK_Stone', fcol=rc.jit(R, 0.8, 0.95))
        box(pb, (x - 0.38, -0.38, 0.4), (x + 0.38, 0.38, 0.44), 'RK_Steel', fcol=rc.const(0.6))
        truss(pb, (x, 0, 0.42), (x, 0, 5.5), corners, 0.55)
    bc = [Vector((0, -HT, -HT)), Vector((0, HT, -HT)), Vector((0, HT, HT)), Vector((0, -HT, HT))]
    truss(pb, (-5.63, 0, 5.25), (5.63, 0, 5.25), bc, 0.7)
    W, H, Z0 = 9.6, 0.85, 4.05
    f = obox(pb, (0.0, 0.0, Z0 + H / 2), X, Y, Z, W / 2, 0.025, H / 2, 'RK_Paint_White',
             mats=('RK_Paint_White', 'RK_Paint_White', 'RK_Sign_Face', 'RK_Sign_Face', 'RK_Paint_White',
                   'RK_Paint_White'), fcol=rc.const(1.0))
    front = next(fc for fc in f if fc.normal.y > 0.9)
    back = next(fc for fc in f if fc.normal.y < -0.9)
    uv_rect(pb, front, (W / 2, 0.025, Z0), (-1, 0, 0), (0, 0, 1), W, H)
    uv_rect(pb, back, (-W / 2, -0.025, Z0), (1, 0, 0), (0, 0, 1), W, H)
    for x in (-4.2, -1.4, 1.4, 4.2):
        rod(pb, (x, 0.0, Z0 + H - 0.05), (x, 0.0, 5.02), 0.018, 'RK_Steel', sides=4, fcol_k=0.7)
    pb.info = dict(road_width=10.0, height=5.5, clear_width=10.26,
                   banner=dict(centre=[0.0, Z0 + H / 2, 0.0], size=[W, H], faces='both (Godot -Z and +Z)',
                               front_face_z=-0.0251, back_face_z=0.0251, material='RK_Sign_Face',
                               uv='0..1 per face, u left to right as read, v bottom to top'),
                   note='origin = road centre; towers centred at x = +-5.38')
    return pb


def service_tent():
    pb = PB('Service_Tent', 1331)
    R = pb.R
    HX, HY, ZE, ZP = 3.0, 2.0, 2.3, 3.25
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (HX - 0.05), sy * (HY - 0.05)
            box(pb, (x - 0.03, y - 0.03, 0.0), (x + 0.03, y + 0.03, ZE), 'RK_Steel', fcol=rc.const(0.8))
            box(pb, (x - 0.12, y - 0.12, 0.0), (x + 0.12, y + 0.12, 0.02), 'RK_Steel', fcol=rc.const(0.6))
            box(pb, (x - 0.09, y - 0.09, 0.02), (x + 0.09, y + 0.09, 0.2), 'RK_Rubber', fcol=rc.const(1.0))
    for sy in (-1, 1):
        box(pb, (-HX, sy * (HY - 0.05) - 0.025, ZE - 0.06), (HX, sy * (HY - 0.05) + 0.025, ZE), 'RK_Steel',
            fcol=rc.const(0.8))
    for sx in (-1, 1):
        box(pb, (sx * (HX - 0.05) - 0.025, -HY, ZE - 0.06), (sx * (HX - 0.05) + 0.025, HY, ZE), 'RK_Steel',
            fcol=rc.const(0.8))
    # canopy: hip roof, closed 3 cm slab
    E = 0.08
    T = 0.03
    top = [(-HX - E, -HY - E, ZE), (HX + E, -HY - E, ZE), (HX + E, HY + E, ZE), (-HX - E, HY + E, ZE),
           (-1.0, 0.0, ZP), (1.0, 0.0, ZP)]
    verts = [Vector(p) for p in top] + [Vector(p) - Vector((0, 0, T)) for p in top]
    tf = [(0, 1, 5, 4), (1, 2, 5), (2, 3, 4, 5), (3, 0, 4)]
    def fcol(c, n):
        k = 0.7 if n.z < -0.2 else lerp(0.8, 1.0, smoothstep(ZE, ZP, c.z)) * R.uniform(0.95, 1.0)
        return (k, k, k)
    faces = tf + [tuple(reversed([i + 6 for i in f])) for f in tf] + \
        [(i, i + 6, (i + 1) % 4 + 6, (i + 1) % 4) for i in range(4)]
    rc.orient(pb, pb.add(verts, faces, 'RK_Tarp_Red', smooth=False, fcol=fcol))
    # valance + back wall
    for sy in (-1, 1):
        box(pb, (-HX - E, sy * (HY + E) - 0.01, ZE - 0.3), (HX + E, sy * (HY + E) + 0.01, ZE - T + 0.005),
            'RK_Tarp_Red', fcol=rc.const(0.9))
    for sx in (-1, 1):
        box(pb, (sx * (HX + E) - 0.01, -HY - E, ZE - 0.3), (sx * (HX + E) + 0.01, HY + E, ZE - T + 0.005),
            'RK_Tarp_Red', fcol=rc.const(0.9))
    box(pb, (-HX + 0.02, -HY + 0.01, 0.05), (HX - 0.02, -HY + 0.03, ZE - 0.04), 'RK_Tarp_Red', fcol=rc.const(0.75))
    # table
    box(pb, (-2.3, -1.75, 0.72), (-0.5, -1.0, 0.76), 'RK_Paint_White', fcol=rc.const(0.95))
    for x in (-2.2, -0.6):
        for y in (-1.67, -1.08):
            box(pb, (x - 0.02, y - 0.02, 0.0), (x + 0.02, y + 0.02, 0.72), 'RK_Steel', fcol=rc.const(0.7))
    box(pb, (-2.0, -1.6, 0.76), (-1.5, -1.3, 0.98), 'RK_Tarp_Blue', fcol=rc.const(0.9))
    box(pb, (-1.2, -1.5, 0.76), (-0.75, -1.25, 0.82), 'RK_Steel', fcol=rc.const(0.6))
    # tool chest
    box(pb, (0.2, -1.88, 0.08), (1.0, -1.3, 1.0), 'RK_Paint_Red', fcol=rc.const(0.95))
    box(pb, (0.17, -1.9, 1.0), (1.03, -1.28, 1.06), 'RK_Paint_Red', fcol=rc.const(0.85))
    for k in range(5):
        z = 0.2 + 0.17 * k
        box(pb, (0.35, -1.3, z), (0.85, -1.27, z + 0.025), 'RK_Steel', fcol=rc.const(0.85))
    for x in (0.28, 0.92):
        for y in (-1.8, -1.38):
            cyl(pb, (x, y, 0.045), X, 0.045, 0.04, 'RK_Rubber', sides=8)
    # tyre stack
    for k in range(4):
        wheel(pb, (2.15 + 0.02 * (k % 2), -1.25, 0.105 + 0.205 * k), Z, 0.33, 0.21, 0.2, sides=16, rim='RK_Steel')
    wheel(pb, (1.6, -0.15, 0.33), Vector((0.2, 1, 0)).normalized(), 0.33, 0.21, 0.2, sides=16)
    pb.info = dict(footprint=[6.0, 4.0], note='open toward Godot -Z (Blender +Y); back wall at +Z')
    return pb


def recovery_truck():
    pb = PB('Recovery_Truck', 1341)
    R = pb.R

    def mud(lo=0.5, z0=0.5, z1=1.6):
        def f(c, n):
            t = smoothstep(z0, z1, c.z)
            k = lerp(lo, 1.0, t) * R.uniform(0.95, 1.0)
            return (k, k * lerp(0.9, 1.0, t), k * lerp(0.78, 1.0, t))
        return f
    WR, WW = 0.55, 0.38
    YF, YR = 1.75, -1.6
    for y in (YF, YR):
        for sx in (-1, 1):
            wheel(pb, (sx * 0.98, y, WR), X, WR, WW, 0.3, sides=18, fcol=mud(0.55, 0.0, 1.1))
        rod(pb, (-0.85, y, WR), (0.85, y, WR), 0.08, 'RK_Steel', sides=8, fcol_k=0.35)
        box(pb, (-0.35, y - 0.2, WR - 0.12), (0.35, y + 0.2, WR + 0.16), 'RK_Steel', fcol=rc.const(0.35))
    for sx in (-1, 1):
        box(pb, (sx * 0.42 - 0.08, -2.95, 0.66), (sx * 0.42 + 0.08, 3.0, 0.92), 'RK_Steel', fcol=rc.const(0.3))
    # cab + bonnet
    W = 1.12
    box(pb, (-W, 0.45, 0.92), (W, 2.05, 2.7), 'RK_Paint_White', fcol=mud(0.6, 0.9, 1.8))
    box(pb, (-W + 0.05, 0.5, 2.7), (W - 0.05, 2.0, 2.76), 'RK_Paint_White', fcol=rc.const(0.9))
    box(pb, (-1.04, 2.05, 0.95), (1.04, 3.0, 1.78), 'RK_Paint_White', fcol=mud(0.6, 0.9, 1.7))
    beam(pb, (0.0, 2.04, 1.76), (0.0, 2.7, 1.84), 2.0, 0.08, 'RK_Paint_White', up=(0, 0, 1), fcol=rc.const(0.92))
    # glass
    box(pb, (-0.98, 2.04, 1.86), (0.98, 2.07, 2.6), 'RK_Glass', fcol=rc.const(1.0))
    for sx in (-1, 1):
        box(pb, (sx * W - 0.01, 0.62, 1.82), (sx * W + 0.01, 1.2, 2.55), 'RK_Glass', fcol=rc.const(1.0))
        box(pb, (sx * W - 0.01, 1.28, 1.82), (sx * W + 0.01, 1.95, 2.55), 'RK_Glass', fcol=rc.const(1.0))
    box(pb, (-0.7, 0.44, 1.9), (0.7, 0.47, 2.5), 'RK_Glass', fcol=rc.const(1.0))
    # stripe, grille, lamps, bumper, winch, bull bar
    for sx in (-1, 1):
        box(pb, (sx * W - 0.012, 0.45, 1.45), (sx * W + 0.012, 2.05, 1.58), 'RK_Paint_Yellow', fcol=rc.const(1.0))
        box(pb, (sx * 1.04 - 0.012, 2.05, 1.45), (sx * 1.04 + 0.012, 3.0, 1.58), 'RK_Paint_Yellow', fcol=rc.const(1.0))
        box(pb, (sx * 1.19 - 0.09, 2.0, 1.95), (sx * 1.19 + 0.09, 2.05, 1.99), 'RK_Rubber', fcol=rc.const(1.0))
        box(pb, (sx * 1.3 - 0.03, 1.94, 1.95), (sx * 1.3 + 0.03, 2.08, 2.35), 'RK_Rubber', fcol=rc.const(1.0))
        box(pb, (sx * 0.95 - 0.13, 3.0, 1.42), (sx * 0.95 + 0.07, 3.03, 1.66), 'RK_Paint_White', fcol=rc.const(1.0))
        box(pb, (sx * 0.95 - 0.1, 3.0, 1.2), (sx * 0.95 + 0.05, 3.03, 1.3), 'RK_Lamp', fcol=rc.const(1.0))
    box(pb, (-0.72, 3.0, 1.1), (0.72, 3.03, 1.7), 'RK_Rubber', fcol=rc.const(1.0))
    for k in range(5):
        box(pb, (-0.7, 3.03, 1.16 + 0.11 * k), (0.7, 3.05, 1.2 + 0.11 * k), 'RK_Steel', fcol=rc.const(0.7))
    box(pb, (-1.15, 3.0, 0.58), (1.15, 3.22, 0.95), 'RK_Steel', fcol=mud(0.45, 0.5, 1.0))
    cyl(pb, (0.0, 3.3, 0.78), X, 0.13, 0.62, 'RK_Steel', sides=10, fcol=rc.const(0.5))
    for sx in (-1, 1):
        box(pb, (sx * 0.38 - 0.04, 3.18, 0.66), (sx * 0.38 + 0.04, 3.42, 0.9), 'RK_Steel', fcol=rc.const(0.5))
    for sx in (-1, 1):
        rod(pb, (sx * 0.62, 3.2, 0.92), (sx * 0.58, 3.12, 1.75), 0.035, 'RK_Steel', sides=6, fcol_k=0.7)
    rod(pb, (-0.6, 3.13, 1.72), (0.6, 3.13, 1.72), 0.035, 'RK_Steel', sides=6, fcol_k=0.7)
    # fenders, steps
    for sx in (-1, 1):
        for y in (YF, YR):
            box(pb, (sx * 0.78, y - 0.68, 1.12), (sx * 1.24, y + 0.68, 1.2), 'RK_Rubber', fcol=rc.const(0.9))
            box(pb, (sx * 1.2, y - 0.68, 0.95), (sx * 1.24, y + 0.68, 1.15), 'RK_Rubber', fcol=rc.const(0.9))
        box(pb, (sx * 0.95, 0.65, 0.6), (sx * 1.18, 1.05, 0.68), 'RK_Steel', fcol=rc.const(0.6))
        rod(pb, (sx * 0.98, 0.85, 0.66), (sx * 0.98, 0.85, 0.95), 0.03, 'RK_Steel', sides=4)
    # beacon
    box(pb, (-0.55, 1.25, 2.76), (0.55, 1.5, 2.8), 'RK_Rubber', fcol=rc.const(1.0))
    box(pb, (-0.5, 1.28, 2.8), (0.5, 1.47, 2.93), 'RK_Lamp', fcol=rc.const(1.0))
    # exhaust stack
    rod(pb, (0.9, 0.36, 1.0), (0.9, 0.36, 2.95), 0.06, 'RK_Steel', sides=8, fcol_k=0.55)
    # bed
    YB0, YB1 = -2.95, 0.4
    box(pb, (-1.15, YB0, 0.92), (1.15, YB1, 1.12), 'RK_Steel', fcol=mud(0.5, 0.6, 1.2))
    for sx in (-1, 1):
        box(pb, (sx * 1.15 - 0.05, YB0, 1.12), (sx * 1.15 + 0.0 if sx > 0 else sx * 1.15 + 0.05, YB1, 1.42),
            'RK_Paint_Yellow', fcol=mud(0.7, 0.8, 1.4))
    box(pb, (-1.15, YB0, 1.12), (1.15, YB0 + 0.05, 1.42), 'RK_Paint_Yellow', fcol=mud(0.7, 0.8, 1.4))
    box(pb, (-1.12, YB1 - 0.06, 1.12), (1.12, YB1, 2.55), 'RK_Steel', fcol=rc.const(0.55))
    for sx in (-1, 1):
        box(pb, (sx * 0.95 - 0.12, YB0 - 0.01, 0.95), (sx * 0.95 + 0.1, YB0 + 0.01, 1.07), 'RK_Paint_Red',
            fcol=rc.const(1.0))
    # crane: turret, column, boom, ram, cable + hook, outriggers
    cyl(pb, (0.0, -0.35, 1.32), Z, 0.42, 0.4, 'RK_Paint_Yellow', sides=14, fcol=rc.const(0.9))
    box(pb, (-0.24, -0.6, 1.5), (0.24, -0.1, 2.45), 'RK_Paint_Yellow', fcol=rc.const(0.95))
    tip = Vector((0.0, -3.0, 3.55))
    beam(pb, (0.0, -0.3, 2.3), tip, 0.3, 0.34, 'RK_Paint_Yellow', up=(0, 0, 1), fcol=rc.const(0.95))
    rod(pb, (0.0, -0.55, 1.6), (0.0, -1.85, 2.75), 0.1, 'RK_Paint_Yellow', sides=8, fcol_k=0.85)
    rod(pb, (0.0, -1.5, 2.45), (0.0, -2.0, 2.89), 0.055, 'RK_Steel', sides=8, fcol_k=0.85)
    cyl(pb, tip + Vector((0, -0.05, -0.05)), X, 0.17, 0.36, 'RK_Steel', sides=10, fcol=rc.const(0.6))
    rod(pb, tip + Vector((0, -0.2, -0.05)), (0.0, -3.2, 2.0), 0.012, 'RK_Rubber', sides=4)
    box(pb, (-0.09, -3.28, 1.78), (0.09, -3.12, 2.02), 'RK_Paint_Yellow', fcol=rc.const(0.9))
    rod(pb, (0.0, -3.2, 1.8), (0.0, -3.2, 1.62), 0.03, 'RK_Steel', sides=6)
    for sx in (-1, 1):
        box(pb, (sx * 0.5, -2.75, 0.75), (sx * 1.5, -2.55, 0.92), 'RK_Paint_Yellow', fcol=rc.const(0.85))
        box(pb, (sx * 1.42 - 0.07, -2.72, 0.06), (sx * 1.42 + 0.07, -2.58, 0.9), 'RK_Steel', fcol=rc.const(0.6))
        box(pb, (sx * 1.42 - 0.16, -2.81, 0.0), (sx * 1.42 + 0.16, -2.49, 0.06), 'RK_Steel', fcol=rc.const(0.5))
    pb.info = dict(note='static prop (not drivable), front toward Godot -Z, wheels touch y = 0',
                   wheels=[[sx * 0.98, WR, -y] for y in (YF, YR) for sx in (-1, 1)], wheel_radius=WR)
    return pb


def tape_post():
    pb = PB('Tape_Post', 1351)
    R = pb.R
    box(pb, (-0.024, -0.024, -0.3), (0.024, 0.024, 0.98), 'RK_Wood_Plank', fcol=rc.ao(R, -0.3, 0.6, 0.6))
    box(pb, (-0.027, -0.027, 0.96), (0.027, 0.027, 1.1), 'RK_Paint_White', fcol=rc.const(0.95))
    pb.sockets['Socket_Tape'] = Vector((0.0, 0.0, 1.05))
    pb.info = dict(height=1.1)
    return pb


def tyre_stack():
    pb = PB('Tyre_Stack', 1361)
    R = pb.R
    for k in range(4):
        dx, dy = R.uniform(-0.04, 0.04), R.uniform(-0.04, 0.04)
        m = 'RK_Paint_White' if k == 3 else 'RK_Rubber'
        wheel(pb, (dx, dy, 0.11 + 0.205 * k), Z, 0.34, 0.22, 0.2, sides=18, tyre=m, rim=None,
              fcol=rc.ao(R, 0.0, 0.8, 0.7, j=(0.9, 1.0)))
    blob(pb, (0.0, 0.0, 0.0), (0.2, 0.2, 0.06), 'RK_Mud', sub=0, amp=0.1, squash=0.0, fcol=rc.const(0.8))
    return pb


def hay_bale_round():
    pb = PB('Hay_Bale_Round', 1371)
    R = pb.R
    zc = 0.74
    off = rc.nk.rv(R)
    xs = [-0.6, -0.597, -0.59, -0.575, -0.545, -0.43, -0.29, -0.145, 0.0, 0.145, 0.29, 0.43, 0.545, 0.575, 0.59,
          0.597, 0.6]
    rs = [0.17, 0.35, 0.53, 0.66, 0.73, 0.745, 0.752, 0.756, 0.758, 0.756, 0.752, 0.745, 0.73, 0.66, 0.53, 0.35, 0.17]
    n_end = 3

    def v(i, j, p):
        if j < 0:
            return (0.86, 0.86, 0.84)
        if i < n_end or i > len(xs) - 1 - n_end:
            k = (0.97 if i % 2 == 0 else 0.86) * R.uniform(0.94, 1.0)
            return (k, k, k)
        a = 2 * PI * j / 20
        st = noise.noise(Vector((math.cos(a) * 2.0, math.sin(a) * 2.0, p.x * 1.2)) + off)
        k = (0.9 + 0.1 * st) * (0.82 + 0.18 * min(1.0, p.z / 1.4))
        return (k, k, k * 0.97)
    tube(pb, [(x, 0.0, zc) for x in xs], rs, 'RK_Canvas', sides=20, smooth=True, vfn=v,
         post=lambda q: Vector((q.x, q.y, max(q.z, 0.0))))
    return pb


def flag_marker():
    pb = PB('Flag_Marker', 1381)
    R = pb.R
    rod(pb, (0.0, 0.0, -0.3), (0.0, 0.0, 2.0), 0.016, 'RK_Paint_White', sides=6, fcol_k=0.95)
    revolve(pb, (0.0, 0.0, 2.0), Z, [(-0.01, 0.0), (-0.01, 0.024), (0.02, 0.024), (0.03, 0.0)], 6, 'RK_Paint_White',
            closed=False, smooth=False)
    n = 8
    top = [(0.012 + 0.4 * k / n, 0.02 * math.sin(k * 0.95)) for k in range(n + 1)]
    poly = top + [(u, w + 0.006) for (u, w) in reversed(top)]
    prism(pb, poly, (0.0, 0.0, 1.55), X, Y, Z, 0.4, 'RK_Paint_Yellow', fcol=rc.const(1.0))
    return pb


def spectator_stand():
    pb = PB('Spectator_Stand', 1391)
    R = pb.R
    tiers = [(0.75, 0.6), (0.0, 1.2), (-0.75, 1.8)]   # (y centre, top z)
    D = 0.75
    rows = []
    for (yc, zt) in tiers:
        for k in range(2):
            y = yc - D / 2 + D / 4 + k * D / 2
            plank_x(pb, -3.0, 3.0, y, D / 2 - 0.02, zt - 0.05, zt, lo=0.7)
        box(pb, (-3.0, yc + D / 2 - 0.04, zt - 0.6 if zt > 0.6 else 0.0), (3.0, yc + D / 2, zt - 0.05),
            'RK_Wood_Weathered', fcol=wc(R, 0.55, 0.75))
        rows.append(dict(y=yc, z=zt))
    for x in (-2.85, 0.0, 2.85):
        for (yc, zt) in tiers:
            box(pb, (x - 0.06, yc - D / 2, zt - 0.2), (x + 0.06, yc + D / 2, zt - 0.05), 'RK_Wood_Weathered',
                fcol=wc(R, 0.5, 0.7))
            post(pb, x, yc + D / 2 - 0.12, 0.0, zt - 0.2, 0.12, lo=0.55)
        post(pb, x, -1.08, 0.0, 2.72, 0.12, lo=0.55)
        beam(pb, (x, 1.05, 0.05), (x, -1.0, 1.55), 0.08, 0.08, 'RK_Wood_Weathered', up=(1, 0, 0), fcol=wc(R, 0.5, 0.7))
    for z in (2.25, 2.68):
        box(pb, (-3.0, -1.2, z - 0.05), (3.0, -1.12, z + 0.05), 'RK_Wood_Plank', fcol=wc(R, 0.7, 0.85))
    for sx in (-1, 1):
        x = sx * 2.98
        beam(pb, (x, 1.05, 1.5), (x, -1.08, 2.68), 0.08, 0.08, 'RK_Wood_Plank', up=(0, 0, 1), fcol=wc(R, 0.7, 0.85))
        post(pb, x, 1.05, 0.55, 1.54, 0.1, lo=0.7)
    pb.info = dict(width=6.0, rows=[dict(centre=[0.0, r['z'], -r['y']], length=5.8) for r in rows],
                   note='three tiers (tops at y = 0.6 / 1.2 / 1.8) facing Godot -Z (Blender +Y); back rail to 2.72')
    return pb


BUILDERS = {
    'Corduroy_Section': corduroy_section, 'Bridge_Timber_Deck': bridge_deck, 'Bridge_Timber_Rail': bridge_rail,
    'Bridge_Timber_Trestle': bridge_trestle, 'Boardwalk_Section': boardwalk, 'Pier_Fishing': pier,
    'Sawmill_Shed': sawmill_shed, 'Sawmill_Wheel': sawmill_wheel, 'Sawmill_Flume': sawmill_flume,
    'Log_Stack': log_stack, 'Hut_Fen': hut_fen, 'Ford_Gauge': ford_gauge, 'Stage_Sign': stage_sign,
    'Service_Arch': service_arch, 'Service_Tent': service_tent, 'Recovery_Truck': recovery_truck,
    'Tape_Post': tape_post, 'Tyre_Stack': tyre_stack, 'Hay_Bale_Round': hay_bale_round,
    'Flag_Marker': flag_marker, 'Spectator_Stand': spectator_stand,
}
