extends RefCounted
## Velmora's walking network for the pedestrians (built once by PedestrianManager when the city exists):
##   - pavements along both sides of every city street (split where a T-junction mouth interrupts them, the same
##     gaps CityRoadBuilder leaves in the pavement mesh), ending level with the zebra at an intersection node;
##   - the corner pavements of every node (CityRoadBuilder.node_corners, offset to the middle of the pavement);
##   - a zebra crossing over every arm that has one (CityRules.arm_zebra): people wait at the kerb until the
##     pedestrian signal shows WALK (signal nodes) or there is a safe gap (other nodes), and while they are on it
##     the zebra is reserved (Game.city.zebra_peds) so no vehicle enters the node towards it (node_control.gd);
##   - the kerbed corners of city T-junctions and other loose pavement ends (stitched when the link stays off the
##     carriageway);
##   - walks across the squares and the park (loops and diagonals that keep off roads, buildings and fountains).
## Paths meet at hubs; a person at the end of a path takes another path of the hub (or turns back at a dead end).
## Also lists the city's places for people: benches, bus shelters, shop doors, square and station crowds.
## No geometry, no colliders: the pavements are CityRoadBuilder's meshes.

const Paths := preload("res://scripts/pedestrians/pedestrian_paths.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")
const CityLayout := preload("res://scripts/city/city_layout.gd")
const CityRoadBuilder := preload("res://scripts/city/city_road_builder.gd")
const CityTransit := preload("res://scripts/city/city_transit.gd")
const CityItems := preload("res://scripts/city/city_items.gd")
const PropLibrary := preload("res://scripts/world/prop_library.gd")

enum PathKind { PAVEMENT, CORNER, CROSSING, PLAZA }

## Zebra centre from the road end (road.gdshader paints the stripes 0.4 .. 3.1 m from it).
const ZEBRA_S := 1.75
const KERB_H := 0.14
const STEP := 3.0
const HUB_SNAP := 0.7
const STITCH_MAX := 18.0
const MIN_RUN := 6.0

var paths: Array[Paths.Path] = []
## hub -> path * 2 + end
var hubs: Array[PackedInt32Array] = []
## {pos: Vector3, yaw, kind: "sit" | "stand" | "talk", n (talk circle size), lift (seat above the spot), area}
var spots: Array[Dictionary] = []
## Building footprints (centre xz, half extents, yaw) and solid props (centre xz, radius) to keep people out of.
var _boxes: Array = []
var _solids: Array = []
var _net: RoadNetwork
var _data: WorldData
var _world: Node
var _hub_pos := PackedVector3Array()


func build(world: Node) -> bool:
	_world = world
	_data = world.data
	_net = _data.network
	var has_city := false
	for r: RoadNetwork.Road in _net.roads:
		if r.city:
			has_city = true
			break
	if not has_city:
		return false
	var cd := CityItems.load_data()
	_read_obstacles(cd)
	for r: RoadNetwork.Road in _net.roads:
		if r.city and r.walk > 0.0:
			_pavements(r)
	for nd: Dictionary in _net.nodes:
		if int(nd["kind"]) == CityLayout.Kind.ROUNDABOUT or (nd["arms"] as Array).size() < 2:
			continue
		_corners(nd)
		_crossings(nd)
	_link_hubs()
	_stitch()
	_squares()
	_link_hubs()
	_spots(cd)
	return not paths.is_empty()


# ------------------------------------------------------------------ pavements

func _walk_point(r: RoadNetwork.Road, s: float, side: float) -> Vector3:
	var p := r.point_at(s)
	var rt := r.right_at(s)
	var e := r.kerb_hw()
	var q := p + rt * side * (e + r.walk * 0.5)
	q.y = p.y + side * e * r.bank_at(s) + KERB_H
	return q


func _node_end(j: Dictionary) -> bool:
	return j.has("node")


