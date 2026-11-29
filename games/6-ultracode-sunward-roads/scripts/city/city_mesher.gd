extends RefCounted
## Meshes Velmora's generic buildings (scripts/city/city_plan.gd `buildings`) into world-space chunk meshes, one
## surface per material key ("wall_<pbr set>", "roof_flat", "roof_<pbr set>"), drawn with
## assets/shaders/city_building.gdshader (see there for the vertex attributes). Buildings of 26 m and more go to
## separate "tall" chunks that stay visible to the skyline range. Also returns collision boxes and roof spots
## (for roof units / tanks) in the plan's dictionaries.
##
## A building is one or more stacked box sections (towers: podium, shaft, optional setback crown); each section
## has walls (bays fitted to each wall length), a parapet and gravel roof, or a gable / hip roof with eaves.

const CHUNK := 128.0
const TALL := 26.0
const FOOT := 1.2            # walls reach this far below the building's ground (levelled city ground)
const PARAPET := 0.9

var log_lines: PackedStringArray = []
var _sts: Dictionary = {}     # chunk key -> {material key -> SurfaceTool}
var _tris: Dictionary = {}
# current building
var _c := Vector2.ZERO
var _t := Vector2.RIGHT
var _n := Vector2.DOWN
var _y := 0.0
var _seed := 0.0
var _tint := Color.WHITE
var _key := ""


func bake(plan: RefCounted, dir: String) -> Array:
	var tall := 0
	for b: Dictionary in plan.buildings:
		b["boxes"] = []
		b["roof_spots"] = []
		_building(b)
		if float(b["h"]) >= TALL:
			tall += 1
	var out: Array = []
	var total := 0
	for key: String in _sts:
		var mesh := ArrayMesh.new()
		var by: Dictionary = _sts[key]
		var keys: Array = by.keys()
		keys.sort()
		for mk: String in keys:
			var st: SurfaceTool = by[mk]
			st.index()
			st.generate_tangents()
			st.commit(mesh)
			mesh.surface_set_name(mesh.get_surface_count() - 1, mk)
		var path := dir + "city_%s.res" % key
		var err := ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("city_mesher: cannot save %s (%d)" % [path, err])
		var bb := mesh.get_aabb()
		out.append({"file": path, "tall": key.ends_with("_t"), "aabb": [bb.position.x, bb.position.y, bb.position.z,
			bb.size.x, bb.size.y, bb.size.z], "tris": _tris[key]})
		total += int(_tris[key])
	log_lines.append("meshed %d buildings (%d tall) into %d chunk meshes, %d triangles" % [
		plan.buildings.size(), tall, out.size(), total])
	return out


func _building(b: Dictionary) -> void:
	_c = Vector2(float(b["p"][0]), float(b["p"][2]))
	var yaw := float(b["yaw"])
	_t = Vector2(cos(yaw), -sin(yaw))
	_n = Vector2(sin(yaw), cos(yaw))
	_y = float(b["p"][1])
	_seed = fposmod(_c.x * 0.0137 + _c.y * 0.0291, 1.0)
	var tn: Array = b["tint"]
	_tint = Color(tn[0], tn[1], tn[2])
	var h := float(b["h"])
	var cx := floori(_c.x / CHUNK)
	var cz := floori(_c.y / CHUNK)
	_key = "%d_%d%s" % [cx, cz, "_t" if h >= TALL else ""]
	var w := float(b["w"])
	var d := float(b["d"])
	var fh := float(b["fh"])
	var g := fh + 1.2 if b["shop"] else 0.0
	var style: int = b["style"]
	var wall := "wall_" + String(b["set"])
	var bay := float(b["bay"])
	if b.get("tower", false):
		# podium with shops, a shaft, optionally a slimmer crown
		var hp := g + fh * 2.0
		_section(b, -w * 0.5, w * 0.5, -d * 0.5, d * 0.5, 0.0, hp, wall, 2, fh, g, bay, "flat")
		var sw := w * 0.8
		var sd := d * 0.78
		var hs := h * 0.74 if b["setback"] else h
		_section(b, -sw * 0.5, sw * 0.5, -sd * 0.5, sd * 0.5, hp, hs, wall, style, fh, 0.0, bay, "flat", hp)
		if b["setback"]:
			var cw := w * 0.56
			var cd := d * 0.54
			_section(b, -cw * 0.5, cw * 0.5, -cd * 0.5, cd * 0.5, hs, h, wall, style, fh, 0.0, bay, "flat", hp)
		return
	_section(b, -w * 0.5, w * 0.5, -d * 0.5, d * 0.5, 0.0, h, wall, style, fh, g, bay, String(b["roof"]))


