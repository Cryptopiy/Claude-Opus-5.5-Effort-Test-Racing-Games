#!/usr/bin/env python3
"""Sunward Roads - procedural PBR texture library (numpy + scipy + Pillow; nothing downloaded).

Writes exactly tileable texture pairs into assets/textures/pbr/:
    <name>_a.png   sRGB albedo in RGB, height in A
    <name>_n.png   linear: R,G = normal x,y (x along +u, y along +v, i.e. down the image), B = roughness, A = AO
plus <name>_a.png.import / <name>_n.png.import (VRAM BC7, mipmaps) and library.json (tile size in metres and mean
linear albedo of every set, read by scripts/world/pbr_library.gd so tinted surfaces keep their authored colour).
Leaf atlases (<name>_leaf.png: sRGB colour + alpha) are written the same way.

All noise is periodic by construction (spectral noise, wrapped lattices), so every texture tiles exactly.

Run from the project root (about 2 minutes), then re-import:
    python tools/make_pbr_library.py [name ...]        # no names = everything
    Godot_console.exe --headless --path . --import
"""
import json
import math
import os
import sys
import time

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'textures', 'pbr')
META = {}


# ------------------------------------------------------------------------------------------------ helpers
def R(seed):
    return np.random.default_rng(seed)


def grid(n):
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    return (x + 0.5) / n, (y + 0.5) / n


def rgb(*c):
    return np.array(c, np.float32) / 255.0


def sstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mixc(c0, c1, t):
    t = np.asarray(t, np.float32)[..., None]
    return np.asarray(c0, np.float32) * (1.0 - t) + np.asarray(c1, np.float32) * t


def norm01(a, lo=0.5, hi=99.5):
    p0, p1 = np.percentile(a, [lo, hi])
    return np.clip((a - p0) / max(p1 - p0, 1e-9), 0.0, 1.0).astype(np.float32)


def fnoise(n, seed, alpha=1.6, lo=1.0, hi=None, aniso=(1.0, 1.0)):
    """Tileable spectral noise 0..1: amplitude ~ f^-alpha above `lo` cycles per tile, cut above `hi`.
    aniso = (ax, ay) > 1 stretches the features along that axis."""
    w = R(seed).standard_normal((n, n)).astype(np.float32)
    fy = (np.fft.fftfreq(n) * n)[:, None] * aniso[1]
    fx = (np.fft.rfftfreq(n) * n)[None, :] * aniso[0]
    f = np.sqrt(fx * fx + fy * fy)
    f[0, 0] = 1.0
    amp = f ** (-alpha) / (1.0 + (lo / f) ** 4)
    if hi:
        amp = amp * np.exp(-(f / hi) ** 2)
    amp[0, 0] = 0.0
    return norm01(np.fft.irfft2(np.fft.rfft2(w) * amp, s=(n, n)))


def gauss(a, sigma):
    return ndimage.gaussian_filter(a, sigma, mode='wrap').astype(np.float32)


def warped(n, seed, amount, lo=2.0, hi=10.0):
    """Tile coordinates (u, v) displaced by smooth periodic noise; amount in tile units."""
    u, v = grid(n)
    return (u + (fnoise(n, seed, 1.5, lo, hi) - 0.5) * 2.0 * amount,
            v + (fnoise(n, seed + 1, 1.5, lo, hi) - 0.5) * 2.0 * amount)


def voronoi(u, v, cells, seed, jitter=0.95, rad=2):
    """Periodic jittered-lattice Voronoi. Returns F1, F2 (cell units) and a random 0..1 id per cell."""
    cx, cy = cells if isinstance(cells, tuple) else (cells, cells)
    r = R(seed)
    px = (0.5 + (r.random((cy, cx)) - 0.5) * jitter).astype(np.float32)
    py = (0.5 + (r.random((cy, cx)) - 0.5) * jitter).astype(np.float32)
    cid = r.random((cy, cx)).astype(np.float32)
    x = u * cx
    y = v * cy
    ix = np.floor(x).astype(np.int64)
    iy = np.floor(y).astype(np.int64)
    fx = (x - ix).astype(np.float32)
    fy = (y - iy).astype(np.float32)
    f1 = np.full(u.shape, 1e9, np.float32)
    f2 = f1.copy()
    idv = np.zeros(u.shape, np.float32)
    for dy in range(-rad, rad + 1):
        for dx in range(-rad, rad + 1):
            jx = (ix + dx) % cx
            jy = (iy + dy) % cy
            vx = dx + px[jy, jx] - fx
            vy = dy + py[jy, jx] - fy
            d = np.sqrt(vx * vx + vy * vy)
            closer = d < f1
            f2 = np.where(closer, f1, np.minimum(f2, d))
            idv = np.where(closer, cid[jy, jx], idv)
            f1 = np.where(closer, d, f1)
    return f1, f2, idv


def cell_hash(ix, iy, seed):
    """Deterministic 0..1 per integer cell (arrays)."""
    h = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 2654435761) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    h = h ^ (h >> 16)
    return (h & 0xFFFFFF).astype(np.float32) / 16777215.0


def normal_from_height(h, strength):
    n = h.shape[0]
    s = strength * n / 1024.0
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * s
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * s
    inv = 1.0 / np.sqrt(dx * dx + dy * dy + 1.0)
    return -dx * inv, -dy * inv


def cavity_ao(h, sigma, k):
    return np.clip(1.0 - k * np.clip(gauss(h, sigma) - h, 0.0, 1.0), 0.0, 1.0)


def to_linear(s):
    return np.where(s <= 0.04045, s / 12.92, ((s + 0.055) / 1.055) ** 2.4)


