extends SceneTree
## City site survey (phase A of the city task): height / slope map of the map centre with the roads, a 100 m grid
## and 2 m contours, plus height statistics of candidate boxes. Read-only; writes qa_output/city/site/*.
##   Godot_console.exe --headless --path <project> --script res://tools/city/scout_site.gd

const X0 := -1000.0
const X1 := 700.0
const Z0 := -800.0
const Z1 := 550.0
const PX := 2.0
const OUT := "res://qa_output/city/site/"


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
			var t := clampf((y - 10.0) / 50.0, 0.0, 1.0)
			var c := Color(0.25, 0.5, 0.2).lerp(Color(0.85, 0.75, 0.5), t)
			if y < wd.height_at(x, z) - 100.0:
				c = Color.BLACK
			c = c * (0.45 + 0.6 * shade)
			# 2 m contours, 10 m bold
			var fy := fposmod(y, 2.0)
			if fy < 0.12:
				c = c.darkened(0.25 if fposmod(y, 10.0) > 0.3 else 0.55)
			if fposmod(x, 100.0) < PX or fposmod(z, 100.0) < PX:
				c = c.lerp(Color(1, 1, 1), 0.35 if (absf(x) < 1.0 or absf(z) < 1.0) else 0.18)
			img.set_pixel(i, j, c)
	# Water (lakes, river) from the surface map is not separate: mark low ground under 1 m above the lake level.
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
					img.set_pixel(ii, jj, col)
	img.save_png(OUT + "site_map.png")
	print("[scout] map %dx%d px (%.0f m/px) x %.0f..%.0f z %.0f..%.0f" % [w, h, PX, X0, X1, Z0, Z1])
	# Height table every 50 m in the pocket.
	var lines: PackedStringArray = []
	var hdr := "z\\x  "
	for xi in range(-700, 451, 50):
		hdr += "%5d" % xi
	lines.append(hdr)
	for zi in range(-500, 351, 50):
		var row := "%5d " % zi
		for xi in range(-700, 451, 50):
			row += "%5.1f" % wd.height_at(xi, zi)
		lines.append(row)
	for l in lines:
		print("[scout] ", l)
	# Candidate boxes: [x0, z0, x1, z1]
	for b: Array in [[-600, -380, 220, 160], [-560, -430, 320, 150], [-640, -430, 340, 150], [-500, -400, 300, 140], [-450, -350, 250, 120]]:
		var mn := INF
		var mx := -INF
		var sum := 0.0
		var cnt := 0
		var steep := 0
		for z in range(int(b[1]), int(b[3]) + 1, 10):
			for x in range(int(b[0]), int(b[2]) + 1, 10):
				var y := wd.height_at(x, z)
				mn = minf(mn, y)
				mx = maxf(mx, y)
				sum += y
				cnt += 1
				var nn := wd.normal_at(x, z)
				if nn.y < 0.985:
					steep += 1
		var area := (float(b[2]) - float(b[0])) * (float(b[3]) - float(b[1])) / 1e6
		print("[scout] box %s area %.2f km2: h %.1f..%.1f mean %.1f, samples steeper than 10%%: %.0f%%" % [str(b), area, mn, mx, sum / cnt, 100.0 * steep / cnt])
	# Roads crossing / near the pocket and their heights.
	for r in wd.network.roads:
		var near := 0
		var ymin := INF
		var ymax := -INF
		for k in r.count():
			var p := r.pos[k]
			if p.x > -750 and p.x < 500 and p.z > -550 and p.z < 350:
				near += 1
				ymin = minf(ymin, p.y)
				ymax = maxf(ymax, p.y)
		if near > 0:
			print("[scout] road %-14s class %d  %4d samples in the box, y %.1f..%.1f  j_start %s j_end %s" % [r.id, r.cls, near, ymin, ymax, str(r.j_start.get("road", "-")), str(r.j_end.get("road", "-"))])
	for jd: Dictionary in wd.network.junctions:
		var pr := wd.network.get_road(String(jd["parent"]))
		var p2 := pr.pos[int(jd["parent_index"])]
		if p2.x > -900 and p2.x < 600 and p2.z > -700 and p2.z < 500:
			print("[scout] junction %s <- %s end %d at (%.0f, %.1f, %.0f)" % [jd["parent"], jd["child"], int(jd["child_end"]), p2.x, p2.y, p2.z])
	var lakes := wd.lake_list()
	print("[scout] lakes %s" % str(lakes))
	quit(0)
