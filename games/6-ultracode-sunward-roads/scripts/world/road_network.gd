class_name RoadNetwork
extends RefCounted
## Runtime road data (from data/world/roads.json): per-road sampled centrelines with height, banking
## and bridge/tunnel flags, junctions, and a spatial hash for nearest-road queries.
## Used by the road mesh builder, traffic lane graph, minimap/GPS, activities and respawn.

const HASH_CELL := 48.0

class Road:
	var idx: int
	var id: String
	var name: String
	var cls: int
	var loop: bool
	var width: float
	var lanes: int
	var shoulder: float
	var limit: float
	var surface: StringName
	var traffic: bool
	var marking: int
	var pos: PackedVector3Array
	var bank: PackedFloat32Array
	var flags: PackedByteArray
	var length: float
	var ds: float
	var j_start: Dictionary
	var j_end: Dictionary
	## City streets (Velmora): planted median width, parking strip per side (inside `width`), sidewalk width beside
	## each kerb, one-way (only the dir +1 lanes exist), roundabout node of a circulatory loop.
	var city: bool = false
	var median: float = 0.0
	var park: float = 0.0
	var walk: float = 0.0
	var oneway: bool = false
	var rb_node: String = ""
	## Race route (a virtual road chained from city streets, RoadNetwork.routes): node id -> arm indices the route
	## uses there (the signals hold them green during the race).
	var route_nodes: Dictionary = {}

	func count() -> int:
		return pos.size()

	## Continuous sample index for arclength s (wrapped for loops, clamped otherwise).
	func _fi(s: float) -> float:
		var n := pos.size()
		var f := s / ds
		if loop:
			return fposmod(f, float(n))
		return clampf(f, 0.0, float(n - 1) - 0.0001)

	func point_at(s: float) -> Vector3:
		var f := _fi(s)
		var i := int(f)
		var j := (i + 1) % pos.size() if loop else mini(i + 1, pos.size() - 1)
		return pos[i].lerp(pos[j], f - i)

	func bank_at(s: float) -> float:
		var f := _fi(s)
		var i := int(f)
		var j := (i + 1) % pos.size() if loop else mini(i + 1, pos.size() - 1)
		return lerpf(bank[i], bank[j], f - i)

	func tangent_at(s: float) -> Vector3:
		var a := point_at(s - ds)
		var b := point_at(s + ds)
		var t := b - a
		return t.normalized() if t.length() > 0.001 else Vector3.FORWARD

	func flat_tangent_at(s: float) -> Vector3:
		var t := tangent_at(s)
		t.y = 0.0
		return t.normalized()

	## Horizontal right vector (perpendicular to the travel direction).
	func right_at(s: float) -> Vector3:
		var t := flat_tangent_at(s)
		return Vector3(-t.z, 0.0, t.x)

	## Point on the road surface at lateral offset (m, + = right of travel direction), including banking.
	func surface_point(s: float, offset: float) -> Vector3:
		var p := point_at(s)
		var r := right_at(s)
		return p + r * offset + Vector3.UP * (offset * bank_at(s))

	func flag_at(s: float) -> int:
		return flags[int(round(_fi(s))) % flags.size()]

	## Lateral offset of the centre of a lane. lane >= 1: right side (forward), lane <= -1: left side.
	func lane_offset(lane: int) -> float:
		if oneway:
			# One-way: the lanes share the whole carriageway (between the parking strips), lane 1 on the left.
			var lw1 := (width - 0.6 - park * 2.0) / float(lanes)
			var o1 := -(width - 0.6 - park * 2.0) * 0.5 + lw1 * (float(absi(lane)) - 0.5)
			return o1 if lane > 0 else -o1
		var lw := (width - 0.6 - median - park * 2.0) / float(lanes * 2)
		var k := absi(lane)
		var o := median * 0.5 + lw * (float(k) - 0.5)
		return o if lane > 0 else -o

	## Kerb-to-kerb half width (the sidewalk starts here).
	func kerb_hw() -> float:
		return width * 0.5 + shoulder


var roads: Array[Road] = []
var junctions: Array = []
## City intersection nodes (roads.json "nodes"): {id, kind, name, pos [x,y,z], radius, arms: [{road, end, pos, dir,
## hw, trim, class}]}; roundabouts: {id, kind, pos, r, loop (road id)}.
var nodes: Array = []
## Race routes (CityLayout.RACE_ROUTES): virtual roads chained from city streets, found by get_road() but not part
## of `roads` (no mesh, no traffic, no nearest() hits).
var routes: Dictionary = {}
var ds: float = 3.0
var _hash: Dictionary = {}


