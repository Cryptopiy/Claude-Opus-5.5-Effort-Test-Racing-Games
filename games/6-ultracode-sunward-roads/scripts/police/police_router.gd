extends RefCounted
## Road graph of the police: shortest way between two road positions for pursuit, search and patrol routes.
## Unlike the GPS (scripts/ui/gps_route.gd) a police route may break the traffic rules: a one-way street can be
## driven against its direction (at a cost, so it is only taken when clearly shorter) and no turn is banned.
## Graph nodes are road samples at junctions, city node arms and road ends; edges are road stretches plus
## junction / node jumps. A route is a list of legs [road index, first sample, last sample, direction].

const UNPAVED_WEIGHT := 1.3
const AGAINST_ONEWAY := 2.4
## Crossing a city node costs a little more than its length (turning, cross traffic).
const NODE_COST := 5.0

var net: RoadNetwork
var _pos: Array[Vector3] = []
var _road := PackedInt32Array()
var _idx := PackedInt32Array()
## Per graph node: PackedInt32Array of neighbour nodes, PackedFloat32Array of costs, PackedInt32Array of steps
## (+1 / -1 = along the node's road forward / backward, 0 = jump to another road).
var _to: Array[PackedInt32Array] = []
var _cost: Array[PackedFloat32Array] = []
var _step: Array[PackedInt32Array] = []
var _keys: Array[PackedInt32Array] = []
var _key_nodes: Array[PackedInt32Array] = []
var _by_id: Dictionary = {}
# Search scratch (stamped, so nothing is cleared per query).
var _g := PackedFloat32Array()
var _from := PackedInt32Array()
var _from_step := PackedInt32Array()
var _stamp := PackedInt32Array()
var _closed := PackedInt32Array()
var _query: int = 0
var _heap_f := PackedFloat32Array()
var _heap_n := PackedInt32Array()
## Graph nodes expanded by the last query (tests, budget).
var last_expanded: int = 0


func setup(network: RoadNetwork) -> void:
	net = network
	_pos.clear()
	_road.clear()
	_idx.clear()
	_to.clear()
	_cost.clear()
	_step.clear()
	_keys.clear()
	_key_nodes.clear()
	_by_id.clear()
	if net == null:
		return
	var keys: Array[Dictionary] = []
	for r in net.roads:
		var d := {}
		if not r.loop:
			d[0] = true
			d[r.pos.size() - 1] = true
		keys.append(d)
		_by_id[r.id] = r.idx
	var links: Array[PackedInt32Array] = []
	for j: Dictionary in net.junctions:
		var pr: int = _by_id.get(String(j.get("parent", "")), -1)
		var cr: int = _by_id.get(String(j.get("child", "")), -1)
		if pr < 0 or cr < 0:
			continue
		var pi := clampi(int(j.get("parent_index", 0)), 0, net.roads[pr].pos.size() - 1)
		var ci := 0 if int(j.get("child_end", 0)) == 0 else net.roads[cr].pos.size() - 1
		keys[pr][pi] = true
		keys[cr][ci] = true
		links.append(PackedInt32Array([pr, pi, cr, ci]))
	var node_of := {}
	for r in net.roads:
		var d2: Dictionary = keys[r.idx]
		if d2.is_empty():
			d2[0] = true
		var ks: Array = d2.keys()
		ks.sort()
		var pk := PackedInt32Array()
		var pn := PackedInt32Array()
		for k: int in ks:
			var id := _add_node(r.idx, k, r.pos[k])
			node_of[Vector2i(r.idx, k)] = id
			pk.append(k)
			pn.append(id)
		_keys.append(pk)
		_key_nodes.append(pn)
		var w := _weight(r)
		var back := AGAINST_ONEWAY if r.oneway else 1.0
		for a in range(pk.size() - 1):
			var c := float(pk[a + 1] - pk[a]) * r.ds * w
			_arc(pn[a], pn[a + 1], c, 1)
			_arc(pn[a + 1], pn[a], c * back, -1)
		if r.loop and pk.size() >= 2:
			var last := pk.size() - 1
			var c2 := float(r.pos.size() - pk[last] + pk[0]) * r.ds * w
			_arc(pn[last], pn[0], c2, 1)
			_arc(pn[0], pn[last], c2 * back, -1)
	for l in links:
		var a2: int = node_of[Vector2i(l[0], l[1])]
		var b2: int = node_of[Vector2i(l[2], l[3])]
		var c3 := _pos[a2].distance_to(_pos[b2]) + 2.0
		_arc(a2, b2, c3, 0)
		_arc(b2, a2, c3, 0)
	for nd: Dictionary in net.nodes:
		var arms: Array = nd.get("arms", [])
		var ends := PackedInt32Array()
		for arm: Dictionary in arms:
			var ri: int = _by_id.get(String(arm["road"]), -1)
			if ri < 0:
				ends.append(-1)
				continue
			var idx := 0 if int(arm["end"]) == 0 else net.roads[ri].pos.size() - 1
			ends.append(int(node_of.get(Vector2i(ri, idx), -1)))
		for ai in ends.size():
			for aj in ends.size():
				if ai != aj and ends[ai] >= 0 and ends[aj] >= 0:
					_arc(ends[ai], ends[aj], _pos[ends[ai]].distance_to(_pos[ends[aj]]) * 1.1 + NODE_COST, 0)
	var n := _pos.size()
	_g.resize(n)
	_from.resize(n)
	_from_step.resize(n)
	_stamp.resize(n)
	_closed.resize(n)
	_stamp.fill(0)
	_closed.fill(0)


