"""Tiny 5x7 dot-matrix font for the traffic vehicles' lit signs (taxi roof sign, city bus route display).

text_part(text, origin, right, up, px, mat, lift) -> car_kit.Part with one flat quad per run of lit pixels in a row
(runs merge horizontally, so "1 STATION LOOP" stays a few hundred triangles). origin = bottom-left corner of the
first glyph; right / up = unit vectors in the sign plane; the quads face right x up (counter-clockwise seen from the
front) and sit `lift` in front of the plane.
"""
from mathutils import Vector

import car_kit as ck

GLYPHS = {
    'A': ['.###.', '#...#', '#...#', '#####', '#...#', '#...#', '#...#'],
    'B': ['####.', '#...#', '#...#', '####.', '#...#', '#...#', '####.'],
    'C': ['.###.', '#...#', '#....', '#....', '#....', '#...#', '.###.'],
    'E': ['#####', '#....', '#....', '####.', '#....', '#....', '#####'],
    'I': ['.###.', '..#..', '..#..', '..#..', '..#..', '..#..', '.###.'],
    'L': ['#....', '#....', '#....', '#....', '#....', '#....', '#####'],
    'N': ['#...#', '##..#', '#.#.#', '#.#.#', '#..##', '#...#', '#...#'],
    'O': ['.###.', '#...#', '#...#', '#...#', '#...#', '#...#', '.###.'],
    'P': ['####.', '#...#', '#...#', '####.', '#....', '#....', '#....'],
    'R': ['####.', '#...#', '#...#', '####.', '#.#..', '#..#.', '#...#'],
    'S': ['.####', '#....', '#....', '.###.', '....#', '....#', '####.'],
    'T': ['#####', '..#..', '..#..', '..#..', '..#..', '..#..', '..#..'],
    'U': ['#...#', '#...#', '#...#', '#...#', '#...#', '#...#', '.###.'],
    'X': ['#...#', '#...#', '.#.#.', '..#..', '.#.#.', '#...#', '#...#'],
    '1': ['..#..', '.##..', '..#..', '..#..', '..#..', '..#..', '.###.'],
    ' ': ['.....'] * 7,
}
ADVANCE = 6          # 5 columns + 1 gap


def width_px(text):
    return len(text) * ADVANCE - 1


def text_part(text, origin, right, up, px, mat, lift=0.0015):
    o, r, u = Vector(origin), Vector(right).normalized(), Vector(up).normalized()
    n = r.cross(u).normalized()
    o = o + n * lift
    p = ck.Part()
    for ci, ch in enumerate(text.upper()):
        rows = GLYPHS.get(ch, GLYPHS[' '])
        for ri, row in enumerate(rows):
            z = 6 - ri
            c = 0
            while c < 5:
                if row[c] != '#':
                    c += 1
                    continue
                c0 = c
                while c < 5 and row[c] == '#':
                    c += 1
                x0 = (ci * ADVANCE + c0) * px
                x1 = (ci * ADVANCE + c) * px - px * 0.12
                z0 = z * px
                z1 = (z + 1) * px - px * 0.12
                idx = [p.vert(o + r * x + u * zz) for (x, zz) in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))]
                p.face(idx, mat)
    return p


def centered(text, center, right, up, px, mat, lift=0.0015):
    """Same as text_part, centred on `center` (the middle of the text block)."""
    r, u = Vector(right).normalized(), Vector(up).normalized()
    w, h = width_px(text) * px, 7 * px
    return text_part(text, Vector(center) - r * (w / 2) - u * (h / 2), r, u, px, mat, lift)
