extends Node
## Pre-merges every Blender kit prop into one mesh resource (res://assets/imported/props/merged/<Name>.res) so the
## game never merges kit meshes at runtime: reading mesh arrays back from a GPU renderer costs seconds, while this
## headless tool has them in CPU memory. Also writes the detail levels of the nature kit (<Prop>_Cards,
## <Prop>_Low from nature_lod.glb) and stores, on the props that have leaf cards and on their low levels, the
## crown centre / shape their leaf shells are shaded with (mesh metadata "crown", "crown_ky").
## Re-run after re-exporting a kit and re-importing:
##   Godot_console.exe --headless --audio-driver Dummy --path <project> res://tools/bake_props.tscn

const PropLibrary := preload("res://scripts/world/prop_library.gd")
const Plan := preload("res://scripts/world/dressing_settlement_plan.gd")


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PropLibrary.MERGED_DIR))
	var n := 0
	var shapes := 0
	var kit_mats := {}            # material name -> kit material (the detail levels reuse them)
	for k: String in PropLibrary.KITS:
		var path: String = PropLibrary.KIT_DIR + k
		if not ResourceLoader.exists(path):
			print("[bake_props] missing kit ", path)
			continue
		var root := (load(path) as PackedScene).instantiate()
		for name: String in PropLibrary.KITS[k] + PropLibrary.KIT_LODS.get(k, []):
			var obj := root.find_child(name, false, false) as Node3D
			if obj == null:
				print("[bake_props] %s missing from %s" % [name, k])
				continue
			var m := PropLibrary._merge(obj)
			if m == null:
				continue
			for s in m.get_surface_count():
				var km := m.surface_get_material(s)
				if km != null and not kit_mats.has(km.resource_name):
					kit_mats[km.resource_name] = km
			if PropLibrary.CARD_PROPS.has(name):
				_set_crown(name, m)
			var err := ResourceSaver.save(m, PropLibrary.MERGED_DIR + name + ".res", ResourceSaver.FLAG_COMPRESS)
			if err == OK:
				n += 1
			else:
				print("[bake_props] save failed %s err=%d" % [name, err])
			# Velmora hero buildings and the fountain collide with their faces too (scripts/city/city_items.gd)
			if int(Plan.COLLIDE.get(name, Plan.Col.NONE)) == Plan.Col.TRIMESH or name.begins_with("Hero_") or name == "City_Fountain":
				ResourceSaver.save(m.create_trimesh_shape(), PropLibrary.MERGED_DIR + name + "_col.res", ResourceSaver.FLAG_COMPRESS)
				shapes += 1
		root.free()
	var lods := 0
	var lod_path: String = PropLibrary.KIT_DIR + PropLibrary.LOD_KIT
	if ResourceLoader.exists(lod_path):
		var root := (load(lod_path) as PackedScene).instantiate()
		for name: String in PropLibrary.lod_names():
			var obj := root.find_child(name, false, false) as Node3D
			if obj == null:
				print("[bake_props] %s missing from %s" % [name, PropLibrary.LOD_KIT])
				continue
			var m := PropLibrary._merge(obj)
			if m == null:
				continue
			# the glTF export of the detail levels carries no colour factors: use the kit materials of the same name
			for s in m.get_surface_count():
				var lm := m.surface_get_material(s)
				if lm != null and kit_mats.has(lm.resource_name):
					(m as ArrayMesh).surface_set_material(s, kit_mats[lm.resource_name])
			var prop := name.trim_suffix("_Low")
			if name.ends_with("_Low") and PropLibrary.CARD_PROPS.has(prop):
				_set_crown(prop, m)
			if ResourceSaver.save(m, PropLibrary.MERGED_DIR + name + ".res", ResourceSaver.FLAG_COMPRESS) == OK:
				lods += 1
				print("[bake_props] %s: %d surfaces, %d triangles" % [name, m.get_surface_count(), m.get_faces().size() / 3])
		root.free()
	else:
		print("[bake_props] missing kit ", lod_path)
	print("[bake_props] wrote %d merged props, %d trimesh shapes, %d detail levels" % [n, shapes, lods])
	get_tree().quit()


## Centre and vertical squash of the ellipsoid around the leaf surfaces of a vegetation prop.
func _set_crown(prop: String, m: Mesh) -> void:
	var box := AABB()
	var any := false
	for s in m.get_surface_count():
		var mat := m.surface_get_material(s)
		if not PropLibrary.is_leaf_material(prop, (mat.resource_name if mat != null else "").to_lower()):
			continue
		for v: Vector3 in m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			if any:
				box = box.expand(v)
			else:
				box = AABB(v, Vector3.ZERO)
				any = true
	if not any:
		return
	var c := box.get_center()
	var rx := maxf(maxf(box.size.x, box.size.z) * 0.5, 0.2)
	var ry := maxf(box.size.y * 0.5, 0.2)
	m.set_meta(&"crown", Vector4(c.x, c.y, c.z, PropLibrary.CROWN_PUFF))
	m.set_meta(&"crown_ky", (rx / ry) * (rx / ry))
