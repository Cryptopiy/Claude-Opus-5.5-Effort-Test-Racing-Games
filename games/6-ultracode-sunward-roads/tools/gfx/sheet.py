#!/usr/bin/env python3
"""Contact sheets and side-by-side pairs from QA screenshots (graphics task helper).

  python tools/gfx/sheet.py sheet <out.jpg> <cols> <cell_width> <png|glob>...
  python tools/gfx/sheet.py pair  <out.png|jpg> <before.png> <after.png> [label]
  python tools/gfx/sheet.py crop  <out.jpg> <in.png> <x> <y> <w> <h> [scale]
"""
import glob
import os
import sys

from PIL import Image, ImageDraw, ImageFont


def font(size):
    try:
        return ImageFont.truetype("arial.ttf", size)
    except OSError:
        return ImageFont.load_default()


def label(img, text, size=18):
    d = ImageDraw.Draw(img)
    f = font(size)
    box = d.textbbox((0, 0), text, font=f)
    d.rectangle((0, 0, box[2] + 12, box[3] + 10), fill=(0, 0, 0))
    d.text((6, 4), text, fill=(255, 255, 255), font=f)


def sheet(out, cols, cw, patterns):
    files = []
    for p in patterns:
        g = sorted(glob.glob(p))
        files += g if g else ([p] if os.path.exists(p) else [])
    if not files:
        sys.exit("no input files")
    cells = []
    for f in files:
        im = Image.open(f).convert("RGB")
        ch = round(im.height * cw / im.width)
        im = im.resize((cw, ch), Image.LANCZOS)
        label(im, os.path.splitext(os.path.basename(f))[0], 14)
        cells.append(im)
    ch = max(c.height for c in cells)
    rows = (len(cells) + cols - 1) // cols
    canvas = Image.new("RGB", (cols * cw, rows * ch), (20, 20, 20))
    for i, c in enumerate(cells):
        canvas.paste(c, ((i % cols) * cw, (i // cols) * ch))
    canvas.save(out, quality=88)
    print("sheet %s %dx%d (%d images)" % (out, canvas.width, canvas.height, len(cells)))


def pair(out, a, b, text=""):
    ia = Image.open(a).convert("RGB")
    ib = Image.open(b).convert("RGB")
    if ib.size != ia.size:
        ib = ib.resize(ia.size, Image.LANCZOS)
    canvas = Image.new("RGB", (ia.width * 2 + 8, ia.height), (0, 0, 0))
    label(ia, "BEFORE " + text, 26)
    label(ib, "AFTER " + text, 26)
    canvas.paste(ia, (0, 0))
    canvas.paste(ib, (ia.width + 8, 0))
    canvas.save(out, quality=90)
    print("pair %s %dx%d" % (out, canvas.width, canvas.height))


def crop(out, src, x, y, w, h, scale=1.0):
    im = Image.open(src).convert("RGB").crop((x, y, x + w, y + h))
    if scale != 1.0:
        im = im.resize((round(w * scale), round(h * scale)), Image.LANCZOS)
    im.save(out, quality=92)
    print("crop %s %dx%d" % (out, im.width, im.height))


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "sheet":
        sheet(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5:])
    elif cmd == "pair":
        pair(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5] if len(sys.argv) > 5 else "")
    elif cmd == "crop":
        crop(sys.argv[2], sys.argv[3], *[int(v) for v in sys.argv[4:8]], float(sys.argv[8]) if len(sys.argv) > 8 else 1.0)
