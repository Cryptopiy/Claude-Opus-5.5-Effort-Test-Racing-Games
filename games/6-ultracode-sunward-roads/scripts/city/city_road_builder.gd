extends RefCounted
## Velmora street geometry beside the road surfaces RoadBuilder makes: kerbs and pavements along the city roads,
## planted medians, the paved surface of every intersection node with its kerbed corners, roundabout islands and
## the kerbed corners of city T-junctions. Runs on RoadBuilder's worker threads and pushes mesh / collider items
## through RoadBuilder._push (kinds "walk" = city_paving material, "road" = road material).
##
## Kerb decision (docs/CITY_DESIGN.md 5.6): the visible kerb is a 14 cm vertical step, but its collider is a
## 0.5 m chamfer up to the pavement, so a car that runs onto the pavement climbs it instead of snagging a wheel
## on a vertical edge (the car physics stay untouched). Pavements and islands collide on layer 1 like roads.

const CityLayout := preload("res://scripts/city/city_layout.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")

const KERB_H := 0.14          # kerb height above the gutter
const KERB_TOP := 0.22        # width of the kerb stone
const KERB_CHAMFER := 0.5     # collider ramp width
const SKIRT := 0.7            # soil skirt behind the pavement
const PIECE_M := 120.0        # pavement mesh piece length
const ISLAND_H := 0.16

const K_COL := Color(1, 0, 0, 1)
const P_COL := Color(0, 0, 0, 1)
const G_COL := Color(0, 1, 0, 1)
const S_COL := Color(0, 0, 1, 1)


class Buf:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var faces := PackedVector3Array()
	var origin := Vector3.ZERO

	func empty() -> bool:
		return idx.is_empty()


# ------------------------------------------------------------------ pavement intervals

## Along-road intervals [s0, s1] (metres) where the pavement on `side` (+1 right, -1 left) is interrupted: the mouths
## of T-junctions on this road and the stretch of a T child that runs into its parent. Also used by the pedestrians.
static func walk_gaps(net: RoadNetwork, r: RoadNetwork.Road, side: float) -> Array:
	var gaps: Array = []
	if r.rb_node != "" and side == _island_side(r):
		gaps.append([-1.0, r.length + 1.0])
		return gaps
	for jd: Dictionary in net.junctions:
		if jd["parent"] == r.id:
			var child := net.get_road(jd["child"])
			if child == null:
				continue
			var jc := RoadBuilder.junction_corners(r, child, jd)
			if float(jc["side"]) != side:
				continue
			var s_par: float = jc["s_par"]
			var p0: Vector3 = jc["p0"]
			var t: Vector2 = jc["t"]
			var lo := INF
			var hi := -INF
			for arc: Dictionary in jc["arcs"]:
				var st: Vector2 = (arc["a"] as Vector2) + (arc["up"] as Vector2) * float(arc["radius"])
				var s := s_par + (st - Vector2(p0.x, p0.z)).dot(t)
				lo = minf(lo, s)
				hi = maxf(hi, s)
			var ec := child.kerb_hw() + 6.0
			if lo == INF:
				lo = s_par - ec
				hi = s_par + ec
			elif lo == hi:
				lo = minf(lo, s_par - ec)
				hi = maxf(hi, s_par + ec)
			gaps.append([lo, hi])
		elif jd["child"] == r.id:
			var parent := net.get_road(jd["parent"])
			if parent == null:
				continue
			var jc2 := RoadBuilder.junction_corners(parent, r, jd)
			var c0: Vector2 = jc2["c0"]
			var d: Vector2 = jc2["d"]
			var cut := parent.kerb_hw() + 6.0
			for arc: Dictionary in jc2["arcs"]:
				var en: Vector2 = (arc["a"] as Vector2) + (arc["uc"] as Vector2) * float(arc["radius"])
				cut = maxf(cut, (en - c0).dot(d))
			if int(jd["child_end"]) == 0:
				gaps.append([-1.0, cut])
			else:
				gaps.append([r.length - cut, r.length + 1.0])
	return gaps


