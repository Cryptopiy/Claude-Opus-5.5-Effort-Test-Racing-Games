extends RefCounted
## Drivable polyline of one police unit: road centre-line points of a route (PoliceRouter legs) and / or free
## points across open ground, with the lateral room, the default lane and a planned speed per point.
## Lateral offsets are relative to the travel direction (+ = right), like RoadNetwork.Road.lane_offset().

## Point flags.
const F_BRIDGE := 1
const F_TUNNEL := 2
## The left half of the road carries oncoming traffic.
const F_ONCOMING := 4
## Free point (open ground, node crossing): no road under it.
const F_FREE := 8

const STEP_SAMPLES := 2
const FREE_ROOM := 3.0
## Tightest turn the speed plan assumes at a joint between two roads (1 / m): a car cuts such a corner on an arc
## of some 6.5 m, it does not follow the kink of the centre lines.
const MAX_KAPPA := 0.154
## A sharp corner (rad) is approached at its own speed over the last metres: braking and turning in do not mix.
const SHARP := 0.6
const CORNER_HOLD := 8.0

var pts := PackedVector3Array()
var right := PackedVector3Array()
var lane := PackedFloat32Array()
var lat_min := PackedFloat32Array()
var lat_max := PackedFloat32Array()
var limit := PackedFloat32Array()
## Grip of the surface under each point (tyres and wetness included), for the speed plan.
var grip := PackedFloat32Array()
var road := PackedInt32Array()
var flags := PackedByteArray()
var cum := PackedFloat32Array()
var v_plan := PackedFloat32Array()
## Index of the last point that came from the route (the points after it lead to the target itself).
var route_end: int = -1
## True when the whole route fitted into the path (it was not cut at max_len).
var complete: bool = true
## Set by the driver before points are added: the car's off-road tyre share and the wetness of the world.
var tyres: float = 0.0
var wet: float = 0.0
## Stop lines on the way (a leg that ends at a city node): path index, node id, arm index of the node.
var stops_i := PackedInt32Array()
var stops_node := PackedStringArray()
var stops_arm := PackedInt32Array()


func clear() -> void:
	pts.resize(0)
	grip.resize(0)
	right.resize(0)
	lane.resize(0)
	lat_min.resize(0)
	lat_max.resize(0)
	limit.resize(0)
	road.resize(0)
	flags.resize(0)
	cum.resize(0)
	v_plan.resize(0)
	route_end = -1
	complete = true
	stops_i.resize(0)
	stops_node.resize(0)
	stops_arm.resize(0)


func size() -> int:
	return pts.size()


func length() -> float:
	return cum[cum.size() - 1] if cum.size() > 0 else 0.0


## Appends the samples of one route leg. `outer` picks the kerb-side lane (patrols) instead of the centre-side
## one. Returns false when the path reached max_len (the rest of the route is dropped).
func add_leg(net: RoadNetwork, leg: PackedInt32Array, max_len: float, outer := false) -> bool:
	var r: RoadNetwork.Road = net.roads[leg[0]]
	var n := r.pos.size()
	var d := leg[3]
	var steps := (leg[2] - leg[1]) * d
	if steps < 0:
		steps += n
	var ln := 0.0
	if r.traffic:
		ln = r.lane_offset(r.lanes if outer else 1)
		if r.oneway:
			ln *= float(d)
	var room := r.width * 0.5 - r.park - 1.0
	if r.park <= 0.0:
		room += r.shoulder * 0.5
	var lo := -room
	if r.median > 0.0:
		lo = r.median * 0.5 + 1.2
	var fl := 0
	if r.traffic and not r.oneway and r.median <= 0.0:
		fl |= F_ONCOMING
	var lim := r.limit / 3.6
	var g := Surfaces.get_surface(r.surface).grip_for(tyres, wet)
	var k := 0
	var total := _total()
	while true:
		var i := leg[1] + d * k
		i = posmod(i, n) if r.loop else clampi(i, 0, n - 1)
		var p := r.pos[i]
		if pts.size() > 0:
			var gap := Vector2(p.x - pts[pts.size() - 1].x, p.z - pts[pts.size() - 1].z).length()
			# The first sample of a leg is the last one of the leg before it (the joint): once is enough.
			if k == 0 and gap < 1.5 and steps > 0:
				k = mini(STEP_SAMPLES, steps)
				continue
			total += gap
		pts.append(p)
		grip.append(g)
		lane.append(ln)
		lat_min.append(lo)
		lat_max.append(room)
		limit.append(lim)
		road.append(r.idx)
		flags.append(fl | (r.flags[i] & 3))
		route_end = pts.size() - 1
		if total > max_len:
			complete = false
			return false
		if k >= steps:
			break
		k = mini(k + STEP_SAMPLES, steps)
	# The leg runs into a city node: its last sample is the stop line of that arm.
	if not r.loop and (leg[2] == 0 or leg[2] == n - 1):
		var je: Dictionary = r.j_start if leg[2] == 0 else r.j_end
		if je.has("node"):
			stops_i.append(pts.size() - 1)
			stops_node.append(String(je["node"]))
			stops_arm.append(-1 - (0 if leg[2] == 0 else 1))
	return true


