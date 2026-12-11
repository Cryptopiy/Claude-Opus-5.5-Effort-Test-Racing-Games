"""Read-only probe of the open master file (police task): file path, collection tree under SUNWARD_GODOT, object
counts near the origin. Run: python tools/gfx/bl.py tools/blender/police/probe.py"""
import bpy

print('file', bpy.data.filepath, 'dirty', bpy.data.is_dirty, 'version', bpy.app.version_string)
root = bpy.data.collections.get('SUNWARD_GODOT')
for c in root.children:
    print(' group', c.name, 'children', [ch.name for ch in c.children][:40], 'objects', len(c.objects))
print('scene children', [c.name for c in bpy.context.scene.collection.children])
vl = bpy.context.view_layer.layer_collection.children.get('SUNWARD_GODOT')
print('excluded', [(g.name, [lc.name for lc in g.children if lc.exclude]) for g in vl.children])
print('engine', bpy.context.scene.render.engine, 'objects', len(bpy.data.objects), 'meshes', len(bpy.data.meshes),
      'materials', len(bpy.data.materials))
print('police names in file', [o.name for o in bpy.data.objects if 'olice' in o.name][:20])