static func _island_side(r: RoadNetwork.Road) -> float:
	# The circulatory loop's centre lies on one side of its travel direction.
	var c := Vector3.ZERO
	for p in r.pos:
		c += p
	c /= float(r.count())
	var rt := r.right_at(0.0)
	return 1.0 if (c - r.pos[0]).dot(rt) > 0.0 else -1.0


static func _in_gap(gaps: Array, s: float) -> bool:
	for g: Array in gaps:
		if s > float(g[0]) and s < float(g[1]):
			return true
	return false


## Row positions (metres) of the pavement of one side: every sample outside the gaps plus the gap boundaries.
static func walk_rows(r: RoadNetwork.Road, gaps: Array) -> PackedFloat32Array:
	var ss: Array[float] = []
	var n := r.count()
	var last := r.length if not r.loop else float(n) * r.ds
	for i in n:
		ss.append(float(i) * r.ds)
	if r.loop:
		ss.append(last)
	for g: Array in gaps:
		for v: float in [float(g[0]), float(g[1])]:
			if v > 0.0 and v < last:
				ss.append(v)
	ss.sort()
	var out := PackedFloat32Array()
	for s in ss:
		if _in_gap(gaps, s):
			continue
		if out.size() > 0 and s - out[out.size() - 1] < 0.05:
			continue
		out.append(s)
	return out


# ------------------------------------------------------------------ profiles

## Visible cross-section segments relative to the kerb line (l = metres outward, y = up): kerb face, kerb top,
## pavement, soil skirt.
static func _walk_prof(w: float) -> Array:
	return [
		[[0.0, -0.06, K_COL], [0.0, KERB_H, K_COL]],
		[[0.0, KERB_H, K_COL], [KERB_TOP, KERB_H, K_COL]],
		[[KERB_TOP, KERB_H, P_COL], [w, KERB_H, P_COL]],
		[[w, KERB_H, P_COL], [w + SKIRT, -0.3, S_COL]],
	]


static func _walk_coll(w: float) -> Array:
	return [[-0.05, -0.02], [KERB_CHAMFER, KERB_H], [w, KERB_H], [w + SKIRT, -0.3]]


enum { WALK, MEDIAN, ISLAND }


static func _prof(kind: int, w: float) -> Array:
	match kind:
		MEDIAN:
			return _median_prof(w)
		ISLAND:
			return _island_prof(w)
	return _walk_prof(w)


static func _coll(kind: int, w: float) -> Array:
	match kind:
		MEDIAN:
			return _median_coll(w)
		ISLAND:
			return _island_coll(w)
	return _walk_coll(w)


## Appends a ribbon: rows = [{k: kerb point, out: outward unit, along, w, link}], `flip` when `out` points to the
## left of the row direction (columns are then emitted in reverse so every face points up / outward).
static func _ribbon(buf: Buf, rows: Array, kind: int, flip: bool, collide := true) -> void:
	if rows.size() < 2:
		return
	var prof0: Array = _prof(kind, float(rows[0]["w"]))
	for seg_i in prof0.size():
		var prev := -1
		for ri in rows.size():
			var row: Dictionary = rows[ri]
			var seg: Array = _prof(kind, float(row["w"]))[seg_i]
			var pts := seg.duplicate()
			if flip:
				pts.reverse()
			var base := buf.verts.size()
			var k: Vector3 = row["k"]
			var out: Vector3 = row["out"]
			for p: Array in pts:
				var l: float = p[0]
				buf.verts.append(k + out * l + Vector3(0, float(p[1]), 0) - buf.origin)
				buf.colors.append(p[2])
				buf.uvs.append(Vector2(l, float(row["along"])))
			if prev >= 0 and bool(row["link"]):
				var m := pts.size()
				for c in m - 1:
					var a := prev + c
					var b := a + 1
					var cc := base + c
					var d := cc + 1
					buf.idx.append_array([a, cc, b, b, cc, d])
			prev = base
	if not collide:
		return
	var prev_c: Array = []
	for ri in rows.size():
		var row2: Dictionary = rows[ri]
		var cp: Array = _coll(kind, float(row2["w"]))
		if flip:
			cp = cp.duplicate()
			cp.reverse()
		var k2: Vector3 = row2["k"]
		var out2: Vector3 = row2["out"]
		var cur: Array = []
		for p2: Array in cp:
			cur.append(k2 + out2 * float(p2[0]) + Vector3(0, float(p2[1]), 0) - buf.origin)
		if not prev_c.is_empty() and bool(row2["link"]):
			for c2 in cur.size() - 1:
				buf.faces.append_array([prev_c[c2], cur[c2], prev_c[c2 + 1], prev_c[c2 + 1], cur[c2], cur[c2 + 1]])
		prev_c = cur


