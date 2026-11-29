"""Runs a Python file inside the open Blender through the project MCP client (same pattern as
tools/blender/props/run.sh, for shells without sh):
    python tools/gfx/bl.py <script.py> [KEY=value ...]
A value with commas (or a key named ONLY) becomes a list of strings, e.g.
    python tools/gfx/bl.py tools/blender/props/nature_lod.py STEP=build ONLY=Tree_Oak_A,Tree_Pine_A"""
import os
import subprocess
import sys

root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
path = os.path.abspath(sys.argv[1])
items = []
for arg in sys.argv[2:]:
    key, _, value = arg.partition('=')
    if ',' in value or key == 'ONLY':
        items.append('%r: %r' % (key, [v for v in value.split(',') if v]))
    else:
        items.append('%r: %r' % (key, value))
code = ("PATH=r'''%s'''\nexec(compile(open(PATH, encoding='utf-8').read(), PATH, 'exec'), {'__name__': '__main__', %s})"
        % (path, ', '.join(items)))
sys.exit(subprocess.call([sys.executable, os.path.join(root, 'tools', 'blender', 'mcp_call.py'), 'call',
                          'execute_blender_code', '--timeout', '900', '--code', code], cwd=root))
