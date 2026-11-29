extends RefCounted
## Bake-time helper of WorldGen for the city of Velmora: turns CityLayout (streets, nodes, roundabouts) into
## WorldGen road definitions, computes the arm trims of every intersection node, the pedestal blend grid and the
## node records written to roads.json. Pure data; WorldGen calls it (see docs/CITY_DESIGN.md, sections 4 and 5).

const CityLayout := preload("res://scripts/city/city_layout.gd")
const L := preload("res://scripts/world/world_layout.gd")

## Kerb corner radius added to the geometric arm trim (m), per the arm's class.
const KERB_R := {L.RoadClass.CITY_LANE: 3.0}
const KERB_R_DEFAULT := 6.0
## Pedestal blend grid spacing (m).
const GRID := 4.0

var box := Rect2()
var _gw := 0
var _gh := 0
var _blend := PackedFloat32Array()
var _outline := PackedVector2Array()
## node id -> Array of arm dicts {road, end (0 = road start, 1 = road end), dir: Vector2 (away from the node), hw, trim}
var arms := {}


func _init() -> void:
	_outline = CityLayout.outline()
	var b := Rect2(_outline[0], Vector2.ZERO)
	for p in _outline:
		b = b.expand(p)
	box = b.grow(CityLayout.FALLOFF + GRID * 2.0)
	_gw = int(ceil(box.size.x / GRID)) + 1
	_gh = int(ceil(box.size.y / GRID)) + 1
	_blend.resize(_gw * _gh)
	for j in _gh:
		for i in _gw:
			var p := box.position + Vector2(i, j) * GRID
			var d := CityLayout.polygon_distance(p, _outline)
			_blend[j * _gw + i] = _smooth(0.0, CityLayout.FALLOFF, d)