func node_count() -> int:
	return _pos.size()


func road_index(id: String) -> int:
	return int(_by_id.get(id, -1))


func _add_node(road: int, idx: int, pos: Vector3) -> int:
	_pos.append(pos)
	_road.append(road)
	_idx.append(idx)
	_to.append(PackedInt32Array())
	_cost.append(PackedFloat32Array())
	_step.append(PackedInt32Array())
	return _pos.size() - 1


func _arc(a: int, b: int, cost: float, step: int) -> void:
	_to[a].append(b)
	_cost[a].append(cost)
	_step[a].append(step)


func _weight(r: RoadNetwork.Road) -> float:
	return 1.0 if WorldLayout.is_paved(r.cls) else UNPAVED_WEIGHT


## Graph nodes next to sample i of road ri: [node, cost, step] triples (step: direction from the sample to the node).
func _segment_edges(ri: int, i: int) -> Array[Vector3]:
	var r: RoadNetwork.Road = net.roads[ri]
	var pk: PackedInt32Array = _keys[ri]
	var pn: PackedInt32Array = _key_nodes[ri]
	var w := _weight(r)
	var back := AGAINST_ONEWAY if r.oneway else 1.0
	var n := r.pos.size()
	var out: Array[Vector3] = []
	var hi := pk.bsearch(i)
	if hi < pk.size() and pk[hi] == i:
		out.append(Vector3(pn[hi], 0.0, 0.0))
		return out
	if hi < pk.size():
		out.append(Vector3(pn[hi], float(pk[hi] - i) * r.ds * w, 1.0))
	elif r.loop:
		out.append(Vector3(pn[0], float(n - i + pk[0]) * r.ds * w, 1.0))
	if hi > 0:
		out.append(Vector3(pn[hi - 1], float(i - pk[hi - 1]) * r.ds * w * back, -1.0))
	elif r.loop:
		out.append(Vector3(pn[pk.size() - 1], float(i + n - pk[pk.size() - 1]) * r.ds * w * back, -1.0))
	return out


## Cost of staying on one road from sample a to sample b in direction dir.
func _along_cost(r: RoadNetwork.Road, a: int, b: int, dir: int) -> float:
	var n := r.pos.size()
	var steps := (b - a) * dir
	if steps < 0:
		if not r.loop:
			return INF
		steps += n
	var c := float(steps) * r.ds * _weight(r)
	return c * AGAINST_ONEWAY if (r.oneway and dir < 0) else c


# ------------------------------------------------------------------ binary heap (f, node)

func _push(f: float, node: int) -> void:
	_heap_f.append(f)
	_heap_n.append(node)
	var i := _heap_f.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if _heap_f[p] <= f:
			break
		_heap_f[i] = _heap_f[p]
		_heap_n[i] = _heap_n[p]
		i = p
	_heap_f[i] = f
	_heap_n[i] = node


