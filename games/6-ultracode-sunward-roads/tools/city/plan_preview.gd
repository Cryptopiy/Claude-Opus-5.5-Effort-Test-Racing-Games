extends SceneTree
## Top view of the planned street network of the city (CityLayout) over the site survey map, plus plan
## statistics (street length by class, node arm counts, blocks). Read-only; writes qa_output/city/site/plan.png
## and docs/city_plan.png when --doc is passed.
##   Godot_console.exe --headless --path <project> --script res://tools/city/plan_preview.gd [-- --doc]

const CityLayout := preload("res://scripts/city/city_layout.gd")
const SITE := "res://qa_output/city/site/site_map.png"
const SX0 := -1000.0
const SZ0 := -800.0
const SPX := 2.0
## Output window and scale.
const X0 := -680.0
const X1 := 380.0
const Z0 := -480.0
const Z1 := 400.0
const PX := 1.0

const CLASS_W := {7: 16.6, 8: 13.0, 9: 10.4, 10: 5.6, 11: 7.0}
const CLASS_COL := {7: Color(0.95, 0.95, 0.95), 8: Color(1.0, 0.85, 0.35), 9: Color(0.9, 0.9, 0.8), 10: Color(0.85, 0.7, 0.55), 11: Color(1.0, 0.85, 0.35)}
const DISTRICT_COL := {"old": Color(0.85, 0.45, 0.3), "downtown": Color(0.35, 0.5, 0.95), "park": Color(0.2, 0.8, 0.3),
	"residential": Color(0.95, 0.75, 0.3), "yards": Color(0.6, 0.6, 0.6), "southgate": Color(0.75, 0.4, 0.85)}

var img: Image
var w: int
var h: int
var wd: WorldData


