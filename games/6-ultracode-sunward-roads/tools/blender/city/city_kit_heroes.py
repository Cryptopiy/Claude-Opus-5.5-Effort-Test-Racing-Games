"""Velmora city kit, part 2: the hero buildings (exec'd by city_kit.py). Front = Blender +Y, origin at the base
centre, foundation to -2.5 m. Glass is the shared "Window" material (lit per storey at night in the game)."""


# ------------------------------------------------------------------------------------------------------ helpers
def _walls(x0, x1, y0, y1, z=0.0):
    """(frame, a, b) for the four walls of a box; sx runs from a to b along each wall, frame z 0 at `z`."""
    return [(Frame((0, y1, z), (0, 1, 0), (1, 0, 0)), x0, x1), (Frame((0, y0, z), (0, -1, 0), (1, 0, 0)), x0, x1),
            (Frame((x1, 0, z), (1, 0, 0), (0, 1, 0)), y0, y1), (Frame((x0, 0, z), (-1, 0, 0), (0, 1, 0)), y0, y1)]


def _band(pb, r0, r1, mat, hint, fcol=None):
    """Faces between two closed rings of the same vertex count, oriented by `hint` (vector or callable)."""
    n = len(r0)
    vs = list(r0) + list(r1)
    fs = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return pb.add(vs, fs, mat, hint=hint, fcol=fcol)


def _resample(poly, n):
    """n points evenly spaced along a closed 2D outline."""
    P = [Vector((p[0], p[1])) for p in poly]
    L = [(P[(i + 1) % len(P)] - P[i]).length for i in range(len(P))]
    tot = sum(L)
    out, i, acc = [], 0, 0.0
    for k in range(n):
        t = tot * k / n
        while acc + L[i] < t:
            acc += L[i]
            i += 1
        f = (t - acc) / max(L[i], 1e-9)
        q = P[i].lerp(P[(i + 1) % len(P)], f)
        out.append((q.x, q.y))
    return out


def _win(pb, F, x, zb, w, h, frame='BK_Trim_White', sill='BK_Stone_Light', arch=False, pointed=False):
    if pointed:
        inner = arch2(x, zb, w, h, 6, pointed=True)
        fprism(pb, F, inner, -0.08, 0.012, 'Window', fcol=flat(pb.R.uniform(0.82, 1.05)))
        outer = arch2(x, zb - 0.1, w + 0.2, h + 0.2, 6, pointed=True)
        ring_frame(pb, F, outer, inner, -0.04, 0.1, frame, fcol=flat(0.96))
        return
    window(pb, F, x, zb, w, h, frame=frame, cols=1, rows=1, sill=sill, arch=arch)


def _win_rows(pb, F, a, b, z0, floors, fh, bay, w, h, margin=1.5, **kw):
    n = max(1, int((b - a - 2 * margin) / bay))
    step = (b - a - 2 * margin) / n
    for f in range(floors):
        zb = z0 + f * fh + (fh - h) * 0.45
        for i in range(n):
            _win(pb, F, a + margin + step * (i + 0.5), zb, w, h, **kw)


def _cornice(pb, x0, x1, y0, y1, z, h=0.5, out=0.35, mat='BK_Stone_Light', k=0.95):
    box2(pb, (x0 - out, y0 - out, z), (x1 + out, y1 + out, z + h), mat, fcol=flat(k))


def _mass(pb, x0, x1, y0, y1, z0, z1, mat, k=(0.88, 0.97)):
    box2(pb, (x0, y0, z0), (x1, y1, z1), mat, fcol=vary(pb.R, k[0], k[1], z0=0.0 if z0 <= 0.5 else None))


def _gable(pb, x0, x1, y0, y1, z0, rise, mat, end_mat, axis='y', oh=0.4):
    """Gable roof, ridge along `axis`; the triangular ends are `end_mat` walls (flush), slopes overhang by oh."""
    if axis == 'y':
        cx, hw = (x0 + x1) / 2, (x1 - x0) / 2
        tri = [(-hw - oh, -oh * rise / hw), (hw + oh, -oh * rise / hw), (0.0, rise)]
        extrude(pb, tri, lambda u, v, d: Vector((cx + u, d, z0 + v)), y0 - oh * 0.5, y1 + oh * 0.5, mat,
                fcol=flat(0.9))
        tri2 = [(-hw, 0.0), (hw, 0.0), (0.0, rise * (hw - 0.05) / hw)]
        extrude(pb, tri2, lambda u, v, d: Vector((cx + u, d, z0 + v)), y0, y1, end_mat, fcol=flat(0.92))
    else:
        cy, hw = (y0 + y1) / 2, (y1 - y0) / 2
        tri = [(-hw - oh, -oh * rise / hw), (hw + oh, -oh * rise / hw), (0.0, rise)]
        extrude(pb, tri, lambda u, v, d: Vector((d, cy + u, z0 + v)), x0 - oh * 0.5, x1 + oh * 0.5, mat,
                fcol=flat(0.9))
        tri2 = [(-hw, 0.0), (hw, 0.0), (0.0, rise * (hw - 0.05) / hw)]
        extrude(pb, tri2, lambda u, v, d: Vector((d, cy + u, z0 + v)), x0, x1, end_mat, fcol=flat(0.92))


def _mansard(pb, x0, x1, y0, y1, z0, h, inset, mat, top_mat=None):
    r0 = [V(x0, y0, z0), V(x1, y0, z0), V(x1, y1, z0), V(x0, y1, z0)]
    r1 = [V(x0 + inset, y0 + inset, z0 + h), V(x1 - inset, y0 + inset, z0 + h), V(x1 - inset, y1 - inset, z0 + h),
          V(x0 + inset, y1 - inset, z0 + h)]
    loft(pb, [r0, r1], mat, cap0=False, cap_mats=(None, top_mat or mat), fcol=flat(0.9))


def _column(pb, x, y, z0, z1, r, mat='BK_Stone_Light'):
    box2(pb, (x - r * 1.35, y - r * 1.35, z0), (x + r * 1.35, y + r * 1.35, z0 + 0.4), mat, fcol=flat(0.92))
    cyl(pb, (x, y, 0), r, z0 + 0.4, z1 - 0.45, mat, sides=10, r1=r * 0.88, smooth=True, fcol=flat(0.97))
    box2(pb, (x - r * 1.3, y - r * 1.3, z1 - 0.45), (x + r * 1.3, y + r * 1.3, z1), mat, fcol=flat(0.92))


def _pediment(pb, x0, x1, y0, y1, z0, rise, mat='BK_Stone_Light', roof='BK_Roof_Slate'):
    hw = (x1 - x0) / 2
    cx = (x0 + x1) / 2
    extrude(pb, [(-hw, 0.0), (hw, 0.0), (0.0, rise)], lambda u, v, d: Vector((cx + u, d, z0 + v)), y0, y1, mat,
            fcol=flat(0.94))
    _gable(pb, x0, x1, y0, y1 - 0.4, z0 + 0.05, rise, roof, mat, axis='y', oh=0.3)