## Drops route points that lie beyond `goal` (a route ends at the road sample nearest to the goal, which can be
## a few metres past it): the path must not double back to reach its last point.
func trim_past(goal: Vector3) -> void:
	while pts.size() >= 3:
		var n := pts.size()
		var a := pts[n - 2]
		var b := pts[n - 1]
		if Vector2(goal.x - b.x, goal.z - b.z).dot(Vector2(b.x - a.x, b.z - a.z)) >= 0.0:
			break
		pts.resize(n - 1)
		lane.resize(n - 1)
		lat_min.resize(n - 1)
		lat_max.resize(n - 1)
		limit.resize(n - 1)
		grip.resize(n - 1)
		road.resize(n - 1)
		flags.resize(n - 1)
		route_end = n - 2
		while stops_i.size() > 0 and stops_i[stops_i.size() - 1] > route_end:
			stops_i.resize(stops_i.size() - 1)
			stops_node.resize(stops_node.size() - 1)
			stops_arm.resize(stops_arm.size() - 1)


## Appends a free point (open ground, the target itself).
func add_point(p: Vector3, speed_limit := 90.0) -> void:
	pts.append(p)
	lane.append(0.0)
	lat_min.append(-FREE_ROOM)
	lat_max.append(FREE_ROOM)
	limit.append(speed_limit)
	grip.append(Surfaces.get_surface(&"grass").grip_for(tyres, wet))
	road.append(-1)
	flags.append(F_FREE)


func _total() -> float:
	var t := 0.0
	for i in range(1, pts.size()):
		t += Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
	return t


## Drops points that double back on the start (a route begins at the road sample nearest to the car, which can lie
## a little behind it) and computes right vectors, distances and the speed plan.
## lat_accel: lateral acceleration the plan allows in bends (m/s^2); decel: braking it counts on (m/s^2).
func finish(lat_accel: float, decel: float, v_max: float, end_speed := -1.0, obey_limits := false) -> void:
	var n := pts.size()
	right.resize(n)
	cum.resize(n)
	v_plan.resize(n)
	if n == 0:
		return
	var acc := 0.0
	for i in n:
		if i > 0:
			acc += Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
		cum[i] = acc
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, n - 1)]
		# The last road point before the free point that leads to the goal keeps the direction of the road: the goal
		# lies to one side of the centre line and would skew the lane line there (a bend that does not exist).
		if i == route_end and i > 0 and i < n - 1:
			b = pts[i]
		var t := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if t.length() < 0.01:
			right[i] = right[i - 1] if i > 0 else Vector3.RIGHT
		else:
			t = t.normalized()
			right[i] = Vector3(-t.z, 0.0, t.x)
	# Curvature limit on the lane line, then a backward braking pass.
	var corners := PackedInt32Array()
	var prev := _lane_point(0)
	var cur := prev
	for i in n:
		var nxt := _lane_point(mini(i + 1, n - 1))
		var v := v_max
		if obey_limits or (flags[i] & F_FREE) != 0:
			v = minf(v, limit[i])
		# The joint between the route and the free point that leads to the goal is not a bend to brake for: the
		# goal moves, and the driver aims at it directly on the last metres.
		var joint := i == route_end and i == n - 2 and (flags[n - 1] & F_FREE) != 0
		if i > 0 and i < n - 1 and not joint:
			var d1 := Vector2(cur.x - prev.x, cur.z - prev.z)
			var d2 := Vector2(nxt.x - cur.x, nxt.z - cur.z)
			var l1 := d1.length()
			var l2 := d2.length()
			if l1 > 0.2 and l2 > 0.2:
				var ang := absf(d1.angle_to(d2))
				var kappa := minf(ang / maxf((l1 + l2) * 0.5, 1.5), MAX_KAPPA)
				if kappa > 0.0001:
					v = minf(v, sqrt(lat_accel * grip[i] / kappa))
				if ang > SHARP:
					corners.append(i)
		v_plan[i] = v
		prev = cur
		cur = nxt
	for c in corners:
		var j := c - 1
		while j >= 0 and cum[c] - cum[j] < CORNER_HOLD:
			v_plan[j] = minf(v_plan[j], v_plan[c])
			j -= 1
	if end_speed >= 0.0:
		v_plan[n - 1] = minf(v_plan[n - 1], end_speed)
	for i in range(n - 2, -1, -1):
		var ds := cum[i + 1] - cum[i]
		v_plan[i] = minf(v_plan[i], sqrt(v_plan[i + 1] * v_plan[i + 1] + 2.0 * decel * minf(grip[i], 1.0) * ds))


