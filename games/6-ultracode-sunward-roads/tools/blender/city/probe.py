# Read-only probe of the open Blender scene (file path, SUNWARD_GODOT collections and their view-layer exclusion).
import bpy
print("FILE", bpy.data.filepath)
root = bpy.data.collections.get("SUNWARD_GODOT")
print("ROOT", root is not None, [c.name for c in root.children] if root else [])
print("OBJECTS", len(bpy.data.objects))
lroot = bpy.context.view_layer.layer_collection.children.get("SUNWARD_GODOT")
if lroot is not None:
    for g in lroot.children:
        print("GROUP", g.name, "excluded" if g.exclude else "on", [(c.name, c.exclude) for c in g.children][:40])
