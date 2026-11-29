"""Velmora city kit, part 1: traffic signals, lamps, signs and street furniture (exec'd by city_kit.py)."""


def _yplate(pb, poly, y0, y1, mat, z=0.0, x=0.0, **kw):
    """Flat plate from a 2D outline in the XZ plane (u = x, v = z), thickness along Y (front = +Y)."""
    return extrude(pb, poly, lambda u, v, d: Vector((x + u, d, z + v)), y0, y1, mat, **kw)


def _post(pb, h, r=0.045, mat='CK_Pole_Grey', base=True):
    cyl(pb, (0, 0, 0), r, -0.3, h, mat, sides=8, cap0=False)
    if base:
        cyl(pb, (0, 0, 0), r * 2.2, -0.05, 0.08, 'BK_Concrete', sides=8, fcol=flat(0.85))


def _visor(pb, x, y, z, r, mat="CK_Signal_Black", length=0.2):
    """Sun visor over a lens: a hood plate and two cheeks sticking out along +Y."""
    box2(pb, (x - r - 0.01, y, z + r - 0.005), (x + r + 0.01, y + length, z + r + 0.015), mat)
    for s in (-1, 1):
        xs = x + s * (r + 0.0)
        hexa(pb, [V(xs - 0.008, y, z + r), V(xs + 0.008, y, z + r), V(xs + 0.008, y, z - r * 0.2),
                  V(xs - 0.008, y, z - r * 0.2), V(xs - 0.008, y + length, z + r), V(xs + 0.008, y + length, z + r),
                  V(xs + 0.008, y + length, z + r * 0.6), V(xs - 0.008, y + length, z + r * 0.6)], mat)


def _head_body(pb, w, h, lenses, r=0.125, back=True):
    """Signal housing w x h centred on z = 0, front face at y = 0.19, lens recess discs + visors, backboard."""
    box2(pb, (-w / 2, -0.04, -h / 2), (w / 2, 0.19, h / 2), 'CK_Signal_Black', fcol=flat(0.9))
    for (lx, ly, lz) in lenses:
        _yplate(pb, circle2(r, 14), 0.185, 0.196, 'CK_Signal_Lens', z=lz, x=lx)
        _visor(pb, lx, 0.19, lz, r + 0.02)
    if back:
        bw, bh, b = w + 0.22, h + 0.22, 0.05
        _yplate(pb, rect2(-bw / 2, -bh / 2, bw / 2, bh / 2), -0.075, -0.045, 'CK_Signal_Black', fcol=flat(0.8))
        for (x0, z0, x1, z1) in ((-bw / 2, -bh / 2, bw / 2, -bh / 2 + b), (-bw / 2, bh / 2 - b, bw / 2, bh / 2),
                                 (-bw / 2, -bh / 2, -bw / 2 + b, bh / 2), (bw / 2 - b, -bh / 2, bw / 2, bh / 2)):
            _yplate(pb, rect2(x0, z0, x1, z1), -0.045, -0.04, 'CK_Signal_Yellow')
    # mounting bracket at the back
    box2(pb, (-0.05, -0.16, -0.06), (0.05, -0.04, 0.06), 'CK_Pole_Grey')


# ------------------------------------------------------------------------------------------------------ signals
@register('City_Signal_Pole')
def signal_pole():
    """Kerb-side signal post 3.9 m (heads mounted at 2.9 m and on top by the game), push button at 1.1 m."""
    pb = PB('City_Signal_Pole', 701)
    _post(pb, 3.9, 0.07)
    cyl(pb, (0, 0, 0), 0.075, 3.9, 3.96, 'CK_Signal_Black', sides=8)
    box2(pb, (-0.07, 0.06, 0.95), (0.07, 0.17, 1.25), 'CK_Signal_Yellow', fcol=flat(0.95))
    _yplate(pb, circle2(0.035, 8), 0.17, 0.19, 'CK_Signal_Black', z=1.12)
    for z in (0.5, 2.0, 3.3):
        cyl(pb, (0, 0, 0), 0.08, z, z + 0.06, 'CK_Pole_Grey', sides=8)
    return pb


