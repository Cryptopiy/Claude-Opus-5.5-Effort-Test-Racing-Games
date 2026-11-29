"""Preview sheets of the generated PBR library (assets/textures/pbr): for every set a row with the albedo, the
height, the roughness / AO and a lit 2x2 tiling (to judge the relief and the seams).
usage: python tools/gfx/pbr_preview.py <out_dir> [name ...]"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'assets', 'textures', 'pbr')


def lit(a, nrm, sun=(0.55, -0.45, 0.7)):
    alb = (a[..., :3] / 255.0) ** 2.2
    nx = nrm[..., 0] / 255.0 * 2.0 - 1.0
    ny = nrm[..., 1] / 255.0 * 2.0 - 1.0
    nz = np.sqrt(np.clip(1.0 - nx * nx - ny * ny, 0.0, 1.0))
    rough = nrm[..., 2] / 255.0
    ao = nrm[..., 3] / 255.0
    s = np.array(sun, np.float32)
    s /= np.linalg.norm(s)
    ndl = np.clip(nx * s[0] + ny * s[1] + nz * s[2], 0.0, 1.0)
    hv = s + np.array([0.0, 0.0, 1.0], np.float32)
    hv /= np.linalg.norm(hv)
    ndh = np.clip(nx * hv[0] + ny * hv[1] + nz * hv[2], 0.0, 1.0)
    spec = (1.0 - rough) ** 2 * ndh ** (4.0 + 60.0 * (1.0 - rough)) * 0.35
    col = alb * (ndl[..., None] * 2.6 + 0.35 * ao[..., None]) + spec[..., None]
    col = col / (1.0 + col)
    return (np.clip(col, 0.0, 1.0) ** (1.0 / 2.2) * 255.0).astype(np.uint8)


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(SRC, 'library.json'), encoding='utf-8') as f:
        meta = json.load(f)
    names = sys.argv[2:] or sorted(meta)
    cell = 512
    for name in names:
        pa = os.path.join(SRC, name + '_a.png')
        pn = os.path.join(SRC, name + '_n.png')
        if not (os.path.exists(pa) and os.path.exists(pn)):
            continue
        a = np.asarray(Image.open(pa).convert('RGBA').resize((cell, cell), Image.LANCZOS))
        nrm = np.asarray(Image.open(pn).convert('RGBA').resize((cell, cell), Image.LANCZOS))
        sheet = Image.new('RGB', (cell * 4 + 30, cell + 24), (20, 20, 20))
        sheet.paste(Image.fromarray(a[..., :3]), (0, 24))
        ha = np.dstack([a[..., 3], nrm[..., 2], nrm[..., 3]])
        sheet.paste(Image.fromarray(ha), (cell + 10, 24))
        t = np.tile(lit(a, nrm), (2, 2, 1))
        sheet.paste(Image.fromarray(t).resize((cell, cell), Image.LANCZOS), (cell * 2 + 20, 24))
        # native-resolution crop of the lit view (what the camera sees up close)
        full_a = np.asarray(Image.open(pa).convert('RGBA'))
        full_n = np.asarray(Image.open(pn).convert('RGBA'))
        c = lit(full_a[:cell, :cell], full_n[:cell, :cell])
        sheet.paste(Image.fromarray(c), (cell * 3 + 30, 24))
        m = meta.get(name, {})
        ImageDraw.Draw(sheet).text((4, 4), '%s  %d px  tile %.1f m  mean %s  | albedo | height/rough/ao | lit 2x2 | lit 1:1 crop' % (
            name, m.get('size', 0), m.get('tile_m', 0), m.get('mean')), fill=(230, 230, 230))
        sheet.save(os.path.join(out, name + '.jpg'), quality=88)
    print('[preview] %d sheets -> %s' % (len(names), out))


if __name__ == '__main__':
    main()
