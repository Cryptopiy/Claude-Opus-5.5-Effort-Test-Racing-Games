"""Murkholm Fen rally kit - vegetation and dead wood (builders return a rally_common.PB, origin = trunk base / clump
centre on the ground, Blender +Z up, +Y front). Style and helpers of tools/blender/props/nature_kit.py."""
import math
from mathutils import Vector, Matrix, noise

import rally_common as rc
from rally_common import PB, tube, blob, blade, frond, pine_tier, leaf_fcol, bark_vfn, lumpy, grow, dir_from, rotz
from rally_common import lerp, smoothstep, mul, PI, Z
import nature_kit as nk


# ---------------------------------------------------------------------------------------------------- conifers
def conifer(name, seed, P):
    """Spruce: lumpy trunk, stacked drooping tiers (nature_kit.pine_tier), spire; optional lean / dead stubs /
    missing or shrunken tiers for a ragged bog spruce."""
    pb = PB(name, seed)
    R = pb.R
    H, r0 = P['H'], P['r0']
    zt = H - 1.0
    nz = 9
    lx, ly = P.get('lean', (0.0, 0.0))

    def axis(z):
        f = max(z, 0.0) / H
        return (lx * f * f, ly * f * f)
    tp, tr = [], []
    for k in range(nz + 1):
        t = k / nz
        z = lerp(-0.3, zt, t)
        ax, ay = axis(z)
        tp.append(Vector((ax + (R.uniform(-0.03, 0.03) if 0 < k < nz else 0.0),
                          ay + (R.uniform(-0.03, 0.03) if 0 < k < nz else 0.0), z)))
        tr.append(lerp(r0, 0.05, t ** 0.9) * (1.4 if k == 0 else 1.0))
    tube(pb, tp, tr, P['bark'], sides=7, tip=0.3, rfn=lumpy(R, 0.16, 0.04, 1), vfn=bark_vfn(R))
    fcol = nk.conifer_fcol(R, H, P.get('tint', (1.0, 1.0, 1.0)))
    n_t = P['n_tiers']
    z_last = H - P['top_gap']
    spacing = (z_last - P['z_first']) / (n_t - 1)
    skip = set(P.get('skip', ()))
    for i in range(n_t):
        if i in skip:
            continue
        t = i / (n_t - 1)
        z_rim = P['z_first'] + spacing * i + R.uniform(-0.15, 0.15) * spacing * P.get('zjit', 0.0)
        Rr = lerp(P['R_bottom'], P['R_top'], t ** P.get('r_pow', 1.0)) * R.uniform(*P.get('rjit', (1.0, 1.0)))
        h = P['h_factor'] * spacing
        ax, ay = axis(z_rim + h)
        sh = (R.uniform(-1, 1) * P.get('shift', 0.0), R.uniform(-1, 1) * P.get('shift', 0.0))
        pine_tier(pb, (ax, ay), z_rim, z_rim + h, Rr, P['n_tips'], P['leaf'], rand=P.get('rand', 0.12),
                  droop=P['droop'], notch=P.get('notch', 0.68), fcol=fcol, shift=sh)
    ax, ay = axis(H)
    pine_tier(pb, (ax, ay), H - P['spire'], H, P['R_spire'], 6, P['leaf'], rand=0.1, droop=0.3, notch=0.6, fcol=fcol)
    for (z, az, L) in P.get('stubs', []):
        d = dir_from(az, math.radians(R.uniform(-25, 5)))
        ax, ay = axis(z)
        p0 = Vector((ax, ay, z))
        tube(pb, [p0, p0 + d * L * 0.5, p0 + d * L], [0.05, 0.035, 0.018], P.get('stub_mat', 'RK_Bark_Dead'),
             sides=4, tip=0.05, vfn=bark_vfn(R, lo=0.9))
    return pb


def tree_spruce_a():
    return conifer('Tree_Spruce_A', 701, dict(
        H=18.0, r0=0.34, bark='RK_Bark_Spruce', leaf='RK_Needle_Spruce', n_tiers=17, z_first=1.5, top_gap=2.3,
        R_bottom=2.7, R_top=0.62, r_pow=0.85, h_factor=1.75, n_tips=12, droop=0.55, rand=0.14, notch=0.62,
        spire=2.5, R_spire=0.55, rjit=(0.92, 1.06), zjit=0.4))