func _pavements(r: RoadNetwork.Road) -> void:
	var s0 := ZEBRA_S if _node_end(r.j_start) else 0.0
	var s1 := r.length - (ZEBRA_S if _node_end(r.j_end) else 0.0)
	if r.loop:
		s0 = 0.0
		s1 = r.length
	for side: float in [1.0, -1.0]:
		var gaps := CityRoadBuilder.walk_gaps(_net, r, side)
		var run: Array[Vector3] = []
		var ss: Array[float] = []
		var s := s0
		while s < s1 - 0.01:
			ss.append(s)
			s += STEP
		ss.append(s1)
		for g: Array in gaps:
			for v: float in [float(g[0]), float(g[1])]:
				if v > s0 and v < s1:
					ss.append(v)
		ss.sort()
		var prev := -INF
		for sv in ss:
			if sv - prev < 0.3:
				continue
			var blocked := CityRoadBuilder._in_gap(gaps, sv) or (prev > -INF and CityRoadBuilder._in_gap(gaps, (prev + sv) * 0.5))
			if blocked:
				_flush_run(run, r, side, PathKind.PAVEMENT)
				run = []
				if CityRoadBuilder._in_gap(gaps, sv):
					prev = sv
					continue
			run.append(_walk_point(r, sv, side))
			prev = sv
		_flush_run(run, r, side, PathKind.PAVEMENT)


func _flush_run(run: Array[Vector3], r: RoadNetwork.Road, side: float, kind: int, area := "") -> void:
	if run.size() < 2:
		return
	var p := Paths.Path.new()
	for q in run:
		p.pts.append(q)
	p.finish()
	if p.length < MIN_RUN:
		return
	p.kind = kind
	p.area = area
	if r != null:
		p.road_id = r.id
		p.side = int(side)
		p.half_w = maxf(r.walk * 0.5, 0.6)
	else:
		p.half_w = 1.6
	paths.append(p)


# ------------------------------------------------------------------ nodes

func _corners(nd: Dictionary) -> void:
	var nc := CityRoadBuilder.node_corners(nd)
	var centre := Vector2(float(nd["pos"][0]), float(nd["pos"][2]))
	for cr: Dictionary in nc["corners"]:
		var ai: Dictionary = cr["a"]
		var aj: Dictionary = cr["b"]
		var ri := _net.get_road(String(ai["road"]))
		var rj := _net.get_road(String(aj["road"]))
		var wi := ri.walk if ri != null and ri.walk > 0.0 else 1.2
		var wj := rj.walk if rj != null and rj.walk > 0.0 else 1.2
		var pts: PackedVector2Array = cr["pts"]
		var n := pts.size()
		if n < 2:
			continue
		var flip := false
		var dyi := _arm_dy(ai)
		var dyj := _arm_dy(aj)
		var line: Array[Vector3] = []
		var a_end := _arm_walk_end(ri, int(ai["end"]), Vector3(pts[0].x, 0.0, pts[0].y))
		if a_end != Vector3.INF:
			line.append(a_end)
		for k in n:
			var a := pts[maxi(k - 1, 0)]
			var b := pts[mini(k + 1, n - 1)]
			var t := (b - a).normalized()
			var rt := Vector2(-t.y, t.x)
			if k == 0:
				flip = rt.dot(pts[n / 2] - centre) < 0.0
			var out := rt * (-1.0 if flip else 1.0)
			var f := float(k) / float(n - 1)
			var q := pts[k] + out * lerpf(wi, wj, f) * 0.5
			var y := CityLayout.ground_y(pts[k].x, pts[k].y) + lerpf(dyi, dyj, f) + KERB_H
			if (k == 0 and a_end != Vector3.INF) or (k == n - 1 and rj != null and rj.walk > 0.0):
				continue   # (the pavement end of the arm stands in for the kerb-line end of the corner)
			line.append(Vector3(q.x, y, q.y))
		var b_end := _arm_walk_end(rj, int(aj["end"]), Vector3(pts[n - 1].x, 0.0, pts[n - 1].y))
		if b_end != Vector3.INF:
			line.append(b_end)
		if line.size() < 2:
			continue
		var p := Paths.Path.new()
		for q2 in line:
			p.pts.append(q2)
		p.finish()
		if p.length < 0.5:
			continue
		p.kind = PathKind.CORNER
		p.node_id = String(nd["id"])
		p.half_w = maxf(minf(wi, wj) * 0.5, 0.6)
		paths.append(p)


static func _arm_dy(arm: Dictionary) -> float:
	var x := float(arm["pos"][0])
	var z := float(arm["pos"][2])
	return float(arm["pos"][1]) - CityLayout.ground_y(x, z)


