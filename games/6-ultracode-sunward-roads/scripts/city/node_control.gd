extends RefCounted
## Right of way at the city intersection nodes for the traffic (owned by TrafficManager; see CITY_DESIGN.md 5.4).
## A vehicle at a node's stop line enters only when
##   1. the node's rule lets its movement go: the signal (Game.city.signals) is green, or amber too late to stop
##      (permissive lefts also wait for oncoming traffic); on a priority node a minor arm waits for every
##      conflicting movement of the major road that is approaching; on an all-way stop it has stopped and nobody
##      who arrived earlier is waiting on a conflicting movement;
##   2. no conflicting movement (crossing or merging path) is in the box, and nobody else holds a conflicting go;
##   3. its target lane has room for it beyond the node (don't block the box);
##   4. the player is not standing in the box.
## Vehicles therefore never stop inside a node, and conflicting movements never share it: no gridlock by
## construction. TrafficManager's watchdog removes an unseen vehicle that has stood still for too long.

const LaneGraph := preload("res://scripts/traffic/lane_graph.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")
const CityLayout := preload("res://scripts/city/city_layout.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")

const B_COMFORT := 2.6
## Hardest braking a driver accepts for an amber light (m/s^2); further in, it drives on.
const B_AMBER := 4.0
## Braking a committed driver uses when it sees it will not clear the line before red.
const B_HARD := 5.0
const APPROACH_T := 5.0
const APPROACH_T_LEFT := 4.0
const APPROACH_M := 45.0
const BOX_MARGIN := 4.0
## A green is taken rolling from this far out; a yield / stop arm decides at the line.
const GO_RANGE := 40.0

var tm: Node
var counters := {"box_waits": 0, "node_entries": 0, "zebra_waits": 0}


func _init(manager: Node) -> void:
	tm = manager


func _signals() -> CitySignals:
	var c: Node = Game.city
	return c.signals if c != null else null


## Speed limit for v (on its lane, d metres before the stop line of its chosen node movement cn).
func limit(v: RefCounted, cn: LaneGraph.Connector, d: float, delta: float) -> float:
	if d > 80.0:
		return INF
	var front: float = v.length * 0.5 + (2.0 if v.mode == 1 else 0.8)   # (a physics car brakes with lag: 1.2 m more)
	var stop_v := _stop_v(v, d - front, B_COMFORT)
	var j := cn.junction
	var sig := _signals()
	var nid := j.node_id
	var signal_on := sig != null and sig.has(nid) and not sig.flashing(nid)
	var st := sig.state(nid, cn.arm_in, cn.move) if signal_on else CitySignals.OFF
	# People on the zebra of the arm it comes from or goes to: it waits at its line (a go it can still stop for
	# is dropped; a car committed at the line drives on: the people only step out when nothing is that close).
	var city: Node = Game.city
	if city != null and not city.zebra_peds.is_empty() and (city.zebra_busy(nid, cn.arm_in) or city.zebra_busy(nid, cn.arm_out)):
		if not v.go or (d > front + 1.5 and _can_stop(v, d, front, B_HARD)):
			v.go = false
			counters["zebra_waits"] += 1
			return _hold(v, d, front, delta, stop_v)
	if v.go:
		if d < front + 1.5:
			return INF   # committed: its nose is at the line
		if signal_on and st != CitySignals.GREEN and _late(v, cn, d, sig, st) and _can_stop(v, d, front, B_HARD):
			v.go = false
		elif _clear(v, cn, true):
			# (a go taken on green / late amber is kept when it can no longer stop: the all-red clears it)
			return INF
		else:
			v.go = false
	if signal_on:
		if st == CitySignals.AMBER and cn.move == 2 and v.waited and v.speed < 1.0 and d < front + 2.0 \
				and not _protected(sig, nid, cn) and sig.time_left(nid, cn.arm_in, cn.move) > 1.5 \
				and not _oncoming_committed(v, cn) and _clear(v, cn, false):
			# A permissive left turner that waited at the line through a green of steady oncoming traffic turns
			# on the amber once the oncoming stream stops (without it, it could wait for good at a busy node).
			return _grant(v)
		if st == CitySignals.RED or (st == CitySignals.AMBER and (_can_stop(v, d, front) or v.speed < 3.0
				or (_late(v, cn, d, sig, st) and _can_stop(v, d, front, B_HARD)))):
			# (a red light is not a wait: wait_t drives patience, all-way order and the jam watchdog)
			return stop_v
		if d > GO_RANGE and st == CitySignals.GREEN:
			return INF
		# (an amber it can no longer stop for is run, from whatever distance: left without a go there, the
		# red caught it 20 m out at 55 km/h and it rolled over the line)
		if cn.move == 2 and not _protected(sig, nid, cn) and _oncoming(v, cn, APPROACH_T_LEFT):
			return _hold(v, d, front, delta, stop_v)
		if _clear(v, cn, false):
			return _grant(v)
		return _hold(v, d, front, delta, stop_v)
	var ctl := _ctl(cn, sig)
	if ctl == CityRules.Ctl.FREE:
		if d > GO_RANGE:
			return INF
		if cn.move == 2 and _oncoming(v, cn, APPROACH_T_LEFT):
			return _hold(v, d, front, delta, stop_v)
		if _clear(v, cn, false):
			return _grant(v)
		return _hold(v, d, front, delta, stop_v)
	var at_line := d < front + 6.0
	if ctl == CityRules.Ctl.STOP:
		# All-way stop: a full stop, then first come first served.
		if not (at_line and v.speed < 0.5 and v.wait_t > 0.8):
			return _hold(v, d, front, delta, stop_v)
		if _earlier_waiting(v, cn):
			return _hold(v, d, front, delta, stop_v)
		if _clear(v, cn, false):
			return _grant(v)
		return _hold(v, d, front, delta, stop_v)
	# Give way: slow at the line, nobody of a higher arm approaching on a conflicting movement.
	if not at_line:
		return sqrt(12.0 + 2.0 * B_COMFORT * maxf(d - front - 2.0, 0.0))
	# (at the line it looks whatever its speed: a car still above walking pace there must not roll through blind)
	if _major_approaching(v, cn, sig):
		return _hold(v, d, front, delta, stop_v)
	if _clear(v, cn, false):
		return _grant(v)
	return _hold(v, d, front, delta, stop_v)