func _pop() -> int:
	var top := _heap_n[0]
	var last := _heap_f.size() - 1
	var f := _heap_f[last]
	var node := _heap_n[last]
	_heap_f.resize(last)
	_heap_n.resize(last)
	if last == 0:
		return top
	var i := 0
	while true:
		var c := i * 2 + 1
		if c >= last:
			break
		if c + 1 < last and _heap_f[c + 1] < _heap_f[c]:
			c += 1
		if _heap_f[c] >= f:
			break
		_heap_f[i] = _heap_f[c]
		_heap_n[i] = _heap_n[c]
		i = c
	_heap_f[i] = f
	_heap_n[i] = node
	return top


# ------------------------------------------------------------------ routing

## Legs from sample `from_i` of road `from_road` to sample `to_i` of road `to_road`: an Array of
## PackedInt32Array [road, first sample, last sample, direction]. Empty when there is no way (or it would cost more
## than max_cost metres). `start_dir` (+1 / -1 / 0) is the direction the unit already drives along its road:
## turning round on the spot costs `uturn_cost` extra metres.
func route(from_road: int, from_i: int, to_road: int, to_i: int, start_dir := 0, uturn_cost := 60.0, max_cost := 6000.0) -> Array[PackedInt32Array]:
	var legs: Array[PackedInt32Array] = []
	last_expanded = 0
	if net == null or from_road < 0 or to_road < 0:
		return legs
	var goal_pos := net.roads[to_road].pos[to_i]
	var best := max_cost
	var direct_dir := 0
	if from_road == to_road:
		var r: RoadNetwork.Road = net.roads[from_road]
		for d: int in [1, -1]:
			var c := _along_cost(r, from_i, to_i, d)
			if start_dir != 0 and d != start_dir and from_i != to_i:
				c += uturn_cost
			if c < best:
				best = c
				direct_dir = d
	# Goal: cost from each neighbouring graph node of the goal sample to the goal (reverse of the edge direction).
	var goal_cost := {}
	var goal_step := {}
	var rg: RoadNetwork.Road = net.roads[to_road]
	var gback := AGAINST_ONEWAY if rg.oneway else 1.0
	for e in _segment_edges(to_road, to_i):
		var gn := int(e.x)
		var st := -int(e.z)
		# (e.y is the cost sample -> node; the way node -> sample runs the other direction of the road)
		var base := e.y / (gback if int(e.z) < 0 else 1.0)
		goal_cost[gn] = base * (gback if st < 0 else 1.0)
		goal_step[gn] = st
	_query += 1
	_heap_f.resize(0)
	_heap_n.resize(0)
	for e in _segment_edges(from_road, from_i):
		var sn := int(e.x)
		var c0 := e.y
		if start_dir != 0 and int(e.z) != 0 and int(e.z) != start_dir:
			c0 += uturn_cost
		if _stamp[sn] != _query or c0 < _g[sn]:
			_stamp[sn] = _query
			_g[sn] = c0
			_from[sn] = -1
			_from_step[sn] = int(e.z)
			_push(c0 + _pos[sn].distance_to(goal_pos), sn)
	var end_node := -1
	while not _heap_f.is_empty():
		if _heap_f[0] >= best:
			break
		var u := _pop()
		if _closed[u] == _query:
			continue
		_closed[u] = _query
		last_expanded += 1
		var gu := _g[u]
		if goal_cost.has(u):
			var total := gu + float(goal_cost[u])
			if total < best:
				best = total
				end_node = u
		var to := _to[u]
		var cost := _cost[u]
		var step := _step[u]
		for k in to.size():
			var v := to[k]
			var gv := gu + cost[k]
			if gv >= best:
				continue
			if _stamp[v] != _query or gv < _g[v]:
				_stamp[v] = _query
				_g[v] = gv
				_from[v] = u
				_from_step[v] = step[k]
				_push(gv + _pos[v].distance_to(goal_pos), v)
	if end_node < 0:
		if direct_dir != 0:
			legs.append(PackedInt32Array([from_road, from_i, to_i, direct_dir]))
		return legs
	# Walk back: nodes from the goal side to the start side.
	var chain := PackedInt32Array()
	var n := end_node
	while n >= 0:
		chain.append(n)
		n = _from[n]
	chain.reverse()
	# First leg: from the start sample to the first node.
	var first := chain[0]
	var fs := _from_step[first]
	if fs != 0 and _idx[first] != from_i:
		legs.append(PackedInt32Array([from_road, from_i, _idx[first], fs]))
	for k in range(1, chain.size()):
		var b := chain[k]
		var st2 := _from_step[b]
		if st2 != 0:
			legs.append(PackedInt32Array([_road[b], _idx[chain[k - 1]], _idx[b], st2]))
	var gs: int = goal_step[end_node]
	if gs != 0 and _idx[end_node] != to_i:
		legs.append(PackedInt32Array([to_road, _idx[end_node], to_i, gs]))
	return legs