static func _flush(rb: Object, buf: Buf, kind := "walk", collide := true) -> void:
	if buf.empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = buf.verts
	arrays[Mesh.ARRAY_NORMAL] = RoadBuilder._recompute_normals(buf.verts, buf.idx)
	arrays[Mesh.ARRAY_TEX_UV] = buf.uvs
	arrays[Mesh.ARRAY_COLOR] = buf.colors
	arrays[Mesh.ARRAY_INDEX] = buf.idx
	var item := {"kind": kind, "arrays": arrays, "origin": buf.origin, "surface": &"concrete", "road_id": "city_walk"}
	if collide and not buf.faces.is_empty():
		item["faces"] = buf.faces
	rb.call("_push", item)


# ------------------------------------------------------------------ along roads

static func build_road_extras(rb: Object, net: RoadNetwork, r: RoadNetwork.Road) -> void:
	if r.walk > 0.0:
		for side: float in [-1.0, 1.0]:
			_build_walk_side(rb, net, r, side)
	if r.median > 0.0:
		_build_median(rb, net, r)


static func _build_walk_side(rb: Object, net: RoadNetwork, r: RoadNetwork.Road, side: float) -> void:
	var gaps := walk_gaps(net, r, side)
	var ss := walk_rows(r, gaps)
	if ss.size() < 2:
		return
	var e := r.kerb_hw()
	var buf := Buf.new()
	buf.origin = Vector3(r.pos[0].x, 0.0, r.pos[0].z)
	var rows: Array = []
	var piece_start := ss[0]
	for k in ss.size():
		var s := ss[k]
		var link := k > 0 and not _in_gap(gaps, (ss[k - 1] + s) * 0.5)
		var p := r.point_at(s)
		var rt := r.right_at(s)
		var bank := r.bank_at(s)
		var kp := p + rt * side * e + Vector3(0, side * e * bank, 0)
		rows.append({"k": kp, "out": rt * side, "along": s, "w": r.walk, "link": link})
		if s - piece_start > PIECE_M and k < ss.size() - 1:
			_ribbon(buf, rows, WALK, side < 0.0)
			_flush(rb, buf)
			buf = Buf.new()
			buf.origin = Vector3(p.x, 0.0, p.z)
			var last: Dictionary = rows[rows.size() - 1].duplicate()
			last["link"] = false
			rows = [last]
			piece_start = s
	_ribbon(buf, rows, WALK, side < 0.0)
	_flush(rb, buf)


static func _median_prof(w: float) -> Array:
	var h := w * 0.5
	return [
		[[-h, -0.06, K_COL], [-h, ISLAND_H, K_COL]],
		[[-h, ISLAND_H, K_COL], [-h + KERB_TOP, ISLAND_H, K_COL]],
		[[-h + KERB_TOP, ISLAND_H + 0.02, G_COL], [h - KERB_TOP, ISLAND_H + 0.02, G_COL]],
		[[h - KERB_TOP, ISLAND_H, K_COL], [h, ISLAND_H, K_COL]],
		[[h, ISLAND_H, K_COL], [h, -0.06, K_COL]],
	]