@register('City_Signal_Mast')
def signal_mast():
    """Mast arm: 6.8 m pole on a plinth, arm along +X reaching 6 m over the road (heads at x 2.2 and 5.4, z 6.0);
    origin at the pole base. The game turns the arm over the approach lanes."""
    pb = PB('City_Signal_Mast', 702)
    cyl(pb, (0, 0, 0), 0.4, -0.3, 0.25, 'BK_Concrete', sides=10, fcol=flat(0.85))
    cyl(pb, (0, 0, 0), 0.15, 0.25, 6.8, 'CK_Pole_Grey', sides=10, r1=0.11, cap0=False)
    cyl(pb, (0, 0, 0), 0.16, 0.25, 0.5, 'CK_Pole_Grey', sides=10)
    tube(pb, [(0.05, 0, 6.5), (3.0, 0, 6.42), (6.1, 0, 6.3)], [0.1, 0.075, 0.055], 'CK_Pole_Grey', sides=8)
    beam(pb, (0.1, 0, 5.4), (2.6, 0, 6.4), 0.05, 0.05, 'CK_Pole_Grey')
    for x in (2.2, 5.4):
        box2(pb, (x - 0.04, -0.04, 6.0), (x + 0.04, 0.04, 6.36), 'CK_Pole_Grey')
    # street name blade under the arm
    box2(pb, (1.0, -0.02, 6.05), (2.0, 0.02, 6.32), 'CK_Sign_Street')
    for s in (-1, 1):
        box2(pb, (1.03, s * 0.021 - 0.001, 6.08), (1.97, s * 0.021 + 0.001, 6.1), 'CK_Sign_White')
    return pb


@register('City_Signal_Head')
def signal_head():
    pb = PB('City_Signal_Head', 703)
    _head_body(pb, 0.36, 1.08, SIGNAL_LENS['City_Signal_Head'])
    return pb


@register('City_Signal_Arrow')
def signal_arrow():
    pb = PB('City_Signal_Arrow', 704)
    _head_body(pb, 0.36, 0.38, SIGNAL_LENS['City_Signal_Arrow'])
    return pb


@register('City_Signal_Ped')
def signal_ped():
    pb = PB('City_Signal_Ped', 705)
    box2(pb, (-0.16, -0.04, -0.4), (0.16, 0.16, 0.4), 'CK_Signal_Black', fcol=flat(0.9))
    for (lx, ly, lz) in SIGNAL_LENS['City_Signal_Ped']:
        _yplate(pb, rect2(-0.12, -0.15, 0.12, 0.15), 0.155, 0.166, 'CK_Signal_Lens', z=lz, x=lx)
        box2(pb, (-0.15, 0.16, lz + 0.15), (0.15, 0.27, lz + 0.17), 'CK_Signal_Black')
    box2(pb, (-0.05, -0.16, -0.06), (0.05, -0.04, 0.06), 'CK_Pole_Grey')
    return pb


@register('City_Signal_Lens')
def signal_lens():
    """Lit lens disc (white emissive; the game tints each MultiMesh instance with the aspect colour)."""
    pb = PB('City_Signal_Lens', 706)
    _yplate(pb, circle2(0.122, 16), -0.004, 0.004, 'CK_Signal_Disc')
    return pb


# ------------------------------------------------------------------------------------------------------ lamps
def _lamp_head(pb, c, ln=0.9, w=0.36):
    """Flat LED luminaire centred at c, long along Y."""
    x, y, z = c
    box2(pb, (x - w / 2, y - ln / 2, z), (x + w / 2, y + ln / 2, z + 0.14), 'CK_Pole_Grey', fcol=flat(0.85))
    box2(pb, (x - w / 2 + 0.04, y - ln / 2 + 0.06, z - 0.02), (x + w / 2 - 0.04, y + ln / 2 - 0.06, z + 0.001),
         'CK_LampHead')