def _dome(pb, c, r, z0, mat, rings=6, sides=16, drum=0.0, drum_mat='BK_Stone_Light', lantern=True):
    x, y = c
    if drum > 0:
        cyl(pb, (x, y, 0), r * 1.04, z0, z0 + drum, drum_mat, sides=sides, fcol=flat(0.95))
        for k in range(sides):
            a = TAU * (k + 0.5) / sides
            F = FR(x, y, a, r * 1.04)
            _win(pb, F, 0.0, z0 + drum * 0.25, r * 0.22, drum * 0.5, frame='BK_Stone_Light', sill=None, arch=True)
        z0 += drum
    rs = []
    for i in range(rings + 1):
        a = (PI / 2) * i / rings
        rr = max(r * math.cos(a), 0.02)
        rs.append(ring_pts((x, y), rr, z0 + r * math.sin(a) * 0.95, sides))
    loft(pb, rs, mat, cap0=False, smooth=True, fcol=flat(0.95))
    if lantern:
        cyl(pb, (x, y, 0), r * 0.12, z0 + r * 0.9, z0 + r * 1.15, 'BK_Stone_Light', sides=8)
        cyl(pb, (x, y, 0), r * 0.14, z0 + r * 1.15, z0 + r * 1.32, mat, sides=8, r1=0.02)


def _curtain(pb, x0, x1, y0, y1, z0, z1, fh=3.6, fin=3.0, frame='CK_Alu_Dark', band='CK_Alu_Dark', fin_out=0.35):
    """Glass curtain-wall block: glass box, vertical fins every `fin` m, a spandrel band per floor."""
    box2(pb, (x0, y0, z0), (x1, y1, z1), 'Window', fcol=flat(pb.R.uniform(0.9, 1.0)))
    for F, a, b in _walls(x0, x1, y0, y1):
        n = max(1, int(round((b - a) / fin)))
        for i in range(n + 1):
            s = a + (b - a) * i / n
            fbox(pb, F, s - 0.09, s + 0.09, z0, z1, 0.0, fin_out if 0 < i < n else 0.15, frame)
        nf = int((z1 - z0) / fh)
        for j in range(1, nf + 1):
            z = z0 + j * fh
            if z > z1 - 0.3:
                break
            fbox(pb, F, a, b, z - 0.45, z + 0.1, 0.0, 0.08, band)


def _roof_kit(pb, x0, x1, y0, y1, z, parapet=1.0, mat='BK_Concrete', units=2):
    box2(pb, (x0, y0, z - 0.2), (x1, y1, z + 0.05), 'BK_Concrete_Dark', fcol=flat(0.8))
    for F, a, b in _walls(x0, x1, y0, y1):
        fbox(pb, F, a, b, z - 0.2, z + parapet, -0.3, 0.05, mat, fcol=flat(0.9))
    R = pb.R
    for k in range(units):
        cx = R.uniform(x0 + 3, x1 - 3)
        cy = R.uniform(y0 + 3, y1 - 3)
        box2(pb, (cx - 1.4, cy - 0.8, z), (cx + 1.4, cy + 0.8, z + 1.3), 'BK_Metal_Galv', fcol=flat(0.85))
        cyl(pb, (cx, cy, 0), 0.5, z + 1.3, z + 1.45, 'BK_Metal_Galv', sides=10, fcol=flat(0.75))


def _shopfront(pb, F, a, b, h=4.2, frame='CK_Alu_Dark', bay=4.0, sign=None):
    n = max(1, int((b - a) / bay))
    for i in range(n):
        s0 = a + (b - a) * i / n
        s1 = a + (b - a) * (i + 1) / n
        fbox(pb, F, s0 + 0.2, s1 - 0.2, 0.25, h - 0.5, -0.1, 0.02, 'Window', fcol=flat(0.9))
        fbox(pb, F, s0, s0 + 0.2, 0.0, h, 0.0, 0.12, frame)
    fbox(pb, F, b - 0.2, b, 0.0, h, 0.0, 0.12, frame)
    fbox(pb, F, a, b, h - 0.5, h, 0.0, 0.15, frame)
    if sign:
        fbox(pb, F, a + (b - a) * 0.3, a + (b - a) * 0.7, h + 0.1, h + 1.0, 0.0, 0.2, sign)


def _beacon(pb, x, y, z, s=0.35):
    box2(pb, (x - s / 2, y - s / 2, z), (x + s / 2, y + s / 2, z + s), 'CK_Beacon')


def _clock(pb, F, x, z, r, face='CK_Clock_Face', ring='BK_Brass', hands='BK_Black', t=0.0):
    fprism(pb, F, circle2(r, 20, 0.0, x, z), t, t + 0.06, face)
    ring_frame(pb, F, circle2(r + 0.18, 20, 0.0, x, z), circle2(r, 20, 0.0, x, z), t, t + 0.12, ring)
    for k in range(12):
        a = TAU * k / 12
        fbox(pb, F, x + (r - 0.25) * math.cos(a) - 0.05, x + (r - 0.25) * math.cos(a) + 0.05,
             z + (r - 0.25) * math.sin(a) - 0.05, z + (r - 0.25) * math.sin(a) + 0.05, t + 0.06, t + 0.09, hands)
    fbox(pb, F, x - 0.06, x + 0.06, z, z + r * 0.75, t + 0.06, t + 0.1, hands)
    fbox(pb, F, x, x + r * 0.55, z - 0.06, z + 0.06, t + 0.06, t + 0.11, hands)


# ------------------------------------------------------------------------------------------------------ towers
@register('Hero_Crown_Tower')
def crown_tower():
    """Crown Tower, 118 m to the spire: stone podium 44 x 44 x 12, glass shaft with stone corner piers and two
    setbacks, a crown of fins lit at night, spire with aircraft beacons."""
    pb = PB('Hero_Crown_Tower', 801)
    foundation(pb, -22, 22, -22, 22, top=0.3)
    # podium
    _mass(pb, -22, 22, -22, 22, 0.3, 12.0, 'BK_Stone_Sand')
    for F, a, b in _walls(-22, 22, -22, 22):
        _shopfront(pb, F, a + 2, b - 2, h=5.0, bay=5.0)
        _win_rows(pb, F, a, b, 5.6, 2, 3.2, 3.0, 2.0, 2.0, frame='CK_Alu_Dark', sill=None)
    _cornice(pb, -22, 22, -22, 22, 12.0, 0.6)
    # entrance canopy
    box2(pb, (-7, 22, 4.8), (7, 26, 5.3), 'CK_Alu_Dark')
    for x in (-6.5, 6.5):
        box2(pb, (x - 0.15, 25.6, 0.3), (x + 0.15, 25.9, 4.8), 'CK_Alu_Dark')
    # shaft with setbacks
    z = 12.6
    for (h, top) in ((15.0, 60.0), (13.0, 84.0), (11.0, 96.0)):
        _curtain(pb, -h, h, -h, h, z, top, fin=3.0)
        for sx in (-1, 1):
            for sy in (-1, 1):
                box2(pb, (sx * h - 1.2, sy * h - 1.2, z), (sx * h + 1.2, sy * h + 1.2, top + 0.8), 'BK_Stone_Light',
                     fcol=vary(pb.R, 0.9, 0.97))
        box2(pb, (-h - 0.5, -h - 0.5, top), (h + 0.5, h + 0.5, top + 0.8), 'BK_Stone_Light', fcol=flat(0.95))
        z = top + 0.8
    # crown: tapering fins around a lit core
    box2(pb, (-8, -8, z), (8, 8, z + 8), 'BK_LED_Gold')
    for F, a, b in _walls(-10, 10, -10, 10, z):
        for i in range(7):
            s = a + (b - a) * (i + 0.5) / 7
            hh = 9.0 + 3.0 * math.sin(PI * (i + 0.5) / 7)
            fbox(pb, F, s - 0.4, s + 0.4, -0.2, hh, -2.2, 0.0, 'CK_Alu_Bronze')
    cyl(pb, (0, 0, 0), 2.4, z + 8, z + 11, 'CK_Alu_Bronze', sides=8, r1=1.2)
    cyl(pb, (0, 0, 0), 0.6, z + 11, z + 21, 'CK_Alu_Bronze', sides=8, r1=0.08)
    _beacon(pb, 0, 0, z + 21)
    for sx in (-1, 1):
        for sy in (-1, 1):
            _beacon(pb, sx * 9.5, sy * 9.5, z, 0.3)
    return pb