def tree_spruce_b():
    return conifer('Tree_Spruce_B', 733, dict(
        H=12.2, r0=0.24, bark='RK_Bark_Spruce', leaf='RK_Needle_Spruce', tint=(0.94, 1.0, 0.9), n_tiers=13,
        z_first=2.0, top_gap=1.9, R_bottom=2.2, R_top=0.55, r_pow=0.8, h_factor=1.35, n_tips=9, droop=0.5,
        rand=0.34, notch=0.52, shift=0.3, spire=1.8, R_spire=0.45, rjit=(0.7, 1.08), zjit=0.6, skip=(4, 9),
        lean=(0.35, -0.2),
        stubs=[(0.9, 0.5, 0.5), (1.3, 2.4, 0.7), (1.7, 4.2, 0.55), (2.6, 3.4, 0.6), (5.0, 1.0, 0.7), (8.4, 5.0, 0.5)]))


# ---------------------------------------------------------------------------------------------------- willow
def drape(pb, top, out, L, w0, w1, mat, fcol, segs=4, fold=0.35, sway=0.0):
    """Hanging leaf curtain: V-folded ribbon from `top`, first a little outward, then straight down."""
    out = Vector((out.x, out.y, 0.0)).normalized()
    side = Vector((-out.y, out.x, 0.0))
    pts = []
    for k in range(segs + 1):
        s = k / segs
        pts.append(Vector(top) + out * (0.55 * math.sin(s * PI * 0.5) * (L / 4.0) + sway * s * s)
                   - Z * (L * s ** 1.08))
    verts, faces = [], []
    for k in range(segs + 1):
        s = k / segs
        w = lerp(w0, w1, s)
        C = pts[k]
        verts += [C + out * 0.06, C + side * w - out * w * fold, C - side * w - out * w * fold]
    for k in range(segs):
        a, b = 3 * k, 3 * (k + 1)
        faces.append((a, a + 1, b + 1, b))
        faces.append((a, b, b + 2, a + 2))
    return pb.add(verts, faces, mat, smooth=True, fcol=fcol)