@register('City_Lamp_Double')
def lamp_double():
    """Median / avenue lamp, 9 m, two arms along +-Y (= across the road in the game), heads at LAMP_HEADS."""
    pb = PB('City_Lamp_Double', 711)
    cyl(pb, (0, 0, 0), 0.26, -0.3, 0.12, 'BK_Concrete', sides=10, fcol=flat(0.85))
    cyl(pb, (0, 0, 0), 0.13, 0.12, 9.0, 'CK_Pole_Grey', sides=10, r1=0.075, cap0=False)
    cyl(pb, (0, 0, 0), 0.15, 0.12, 0.9, 'CK_Pole_Grey', sides=10, r1=0.14)
    heads = []
    for s in (-1, 1):
        tube(pb, [(0, 0, 8.6), (0, s * 0.8, 8.95), (0, s * 1.7, 8.75)], [0.06, 0.05, 0.045], 'CK_Pole_Grey', sides=6)
        _lamp_head(pb, (0, s * 2.05, 8.62))
        heads.append((0.0, s * 2.05, 8.6))
    LAMP_HEADS['City_Lamp_Double'] = heads
    return pb


@register('City_Lamp_Single')
def lamp_single():
    """Kerb lamp, 7.5 m, arm along +Y (towards the road)."""
    pb = PB('City_Lamp_Single', 712)
    cyl(pb, (0, 0, 0), 0.2, -0.3, 0.1, 'BK_Concrete', sides=8, fcol=flat(0.85))
    cyl(pb, (0, 0, 0), 0.1, 0.1, 7.5, 'CK_Pole_Grey', sides=8, r1=0.065, cap0=False)
    tube(pb, [(0, 0, 7.2), (0, 0.7, 7.55), (0, 1.5, 7.4)], [0.055, 0.05, 0.04], 'CK_Pole_Grey', sides=6)
    _lamp_head(pb, (0, 1.82, 7.28), ln=0.8, w=0.32)
    LAMP_HEADS['City_Lamp_Single'] = [(0.0, 1.82, 7.26)]
    return pb


@register('City_Lamp_Park')
def lamp_park():
    """Old-town / park post lantern, 4.2 m, dark green cast post with a glass lantern on top."""
    pb = PB('City_Lamp_Park', 713)
    cyl(pb, (0, 0, 0), 0.2, -0.3, 0.35, 'CK_Pole_Green', sides=8, r1=0.13)
    cyl(pb, (0, 0, 0), 0.07, 0.35, 3.6, 'CK_Pole_Green', sides=8, r1=0.05, cap0=False)
    for z in (0.6, 1.6, 3.4):
        cyl(pb, (0, 0, 0), 0.09, z, z + 0.07, 'CK_Pole_Green', sides=8)
    cyl(pb, (0, 0, 0), 0.16, 3.6, 3.68, 'CK_Pole_Green', sides=8)
    cyl(pb, (0, 0, 0), 0.17, 3.68, 4.1, 'CK_LampHead', sides=6, r1=0.21)
    for k in range(6):
        a = TAU * k / 6
        beam(pb, (0.17 * math.cos(a), 0.17 * math.sin(a), 3.68), (0.21 * math.cos(a), 0.21 * math.sin(a), 4.1),
             0.025, 0.025, 'CK_Pole_Green')
    cyl(pb, (0, 0, 0), 0.25, 4.1, 4.3, 'CK_Pole_Green', sides=6, r1=0.06)
    cyl(pb, (0, 0, 0), 0.03, 4.3, 4.42, 'CK_Pole_Green', sides=6)
    LAMP_HEADS['City_Lamp_Park'] = [(0.0, 0.0, 3.9)]
    return pb