func _init() -> void:
	wd = WorldData.new()
	if not wd.load_all():
		quit(1)
		return
	var doc := OS.get_cmdline_user_args().has("--doc")
	w = int((X1 - X0) / PX)
	h = int((Z1 - Z0) / PX)
	img = Image.create(w, h, false, Image.FORMAT_RGB8)
	var site := Image.load_from_file(ProjectSettings.globalize_path(SITE))
	for j in h:
		for i in w:
			var x := X0 + (i + 0.5) * PX
			var z := Z0 + (j + 0.5) * PX
			var si := clampi(int((x - SX0) / SPX), 0, site.get_width() - 1)
			var sj := clampi(int((z - SZ0) / SPX), 0, site.get_height() - 1)
			var c := site.get_pixel(si, sj)
			img.set_pixel(i, j, c.lerp(Color(0.5, 0.5, 0.5), 0.45))
	# District tint.
	for j in range(0, h):
		for i in range(0, w):
			var p := Vector2(X0 + (i + 0.5) * PX, Z0 + (j + 0.5) * PX)
			var d := CityLayout.district_at(p)
			if not d.is_empty() and Geometry2D.is_point_in_polygon(p, CityLayout.outline()):
				img.set_pixel(i, j, img.get_pixel(i, j).lerp(DISTRICT_COL[d["id"]], 0.22))
	# Squares and parks.
	for sq: Dictionary in CityLayout.SQUARES:
		var poly := _poly(sq["poly"])
		var col := Color(0.3, 0.75, 0.3) if sq["kind"] == "park" else Color(0.85, 0.8, 0.65)
		_fill_poly(poly, col, 0.55)
	# Outline.
	var ol := CityLayout.outline()
	for k in ol.size():
		_line(ol[k], ol[(k + 1) % ol.size()], 2.0, Color(1, 1, 1))
	# Existing roads (thin), the expressway viaduct highlighted.
	for r in wd.network.roads:
		for k in r.count() - 1:
			var a := Vector2(r.pos[k].x, r.pos[k].z)
			var b := Vector2(r.pos[k + 1].x, r.pos[k + 1].z)
			var col2 := Color(0.6, 0.6, 0.6)
			if r.id == "expressway" and a.x > float(CityLayout.VIADUCT["x0"]) and a.x < float(CityLayout.VIADUCT["x1"]):
				col2 = Color(0.25, 0.25, 0.3)
			_line(a, b, r.width, col2)
	# Streets.
	var total := 0.0
	var by_class := {}
	var by_name := {}
	var arms := {}
	var polylines: Array = []
	for st: Dictionary in CityLayout.STREETS:
		var pts := _street_points(st)
		polylines.append([pts, int(st["class"])])
		var L := 0.0
		for k in pts.size() - 1:
			L += pts[k].distance_to(pts[k + 1])
		total += L
		by_class[st["class"]] = float(by_class.get(st["class"], 0.0)) + L
		by_name[st["name"]] = float(by_name.get(st["name"], 0.0)) + L
		for e: String in [st["a"], st["b"]]:
			if CityLayout.NODES.has(e):
				arms[e] = int(arms.get(e, 0)) + 1
	for ex: String in CityLayout.EXTERNAL_ARMS:
		var en: String = CityLayout.EXTERNAL_ARMS[ex]
		arms[en] = int(arms.get(en, 0)) + 1
		_disc(CityLayout.node_pos(en), 10.0, Color(0.6, 0.6, 0.6))
	# Roundabout loops.
	var rb_len := 0.0
	for id: String in CityLayout.NODES:
		var nd: Dictionary = CityLayout.NODES[id]
		if nd["kind"] == CityLayout.Kind.ROUNDABOUT:
			var c := CityLayout.node_pos(id)
			var r: float = nd["r"]
			for k in 64:
				_line(c + Vector2.from_angle(TAU * k / 64.0) * r, c + Vector2.from_angle(TAU * (k + 1) / 64.0) * r, 7.0, CLASS_COL[11])
			rb_len += TAU * r
	for pl: Array in polylines:
		var pts2: PackedVector2Array = pl[0]
		for k in pts2.size() - 1:
			_line(pts2[k], pts2[k + 1], CLASS_W[pl[1]] + 2.0, Color(0.15, 0.15, 0.15))
	for pl: Array in polylines:
		var pts3: PackedVector2Array = pl[0]
		for k in pts3.size() - 1:
			_line(pts3[k], pts3[k + 1], CLASS_W[pl[1]], CLASS_COL[pl[1]])
	# One-way arrows (a dot two thirds along).
	for st: Dictionary in CityLayout.STREETS:
		if st.get("oneway", false):
			var pts4 := _street_points(st)
			var m := pts4[pts4.size() / 2].lerp(pts4[pts4.size() / 2 - 1], 0.3) if pts4.size() > 2 else pts4[0].lerp(pts4[1], 0.65)
			_disc(m, 3.0, Color(0.9, 0.2, 0.9))
	# Nodes.
	var kinds := {}
	for id: String in CityLayout.NODES:
		var nd2: Dictionary = CityLayout.NODES[id]
		var c2 := CityLayout.node_pos(id)
		var col3: Color = [Color(1, 0.15, 0.1), Color(0.2, 0.5, 1.0), Color(1, 0.6, 0.1), Color(0.1, 0.9, 0.9)][nd2["kind"]]
		if nd2["kind"] != CityLayout.Kind.ROUNDABOUT:
			_disc(c2, 6.0, col3)
		var key := "%s/%d" % [["signal", "priority", "allway", "roundabout"][nd2["kind"]], int(arms.get(id, 0))]
		kinds[key] = int(kinds.get(key, 0)) + 1
	# Landmarks.
	for lm: Dictionary in CityLayout.LANDMARKS:
		var p: Array = lm["pos"]
		_disc(Vector2(p[0], p[1]), 9.0, Color(0.1, 0.1, 0.1))
		_disc(Vector2(p[0], p[1]), 6.0, Color(1, 1, 0.2))
	# Blocks: connected free cells inside the outline (2 m raster).
	var blocks := _count_blocks(polylines)
	var out := "res://qa_output/city/site/plan.png"
	img.save_png(out)
	if doc:
		img.save_png("res://docs/city_plan.png")
	print("[plan] streets %d, total %.2f km (+ roundabout loops %.2f km)" % [CityLayout.STREETS.size(), total / 1000.0, rb_len / 1000.0])
	for c4: int in by_class:
		print("[plan]   class %d: %.2f km" % [c4, float(by_class[c4]) / 1000.0])
	for nm: String in by_name:
		print("[plan]   %-18s %5.0f m" % [nm, by_name[nm]])
	var keys := kinds.keys()
	keys.sort()
	for k2: String in keys:
		print("[plan] nodes %-14s %d" % [k2, kinds[k2]])
	print("[plan] blocks %d (areas m2: %s)" % [blocks.size(), str(blocks)])
	var area := 0.0
	for a2: int in blocks:
		area += a2
	print("[plan] block area %.2f km2, outline area %.2f km2" % [area / 1e6, _poly_area(CityLayout.outline()) / 1e6])
	quit(0)