## A box section between local x0..x1 (along the street) and z0..z1 (model -Z = front), from y0 to y1 above the
## building's ground. Window storeys are counted from `base` (the bottom of the storey grid).
func _section(b: Dictionary, x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, wall: String,
		style: int, fh: float, g: float, bay: float, roof: String, base := 0.0) -> void:
	var lo := -FOOT if y0 <= 0.0 else y0 - 0.2
	var top := y1 - 0.35
	var wall_top := y1 + (PARAPET if roof == "flat" else 0.0)
	var corners := [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	var cc := Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5)
	for i in 4:
		var a: Vector2 = corners[i]
		var e: Vector2 = corners[(i + 1) % 4]
		var length := a.distance_to(e)
		var nb := maxi(1, int(round(length / bay)))
		var wbay := length / nb
		_wall(a, e, cc, lo, wall_top, wall, style, fh, g, top, wbay, i, base)
	var boxes: Array = b["boxes"]
	var wc := _w(cc)
	boxes.append([wc.x, _y + (lo + wall_top) * 0.5, wc.y, x1 - x0, wall_top - lo, z1 - z0, float(b["yaw"])])
	match roof:
		"flat":
			_flat_roof(x0, x1, z0, z1, y1, wall)
			if x1 - x0 > 9.0 and z1 - z0 > 9.0:
				var spots: Array = b["roof_spots"]
				var r := RandomNumberGenerator.new()
				r.seed = hash(Vector3(cc.x + _c.x, y1, cc.y + _c.y))
				for k in r.randi_range(1, 3):
					var q := Vector2(lerpf(x0 + 3.0, x1 - 3.0, r.randf()), lerpf(z0 + 3.0, z1 - 3.0, r.randf()))
					var wq := _w(q)
					spots.append([snappedf(wq.x, 0.01), snappedf(_y + y1, 0.01), snappedf(wq.y, 0.01),
						snappedf(float(b["yaw"]) + PI * 0.5 * r.randi_range(0, 3), 0.001)])
		"gable", "hip", "shed":
			_pitched(b, x0, x1, z0, z1, y1, wall, roof)
		_:
			_flat_roof(x0, x1, z0, z1, y1, wall)


func _w(q: Vector2) -> Vector2:
	return _c + _t * q.x + _n * q.y


func _v3(q: Vector2, h: float) -> Vector3:
	var p := _w(q)
	return Vector3(p.x, _y + h, p.y)


func _st(mat: String) -> SurfaceTool:
	if not _sts.has(_key):
		_sts[_key] = {}
		_tris[_key] = 0
	var by: Dictionary = _sts[_key]
	var st: SurfaceTool = by.get(mat)
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		by[mat] = st
	return st


