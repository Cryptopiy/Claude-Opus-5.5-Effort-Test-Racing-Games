"""Stand-alone check of the exported rally kit (plain Python, no Blender):
    python tools/blender/rally/rally_verify.py
Parses the GLB JSON chunk with struct, lists the top-level node names, checks: no node transforms / children,
one mesh per node, every tree has its _Low node, tri counts match the meta, budgets, Low tri share."""
import os
import json
import struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
GLB = os.path.join(ROOT, 'assets', 'imported', 'props', 'rally_kit.glb')
META = os.path.join(ROOT, 'assets', 'imported', 'props', 'rally_kit_meta.json')
TREES = ['Tree_Spruce_A', 'Tree_Spruce_B', 'Tree_Willow', 'Tree_Alder', 'Tree_Birch_Swamp', 'Tree_Snag']

with open(GLB, 'rb') as fh:
    raw = fh.read()
magic, version, length = struct.unpack_from('<4sII', raw, 0)
clen, ctype = struct.unpack_from('<I4s', raw, 12)
js = json.loads(raw[20:20 + clen].decode('utf-8'))
meta = json.load(open(META, encoding='utf-8'))
nodes, meshes, acc = js['nodes'], js['meshes'], js['accessors']
top = [nodes[i] for i in js['scenes'][js.get('scene', 0)]['nodes']]
errors = []
print('glb %s v%d %d bytes (header length %d), chunk %s, %d nodes, %d meshes, %d materials' % (
    magic.decode(), version, len(raw), length, ctype.decode(), len(nodes), len(meshes), len(js.get('materials', []))))
for nd in top:
    nm = nd.get('name')
    t = sum(acc[p['indices']]['count'] // 3 for p in meshes[nd['mesh']]['primitives']) if 'mesh' in nd else 0
    m = meta['objects'].get(nm)
    flags = []
    if any(k in nd for k in ('translation', 'rotation', 'scale', 'matrix')):
        flags.append('TRANSFORM')
    if nd.get('children'):
        flags.append('CHILDREN')
    if 'mesh' not in nd:
        flags.append('NO MESH')
    if m is None:
        flags.append('NOT IN META')
    elif m['tris'] != t:
        flags.append('META TRIS %s' % m['tris'])
    if m and m.get('budget') and t > m['budget']:
        flags.append('OVER BUDGET %s' % m['budget'])
    if '__' in nm:
        flags.append('SUFFIX')
    errors += ['%s: %s' % (nm, f) for f in flags]
    print('  %-22s %5d tris %s' % (nm, t, ' '.join(flags)))
names = [nd.get('name') for nd in top]
for tr in TREES:
    if tr + '_Low' not in names:
        errors.append('%s_Low missing' % tr)
    else:
        hi = meta['objects'][tr]['tris']
        lo = meta['objects'][tr + '_Low']['tris']
        print('  LOD %-18s %5d -> %4d (%.1f %%)' % (tr, hi, lo, 100.0 * lo / hi))
if set(meta['objects']) != set(names):
    errors.append('meta / glb name mismatch %s' % sorted(set(meta['objects']) ^ set(names)))
print('materials:', ', '.join(sorted(m['name'] for m in js.get('materials', []))))
print('Tape_Post sockets:', meta['objects']['Tape_Post'].get('sockets'))
print('ERRORS: %s' % errors if errors else 'ALL CHECKS OK')