func _poly(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Array in arr:
		out.append(Vector2(q[0], q[1]))
	return out


static func _poly_area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return absf(a) * 0.5


func _end_point(e: String, other: Vector2, st: Dictionary, last: bool) -> Vector2:
	if CityLayout.NODES.has(e):
		return CityLayout.node_pos(e)
	if e == "":
		var ep: Array = st["end"]
		return Vector2(ep[0], ep[1])
	var ref: Array = st.get("ref", [])
	var q := Vector2(ref[0], ref[1]) if not ref.is_empty() else other
	var r := wd.network.get_road(e.substr(1))
	var best := Vector2.ZERO
	var bd := INF
	for k in r.count():
		var p := Vector2(r.pos[k].x, r.pos[k].z)
		if p.distance_squared_to(q) < bd:
			bd = p.distance_squared_to(q)
			best = p
	return best


func _street_points(st: Dictionary) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var via: Array = st.get("via", [])
	var a_other := Vector2(via[0][0], via[0][1]) if not via.is_empty() else Vector2.ZERO
	var b_other := Vector2(via[via.size() - 1][0], via[via.size() - 1][1]) if not via.is_empty() else Vector2.ZERO
	var a_is_node := CityLayout.NODES.has(st["a"])
	var b_is_node := CityLayout.NODES.has(st["b"])
	if via.is_empty():
		if a_is_node:
			b_other = CityLayout.node_pos(st["a"])
		if b_is_node:
			a_other = CityLayout.node_pos(st["b"])
	var pa := _end_point(st["a"], a_other, st, false)
	var pb := _end_point(st["b"], b_other if not via.is_empty() or a_is_node else pa, st, true)
	if not a_is_node and via.is_empty():
		pa = _end_point(st["a"], pb, st, false)
	pts.append(pa)
	for v: Array in via:
		pts.append(Vector2(v[0], v[1]))
	pts.append(pb)
	return pts


func _px(p: Vector2) -> Vector2:
	return Vector2((p.x - X0) / PX, (p.y - Z0) / PX)


func _line(a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var L := a.distance_to(b)
	var n := maxi(int(L / (PX * 0.7)), 1)
	var hw := width * 0.5 / PX
	for k in n + 1:
		var p := _px(a.lerp(b, float(k) / n))
		for dy in range(-int(hw), int(hw) + 1):
			for dx in range(-int(hw), int(hw) + 1):
				if dx * dx + dy * dy <= hw * hw + 0.5:
					var x := int(p.x) + dx
					var y := int(p.y) + dy
					if x >= 0 and y >= 0 and x < w and y < h:
						img.set_pixel(x, y, col)


func _disc(c: Vector2, r: float, col: Color) -> void:
	_line(c, c, r * 2.0, col)


func _fill_poly(poly: PackedVector2Array, col: Color, a: float) -> void:
	for j in h:
		for i in w:
			var p := Vector2(X0 + (i + 0.5) * PX, Z0 + (j + 0.5) * PX)
			if Geometry2D.is_point_in_polygon(p, poly):
				img.set_pixel(i, j, img.get_pixel(i, j).lerp(col, a))


func _count_blocks(polylines: Array) -> Array:
	var C := 2.0
	var bw := int((X1 - X0) / C)
	var bh := int((Z1 - Z0) / C)
	var grid := PackedByteArray()
	grid.resize(bw * bh)
	var ol := CityLayout.outline()
	for j in bh:
		for i in bw:
			var p := Vector2(X0 + (i + 0.5) * C, Z0 + (j + 0.5) * C)
			grid[j * bw + i] = 0 if Geometry2D.is_point_in_polygon(p, ol) else 1
	var stamp := func(a: Vector2, b: Vector2, width: float) -> void:
		var L := a.distance_to(b)
		var n := maxi(int(L / 1.0), 1)
		var hw := int(ceil(width * 0.5 / C))
		for k in n + 1:
			var p := a.lerp(b, float(k) / n)
			var ci := int((p.x - X0) / C)
			var cj := int((p.y - Z0) / C)
			for dy in range(-hw, hw + 1):
				for dx in range(-hw, hw + 1):
					var x := ci + dx
					var y := cj + dy
					if x >= 0 and y >= 0 and x < bw and y < bh:
						grid[y * bw + x] = 1
	for pl: Array in polylines:
		var pts: PackedVector2Array = pl[0]
		for k in pts.size() - 1:
			stamp.call(pts[k], pts[k + 1], CLASS_W[pl[1]])
	for r in wd.network.roads:
		if r.traffic:
			for k in r.count() - 1:
				stamp.call(Vector2(r.pos[k].x, r.pos[k].z), Vector2(r.pos[k + 1].x, r.pos[k + 1].z), r.width)
	for id: String in CityLayout.NODES:
		var nd: Dictionary = CityLayout.NODES[id]
		if nd["kind"] == CityLayout.Kind.ROUNDABOUT:
			var c := CityLayout.node_pos(id)
			for k in 64:
				stamp.call(c + Vector2.from_angle(TAU * k / 64.0) * float(nd["r"]), c + Vector2.from_angle(TAU * (k + 1) / 64.0) * float(nd["r"]), 7.0)
	var areas: Array = []
	for start in bw * bh:
		if grid[start] != 0:
			continue
		var stack := PackedInt32Array([start])
		grid[start] = 2
		var cnt := 0
		while not stack.is_empty():
			var c2 := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			cnt += 1
			var x := c2 % bw
			var y := c2 / bw
			for nb: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var xx := x + nb.x
				var yy := y + nb.y
				if xx < 0 or yy < 0 or xx >= bw or yy >= bh:
					continue
				var k2 := yy * bw + xx
				if grid[k2] == 0:
					grid[k2] = 2
					stack.append(k2)
		var area := int(cnt * C * C)
		if area > 600:
			areas.append(area)
	areas.sort()
	return areas