@register('Hero_Tower_Prism')
def tower_prism():
    """Aster Tower: 82 m octagonal glass tower with a slanted top, on a 6 m glass podium."""
    pb = PB('Hero_Tower_Prism', 802)
    foundation(pb, -16, 16, -16, 16, top=0.3)
    _mass(pb, -16, 16, -16, 16, 0.3, 6.5, 'BK_Concrete_Light')
    for F, a, b in _walls(-16, 16, -16, 16):
        _shopfront(pb, F, a + 1, b - 1, h=5.5, bay=4.5)
    _cornice(pb, -16, 16, -16, 16, 6.5, 0.5, 0.2, 'CK_Alu_Dark')
    oc = circle2(13.0, 8, PI / 8)
    z0, z1 = 7.0, 76.0
    rings = [[V(x, y, z0) for x, y in oc], [V(x, y, z1) for x, y in oc]]
    top = [V(x, y, z1 + 6.0 * (0.5 + 0.5 * (y / 13.0))) for x, y in oc]
    rings.append(top)
    loft(pb, rings, 'Window', cap0=False, fcol=flat(0.95))
    for (x, y) in oc:
        tz = z1 + 6.0 * (0.5 + 0.5 * (y / 13.0))
        box2(pb, (x - 0.35, y - 0.35, z0), (x + 0.35, y + 0.35, tz + 0.6), 'CK_Alu_Dark')
    nf = int((z1 - z0) / 3.6)
    for j in range(1, nf + 1):
        z = z0 + j * 3.6
        o = circle2(13.12, 8, PI / 8)
        loft(pb, [[V(x, y, z - 0.4) for x, y in o], [V(x, y, z) for x, y in o]], 'CK_Alu_Dark', cap0=False,
             cap1=False)
    mast_z = z1 + 6.0 * (0.5 + 0.5 * 6.0 / 13.0) - 0.3
    cyl(pb, (0, 6, 0), 0.4, mast_z, mast_z + 10, 'CK_Alu_Dark', sides=6, r1=0.1)
    _beacon(pb, 0, 6, mast_z + 10)
    return pb


@register('Hero_Tower_Twin')
def tower_twin():
    """The Regent Twins: 66 m and 56 m slab towers on a shared podium, joined by a sky bridge at 40 m."""
    pb = PB('Hero_Tower_Twin', 803)
    foundation(pb, -26, 26, -14, 14, top=0.3)
    _mass(pb, -26, 26, -14, 14, 0.3, 9.0, 'BK_Stone_Grey')
    for F, a, b in _walls(-26, 26, -14, 14):
        _shopfront(pb, F, a + 1.5, b - 1.5, h=4.8, bay=4.4)
        _win_rows(pb, F, a, b, 5.2, 1, 3.6, 3.2, 2.2, 2.2, frame='CK_Alu_Dark', sill=None)
    _cornice(pb, -26, 26, -14, 14, 9.0, 0.5, 0.25, 'BK_Stone_Light')
    for (cx, top) in ((-13.5, 66.0), (13.5, 56.0)):
        _curtain(pb, cx - 10, cx + 10, -10, 10, 9.5, top, fin=2.5, frame='BK_Concrete_Light', band='BK_Concrete_Light',
                 fin_out=0.25)
        box2(pb, (cx - 10.4, -10.4, top), (cx + 10.4, 10.4, top + 1.2), 'BK_Concrete_Light', fcol=flat(0.92))
        box2(pb, (cx - 4, -4, top + 1.2), (cx + 4, 4, top + 4.0), 'BK_Concrete_Light', fcol=flat(0.85))
        _beacon(pb, cx, 0, top + 4.0)
    # sky bridge
    box2(pb, (-3.6, -3, 39.0), (3.6, 3, 43.0), 'Window')
    for z in (39.0, 42.6):
        box2(pb, (-3.6, -3.2, z), (3.6, 3.2, z + 0.4), 'CK_Alu_Dark')
    return pb


# ------------------------------------------------------------------------------------------------------ civic
@register('Hero_Town_Hall')
def town_hall():
    """Velmora Town Hall: 46 x 26 m three-storey sandstone hall, slate mansard, portico, clock tower to 52 m."""
    pb = PB('Hero_Town_Hall', 811)
    x0, x1, y0, y1 = -23, 23, -13, 13
    foundation(pb, x0, x1, y0, y1, top=0.8)
    _mass(pb, x0, x1, y0, y1, 0.8, 16.0, 'BK_Stone_Sand')
    for z in (0.8, 5.6):
        box2(pb, (x0 - 0.15, y0 - 0.15, z), (x1 + 0.15, y1 + 0.15, z + 0.35), 'BK_Stone_Light', fcol=flat(0.95))
    for F, a, b in _walls(x0, x1, y0, y1):
        _win_rows(pb, F, a, b, 1.2, 1, 4.6, 3.6, 1.6, 2.6, frame='BK_Trim_White', arch=True)
        _win_rows(pb, F, a, b, 6.0, 2, 5.0, 3.6, 1.6, 3.0, frame='BK_Trim_White')
    _cornice(pb, x0, x1, y0, y1, 16.0, 0.7, 0.45)
    _mansard(pb, x0, x1, y0, y1, 16.7, 4.5, 2.4, 'BK_Roof_Slate_Dark', 'BK_Roof_Slate_Dark')
    # dormers
    for F, a, b in _walls(x0 + 1.2, x1 - 1.2, y0 + 1.2, y1 - 1.2)[:2]:
        for i in range(6):
            s = a + 3 + (b - a - 6) * (i + 0.5) / 6
            fbox(pb, F, s - 0.8, s + 0.8, 16.8, 19.4, -0.9, 0.3, 'BK_Stone_Light', fcol=flat(0.95))
            _win(pb, F, s, 17.2, 0.9, 1.6, arch=True, sill=None, frame='BK_Trim_White')
    # portico with six columns and a pediment
    for i in range(6):
        _column(pb, -8.5 + 3.4 * i, y1 + 3.0, 0.8, 11.0, 0.55)
    box2(pb, (-10.5, y1, 0.0), (10.5, y1 + 5.5, 0.8), 'BK_Stone_Light', fcol=flat(0.9))
    for k in range(3):
        box2(pb, (-10.5, y1 + 5.5 + 0.45 * k, 0.0), (10.5, y1 + 5.95 + 0.45 * k, 0.6 - 0.2 * k), 'BK_Stone_Light')
    box2(pb, (-10.2, y1, 11.0), (10.2, y1 + 4.0, 12.2), 'BK_Stone_Light', fcol=flat(0.95))
    _pediment(pb, -10.2, 10.2, y1, y1 + 4.0, 12.2, 3.6)
    Fd = FY(y1)
    fbox(pb, Fd, -1.6, 1.6, 0.8, 5.0, 0.0, 0.08, 'BK_Wood_Dark')
    # clock tower behind the portico
    tx, ty, th = 0.0, 4.0, 4.5
    _mass(pb, tx - th, tx + th, ty - th, ty + th, 16.0, 38.0, 'BK_Stone_Sand')
    for F, a, b in _walls(tx - th, tx + th, ty - th, ty + th):
        _win(pb, F, (a + b) / 2, 24.0, 1.4, 4.0, arch=True, frame='BK_Stone_Light')
        _clock(pb, F, (a + b) / 2, 34.0, 2.2)
    _cornice(pb, tx - th, tx + th, ty - th, ty + th, 38.0, 0.6, 0.35)
    # belfry with open arches (piers) and copper cupola
    for sx in (-1, 1):
        for sy in (-1, 1):
            box2(pb, (tx + sx * 3.6 - 0.7, ty + sy * 3.6 - 0.7, 38.6), (tx + sx * 3.6 + 0.7, ty + sy * 3.6 + 0.7, 43.0),
                 'BK_Stone_Light', fcol=flat(0.95))
    box2(pb, (tx - 3.0, ty - 3.0, 38.6), (tx + 3.0, ty + 3.0, 43.0), 'BK_Shadow')
    box2(pb, (tx - 4.5, ty - 4.5, 43.0), (tx + 4.5, ty + 4.5, 43.8), 'BK_Stone_Light')
    oc = circle2(4.0, 8, PI / 8, tx, ty)
    loft(pb, [[V(x, y, 43.8) for x, y in oc], [V(tx + (x - tx) * 0.65, ty + (y - ty) * 0.65, 47.5) for x, y in oc],
              [V(tx + (x - tx) * 0.05, ty + (y - ty) * 0.05, 51.0) for x, y in oc]], 'BK_Roof_Copper', cap0=False,
         fcol=flat(0.95))
    cyl(pb, (tx, ty, 0), 0.06, 51.0, 54.0, 'BK_Brass', sides=6)
    sphere(pb, (tx, ty, 52.0), 0.3, 'BK_Brass', seg=8, rings=4)
    return pb