func _lane_point(i: int) -> Vector3:
	return pts[i] + right[i] * lane[i]


## Index of the path point nearest to pos, searched from `hint` onward (a few points back too).
func nearest_index(pos: Vector3, hint: int, reach := 14) -> int:
	var n := pts.size()
	if n == 0:
		return -1
	var best := clampi(hint, 0, n - 1)
	var bd := INF
	for i in range(maxi(hint - 3, 0), mini(hint + reach, n)):
		var d := Vector2(pts[i].x - pos.x, pts[i].z - pos.z).length_squared()
		if d < bd:
			bd = d
			best = i
	return best


## Point `ahead` metres along the lane line from path point i (clamped to the end), shifted `shift` metres
## sideways from the default lane within the lateral room.
func target(i: int, ahead: float, shift: float) -> Vector3:
	var n := pts.size()
	var want := cum[i] + ahead
	var j := i
	while j < n - 1 and cum[j + 1] < want:
		j += 1
	if j >= n - 1:
		return _shifted(n - 1, shift)
	var f := (want - cum[j]) / maxf(cum[j + 1] - cum[j], 0.01)
	return _shifted(j, shift).lerp(_shifted(j + 1, shift), clampf(f, 0.0, 1.0))


func _shifted(i: int, shift: float) -> Vector3:
	return pts[i] + right[i] * clampf(lane[i] + shift, lat_min[i], lat_max[i])


## Planned speed `ahead` metres past point i (the lowest on the way).
func plan_speed(i: int, ahead: float) -> float:
	var n := v_plan.size()
	if n == 0:
		return 0.0
	var v := v_plan[i]
	var want := cum[i] + ahead
	var j := i + 1
	while j < n and cum[j] <= want:
		v = minf(v, v_plan[j])
		j += 1
	return v


## Distance along the path and signed lateral offset (from the centre line, + right) of a world position near the
## stretch that starts at point i: Vector2(along from point i, lateral). along < 0: behind point i.
func project(pos: Vector3, i: int, reach: float) -> Vector2:
	var n := pts.size()
	var best_i := i
	var bd := INF
	var j := i
	while j < n and cum[j] - cum[i] <= reach:
		var d := Vector2(pts[j].x - pos.x, pts[j].z - pos.z).length_squared()
		if d < bd:
			bd = d
			best_i = j
		j += 1
	var rel := pos - pts[best_i]
	var t := Vector3(right[best_i].z, 0.0, -right[best_i].x)
	return Vector2(cum[best_i] - cum[i] + rel.dot(t), rel.dot(right[best_i]))


## Index of the last point at or before `s` metres along the path.
func index_at(s: float) -> int:
	var j := 0
	var n := cum.size()
	while j < n - 1 and cum[j + 1] <= s:
		j += 1
	return j


## Exact distance along the centre line of the point nearest to pos within the first `reach` metres (segment by
## segment, so a sharp corner does not bend the answer); negative when pos lies short of the first point.
func along(pos: Vector3, reach: float) -> float:
	var n := pts.size()
	if n < 2:
		return 0.0
	var best := 0.0
	var bd := INF
	var p := Vector2(pos.x, pos.z)
	var j := 0
	while j < n - 1 and cum[j] <= reach:
		var a := Vector2(pts[j].x, pts[j].z)
		var ab := Vector2(pts[j + 1].x, pts[j + 1].z) - a
		var len := ab.length()
		var t := (p - a).dot(ab) / (len * len) if len > 0.01 else 0.0
		var d := p.distance_squared_to(a + ab * clampf(t, 0.0, 1.0))
		if d < bd:
			bd = d
			best = t * len if (j == 0 and t < 0.0) else cum[j] + clampf(t, 0.0, 1.0) * len
		j += 1
	return best