@register('City_Lantern_Wall')
def lantern_wall():
    """Wall lantern for the old-town lanes: origin on the wall (Y = 0 plane), lantern out along +Y."""
    pb = PB('City_Lantern_Wall', 714)
    box2(pb, (-0.09, 0.0, -0.18), (0.09, 0.03, 0.18), 'BK_Black')
    tube(pb, [(0, 0.03, 0.1), (0, 0.35, 0.16), (0, 0.5, 0.08)], [0.02, 0.02, 0.02], 'BK_Black', sides=5)
    cyl(pb, (0, 0.5, 0), 0.11, -0.32, 0.02, 'CK_LampHead', sides=6, r1=0.14)
    cyl(pb, (0, 0.5, 0), 0.16, 0.02, 0.12, 'BK_Black', sides=6, r1=0.03)
    cyl(pb, (0, 0.5, 0), 0.08, -0.38, -0.32, 'BK_Black', sides=6)
    LAMP_HEADS['City_Lantern_Wall'] = [(0.0, 0.5, -0.15)]
    return pb


# ------------------------------------------------------------------------------------------------------ furniture
@register('City_Bollard')
def bollard():
    pb = PB('City_Bollard', 721)
    cyl(pb, (0, 0, 0), 0.1, -0.3, 0.86, 'BK_Metal_Dark', sides=10, cap0=False)
    sphere(pb, (0, 0, 0.86), 0.1, 'BK_Metal_Dark', seg=10, rings=3, scale=(1, 1, 0.5))
    cyl(pb, (0, 0, 0), 0.105, 0.68, 0.74, 'CK_Sign_White', sides=10)
    return pb


@register('City_Bench')
def bench():
    pb = PB('City_Bench', 722)
    for x in (-0.75, 0.75):
        box2(pb, (x - 0.04, -0.28, 0), (x + 0.04, 0.26, 0.43), 'BK_Metal_Dark')
        beam(pb, (x, -0.24, 0.43), (x, -0.32, 0.85), 0.07, 0.05, 'BK_Metal_Dark')
    for k in range(4):
        y = -0.18 + 0.12 * k
        box2(pb, (-0.92, y, 0.43), (0.92, y + 0.1, 0.47), 'BK_Wood_Mid', fcol=flat(pb.R.uniform(0.85, 1.0)))
    for k in range(2):
        z = 0.58 + 0.14 * k
        box2(pb, (-0.92, -0.32 + 0.03 * k - 0.04, z), (0.92, -0.32 + 0.03 * k, z + 0.1), 'BK_Wood_Mid')
    return pb


@register('City_Bin')
def bin_():
    pb = PB('City_Bin', 723)
    cyl(pb, (0, 0, 0), 0.25, 0.05, 0.9, 'CK_Pole_Green', sides=12)
    cyl(pb, (0, 0, 0), 0.27, 0.86, 0.96, 'CK_Pole_Green', sides=12)
    _yplate(pb, rect2(-0.12, 0.62, 0.12, 0.74), 0.24, 0.27, 'BK_Black')
    box2(pb, (-0.05, -0.05, 0), (0.05, 0.05, 0.05), 'BK_Metal_Dark')
    return pb


@register('City_Bus_Shelter')
def bus_shelter():
    """4.2 x 1.6 m shelter open to +Y (the kerb), back glass, lit advert panel at the east end, bench."""
    pb = PB('City_Bus_Shelter', 724)
    box2(pb, (-2.2, -0.9, -0.3), (2.2, 0.9, 0.06), 'BK_Concrete', fcol=flat(0.85))
    for x in (-2.05, 2.05):
        for y in (-0.7, 0.55):
            box2(pb, (x - 0.05, y - 0.05, 0.06), (x + 0.05, y + 0.05, 2.5), 'CK_Alu_Dark')
    box2(pb, (-2.25, -0.85, 2.5), (2.25, 0.85, 2.62), 'CK_Alu_Dark')
    box2(pb, (-2.2, -0.8, 2.62), (2.2, 0.8, 2.66), 'CK_Glass_Blue')
    box2(pb, (-2.0, -0.72, 0.25), (2.0, -0.69, 2.4), 'CK_Glass_Blue')
    box2(pb, (-2.0, -0.74, 2.3), (2.0, -0.67, 2.4), 'CK_Alu_Dark')
    box2(pb, (-2.0, -0.74, 0.18), (2.0, -0.67, 0.28), 'CK_Alu_Dark')
    # advert panel (side wall at +X)
    box2(pb, (2.0, -0.68, 0.3), (2.1, 0.5, 2.3), 'CK_Alu_Dark')
    box2(pb, (1.99, -0.6, 0.4), (2.11, 0.42, 2.2), 'CK_Sign_Glow')
    box2(pb, (-1.5, -0.6, 0.45), (1.2, -0.25, 0.5), 'BK_Wood_Mid')
    for x in (-1.3, 1.0):
        box2(pb, (x - 0.03, -0.5, 0.06), (x + 0.03, -0.35, 0.45), 'CK_Alu_Dark')
    # route sign on the roof edge
    box2(pb, (-2.25, 0.82, 2.66), (-1.2, 0.86, 2.95), 'CK_Sign_Blue')
    box2(pb, (-2.0, 0.861, 2.72), (-1.45, 0.865, 2.89), 'CK_Sign_White')
    return pb


