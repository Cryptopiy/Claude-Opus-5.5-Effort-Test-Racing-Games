"""5x7 block font of the Sunward Road Wardens livery (police assets, task 6).

The glyph set of tools/blender/traffic/sign_font.py (the project's dot-matrix sign font) extended with the letters and
digits the police livery needs (D, G, H, K, W, 0-9). sign_font.py itself is not modified.

runs(text) -> list of (x0, y0, x1, y1) rectangles in pixel units (x right, y up, origin = bottom-left corner of the
first glyph), one per horizontal run of lit pixels; `solid=True` closes the 12 % dot gap so the strokes read as
painted lettering instead of a lamp matrix.
flat_text(...) -> car_kit.Part with flat quads (signs, props, helicopter).
"""
import os
import sys

from mathutils import Vector

_HERE = os.path.dirname(os.path.abspath(__file__))
for _p in (os.path.join(_HERE, '..'), os.path.join(_HERE, '..', 'traffic')):
    _p = os.path.normpath(_p)
    if _p not in sys.path:
        sys.path.insert(0, _p)
import car_kit as ck  # noqa: E402
import sign_font as sf  # noqa: E402

GLYPHS = dict(sf.GLYPHS)
GLYPHS.update({
    'D': ['####.', '#...#', '#...#', '#...#', '#...#', '#...#', '####.'],
    'G': ['.###.', '#...#', '#....', '#.###', '#...#', '#...#', '.###.'],
    'H': ['#...#', '#...#', '#...#', '#####', '#...#', '#...#', '#...#'],
    'K': ['#...#', '#..#.', '#.#..', '##...', '#.#..', '#..#.', '#...#'],
    'W': ['#...#', '#...#', '#...#', '#.#.#', '#.#.#', '##.##', '#...#'],
    '0': ['.###.', '#...#', '#..##', '#.#.#', '##..#', '#...#', '.###.'],
    '2': ['.###.', '#...#', '....#', '...#.', '..#..', '.#...', '#####'],
    '3': ['####.', '....#', '....#', '.###.', '....#', '....#', '####.'],
    '4': ['...#.', '..##.', '.#.#.', '#..#.', '#####', '...#.', '...#.'],
    '5': ['#####', '#....', '####.', '....#', '....#', '#...#', '.###.'],
    '6': ['.###.', '#....', '#....', '####.', '#...#', '#...#', '.###.'],
    '7': ['#####', '....#', '...#.', '..#..', '..#..', '..#..', '..#..'],
    '8': ['.###.', '#...#', '#...#', '.###.', '#...#', '#...#', '.###.'],
    '9': ['.###.', '#...#', '#...#', '.####', '....#', '....#', '.###.'],
})
ADVANCE = sf.ADVANCE          # 5 columns + 1 gap
ROWS = 7


def width_px(text):
    return len(text) * ADVANCE - 1


def runs(text, solid=True):
    gap = 0.0 if solid else 0.12
    out = []
    for ci, ch in enumerate(text.upper()):
        rows = GLYPHS.get(ch)
        if rows is None:
            raise KeyError('police_font: no glyph for %r' % ch)
        for ri, row in enumerate(rows):
            y = ROWS - 1 - ri
            c = 0
            while c < 5:
                if row[c] != '#':
                    c += 1
                    continue
                c0 = c
                while c < 5 and row[c] == '#':
                    c += 1
                out.append((ci * ADVANCE + c0, y, ci * ADVANCE + c - gap, y + 1 - gap))
    return out


def flat_text(text, center, right, up, px, mat, lift=0.0015, solid=True):
    """Flat lettering centred on `center`; quads face right x up and sit `lift` in front of the plane."""
    r, u = Vector(right).normalized(), Vector(up).normalized()
    n = r.cross(u).normalized()
    o = Vector(center) - r * (width_px(text) * px / 2) - u * (ROWS * px / 2) + n * lift
    p = ck.Part()
    for (x0, y0, x1, y1) in runs(text, solid):
        idx = [p.vert(o + r * (x * px) + u * (y * px)) for (x, y) in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
        p.face(idx, mat)
    return p