## The pavement end of road r at its node end `e` on the side nearest to kerb point k (INF without a pavement).
func _arm_walk_end(r: RoadNetwork.Road, e: int, k: Vector3) -> Vector3:
	if r == null or r.walk <= 0.0 or not r.city:
		return Vector3.INF
	var s := ZEBRA_S if e == 0 else r.length - ZEBRA_S
	var a := _walk_point(r, s, 1.0)
	var b := _walk_point(r, s, -1.0)
	var da := Vector2(a.x - k.x, a.z - k.z).length()
	var db := Vector2(b.x - k.x, b.z - k.z).length()
	return a if da < db else b


func _crossings(nd: Dictionary) -> void:
	var arms: Array = nd["arms"]
	for ai in arms.size():
		if not CityRules.arm_zebra(nd, ai):
			continue
		var r := _net.get_road(String(arms[ai]["road"]))
		if r == null or not r.city or r.walk <= 0.0:
			continue
		var e := int(arms[ai]["end"])
		var s := ZEBRA_S if e == 0 else r.length - ZEBRA_S
		var hw := r.kerb_hw()
		var pts: Array[Vector3] = []
		pts.append(_walk_point(r, s, 1.0))
		for k: Array in [[1.0, hw + 0.25, KERB_H], [1.0, hw - 0.3, 0.02], [-1.0, hw - 0.3, 0.02], [-1.0, hw + 0.25, KERB_H]]:
			var q := r.surface_point(s, float(k[0]) * float(k[1]))
			q.y += float(k[2])
			pts.append(q)
		pts.append(_walk_point(r, s, -1.0))
		var p := Paths.Path.new()
		for q2 in pts:
			p.pts.append(q2)
		p.finish()
		p.kind = PathKind.CROSSING
		p.node_id = String(nd["id"])
		p.arm = ai
		p.road_id = r.id
		p.kerb[0] = p.cum[1]
		p.kerb[1] = p.length - p.cum[4]
		p.half_w = 1.1
		paths.append(p)


# ------------------------------------------------------------------ hubs

## Merges path ends closer than HUB_SNAP into hubs (keeps the hubs found before).
func _link_hubs() -> void:
	for pi in paths.size():
		var p := paths[pi]
		for e in 2:
			if p.hub[e] >= 0:
				continue
			var q := p.pts[0] if e == 0 else p.pts[p.pts.size() - 1]
			var found := -1
			for h in _hub_pos.size():
				if Vector2(_hub_pos[h].x - q.x, _hub_pos[h].z - q.z).length() < HUB_SNAP and absf(_hub_pos[h].y - q.y) < 1.0:
					found = h
					break
			if found < 0:
				found = _hub_pos.size()
				_hub_pos.append(q)
				hubs.append(PackedInt32Array())
			p.hub[e] = found
			hubs[found].append(pi * 2 + e)


## Loose pavement ends (alone in their hub, not at a node): linked to the nearest other loose end of another
## road when the curve between them stays off every carriageway (the kerbed corner of a T-junction, a street
## continuing into another).
func _stitch() -> void:
	var loose: Array[int] = []
	for h in hubs.size():
		if hubs[h].size() == 1:
			var pe := hubs[h][0]
			if paths[pe >> 1].kind == PathKind.PAVEMENT:
				loose.append(h)
	var used := {}
	for h in loose:
		if used.has(h):
			continue
		var pe := hubs[h][0]
		var pa := paths[pe >> 1]
		var qa := _hub_pos[h]
		var ta := _end_dir(pa, pe & 1)
		var best := -1
		var best_d := STITCH_MAX
		var best_curve: Array[Vector3] = []
		for h2 in loose:
			if h2 == h or used.has(h2):
				continue
			var pe2 := hubs[h2][0]
			var pb := paths[pe2 >> 1]
			if pb == pa or pb.road_id == pa.road_id:
				continue
			var qb := _hub_pos[h2]
			var d := Vector2(qa.x - qb.x, qa.z - qb.z).length()
			if d >= best_d or absf(qa.y - qb.y) > 1.2:
				continue
			var curve := _bend(qa, ta, qb, _end_dir(pb, pe2 & 1))
			if _curve_clear(curve):
				best = h2
				best_d = d
				best_curve = curve
		if best < 0:
			continue
		used[h] = true
		used[best] = true
		var p := Paths.Path.new()
		for q in best_curve:
			p.pts.append(q)
		p.finish()
		p.kind = PathKind.CORNER
		p.half_w = minf(pa.half_w, paths[hubs[best][0] >> 1].half_w)
		p.hub[0] = h
		p.hub[1] = best
		paths.append(p)
		hubs[h].append((paths.size() - 1) * 2)
		hubs[best].append((paths.size() - 1) * 2 + 1)