static func _median_coll(w: float) -> Array:
	var h := w * 0.5
	return [[-h - 0.4, -0.02], [-h + 0.1, ISLAND_H], [h - 0.1, ISLAND_H], [h + 0.4, -0.02]]


static func _build_median(rb: Object, net: RoadNetwork, r: RoadNetwork.Road) -> void:
	# Noses stand back from both ends, behind the zebra if there is one (turning paths stay clear).
	var f := CityRules.end_flags(net.nodes, r.id, r.oneway, r.j_start, r.j_end)
	var s0 := 3.4 if (f & 32) != 0 else 1.5
	var s1 := r.length - (3.4 if (f & 64) != 0 else 1.5)
	if s1 - s0 < 6.0:
		return
	var buf := Buf.new()
	buf.origin = Vector3(r.pos[0].x, 0.0, r.pos[0].z)
	var rows: Array = []
	var ss: Array[float] = [s0]
	var s := ceilf(s0 / r.ds) * r.ds
	while s < s1:
		ss.append(s)
		s += r.ds
	ss.append(s1)
	var piece_start := s0
	for k in ss.size():
		var sv := ss[k]
		var p := r.point_at(sv)
		rows.append({"k": p, "out": r.right_at(sv), "along": sv, "w": r.median, "link": k > 0})
		if sv - piece_start > PIECE_M and k < ss.size() - 1:
			_ribbon(buf, rows, MEDIAN, false)
			_flush(rb, buf)
			buf = Buf.new()
			buf.origin = Vector3(p.x, 0.0, p.z)
			var last: Dictionary = rows[rows.size() - 1].duplicate()
			last["link"] = false
			rows = [last]
			piece_start = sv
	_ribbon(buf, rows, MEDIAN, false)
	# End caps (flat nose faces).
	for end in 2:
		var sv2 := s0 if end == 0 else s1
		var p2 := r.point_at(sv2)
		var rt2 := r.right_at(sv2)
		var fwd := Vector3(rt2.z, 0, -rt2.x) * (-1.0 if end == 0 else 1.0)
		var h := r.median * 0.5
		var b := buf.verts.size()
		for q: Vector3 in [p2 - rt2 * h + Vector3(0, -0.06, 0), p2 - rt2 * h + Vector3(0, ISLAND_H, 0),
				p2 + rt2 * h + Vector3(0, ISLAND_H, 0), p2 + rt2 * h + Vector3(0, -0.06, 0)]:
			buf.verts.append(q - buf.origin)
			buf.colors.append(K_COL)
			buf.uvs.append(Vector2(0, sv2))
		var tri := [b, b + 1, b + 2, b, b + 2, b + 3]
		var v0 := buf.verts[b]
		var v1 := buf.verts[b + 1]
		var v2 := buf.verts[b + 2]
		if (v1 - v0).cross(v2 - v0).dot(fwd) < 0.0:
			tri = [b, b + 2, b + 1, b, b + 3, b + 2]
		buf.idx.append_array(tri)
	_flush(rb, buf)


# ------------------------------------------------------------------ nodes

static func _arm_dir(arm: Dictionary) -> Vector2:
	var d: Array = arm["dir"]
	return Vector2(float(d[0]), float(d[1])).normalized()


