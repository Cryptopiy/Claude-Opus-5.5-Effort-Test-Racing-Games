extends SceneTree
## Debug: prints surfaces, materials and vertex colour stats of merged prop meshes.
##   Godot --headless -s res://tools/gfx/inspect_mesh.gd -- Tree_Oak_A Tree_Oak_A_Low


func _init() -> void:
	for n: String in OS.get_cmdline_user_args():
		var m := load("res://assets/imported/props/merged/%s.res" % n) as Mesh
		if m == null:
			print(n, " missing")
			continue
		print(n, " meta crown=", m.get_meta(&"crown", null))
		for s in m.get_surface_count():
			var arr := m.surface_get_arrays(s)
			var mat := m.surface_get_material(s)
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
			var avg := Color(0, 0, 0, 0)
			for c in cols:
				avg += c
			if not cols.is_empty():
				avg /= cols.size()
			var alb: Variant = (mat as BaseMaterial3D).albedo_color if mat is BaseMaterial3D else null
			print("  s%d %s %s albedo=%s vcol_albedo=%s cols=%d avg=%s" % [s, mat.resource_name if mat else "-", mat.get_class() if mat else "-",
				alb, (mat as BaseMaterial3D).vertex_color_use_as_albedo if mat is BaseMaterial3D else "-", cols.size(), avg])
	quit()