def tree_willow():
    pb = PB('Tree_Willow', 811)
    R = pb.R
    bark, leaf = 'RK_Bark_Dark', 'RK_Leaf_Willow'
    stems = []
    for k, (az, el, L, r) in enumerate(((0.3, 66, 4.4, 0.26), (2.3, 60, 4.0, 0.22), (4.1, 70, 4.8, 0.24),
                                       (5.4, 56, 3.6, 0.18))):
        base = Vector((math.cos(az) * 0.22, math.sin(az) * 0.22, -0.3))
        d = dir_from(az, math.radians(el))
        pts = [base, base + Vector((0, 0, 0.5))] + grow(R, base + Vector((0, 0, 0.5)), d, L, 4, up=0.06,
                                                         jitter=0.08)[1:]
        rr = [r * 1.35, r * 1.1] + [lerp(r, r * 0.45, i / 4) for i in range(1, 5)]
        tube(pb, pts, rr, bark, sides=7, tip=0.15, rfn=lumpy(R, 0.18, 0.06, 2), vfn=bark_vfn(R, lo=0.7))
        stems.append((pts, d))
    tips = []
    for pts, d in stems:
        for s in range(3):
            sd = rotz(d, (s - 1) * R.uniform(0.6, 0.9))
            sd.z = max(sd.z * 0.6, 0.15)
            spts = grow(R, pts[-2 - (s % 2)], sd, R.uniform(2.2, 3.0), 3, up=0.05, jitter=0.12)
            tube(pb, spts, [0.1, 0.07, 0.05, 0.03], bark, sides=5, tip=0.06, vfn=bark_vfn(R, lo=0.85))
            tips.append(spts[-1])
        tips.append(pts[-1])
    # crown: low rounded dome of clusters
    clusters = []
    for p in tips:
        clusters.append((p + Vector((0, 0, 0.35)), R.uniform(1.5, 1.85)))
    for k in range(5):
        a = 2 * PI * k / 5 + R.uniform(-0.3, 0.3)
        clusters.append((Vector((math.cos(a) * 1.4, math.sin(a) * 1.4, 7.4 + R.uniform(-0.2, 0.3))),
                         R.uniform(1.6, 1.9)))
    clusters.append((Vector((0.0, 0.0, 7.9)), 1.9))
    z0 = min(c.z - r for c, r in clusters)
    z1 = max(c.z + r for c, r in clusters)
    tints = [(1.0, 1.0, 1.0), (0.94, 1.0, 0.86), (1.04, 1.02, 0.84), (0.9, 0.95, 0.9)]
    for c, r in clusters:
        blob(pb, c, (r * 1.15, r * 1.12, r * 0.7), leaf, sub=1, amp=0.2, squash=0.35,
             fcol=leaf_fcol(R, z0, z1, tints[R.randrange(4)], lo=0.6), rot=Matrix.Rotation(R.uniform(0, PI), 3, 'Z'))
    # hanging curtains around the crown rim and under it
    cx = sum((c for c, r in clusters), Vector()) / len(clusters)
    cx.z = 0.0
    nd = 50
    for k in range(nd):
        a = 2 * PI * k / nd + R.uniform(-0.08, 0.08)
        best = None
        for c, r in clusters:
            # outermost point of the crown in this direction, a little under the cluster middle
            dv = Vector((math.cos(a), math.sin(a), 0.0))
            reach = (Vector((c.x, c.y, 0.0)) - cx).dot(dv) + r * 1.0
            if best is None or reach > best[0]:
                best = (reach, c, r)
        reach, c, r = best
        dv = Vector((math.cos(a), math.sin(a), 0.0))
        top = Vector((c.x, c.y, 0.0)) + dv * (r * 0.62) + Vector((0, 0, c.z - r * 0.15 + R.uniform(-0.3, 0.1)))
        L = R.uniform(3.4, 5.0) * (0.75 if k % 3 == 0 else 1.0)
        L = min(L, top.z - 1.1)
        h0, h1 = top.z, top.z - L

        def fc(c_, n_, h0=h0, h1=h1, tint=tints[R.randrange(4)]):
            t = smoothstep(h1, h0, c_.z)
            kk = lerp(0.58, 0.95, t) * R.uniform(0.88, 1.0)
            return (tint[0] * kk, tint[1] * kk, tint[2] * kk)
        drape(pb, top, dv, L, R.uniform(0.28, 0.4), R.uniform(0.06, 0.11), leaf, fc, segs=4,
              sway=R.uniform(-0.2, 0.3))
    # inner curtains (fill the gap between stems and rim)
    for k in range(14):
        a = 2 * PI * k / 14 + 0.3
        dv = Vector((math.cos(a), math.sin(a), 0.0))
        top = cx + dv * R.uniform(2.0, 2.8) + Vector((0, 0, R.uniform(5.6, 6.2)))
        drape(pb, top, dv, R.uniform(2.6, 3.4), 0.32, 0.08, leaf, leaf_fcol(R, 1.0, 8.0, (0.85, 0.9, 0.8), lo=0.55),
              segs=3)
    return pb


# ---------------------------------------------------------------------------------------------------- alder
def tree_alder():
    P = dict(bark='RK_Bark_Dark', leaf='RK_Leaf_Alder', trunk_h=4.6, r0=0.27, lean=(0.12, -0.08), limbs=6,
             elev=(46, 64), limb_len=(3.0, 3.8), limb_up=0.12, subs=1, sub_len=(1.4, 1.9), leader_len=5.2,
             cl_tip=(1.55, 1.85), cl_sub=(1.3, 1.55), cl_mid=(1.35, 1.6), cl_leader=1.7, cl_flat=1.05, mid_up=0.5,
             extra=[((1.2, 0.6, 9.6), 1.5, 2), ((-1.1, -0.8, 10.3), 1.45, 3), ((0.3, -1.3, 8.6), 1.5, 2),
                    ((-0.9, 1.1, 8.3), 1.5, 2)],
             tints=[(1.0, 1.0, 1.0), (0.9, 0.97, 0.9), (0.96, 1.0, 0.86), (0.86, 0.92, 0.88)])
    # nature_kit.tree_broadleaf builds its own nk.PB: wrap it into a rally PB (same bmesh)
    src = nk.tree_broadleaf('Tree_Alder', 907, P)
    pb = PB('Tree_Alder', 907)
    pb.bm.free()
    pb.bm, pb.cl, pb.mats, pb.R = src.bm, src.cl, src.mats, src.R
    return pb