## Short links (a city block of 15-30 m between two nodes): the stop line of the next signal is too close to
## stop for once a car is out of the box at speed, so it is braked for from inside the box (and from before
## it). Speed limit for v from the signal after the node it is crossing / about to cross: INF unless that
## signal (no movement green from its arm, not flashing) is within LOOKAHEAD_M along the planned path.
const LOOKAHEAD_M := 45.0


func next_signal_limit(v: RefCounted) -> float:
	var cn: LaneGraph.Connector = v.conn
	var dist := 0.0
	if cn != null:
		dist = cn.length - v.c
	else:
		cn = v.choice
		if cn == null or v.decision == null or (cn.yield_mode != LaneGraph.Yield.NODE and not cn.to_lane.road.city):
			return INF
		var sa := _signals()
		var na := cn.junction.node_id
		# (a roundabout exit is a plain junction: a lorry out of it onto a 21 m link overran the next line)
		if cn.yield_mode == LaneGraph.Yield.NODE and v.go and sa != null and sa.has(na) and not sa.flashing(na) and sa.state(na, cn.arm_in, cn.move) != CitySignals.GREEN:
			return INF   # running a late amber: clears this node first (it brakes for the next one in the box)
		dist = v.lane.sdist(v.s, v.decision.at_s) + cn.length
	if dist > LOOKAHEAD_M:
		return INF
	var nxt: LaneGraph.Decision = tm.graph.next_decision(cn.to_lane, cn.to_s)
	if nxt == null or not nxt.mandatory or nxt.junction == null or nxt.junction.node.is_empty():
		return INF
	dist += cn.to_lane.sdist(cn.to_s, nxt.at_s)
	if dist > LOOKAHEAD_M or nxt.options.is_empty():
		return INF
	var sig := _signals()
	var nid := nxt.junction.node_id
	var front: float = v.length * 0.5 + (2.0 if v.mode == 1 else 0.8)
	if sig == null or not sig.has(nid) or sig.flashing(nid):
		# A give-way / all-way node a short block ahead: the speed it must be down to at that line (a lorry
		# out of the last box at speed ran over the give-way line of a 15 m link).
		var worst: int = CityRules.Ctl.FREE
		for o2: LaneGraph.Connector in nxt.options:
			worst = maxi(worst, _ctl(o2, sig))
		if worst == CityRules.Ctl.FREE:
			return INF
		if worst == CityRules.Ctl.STOP:
			return _stop_v(v, dist - front, B_AMBER)
		return sqrt(12.0 + 2.0 * B_AMBER * maxf(dist - front - 2.0, 0.0))
	var arm: int = (nxt.options[0] as LaneGraph.Connector).arm_in
	for o: LaneGraph.Connector in nxt.options:
		var st := sig.state(nid, arm, o.move)
		if st == CitySignals.GREEN and sig.time_left(nid, arm, o.move) > dist / maxf(v.speed, 3.0):
			return INF
	return _stop_v(v, dist - front, B_AMBER)