func load_json(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	ds = float(d.get("ds", 3.0))
	roads.clear()
	for rd: Dictionary in d["roads"]:
		var r := Road.new()
		r.idx = roads.size()
		r.id = rd["id"]
		r.name = rd["name"]
		r.cls = int(rd["class"])
		r.loop = bool(rd["loop"])
		r.width = float(rd["width"])
		r.lanes = int(rd["lanes"])
		r.shoulder = float(rd["shoulder"])
		r.limit = float(rd["limit"])
		r.surface = StringName(rd["surface"])
		r.traffic = bool(rd["traffic"])
		r.marking = int(rd["marking"])
		r.ds = ds
		var flat: Array = rd["pos"]
		var pos := PackedVector3Array()
		pos.resize(flat.size() / 3)
		for i in pos.size():
			pos[i] = Vector3(flat[i * 3], flat[i * 3 + 1], flat[i * 3 + 2])
		r.pos = pos
		r.bank = PackedFloat32Array(rd["bank"])
		r.flags = PackedByteArray(rd["flags"])
		r.length = float(rd["length"])
		r.j_start = rd.get("j_start", {})
		r.j_end = rd.get("j_end", {})
		r.city = bool(rd.get("city", false))
		r.median = float(rd.get("median", 0.0))
		r.park = float(rd.get("park", 0.0))
		r.walk = float(rd.get("walk", 0.0))
		r.oneway = bool(rd.get("oneway", false))
		r.rb_node = String(rd.get("rb_node", ""))
		roads.append(r)
	junctions = d.get("junctions", [])
	nodes = d.get("nodes", [])
	_build_hash()
	for rid: String in CityLayout.RACE_ROUTES:
		var rr := _build_route(rid, CityLayout.RACE_ROUTES[rid])
		if rr != null:
			routes[rid] = rr
	return true


func get_road(id: String) -> Road:
	for r in roads:
		if r.id == id:
			return r
	return routes.get(id)


func total_length() -> float:
	var t := 0.0
	for r in roads:
		t += r.length
	return t


func _key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / HASH_CELL), floori(z / HASH_CELL))


func _build_hash() -> void:
	_hash.clear()
	for r in roads:
		for i in r.pos.size():
			var k := _key(r.pos[i].x, r.pos[i].z)
			if not _hash.has(k):
				_hash[k] = PackedInt32Array()
			var arr: PackedInt32Array = _hash[k]
			arr.append(r.idx << 16 | i)
			_hash[k] = arr


## Nearest road sample to `p` (XZ distance). Returns {} if nothing within max_dist.
## Result: {road: Road, index, s, position (centre), forward, distance, lateral}
func nearest(p: Vector3, max_dist := 200.0, filter := Callable()) -> Dictionary:
	var best := INF
	var best_r := -1
	var best_i := -1
	var rad := int(ceil(max_dist / HASH_CELL))
	var c := _key(p.x, p.z)
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var arr: Variant = _hash.get(c + Vector2i(dx, dz))
			if arr == null:
				continue
			for v: int in arr:
				var ri := v >> 16
				var si := v & 0xFFFF
				var q := roads[ri].pos[si]
				var d := (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z)
				if d < best:
					if filter.is_valid() and not filter.call(roads[ri]):
						continue
					best = d
					best_r = ri
					best_i = si
	if best_r < 0 or sqrt(best) > max_dist:
		return {}
	var r := roads[best_r]
	var s := best_i * r.ds
	var fwd := r.flat_tangent_at(s)
	var rt := Vector3(-fwd.z, 0, fwd.x)
	var center := r.point_at(s)
	return {"road": r, "index": best_i, "s": s, "position": center, "forward": fwd, "distance": sqrt(best), "lateral": (p - center).dot(rt)}