## Quad a-b-c-d (any winding; turned to face `n`), per-corner wall uv.
func _quad(mat: String, p: Array, uv: Array, n: Vector3, style: int, info: Color, bay: float) -> void:
	var st := _st(mat)
	var order := [0, 1, 2, 0, 2, 3]
	var v0: Vector3 = p[0]
	var v1: Vector3 = p[1]
	var v2: Vector3 = p[2]
	# Godot front faces wind clockwise: (b - a) x (c - a) points away from the viewer
	if (v1 - v0).cross(v2 - v0).dot(n) > 0.0:
		order = [0, 2, 1, 0, 3, 2]
	var tint := _tint
	if mat.begins_with("roof"):
		tint = _roof_tint(mat)
	for k: int in order:
		st.set_normal(n)
		st.set_uv(uv[k])
		st.set_uv2(Vector2(_seed, bay))
		st.set_color(Color(tint.r, tint.g, tint.b, (float(style) + 0.01) / 8.0))
		st.set_custom(0, info)
		st.add_vertex(p[k])
	_tris[_key] = int(_tris[_key]) + 2


## Roof colours by material, varied per building (gravel roofs grey, tiles terracotta, slate blue-grey).
func _roof_tint(mat: String) -> Color:
	var v := 0.88 + 0.24 * fposmod(_seed * 7.31, 1.0)
	match mat:
		"roof_flat":
			return Color(0.5, 0.49, 0.47) * v
		"roof_roof_tile":
			return Color(0.72, 0.36, 0.25).lerp(Color(0.6, 0.42, 0.3), fposmod(_seed * 3.7, 1.0)) * v
		"roof_roof_slate":
			return Color(0.36, 0.38, 0.42) * v
		_:
			return Color(0.6, 0.63, 0.64).lerp(Color(0.44, 0.52, 0.56), fposmod(_seed * 5.3, 1.0)) * v


func _wall(a: Vector2, e: Vector2, cc: Vector2, y0: float, y1: float, mat: String, style: int, fh: float, g: float,
		top: float, bay: float, idx: int, base: float) -> void:
	var length := a.distance_to(e)
	# outward = away from the section centre
	var wa := _w(a)
	var we := _w(e)
	var wd := (we - wa).normalized()
	var wn := Vector2(wd.y, -wd.x)
	var mid := (wa + we) * 0.5
	var centre := _w(cc)
	if wn.dot(mid - centre) < 0.0:
		wn = -wn
	var n := Vector3(wn.x, 0.0, wn.y)
	var info := Color(fh, g, top - base, float(idx))
	var yb := y0 - base
	var yt := y1 - base
	_quad(mat, [_v3(a, y0), _v3(e, y0), _v3(e, y1), _v3(a, y1)],
		[Vector2(0.0, yb), Vector2(length, yb), Vector2(length, yt), Vector2(0.0, yt)], n, style, info, bay)