@register('City_Fountain')
def fountain():
    """Sunward Square fountain: 9 m basin, two tiers with water surfaces, central column."""
    pb = PB('City_Fountain', 725)
    n = 24
    cyl(pb, (0, 0, 0), 4.6, -0.3, 0.55, 'BK_Stone_Light', sides=n, fcol=flat(0.92))
    loft(pb, [ring_pts((0, 0), 4.2, 0.55, n), ring_pts((0, 0), 4.2, 0.2, n)], 'BK_Stone_Light', cap0=False,
         cap1=False, fcol=flat(0.8))
    cyl(pb, (0, 0, 0), 4.21, 0.32, 0.36, 'CK_Water', sides=n)
    cyl(pb, (0, 0, 0), 4.7, 0.55, 0.68, 'BK_Stone_Light', sides=n, fcol=flat(0.97))
    cyl(pb, (0, 0, 0), 0.9, 0.36, 1.4, 'BK_Stone_Light', sides=12, r1=0.6)
    cyl(pb, (0, 0, 0), 2.0, 1.4, 1.75, 'BK_Stone_Light', sides=16, r1=2.2)
    cyl(pb, (0, 0, 0), 1.95, 1.7, 1.78, 'CK_Water', sides=16)
    cyl(pb, (0, 0, 0), 0.4, 1.75, 2.9, 'BK_Stone_Light', sides=10, r1=0.3)
    cyl(pb, (0, 0, 0), 0.9, 2.9, 3.15, 'BK_Stone_Light', sides=12, r1=1.0)
    cyl(pb, (0, 0, 0), 0.85, 3.1, 3.17, 'CK_Water', sides=12)
    sphere(pb, (0, 0, 3.4), 0.32, 'BK_Brass', seg=10, rings=5)
    # falling water sheets (thin cones under the tiers)
    cyl(pb, (0, 0, 0), 2.18, 0.4, 1.4, 'CK_Water', sides=16, r1=2.15, cap0=False, cap1=False)
    return pb


@register('City_Planter')
def planter():
    pb = PB('City_Planter', 726)
    box2(pb, (-1.0, -0.5, -0.2), (1.0, 0.5, 0.55), 'BK_Concrete_Light', fcol=flat(0.92))
    box2(pb, (-0.9, -0.4, 0.4), (0.9, 0.4, 0.56), 'BK_Earth')
    for k in range(5):
        blob(pb, (-0.7 + 0.35 * k, pb.R.uniform(-0.1, 0.1), 0.75), 0.33, 'CK_Hedge', sub=1, amp=0.25)
    return pb


