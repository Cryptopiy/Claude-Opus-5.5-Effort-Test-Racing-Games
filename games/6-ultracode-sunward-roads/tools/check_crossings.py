"""Detect unintended at-grade crossings / near-overlaps between baked roads (data/world/roads.json).
Junction ends (child road endpoints snapped to a parent) are excluded.
Usage: python tools/check_crossings.py"""
import json, math
d = json.load(open('data/world/roads.json'))
roads = {}
for r in d['roads']:
    p = r['pos']; n = len(p) // 3
    roads[r['id']] = dict(pts=[(p[i*3], p[i*3+2]) for i in range(n)], loop=r['loop'], j=(bool(r.get('j_start')), bool(r.get('j_end'))), w=r['width'],
                          rally=bool(r.get('rally')))
def seg_int(a, b, c, d):
    def cr(o, p, q): return (p[0]-o[0])*(q[1]-o[1]) - (p[1]-o[1])*(q[0]-o[0])
    d1, d2, d3, d4 = cr(c, d, a), cr(c, d, b), cr(a, b, c), cr(a, b, d)
    return (d1 > 0) != (d2 > 0) and (d3 > 0) != (d4 > 0)
ids = list(roads)
found = []
for i, ra in enumerate(ids):
    A = roads[ra]
    for rb in ids[i+1:]:
        B = roads[rb]
        pa, pb = A['pts'], B['pts']
        # bounding-box prefilter per 20-sample chunk
        for ia in range(0, len(pa) - 1):
            a0, a1 = pa[ia], pa[ia+1]
            for ib in range(0, len(pb) - 1, 1):
                b0, b1 = pb[ib], pb[ib+1]
                if abs(a0[0]-b0[0]) > 40 or abs(a0[1]-b0[1]) > 40:
                    continue
                if seg_int(a0, a1, b0, b1):
                    # ignore crossings within 25 m of a junction end of either road
                    near_end = False
                    for R, idx in ((A, ia), (B, ib)):
                        n = len(R['pts'])
                        if (R['j'][0] and idx * 3 < 25) or (R['j'][1] and (n - idx) * 3 < 25):
                            near_end = True
                    if not near_end:
                        found.append((ra, ia*3, rb, ib*3, (round(a0[0]), round(a0[1]))))
# Murkholm Fen forest tracks cross the stage loop at grade on purpose (Hollin Mill Track over SS3): both roads are
# rally roads, so the crossing is a forest crossroads, not a missing bridge. Listed, but not counted.
crossroads = [f for f in found if roads[f[0]]['rally'] and roads[f[2]]['rally']]
found = [f for f in found if f not in crossroads]
for f in crossroads:
    print("RALLY CROSSROADS %s s=%d  x  %s s=%d  at %s (at grade, intended)" % f)
for f in found:
    print("CROSSING %s s=%d  x  %s s=%d  at %s" % f)
print("total crossings:", len(found))

# --- Water: every road sample that runs through water (the Wend, the Murkholm Fen streams, ponds and lakes) must be a
# bridge (flag 1, timber 32), a tunnel (2) or a declared ford (16), and a ford is wadeable: at most FORD_MAX of water
# over the road (main.gd returns a car to the road below 1 m, rally rivals below 0.5 m).
FLAG_BRIDGE, FLAG_TUNNEL, FLAG_FORD, FLAG_TIMBER = 1, 2, 16, 32
FORD_MAX = 0.4
RIVER_HW = 11.5  # WorldGen.river_channel meets the water level about 11.8 m from the centreline
meta = json.load(open('data/world/world_meta.json'))
polys = []  # (name, [(x, z, level)], half width)
rv = meta.get('river', [])
polys.append(('Wend', [tuple(p) for p in rv], RIVER_HW))
rally = meta.get('rally', {})
for st in rally.get('streams', []):
    q = st['pts']
    polys.append((st['name'], [(q[i], q[i+1], q[i+2]) for i in range(0, len(q) - 2, 3)], st['hw']))
discs = [(lk['name'], lk['pos'][0], lk['pos'][1], lk['radius'], lk['level']) for lk in meta.get('lakes', [])]
discs += [(pd['name'], pd['pos'][0], pd['pos'][1], pd['radius'], pd['level']) for pd in rally.get('ponds', [])]

def water_at(x, z):
    """(name, level) of the water whose surface covers x, z, or None."""
    for name, pts, hw in polys:
        best = None
        for i in range(len(pts) - 1):
            ax, az, ay = pts[i]; bx, bz, by = pts[i+1]
            if abs(ax - x) > 80 and abs(bx - x) > 80:
                continue
            dx, dz = bx - ax, bz - az
            ll = dx*dx + dz*dz
            t = 0.0 if ll < 1e-9 else max(0.0, min(1.0, ((x-ax)*dx + (z-az)*dz) / ll))
            d = math.hypot(ax + dx*t - x, az + dz*t - z)
            if best is None or d < best[0]:
                best = (d, ay + (by - ay) * t)
        if best is not None and best[0] < hw:
            return name, best[1]
    for name, cx, cz, rad, lvl in discs:
        if math.hypot(x - cx, z - cz) < rad:
            return name, lvl
    return None

wet_issues, fords, bridges = [], {}, set()
for r in d['roads']:
    p, fl = r['pos'], r.get('flags', [])
    n = len(p) // 3
    for i in range(n):
        x, y, z = p[i*3], p[i*3+1], p[i*3+2]
        f = fl[i] if i < len(fl) else 0
        w = water_at(x, z)
        if w is None:
            continue
        if f & (FLAG_BRIDGE | FLAG_TIMBER | FLAG_TUNNEL):
            bridges.add((r['id'], w[0]))
            continue
        if y > w[1] + 0.2:
            continue
        if f & FLAG_FORD:
            k = (r['id'], w[0])
            fords[k] = max(fords.get(k, 0.0), w[1] - y)
            continue
        wet_issues.append((r['id'], i * 3, w[0], round(w[1] - y, 2), (round(x), round(z))))
for (rid, wname), depth in sorted(fords.items()):
    print("FORD %s through %s: deepest %.2f m%s" % (rid, wname, depth, "" if depth <= FORD_MAX else "  TOO DEEP (max %.1f)" % FORD_MAX))
for f in wet_issues:
    print("WATER %s s=%d runs through %s %.2f m deep without a bridge or ford flag at %s" % f)
too_deep = sum(1 for v in fords.values() if v > FORD_MAX)
print("fords: %d (too deep %d), bridged water crossings: %d, unflagged water samples: %d" % (len(fords), too_deep, len(bridges), len(wet_issues)))