static func _perp(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


static func _line_hit(p: Vector2, d: Vector2, q: Vector2, e: Vector2) -> Vector2:
	var den := d.x * e.y - d.y * e.x
	if absf(den) < 1e-4:
		return Vector2.INF
	var t := ((q.x - p.x) * e.y - (q.y - p.y) * e.x) / den
	return p + d * t


## Corner curves of a node: for each pair of neighbouring arms (by angle) the kerb line from arm i's left kerb
## point to arm j's right kerb point: {pts: PackedVector2Array, a: arm i, b: arm j}. Also returns the arms sorted.
static func node_corners(node: Dictionary) -> Dictionary:
	var arms: Array = (node["arms"] as Array).duplicate()
	arms.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _arm_dir(x).angle() < _arm_dir(y).angle())
	var corners: Array = []
	var n := arms.size()
	for i in n:
		var ai: Dictionary = arms[i]
		var aj: Dictionary = arms[(i + 1) % n]
		var di := _arm_dir(ai)
		var dj := _arm_dir(aj)
		var mi := Vector2(float(ai["pos"][0]), float(ai["pos"][2]))
		var mj := Vector2(float(aj["pos"][0]), float(aj["pos"][2]))
		var p1 := mi + _perp(di) * float(ai["hw"])
		var p2 := mj - _perp(dj) * float(aj["hw"])
		var gap := fposmod(dj.angle() - di.angle(), TAU)
		if n == 1:
			gap = TAU
		var pts := PackedVector2Array()
		var c := _line_hit(p1, di, p2, dj)
		var ok := gap < deg_to_rad(168.0) and c != Vector2.INF and (c - p1).dot(di) < 0.5 and (c - p2).dot(dj) < 0.5
		var steps := 8 if ok else 4
		for k in steps + 1:
			var t := float(k) / steps
			if ok:
				pts.append(p1 * (1.0 - t) * (1.0 - t) + c * 2.0 * t * (1.0 - t) + p2 * t * t)
			else:
				pts.append(p1.lerp(p2, t))
		corners.append({"pts": pts, "a": ai, "b": aj})
	return {"arms": arms, "corners": corners}


static func build_nodes(rb: Object, net: RoadNetwork) -> void:
	var surf := Buf.new()
	var walk := Buf.new()
	for nd: Dictionary in net.nodes:
		if int(nd["kind"]) == CityLayout.Kind.ROUNDABOUT:
			_build_island(rb, net, nd, walk)
			continue
		if (nd["arms"] as Array).size() < 2:
			continue
		_build_node(net, nd, surf, walk)
	_flush_surface(rb, surf)
	_flush(rb, walk)
	_build_t_corners(rb, net)


static func _arm_dy(arm: Dictionary) -> float:
	var x := float(arm["pos"][0])
	var z := float(arm["pos"][2])
	return float(arm["pos"][1]) - CityLayout.ground_y(x, z)


static func _build_node(net: RoadNetwork, nd: Dictionary, surf: Buf, walk: Buf) -> void:
	var nc := node_corners(nd)
	var arms: Array = nc["arms"]
	var centre := Vector2(float(nd["pos"][0]), float(nd["pos"][2]))
	var dy_mean := 0.0
	for a: Dictionary in arms:
		dy_mean += _arm_dy(a)
	dy_mean /= float(arms.size())
	# Carriageway polygon in angular order: arm i right kerb, arm i left kerb, corner points, next arm ...
	var ring := PackedVector3Array()
	for ci in arms.size():
		var cr: Dictionary = nc["corners"][ci]
		var ai: Dictionary = cr["a"]
		var aj: Dictionary = cr["b"]
		var di := _arm_dir(ai)
		var mi := Vector2(float(ai["pos"][0]), float(ai["pos"][2]))
		var yi := float(ai["pos"][1])
		ring.append(_v3(mi - _perp(di) * float(ai["hw"]), yi))
		var pts: PackedVector2Array = cr["pts"]
		var dyi := _arm_dy(ai)
		var dyj := _arm_dy(aj)
		for k in pts.size():
			var t := float(k) / float(pts.size() - 1)
			var y := CityLayout.ground_y(pts[k].x, pts[k].y) + lerpf(dyi, dyj, t)
			if k == pts.size() - 1:
				continue   # the next arm's right kerb point
			ring.append(_v3(pts[k], y if k > 0 else yi))
		# Pavement around the corner.
		var wi := _road_walk(net, String(ai["road"]))
		var wj := _road_walk(net, String(aj["road"]))
		_corner_walk(walk, pts, centre, wi, wj, dyi, dyj)
	var c3 := _v3(centre, CityLayout.ground_y(centre.x, centre.y) + dy_mean)
	var b := surf.verts.size()
	surf.verts.append(c3 - surf.origin)
	surf.colors.append(Color(0, 0, 0, 1))
	surf.uvs.append(Vector2(0.5, centre.y / 4.0))
	for p in ring:
		surf.verts.append(p - surf.origin)
		surf.colors.append(Color(0, 0, 0, 1))
		surf.uvs.append(Vector2(0.5, p.z / 4.0))
	var m := ring.size()
	for k in m:
		var i1 := b + 1 + k
		var i2 := b + 1 + (k + 1) % m
		var va := surf.verts[b]
		var vb := surf.verts[i1]
		var vc := surf.verts[i2]
		if (vc - va).cross(vb - va).y > 0.0:
			surf.idx.append_array([b, i1, i2])
			surf.faces.append_array([va, vb, vc])
		else:
			surf.idx.append_array([b, i2, i1])
			surf.faces.append_array([va, vc, vb])


