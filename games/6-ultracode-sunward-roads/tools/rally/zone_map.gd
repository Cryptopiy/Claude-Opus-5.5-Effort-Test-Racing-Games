extends SceneTree
## Murkholm Fen overview for review: hillshade with the rally surfaces, the water (streams, pools, the Wend), the
## roads (rally roads by feature) and the stage splits. Writes qa_output/rally/zone_map.png (1 m/px over the box).
##   Godot_console.exe --headless --path <project> --script res://tools/rally/zone_map.gd

const SURF_COL := {0: Color(0.42, 0.52, 0.3), 1: Color(0.55, 0.5, 0.4), 3: Color(0.6, 0.6, 0.6), 8: Color(0.45, 0.33, 0.22),
	9: Color(0.3, 0.2, 0.12), 10: Color(0.25, 0.4, 0.5), 11: Color(0.62, 0.55, 0.45), 12: Color(0.7, 0.5, 0.25)}


func _init() -> void:
	var wd := WorldData.new()
	if not wd.load_all():
		quit(1)
		return
	var bx := wd.rally_box
	var px := float(OS.get_environment("ZMAP_PX")) if OS.get_environment("ZMAP_PX") != "" else 1.0
	var w := int(bx.size.x / px)
	var h := int(bx.size.y / px)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for j in h:
		for i in w:
			var x := bx.position.x + (i + 0.5) * px
			var z := bx.position.y + (j + 0.5) * px
			var y := wd.height_at(x, z)
			var nrm := wd.normal_at(x, z)
			var shade := clampf(nrm.dot(Vector3(-0.5, 0.75, -0.4).normalized()), 0.0, 1.0)
			var s := wd.rally_surface_at(x, z)
			var c: Color = SURF_COL.get(s, Color(0.35, 0.45, 0.28)) if s >= 0 else Color(0.5, 0.55, 0.45)
			var m := wd.rally_mask_at(x, z)
			c = c.lerp(Color(0.28, 0.42, 0.2), m.a * 0.35)
			c = c * (0.5 + 0.6 * shade)
			var wl := maxf(wd.gen.rally.water_level(x, z), -1000.0)
			var rq := wd.gen.river_query(Vector2(x, z))
			if rq.x < 16.0 and rq.y > y:
				wl = maxf(wl, rq.y)
			if wl > y:
				c = Color(0.15, 0.3, 0.45).lerp(Color(0.05, 0.12, 0.2), clampf((wl - y) / 1.5, 0.0, 1.0))
			if fposmod(y, 2.0) < 0.1 * px:
				c = c.darkened(0.2)
			if fposmod(x, 100.0) < px or fposmod(z, 100.0) < px:
				c = c.lerp(Color(1, 1, 1), 0.15)
			img.set_pixel(i, j, c)
	for r: RoadNetwork.Road in wd.network.roads:
		for k in r.count():
			var p := r.pos[k]
			var ii := int((p.x - bx.position.x) / px)
			var jj := int((p.z - bx.position.y) / px)
			if ii < 0 or jj < 0 or ii >= w or jj >= h:
				continue
			var col := Color(1, 0.85, 0.2)
			if WorldLayout.is_rally(r.cls):
				col = Color(0.95, 0.95, 0.9)
				if r.flags[k] & 16:
					col = Color(0.2, 0.8, 1.0)
				if r.flags[k] & 32:
					col = Color(1.0, 0.4, 0.1)
			for dj in range(-1, 2):
				for di in range(-1, 2):
					img.set_pixel(clampi(ii + di, 0, w - 1), clampi(jj + dj, 0, h - 1), col)
	var rl: Dictionary = wd.meta["rally"]
	for f: Dictionary in rl["features"]:
		var pp: Array = f["pos"]
		var col2: Color = {"jump": Color(1, 0, 1), "mud": Color(0.4, 0.2, 0), "corduroy": Color(1, 0.6, 0), "rough": Color(1, 1, 0),
			"ford": Color(0, 1, 1), "bridge": Color(1, 0.3, 0)}.get(f["kind"], Color.WHITE)
		_dot(img, (float(pp[0]) - bx.position.x) / px, (float(pp[2]) - bx.position.y) / px, 5, col2)
	for st: Dictionary in rl["stages"]:
		var net := wd.network
		for r2: RoadNetwork.Road in net.roads:
			if r2.id == st["road"]:
				var a := r2.pos[int(float(st["s0"]) / 3.0)]
				_dot(img, (a.x - bx.position.x) / px, (a.z - bx.position.y) / px, 8, Color(0, 1, 0))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://qa_output/rally"))
	img.save_png("res://qa_output/rally/zone_map.png")
	print("[zone_map] %dx%d" % [w, h])
	quit(0)


func _dot(img: Image, cx: float, cy: float, r: int, c: Color) -> void:
	for dj in range(-r, r + 1):
		for di in range(-r, r + 1):
			if di * di + dj * dj <= r * r:
				var x := int(cx) + di
				var y := int(cy) + dj
				if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
					img.set_pixel(x, y, c)