## Total length of a route in metres (without the jumps).
## Metres along a road from sample i to the nearest graph node (a junction or the end of the road).
func node_gap(road: int, i: int) -> float:
	var pk: PackedInt32Array = _keys[road]
	if pk.is_empty():
		return INF
	var r: RoadNetwork.Road = net.roads[road]
	var n := r.pos.size()
	var hi := pk.bsearch(i)
	var best := INF
	if hi < pk.size():
		best = float(pk[hi] - i)
	elif r.loop:
		best = float(pk[0] + n - i)
	if hi > 0:
		best = minf(best, float(i - pk[hi - 1]))
	elif r.loop:
		best = minf(best, float(i + n - pk[pk.size() - 1]))
	return best * r.ds


## A graph node (a junction, a city node arm) lies on the road strictly between samples a and b, the short way
## round on a loop: a car between them could have turned off there.
func node_between(road: int, a: int, b: int) -> bool:
	var pk: PackedInt32Array = _keys[road]
	if pk.is_empty():
		return false
	var lo := mini(a, b)
	var hi := maxi(a, b)
	var r: RoadNetwork.Road = net.roads[road]
	if r.loop and hi - lo > r.pos.size() / 2:
		# The short way goes over the seam of the loop.
		return pk[0] < lo or pk[pk.size() - 1] > hi
	var k := pk.bsearch(lo + 1)
	return k < pk.size() and pk[k] < hi


func legs_length(legs: Array[PackedInt32Array]) -> float:
	var total := 0.0
	for l in legs:
		var r: RoadNetwork.Road = net.roads[l[0]]
		var steps := (l[2] - l[1]) * l[3]
		if steps < 0:
			steps += r.pos.size()
		total += float(steps) * r.ds
	return total


## Roads reachable from a road position by driving `dist` metres in direction dir, following the straightest
## way through junctions: the predicted way of a fleeing car. Returns legs like route().
func ahead(road: int, i: int, dir: int, dist: float) -> Array[PackedInt32Array]:
	var legs: Array[PackedInt32Array] = []
	var left := dist
	var ri := road
	var at := i
	var d := dir
	for guard in 12:
		var r: RoadNetwork.Road = net.roads[ri]
		var pk: PackedInt32Array = _keys[ri]
		var pn: PackedInt32Array = _key_nodes[ri]
		var n := r.pos.size()
		# Next key node in direction d.
		var hi := pk.bsearch(at)
		var key := -1
		if d > 0:
			if hi < pk.size() and pk[hi] == at:
				hi += 1
			if hi < pk.size():
				key = hi
			elif r.loop:
				key = 0
		else:
			if hi > 0:
				key = hi - 1
			elif r.loop:
				key = pk.size() - 1
		if key < 0:
			break
		var steps := (pk[key] - at) * d
		if steps <= 0 and r.loop:
			steps += n
		var seg := float(steps) * r.ds
		if seg >= left:
			var stop := at + d * int(left / r.ds)
			stop = posmod(stop, n) if r.loop else clampi(stop, 0, n - 1)
			legs.append(PackedInt32Array([ri, at, stop, d]))
			return legs
		legs.append(PackedInt32Array([ri, at, pk[key], d]))
		left -= seg
		at = pk[key]
		# Straightest continuation at this node: stay on the road, or jump to the road that best keeps the heading.
		var u := pn[key]
		var heading := _dir_at(r, at, d)
		var best_dot := -2.0
		var nr := ri
		var ni := at
		var nd := d
		# (staying on the road)
		if r.loop or (at > 0 and at < n - 1):
			best_dot = 0.985
		for k in _to[u].size():
			if _step[u][k] != 0:
				continue
			var v := _to[u][k]
			var r2: RoadNetwork.Road = net.roads[_road[v]]
			var i2 := _idx[v]
			for d2: int in [1, -1]:
				if not r2.loop and ((d2 > 0 and i2 >= r2.pos.size() - 1) or (d2 < 0 and i2 <= 0)):
					continue
				var dot := heading.dot(_dir_at(r2, i2, d2))
				if dot > best_dot:
					best_dot = dot
					nr = _road[v]
					ni = i2
					nd = d2
		if best_dot < -1.5:
			break
		ri = nr
		at = ni
		d = nd
	return legs