static func _road_walk(net: RoadNetwork, id: String) -> float:
	var r := net.get_road(id)
	if r == null or r.walk <= 0.0:
		return 1.2
	return r.walk


## Pavement ribbon along a corner kerb polyline; the pavement lies on the side away from `centre`.
static func _corner_walk(buf: Buf, pts: PackedVector2Array, centre: Vector2, w0: float, w1: float, dy0: float, dy1: float) -> void:
	var n := pts.size()
	if n < 2:
		return
	var rows: Array = []
	var flip := false
	var acc := 0.0
	for k in n:
		var a := pts[maxi(k - 1, 0)]
		var b := pts[mini(k + 1, n - 1)]
		var t := (b - a).normalized()
		var rt := Vector2(-t.y, t.x)
		if k == 0:
			flip = rt.dot(pts[n / 2] - centre) < 0.0
		var out := rt * (-1.0 if flip else 1.0)
		if k > 0:
			acc += pts[k].distance_to(pts[k - 1])
		var f := float(k) / float(n - 1)
		var y := CityLayout.ground_y(pts[k].x, pts[k].y) + lerpf(dy0, dy1, f)
		rows.append({"k": _v3(pts[k], y), "out": Vector3(out.x, 0, out.y), "along": acc, "w": lerpf(w0, w1, f), "link": k > 0})
	_ribbon(buf, rows, WALK, flip)


static func _flush_surface(rb: Object, buf: Buf) -> void:
	if buf.empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = buf.verts
	var norms := PackedVector3Array()
	norms.resize(buf.verts.size())
	norms.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = buf.uvs
	arrays[Mesh.ARRAY_COLOR] = buf.colors
	arrays[Mesh.ARRAY_INDEX] = buf.idx
	rb.call("_push", {"kind": "road", "arrays": arrays, "origin": buf.origin, "faces": buf.faces, "surface": &"asphalt",
		"road_id": "city_node", "width": 8.0, "shoulder": 0.0, "lanes": 1, "marking": 0, "surface_kind": 0})


## Raised planted island in the middle of a roundabout (kerb ring + a low mound), solid on layer 1.
static func _build_island(rb: Object, net: RoadNetwork, nd: Dictionary, _walk: Buf) -> void:
	var loop := net.get_road(String(nd.get("loop", "")))
	if loop == null:
		return
	var c := Vector2(float(nd["pos"][0]), float(nd["pos"][2]))
	var rc: float = nd["r"]
	var ri := rc - loop.kerb_hw()
	if ri < 3.0:
		return
	var buf := Buf.new()
	buf.origin = Vector3(c.x, 0.0, c.y)
	var rows: Array = []
	var steps := 48
	for k in steps + 1:
		var a := TAU * float(k) / float(steps)
		var dirv := Vector2(cos(a), sin(a))
		var p := c + dirv * ri
		rows.append({"k": _v3(p, CityLayout.ground_y(p.x, p.y) + _arm_y_offset(loop)), "out": Vector3(-dirv.x, 0, -dirv.y),
			"along": a * ri, "w": ri, "link": k > 0})
	# Rows go by increasing angle; `out` (to the centre) is then on the right of travel.
	_ribbon(buf, rows, ISLAND, false)
	_flush(rb, buf)