@register('Hero_Cathedral')
def cathedral():
    """St Aldric Cathedral: nave 14 x 54 m (ridge 33 m) with aisles, transept, apse, buttresses, lancet windows,
    rose window and a west tower with an octagonal stone spire to 80 m. Front (tower) faces +Y."""
    pb = PB('Hero_Cathedral', 812)
    S = 'BK_Stone_Cathedral'
    yb, yf = -30.0, 24.0
    foundation(pb, -13, 13, yb - 8, yf + 8, top=0.4)
    # nave and aisles
    _mass(pb, -7, 7, yb, yf, 0.4, 22.0, S, (0.85, 0.96))
    _gable(pb, -7, 7, yb, yf, 22.0, 11.0, 'BK_Roof_Slate_Dark', S, axis='y', oh=0.5)
    for s in (-1, 1):
        xa, xb = (7, 13) if s > 0 else (-13, -7)
        _mass(pb, xa, xb, yb + 2, yf - 2, 0.4, 11.0, S, (0.85, 0.95))
        # lean-to roof
        xo, xi = (13.4, 7.0) if s > 0 else (-13.4, -7.0)
        hexa(pb, [V(xi, yb + 1.6, 14.5), V(xo, yb + 1.6, 10.8), V(xo, yf - 1.6, 10.8), V(xi, yf - 1.6, 14.5),
                  V(xi, yb + 1.6, 14.8), V(xo, yb + 1.6, 11.1), V(xo, yf - 1.6, 11.1), V(xi, yf - 1.6, 14.8)],
             'BK_Roof_Slate_Dark', fcol=flat(0.9))
        Fa = FX(xb if s > 0 else xa, s)
        Fn = FX(7 * s, s)
        for i in range(9):
            y = yb + 5 + i * (yf - yb - 10) / 8
            if abs(y - (-10.0)) < 6:
                continue
            _win(pb, Fa, y, 2.5, 1.6, 6.0, pointed=True, frame=S)
            _win(pb, Fn, y, 15.5, 1.8, 5.2, pointed=True, frame=S)
            # buttress with a flying arch strut
            bx = xb if s > 0 else xa
            box2(pb, (bx - 0.8 if s < 0 else bx, y + 2.0, 0.4), (bx + 0.8 if s > 0 else bx, y + 3.2, 10.0), S,
                 fcol=flat(0.9))
            beam(pb, (s * 13.0, y + 2.6, 10.0), (s * 7.0, y + 2.6, 19.0), 0.7, 0.9, S, fcol=flat(0.88))
            cyl(pb, (bx + s * 0.4, y + 2.6, 0), 0.4, 10.0, 12.8, S, sides=4, r1=0.02, fcol=flat(0.9))
    # transept
    _mass(pb, -19, 19, -16, -4, 0.4, 20.0, S, (0.85, 0.95))
    _gable(pb, -19, 19, -16, -4, 20.0, 9.0, 'BK_Roof_Slate_Dark', S, axis='x', oh=0.5)
    for s in (-1, 1):
        F = FX(19 * s, s)
        _win(pb, F, -10.0, 4.0, 3.0, 11.0, pointed=True, frame=S)
        _win(pb, F, -13.6, 3.0, 1.2, 6.0, pointed=True, frame=S)
        _win(pb, F, -6.4, 3.0, 1.2, 6.0, pointed=True, frame=S)
    # apse
    n = 10
    ring = [(7.0 * math.cos(PI + PI * k / n), yb + 7.0 * math.sin(PI + PI * k / n)) for k in range(n + 1)]
    loft(pb, [[V(x, y, 0.4) for x, y in ring], [V(x, y, 19.0) for x, y in ring]], S, cap0=False, cap1=False,
         fcol=flat(0.9))
    loft(pb, [[V(x, y, 19.0) for x, y in ring], [V(x * 0.05, yb + (y - yb) * 0.05, 26.0) for x, y in ring]],
         'BK_Roof_Slate_Dark', cap0=False, cap1=False, fcol=flat(0.9))
    for k in range(1, n):
        a = PI + PI * (k - 0.5) / n
        _win(pb, FR(0.0, yb, a, 7.0), 0.0, 4.0, 1.4, 8.5, pointed=True, frame=S)
    # west front and tower (front = +Y)
    tw = 6.5
    _mass(pb, -tw, tw, yf - 1, yf + 11, 0.4, 42.0, S, (0.86, 0.96))
    Ft = FY(yf + 11)
    fprism(pb, Ft, arch2(0.0, 0.4, 4.2, 8.5, 8, pointed=True), 0.0, 0.1, 'BK_Wood_Dark')
    ring_frame(pb, Ft, arch2(0.0, 0.0, 5.8, 9.6, 8, pointed=True), arch2(0.0, 0.4, 4.2, 8.5, 8, pointed=True),
               0.0, 0.8, S)
    ring_frame(pb, Ft, circle2(3.6, 20, 0.0, 0.0, 16.5), circle2(3.0, 20, 0.0, 0.0, 16.5), 0.0, 0.35, S)
    fprism(pb, Ft, circle2(3.0, 20, 0.0, 0.0, 16.5), -0.1, 0.02, 'Window')
    for k in range(8):
        a = TAU * k / 8
        fbox(pb, Ft, 1.45 * math.cos(a) - 0.06, 1.45 * math.cos(a) + 0.06, 16.5 + 1.45 * math.sin(a) - 0.06,
             16.5 + 1.45 * math.sin(a) + 0.06, 0.0, 0.1, S)
    for Fw, a, b in _walls(-tw, tw, yf - 1, yf + 11):
        _win(pb, Fw, (a + b) / 2, 30.0, 2.0, 7.5, pointed=True, frame=S)
        _clock(pb, Fw, (a + b) / 2, 25.0, 1.6)
    for sx in (-1, 1):
        for sy in (yf - 1, yf + 11):
            box2(pb, (sx * tw - 1.0, sy - 1.0, 0.4), (sx * tw + 1.0, sy + 1.0, 44.5), S, fcol=flat(0.92))
            cyl(pb, (sx * tw, sy, 0), 0.8, 44.5, 48.5, S, sides=4, r1=0.05, phase=PI / 4)
    _cornice(pb, -tw, tw, yf - 1, yf + 11, 42.0, 0.8, 0.4, S)
    oc = circle2(5.6, 8, PI / 8, 0.0, yf + 5)
    loft(pb, [[V(x, y, 42.8) for x, y in oc], [V(0.0 + (x - 0.0) * 0.03, yf + 5 + (y - yf - 5) * 0.03, 78.0) for x, y in oc]],
         S, cap0=False, fcol=flat(0.93))
    cyl(pb, (0, yf + 5, 0), 0.08, 78.0, 81.0, 'BK_Brass', sides=6)
    box2(pb, (-0.7, yf + 4.95, 79.6), (0.7, yf + 5.05, 79.8), 'BK_Brass')
    _beacon(pb, 0.0, yf + 5, 81.0, 0.25)
    return pb