# ---------------------------------------------------------------------------------------------------- birch
def tree_birch_swamp():
    pb = PB('Tree_Birch_Swamp', 919)
    R = pb.R
    stems = []
    # (base x, base y, lean x, lean y, top z, r0, rings)
    for (sx, sy, tx, ty, top, r0, nr) in ((0.0, 0.0, 1.25, 0.55, 9.8, 0.14, 13), (0.08, -0.06, -1.2, -0.9, 8.0, 0.105, 11),
                                          (-0.05, 0.08, -0.35, 1.3, 6.4, 0.08, 9)):
        pts = []
        for k in range(nr + 1):
            t = k / nr
            z = lerp(-0.25, top, t)
            sw = math.sin(t * PI * 1.1) * 0.15
            pts.append(Vector((sx + tx * t ** 1.25 + sw * (1 if tx > 0 else -1), sy + ty * t ** 1.25, z)))
        rad = [lerp(r0, 0.03, (k / nr) ** 0.9) * (1.35 if k == 0 else 1.0) for k in range(nr + 1)]
        marks = set()
        for i in range(nr):
            if pts[i].z < 0.7:
                marks.update((i, j) for j in range(7))
            elif R.random() < 0.7:
                j0 = R.randrange(7)
                for d in range(R.choice((1, 2, 2, 3))):
                    marks.add((i, (j0 + d) % 7))
        tube(pb, pts, rad, 'RK_Bark_Birch', sides=7, tip=0.2, vfn=bark_vfn(R, lo=0.85, jit=(0.9, 1.0)),
             side_mat=lambda i, j, mk=marks: 'RK_Bark_Dark' if (i, j) in mk else 'RK_Bark_Birch',
             rfn=lumpy(R, 0.12, 0.03, 1))
        stems.append(pts)
    tips = []
    for si, pts in enumerate(stems):
        nb = (6, 4, 3)[si]
        for b in range(nb):
            idx = int(lerp(len(pts) * 0.5, len(pts) - 2, b / max(1, nb - 1)))
            p0 = pts[idx]
            lean = pts[-1] - pts[0]
            base_az = math.atan2(lean.y, lean.x)
            az = base_az + (b * 2.39) % (2 * PI) - PI * 0.5 + R.uniform(-0.5, 0.5)
            d = dir_from(az, math.radians(R.uniform(20, 45)))
            L = R.uniform(1.3, 2.0) * (1.0 - 0.3 * b / nb)
            bp = grow(R, p0, d, L, 3, up=-0.06, jitter=0.12)
            tube(pb, bp, [0.04, 0.03, 0.02, 0.012], 'RK_Bark_Birch', sides=4, tip=0.05, vfn=bark_vfn(R, lo=0.95))
            tips.append((bp[-1] + Vector((0, 0, -0.15)), R.uniform(0.55, 0.8)))
            if b % 2 == 1:
                tips.append((bp[1] + Vector((0, 0, 0.2)), R.uniform(0.45, 0.6)))
        tips.append((pts[-1] + Vector((0, 0, -0.25)), 0.8))
    z0 = min(c.z - r for c, r in tips)
    z1 = max(c.z + r for c, r in tips)
    tints = [(1.0, 1.0, 1.0), (0.94, 1.0, 0.82), (1.04, 0.98, 0.74), (0.88, 0.95, 0.86)]
    for c, r in tips:
        blob(pb, c, (r * 1.1, r * 1.0, r * 0.8), 'RK_Leaf_Birch', sub=1, amp=0.3, squash=0.3,
             fcol=leaf_fcol(R, z0, z1, tints[R.randrange(4)], lo=0.66), rot=Matrix.Rotation(R.uniform(0, PI), 3, 'Z'))
    return pb


# ---------------------------------------------------------------------------------------------------- dead wood
def dead_v(R, lo=0.6):
    def f(i, j, p):
        k = lerp(lo, 1.0, smoothstep(-0.3, 1.2, p.z)) * R.uniform(0.82, 1.0)
        return (k, k * 0.99, k * 0.97)
    return f