## Gravel roof inside a parapet (inner faces and coping in the wall set).
func _flat_roof(x0: float, x1: float, z0: float, z1: float, y: float, wall: String) -> void:
	var up := Vector3.UP
	var info := Color(3.0, 0.0, -10.0, 0.0)
	var i := 0.3
	var ps := [Vector2(x0 + i, z0 + i), Vector2(x1 - i, z0 + i), Vector2(x1 - i, z1 - i), Vector2(x0 + i, z1 - i)]
	var uv: Array = []
	for q: Vector2 in ps:
		var wq := _w(q)
		uv.append(Vector2(wq.x, wq.y))
	_quad("roof_flat", [_v3(ps[0], y), _v3(ps[1], y), _v3(ps[2], y), _v3(ps[3], y)], uv, up, 0, info, 3.0)
	# parapet: inner faces and coping
	var outer := [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	var yt := y + PARAPET
	for k in 4:
		var a: Vector2 = ps[k]
		var e: Vector2 = ps[(k + 1) % 4]
		var oa: Vector2 = outer[k]
		var oe: Vector2 = outer[(k + 1) % 4]
		var inward := ((_w((ps[0] + ps[2]) * 0.5)) - _w((a + e) * 0.5)).normalized()
		var length := a.distance_to(e)
		_quad(wall, [_v3(a, y), _v3(e, y), _v3(e, yt), _v3(a, yt)],
			[Vector2(0, 0), Vector2(length, 0), Vector2(length, PARAPET), Vector2(0, PARAPET)],
			Vector3(inward.x, 0, inward.y), 0, info, 3.0)
		_quad(wall, [_v3(oa, yt), _v3(oe, yt), _v3(e, yt), _v3(a, yt)],
			[Vector2(0, 0), Vector2(length, 0), Vector2(length, 0.3), Vector2(0, 0.3)], up, 0, info, 3.0)


## Gable (ridge along the longer side), hip, or shallow shed-style gable roofs with 0.4 m eaves; the gable ends
## are wall-material triangles.
func _pitched(b: Dictionary, x0: float, x1: float, z0: float, z1: float, y: float, wall: String, kind: String) -> void:
	var mat := "roof_" + String(b["roof_set"])
	var rise := float(b["rise"])
	if kind == "shed":
		rise = minf(rise, 2.5)
	var e := 0.4
	var along_x := (x1 - x0) >= (z1 - z0)
	var info := Color(3.0, 0.0, -10.0, 0.0)
	# work in a frame where the ridge runs along u (local x or z)
	var ua := x0 if along_x else z0
	var ub := x1 if along_x else z1
	var va := z0 if along_x else x0
	var vb := z1 if along_x else x1
	var L := func(u: float, v: float) -> Vector2: return Vector2(u, v) if along_x else Vector2(v, u)
	var vm := (va + vb) * 0.5
	var hip := (vb - va) * 0.5 if kind == "hip" else 0.0
	var r0: Vector2 = L.call(ua + hip, vm)
	var r1: Vector2 = L.call(ub - hip, vm)
	var yr := y + rise
	var ye := y - e * rise / maxf((vb - va) * 0.5, 0.1)
	for sv: float in [-1.0, 1.0]:
		var ve := (va - e) if sv < 0 else (vb + e)
		var p0: Vector2 = L.call(ua - e, ve)
		var p1: Vector2 = L.call(ub + e, ve)
		var pts := [_v3(p0, ye), _v3(p1, ye), _v3(r1, yr), _v3(r0, yr)]
		var nrm: Vector3 = ((pts[1] - pts[0]).cross(pts[3] - pts[0])).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		var slope := Vector2(_w(r0) - _w(p0)).length()
		var span := (ub - ua) + 2.0 * e
		_quad(mat, pts, [Vector2(0, 0), Vector2(span, 0), Vector2(span - hip, slope), Vector2(hip, slope)], nrm, 0,
			info, 3.0)
	for su: float in [-1.0, 1.0]:
		var uu := ua if su < 0 else ub
		var r: Vector2 = r0 if su < 0 else r1
		if kind == "hip":
			var a: Vector2 = L.call(uu - su * e, va - e)
			var c: Vector2 = L.call(uu - su * e, vb + e)
			var pts := [_v3(a, ye), _v3(c, ye), _v3(r, yr), _v3(r, yr)]
			var nrm: Vector3 = ((pts[1] - pts[0]).cross(pts[2] - pts[0])).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			var span := (vb - va) + 2.0 * e
			_quad(mat, pts, [Vector2(0, 0), Vector2(span, 0), Vector2(span * 0.5, hip), Vector2(span * 0.5, hip)], nrm,
				0, info, 3.0)
		else:
			# gable triangle in the wall set, flush with the wall
			var a2: Vector2 = L.call(uu, va)
			var c2: Vector2 = L.call(uu, vb)
			var mid: Vector2 = L.call(uu, vm)
			var out := _w(L.call(uu + su, vm)) - _w(mid)
			var n := Vector3(out.x, 0, out.y).normalized()
			var wdt := vb - va
			_quad(wall, [_v3(a2, y), _v3(c2, y), _v3(mid, yr), _v3(mid, yr)],
				[Vector2(0, 0), Vector2(wdt, 0), Vector2(wdt * 0.5, rise), Vector2(wdt * 0.5, rise)], n, 0, info, 3.0)
