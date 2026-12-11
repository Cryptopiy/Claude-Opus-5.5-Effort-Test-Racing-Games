"""Look renders of one police asset through the Blender MCP `look` tool (run on the PC, project root):

    python tools/blender/police/look.py <target object[,object...]> <prefix> [views] [shading] [max_size] [distance]

views: comma list of names from VIEWS or x/y/z direction vectors (target -> eye); 'std' = f34,r34,side,top and
'chase' = the chase camera (9 m behind, 2.5 m up, fixed distance). One MCP call per view.
Images go to qa_output/police/blender/<prefix>_<view>.png.
"""
import json
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
OUT = os.path.join(ROOT, 'qa_output', 'police', 'blender')
VIEWS = {
    'f34': [0.7, 1, 0.45], 'r34': [-0.7, -1, 0.45], 'fl34': [-0.7, 1, 0.45], 'rl34': [0.7, -1, 0.45],
    'side': [1, 0, 0.05], 'lside': [-1, 0, 0.05], 'top': [0, 0.02, 1], 'front': [0, 1, 0.10], 'rear': [0, -1, 0.10],
    'chase': [0, -9, 2.5], 'low': [0.8, 1, 0.12], 'heli': [-0.5, -1, 1.6],
}
CHASE_DIST = 9.34


def call(target, names, prefix, shading, size, distance=None):
    views = [VIEWS[n] if n in VIEWS else [float(c) for c in n.split('/')] for n in names]
    args = {'mode': 'angles', 'target': target, 'views': views, 'shading': shading, 'max_size': size}
    if distance:
        args['distance'] = distance
    tmp = os.path.join(OUT, '_look_tmp.png')
    if os.path.exists(tmp):
        os.remove(tmp)
    r = 1
    for attempt in range(3):             # the MCP round trip sometimes stalls: bounded wait, then retry
        try:
            r = subprocess.call([sys.executable, os.path.join(ROOT, 'tools', 'blender', 'mcp_call.py'), 'call', 'look',
                                 '--args', json.dumps(args), '--image-out', tmp, '--timeout', '75'], timeout=100)
        except subprocess.TimeoutExpired:
            print('look timed out, attempt', attempt + 1)
            continue
        if os.path.exists(tmp):
            break
    for i, n in enumerate(names):
        src = tmp if i == 0 else os.path.join(OUT, '_look_tmp_%d.png' % i)
        dst = os.path.join(OUT, '%s_%s.png' % (prefix, n.replace('/', '_')))
        if os.path.exists(src):
            if os.path.exists(dst):
                os.remove(dst)
            os.rename(src, dst)
            print('->', dst, os.path.getsize(dst))
        else:
            print('MISSING', n)
    return r


def main():
    target = sys.argv[1].split(',')
    prefix = sys.argv[2]
    names = (sys.argv[3] if len(sys.argv) > 3 else 'std,chase').split(',')
    shading = sys.argv[4] if len(sys.argv) > 4 else 'rendered'
    size = int(sys.argv[5]) if len(sys.argv) > 5 else 1000
    distance = float(sys.argv[6]) if len(sys.argv) > 6 else None
    os.makedirs(OUT, exist_ok=True)
    flat = []
    for n in names:
        flat += ['f34', 'r34', 'side', 'top'] if n == 'std' else [n]
    for n in flat:                       # one call per view: several views in one call come back as one tiled image
        call(target, [n], prefix, shading, size, CHASE_DIST if n == 'chase' else distance)


if __name__ == '__main__':
    main()
