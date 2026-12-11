extends SceneTree
## Rally zone site survey (phase A of the rally task): hillshaded height map west of the river Wend with the
## roads, the river, a 100 m grid and 2 m contours, plus a 10 m height grid as text for planning. Read-only;
## writes qa_output/rally/site/*.
##   Godot_console.exe --headless --path <project> --script res://tools/rally/scout_site.gd

const X0 := -1900.0
const X1 := -500.0
const Z0 := -1150.0
const Z1 := 300.0
const PX := 2.0
const OUT := "res://qa_output/rally/site/"


func _init() -> void:
	var wd := WorldData.new()
	if not wd.load_all():
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var w := int((X1 - X0) / PX)
	var h := int((Z1 - Z0) / PX)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for j in h:
		for i in w:
			var x := X0 + (i + 0.5) * PX
			var z := Z0 + (j + 0.5) * PX
			var y := wd.height_at(x, z)
			var n := wd.normal_at(x, z)
			var shade := clampf(n.dot(Vector3(-0.5, 0.75, -0.4).normalized()), 0.0, 1.0)
			var t := clampf((y - 15.0) / 90.0, 0.0, 1.0)
			var c := Color(0.25, 0.5, 0.2).lerp(Color(0.85, 0.75, 0.5), t)
			c = c * (0.45 + 0.6 * shade)
			var rq := wd.gen.river_query(Vector2(x, z))
			if rq.x < 13.0 and y < rq.y:
				c = Color(0.2, 0.4, 0.75)
			if fposmod(y, 2.0) < 0.12:
				c = c.darkened(0.25 if fposmod(y, 10.0) > 0.3 else 0.55)
			if fposmod(x, 100.0) < PX or fposmod(z, 100.0) < PX:
				c = c.lerp(Color(1, 1, 1), 0.18)
			img.set_pixel(i, j, c)
	for r in wd.network.roads:
		var col := Color(1.0, 0.85, 0.2) if r.traffic else Color(0.8, 0.55, 0.35)
		for k in r.count():
			var p := r.pos[k]
			var hw := r.width * 0.5
			var rt := r.right_at(k * r.ds)
			for o in range(-int(hw / PX), int(hw / PX) + 1):
				var q := p + rt * o * PX
				var ii := int((q.x - X0) / PX)
				var jj := int((q.z - Z0) / PX)
				if ii >= 0 and jj >= 0 and ii < w and jj < h:
					img.set_pixel(ii, jj, col if (r.flags[k] & 1) == 0 else Color(1, 0.3, 0.3))
	img.save_png(OUT + "site_map.png")
	print("[scout] map %dx%d px (%.0f m/px) x %.0f..%.0f z %.0f..%.0f" % [w, h, PX, X0, X1, Z0, Z1])
	# 10 m height grid (text) and the river centreline / roads crossing the box.
	var f := FileAccess.open(OUT + "grid10.txt", FileAccess.WRITE)
	f.store_line("%d %d %d %d 10" % [X0, Z0, X1, Z1])
	for z in range(int(Z0), int(Z1) + 1, 10):
		var row := PackedStringArray()
		for x in range(int(X0), int(X1) + 1, 10):
			row.append("%.1f" % wd.height_at(x, z))
		f.store_line(" ".join(row))
	f.close()
	var rf := FileAccess.open(OUT + "river.txt", FileAccess.WRITE)
	for i in wd.gen._river_pts.size():
		var p2: Vector2 = wd.gen._river_pts[i]
		rf.store_line("%.1f %.1f %.2f" % [p2.x, p2.y, wd.gen._river_y[i]])
	rf.close()
	var sf := FileAccess.open(OUT + "roads.txt", FileAccess.WRITE)
	for r in wd.network.roads:
		var inside := 0
		for k in r.count():
			var p := r.pos[k]
			if p.x > X0 and p.x < X1 and p.z > Z0 and p.z < Z1:
				inside += 1
				if k % 5 == 0:
					sf.store_line("%s %d %.1f %.1f %.1f %d" % [r.id, k, p.x, p.y, p.z, r.flags[k]])
		if inside > 0:
			print("[scout] road %s: %d samples in the box" % [r.id, inside])
	sf.close()
	print("[scout] done")
	quit(0)