@register('Hero_Station')
def station():
    """Velmora Central Station: 72 x 34 m, sandstone front block with a great arched window and clock, glazed
    barrel-vault hall behind, two corner pavilions."""
    pb = PB('Hero_Station', 813)
    foundation(pb, -36, 36, -17, 17, top=0.3)
    # vaulted hall
    n = 10
    arc = [(13.0 * math.cos(PI * k / n), 12.0 + 9.0 * math.sin(PI * k / n)) for k in range(n + 1)]
    for k in range(n):
        (u0, v0), (u1, v1) = arc[k], arc[k + 1]
        hexa(pb, [V(-30, u0, v0), V(30, u0, v0), V(30, u1, v1), V(-30, u1, v1),
                  V(-30, u0 * 0.98, v0 - 0.15), V(30, u0 * 0.98, v0 - 0.15), V(30, u1 * 0.98, v1 - 0.15),
                  V(-30, u1 * 0.98, v1 - 0.15)], 'Window' if 1 < k < n - 2 else 'BK_Roof_Metal', fcol=flat(0.95))
    for i in range(11):
        x = -30 + 6 * i
        for k in range(n):
            (u0, v0), (u1, v1) = arc[k], arc[k + 1]
            beam(pb, (x, u0, v0 + 0.1), (x, u1, v1 + 0.1), 0.25, 0.3, 'CK_Alu_Dark')
    _mass(pb, -30, 30, -13.2, 13.2, 0.3, 12.0, 'BK_Brick_Yellow')
    for F, a, b in _walls(-30, 30, -13.2, 13.2)[1:]:
        _win_rows(pb, F, a, b, 1.0, 2, 5.0, 4.0, 2.0, 3.4, arch=True, frame='BK_Stone_Light')
    # front block
    _mass(pb, -24, 24, 13, 17, 0.3, 18.0, 'BK_Stone_Sand')
    F = FY(17)
    ring_frame(pb, F, arch2(0, 2.0, 15.0, 15.0, 10), arch2(0, 2.6, 13.6, 14.0, 10), 0.0, 0.6, 'BK_Stone_Light')
    fprism(pb, F, arch2(0, 2.6, 13.6, 14.0, 10), -0.1, 0.02, 'Window')
    for k in range(1, 6):
        x = -6.8 + 13.6 * k / 6
        fbox(pb, F, x - 0.1, x + 0.1, 2.6, 15.0, 0.0, 0.12, 'CK_Alu_Dark')
    for z in (6.0, 10.0):
        fbox(pb, F, -6.8, 6.8, z - 0.1, z + 0.1, 0.0, 0.12, 'CK_Alu_Dark')
    for x in (-14, -10, 10, 14):
        fbox(pb, F, x - 1.2, x + 1.2, 0.3, 4.2, -0.1, 0.02, 'Window')
        _win(pb, F, x, 7.0, 1.6, 3.2, arch=True, frame='BK_Stone_Light')
        _win(pb, F, x, 12.0, 1.6, 3.2, frame='BK_Stone_Light')
    _clock(pb, F, 0.0, 19.6, 2.0)
    box2(pb, (-4.0, 16.0, 18.0), (4.0, 17.0, 22.2), 'BK_Stone_Sand')
    _pediment(pb, -4.6, 4.6, 16.0, 17.3, 22.2, 2.2)
    _cornice(pb, -24, 24, 13, 17, 18.0, 0.6, 0.3)
    # pavilions
    for sx in (-1, 1):
        cx = sx * 30.0
        _mass(pb, cx - 6, cx + 6, 9, 17.5, 0.3, 22.0, 'BK_Stone_Sand')
        for Fw, a, b in _walls(cx - 6, cx + 6, 9, 17.5):
            _win_rows(pb, Fw, a, b, 1.0, 4, 5.0, 3.0, 1.4, 3.0, margin=1.2, frame='BK_Stone_Light')
        _cornice(pb, cx - 6, cx + 6, 9, 17.5, 22.0, 0.6, 0.3)
        _mansard(pb, cx - 6.3, cx + 6.3, 8.7, 17.8, 22.6, 4.0, 2.5, 'BK_Roof_Slate_Dark')
    # canopy over the entrance
    box2(pb, (-9, 17, 4.6), (9, 21.5, 5.1), 'CK_Alu_Dark')
    box2(pb, (-8.8, 17.2, 4.55), (8.8, 21.3, 4.6), 'BK_LightPanel')
    return pb