def tree_snag():
    pb = PB('Tree_Snag', 937)
    R = pb.R
    zs = [-0.35, 0.0, 0.5, 1.4, 2.6, 3.8, 5.0, 6.2, 7.2]
    tp = [Vector((0.08 * (z / 7.2) + (R.uniform(-0.06, 0.06) if 0 < k < 8 else 0.0),
                  -0.12 * (z / 7.2) ** 2 + (R.uniform(-0.06, 0.06) if 0 < k < 8 else 0.0), z))
          for k, z in enumerate(zs)]
    tr = [0.46, 0.38, 0.31, 0.28, 0.25, 0.23, 0.21, 0.19, 0.17]
    trunk = tube(pb, tp, tr, 'RK_Bark_Dead', sides=9, tip=0.55, tip_off=(0.1, 0.06, 0.0),
                 rfn=lumpy(R, 0.22, 0.07, 2), vfn=dead_v(R), twist=0.18)
    # jagged broken top: splinters around the break
    top = tp[-1]
    for k in range(5):
        a = 2 * PI * k / 5 + R.uniform(-0.3, 0.3)
        p0 = top + Vector((math.cos(a) * 0.1, math.sin(a) * 0.1, -0.25))
        p1 = p0 + Vector((math.cos(a) * 0.08, math.sin(a) * 0.08, R.uniform(0.35, 0.95)))
        tube(pb, [p0, p0.lerp(p1, 0.5), p1], [0.08, 0.06, 0.03], 'RK_Bark_Dead', sides=4, tip=0.08, vfn=dead_v(R, 0.8))
    # a few bare branches, two of them broken short
    for (k_i, az, el, L) in ((3, 0.6, 20, 1.6), (4, 2.7, 34, 2.1), (5, 4.4, 26, 1.0), (6, 1.5, 44, 1.5),
                             (6, 5.5, 10, 0.6), (7, 3.4, 38, 1.1)):
        p0 = tp[k_i]
        d = dir_from(az + R.uniform(-0.2, 0.2), math.radians(el))
        pts = grow(R, p0, d, L, 3, up=0.05, jitter=0.22)
        tube(pb, pts, [0.09, 0.065, 0.045, 0.025], 'RK_Bark_Dead', sides=5, tip=0.05, vfn=dead_v(R, 0.85))
        if L > 1.4:
            sd = rotz(d, R.choice((-1, 1)) * R.uniform(0.5, 0.9))
            sd.z = abs(sd.z) + 0.3
            sp = grow(R, pts[2], sd, R.uniform(0.6, 0.9), 2, up=0.1, jitter=0.25)
            tube(pb, sp, [0.03, 0.02, 0.01], 'RK_Bark_Dead', sides=4, tip=0.04, vfn=dead_v(R, 0.9))
    # remnant bark patches / water stain low on the trunk
    for f in trunk:
        if f.is_valid and f.calc_center_median().z < 1.0 and R.random() < 0.45:
            f.material_index = pb.mi('RK_Bark_Dark')
    return pb


