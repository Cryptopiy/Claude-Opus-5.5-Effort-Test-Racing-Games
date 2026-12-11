"""Read-only probe of the open Blender file (rally kit helper)."""
import bpy
print('RK mats', sorted(m.name for m in bpy.data.materials if m.name.startswith('RK_')))