@register('Hero_Theatre')
def theatre():
    """Lantern Theatre: 32 x 40 m, six-column portico with pediment, lit marquee, drum fly tower with a lantern."""
    pb = PB('Hero_Theatre', 814)
    foundation(pb, -16, 16, -20, 20, top=0.6)
    _mass(pb, -16, 16, -20, 16, 0.6, 17.0, 'BK_Plaster_Cream')
    for F, a, b in _walls(-16, 16, -20, 16)[1:]:
        _win_rows(pb, F, a, b, 2.0, 3, 4.6, 4.0, 1.4, 2.8, arch=True, frame='BK_Trim_White')
    _cornice(pb, -16, 16, -20, 16, 17.0, 0.7, 0.4)
    for i in range(6):
        _column(pb, -10 + 4 * i, 18.5, 0.6, 13.0, 0.6, 'BK_Stone_Light')
    box2(pb, (-12.5, 16, 13.0), (12.5, 20.0, 14.4), 'BK_Stone_Light', fcol=flat(0.95))
    _pediment(pb, -12.5, 12.5, 16, 20.0, 14.4, 4.0)
    for k in range(3):
        box2(pb, (-12, 16 + 4.0 + 0.5 * k, 0.0), (12, 16 + 4.5 + 0.5 * k, 0.6 - 0.2 * k), 'BK_Stone_Light')
    F = FY(16)
    for x in (-6, 0, 6):
        fbox(pb, F, x - 1.4, x + 1.4, 0.6, 4.6, -0.05, 0.03, 'Window')
        _win(pb, F, x, 7.0, 2.0, 4.0, arch=True, frame='BK_Trim_White')
    # marquee
    box2(pb, (-8, 16, 5.2), (8, 18.0, 5.9), 'BK_Black')
    box2(pb, (-7.8, 18.0, 5.25), (7.8, 18.05, 5.85), 'CK_Neon_Amber')
    box2(pb, (-7.8, 16.1, 5.15), (7.8, 17.9, 5.2), 'BK_LightPanel')
    # fly tower drum
    cyl(pb, (0, -6, 0), 11.0, 17.0, 27.0, 'BK_Plaster_Cream', sides=20, fcol=flat(0.92))
    cyl(pb, (0, -6, 0), 11.5, 27.0, 27.8, 'BK_Stone_Light', sides=20)
    _dome(pb, (0, -6), 10.5, 27.8, 'BK_Roof_Copper', rings=4, sides=20, lantern=False)
    cyl(pb, (0, -6, 0), 2.0, 37.4, 40.5, 'BK_LampWarm', sides=10)
    cyl(pb, (0, -6, 0), 2.4, 40.5, 42.5, 'BK_Roof_Copper', sides=10, r1=0.1)
    return pb


@register('Hero_Museum')
def museum():
    """Museum of the Vale: 52 x 32 m classical block, eight-column portico, broad steps and a copper dome."""
    pb = PB('Hero_Museum', 815)
    foundation(pb, -26, 26, -16, 22, top=1.6)
    _mass(pb, -26, 26, -16, 16, 1.6, 15.0, 'BK_Stone_Light', (0.9, 0.98))
    for F, a, b in _walls(-26, 26, -16, 16):
        _win_rows(pb, F, a, b, 2.4, 2, 6.0, 5.0, 1.8, 3.6, frame='BK_Stone_Light', sill='BK_Stone_Light')
    _cornice(pb, -26, 26, -16, 16, 15.0, 1.0, 0.5)
    box2(pb, (-25.6, -15.6, 16.0), (25.6, 15.6, 17.4), 'BK_Stone_Light', fcol=flat(0.92))
    for i in range(8):
        _column(pb, -12.25 + 3.5 * i, 19.2, 1.6, 13.6, 0.65)
    box2(pb, (-14.5, 16, 13.6), (14.5, 21.0, 15.2), 'BK_Stone_Light', fcol=flat(0.95))
    _pediment(pb, -14.5, 14.5, 16, 21.0, 15.2, 4.2)
    for k in range(5):
        box2(pb, (-15, 16 + 5.0 + 0.45 * k, -0.3), (15, 16 + 5.45 + 0.45 * k, 1.6 - 0.32 * k), 'BK_Stone_Light',
             fcol=flat(0.9))
    F = FY(16)
    fbox(pb, F, -2.0, 2.0, 1.6, 7.5, 0.0, 0.1, 'BK_Wood_Dark')
    _dome(pb, (0, -2), 9.0, 17.4, 'BK_Roof_Copper', drum=6.0)
    return pb


@register('Hero_School')
def school():
    """Larkfield School: 54 x 22 m red-brick block of three storeys with a central gabled bay and a bell cupola."""
    pb = PB('Hero_School', 816)
    foundation(pb, -27, 27, -11, 11, top=0.6)
    _mass(pb, -27, 27, -11, 11, 0.6, 12.6, 'BK_Brick', (0.86, 0.98))
    for z in (4.6, 8.6):
        box2(pb, (-27.1, -11.1, z), (27.1, 11.1, z + 0.25), 'BK_Stone_Light', fcol=flat(0.95))
    for F, a, b in _walls(-27, 27, -11, 11):
        _win_rows(pb, F, a, b, 0.6, 3, 4.0, 3.4, 2.2, 2.4, frame='BK_Trim_White')
    _gable(pb, -27, 27, -11, 11, 12.6, 4.5, 'BK_Roof_Slate', 'BK_Brick', axis='x', oh=0.5)
    # central bay
    _mass(pb, -6, 6, 11, 14, 0.6, 15.0, 'BK_Brick', (0.86, 0.98))
    _gable(pb, -6, 6, 9, 14, 15.0, 4.5, 'BK_Roof_Slate', 'BK_Brick', axis='y', oh=0.4)
    F = FY(14)
    fbox(pb, F, -1.8, 1.8, 0.6, 4.2, 0.0, 0.1, 'BK_Paint_Green')
    _win(pb, F, 0.0, 6.0, 2.6, 5.6, arch=True)
    _clock(pb, F, 0.0, 16.6, 1.0)
    box2(pb, (-3, 14, 4.4), (3, 16, 4.7), 'BK_Metal_Dark')
    # cupola
    box2(pb, (-1.5, -1.5, 16.0), (1.5, 1.5, 19.0), 'BK_Trim_White')
    cyl(pb, (0, 0, 0), 2.2, 19.0, 21.5, 'BK_Roof_Copper', sides=8, r1=0.1, phase=PI / 8)
    return pb


@register('Hero_Hospital')
def hospital():
    """Larkfield General Hospital: 7-storey slab 64 x 18 m on a 2-storey base, lit sign, rooftop helipad."""
    pb = PB('Hero_Hospital', 817)
    foundation(pb, -32, 32, -17, 17, top=0.3)
    _mass(pb, -32, 32, -17, 17, 0.3, 8.0, 'BK_Concrete_Light')
    for F, a, b in _walls(-32, 32, -17, 17):
        _win_rows(pb, F, a, b, 0.3, 2, 3.8, 3.2, 2.4, 2.2, frame='CK_Alu_Dark', sill=None)
    _roof_kit(pb, -32, 32, -17, 17, 8.0, parapet=0.8, units=3)
    _mass(pb, -28, 28, -9, 9, 8.0, 32.0, 'BK_Render_White')
    for F, a, b in _walls(-28, 28, -9, 9):
        n = int((b - a) / 3.5)
        for f in range(6):
            z = 8.6 + f * 3.8
            fbox(pb, F, a + 1, b - 1, z, z + 2.0, -0.05, 0.02, 'Window')
            for i in range(n + 1):
                s = a + 1 + (b - a - 2) * i / n
                fbox(pb, F, s - 0.1, s + 0.1, z, z + 2.0, 0.0, 0.1, 'CK_Alu_Dark')
    _roof_kit(pb, -28, 28, -9, 9, 32.0, parapet=1.0, units=2)
    # helipad
    cyl(pb, (12, 0, 0), 8.0, 32.0, 33.0, 'BK_Concrete_Dark', sides=16)
    cyl(pb, (12, 0, 0), 6.0, 33.0, 33.02, 'CK_Pitch_Line', sides=16)
    cyl(pb, (12, 0, 0), 5.6, 33.02, 33.04, 'BK_Concrete_Dark', sides=16)
    box2(pb, (10.6, -2.4, 33.04), (11.4, 2.4, 33.06), 'CK_Pitch_Line')
    box2(pb, (12.6, -2.4, 33.04), (13.4, 2.4, 33.06), 'CK_Pitch_Line')
    box2(pb, (11.4, -0.4, 33.04), (12.6, 0.4, 33.06), 'CK_Pitch_Line')
    # sign + entrance canopy (front +Y)
    F = FY(9)
    fbox(pb, F, -4, 4, 28.0, 31.0, 0.0, 0.3, 'CK_Sign_White')
    fbox(pb, F, -0.4, 0.4, 28.5, 30.5, 0.3, 0.35, 'CK_Cross_Green')
    fbox(pb, F, -1.0, 1.0, 29.1, 29.9, 0.3, 0.35, 'CK_Cross_Green')
    box2(pb, (-10, 17, 4.2), (10, 23, 4.8), 'BK_Render_White')
    for x in (-9.5, 9.5):
        box2(pb, (x - 0.2, 22.4, 0.3), (x + 0.2, 22.8, 4.2), 'BK_Render_White')
    box2(pb, (-9.8, 17.2, 4.15), (9.8, 22.8, 4.2), 'BK_LightPanel')
    return pb