def stump_roots():
    pb = PB('Stump_Roots', 941)
    R = pb.R
    zs = [-0.25, 0.0, 0.18, 0.45, 0.72]
    tp = [Vector((0.0, 0.0, z)) for z in zs]
    tr = [0.6, 0.52, 0.42, 0.37, 0.35]
    side = tube(pb, tp, tr, 'RK_Bark_Dark', sides=11, cap0=True, cap1=True, tip=0.06, tip_off=(0.08, -0.05, 0.0),
                rfn=lumpy(R, 0.22, 0.08, 2, freq=1.8), vfn=bark_vfn(R, z0=-0.2, z1=0.6, lo=0.6),
                cap_mat='RK_Wood_Weathered')
    # splinters on the broken top
    for k in range(4):
        a = 2 * PI * k / 4 + R.uniform(-0.3, 0.3)
        p0 = Vector((math.cos(a) * 0.24, math.sin(a) * 0.24, 0.66))
        p1 = p0 + Vector((math.cos(a) * 0.03, math.sin(a) * 0.03, R.uniform(0.1, 0.22)))
        tube(pb, [p0, p1], [0.07, 0.04], 'RK_Wood_Weathered', sides=4, tip=0.04, vfn=dead_v(R, 0.85))
    for k in range(6):
        a = 2 * PI * k / 6 + R.uniform(-0.25, 0.25)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        L = R.uniform(1.0, 1.45)
        pts = [Vector((0, 0, 0.32)) + d * 0.25]
        for s in range(1, 5):
            t = s / 4
            pts.append(Vector((0, 0, 0.0)) + d * (0.25 + L * t) + Vector((0, 0, 0.3 * (1 - t) ** 1.6 - 0.12 * t))
                       + rotz(d, PI / 2) * R.uniform(-0.08, 0.08))
        tube(pb, pts, [0.19, 0.15, 0.11, 0.07, 0.035], 'RK_Bark_Dark', sides=6, tip=0.05,
             rfn=lumpy(R, 0.1, 0.1, 0), vfn=bark_vfn(R, z0=-0.1, z1=0.4, lo=0.55))
    rc.moss_up(pb, side, thresh=0.5, chance=0.5)
    blob(pb, (0.25, -0.35, -0.02), (0.35, 0.3, 0.14), 'RK_Moss', sub=0, amp=0.2, squash=0.5,
         fcol=rc.jit(R, 0.75, 1.0))
    return pb


def log_fallen():
    pb = PB('Log_Fallen', 953)
    R = pb.R
    n = 9
    pts, rr = [], []
    for k in range(n + 1):
        t = k / n
        y = lerp(-3.0, 3.5, t)
        r = lerp(0.36, 0.22, t)
        pts.append(Vector((0.12 * math.sin(t * 2.2) + (R.uniform(-0.03, 0.03) if 0 < k < n else 0.0), y,
                           r * 0.82 - 0.02 * t)))
        rr.append(r)

    def lv(i, j, p):
        if j < 0:
            return (0.8, 0.76, 0.7)
        k = R.uniform(0.75, 1.0) * lerp(0.62, 1.0, smoothstep(0.0, 0.45, p.z))
        return (k, k, k)
    side = tube(pb, pts, rr, 'RK_Bark_Dark', sides=10, tip=0.25, tip_off=(0.05, 0.0, 0.05),
                rfn=lumpy(R, 0.06, 0.07, 0, freq=2.0), vfn=lv, cap_mat='RK_Wood_Cut')
    rc.moss_up(pb, side, thresh=0.55, chance=0.6)
    # root plate at -Y: a vertical disc of peat and roots, sunk into the ground
    plate_c = Vector((0.0, -3.15, 0.75))
    plate = blob(pb, plate_c, (1.25, 0.28, 1.05), 'RK_Mud', sub=1, amp=0.18, squash=0.0,
                 fcol=lambda c, n_: mul((1.0, 1.0, 1.0), R.uniform(0.7, 1.0)))
    for f in plate:
        if f.is_valid and f.normal.z > 0.6 and R.random() < 0.8:
            f.material_index = pb.mi('RK_Moss')
    for k in range(9):
        a = 2 * PI * k / 9 + R.uniform(-0.2, 0.2)
        d = Vector((math.cos(a), 0.0, math.sin(a)))
        p0 = plate_c + d * 0.5
        p1 = plate_c + d * R.uniform(1.25, 1.6) + Vector((0, R.uniform(-0.45, -0.15), 0))
        p1.z = max(p1.z, -0.1)
        tube(pb, [p0, p0.lerp(p1, 0.5) + Vector((0, -0.1, 0)), p1], [0.1, 0.06, 0.025], 'RK_Bark_Dark', sides=4,
             tip=0.06, vfn=bark_vfn(R, lo=0.75))
    # two broken branch stubs
    for (t, az, L) in ((0.45, 0.9, 0.7), (0.7, 2.3, 0.5)):
        i = int(t * n)
        p0 = pts[i]
        d = Vector((math.cos(az), 0.25, math.sin(az))).normalized()
        tube(pb, [p0, p0 + d * (rr[i] + L)], [0.08, 0.05], 'RK_Bark_Dead', sides=5, tip=0.04,
             vfn=lambda i_, j_, p: (0.85, 0.85, 0.85))
    return pb