static func _smooth(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## 0 inside the city (ground = the pedestal plane), 1 outside OUTLINE + FALLOFF (natural terrain).
func blend(x: float, z: float) -> float:
	if not box.has_point(Vector2(x, z)):
		return 1.0
	var fx := clampf((x - box.position.x) / GRID, 0.0, _gw - 1.001)
	var fz := clampf((z - box.position.y) / GRID, 0.0, _gh - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := _blend[j * _gw + i]
	var b := _blend[j * _gw + i + 1]
	var c := _blend[(j + 1) * _gw + i]
	var d := _blend[(j + 1) * _gw + i + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


## Ground mask of the city (data/world/city_mask.png, one pixel per GRID metres over `box`), read by the terrain
## shader (city ground), the dressing (no wild vegetation in the city) and the HUD zone:
##   R = city (1 inside OUTLINE, 0 from MASK_FADE metres outside), G = paved lot ground (by district),
##   B = park lawn, A = 1.
const MASK_FADE := 30.0
const LOT_PAVED := {"downtown": 0.5, "old": 0.45, "yards": 0.75, "southgate": 0.42, "residential": 0.12, "park": 0.0}
const SQUARE_MASK := {"plaza": Color(0, 1, 0), "cobbled": Color(0, 1, 0), "park": Color(0, 0, 1), "square": Color(0, 0.2, 0.8)}


func mask_image() -> Image:
	var img := Image.create(_gw, _gh, false, Image.FORMAT_RGBA8)
	var dpolys: Array = []
	for d: Dictionary in CityLayout.DISTRICTS:
		dpolys.append([_poly(d["poly"]), float(LOT_PAVED.get(d["id"], 0.3)), 1.0 if d["id"] == "park" else 0.0])
	var spolys: Array = []
	for s: Dictionary in CityLayout.SQUARES:
		spolys.append([_poly(s["poly"]), SQUARE_MASK.get(s["kind"], Color(0, 0, 0))])
	for j in _gh:
		for i in _gw:
			var p := box.position + Vector2(i, j) * GRID
			var d := CityLayout.polygon_distance(p, _outline)
			var r := 1.0 - _smooth(0.0, MASK_FADE, d)
			var g := 0.0
			var b := 0.0
			if r > 0.0:
				for dp: Array in dpolys:
					if Geometry2D.is_point_in_polygon(p, dp[0]):
						g = dp[1]
						b = dp[2]
						break
				for sp: Array in spolys:
					if Geometry2D.is_point_in_polygon(p, sp[0]):
						g = (sp[1] as Color).g
						b = (sp[1] as Color).b
						break
			img.set_pixel(i, j, Color(r, g * r, b * r, 1.0))
	return img


## [x0, z0, width, depth] of the mask image in world metres (pixel centres on the GRID lattice).
func mask_rect() -> Array:
	return [box.position.x, box.position.y, float(_gw - 1) * GRID, float(_gh - 1) * GRID]


static func _poly(pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Array in pts:
		out.append(Vector2(q[0], q[1]))
	return out


## Natural height h at (x, z) blended onto the city ground.
func apply(x: float, z: float, h: float) -> float:
	var t := blend(x, z)
	if t >= 1.0:
		return h
	return lerpf(CityLayout.ground_y(x, z), h, t)


static func rb_road_id(node_id: String) -> String:
	return "c_rb_" + node_id


static func is_roundabout(node_id: String) -> bool:
	return CityLayout.NODES.has(node_id) and int(CityLayout.NODES[node_id]["kind"]) == CityLayout.Kind.ROUNDABOUT


## Kerb-to-kerb half width of a road class (paved width / 2 + shoulder).
static func class_hw(cls: int) -> float:
	var info: Dictionary = L.CLASS_INFO[cls]
	return float(info["width"]) * 0.5 + float(info["shoulder"])


## First point after the node along a street (direction of the arm), from the plan geometry.
static func _next_point(st: Dictionary, at_a: bool, layout_roads: Array) -> Vector2:
	var via: Array = st.get("via", [])
	if not via.is_empty():
		var v: Array = via[0] if at_a else via[via.size() - 1]
		return Vector2(v[0], v[1])
	var other: String = st["b"] if at_a else st["a"]
	if other == "":
		var e: Array = st.get("end" if at_a else "start", [0, 0])
		return Vector2(e[0], e[1])
	if other.begins_with("@"):
		if st.has("ref"):
			return Vector2(st["ref"][0], st["ref"][1])
		var me := CityLayout.node_pos(st["a"] if at_a else st["b"])
		return _closest_on_layout_road(other.substr(1), me, layout_roads)
	return CityLayout.node_pos(other)


static func _closest_on_layout_road(id: String, p: Vector2, layout_roads: Array) -> Vector2:
	for def: Dictionary in layout_roads:
		if def["id"] != id:
			continue
		var pts: Array = def["pts"]
		var best := p
		var bd := INF
		for i in pts.size() - 1:
			var a := Vector2(pts[i][0], pts[i][1])
			var b := Vector2(pts[i + 1][0], pts[i + 1][1])
			var ab := b - a
			var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var q := a + ab * t
			if q.distance_squared_to(p) < bd:
				bd = q.distance_squared_to(p)
				best = q
		return best
	return p


## Computes the arms of every (non-roundabout) node and their trims. layout_roads: WorldLayout.ROADS (roads that end
## on a node say so with "to": "#node" / "from": "#node").
func compute_arms(layout_roads: Array) -> void:
	arms.clear()
	for st: Dictionary in CityLayout.STREETS:
		for at_a: bool in [true, false]:
			var e: String = st["a"] if at_a else st["b"]
			if not CityLayout.NODES.has(e) or is_roundabout(e):
				continue
			var c := CityLayout.node_pos(e)
			var nxt := _next_point(st, at_a, layout_roads)
			_add_arm(e, st["id"], 0 if at_a else 1, (nxt - c).normalized(), class_hw(int(st["class"])), int(st["class"]))
	for def: Dictionary in layout_roads:
		var pts: Array = def["pts"]
		for at_a: bool in [true, false]:
			var key := "from" if at_a else "to"
			var v: String = def.get(key, "")
			if not v.begins_with("#"):
				continue
			var nid := v.substr(1)
			var c2 := CityLayout.node_pos(nid)
			var q: Array = pts[1] if at_a else pts[pts.size() - 2]
			_add_arm(nid, def["id"], 0 if at_a else 1, (Vector2(q[0], q[1]) - c2).normalized(), class_hw(int(def["class"])), int(def["class"]))
	for nid: String in arms:
		var list: Array = arms[nid]
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["dir"] as Vector2).angle() < (b["dir"] as Vector2).angle())
		var n := list.size()
		for i in n:
			var me: Dictionary = list[i]
			var trim := 0.0
			for o: int in [-1, 1]:
				if n < 2:
					break
				var nb: Dictionary = list[posmod(i + o, n)]
				if nb == me:
					continue
				var th := absf((me["dir"] as Vector2).angle_to(nb["dir"]))
				th = clampf(th, deg_to_rad(30.0), deg_to_rad(150.0))
				var d := (float(nb["hw"]) + float(me["hw"]) * cos(th)) / sin(th)
				trim = maxf(trim, d)
			var widest := 0.0
			for a: Dictionary in list:
				if a != me:
					widest = maxf(widest, float(a["hw"]))
			me["trim"] = maxf(trim + float(KERB_R.get(int(me["cls"]), KERB_R_DEFAULT)), widest + 2.0)


func _add_arm(nid: String, road: String, end: int, dir: Vector2, hw: float, cls: int) -> void:
	if not arms.has(nid):
		arms[nid] = []
	(arms[nid] as Array).append({"road": road, "end": end, "dir": dir, "hw": hw, "cls": cls, "trim": 0.0})


func trim_of(node_id: String, road: String, end: int) -> float:
	for a: Dictionary in arms.get(node_id, []):
		if a["road"] == road and int(a["end"]) == end:
			return float(a["trim"])
	return 0.0


## WorldGen road definitions of the city, in processing order (roundabout loops first). Ends on existing roads are
## resolved against `gen` (already processed parents) when the definition is built, so call this per street right
## before processing it: street_def(gen, st).
static func roundabout_defs() -> Array:
	var out: Array = []
	for nid: String in CityLayout.NODES:
		var nd: Dictionary = CityLayout.NODES[nid]
		if int(nd["kind"]) != CityLayout.Kind.ROUNDABOUT:
			continue
		var c := CityLayout.node_pos(nid)
		var r: float = nd["r"]
		var pts: Array = []
		# Counter-clockwise seen from above with +Z south = increasing angle in the XZ plane is clockwise on the
		# map; right-hand traffic circulates counter-clockwise on the map, i.e. decreasing atan2(z, x).
		for k in 16:
			var a := -TAU * k / 16.0
			pts.append([c.x + cos(a) * r, c.y + sin(a) * r])
		out.append({"id": rb_road_id(nid), "name": String(nd.get("name", "Circle")), "class": L.RoadClass.CITY_RING,
			"loop": true, "meander": [0.0, 0.0], "pts": pts, "city": true, "oneway": true, "rb_node": nid})
	return out


func street_def(gen: Object, st: Dictionary) -> Dictionary:
	var def := {"id": st["id"], "name": st["name"], "class": st["class"], "meander": [0.0, 0.0], "city": true}
	if st.get("oneway", false):
		def["oneway"] = true
	var ctrl: Array = []
	var a: String = st["a"]
	var b: String = st["b"]
	var via: Array = st.get("via", [])
	var first := _end_point(gen, st, true)
	var last := _end_point(gen, st, false)
	ctrl.append([first.x, first.y])
	for v: Array in via:
		ctrl.append(v)
	ctrl.append([last.x, last.y])
	def["pts"] = ctrl
	for pair: Array in [[a, "from", "a_node"], [b, "to", "b_node"]]:
		var e: String = pair[0]
		if e.begins_with("@"):
			def[pair[1]] = e.substr(1)
		elif is_roundabout(e):
			def[pair[1]] = rb_road_id(e)
		elif CityLayout.NODES.has(e):
			def[pair[2]] = e
	return def


func _end_point(gen: Object, st: Dictionary, at_a: bool) -> Vector2:
	var e: String = st["a"] if at_a else st["b"]
	if e == "":
		var p: Array = st.get("start" if at_a else "end", [0, 0])
		return Vector2(p[0], p[1])
	# Neighbouring control point (toward the rest of the street).
	var via: Array = st.get("via", [])
	var nb: Vector2
	if not via.is_empty():
		var v: Array = via[0] if at_a else via[via.size() - 1]
		nb = Vector2(v[0], v[1])
	else:
		var o: String = st["b"] if at_a else st["a"]
		if o == "":
			var q: Array = st.get("end" if at_a else "start", [0, 0])
			nb = Vector2(q[0], q[1])
		elif CityLayout.NODES.has(o):
			nb = CityLayout.node_pos(o)
		elif st.has("ref"):
			nb = Vector2(st["ref"][0], st["ref"][1])
		else:
			nb = CityLayout.node_pos(e) if CityLayout.NODES.has(e) else Vector2.ZERO
	if e.begins_with("@"):
		var pr: Dictionary = gen.call("_road_def", e.substr(1))
		var target := Vector2(st["ref"][0], st["ref"][1]) if st.has("ref") else nb
		return _nearest_on(pr, target)
	if is_roundabout(e):
		var c := CityLayout.node_pos(e)
		var r: float = CityLayout.NODES[e]["r"]
		return c + (nb - c).normalized() * r
	return CityLayout.node_pos(e)


static func _nearest_on(r: Dictionary, p: Vector2) -> Vector2:
	var pos: PackedVector3Array = r["pos"]
	var best := p
	var bd := INF
	for q in pos:
		var d := Vector2(q.x, q.z).distance_squared_to(p)
		if d < bd:
			bd = d
			best = Vector2(q.x, q.z)
	return best


## Cuts `trim` metres off the start (end = 0) or the end (end = 1) of a dense polyline.
static func trim_polyline(pts: PackedVector2Array, trim: float, end: int) -> PackedVector2Array:
	if trim <= 0.0 or pts.size() < 2:
		return pts
	var src := pts.duplicate()
	if end == 1:
		src.reverse()
	var acc := 0.0
	var out := PackedVector2Array()
	for i in range(1, src.size()):
		var seg := src[i - 1].distance_to(src[i])
		if acc + seg >= trim:
			var t := (trim - acc) / maxf(seg, 1e-6)
			out.append(src[i - 1].lerp(src[i], t))
			for k in range(i, src.size()):
				if out[out.size() - 1].distance_to(src[k]) > 0.05:
					out.append(src[k])
			break
		acc += seg
	if out.size() < 2:
		push_warning("CityGen: road shorter than its node trims")
		return pts
	if end == 1:
		out.reverse()
	return out


## Node records for roads.json, after all roads are processed: arm geometry from the actual road ends.
func node_records(gen: Object) -> Array:
	var out: Array = []
	for nid: String in CityLayout.NODES:
		var nd: Dictionary = CityLayout.NODES[nid]
		var c := CityLayout.node_pos(nid)
		var rec := {"id": nid, "kind": int(nd["kind"]), "name": String(nd.get("name", "")),
			"pos": [c.x, CityLayout.ground_y(c.x, c.y), c.y], "arms": []}
		if int(nd["kind"]) == CityLayout.Kind.ROUNDABOUT:
			rec["r"] = float(nd["r"])
			rec["loop"] = rb_road_id(nid)
			out.append(rec)
			continue
		var radius := 0.0
		for a: Dictionary in arms.get(nid, []):
			var r: Dictionary = gen.call("_road_def", a["road"])
			if r.is_empty():
				continue
			var pos: PackedVector3Array = r["pos"]
			var n := pos.size()
			var i0 := 0 if int(a["end"]) == 0 else n - 1
			var i1 := mini(2, n - 1) if int(a["end"]) == 0 else maxi(n - 3, 0)
			var p := pos[i0]
			var dir := Vector2(pos[i1].x - p.x, pos[i1].z - p.z).normalized()
			radius = maxf(radius, Vector2(p.x, p.z).distance_to(c) + float(a["hw"]) * 0.5)
			(rec["arms"] as Array).append({"road": a["road"], "end": int(a["end"]), "pos": [p.x, p.y, p.z],
				"dir": [dir.x, dir.y], "hw": float(a["hw"]), "trim": float(a["trim"]), "class": int(a["cls"])})
		rec["radius"] = radius
		out.append(rec)
	return out