@register('Hero_Galleria')
def galleria():
    """Ferrow Galleria: 92 x 58 m two-storey mall with a glass barrel atrium, entrance arches and a sign band."""
    pb = PB('Hero_Galleria', 818)
    foundation(pb, -46, 46, -29, 29, top=0.3)
    _mass(pb, -46, 46, -29, 29, 0.3, 14.0, 'BK_Concrete_Light')
    for F, a, b in _walls(-46, 46, -29, 29):
        fbox(pb, F, a + 2, b - 2, 9.0, 11.0, -0.05, 0.02, 'Window')
        n = int((b - a) / 6)
        for i in range(n + 1):
            s = a + 2 + (b - a - 4) * i / n
            fbox(pb, F, s - 0.3, s + 0.3, 0.3, 14.0, 0.0, 0.3, 'BK_Concrete', fcol=flat(0.9))
        fbox(pb, F, a, b, 12.2, 13.6, 0.0, 0.4, 'CK_Alu_Dark')
    Ff = FY(29)
    for x in (-28, 0, 28):
        _shopfront(pb, Ff, x - 8, x + 8, h=6.5, bay=4.0)
        fbox(pb, Ff, x - 9, x + 9, 6.5, 8.0, 0.0, 2.5, 'CK_Alu_Dark')
        fbox(pb, Ff, x - 5, x + 5, 12.3, 13.5, 0.4, 0.5, 'CK_Sign_Glow')
    _roof_kit(pb, -46, 46, -29, 29, 14.0, parapet=1.0, units=6)
    n = 8
    arc = [(9.0 * math.cos(PI * k / n), 14.2 + 6.0 * math.sin(PI * k / n)) for k in range(n + 1)]
    for k in range(n):
        (u0, v0), (u1, v1) = arc[k], arc[k + 1]
        hexa(pb, [V(u0, -26, v0), V(u0, 26, v0), V(u1, 26, v1), V(u1, -26, v1),
                  V(u0 * 0.98, -26, v0 - 0.15), V(u0 * 0.98, 26, v0 - 0.15), V(u1 * 0.98, 26, v1 - 0.15),
                  V(u1 * 0.98, -26, v1 - 0.15)], 'Window', fcol=flat(0.95))
    for i in range(9):
        y = -26 + 6.5 * i
        for k in range(n):
            (u0, v0), (u1, v1) = arc[k], arc[k + 1]
            beam(pb, (u0, y, v0 + 0.1), (u1, y, v1 + 0.1), 0.3, 0.3, 'BK_Render_White')
    for y in (-26, 26):
        fprism(pb, Frame((0, y, 0), (0, 1 if y > 0 else -1, 0), (1, 0, 0)),
               [(9.0 * math.cos(PI * k / n), 14.2 + 6.0 * math.sin(PI * k / n)) for k in range(n + 1)], -0.1, 0.1,
               'BK_Render_White')
    return pb


