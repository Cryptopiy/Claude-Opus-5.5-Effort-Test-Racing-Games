extends SceneTree
## Compares two baked roads.json: per road present in both, max height / plan change of the centreline samples.
##   godot --headless -s res://tools/city/diff_roads.gd -- <old.json> <new.json>

func _load(path: String) -> Dictionary:
	var out := {}
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for rd: Dictionary in d["roads"]:
		out[rd["id"]] = rd
	return out


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var a := _load(args[0])
	var b := _load(args[1])
	for id: String in a:
		if not b.has(id):
			print("removed: ", id)
			continue
		var pa: Array = a[id]["pos"]
		var pb: Array = b[id]["pos"]
		var n := mini(pa.size(), pb.size()) / 3
		var dy := 0.0
		var dxz := 0.0
		var at := Vector3.ZERO
		for i in n:
			var ddy := absf(float(pa[i * 3 + 1]) - float(pb[i * 3 + 1]))
			if ddy > dy:
				dy = ddy
				at = Vector3(pa[i * 3], pa[i * 3 + 1], pa[i * 3 + 2])
			dxz = maxf(dxz, Vector2(float(pa[i * 3]) - float(pb[i * 3]), float(pa[i * 3 + 2]) - float(pb[i * 3 + 2])).length())
		if dy > 0.05 or dxz > 0.05 or pa.size() != pb.size():
			print("%s: samples %d -> %d, max dy %.2f m at %s, max plan shift %.2f m" % [id, pa.size() / 3, pb.size() / 3, dy, str(at.round()), dxz])
			if id in args.slice(2):
				var run0 := -1
				for i in n + 1:
					var ch := i < n and absf(float(pa[i * 3 + 1]) - float(pb[i * 3 + 1])) > 0.3
					if ch and run0 < 0:
						run0 = i
					elif not ch and run0 >= 0:
						var mid := (run0 + i) / 2
						print("   changed samples %d..%d: (%.0f,%.0f) .. (%.0f,%.0f), mid (%.0f,%.0f) y %.1f -> %.1f" % [run0, i - 1,
							pa[run0 * 3], pa[run0 * 3 + 2], pa[(i - 1) * 3], pa[(i - 1) * 3 + 2], pa[mid * 3], pa[mid * 3 + 2], pa[mid * 3 + 1], pb[mid * 3 + 1]])
						run0 = -1
	print("roads old %d new %d" % [a.size(), b.size()])
	quit()
