"""View-layer visibility helper for the police look renders (python tools/gfx/bl.py tools/blender/police/vis.py ...):
    SOLO=police_patrol          exclude every other Cars / Traffic / City / Police child collection
    SOLO=police_patrol,police_suv
    (no argument)               restore everything
Only layer-collection `exclude` flags change; no datablock is edited."""
import sys
import os
import importlib

PROJECT = r"<project-dir>"
sys.path.insert(0, os.path.join(PROJECT, 'tools', 'blender', 'police'))
import police_common as pc  # noqa: E402
importlib.reload(pc)

if 'SOLO' in globals():
    print('excluded', len(pc.solo(globals()['SOLO'])))
else:
    pc.restore_visibility()
    print('visibility restored')