def u8(a):
    return (np.clip(a, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


IMPORT_TMPL = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://assets/textures/pbr/{file}"

[params]

compress/mode=2
compress/high_quality=true
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=2
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border={fix_alpha}
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""


def write_png(file, arr, fix_alpha=False):
    Image.fromarray(arr, 'RGBA').save(os.path.join(OUT, file), optimize=False, compress_level=6)
    imp = os.path.join(OUT, file + '.import')
    if not os.path.exists(imp):
        # First write only: Godot completes the file (uid, imported path) on --import and keeps these params.
        with open(imp, 'w', newline='\n') as f:
            f.write(IMPORT_TMPL.format(file=file, fix_alpha='true' if fix_alpha else 'false'))


def save(name, tile_m, albedo, h, rough, strength, ao=None, ao_k=2.2, ao_sigma=None):
    """albedo: (n, n, 3) sRGB 0..1; h, rough: (n, n) 0..1; strength: normal strength (resolution independent)."""
    n = h.shape[0]
    h = np.clip(h, 0.0, 1.0).astype(np.float32)
    rough = np.broadcast_to(np.asarray(rough, np.float32), h.shape)
    nx, ny = normal_from_height(h, strength)
    if ao is None:
        ao = cavity_ao(h, ao_sigma or n / 170.0, ao_k)
    write_png(name + '_a.png', np.dstack([u8(albedo), u8(h)]))
    write_png(name + '_n.png', np.dstack([u8(nx * 0.5 + 0.5), u8(ny * 0.5 + 0.5), u8(rough), u8(ao)]))
    lin = to_linear(np.clip(albedo, 0.0, 1.0)).reshape(-1, 3).mean(axis=0)
    META[name] = {
        'size': n, 'tile_m': tile_m,
        'mean': [round(float(x), 4) for x in lin],
        'rough': round(float(np.mean(rough)), 3),
        'height': round(float(np.mean(h)), 3),
    }


# ------------------------------------------------------------------------------------------------ ground
def tex_asphalt(n=2048):
    """3 m tile: coarse aggregate in dark binder, worn stone tops, faint mottling."""
    u, v = grid(n)
    f1, _f2, cid = voronoi(u, v, 320, 11)
    f1b, _f2b, cidb = voronoi(u, v, 610, 12)
    has = (cid > 0.22).astype(np.float32)
    stone = (1.0 - sstep(0.18, 0.6, f1)) * has
    fines = (1.0 - sstep(0.15, 0.6, f1b)) * (0.35 + 0.3 * cidb)
    macro = fnoise(n, 13, 1.6, 1.0, 20.0)
    grain = fnoise(n, 14, 0.4, 80.0)
    h = np.maximum(stone * (0.6 + 0.4 * cid), fines)
    h = 0.18 + 0.62 * h + 0.08 * (grain - 0.5) + 0.14 * (macro - 0.5)
    binder = rgb(52, 52, 55)
    tone = 0.2 + 0.2 * ((cid * 7.31) % 1.0) ** 2             # stone greys
    warm = ((cid * 13.7) % 1.0)[..., None]
    stone_col = tone[..., None] * mixc(rgb(255, 250, 240), rgb(238, 244, 255), warm[..., 0])
    col = mixc(binder, binder * 1.35, fines)
    col = col * (1.0 - stone[..., None]) + stone_col * stone[..., None]
    col *= (0.9 + 0.2 * macro)[..., None] * (0.94 + 0.12 * grain)[..., None]
    rough = 0.9 - 0.2 * stone * sstep(0.5, 1.0, cid) - 0.05 * macro
    save('asphalt', 3.0, col, h, rough, 6.0, ao_k=1.4)


def tex_road_detail(n=1024):
    """Road wear masks, mapped along the road (u across 8 m, v along 8 m): R = cracks, G = tar-sealed seams and
    patch outlines, B = stains / polish, A = large patch id."""
    u, v = grid(n)
    wu, wv = warped(n, 21, 0.035, 2.0, 14.0)
    # Alligator / block cracking from a coarse Voronoi, kept only in a few areas.
    f1, f2, _cid = voronoi(wu, wv, 9, 22, jitter=1.0)
    edge = f2 - f1
    area = sstep(0.52, 0.72, fnoise(n, 23, 1.8, 1.0, 5.0))
    cracks = (1.0 - sstep(0.0, 0.035, edge)) * area
    # Long wandering longitudinal cracks (along v) and a few transverse ones.
    for i, (pos, amp, seed) in enumerate([(0.31, 0.03, 31), (0.72, 0.022, 32)]):
        wob = (fnoise(n, seed, 1.6, 1.0, 9.0, aniso=(1.0, 1.0))[:, n // 2] - 0.5) * 2.0 * amp
        d = np.abs(u - pos - wob[:, None])
        gate = sstep(0.35, 0.6, fnoise(n, seed + 10, 1.8, 1.0, 4.0))
        cracks = np.maximum(cracks, (1.0 - sstep(0.0, 0.0035, d)) * gate)
    for pos, seed in [(0.22, 41), (0.63, 42)]:
        wob = (fnoise(n, seed, 1.6, 1.0, 9.0)[n // 2, :] - 0.5) * 0.04
        d = np.abs(v - pos - wob[None, :])
        gate = sstep(0.45, 0.65, fnoise(n, seed + 10, 1.8, 1.0, 4.0))
        cracks = np.maximum(cracks, (1.0 - sstep(0.0, 0.003, d)) * gate)
    cracks = np.clip(gauss(cracks, 0.6) * 1.5, 0.0, 1.0)
    # Rectangular repair patches with sealed outlines.
    seams = np.zeros((n, n), np.float32)
    patch = np.zeros((n, n), np.float32)
    r = R(24)
    for _ in range(2):
        # Kept clear of the v borders: the shader shows patches per 8 m cell along the road.
        w, hgt = 0.1 + 0.14 * r.random(), 0.14 + 0.25 * r.random()
        cx, cy = r.random(), 0.06 + hgt * 0.5 + (0.88 - hgt) * r.random()
        du = np.abs(((u - cx + 0.5) % 1.0) - 0.5) - w * 0.5
        dv = np.abs(((v - cy + 0.5) % 1.0) - 0.5) - hgt * 0.5
        d = np.maximum(du, dv)
        patch = np.maximum(patch, (d < 0.0) * (0.35 + 0.65 * r.random()))
        seams = np.maximum(seams, 1.0 - sstep(0.0, 0.006, np.abs(d)))
    seams = np.clip(gauss(seams, 0.7) * 1.3, 0.0, 1.0)
    stains = sstep(0.55, 0.85, fnoise(n, 25, 1.9, 1.0, 9.0)) * 0.7
    drips = sstep(0.8, 0.95, fnoise(n, 26, 1.2, 8.0, 40.0, aniso=(1.0, 5.0)))
    stains = np.clip(stains + drips * 0.6, 0.0, 1.0)
    arr = np.dstack([u8(cracks), u8(seams), u8(stains), u8(patch)])
    write_png('road_detail_m.png', arr)
    META['road_detail'] = {'size': n, 'tile_m': 8.0}


def tex_concrete(n=1024):
    """2 m tile: cast concrete with pores, mottling and faint formwork streaks."""
    u, v = grid(n)
    macro = fnoise(n, 61, 1.8, 1.0, 10.0)
    mid = fnoise(n, 62, 1.2, 8.0, 80.0)
    grain = fnoise(n, 63, 0.3, 90.0)
    streak = fnoise(n, 64, 1.4, 2.0, 60.0, aniso=(1.0, 14.0))
    f1, _f2, cid = voronoi(u, v, 90, 65)
    pores = (1.0 - sstep(0.05, 0.16, f1)) * (cid > 0.72)
    h = 0.62 + 0.14 * (mid - 0.5) + 0.07 * (grain - 0.5) + 0.06 * (macro - 0.5) - 0.45 * pores
    base = rgb(168, 165, 158)
    col = base * (0.84 + 0.2 * macro + 0.1 * (mid - 0.5) + 0.07 * (grain - 0.5) + 0.07 * (streak - 0.5))[..., None]
    col = mixc(col, rgb(120, 112, 100), sstep(0.62, 0.9, fnoise(n, 66, 1.9, 1.0, 6.0)) * 0.22)
    col *= (1.0 - 0.45 * pores)[..., None]
    rough = 0.86 - 0.1 * (macro - 0.5) + 0.06 * pores
    save('concrete', 2.0, col, h, rough, 5.0)


def tex_pavement(n=1024):
    """2 m tile: 5 x 5 square concrete pavers (0.4 m), staggered rows, sand joints."""
    u, v = warped(n, 71, 0.0015, 20.0, 60.0)
    rows = 5.0
    row = np.floor(v * rows)
    uu = u * rows + 0.5 * (row % 2)
    col_i = np.floor(uu)
    fu = uu - col_i
    fv = v * rows - row
    d = np.minimum(np.minimum(fu, 1.0 - fu), np.minimum(fv, 1.0 - fv))
    joint = 1.0 - sstep(0.012, 0.03, d)
    bevel = sstep(0.012, 0.07, d)
    idv = cell_hash(col_i % 5, row, 72)
    grain = fnoise(n, 73, 0.3, 80.0)
    mid = fnoise(n, 74, 1.3, 6.0, 60.0)
    macro = fnoise(n, 75, 1.8, 1.0, 8.0)
    h = 0.3 + 0.5 * bevel + 0.07 * (mid - 0.5) + 0.05 * (grain - 0.5) + 0.05 * (idv - 0.5)
    base = rgb(172, 168, 160)
    col = base * (0.82 + 0.16 * idv + 0.12 * (mid - 0.5) + 0.07 * (grain - 0.5) + 0.12 * macro)[..., None]
    col = mixc(col, rgb(96, 88, 74), joint * 0.85)
    col = mixc(col, rgb(84, 100, 58), joint * sstep(0.6, 0.8, macro) * 0.5)        # a little moss in the joints
    rough = 0.84 + 0.1 * joint
    save('pavement', 2.0, col, h, rough, 7.0)


def tex_grass(n=2048):
    """3 m tile: thousands of overlapping blades (short strokes) over dark soil; height = paint order."""
    r = R(81)
    col = Image.new('RGB', (n, n), (38, 46, 20))
    hgt = Image.new('L', (n, n), 0)
    dc = ImageDraw.Draw(col)
    dh = ImageDraw.Draw(hgt)
    clump = fnoise(n, 82, 1.8, 2.0, 14.0)
    dry = fnoise(n, 83, 1.8, 1.0, 7.0)
    count = int(150000 * (n / 2048.0) ** 2)
    k = n / 2048.0
    for i in range(count):
        x, y = r.random() * n, r.random() * n
        c = clump[int(y) % n, int(x) % n]
        t = i / count
        ang = r.random() * math.tau
        ln = (16.0 + 40.0 * r.random() * (0.5 + c)) * k
        bend = (r.random() - 0.5) * 1.1
        x1, y1 = x + math.cos(ang) * ln * 0.55, y + math.sin(ang) * ln * 0.55
        x2, y2 = x1 + math.cos(ang + bend) * ln * 0.45, y1 + math.sin(ang + bend) * ln * 0.45
        g = 0.75 + 0.5 * r.random()
        d = dry[int(y) % n, int(x) % n]
        yel = max(0.0, (d - 0.55) * 1.6) * r.random() + (0.5 if r.random() < 0.035 else 0.0)
        base = (52 + 70 * yel, 92 + 24 * yel, 30 + 8 * yel)
        tip = (86 + 80 * yel, 128 + 20 * yel, 44 + 10 * yel)
        lum = (0.55 + 0.45 * t) * g
        cb = tuple(int(min(255, v * lum * 0.78)) for v in base)
        ct = tuple(int(min(255, v * lum)) for v in tip)
        hb = int(30 + 150 * t)
        ht = int(min(255, hb + 60))
        w = max(1, int(round((2.0 + 1.6 * r.random()) * k)))
        for ox in (-n, 0, n):
            if min(x, x1, x2) + ox > n or max(x, x1, x2) + ox < 0:
                continue
            for oy in (-n, 0, n):
                if min(y, y1, y2) + oy > n or max(y, y1, y2) + oy < 0:
                    continue
                dc.line([(x + ox, y + oy), (x1 + ox, y1 + oy)], fill=cb, width=w)
                dc.line([(x1 + ox, y1 + oy), (x2 + ox, y2 + oy)], fill=ct, width=max(1, w - 1))
                dh.line([(x + ox, y + oy), (x1 + ox, y1 + oy)], fill=hb, width=w)
                dh.line([(x1 + ox, y1 + oy), (x2 + ox, y2 + oy)], fill=ht, width=max(1, w - 1))
    c = np.asarray(col, np.float32) / 255.0
    h = np.asarray(hgt, np.float32) / 255.0
    h = gauss(h, 0.7 * k)
    macro = fnoise(n, 84, 1.7, 1.0, 6.0)
    c = gauss(c[..., 0], 0.5)[..., None] * [1, 0, 0] + gauss(c[..., 1], 0.5)[..., None] * [0, 1, 0] \
        + gauss(c[..., 2], 0.5)[..., None] * [0, 0, 1]
    c *= (0.9 + 0.2 * macro)[..., None]
    rough = 0.9 - 0.12 * h
    save('grass', 3.0, c, h, rough, 5.0, ao_k=2.6)


def tex_field(n=1024):
    """2.5 m tile: tilled soil, clods of several sizes."""
    u, v = warped(n, 91, 0.01, 3.0, 20.0)
    f1, _f2, cid = voronoi(u, v, 26, 92)
    f1b, _f2b, cidb = voronoi(u, v, 75, 93)
    clod = (1.0 - sstep(0.1, 0.75, f1)) * (0.5 + 0.5 * cid)
    small = (1.0 - sstep(0.1, 0.7, f1b)) * (0.4 + 0.6 * cidb)
    grain = fnoise(n, 94, 0.5, 60.0)
    macro = fnoise(n, 95, 1.8, 1.0, 7.0)
    h = 0.2 + 0.45 * clod + 0.22 * small + 0.1 * (grain - 0.5) + 0.1 * (macro - 0.5)
    col = mixc(rgb(78, 56, 38), rgb(128, 98, 68), np.clip(h * 1.1 + 0.25 * (cid - 0.5), 0, 1))
    col *= (0.88 + 0.2 * macro + 0.12 * (grain - 0.5))[..., None]
    straw = sstep(0.86, 0.95, fnoise(n, 96, 0.8, 30.0, 200.0, aniso=(6.0, 1.0)))
    col = mixc(col, rgb(176, 150, 96), straw * 0.5)
    rough = 0.95 - 0.06 * clod
    save('field', 2.5, col, h, rough, 8.0, ao_k=2.8)


def tex_dirt(n=1024):
    """2.5 m tile: packed earth with small stones and dried cracks."""
    u, v = grid(n)
    wu, wv = warped(n, 101, 0.02, 3.0, 16.0)
    f1, f2, _cid = voronoi(wu, wv, 14, 102, jitter=1.0)
    crack = (1.0 - sstep(0.0, 0.05, f2 - f1)) * sstep(0.45, 0.7, fnoise(n, 103, 1.8, 1.0, 5.0))
    f1s, _f2s, cids = voronoi(u, v, 60, 104)
    stone = (1.0 - sstep(0.06 + 0.2 * ((cids * 7.7) % 1.0), 0.14 + 0.3 * ((cids * 7.7) % 1.0), f1s)) * (cids > 0.88)
    mid = fnoise(n, 105, 1.3, 5.0, 60.0)
    grain = fnoise(n, 106, 0.4, 70.0)
    macro = fnoise(n, 107, 1.8, 1.0, 7.0)
    h = 0.5 + 0.2 * (mid - 0.5) + 0.1 * (grain - 0.5) + 0.3 * stone - 0.35 * crack + 0.08 * (macro - 0.5)
    col = mixc(rgb(96, 74, 52), rgb(142, 114, 82), np.clip(mid * 0.7 + macro * 0.5 - 0.1, 0, 1))
    col *= (0.92 + 0.16 * (grain - 0.5))[..., None]
    col = mixc(col, rgb(132, 120, 104) * (0.75 + 0.35 * ((cids * 3.3) % 1.0))[..., None], stone * 0.85)
    col *= (1.0 - 0.5 * crack)[..., None]
    rough = 0.94 - 0.12 * stone
    save('dirt', 2.5, col, h, rough, 7.0)


def tex_gravel(n=1024):
    """2 m tile: crushed stone of mixed sizes."""
    u, v = warped(n, 111, 0.004, 6.0, 30.0)
    f1, f2, cid = voronoi(u, v, 46, 112)
    f1b, f2b, cidb = voronoi(u, v, 110, 113)
    big = sstep(0.03, 0.2, f2 - f1) * (cid > 0.45)
    small = sstep(0.04, 0.22, f2b - f1b)
    dome = np.clip(1.0 - f1 * 1.1, 0.0, 1.0)
    domeb = np.clip(1.0 - f1b * 1.1, 0.0, 1.0)
    grain = fnoise(n, 114, 0.4, 70.0)
    h = np.maximum(big * (0.55 + 0.45 * dome) * (0.7 + 0.3 * cid), small * (0.25 + 0.3 * domeb) * (0.6 + 0.4 * cidb))
    h = 0.08 + 0.85 * h + 0.06 * (grain - 0.5)
    tone_b = 0.42 + 0.3 * ((cid * 5.77) % 1.0)
    tone_s = 0.36 + 0.3 * ((cidb * 3.31) % 1.0)
    hue_b = ((cid * 11.13) % 1.0)
    col_b = tone_b[..., None] * mixc(rgb(255, 244, 226), rgb(232, 238, 255), hue_b)
    col_s = tone_s[..., None] * mixc(rgb(255, 240, 220), rgb(240, 240, 250), ((cidb * 7.9) % 1.0))
    col = mixc(rgb(62, 54, 44), col_s, small)
    col = col * (1.0 - big[..., None]) + col_b * big[..., None]
    col *= (0.93 + 0.14 * (grain - 0.5))[..., None]
    rough = 0.92 - 0.14 * big
    save('gravel', 2.0, col, h, rough, 9.0, ao_k=2.8)


def tex_sand(n=1024):
    """2.5 m tile: fine grains, faint wind ripples, a few shells and pebbles."""
    u, v = grid(n)
    wu, wv = warped(n, 121, 0.018, 2.0, 9.0)
    ripple = 0.5 + 0.5 * np.sin((wv * 22.0 + 0.6 * np.sin(wu * math.tau * 2.0)) * math.tau)
    ripple *= sstep(0.3, 0.7, fnoise(n, 122, 1.8, 1.0, 5.0))
    grain = fnoise(n, 123, 0.25, 110.0)
    mid = fnoise(n, 124, 1.4, 4.0, 50.0)
    macro = fnoise(n, 125, 1.8, 1.0, 6.0)
    f1, _f2, cid = voronoi(u, v, 55, 126)
    peb = (1.0 - sstep(0.08, 0.2, f1)) * (cid > 0.9)
    h = 0.45 + 0.16 * (ripple - 0.5) + 0.12 * (mid - 0.5) + 0.1 * (grain - 0.5) + 0.3 * peb
    col = mixc(rgb(196, 172, 128), rgb(226, 206, 164), np.clip(0.5 + 0.5 * (mid - 0.5) + 0.5 * (macro - 0.5) + 0.2 * (ripple - 0.5), 0, 1))
    col *= (0.94 + 0.14 * (grain - 0.5))[..., None]
    col = mixc(col, mixc(rgb(120, 110, 100), rgb(236, 230, 220), cid * 3.0 % 1.0), peb)
    rough = 0.9 - 0.08 * peb + 0.04 * (grain - 0.5)
    save('sand', 2.5, col, h, rough, 4.5)


def tex_pebbles(n=1024):
    """2 m tile: rounded beach / riverbed pebbles of two sizes bedded in wet sand."""
    u, v = warped(n, 131, 0.006, 5.0, 24.0)
    f1, f2, cid = voronoi(u, v, 26, 132, jitter=0.8)
    f1b, f2b, cidb = voronoi(u, v, 58, 133, jitter=0.8)
    rb = 0.34 + 0.2 * cid
    rs = 0.3 + 0.22 * cidb
    big = sstep(0.03, 0.12, f2 - f1) * (1.0 - sstep(rb - 0.07, rb, f1)) * (cid > 0.25)
    small = sstep(0.03, 0.12, f2b - f1b) * (1.0 - sstep(rs - 0.08, rs, f1b)) * (cidb > 0.3)
    dome = np.sqrt(np.clip(1.0 - (f1 / np.maximum(rb, 1e-3)) ** 2, 0.0, 1.0))
    domeb = np.sqrt(np.clip(1.0 - (f1b / np.maximum(rs, 1e-3)) ** 2, 0.0, 1.0))
    grain = fnoise(n, 134, 0.4, 70.0)
    speck = fnoise(n, 135, 0.8, 30.0, 200.0)
    h = np.maximum(big * (0.45 + 0.55 * dome), small * (0.2 + 0.32 * domeb))
    h = 0.1 + 0.85 * h + 0.05 * (grain - 0.5)
    pal = [rgb(150, 146, 140), rgb(190, 180, 162), rgb(112, 106, 100), rgb(166, 140, 114), rgb(206, 200, 192)]

    def stone_col(c, d):
        k = (c * 4.999).astype(np.int64)
        out = np.zeros(c.shape + (3,), np.float32)
        for i, p in enumerate(pal):
            out[k == i] = p
        return out * (0.72 + 0.2 * ((c * 17.3) % 1.0) + 0.2 * d + 0.16 * (speck - 0.5))[..., None]
    col = np.broadcast_to(rgb(132, 114, 88), (n, n, 3)) * (0.9 + 0.25 * (grain - 0.5))[..., None]
    col = col * (1.0 - small[..., None]) + stone_col(cidb, domeb) * small[..., None]
    col = col * (1.0 - big[..., None]) + stone_col(cid, dome) * big[..., None]
    rough = 0.9 - 0.3 * np.maximum(big, small)
    save('pebbles', 2.0, col, h, rough, 9.0, ao_k=3.0)


def tex_rock(n=2048):
    """4 m tile: weathered grey rock - broad lumps, bedding ledges, sparse fractures, pitting and lichen."""
    wu, wv = warped(n, 141, 0.05, 1.5, 8.0)
    f1, f2, cid = voronoi(wu, wv, (4, 6), 142, jitter=1.0)
    crack = (1.0 - sstep(0.0, 0.03, f2 - f1)) * sstep(0.4, 0.62, fnoise(n, 150, 1.8, 1.0, 5.0))   # fractures in places
    lumps = fnoise(n, 144, 1.7, 2.0, 40.0)
    ridged = (1.0 - np.abs(fnoise(n, 145, 1.4, 4.0, 200.0, aniso=(3.0, 1.0)) * 2.0 - 1.0)) ** 2   # bedding along u
    bumps = fnoise(n, 146, 1.1, 20.0, 500.0)
    grain = fnoise(n, 147, 0.4, 140.0)
    pits = sstep(0.82, 0.95, fnoise(n, 151, 0.9, 30.0, 220.0))
    facet = 0.5 + 0.3 * (cid - 0.5)
    h = (0.5 + 0.36 * (lumps - 0.5) + 0.14 * (facet - 0.5) + 0.22 * (ridged - 0.35) + 0.12 * (bumps - 0.5)
         + 0.04 * (grain - 0.5) - 0.3 * crack - 0.12 * pits)
    macro = fnoise(n, 148, 1.8, 1.0, 6.0)
    col = mixc(rgb(110, 106, 100), rgb(170, 165, 156),
               np.clip(0.5 + 0.9 * (lumps - 0.5) + 0.5 * (bumps - 0.5) + 0.3 * (cid - 0.5) + 0.3 * (ridged - 0.35), 0, 1))
    col = mixc(col, rgb(152, 138, 118), sstep(0.5, 0.8, fnoise(n, 149, 1.8, 1.0, 9.0)) * 0.45)     # warm weathering
    col *= (0.9 + 0.2 * (grain - 0.5))[..., None]
    col *= (1.0 - 0.5 * crack - 0.25 * pits)[..., None]
    lichen = sstep(0.72, 0.85, fnoise(n, 152, 1.2, 6.0, 60.0)) * sstep(0.45, 0.7, macro)
    col = mixc(col, rgb(168, 170, 120), lichen * 0.45)
    rough = 0.88 - 0.08 * (lumps - 0.5) + 0.06 * crack
    save('rock', 4.0, col, h, rough, 10.0, ao_k=2.4)


def tex_sandstone(n=1024):
    """3 m tile: bedded sandstone - thin horizontal strata, pitting, vertical joints. Neutral tan (tinted in use)."""
    u, v = grid(n)
    wu, wv = warped(n, 151, 0.012, 2.0, 9.0)
    beds = 26
    bi = np.floor(wv * beds)
    bf = wv * beds - bi
    bid = cell_hash(np.zeros_like(bi), bi % beds, 152)
    ledge = sstep(0.0, 0.12, bf) * (1.0 - sstep(0.88, 1.0, bf))
    thick = 0.35 + 0.65 * bid
    bumps = fnoise(n, 153, 1.3, 4.0, 300.0)
    grain = fnoise(n, 154, 0.4, 100.0)
    pits = sstep(0.78, 0.92, fnoise(n, 155, 0.9, 20.0, 140.0, aniso=(3.0, 1.0)))
    f1, f2, _cid = voronoi(wu * 1.0, v, (9, 3), 156, jitter=1.0)
    joint = (1.0 - sstep(0.0, 0.03, f2 - f1)) * 0.6
    h = 0.35 + 0.3 * thick * ledge + 0.2 * (bumps - 0.5) + 0.06 * (grain - 0.5) - 0.25 * pits - 0.3 * joint
    col = mixc(rgb(170, 132, 96), rgb(222, 188, 146), np.clip(bid * 0.9 + 0.4 * (bumps - 0.5), 0, 1))
    col = mixc(col, rgb(140, 92, 66), sstep(0.7, 0.95, cell_hash(np.ones_like(bi), bi % beds, 157)) * 0.6)
    col *= (0.92 + 0.14 * (grain - 0.5))[..., None]
    col *= (1.0 - 0.4 * np.maximum(pits, joint) - 0.25 * (1.0 - ledge))[..., None]
    rough = 0.9 + 0.04 * pits
    save('sandstone', 3.0, col, h, rough, 9.0, ao_k=2.4)


def tex_snow(n=1024):
    """3 m tile: soft wind-packed snow with a fine sparkle grain."""
    drift = fnoise(n, 161, 2.0, 1.0, 9.0, aniso=(2.5, 1.0))
    mid = fnoise(n, 162, 1.6, 6.0, 50.0)
    grain = fnoise(n, 163, 0.2, 140.0)
    h = 0.5 + 0.3 * (drift - 0.5) + 0.12 * (mid - 0.5) + 0.06 * (grain - 0.5)
    col = mixc(rgb(214, 224, 240), rgb(246, 248, 252), np.clip(h * 1.2 - 0.1, 0, 1))
    col *= (0.985 + 0.03 * (grain - 0.5))[..., None]
    rough = 0.62 + 0.25 * grain * sstep(0.4, 0.6, mid)
    save('snow', 3.0, col, h, rough, 3.0, ao_k=1.2)


# ------------------------------------------------------------------------------------------------ building
def brick_layout(u, v, rows, cols, seed, mortar=0.045, stagger=0.5, round_k=0.05):
    """Running bond. Returns (inside 0..1 with bevel, mortar mask, per-brick id, fu, fv)."""
    row = np.floor(v * rows)
    uu = u * cols + stagger * (row % 2)
    ci = np.floor(uu)
    fu = uu - ci
    fv = v * rows - row
    aspect = rows / float(cols)                       # brick height / width in tile units
    du = np.minimum(fu, 1.0 - fu) * aspect            # in brick-height units
    dv = np.minimum(fv, 1.0 - fv)
    d = np.minimum(du, dv)
    idv = cell_hash(ci % cols, row % rows, seed)
    return sstep(mortar, mortar + round_k, d), 1.0 - sstep(mortar * 0.6, mortar, d), idv, fu, fv


def tex_brick(n=1024):
    """1.8 m tile: 24 courses of 8 bricks (225 x 75 mm with joint), running bond."""
    u, v = warped(n, 171, 0.0018, 8.0, 50.0)
    inside, mortar, idv, _fu, _fv = brick_layout(u, v, 24, 8, 172, mortar=0.07, round_k=0.09)
    face = fnoise(n, 173, 1.2, 8.0, 200.0)
    grain = fnoise(n, 174, 0.4, 90.0)
    macro = fnoise(n, 175, 1.8, 1.0, 6.0)
    chips = sstep(0.8, 0.92, fnoise(n, 176, 0.9, 20.0, 120.0))
    h = 0.28 + inside * (0.5 + 0.1 * (idv - 0.5) + 0.12 * (face - 0.5) - 0.2 * chips) + 0.08 * (grain - 0.5)
    pal = [rgb(150, 74, 56), rgb(170, 88, 62), rgb(132, 62, 50), rgb(184, 104, 74), rgb(108, 60, 54)]
    k = (idv * 4.999).astype(np.int64)
    col = np.zeros((n, n, 3), np.float32)
    for i, p in enumerate(pal):
        col[k == i] = p
    col *= (0.86 + 0.2 * ((idv * 9.7) % 1.0) + 0.2 * (face - 0.5) + 0.1 * (grain - 0.5))[..., None]
    col *= (1.0 - 0.3 * chips)[..., None]
    mort = rgb(168, 160, 146) * (0.88 + 0.2 * (grain - 0.5) + 0.1 * (face - 0.5))[..., None]
    col = col * inside[..., None] + mort * (1.0 - inside[..., None])
    col *= (0.92 + 0.14 * macro)[..., None]
    rough = 0.86 + 0.08 * (1.0 - inside)
    save('brick', 1.8, col, h, rough, 9.0, ao_k=2.6)


def tex_stone_block(n=1024):
    """2.4 m tile: coursed ashlar - 8 courses (0.3 m) of blocks about 0.6 m long. Neutral grey-beige."""
    u, v = warped(n, 181, 0.003, 5.0, 30.0)
    inside, _mortar, idv, _fu, _fv = brick_layout(u, v, 8, 4, 182, mortar=0.035, stagger=0.37, round_k=0.07)
    face = fnoise(n, 183, 1.3, 5.0, 300.0)
    grain = fnoise(n, 184, 0.4, 90.0)
    macro = fnoise(n, 185, 1.8, 1.0, 6.0)
    pits = sstep(0.8, 0.93, fnoise(n, 186, 0.9, 16.0, 120.0))
    h = 0.25 + inside * (0.5 + 0.16 * (idv - 0.5) + 0.2 * (face - 0.5) - 0.18 * pits) + 0.06 * (grain - 0.5)
    col = mixc(rgb(150, 144, 134), rgb(196, 188, 172), np.clip(idv * 0.8 + 0.5 * (face - 0.5) + 0.1, 0, 1))
    col *= (0.93 + 0.14 * (grain - 0.5))[..., None] * (1.0 - 0.25 * pits)[..., None]
    mort = rgb(120, 114, 104) * (0.9 + 0.2 * (grain - 0.5))[..., None]
    col = col * inside[..., None] + mort * (1.0 - inside[..., None])
    col *= (0.9 + 0.18 * macro)[..., None]
    col = mixc(col, rgb(96, 104, 78), sstep(0.7, 0.9, fnoise(n, 187, 1.8, 1.0, 8.0)) * 0.3)        # damp, mossy areas
    rough = 0.88 + 0.06 * (1.0 - inside)
    save('stone_block', 2.4, col, h, rough, 9.0, ao_k=2.6)


def tex_stone_wall(n=1024):
    """2 m tile: rubble masonry - irregular field stones in recessed mortar."""
    wu, wv = warped(n, 191, 0.012, 3.0, 14.0)
    f1, f2, cid = voronoi(wu, wv, (9, 12), 192, jitter=0.9)
    edge = f2 - f1
    inside = sstep(0.05, 0.2, edge)
    dome = np.clip(1.0 - f1 * 0.9, 0.0, 1.0)
    face = fnoise(n, 193, 1.3, 6.0, 300.0)
    grain = fnoise(n, 194, 0.4, 90.0)
    macro = fnoise(n, 195, 1.8, 1.0, 6.0)
    h = 0.2 + inside * (0.4 + 0.22 * dome + 0.14 * (cid - 0.5) + 0.2 * (face - 0.5)) + 0.06 * (grain - 0.5)
    pal = [rgb(150, 146, 138), rgb(176, 166, 148), rgb(124, 120, 114), rgb(160, 142, 120), rgb(138, 134, 128)]
    k = (cid * 4.999).astype(np.int64)
    col = np.zeros((n, n, 3), np.float32)
    for i, p in enumerate(pal):
        col[k == i] = p
    col *= (0.86 + 0.2 * ((cid * 7.3) % 1.0) + 0.24 * (face - 0.5) + 0.1 * (grain - 0.5))[..., None]
    mort = rgb(112, 104, 92) * (0.9 + 0.2 * (grain - 0.5))[..., None]
    col = col * inside[..., None] + mort * (1.0 - inside[..., None])
    col *= (0.9 + 0.18 * macro)[..., None]
    rough = 0.9
    save('stone_wall', 2.0, col, h, rough, 10.0, ao_k=2.8)


def tex_plaster(n=1024):
    """2.5 m tile: painted render - fine grain, soft mottling, a few hairline cracks. Near-white (tinted in use)."""
    wu, wv = warped(n, 201, 0.03, 2.0, 10.0)
    f1, f2, _cid = voronoi(wu, wv, 5, 202, jitter=1.0)
    crack = (1.0 - sstep(0.0, 0.012, f2 - f1)) * sstep(0.55, 0.75, fnoise(n, 203, 1.8, 1.0, 4.0))
    grain = fnoise(n, 204, 0.5, 50.0)
    mid = fnoise(n, 205, 1.4, 5.0, 60.0)
    macro = fnoise(n, 206, 1.9, 1.0, 6.0)
    streak = fnoise(n, 207, 1.5, 2.0, 50.0, aniso=(1.0, 12.0))
    h = 0.6 + 0.16 * (mid - 0.5) + 0.14 * (grain - 0.5) - 0.4 * crack
    col = rgb(232, 228, 220) * (0.88 + 0.14 * macro + 0.06 * (mid - 0.5) + 0.05 * (grain - 0.5) + 0.07 * (streak - 0.5))[..., None]
    col = mixc(col, rgb(150, 142, 128), sstep(0.6, 0.9, fnoise(n, 208, 1.9, 1.0, 5.0)) * 0.16)
    col *= (1.0 - 0.45 * crack)[..., None]
    rough = 0.9 - 0.05 * (macro - 0.5)
    save('plaster', 2.5, col, h, rough, 4.5, ao_k=1.6)


def tex_stucco(n=1024):
    """2 m tile: roughcast render - coarse lumpy surface. Near-white (tinted in use)."""
    u, v = grid(n)
    f1, _f2, cid = voronoi(u, v, 120, 211)
    lump = (1.0 - sstep(0.1, 0.7, f1)) * (0.4 + 0.6 * cid)
    mid = fnoise(n, 212, 1.2, 10.0, 120.0)
    grain = fnoise(n, 213, 0.4, 100.0)
    macro = fnoise(n, 214, 1.9, 1.0, 6.0)
    h = 0.3 + 0.45 * lump + 0.2 * (mid - 0.5) + 0.06 * (grain - 0.5)
    col = rgb(230, 226, 216) * (0.84 + 0.12 * macro + 0.12 * lump + 0.06 * (mid - 0.5))[..., None]
    col = mixc(col, rgb(150, 140, 124), sstep(0.62, 0.9, fnoise(n, 215, 1.9, 1.0, 5.0)) * 0.18)
    rough = 0.93
    save('stucco', 2.0, col, h, rough, 9.0, ao_k=2.2)


def tex_roof_tile(n=1024):
    """2 m tile: clay barrel tiles, 9 columns x 6 overlapping courses; v runs down the slope."""
    u, v = grid(n)
    cols_n, rows_n = 9, 6
    row = np.floor(v * rows_n)
    fv = v * rows_n - row
    cu = u * cols_n
    ci = np.floor(cu)
    fu = cu - ci
    idv = cell_hash(ci % cols_n, row % rows_n, 221)
    # Half-round covers: a cosine roll across each column with a narrow dark channel between the rolls.
    prof = (0.5 + 0.5 * np.cos((fu - 0.5) * 2.0 * math.pi)) ** 0.75
    # Along the slope each course thickens towards its lower edge, where it overlaps the next one.
    lap = fv ** 1.5
    face = fnoise(n, 222, 1.3, 6.0, 200.0)
    grain = fnoise(n, 223, 0.4, 90.0)
    macro = fnoise(n, 224, 1.8, 1.0, 6.0)
    h = 0.08 + 0.5 * prof + 0.26 * lap * (0.4 + 0.6 * prof) + 0.05 * (idv - 0.5) + 0.06 * (face - 0.5) + 0.04 * (grain - 0.5)
    pal = [rgb(178, 92, 60), rgb(194, 106, 68), rgb(162, 82, 56), rgb(200, 120, 82), rgb(150, 80, 60)]
    k = (idv * 4.999).astype(np.int64)
    col = np.zeros((n, n, 3), np.float32)
    for i, p in enumerate(pal):
        col[k == i] = p
    col *= (0.88 + 0.16 * ((idv * 9.1) % 1.0) + 0.2 * (face - 0.5) + 0.08 * (grain - 0.5))[..., None]
    shade = sstep(0.0, 0.09, fv) * (0.5 + 0.5 * sstep(0.02, 0.4, prof))
    col *= (0.45 + 0.55 * shade)[..., None]
    col = mixc(col, rgb(92, 84, 70), sstep(0.6, 0.88, macro) * 0.35 * (1.0 - prof))               # dirt and lichen in the channels
    rough = 0.82 + 0.1 * (1.0 - prof)
    save('roof_tile', 2.0, col, h, rough, 11.0, ao_k=2.6, ao_sigma=n / 110.0)


def tex_roof_slate(n=1024):
    """2 m tile: slates / shingles, 8 columns x 10 staggered courses; v runs down the slope. Neutral grey."""
    u, v = warped(n, 231, 0.0012, 10.0, 60.0)
    cols_n, rows_n = 8, 10
    row = np.floor(v * rows_n)
    fv = v * rows_n - row
    cu = u * cols_n + 0.5 * (row % 2)
    ci = np.floor(cu)
    fu = cu - ci
    idv = cell_hash(ci % cols_n, row % rows_n, 232)
    gap = 1.0 - sstep(0.0, 0.035, np.minimum(fu, 1.0 - fu))
    lap = fv ** 1.5
    face = fnoise(n, 233, 1.2, 4.0, 200.0, aniso=(1.0, 3.0))
    grain = fnoise(n, 234, 0.4, 90.0)
    macro = fnoise(n, 235, 1.8, 1.0, 6.0)
    h = 0.2 + 0.45 * lap + 0.1 * (idv - 0.5) + 0.1 * (face - 0.5) + 0.04 * (grain - 0.5) - 0.25 * gap
    col = mixc(rgb(96, 100, 110), rgb(150, 152, 158), np.clip(idv * 0.9 + 0.4 * (face - 0.5), 0, 1))
    col *= (0.92 + 0.12 * (grain - 0.5))[..., None]
    col *= (0.55 + 0.45 * sstep(0.0, 0.12, fv))[..., None] * (1.0 - 0.45 * gap)[..., None]
    col = mixc(col, rgb(108, 112, 84), sstep(0.66, 0.9, macro) * 0.28)
    rough = 0.72 + 0.14 * face
    save('roof_slate', 2.0, col, h, rough, 9.0, ao_k=2.4, ao_sigma=n / 130.0)


def tex_wood_planks(n=1024):
    """2 m tile: 10 vertical boards (0.2 m), sawn grain, knots, dark gaps. Neutral mid brown (tinted in use)."""
    u, v = grid(n)
    boards = 10
    bu = u * boards
    bi = np.floor(bu)
    fu = bu - bi
    bid = cell_hash(bi % boards, np.zeros_like(bi), 241)
    off = cell_hash(bi % boards, np.ones_like(bi), 242)
    # Grain: noise stretched along v, shifted per board so neighbouring boards never match.
    g_src = fnoise(n, 243, 1.0, 6.0, 260.0, aniso=(1.0, 22.0))
    g2_src = fnoise(n, 244, 1.5, 2.0, 40.0, aniso=(1.0, 10.0))
    ys = ((v + off) * n).astype(np.int64) % n
    xs = np.broadcast_to(np.arange(n)[None, :], (n, n))
    grain = g_src[ys, xs]
    wave = g2_src[ys, xs]
    gap = 1.0 - sstep(0.0, 0.045, np.minimum(fu, 1.0 - fu))
    r = R(245)
    knot = np.zeros((n, n), np.float32)
    for _ in range(9):
        kx, ky, kr = r.random(), r.random(), 0.006 + 0.008 * r.random()
        d = np.sqrt((((u - kx + 0.5) % 1.0) - 0.5) ** 2 + ((((v - ky + 0.5) % 1.0) - 0.5) * 0.45) ** 2)
        knot = np.maximum(knot, 1.0 - sstep(kr * 0.5, kr * 2.2, d))
    fine = fnoise(n, 246, 0.4, 100.0)
    h = 0.55 + 0.2 * (grain - 0.5) + 0.1 * (wave - 0.5) + 0.05 * (fine - 0.5) + 0.06 * (bid - 0.5) - 0.5 * gap - 0.12 * knot
    col = mixc(rgb(118, 88, 60), rgb(176, 140, 100), np.clip(0.45 + 0.9 * (grain - 0.5) + 0.5 * (wave - 0.5) + 0.5 * (bid - 0.5), 0, 1))
    col = mixc(col, rgb(70, 48, 34), knot * 0.8)
    col *= (0.95 + 0.1 * (fine - 0.5))[..., None] * (1.0 - 0.7 * gap)[..., None]
    rough = 0.8 + 0.1 * grain
    save('wood_planks', 2.0, col, h, rough, 7.0, ao_k=2.2)


def tex_metal_corrugated(n=1024):
    """2 m tile: corrugated sheet, 26 waves across, sheet laps every metre, light weathering. Neutral light grey."""
    u, v = grid(n)
    wave = 0.5 + 0.5 * np.cos(u * 26.0 * math.tau)
    lapv = (v * 2.0) % 1.0
    lap = sstep(0.0, 0.012, lapv) * 1.0
    seam = 1.0 - sstep(0.0, 0.02, np.minimum(lapv, 1.0 - lapv))
    spangle = voronoi(u, v, 40, 251)[2]
    grain = fnoise(n, 252, 0.5, 60.0)
    macro = fnoise(n, 253, 1.8, 1.0, 6.0)
    streak = sstep(0.55, 0.9, fnoise(n, 254, 1.3, 3.0, 80.0, aniso=(1.0, 16.0)))
    h = 0.2 + 0.6 * wave + 0.08 * (1.0 - lap) + 0.03 * (grain - 0.5)
    col = rgb(186, 190, 194) * (0.84 + 0.1 * spangle + 0.1 * macro + 0.05 * (grain - 0.5))[..., None]
    rust = streak * sstep(0.5, 0.8, macro) * 0.5 + seam * 0.25 * sstep(0.4, 0.7, fnoise(n, 255, 1.6, 2.0, 20.0))
    col = mixc(col, rgb(132, 84, 52), np.clip(rust, 0, 1))
    col *= (1.0 - 0.25 * seam)[..., None]
    rough = 0.45 + 0.4 * np.clip(rust * 1.5, 0, 1) + 0.1 * (spangle - 0.5)
    save('metal_corrugated', 2.0, col, h, rough, 8.0, ao_k=1.4, ao_sigma=n / 100.0)


def tex_metal_painted(n=1024):
    """2 m tile: painted / galvanised sheet metal - faint orange peel, scratches, a few chips. Neutral light grey."""
    u, v = grid(n)
    peel = fnoise(n, 261, 1.0, 30.0, 160.0)
    macro = fnoise(n, 262, 1.9, 1.0, 6.0)
    grain = fnoise(n, 263, 0.4, 100.0)
    img = Image.new('L', (n, n), 0)
    d = ImageDraw.Draw(img)
    r = R(264)
    for _ in range(140):
        x, y = r.random() * n, r.random() * n
        a = r.random() * math.tau
        ln = (20 + 160 * r.random() ** 2) * n / 1024.0
        x1, y1 = x + math.cos(a) * ln, y + math.sin(a) * ln
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                d.line([(x + ox, y + oy), (x1 + ox, y1 + oy)], fill=int(90 + 165 * r.random()), width=1)
    scratch = gauss(np.asarray(img, np.float32) / 255.0, 0.6)
    chips = sstep(0.86, 0.93, fnoise(n, 265, 1.1, 10.0, 90.0)) * sstep(0.5, 0.75, macro)
    h = 0.6 + 0.05 * (peel - 0.5) - 0.2 * scratch - 0.3 * chips
    col = rgb(206, 208, 210) * (0.9 + 0.08 * macro + 0.03 * (grain - 0.5))[..., None]
    col = mixc(col, rgb(236, 236, 236), scratch * 0.5)
    col = mixc(col, rgb(122, 82, 56), chips * 0.85)
    rough = 0.42 + 0.14 * (macro - 0.5) + 0.3 * chips + 0.2 * scratch
    save('metal_painted', 2.0, col, h, rough, 3.0, ao_k=1.0)


def tex_metal_rust(n=1024):
    """2 m tile: heavily rusted steel - pitted orange / brown scale with darker flakes."""
    wu, wv = warped(n, 271, 0.02, 2.0, 12.0)
    a = fnoise(n, 272, 1.4, 2.0, 200.0)
    b = fnoise(n, 273, 1.0, 12.0, 300.0)
    f1, f2, cid = voronoi(wu, wv, 34, 274, jitter=1.0)
    flake = sstep(0.02, 0.1, f2 - f1) * (cid > 0.5)
    grain = fnoise(n, 275, 0.4, 100.0)
    h = 0.4 + 0.25 * (a - 0.5) + 0.2 * (b - 0.5) + 0.14 * flake + 0.06 * (grain - 0.5)
    col = mixc(rgb(92, 52, 34), rgb(176, 96, 48), np.clip(a * 0.8 + 0.5 * (b - 0.5) + 0.1, 0, 1))
    col = mixc(col, rgb(62, 44, 38), flake * 0.55 * (cid > 0.75))
    col = mixc(col, rgb(206, 132, 62), sstep(0.7, 0.9, b) * 0.4)
    col *= (0.92 + 0.16 * (grain - 0.5))[..., None]
    rough = 0.9 - 0.1 * flake
    save('metal_rust', 2.0, col, h, rough, 8.0, ao_k=2.2)


# ------------------------------------------------------------------------------------------------ nature
def tex_bark_oak(n=1024):
    """1.5 m tile (around the trunk x up): deep interlaced vertical furrows."""
    wu, wv = warped(n, 281, 0.02, 2.0, 12.0)
    f1, f2, cid = voronoi(wu, wv, (22, 5), 282, jitter=1.0)
    ridge = sstep(0.03, 0.32, f2 - f1)
    fibre = fnoise(n, 283, 1.0, 8.0, 300.0, aniso=(1.0, 9.0))
    grain = fnoise(n, 284, 0.4, 100.0)
    macro = fnoise(n, 285, 1.8, 1.0, 6.0)
    h = 0.12 + 0.6 * ridge * (0.75 + 0.25 * cid) + 0.16 * (fibre - 0.5) + 0.05 * (grain - 0.5)
    col = mixc(rgb(58, 46, 36), rgb(128, 108, 88), np.clip(ridge * 0.8 + 0.4 * (fibre - 0.5) + 0.2 * (cid - 0.5), 0, 1))
    col *= (0.9 + 0.2 * macro)[..., None] * (0.94 + 0.12 * (grain - 0.5))[..., None]
    col = mixc(col, rgb(110, 124, 84), sstep(0.68, 0.9, macro) * ridge * 0.35)                     # moss / lichen
    rough = 0.92
    save('bark_oak', 1.5, col, h, rough, 11.0, ao_k=3.0)


def tex_bark_pine(n=1024):
    """1.5 m tile: flaky reddish plates separated by dark fissures."""
    wu, wv = warped(n, 291, 0.015, 2.0, 12.0)
    f1, f2, cid = voronoi(wu, wv, (11, 5), 292, jitter=1.0)
    plate = sstep(0.04, 0.2, f2 - f1)
    f1b, f2b, cidb = voronoi(wu, wv, (30, 12), 293, jitter=1.0)
    flake = sstep(0.02, 0.14, f2b - f1b)
    fibre = fnoise(n, 294, 1.0, 8.0, 300.0, aniso=(1.0, 6.0))
    grain = fnoise(n, 295, 0.4, 100.0)
    h = 0.1 + plate * (0.5 + 0.2 * (cid - 0.5) + 0.12 * flake * (cidb - 0.3)) + 0.12 * (fibre - 0.5) + 0.05 * (grain - 0.5)
    col = mixc(rgb(112, 74, 54), rgb(176, 124, 92), np.clip(cid * 0.6 + cidb * 0.4 + 0.4 * (fibre - 0.5), 0, 1))
    col = mixc(rgb(44, 34, 30), col, plate * (0.75 + 0.25 * flake))
    col *= (0.94 + 0.12 * (grain - 0.5))[..., None]
    rough = 0.9
    save('bark_pine', 1.5, col, h, rough, 11.0, ao_k=3.0)


def tex_bark_birch(n=1024):
    """1.5 m tile: white papery bark with dark lenticels and rough black scars."""
    u, v = grid(n)
    wu, wv = warped(n, 301, 0.02, 2.0, 10.0)
    macro = fnoise(n, 302, 1.8, 1.0, 6.0)
    band = fnoise(n, 303, 1.2, 3.0, 120.0, aniso=(9.0, 1.0))
    grain = fnoise(n, 304, 0.4, 100.0)
    f1, _f2, cid = voronoi(wu * 1.0, wv, (7, 40), 305, jitter=1.0)
    lent = (1.0 - sstep(0.12, 0.3, f1)) * (cid > 0.55)
    scar_n = fnoise(n, 306, 1.6, 2.0, 14.0, aniso=(1.6, 1.0))
    scar = sstep(0.74, 0.86, scar_n)
    h = 0.6 + 0.1 * (band - 0.5) + 0.04 * (grain - 0.5) - 0.2 * lent - 0.35 * scar + 0.3 * scar * fnoise(n, 307, 1.0, 20.0, 200.0)
    col = mixc(rgb(206, 202, 190), rgb(240, 238, 230), np.clip(0.5 + 0.9 * (band - 0.5) + 0.4 * (macro - 0.5), 0, 1))
    col = mixc(col, rgb(196, 170, 140), sstep(0.6, 0.85, fnoise(n, 308, 1.8, 1.0, 8.0)) * 0.35)
    col = mixc(col, rgb(70, 62, 54), lent * 0.85)
    col = mixc(col, rgb(40, 36, 32), scar)
    col *= (0.96 + 0.08 * (grain - 0.5))[..., None]
    rough = 0.72 + 0.2 * scar
    save('bark_birch', 1.5, col, h, rough, 6.0, ao_k=2.0)


# ------------------------------------------------------------------------------------------------ leaf atlases
def _leaf_poly(cx, cy, ang, ln, wd, pts=9):
    """Pointed oval leaf outline (list of xy)."""
    out = []
    ca, sa = math.cos(ang), math.sin(ang)
    for side in (1.0, -1.0):
        rng_i = range(pts + 1) if side > 0 else range(pts - 1, 0, -1)
        for i in rng_i:
            t = i / pts
            w = wd * 0.5 * math.sin(math.pi * t ** 0.85) * side
            x, y = t * ln, w
            out.append((cx + x * ca - y * sa, cy + x * sa + y * ca))
    return out


def _finish_atlas(name, col_img, a_img, n, ss, meta_extra):
    col = np.asarray(col_img.resize((n, n), Image.LANCZOS), np.float32) / 255.0
    a = np.asarray(a_img.resize((n, n), Image.LANCZOS), np.float32) / 255.0
    # Bleed the colour outwards under the transparent pixels so mipmaps never pick up a dark fringe.
    mask = a > 0.5
    idx = ndimage.distance_transform_edt(~mask, return_distances=False, return_indices=True)
    col = col[idx[0], idx[1]]
    write_png(name + '_leaf.png', np.dstack([u8(col), u8(a)]))
    lin = (to_linear(col) * a[..., None]).reshape(-1, 3).sum(axis=0) / max(float(a.sum()), 1.0)
    META[name] = dict({'size': n, 'mean': [round(float(x), 4) for x in lin], 'coverage': round(float(a.mean()), 3)}, **meta_extra)


def tex_leaves_broad(n=1024):
    """2 x 2 atlas of broadleaf sprays: a twig with side shoots and 60-80 leaves filling the cell.
    Alpha = leaf mask x a per-leaf "persistence" (0.62-1.0): raising the alpha-scissor threshold above 0.5 drops
    leaves one by one, which is how the cards thin out with distance (foliage_cards.gdshader)."""
    ss = 2
    N = n * ss
    col = Image.new('RGB', (N, N), (58, 86, 34))
    a = Image.new('L', (N, N), 0)
    dc, da = ImageDraw.Draw(col), ImageDraw.Draw(a)
    r = R(311)
    cell = N // 2
    for cy_i in range(2):
        for cx_i in range(2):
            ox, oy = cx_i * cell, cy_i * cell
            m = cell * 0.035

            def inside(x, y):
                return ox + m < x < ox + cell - m and oy + m < y < oy + cell - m

            # twigs: (points, width); the main stem rises from the bottom centre, side shoots fan out of it
            stem = []
            x, y = ox + cell * (0.5 + (r.random() - 0.5) * 0.08), oy + cell * 0.95
            ang = -math.pi * 0.5 + (r.random() - 0.5) * 0.2
            steps = 26
            for i in range(steps + 1):
                stem.append((x, y, ang))
                ang += (r.random() - 0.5) * 0.12
                x += math.cos(ang) * cell * 0.82 / steps
                y += math.sin(ang) * cell * 0.82 / steps
            twigs = [(stem, 1.0)]
            side = 1.0 if r.random() < 0.5 else -1.0
            for t in (0.16, 0.28, 0.4, 0.52, 0.64, 0.76, 0.86):
                bx, by, ba = stem[int(t * steps)]
                ang = ba + side * (0.75 + 0.45 * r.random())
                ln = cell * (0.46 - 0.3 * t) * (0.8 + 0.4 * r.random())
                pts = []
                sx, sy = bx, by
                k = max(4, int(ln / (cell * 0.03)))
                for i in range(k + 1):
                    pts.append((sx, sy, ang))
                    ang -= side * 0.035
                    sx += math.cos(ang) * ln / k
                    sy += math.sin(ang) * ln / k
                twigs.append((pts, 0.6))
                side = -side
            leaves = []
            for pts, wk in twigs:
                lside = 1.0
                step = max(1, int(len(pts) * 0.085 / max(wk, 0.6)))
                for i in range(1 if wk < 1.0 else 3, len(pts), step):
                    bx, by, ba = pts[i]
                    for _ in range(2):
                        ang = ba + lside * (0.55 + 0.6 * r.random())
                        ln = cell * (0.105 + 0.045 * r.random())
                        wd = ln * (0.5 + 0.14 * r.random())
                        lside = -lside
                        ex, ey = bx + math.cos(ang) * ln, by + math.sin(ang) * ln
                        qx, qy = bx + math.cos(ang) * ln * 0.5, by + math.sin(ang) * ln * 0.5
                        px_, py_ = -math.sin(ang) * wd * 0.5, math.cos(ang) * wd * 0.5
                        if inside(ex, ey) and inside(qx + px_, qy + py_) and inside(qx - px_, qy - py_):
                            leaves.append((r.random(), bx, by, ang, ln, wd))
                # terminal leaf
                bx, by, ba = pts[-1]
                ln = cell * 0.13
                if inside(bx + math.cos(ba) * ln, by + math.sin(ba) * ln):
                    leaves.append((1.0, bx, by, ba, ln, ln * 0.55))
            # loose filler leaves between the shoots (they sit under everything else)
            for _ in range(22):
                bx, by = ox + cell * (0.12 + 0.76 * r.random()), oy + cell * (0.1 + 0.72 * r.random())
                ang = r.random() * math.tau
                ln = cell * (0.1 + 0.04 * r.random())
                ex, ey = bx + math.cos(ang) * ln, by + math.sin(ang) * ln
                if inside(ex, ey) and inside(bx, by):
                    leaves.append((-r.random(), bx, by, ang, ln, ln * 0.55))
            for pts, wk in twigs:
                w = max(2, int(cell * 0.011 * wk))
                xy = [(p[0], p[1]) for p in pts]
                dc.line(xy, fill=(74, 58, 38), width=w)
                da.line(xy, fill=150, width=w)
            leaves.sort(key=lambda t: t[0])                   # filler first, then random stacking
            for k, (order, bx, by, ang, ln, wd) in enumerate(leaves):
                depth = k / max(1, len(leaves) - 1)
                g = 0.6 + 0.4 * depth + (r.random() - 0.5) * 0.14
                yel = r.random() ** 3 * 0.55
                c = (int((66 + 62 * yel) * g), int((120 + 12 * yel) * g), int((40 + 6 * yel) * g))
                poly = _leaf_poly(bx, by, ang, ln, wd)
                keep = int(255 * (0.62 + 0.38 * r.random()))
                dc.polygon(poly, fill=c)
                da.polygon(poly, fill=keep)
                # lighter half for a folded look, a darker base and the midrib
                half = _leaf_poly(bx, by, ang, ln, wd * 0.5)
                dc.polygon(half[:len(half) // 2 + 1] + [(bx, by)], fill=tuple(min(255, int(v * 1.14)) for v in c))
                base = _leaf_poly(bx, by, ang, ln * 0.4, wd * 0.62)
                dc.polygon(base, fill=tuple(int(v * 0.86) for v in c))
                ex, ey = bx + math.cos(ang) * ln * 0.96, by + math.sin(ang) * ln * 0.96
                dc.line([(bx, by), (ex, ey)], fill=tuple(int(v * 0.7) for v in c), width=max(1, ss))
    _finish_atlas('leaves_broad', col, a, n, ss, {'cells': 2})


def tex_leaves_needle(n=1024):
    """2 x 2 atlas of conifer sprays: a drooping twig with dense needles on both sides, tip at the cell bottom."""
    ss = 2
    N = n * ss
    col = Image.new('RGB', (N, N), (36, 62, 38))
    a = Image.new('L', (N, N), 0)
    dc, da = ImageDraw.Draw(col), ImageDraw.Draw(a)
    r = R(321)
    cell = N // 2
    for cy_i in range(2):
        for cx_i in range(2):
            ox, oy = cx_i * cell, cy_i * cell
            twigs = [(ox + cell * 0.5, oy + cell * 0.04, math.pi * 0.5, cell * 0.9, 1.0)]
            # side twigs
            for s in (-1.0, 1.0):
                for t in (0.18, 0.4, 0.62):
                    tt = t + (r.random() - 0.5) * 0.1
                    twigs.append((ox + cell * 0.5, oy + cell * (0.04 + 0.9 * tt), math.pi * 0.5 - s * (0.75 + 0.3 * r.random()),
                                  cell * (0.42 - 0.3 * tt) * (0.8 + 0.4 * r.random()), 0.8))
            for (tx, ty, ang, ln, wk) in twigs:
                steps = int(ln / (cell * 0.012))
                px, py = tx, ty
                for i in range(steps):
                    t = i / max(1, steps - 1)
                    a2 = ang + (0.25 * (t - 0.5) if wk == 1.0 else 0.0)
                    px2, py2 = px + math.cos(a2) * ln / steps, py + math.sin(a2) * ln / steps
                    m = cell * 0.02
                    for s in (-1.0, 1.0):
                        na = a2 + s * (1.0 + 0.35 * r.random()) - 0.25 * s
                        nl = cell * (0.075 + 0.035 * r.random()) * (1.0 - 0.55 * t) * wk
                        ex, ey = px + math.cos(na) * nl, py + math.sin(na) * nl
                        ex = min(max(ex, ox + m), ox + cell - m)
                        ey = min(max(ey, oy + m), oy + cell - m)
                        g = 0.7 + 0.45 * r.random()
                        c = (int(44 * g), int(92 * g), int(52 * g))
                        w = max(2, int(cell * 0.011))
                        dc.line([(px, py), (ex, ey)], fill=c, width=w)
                        da.line([(px, py), (ex, ey)], fill=255, width=w)
                    wst = max(2, int(cell * 0.014 * (1.0 - 0.6 * t)))
                    dc.line([(px, py), (px2, py2)], fill=(78, 58, 40), width=wst)
                    da.line([(px, py), (px2, py2)], fill=255, width=wst)
                    px, py = px2, py2
    _finish_atlas('leaves_needle', col, a, n, ss, {'cells': 2})


# ------------------------------------------------------------------------------------------------ main
ALL = {
    'asphalt': tex_asphalt, 'road_detail': tex_road_detail, 'concrete': tex_concrete, 'pavement': tex_pavement,
    'grass': tex_grass, 'field': tex_field, 'dirt': tex_dirt, 'gravel': tex_gravel, 'sand': tex_sand,
    'pebbles': tex_pebbles, 'rock': tex_rock, 'sandstone': tex_sandstone, 'snow': tex_snow,
    'brick': tex_brick, 'stone_block': tex_stone_block, 'stone_wall': tex_stone_wall, 'plaster': tex_plaster,
    'stucco': tex_stucco, 'roof_tile': tex_roof_tile, 'roof_slate': tex_roof_slate, 'wood_planks': tex_wood_planks,
    'metal_corrugated': tex_metal_corrugated, 'metal_painted': tex_metal_painted, 'metal_rust': tex_metal_rust,
    'bark_oak': tex_bark_oak, 'bark_pine': tex_bark_pine, 'bark_birch': tex_bark_birch,
    'leaves_broad': tex_leaves_broad, 'leaves_needle': tex_leaves_needle,
}


def main():
    os.makedirs(OUT, exist_ok=True)
    names = [a for a in sys.argv[1:] if not a.startswith('-')] or list(ALL)
    meta_path = os.path.join(OUT, 'library.json')
    if os.path.exists(meta_path):
        with open(meta_path, encoding='utf-8') as f:
            META.update(json.load(f))
    t0 = time.time()
    for name in names:
        if name not in ALL:
            print('[pbr] unknown texture', name)
            continue
        t1 = time.time()
        ALL[name]()
        print('[pbr] %-18s %.1f s' % (name, time.time() - t1), flush=True)
        with open(meta_path, 'w', encoding='utf-8', newline='\n') as f:
            json.dump(dict(sorted(META.items())), f, indent=1)
            f.write('\n')
    print('[pbr] CHECK_OK %d textures in %.1f s -> %s' % (len(names), time.time() - t0, OUT))


if __name__ == '__main__':
    main()
