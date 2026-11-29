extends SceneTree
## Compares two baked height grids (zstd heights.bin): prints the bounding boxes of changed 64 m tiles and the
## change around given points.
##   godot --headless -s res://tools/city/diff_heights.gd -- <old.bin> <new.bin> [x,z ...]

func _read(path: String) -> PackedFloat32Array:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var out := PackedFloat32Array()
	if f == null:
		return out
	var n := f.get_32()
	var buf := f.get_buffer(n * n * 2)
	out.resize(n * n)
	for i in n * n:
		out[i] = buf.decode_u16(i * 2) * 0.01 - 100.0
	return out


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var a := _read(args[0])
	var b := _read(args[1])
	var n := int(sqrt(float(a.size())))
	print("grid %d, sizes %d %d" % [n, a.size(), b.size()])
	var half := 2048.0
	var cell := 4096.0 / float(n - 1)
	var tile := 32
	var changed := 0
	for tj in range(0, n, tile):
		for ti in range(0, n, tile):
			var mx := 0.0
			for j in range(tj, mini(tj + tile, n)):
				for i in range(ti, mini(ti + tile, n)):
					mx = maxf(mx, absf(a[j * n + i] - b[j * n + i]))
			if mx > 0.05:
				changed += 1
				print("tile x %.0f..%.0f z %.0f..%.0f max diff %.2f m" % [ti * cell - half, (ti + tile) * cell - half, tj * cell - half, (tj + tile) * cell - half, mx])
	print("changed tiles: %d" % changed)
	for k in range(2, args.size()):
		var xz := args[k].split(",")
		var x := float(xz[0])
		var z := float(xz[1])
		var i0 := int((x + half) / cell)
		var j0 := int((z + half) / cell)
		var mx2 := 0.0
		for j in range(j0 - 75, j0 + 76):
			for i in range(i0 - 75, i0 + 76):
				mx2 = maxf(mx2, absf(a[j * n + i] - b[j * n + i]))
		print("around %s: max diff %.2f m within 150 m" % [args[k], mx2])
	quit()