@register('City_Kiosk')
def kiosk():
    """Coffee / news kiosk 3.2 x 2.4 m, serving window to +Y, striped awning."""
    pb = PB('City_Kiosk', 727)
    box2(pb, (-1.6, -1.2, -0.3), (1.6, 1.2, 0.1), 'BK_Concrete', fcol=flat(0.85))
    box2(pb, (-1.5, -1.1, 0.1), (1.5, 1.1, 2.7), 'BK_Paint_Green', fcol=flat(0.9))
    F = FY(1.1)
    fbox(pb, F, -1.1, 1.1, 1.0, 2.1, -0.05, 0.01, 'Window')
    fbox(pb, F, -1.2, 1.2, 0.9, 1.0, 0.0, 0.35, 'BK_Wood_Mid')
    box2(pb, (-1.65, -1.25, 2.7), (1.65, 1.25, 2.9), 'BK_Trim_White')
    for k in range(6):
        x0 = -1.5 + 0.5 * k
        mat = 'BK_Canvas_Red' if k % 2 == 0 else 'BK_Canvas_White'
        hexa(pb, [V(x0, 1.1, 2.55), V(x0 + 0.5, 1.1, 2.55), V(x0 + 0.5, 1.1, 2.6), V(x0, 1.1, 2.6),
                  V(x0, 2.0, 2.15), V(x0 + 0.5, 2.0, 2.15), V(x0 + 0.5, 2.0, 2.2), V(x0, 2.0, 2.2)], mat)
    box2(pb, (-1.2, -1.15, 2.9), (1.2, -0.6, 3.4), 'CK_Sign_Glow')
    return pb


# ------------------------------------------------------------------------------------------------------ signs
def _sign_post(pb, h=2.6):
    cyl(pb, (0, 0, 0), 0.035, -0.3, h, 'CK_Pole_Grey', sides=8, cap0=False)
    cyl(pb, (0, 0, 0), 0.04, h, h + 0.03, 'CK_Pole_Grey', sides=8)


def _ring_plate(pb, r_out, r_in, y0, y1, mat, z, n=20):
    outer = [(r_out * math.cos(TAU * k / n), r_out * math.sin(TAU * k / n)) for k in range(n)]
    inner = [(r_in * math.cos(TAU * k / n), r_in * math.sin(TAU * k / n)) for k in range(n)]
    F = Frame((0, 0, z), (0, 1, 0), (1, 0, 0))
    ring_frame(pb, F, outer, inner, y0, y1, mat)


@register('City_Sign_Street')
def sign_street():
    """Street name blades on a post (two blades at right angles), origin at the post base."""
    pb = PB('City_Sign_Street', 731)
    _sign_post(pb, 2.9)
    box2(pb, (0.05, -0.02, 2.62), (1.05, 0.02, 2.84), 'CK_Sign_Street')
    box2(pb, (-0.02, 0.05, 2.36), (0.02, 1.05, 2.58), 'CK_Sign_Street')
    for s in (-1, 1):
        box2(pb, (0.08, s * 0.021 - 0.001, 2.66), (1.02, s * 0.021 + 0.001, 2.68), 'CK_Sign_White')
        box2(pb, (s * 0.021 - 0.001, 0.08, 2.4), (s * 0.021 + 0.001, 1.02, 2.42), 'CK_Sign_White')
    return pb


@register('City_Sign_GiveWay')
def sign_giveway():
    pb = PB('City_Sign_GiveWay', 732)
    _sign_post(pb, 2.2)
    s = 0.9
    tri = [(-s / 2, 0.0), (0.0, -s * 0.866), (s / 2, 0.0)]
    _yplate(pb, tri, 0.04, 0.06, 'CK_Sign_Red', z=2.55)
    t2 = [(-s / 2 + 0.13, -0.075), (0.0, -s * 0.866 + 0.15), (s / 2 - 0.13, -0.075)]
    _yplate(pb, t2, 0.06, 0.063, 'CK_Sign_White', z=2.55)
    return pb


@register('City_Sign_Stop')
def sign_stop():
    pb = PB('City_Sign_Stop', 733)
    _sign_post(pb, 2.2)
    _yplate(pb, circle2(0.4, 8, PI / 8), 0.04, 0.06, 'CK_Sign_Red', z=2.45)
    _ring_plate(pb, 0.37, 0.34, 0.06, 0.063, 'CK_Sign_White', 2.45, n=8)
    box2(pb, (-0.24, 0.06, 2.41), (0.24, 0.064, 2.49), 'CK_Sign_White')
    return pb