func _dir_at(r: RoadNetwork.Road, i: int, d: int) -> Vector3:
	var n := r.pos.size()
	var a := posmod(i + d * 2, n) if r.loop else clampi(i + d * 2, 0, n - 1)
	var v := r.pos[a] - r.pos[i]
	v.y = 0.0
	if v.length() < 0.01:
		var b := posmod(i - d * 2, n) if r.loop else clampi(i - d * 2, 0, n - 1)
		v = r.pos[i] - r.pos[b]
		v.y = 0.0
	return v.normalized() if v.length() > 0.001 else Vector3.FORWARD


## Road positions `dist` metres of driving away from a road position, one per branch of the network (every way a
## car could have gone, or could come from): Array of PackedInt32Array [road, sample, direction that leads AWAY
## from the origin, metres from the junction passed last (from the origin when there was none)]. Used for spawn points round the player and for search points round a last known position.
func fan(road: int, i: int, dist: float, max_points := 12) -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = []
	if net == null or road < 0:
		return out
	_query += 1
	_heap_f.resize(0)
	_heap_n.resize(0)
	var r0: RoadNetwork.Road = net.roads[road]
	var n0 := r0.pos.size()
	for e in _segment_edges(road, i):
		var st := int(e.z)
		var plain := e.y / (_weight(r0) * (AGAINST_ONEWAY if (r0.oneway and st < 0) else 1.0))
		if st != 0 and plain >= dist:
			var s := i + st * int(dist / r0.ds)
			s = posmod(s, n0) if r0.loop else clampi(s, 0, n0 - 1)
			out.append(PackedInt32Array([road, s, st, int(dist)]))
			continue
		var sn := int(e.x)
		if _stamp[sn] != _query or plain < _g[sn]:
			_stamp[sn] = _query
			_g[sn] = plain
			_push(plain, sn)
	# A dead end on the start road (no key node that way): the road simply ends, nothing to add.
	while not _heap_f.is_empty() and out.size() < max_points:
		var u := _pop()
		if _closed[u] == _query:
			continue
		_closed[u] = _query
		var gu := _g[u]
		var to := _to[u]
		var cost := _cost[u]
		var step := _step[u]
		var ru: RoadNetwork.Road = net.roads[_road[u]]
		var w := _weight(ru)
		for k in to.size():
			var v := to[k]
			var st2 := step[k]
			# Plain metres of this edge (the search here measures driving distance, not route cost).
			var len := cost[k]
			if st2 != 0:
				len = cost[k] / (w * (AGAINST_ONEWAY if (ru.oneway and st2 < 0) else 1.0))
			var gv := gu + len
			if st2 != 0 and gv >= dist:
				if _closed[v] == _query:
					continue   # the far end was reached another way: this stretch lies inside the circle
				var nn := ru.pos.size()
				var s2 := _idx[u] + st2 * int((dist - gu) / ru.ds)
				s2 = posmod(s2, nn) if ru.loop else clampi(s2, 0, nn - 1)
				out.append(PackedInt32Array([_road[u], s2, st2, int(dist - gu)]))
				continue
			if gv >= dist:
				continue
			if _stamp[v] != _query or gv < _g[v]:
				_stamp[v] = _query
				_g[v] = gv
				_push(gv, v)
	return out


## RoadNetwork.nearest() looks at x / z only; this one also keeps to the level the position is on, so a car under
## the viaduct or beside a bridge ramp is not placed on the road above it (and the other way round).
func nearest(p: Vector3, max_dist: float, level_tolerance := 5.0) -> Dictionary:
	var res := net.nearest(p, max_dist)
	var skip: Array[RoadNetwork.Road] = []
	while not res.is_empty() and absf((res["position"] as Vector3).y - p.y) > level_tolerance and skip.size() < 3:
		skip.append(res["road"])
		res = net.nearest(p, max_dist, func(r: RoadNetwork.Road) -> bool: return not skip.has(r))
	return res