@register('Hero_Arena')
def arena():
    """Southgate Arena: 140 x 104 m bowl around a pitch with a running track, two tiers of seats (stepped treads
    and risers facing the pitch), white facade ribs, a cantilevered roof ring and four floodlight masts."""
    pb = PB('Hero_Arena', 819)
    N = 72

    def ring(L, W, z, r=None):
        r = 18.0 + (L - 110.0) * 0.5 if r is None else r
        return [V(x, y, z) for (x, y) in _resample(rrect2(L, W, max(r, 2.0), 4), N)]

    inward = lambda c: Vector((-c.x, -c.y, 0.0))
    up = (0, 0, 1)
    # ground slab, pitch, markings, track
    loft(pb, [ring(146, 110, -2.5, 30), ring(146, 110, 0.25, 30)], 'BK_Concrete', cap0=False, cap_mats=(None, 'CK_Pitch'),
         fcol=flat(0.8))
    for k in range(8):
        x0 = -46 + 11.5 * k
        box2(pb, (x0, -28, 0.25), (x0 + 11.5, 28, 0.3), 'CK_Pitch', fcol=flat(0.95 if k % 2 else 0.84))
    for (lo, hi) in (((-45, -26), (-44.8, 26)), ((44.8, -26), (45, 26)), ((-45, -26), (45, -25.8)),
                     ((-45, 25.8), (45, 26)), ((-0.1, -26), (0.1, 26)), ((-45, -10), (-36, -9.8)),
                     ((-45, 9.8), (-36, 10)), ((-36.2, -10), (-36, 10)), ((36, -10), (45, -9.8)), ((36, 9.8), (45, 10)),
                     ((36, -10), (36.2, 10))):
        box2(pb, (lo[0], lo[1], 0.3), (hi[0], hi[1], 0.31), 'CK_Pitch_Line')
    _band(pb, ring(18.3, 18.3, 0.305, 9.15), ring(18.0, 18.0, 0.305, 9.0), 'CK_Pitch_Line', up)
    _band(pb, ring(100, 64, 0.27, 14), ring(108, 72, 0.27, 18), 'CK_Track', up)
    for k in range(1, 6):
        _band(pb, ring(100 + 1.6 * k - 0.05, 64 + 1.6 * k - 0.05, 0.28, 14 + 0.8 * k),
              ring(100 + 1.6 * k + 0.05, 64 + 1.6 * k + 0.05, 0.28, 14 + 0.8 * k), 'CK_Pitch_Line', up)
    # stands: treads and risers, a concourse gap between the tiers
    L, W, z = 110.0, 74.0, 0.25
    _band(pb, ring(108, 72, z, 18), ring(L, W, z), 'BK_Concrete', up)
    for t in range(16):
        r0 = ring(L, W, z)
        rise = 0.75 + 0.03 * t if t != 8 else 3.0
        r1 = ring(L, W, z + rise)
        _band(pb, r0, r1, 'BK_Concrete', inward, fcol=flat(0.85))
        z += rise
        step = 1.7 if t != 7 else 4.5
        seat = 'CK_Seat_Red' if (t % 6 == 2) else 'CK_Seat_Blue'
        _band(pb, ring(L, W, z), ring(L + step, W + step, z), seat if t != 7 else 'BK_Concrete', up,
              fcol=flat(0.95 if t % 2 else 0.88))
        L += step
        W += step
    zt = z
    outL, outW = L + 1.5, W + 1.5
    _band(pb, ring(L, W, zt), ring(outL, outW, zt), 'BK_Concrete', up)
    # back wall above the top row, outer facade, glazed concourse band, ribs
    _band(pb, ring(L, W, zt), ring(L, W, zt + 1.2), 'BK_Concrete', inward)
    _band(pb, ring(L, W, zt + 1.2), ring(outL, outW, zt + 1.2), 'BK_Concrete_Light', up)
    loft(pb, [ring(outL, outW, -2.5), ring(outL, outW, zt + 1.2)], 'BK_Concrete_Light', cap0=False, cap1=False,
         fcol=flat(0.9))
    _band(pb, ring(outL + 0.05, outW + 0.05, 2.0), ring(outL + 0.05, outW + 0.05, 6.0), 'Window',
          lambda c: Vector((c.x, c.y, 0.0)))
    outline = [(p.x, p.y) for p in ring(outL, outW, 0.0)]
    for i in range(0, N, 2):
        x, y = outline[i]
        d = Vector((x, y, 0)).normalized()
        beam(pb, (x + d.x * 0.6, y + d.y * 0.6, -0.5), (x + d.x * 0.6, y + d.y * 0.6, zt + 6.0), 0.9, 0.9,
             'BK_Render_White', fcol=flat(0.97))
        beam(pb, (x + d.x * 0.6, y + d.y * 0.6, zt + 6.0), (x * 0.9, y * 0.87, zt + 7.6), 0.7, 0.7,
             'BK_Render_White', fcol=flat(0.97))
    # roof ring over the upper tier
    r_out = [V(x * 1.01, y * 1.01, zt + 6.5) for (x, y) in outline]
    r_in = [V(x * 0.85, y * 0.8, zt + 7.8) for (x, y) in outline]
    _band(pb, r_out, r_in, 'BK_Roof_Metal', up, fcol=flat(0.95))
    r_in2 = [V(p.x, p.y, p.z - 0.35) for p in r_in]
    r_out2 = [V(p.x, p.y, p.z - 0.35) for p in r_out]
    _band(pb, r_out2, r_in2, 'BK_Render_White', (0, 0, -1), fcol=flat(0.8))
    _band(pb, r_in2, r_in, 'BK_Render_White', inward)
    _band(pb, r_out2, r_out, 'BK_Render_White', lambda c: Vector((c.x, c.y, 0.0)))
    # floodlight masts
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * outL * 0.44, sy * outW * 0.44
            cyl(pb, (x, y, 0), 0.8, -0.5, zt + 24.0, 'BK_Metal_Galv', sides=8, r1=0.5)
            box2(pb, (x - 3.0, y - 0.4, zt + 24.0), (x + 3.0, y + 0.4, zt + 27.0), 'BK_Metal_Dark')
            yf = y - sy * 0.41
            box2(pb, (x - 2.8, min(yf, yf - sy * 0.02), zt + 24.2), (x + 2.8, max(yf, yf - sy * 0.02), zt + 26.8),
                 'BK_LightPanel')
    # main entrance sign (front)
    F = FY(outW / 2 + 0.6)
    fbox(pb, F, -12, 12, 6.5, 9.0, 0.0, 1.0, 'CK_Sign_Blue')
    fbox(pb, F, -10, 10, 7.0, 8.5, 1.0, 1.05, 'CK_Sign_Glow')
    return pb


@register('Hero_Dealer')
def dealer():
    """Car dealer showroom 32 x 18 m: double-height glass front, steel canopy, sign pylon at the front corner."""
    pb = PB('Hero_Dealer', 820)
    foundation(pb, -16, 16, -9, 9, top=0.3)
    _mass(pb, -16, 16, -9, -2, 0.3, 8.5, 'BK_Concrete_Light')
    box2(pb, (-16, -2, 0.3), (16, 9, 8.0), 'Window')
    for i in range(9):
        x = -16 + 4 * i
        box2(pb, (x - 0.12, 8.9, 0.3), (x + 0.12, 9.15, 8.0), 'CK_Alu_Dark')
    for s in (-1, 1):
        for y in range(-1, 9, 4):
            box2(pb, (s * 16 - 0.12, y - 0.12, 0.3), (s * 16 + 0.12, y + 0.12, 8.0), 'CK_Alu_Dark')
    box2(pb, (-16.5, -9, 8.0), (16.5, 11, 9.0), 'CK_Alu_Dark')
    box2(pb, (-16, -2, 0.3), (16, 9, 0.35), 'BK_Stone_Light')
    box2(pb, (-6, 9.2, 8.1), (6, 9.4, 8.9), 'CK_Sign_Glow')
    box2(pb, (14, 14, 0), (16, 15, 10), 'CK_Sign_Blue')
    box2(pb, (13.9, 14.95, 7), (16.1, 15.05, 9.6), 'CK_Sign_Glow')
    _roof_kit(pb, -16, 16, -9, -2, 8.5, parapet=0.5, units=1)
    return pb


@register('Hero_Clock_Pavilion')
def clock_pavilion():
    """Bandstand / clock pavilion for the squares: octagonal 10 m platform, cast columns, copper roof, clock."""
    pb = PB('Hero_Clock_Pavilion', 821)
    oc = circle2(5.0, 8, PI / 8)
    extrude(pb, oc, lambda u, v, d: Vector((u, v, d)), -0.5, 1.0, 'BK_Stone_Light', fcol=flat(0.92))
    for (x, y) in oc:
        cyl(pb, (x * 0.9, y * 0.9, 0), 0.14, 1.0, 5.0, 'CK_Pole_Green', sides=8)
        cyl(pb, (x * 0.9, y * 0.9, 0), 0.25, 1.0, 1.3, 'CK_Pole_Green', sides=8)
    for i in range(8):
        a, b = oc[i], oc[(i + 1) % 8]
        if i != 2:
            beam(pb, (a[0] * 0.9, a[1] * 0.9, 1.9), (b[0] * 0.9, b[1] * 0.9, 1.9), 0.06, 0.06, 'CK_Pole_Green')
        beam(pb, (a[0] * 0.9, a[1] * 0.9, 4.9), (b[0] * 0.9, b[1] * 0.9, 4.9), 0.25, 0.4, 'CK_Pole_Green')
    loft(pb, [[V(x * 1.12, y * 1.12, 5.0) for x, y in oc], [V(x * 0.25, y * 0.25, 7.4) for x, y in oc]],
         'BK_Roof_Copper', cap0=True, cap1=False, fcol=flat(0.95))
    box2(pb, (-0.9, -0.9, 7.2), (0.9, 0.9, 9.0), 'CK_Pole_Green')
    for F, a, b in _walls(-0.9, 0.9, -0.9, 0.9):
        _clock(pb, F, 0.0, 8.1, 0.65)
    cyl(pb, (0, 0, 0), 1.2, 9.0, 10.4, 'BK_Roof_Copper', sides=8, r1=0.05, phase=PI / 8)
    return pb