@register('City_Sign_OneWay')
def sign_oneway():
    pb = PB('City_Sign_OneWay', 734)
    _sign_post(pb, 2.4)
    _yplate(pb, rect2(-0.45, -0.15, 0.45, 0.15), 0.04, 0.06, 'CK_Sign_Blue', z=2.4)
    _yplate(pb, [(-0.36, -0.04), (0.18, -0.04), (0.18, -0.1), (0.36, 0.0), (0.18, 0.1), (0.18, 0.04), (-0.36, 0.04)],
            0.06, 0.063, 'CK_Sign_White', z=2.4)
    return pb


@register('City_Sign_NoLeft')
def sign_noleft():
    pb = PB('City_Sign_NoLeft', 735)
    _sign_post(pb, 2.2)
    _yplate(pb, circle2(0.32, 20), 0.04, 0.06, 'CK_Sign_White', z=2.5)
    _ring_plate(pb, 0.32, 0.25, 0.06, 0.064, 'CK_Sign_Red', 2.5)
    _yplate(pb, [(0.04, -0.18), (0.04, 0.04), (-0.08, 0.04), (-0.08, 0.1), (-0.17, 0.0), (-0.08, -0.1),
                 (-0.08, -0.03), (-0.03, -0.03), (-0.03, -0.18)], 0.06, 0.063, 'BK_Black', z=2.5)
    beam(pb, (-0.18, 0.065, 2.68), (0.18, 0.065, 2.32), 0.05, 0.004, 'CK_Sign_Red', up=(0, 1, 0))
    return pb


@register('City_Sign_Roundabout')
def sign_roundabout():
    pb = PB('City_Sign_Roundabout', 736)
    _sign_post(pb, 2.2)
    _yplate(pb, circle2(0.32, 20), 0.04, 0.06, 'CK_Sign_Blue', z=2.5)
    for k in range(3):
        a = TAU * k / 3 + 0.4
        c = (0.15 * math.cos(a), 0.15 * math.sin(a))
        d = (-math.sin(a), math.cos(a))
        p0 = (c[0] - d[0] * 0.08, c[1] - d[1] * 0.08)
        tip = (c[0] + d[0] * 0.1, c[1] + d[1] * 0.1)
        n_ = (math.cos(a), math.sin(a))
        _yplate(pb, [(p0[0] - n_[0] * 0.025, p0[1] - n_[1] * 0.025), (c[0] - n_[0] * 0.025, c[1] - n_[1] * 0.025),
                     (c[0] - n_[0] * 0.06, c[1] - n_[1] * 0.06), tip, (c[0] + n_[0] * 0.06, c[1] + n_[1] * 0.06),
                     (c[0] + n_[0] * 0.025, c[1] + n_[1] * 0.025), (p0[0] + n_[0] * 0.025, p0[1] + n_[1] * 0.025)],
                0.06, 0.063, 'CK_Sign_White', z=2.5)
    return pb


@register('City_Sign_Bus')
def sign_bus():
    pb = PB('City_Sign_Bus', 737)
    _sign_post(pb, 2.7)
    _yplate(pb, circle2(0.25, 18), -0.02, 0.02, 'CK_Sign_Blue', z=2.75)
    _yplate(pb, rect2(-0.14, -0.08, 0.14, 0.08), 0.02, 0.024, 'CK_Sign_White', z=2.75)
    _yplate(pb, rect2(-0.14, -0.08, 0.14, 0.08), -0.024, -0.02, 'CK_Sign_White', z=2.75)
    _yplate(pb, rect2(-0.2, -0.3, 0.2, 0.1), -0.015, 0.015, 'CK_Sign_White', z=2.2)
    return pb