# ---------------------------------------------------------------------------------------------------- plants
def grass_v(base=(0.45, 0.5, 0.4), tipc=(1.0, 1.0, 0.82)):
    return lambda t: (lerp(base[0], tipc[0], t), lerp(base[1], tipc[1], t), lerp(base[2], tipc[2], t))


def reeds_tall():
    pb = PB('Reeds_Tall', 961)
    R = pb.R
    for i in range(30):
        a = 2 * PI * i / 30 + R.uniform(-0.3, 0.3)
        rb = R.uniform(0.0, 0.32)
        blade(pb, Vector((math.cos(a) * rb, math.sin(a) * rb, -0.05)), a + R.uniform(-0.4, 0.4),
              R.uniform(1.2, 1.95), R.uniform(0.035, 0.055), R.uniform(0.03, 0.2), R.uniform(0.15, 0.7), 3, 'RK_Reed',
              grass_v((0.48, 0.5, 0.4), (1.0, 0.96, 0.78)), side_twist=R.uniform(-0.6, 0.6))
    for k in range(8):
        a = 2 * PI * k / 8 + R.uniform(-0.3, 0.3)
        rb = R.uniform(0.03, 0.26)
        h = R.uniform(1.6, 2.0)
        base = Vector((math.cos(a) * rb, math.sin(a) * rb, -0.05))
        lean = Vector((math.cos(a), math.sin(a), 0.0)) * R.uniform(0.04, 0.16)
        top = base + lean + Vector((0, 0, h))
        tube(pb, [base, base.lerp(top, 0.5) + lean * 0.2, top], [0.01, 0.009, 0.007], 'RK_Reed', sides=3,
             tip=0.14, vfn=lambda i, j, p: (lerp(0.5, 0.9, p.z / 2.0),) * 3)
        hb = base.lerp(top, (h - 0.38) / h)
        ht = base.lerp(top, (h - 0.08) / h)
        tube(pb, [hb, hb.lerp(ht, 0.5), ht], [0.026, 0.031, 0.027], 'RK_Cattail', sides=6, tip=0.0,
             vfn=lambda i, j, p: (R.uniform(0.8, 1.0),) * 3)
    return pb


def sedge_tuft():
    pb = PB('Sedge_Tuft', 967)
    R = pb.R
    for i in range(22):
        a = 2 * PI * i / 22 + R.uniform(-0.3, 0.3)
        rb = R.uniform(0.0, 0.08)
        blade(pb, Vector((math.cos(a) * rb, math.sin(a) * rb, -0.03)), a + R.uniform(-0.3, 0.3),
              R.uniform(0.32, 0.55), R.uniform(0.022, 0.034), R.uniform(0.15, 0.5), R.uniform(0.5, 1.3), 3,
              'RK_Grass_Sedge', grass_v((0.42, 0.46, 0.36), (1.05, 1.0, 0.78)), side_twist=R.uniform(-0.5, 0.5))
    return pb


def moss_hummock():
    pb = PB('Moss_Hummock', 971)
    R = pb.R
    blob(pb, (0.0, 0.0, -0.12), (0.62, 0.56, 0.5), 'RK_Moss', sub=1, amp=0.16, squash=0.0,
         fcol=lambda c, n: (lambda k: (k * 1.04, k, k * 0.92))(R.uniform(0.78, 1.0) * lerp(0.7, 1.0, smoothstep(-0.1, 0.35, c.z))))
    for (x, y, nb) in ((0.12, 0.08, 9), (-0.28, -0.15, 6)):
        zc = 0.3 if abs(x) < 0.2 else 0.22
        for i in range(nb):
            a = 2 * PI * i / nb + R.uniform(-0.3, 0.3)
            blade(pb, Vector((x + math.cos(a) * 0.03, y + math.sin(a) * 0.03, zc)), a, R.uniform(0.22, 0.34),
                  0.026, R.uniform(0.2, 0.5), R.uniform(0.5, 1.0), 2, 'RK_Grass_Sedge',
                  grass_v((0.5, 0.52, 0.4), (1.05, 1.0, 0.78)), side_twist=R.uniform(-0.5, 0.5))
    return pb