## Target speed that stops v `room` metres ahead. On the braking profile sqrt(2 b room); above it (it came in
## fast, or the light just changed) the target asked of the speed controller (accel = 1.3 * error, see
## TrafficManager._move_kinematic) is lowered so the deceleration actually reached is the one needed:
## without that lag compensation a car stopped 2-3 m late, over the line and into the box.
func _stop_v(v: RefCounted, room: float, b: float) -> float:
	if room <= 0.05:
		return 0.0
	var prof := sqrt(2.0 * b * room)
	if v.speed <= prof:
		return prof
	var a_req: float = v.speed * v.speed / (2.0 * room)
	return maxf(v.speed - a_req / 1.3, 0.0)


func _grant(v: RefCounted) -> float:
	v.go = true
	counters["node_entries"] += 1
	v.waited = false
	return INF


func _hold(v: RefCounted, d: float, front: float, delta: float, stop_v: float) -> float:
	_wait(v, d, front, delta)
	return stop_v


func _wait(v: RefCounted, d: float, front: float, delta: float) -> void:
	if v.speed < 0.6 and d < front + 4.0:
		v.wait_t += delta
		if v.wait_t > 0.5:
			v.waited = true


func _can_stop(v: RefCounted, d: float, front: float, b: float = B_AMBER) -> bool:
	var room := d - front
	return room > 0.0 and v.speed * v.speed / (2.0 * b) < room


## A go kept through amber / red: true when v will not get its front over the line before red (plus the
## grace an amber runner has). A turning car slows to the turn speed on the way in, so a go taken at speed
## on green can arrive long after the amber is over: it stops instead (hard) while it still can.
func _late(v: RefCounted, cn: LaneGraph.Connector, d: float, sig: CitySignals, st: int) -> bool:
	var v_line := minf(v.speed, cn.vmax)
	var t := maxf(d - v.length * 0.5, 0.0) / maxf((v.speed + v_line) * 0.5, 1.0)
	var left := sig.time_left(cn.junction.node_id, cn.arm_in, cn.move) if st == CitySignals.AMBER else 0.0
	return t > left + 0.3


func _protected(sig: CitySignals, nid: String, cn: LaneGraph.Connector) -> bool:
	var pl: Dictionary = sig.plans.get(nid, {})
	return not pl.is_empty() and (pl["protected"] as Dictionary).has(cn.arm_in)


## Control of the arm at the node; a flashing signal works as a priority node.
func _ctl(cn: LaneGraph.Connector, sig: CitySignals) -> int:
	var nd := cn.junction.node
	if int(nd["kind"]) == CityLayout.Kind.SIGNAL:
		return CityRules.Ctl.FREE if cn.arm_in in CityRules.major_arms(nd) else CityRules.Ctl.YIELD
	return cn.ctl


## A vehicle approaching (or waiting at the line) that will take connector c2 within t seconds.
func _approaching(v: RefCounted, c2: LaneGraph.Connector, t: float) -> bool:
	var l := c2.from_lane
	for w: RefCounted in tm._occ_lane.get(l.id, tm._empty):
		if w == v or w.choice != c2:
			continue
		var dw: float = l.sdist(w.s, c2.at_s)
		if dw < -1.0:
			continue
		if dw < APPROACH_M and (dw < w.speed * t or dw < w.length * 0.5 + 3.0):
			return true
	return false


## Oncoming straight / right traffic that a permissive left turn must let through first.
func _oncoming(v: RefCounted, cn: LaneGraph.Connector, t: float) -> bool:
	for c2: LaneGraph.Connector in cn.conflicts:
		if c2.move == 2 or c2.arm_in == cn.arm_in:
			continue
		if not (tm._occ_conn.get(c2.id, tm._empty) as Array).is_empty():
			return true
		var sig := _signals()
		var nid := cn.junction.node_id
		var signal_on := sig != null and sig.has(nid) and not sig.flashing(nid)
		# Off a signal only the other priority arm counts: a minor-arm car at its give-way line yields to this
		# turn (waiting for it, the two would wait on each other for good).
		if not signal_on and _ctl(c2, sig) != CityRules.Ctl.FREE:
			continue
		if _approaching(v, c2, t):
			# On a signal it only counts while that movement has green too.
			if signal_on and sig.state(nid, c2.arm_in, c2.move) == CitySignals.RED:
				continue
			return true
	return false