## Horizontal distance from p to the nearest paved edge (incl. shoulder) of ANY road within `radius`, measured
## to the centreline segments; negative when p lies on a road surface. INF when no road is that close.
func edge_clearance(p: Vector3, radius := 40.0) -> float:
	var best := INF
	var q := Vector2(p.x, p.z)
	var rad := int(ceil(radius / HASH_CELL))
	var c := _key(p.x, p.z)
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var arr: Variant = _hash.get(c + Vector2i(dx, dz))
			if arr == null:
				continue
			for v: int in arr:
				var r := roads[v >> 16]
				var i := v & 0xFFFF
				var n := r.pos.size()
				for k: int in [i - 1, i]:
					if not r.loop and (k < 0 or k >= n - 1):
						continue
					var a := Vector2(r.pos[posmod(k, n)].x, r.pos[posmod(k, n)].z)
					var b := Vector2(r.pos[posmod(k + 1, n)].x, r.pos[posmod(k + 1, n)].z)
					var ab := b - a
					var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
					best = minf(best, q.distance_to(a + ab * t) - (r.width * 0.5 + r.shoulder))
	return best


## Flag of route samples that cross an intersection box (the gap between two chained streets): no gates there.
const ROUTE_NODE_FLAG := 8


## A race route as one virtual road: the city streets of `def.streets` chained end to end (each oriented to follow
## the previous one), the node boxes between them bridged by straight lines, resampled every `ds`. Its width is
## the narrowest carriageway on the way (between the parking strips), one lane per direction.
func _build_route(rid: String, def: Dictionary) -> Road:
	var segs: Array[Road] = []
	for sid: String in def["streets"]:
		var sr := get_road(sid)
		if sr == null:
			push_warning("[roads] route %s: street %s missing" % [rid, sid])
			return null
		segs.append(sr)
	if segs.size() < 2:
		return null
	var pts := PackedVector3Array()
	var gap := PackedByteArray()
	var width := INF
	for i in segs.size():
		var r := segs[i]
		var n := r.pos.size()
		var fwd := true
		if i == 0:
			var nx := segs[1]
			fwd = _end_gap(r.pos[n - 1], nx) < _end_gap(r.pos[0], nx)
		else:
			var last := pts[pts.size() - 1]
			fwd = last.distance_to(r.pos[0]) < last.distance_to(r.pos[n - 1])
		for k in n:
			pts.append(r.pos[k] if fwd else r.pos[n - 1 - k])
			gap.append(1 if k == 0 and i > 0 else 0)
		width = minf(width, r.width - 2.0 * r.park - r.median)
	var out := Road.new()
	out.idx = -1
	out.id = rid
	out.name = String(def.get("name", rid))
	out.cls = segs[0].cls
	out.loop = false
	out.width = width
	out.lanes = 1
	out.shoulder = 0.0
	out.limit = segs[0].limit
	out.surface = &"asphalt"
	out.traffic = false
	out.marking = 0
	out.ds = ds
	out.city = true
	# Resample: one point every ds along the chained polyline; samples on a bridging segment are flagged.
	var pos := PackedVector3Array([pts[0]])
	var flags := PackedByteArray([0])
	var acc := 0.0
	var next := ds
	for k in range(1, pts.size()):
		var a := pts[k - 1]
		var b := pts[k]
		var l := a.distance_to(b)
		while next <= acc + l and l > 0.0:
			pos.append(a.lerp(b, (next - acc) / l))
			flags.append(ROUTE_NODE_FLAG if gap[k] == 1 else 0)
			next += ds
		acc += l
	out.pos = pos
	out.flags = flags
	out.bank = PackedFloat32Array()
	out.bank.resize(pos.size())
	out.length = float(pos.size() - 1) * ds
	# The node between each pair of streets and the two arms the route uses there.
	for i in range(segs.size() - 1):
		var a_id := segs[i].id
		var b_id := segs[i + 1].id
		for nd: Dictionary in nodes:
			var arms: Array = nd.get("arms", [])
			var ia := -1
			var ib := -1
			for j in arms.size():
				var rd := String((arms[j] as Dictionary).get("road", ""))
				if rd == a_id:
					ia = j
				elif rd == b_id:
					ib = j
			if ia >= 0 and ib >= 0:
				var held: Array = out.route_nodes.get(String(nd["id"]), [])
				for j: int in [ia, ib]:
					if not held.has(j):
						held.append(j)
				out.route_nodes[String(nd["id"])] = held
				break
	return out


static func _end_gap(p: Vector3, r: Road) -> float:
	return minf(p.distance_to(r.pos[0]), p.distance_to(r.pos[r.pos.size() - 1]))