def lily_pads():
    pb = PB('Lily_Pads', 977)
    R = pb.R
    zc = 0.02
    placed = []
    tries = 0
    while len(placed) < 14 and tries < 400:
        tries += 1
        r = R.uniform(0.14, 0.3)
        a = R.uniform(0, 2 * PI)
        d = R.uniform(0.0, 1.0) ** 0.6 * (1.25 - r)
        c = (math.cos(a) * d, math.sin(a) * d)
        if all(math.hypot(c[0] - q[0], c[1] - q[1]) > (r + q[2]) * 0.92 for q in placed):
            placed.append((c[0], c[1], r))
    for (cx, cy, r) in placed:
        notch = R.uniform(0, 2 * PI)
        n = 12
        verts = [Vector((cx, cy, zc + 0.004))]
        for k in range(n + 1):
            t = notch + 0.22 + (2 * PI - 0.44) * k / n
            verts.append(Vector((cx + math.cos(t) * r, cy + math.sin(t) * r, zc)))
        faces = [(0, 1 + k, 2 + k) for k in range(n)]
        tint = R.choice(((1.0, 1.0, 1.0), (0.9, 1.0, 0.82), (1.05, 0.96, 0.76)))
        pb.add(verts, faces, 'RK_Leaf_Lily', smooth=False,
               fcol=lambda c, nn, tint=tint: mul(tint, R.uniform(0.85, 1.0)))
    for (cx, cy, r) in placed[1:3]:
        c = Vector((cx + r * 0.15, cy - r * 0.1, zc))
        for ring, (n, L, el, off) in enumerate(((8, 0.11, 30, 0.0), (6, 0.08, 62, 0.4))):
            for k in range(n):
                a = 2 * PI * k / n + off
                d = dir_from(a, math.radians(el))
                side = Vector((-math.sin(a), math.cos(a), 0.0)) * 0.035
                b0 = c + Vector((0, 0, 0.005 + 0.01 * ring))
                pb.add([b0 - side * 0.5, b0 + side * 0.5, b0 + d * L + side, b0 + d * L * 1.3, b0 + d * L - side],
                       [(0, 1, 2, 3, 4)], 'RK_Lily_Flower', smooth=False, fcol=rc.const(0.96 - 0.06 * ring))
        blob(pb, c + Vector((0, 0, 0.03)), (0.022, 0.022, 0.018), 'RK_Paint_Yellow', sub=0, amp=0.0, squash=0.0)
    return pb


def fern_clump():
    pb = PB('Fern_Clump', 983)
    R = pb.R
    blob(pb, (0.0, 0.0, -0.04), (0.16, 0.16, 0.1), 'RK_Mud', sub=0, amp=0.1, squash=0.0,
         fcol=rc.jit(R, 0.7, 0.9))
    nf = 11

    def fc(c, n):
        k = R.uniform(0.82, 1.0) * (0.7 + 0.3 * abs(n.z)) * lerp(0.7, 1.05, smoothstep(0.0, 0.8, c.z))
        return (k, k, k * 0.95)
    for f in range(nf):
        az = 2 * PI * f / nf + R.uniform(-0.2, 0.2)
        el = math.radians(R.uniform(40, 68))
        frond(pb, Vector((math.cos(az) * 0.04, math.sin(az) * 0.04, 0.02)), az, el, R.uniform(0.78, 1.02),
              R.uniform(0.13, 0.17), R.uniform(0.25, 0.45), 'RK_Frond_Fern', K=9, fcol=fc, fold=0.3)
    for f in range(3):
        az = 2 * PI * f / 3 + 0.5
        frond(pb, Vector((0, 0, 0.02)), az, math.radians(80), 0.55, 0.09, 0.1, 'RK_Frond_Fern', K=6, fcol=fc, fold=0.35)
    return pb


BUILDERS = {
    'Tree_Spruce_A': tree_spruce_a, 'Tree_Spruce_B': tree_spruce_b, 'Tree_Willow': tree_willow,
    'Tree_Alder': tree_alder, 'Tree_Birch_Swamp': tree_birch_swamp, 'Tree_Snag': tree_snag,
    'Stump_Roots': stump_roots, 'Log_Fallen': log_fallen, 'Reeds_Tall': reeds_tall, 'Sedge_Tuft': sedge_tuft,
    'Moss_Hummock': moss_hummock, 'Lily_Pads': lily_pads, 'Fern_Clump': fern_clump,
}