## Oncoming straight / right traffic on an amber that still goes: in the box, committed, or too close to stop.
func _oncoming_committed(v: RefCounted, cn: LaneGraph.Connector) -> bool:
	for c2: LaneGraph.Connector in cn.conflicts:
		if c2.move == 2 or c2.arm_in == cn.arm_in:
			continue
		if not (tm._occ_conn.get(c2.id, tm._empty) as Array).is_empty():
			return true
		var l := c2.from_lane
		for w: RefCounted in tm._occ_lane.get(l.id, tm._empty):
			if w == v or w.choice != c2:
				continue
			var dw: float = l.sdist(w.s, c2.at_s)
			if dw < -1.0 or dw > APPROACH_M:
				continue
			if w.go or not _can_stop(w, dw, w.length * 0.5 + 0.8, B_HARD):
				return true
	return false


func _major_approaching(v: RefCounted, cn: LaneGraph.Connector, sig: CitySignals) -> bool:
	for c2: LaneGraph.Connector in cn.conflicts:
		if _ctl(c2, sig) != CityRules.Ctl.FREE:
			continue
		if _approaching(v, c2, APPROACH_T):
			return true
	return false


## All-way stop: someone stopped on a conflicting movement before v.
func _earlier_waiting(v: RefCounted, cn: LaneGraph.Connector) -> bool:
	for c2: LaneGraph.Connector in cn.conflicts:
		for w: RefCounted in tm._occ_lane.get(c2.from_lane.id, tm._empty):
			if w != v and w.choice == c2 and w.wait_t > v.wait_t + 0.2:
				return true
	return false


## Box free of conflicting movements, no conflicting go pending, room on the target lane, no player in the box.
func _clear(v: RefCounted, cn: LaneGraph.Connector, committed: bool) -> bool:
	for c2: LaneGraph.Connector in cn.conflicts:
		var same_merge := c2.to_lane == cn.to_lane
		for w1: RefCounted in tm._occ_conn.get(c2.id, tm._empty):
			if not (same_merge and w1.c > c2.length * 0.6):
				return false
		if committed:
			continue
		for w2: RefCounted in tm._occ_lane.get(c2.from_lane.id, tm._empty):
			if w2 != v and w2.choice == c2 and w2.go:
				return false
	if not _room(v, cn):
		counters["box_waits"] += 1
		return false
	var pc: CarController = Game.player_car
	if pc != null and is_instance_valid(pc):
		var rel := cn.junction.center - pc.global_position
		rel.y = 0.0
		if rel.length() < cn.junction.radius - 1.0 and pc.linear_velocity.length() < 4.0 and _near_path(cn, pc.global_position, 3.5):
			return false
	return true


## p within r metres (flat) of the path of connector cn (a car parked on the corner kerb is not in the way).
func _near_path(cn: LaneGraph.Connector, p: Vector3, r: float) -> bool:
	for i in 9:
		var q := cn.point(cn.length * float(i) / 8.0)
		if Vector2(q.x - p.x, q.z - p.z).length_squared() < r * r:
			return true
	return false


## Room for v on the target lane beyond the node (a queue reaching back to the node keeps it at the line).
func _room(v: RefCounted, cn: LaneGraph.Connector) -> bool:
	var l := cn.to_lane
	var need: float = v.length + BOX_MARGIN + (3.0 if v.mode == 1 else 0.0)   # (physics cars queue with longer gaps)
	for w: RefCounted in tm._occ_lane.get(l.id, tm._empty):
		if w == v:
			continue
		var dw: float = l.sdist(cn.to_s, w.s) - w.length * 0.5
		if dw > -2.0 and dw < need and w.speed < 4.0:
			return false
	# Vehicles already turning into the same lane take their room first.
	for c2: LaneGraph.Connector in cn.to_lane.incoming:
		if c2.junction != cn.junction:   # (its own connector too: whoever is ahead of v on it)
			continue
		for w2: RefCounted in tm._occ_conn.get(c2.id, tm._empty):
			if w2 != v:
				need += w2.length + 2.0
	if need > v.length + BOX_MARGIN + 0.01:
		for w3: RefCounted in tm._occ_lane.get(l.id, tm._empty):
			var dw3: float = l.sdist(cn.to_s, w3.s) - w3.length * 0.5
			if dw3 > -2.0 and dw3 < need and w3.speed < 4.0:
				return false
	return true