static func _arm_y_offset(loop: RoadNetwork.Road) -> float:
	var p := loop.pos[0]
	return p.y - CityLayout.ground_y(p.x, p.z)


static func _island_prof(ri: float) -> Array:
	return [
		[[0.0, -0.06, K_COL], [0.0, ISLAND_H + 0.06, K_COL]],
		[[0.0, ISLAND_H + 0.06, K_COL], [0.35, ISLAND_H + 0.06, K_COL]],
		[[0.35, ISLAND_H + 0.08, G_COL], [ri * 0.45, ISLAND_H + 0.45, G_COL], [ri * 0.8, ISLAND_H + 0.75, G_COL], [ri - 0.05, ISLAND_H + 0.8, G_COL]],
	]


static func _island_coll(ri: float) -> Array:
	return [[-0.4, -0.02], [0.3, ISLAND_H + 0.06], [ri * 0.45, ISLAND_H + 0.45], [ri * 0.8, ISLAND_H + 0.75], [ri - 0.05, ISLAND_H + 0.8]]


# ------------------------------------------------------------------ T-junction corners

## Kerbed pavement corners around the fillet arcs of T-junctions with a city road.
static func _build_t_corners(rb: Object, net: RoadNetwork) -> void:
	var buf := Buf.new()
	for jd: Dictionary in net.junctions:
		var parent := net.get_road(jd["parent"])
		var child := net.get_road(jd["child"])
		if parent == null or child == null or not child.city:
			continue
		var jc := RoadBuilder.junction_corners(parent, child, jd)
		var p0: Vector3 = jc["p0"]
		var s_par: float = jc["s_par"]
		var t: Vector2 = jc["t"]
		var side: float = jc["side"]
		var ep: float = jc["ep"]
		var c0: Vector2 = jc["c0"]
		var d: Vector2 = jc["d"]
		var nc: Vector2 = jc["nc"]
		var end_i: int = jc["end_i"]
		var cs0 := float(end_i) * child.ds
		var cdir := 1.0 if end_i == 0 else -1.0
		var wp := parent.walk if parent.walk > 0.0 else 1.2
		for arc: Dictionary in jc["arcs"]:
			var a: Vector2 = arc["a"]
			var up: Vector2 = arc["up"]
			var uc: Vector2 = arc["uc"]
			var o: Vector2 = arc["o"]
			var radius: float = arc["radius"]
			var start_v := (a + up * radius) - o
			var end_v := (a + uc * radius) - o
			var a0 := atan2(start_v.y, start_v.x)
			var da := wrapf(atan2(end_v.y, end_v.x) - a0, -PI, PI)
			var steps := 8
			var rows: Array = []
			var flip := da < 0.0   # increasing angle: the centre `o` (pavement side) is on the right of travel
			for k in steps + 1:
				var f := float(k) / steps
				var aa := a0 + da * f
				var q := o + Vector2(cos(aa), sin(aa)) * radius
				var py := parent.surface_point(s_par + (q - Vector2(p0.x, p0.z)).dot(t), side * ep).y
				var lat_c := (q - c0).dot(nc) * cdir
				var cy := child.surface_point(clampf(cs0 + cdir * (q - c0).dot(d), 0.0, child.length), lat_c).y
				var out := (o - q).normalized()
				rows.append({"k": _v3(q, lerpf(py, cy, f) - 0.012), "out": Vector3(out.x, 0, out.y), "along": radius * absf(da) * f,
					"w": lerpf(wp, child.walk, f), "link": k > 0})
			_ribbon(buf, rows, WALK, flip)
	_flush(rb, buf)
