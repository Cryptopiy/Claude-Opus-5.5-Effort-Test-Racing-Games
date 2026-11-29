extends RefCounted
## Velmora bus line 1 resolved on the road network (CityLayout.BUS_LINE): the streets in travel order with their
## travel direction, the stops (arclength on the kerb lane, kerb point, shelter transform). Used by the traffic
## manager (line buses follow the route and dwell at the stops), the city props (shelters) and the city parking
## (no parked car in front of a stop). Pure data: build(net) once, read the arrays.

## Dwell time at a stop (s) and the kerb length kept free of parked cars around a stop (m, each way).
const DWELL := 12.0
const STOP_CLEAR := 16.0
## Shelter (1.8 m deep) centre behind the kerb: at the back of the sidewalk (m, at least SHELTER_BACK), and its
## height above the road surface.
const SHELTER_BACK := 1.2
const SHELTER_LIFT := 0.15

## [{id, road: RoadNetwork.Road, dir}] in travel order (the loop closes from the last back to the first).
var route: Array = []
## [{name, road_id, road, dir, s, i (index into route), pos: Vector3 (kerb point), shelter: Transform3D}]
var stops: Array = []
var line_id: String = ""
var line_name: String = ""


func build(net: RoadNetwork) -> bool:
	route.clear()
	stops.clear()
	var L: Dictionary = CityLayout.BUS_LINE
	line_id = L["id"]
	line_name = L["name"]
	var ends := {}
	for st: Dictionary in CityLayout.STREETS:
		ends[st["id"]] = [String(st["a"]), String(st["b"])]
	var ids: Array = L["streets"]
	var n := ids.size()
	for i in n:
		var id: String = ids[i]
		var r := net.get_road(id)
		if r == null or not ends.has(id):
			push_warning("[transit] line street %s missing" % id)
			route.clear()
			return false
		var nxt: Array = ends[ids[(i + 1) % n]]
		var e: Array = ends[id]
		# travels a -> b when its b end is the node shared with the next street
		var dir := 1 if (e[1] == nxt[0] or e[1] == nxt[1]) else -1
		if dir < 0 and not (e[0] == nxt[0] or e[0] == nxt[1]):
			push_warning("[transit] line streets %s / %s do not meet" % [id, ids[(i + 1) % n]])
			route.clear()
			return false
		if r.oneway and dir < 0:
			push_warning("[transit] line runs against one-way %s" % id)
			route.clear()
			return false
		route.append({"id": id, "road": r, "dir": dir})
	for sd: Array in L["stops"]:
		var ri := index_of(String(sd[1]))
		if ri < 0:
			continue
		var r2: RoadNetwork.Road = route[ri]["road"]
		var dir2: int = route[ri]["dir"]
		var f := float(sd[2])
		var s := r2.length * (f if dir2 > 0 else 1.0 - f)
		var p := r2.point_at(s)
		var rt := r2.right_at(s) * float(dir2)
		var kerb := p + rt * r2.kerb_hw()
		var q := p + rt * (r2.kerb_hw() + maxf(SHELTER_BACK, r2.walk - 0.95))
		q.y = p.y + SHELTER_LIFT
		# the shelter opens toward model -Z: toward the road
		var to_road := -rt
		var xf := Transform3D(Basis(Vector3.UP, atan2(-to_road.x, -to_road.z)), q)
		stops.append({"name": String(sd[0]), "road_id": r2.id, "road": r2, "dir": dir2, "s": s, "i": ri,
			"pos": kerb, "shelter": xf})
	return true


func index_of(road_id: String) -> int:
	for i in route.size():
		if route[i]["id"] == road_id:
			return i
	return -1


## Route index after i (the loop closes).
func next_index(i: int) -> int:
	return (i + 1) % route.size()


## Index of the first stop at or after route index ri (past arclength s when on that street), and -1 without stops.
func next_stop(ri: int, s: float, min_ahead := 0.0) -> int:
	if stops.is_empty():
		return -1
	for k in route.size():
		var rj := (ri + k) % route.size()
		var best := -1
		var best_d := INF
		for si in stops.size():
			var st: Dictionary = stops[si]
			if st["i"] != rj:
				continue
			var r: RoadNetwork.Road = st["road"]
			var from := s if k == 0 else (0.0 if int(st["dir"]) > 0 else r.length)
			var d := (float(st["s"]) - from) * float(st["dir"])
			if k == 0 and d < min_ahead:
				continue
			if d < best_d:
				best_d = d
				best = si
		if best >= 0:
			return best
	return 0


## Stops near p (2D), within r metres: for the parking (kept clear).
func near_stop(p: Vector3, r: float) -> bool:
	for st: Dictionary in stops:
		if Vector2(p.x - st["pos"].x, p.z - st["pos"].z).length() < r:
			return true
	return false