## Outward direction of a path at end e (pointing away from the path, flat).
func _end_dir(p: Paths.Path, e: int) -> Vector3:
	var t := p.tangent(0.0 if e == 0 else p.length)
	return -t if e == 0 else t


## Quadratic curve from a (leaving along ta) to b (arriving against tb) through the meeting point of the two
## end lines (a straight line when they do not meet ahead of both).
func _bend(a: Vector3, ta: Vector3, b: Vector3, tb: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var da := Vector2(ta.x, ta.z)
	var db := Vector2(tb.x, tb.z)
	var c := CityRoadBuilder._line_hit(a2, da, b2, db)
	var ok := c != Vector2.INF and (c - a2).dot(da) > 0.0 and (c - b2).dot(db) > 0.0 and c.distance_to(a2) < STITCH_MAX
	var steps := 8 if ok else maxi(int(a2.distance_to(b2) / 2.0), 1)
	for k in steps + 1:
		var t := float(k) / float(steps)
		var q := a2.lerp(b2, t)
		if ok:
			q = a2 * (1.0 - t) * (1.0 - t) + c * 2.0 * t * (1.0 - t) + b2 * t * t
		out.append(Vector3(q.x, lerpf(a.y, b.y, t), q.y))
	return out


func _curve_clear(curve: Array[Vector3]) -> bool:
	for k in range(1, curve.size() - 1):
		var q := curve[k]
		if _net.edge_clearance(q, 20.0) < 0.3 or _in_building(Vector2(q.x, q.z), 0.3):
			return false
	return true


# ------------------------------------------------------------------ squares and the park

func _read_obstacles(cd: Dictionary) -> void:
	for b: Dictionary in cd.get("buildings", []):
		for bx: Array in b.get("boxes", []):
			_boxes.append([Vector2(float(bx[0]), float(bx[2])), Vector2(float(bx[3]), float(bx[5])) * 0.5, float(bx[6])])
	# heroes and houses: footprint w x d centred on p (city_plan), turned by yaw
	for key: String in ["heroes", "houses"]:
		for h: Dictionary in cd.get(key, []):
			var a: Array = h["p"]
			_boxes.append([Vector2(float(a[0]), float(a[2])), Vector2(float(h.get("w", 8.0)), float(h.get("d", 8.0))) * 0.5,
				float(h.get("yaw", 0.0))])
	for pr: Dictionary in cd.get("props", []):
		var nm: String = pr["kind"]
		if nm in ["City_Fountain", "Hero_Clock_Pavilion", "City_Kiosk", "City_Planter"]:
			var bb2 := PropLibrary.aabb(nm)
			var a2: Array = pr["p"]
			_solids.append([Vector2(float(a2[0]), float(a2[2])), maxf(bb2.size.x, bb2.size.z) * 0.5 + 0.6])


## Inside a building footprint (grown by margin m).
func _in_building(q: Vector2, margin: float) -> bool:
	for b: Array in _boxes:
		var c: Vector2 = b[0]
		var he: Vector2 = b[1]
		var d := (q - c).rotated(float(b[2]))
		if absf(d.x) < he.x + margin and absf(d.y) < he.y + margin:
			return true
	return false


func _ground_ok(q: Vector2) -> bool:
	if _net.edge_clearance(Vector3(q.x, 0.0, q.y), 20.0) < 1.2 or _in_building(q, 0.8):
		return false
	for s: Array in _solids:
		if q.distance_to(s[0]) < float(s[1]):
			return false
	var h := _data.height_at(q.x, q.y)
	return _world.water_level_at(q.x, q.y) < h - 0.3


func _squares() -> void:
	for sq: Dictionary in CityLayout.SQUARES:
		var poly := PackedVector2Array()
		for v: Array in sq["poly"]:
			poly.append(Vector2(v[0], v[1]))
		var c := Vector2.ZERO
		for v2 in poly:
			c += v2
		c /= float(poly.size())
		var lines: Array = []
		# a loop part way in, the two diagonals and the two middle lines
		for k: float in [0.72, 0.4]:
			var loop := PackedVector2Array()
			for v3 in poly:
				loop.append(c + (v3 - c) * k)
			loop.append(loop[0])
			lines.append(loop)
		if poly.size() == 4:
			for i in 2:
				lines.append(PackedVector2Array([c + (poly[i] - c) * 0.9, c + (poly[i + 2] - c) * 0.9]))
				var m0 := (poly[i] + poly[i + 1]) * 0.5
				var m1 := (poly[(i + 2) % 4] + poly[(i + 3) % 4]) * 0.5
				lines.append(PackedVector2Array([c + (m0 - c) * 0.9, c + (m1 - c) * 0.9]))
		for ln: PackedVector2Array in lines:
			var run: Array[Vector3] = []
			for k2 in ln.size() - 1:
				var a := ln[k2]
				var b := ln[k2 + 1]
				var n := maxi(int(a.distance_to(b) / 2.0), 1)
				for t in n + (1 if k2 == ln.size() - 2 else 0):
					var q := a.lerp(b, float(t) / float(n))
					if Geometry2D.is_point_in_polygon(q, poly) and _ground_ok(q) and not _by_pavement(q):
						run.append(Vector3(q.x, _data.height_at(q.x, q.y) + 0.03, q.y))
					else:
						_flush_run(run, null, 1.0, PathKind.PLAZA, String(sq["id"]))
						run = []
			_flush_run(run, null, 1.0, PathKind.PLAZA, String(sq["id"]))


## True within the raised pavement band of a street (plus the 0.75 m a walker strays from the line and a margin):
## square walks stay on the paving at terrain height and never run along a kerb.
func _by_pavement(q: Vector2) -> bool:
	var nr := _net.nearest(Vector3(q.x, 0.0, q.y), 30.0)
	if nr.is_empty():
		return false
	var r: RoadNetwork.Road = nr["road"]
	return absf(float(nr["lateral"])) < r.kerb_hw() + r.walk + 1.0


# ------------------------------------------------------------------ places

func _spot(pos: Vector3, yaw: float, kind: String, n := 1, lift := 0.0, area := "") -> void:
	spots.append({"pos": pos, "yaw": yaw, "kind": kind, "n": n, "lift": lift, "area": area})


func _spots(cd: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5507
	for pr: Dictionary in cd.get("props", []):
		var a: Array = pr["p"]
		var o := Vector3(a[0], a[1], a[2])
		var yaw := float(pr.get("yaw", 0.0))
		var xf := Transform3D(Basis(Vector3.UP, yaw), o)
		match String(pr["kind"]):
			"City_Bench":
				# seat faces model -Z (the backrest is at +Z)
				for x: float in [-0.45, 0.45]:
					if rng.randf() < 0.6:
						_spot(xf * Vector3(x, 0.0, 0.0), yaw, "sit")
			"City_Fountain":
				for k in 10:
					var ang := TAU * float(k) / 10.0 + rng.randf_range(-0.2, 0.2)
					var q := o + Vector3(cos(ang), 0.0, sin(ang)) * 4.95
					var out := Vector3(cos(ang), 0.0, sin(ang))
					_spot(q, atan2(-out.x, -out.z), "sit", 1, 0.2, "sunward_square")
				for k2 in 5:
					var ang2 := rng.randf() * TAU
					var q2 := o + Vector3(cos(ang2), 0.0, sin(ang2)) * rng.randf_range(8.0, 13.0)
					if _ground_ok(Vector2(q2.x, q2.z)):
						q2.y = _data.height_at(q2.x, q2.z)
						_spot(q2, 0.0, "talk", 2 + rng.randi() % 3, 0.0, "sunward_square")
			"City_Kiosk":
				for k3 in 3:
					var q3 := xf * Vector3(rng.randf_range(-1.5, 1.5), 0.0, -2.6 - float(k3) * 0.7)
					q3.y = _data.height_at(q3.x, q3.z)
					_spot(q3, yaw + PI, "stand")
	# bus shelters: on the bench (model +Z half) and waiting in front (towards the kerb, -Z)
	var tr := CityTransit.new()
	if tr.build(_net):
		for st: Dictionary in tr.stops:
			var sx: Transform3D = st["shelter"]
			var syaw := sx.basis.get_euler().y
			for x2: float in [-1.0, -0.2, 0.6]:
				if rng.randf() < 0.55:
					_spot(sx * Vector3(x2, 0.0, 0.42), syaw, "sit")
			for k4 in 1 + rng.randi() % 3:
				_spot(sx * Vector3(rng.randf_range(-1.8, 1.8), 0.0, -1.25), syaw + rng.randf_range(-0.6, 0.6), "stand")
	# shop doors: someone looking in the window or on the phone, a few talking
	for b: Dictionary in cd.get("buildings", []):
		if not bool(b.get("shop", false)) or rng.randf() > 0.3:
			continue
		var r := _net.get_road(String(b.get("road", "")))
		if r == null:
			continue
		var pa: Array = b["p"]
		var bc := Vector3(pa[0], pa[1], pa[2])
		var s := _closest_s(r, bc)
		var rp := r.point_at(s)
		var to_road := Vector3(rp.x - bc.x, 0.0, rp.z - bc.z)
		var dist := to_road.length()
		if dist < 1.0:
			continue
		to_road /= dist
		var side := 1.0 if (bc - rp).dot(r.right_at(s)) > 0.0 else -1.0
		# (slide along the road first, then take that station's kerb height: on a 9 % street a flat 3 m shift
		# left the person 0.27 m inside the pavement)
		s = clampf(s + rng.randf_range(-3.0, 3.0), 0.0, r.length)
		rp = r.point_at(s)
		var front := rp + r.right_at(s) * side * (r.kerb_hw() + r.walk - 0.6)
		var q4 := Vector3(front.x, rp.y + side * r.kerb_hw() * r.bank_at(s) + KERB_H, front.z)
		if _in_building(Vector2(q4.x, q4.z), 0.2):
			continue
		if rng.randf() < 0.3:
			_spot(q4 + to_road * 0.4, 0.0, "talk", 2 + rng.randi() % 2)
		else:
			_spot(q4, atan2(to_road.x, to_road.z), "stand")
	# crowds: the square and the station forecourt
	for hz: Dictionary in cd.get("heroes", []):
		if String(hz["name"]) != "Hero_Station":
			continue
		var ha: Array = hz["p"]
		var hc := Vector2(ha[0], ha[2])
		var r2 := _net.get_road("c_station")
		if r2 == null:
			continue
		var se := _closest_s(r2, Vector3(hc.x, 0.0, hc.y))
		var ep := r2.point_at(se)
		var dir := (Vector2(ep.x, ep.z) - hc).normalized()
		for k5 in 40:
			var q5 := hc + dir * rng.randf_range(8.0, 40.0) + Vector2(-dir.y, dir.x) * rng.randf_range(-22.0, 22.0)
			if not _ground_ok(q5):
				continue
			var y5 := _data.height_at(q5.x, q5.y)
			if rng.randf() < 0.4:
				_spot(Vector3(q5.x, y5, q5.y), 0.0, "talk", 2 + rng.randi() % 3, 0.0, "station")
			else:
				_spot(Vector3(q5.x, y5, q5.y), atan2(-dir.x, -dir.y) + rng.randf_range(-1.5, 1.5), "stand", 1, 0.0, "station")
	for sq: Dictionary in CityLayout.SQUARES:
		var poly := PackedVector2Array()
		for v: Array in sq["poly"]:
			poly.append(Vector2(v[0], v[1]))
		var lo := poly[0]
		var hi := poly[0]
		for v2 in poly:
			lo = lo.min(v2)
			hi = hi.max(v2)
		var n := 30 if sq["kind"] == "plaza" else 14
		for k6 in n * 3:
			if n <= 0:
				break
			var q6 := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
			if not Geometry2D.is_point_in_polygon(q6, poly) or not _ground_ok(q6):
				continue
			n -= 1
			var y6 := _data.height_at(q6.x, q6.y)
			if rng.randf() < 0.45:
				_spot(Vector3(q6.x, y6, q6.y), 0.0, "talk", 2 + rng.randi() % 3, 0.0, String(sq["id"]))
			else:
				_spot(Vector3(q6.x, y6, q6.y), rng.randf() * TAU, "stand", 1, 0.0, String(sq["id"]))


func _closest_s(r: RoadNetwork.Road, p: Vector3) -> float:
	var best := INF
	var bs := 0.0
	for i in r.count():
		var d := Vector2(r.pos[i].x - p.x, r.pos[i].z - p.z).length_squared()
		if d < best:
			best = d
			bs = float(i) * r.ds
	return bs