# ------------------------------------------------------------------------------------------------------ roofs / shops
@register('City_Roof_Unit_A')
def roof_unit_a():
    """Rooftop air-handling unit 3 x 1.6 x 1.3 m with two fans."""
    pb = PB('City_Roof_Unit_A', 741)
    box2(pb, (-1.5, -0.8, 0), (1.5, 0.8, 0.12), 'BK_Metal_Dark')
    box2(pb, (-1.45, -0.75, 0.12), (1.45, 0.75, 1.3), 'BK_Metal_Galv', fcol=flat(0.9))
    for x in (-0.7, 0.7):
        cyl(pb, (x, 0, 0), 0.55, 1.3, 1.45, 'BK_Metal_Galv', sides=12, fcol=flat(0.8))
        cyl(pb, (x, 0, 0), 0.48, 1.45, 1.46, 'BK_Black', sides=12)
    for k in range(6):
        y = -0.75 + 0.25 * k + 0.05
        _ = box2(pb, (-1.46, y, 0.25), (-1.45, y + 0.12, 1.1), 'BK_Metal_Dark')
    return pb


@register('City_Roof_Unit_B')
def roof_unit_b():
    """Stair / lift head 3.2 x 3 x 3 m with a door and a parapet cap."""
    pb = PB('City_Roof_Unit_B', 742)
    box2(pb, (-1.6, -1.5, 0), (1.6, 1.5, 3.0), 'BK_Concrete_Light', fcol=vary(pb.R, 0.86, 0.95))
    box2(pb, (-1.7, -1.6, 3.0), (1.7, 1.6, 3.15), 'BK_Concrete', fcol=flat(0.85))
    F = FY(1.5)
    fbox(pb, F, -0.45, 0.45, 0.0, 2.1, 0.0, 0.03, 'BK_Metal_Dark')
    cyl(pb, (1.0, -0.9, 0), 0.08, 3.15, 4.0, 'BK_Metal_Galv', sides=6)
    return pb


@register('City_Roof_Tank')
def roof_tank():
    """Timber water tank on steel legs (old town / yards rooftops)."""
    pb = PB('City_Roof_Tank', 743)
    for (x, y) in ((-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)):
        box2(pb, (x - 0.06, y - 0.06, 0), (x + 0.06, y + 0.06, 2.0), 'BK_Metal_Rust')
    box2(pb, (-1.2, -1.2, 1.9), (1.2, 1.2, 2.05), 'BK_Metal_Rust')
    cyl(pb, (0, 0, 0), 1.35, 2.05, 4.3, 'BK_Wood_Weathered', sides=14, fcol=vary(pb.R, 0.85, 1.0))
    for z in (2.4, 3.2, 4.0):
        cyl(pb, (0, 0, 0), 1.37, z, z + 0.05, 'BK_Metal_Dark', sides=14)
    cyl(pb, (0, 0, 0), 1.42, 4.3, 5.0, 'BK_Roof_Shingle', sides=14, r1=0.1)
    return pb


@register('City_Awning')
def awning():
    """Shop awning 4 m wide: origin at the wall (Y = 0) at the top edge, canvas slopes out to +Y."""
    pb = PB('City_Awning', 744)
    for k in range(8):
        x0 = -2.0 + 0.5 * k
        mat = 'BK_Canvas_Red' if k % 2 == 0 else 'BK_Canvas_White'
        hexa(pb, [V(x0, 0.0, -0.03), V(x0 + 0.5, 0.0, -0.03), V(x0 + 0.5, 0.0, 0.0), V(x0, 0.0, 0.0),
                  V(x0, 1.4, -0.63), V(x0 + 0.5, 1.4, -0.63), V(x0 + 0.5, 1.4, -0.6), V(x0, 1.4, -0.6)], mat)
        hexa(pb, [V(x0, 1.38, -0.9), V(x0 + 0.5, 1.38, -0.9), V(x0 + 0.5, 1.38, -0.6), V(x0, 1.38, -0.6),
                  V(x0, 1.41, -0.9), V(x0 + 0.5, 1.41, -0.9), V(x0 + 0.5, 1.41, -0.6), V(x0, 1.41, -0.6)], mat)
    for s in (-1, 1):
        beam(pb, (s * 1.95, 0.0, -0.05), (s * 1.95, 1.35, -0.64), 0.03, 0.03, 'BK_Metal_Dark')
    return pb
