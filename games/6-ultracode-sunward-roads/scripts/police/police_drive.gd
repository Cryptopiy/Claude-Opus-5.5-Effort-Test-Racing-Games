extends RefCounted
## Driver of the police cars: plans a path to the unit's goal (road graph route from afar, straight across open
## ground when that is possible), follows it with pure-pursuit steering and a curvature speed plan, picks a free
## line round traffic and other units, steers away from walls and gets a stuck car moving again.
## It only writes the car's inputs (throttle, brake, steering, handbrake): the car is an ordinary CarController.

const Unit := preload("res://scripts/police/police_unit.gd")
const Path := preload("res://scripts/police/police_path.gd")
const Router := preload("res://scripts/police/police_router.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")

## Lateral acceleration the speed plan allows on dry asphalt (m/s^2, times the car's tyre grip).
const PLAN_GRIP := 7.4
const PLAN_DECEL := 6.0
const LAWFUL_GRIP := 3.2
const LAWFUL_DECEL := 2.8
const PATH_LEN := 460.0
const REPLAN_NEAR := 0.3
const REPLAN_FAR := 0.8
const SCAN_PERIOD := 0.12
const DIRECT_MAX := 260.0
const OFFROAD_V: Array[float] = [20.0, 20.0, 27.0]
const LANE_STEP := 3.3
const EDGE_MARGIN := 1.5
const TURNING_ANGLE := 0.55
## Round a standing car from a standstill: the pace of the move, and how long the unit waits behind it first.
const CREEP_V := 3.5
const BOXED_AFTER := 1.2
## Room to the car ahead that a swing out from a standstill takes.
const SWING_ROOM := 5.5
const SHIFT_RATE := 3.2
const STUCK_TIME := 1.6
const REVERSE_TIME := 2.2
## Seconds of travel the near-field sweep looks ahead along the car's present arc.
const SWEEP_TIME := 0.75
const SWEEP_REACH := 16.0
## Lateral acceleration (m/s^2) a full wall-avoidance push asks of the steering.
const AVOID_ACCEL := 5.0
const WHISKER := 0.38
const RAY_MASK := 1 | 4 | 32
## Speed gain of a patrol that is carried along its lane (m/s2).
const RAIL_ACCEL := 2.0
const RAIL_THINK := 4
## Speed of a turn on the spot (the target is behind the car), m/s on a dry road.
const TURN_V := 7.0
## A turn that goes on is a turn round on the spot. At TURN_V the front tyres slide on full lock and the car runs a
## circle 25 m across: off a two-lane road, and round its own target for ever when that lies inside the circle.
## At walking pace it turns within the road and its verges.
const TURN_TIGHT_V := 3.8
const TURN_TIGHT_AFTER := 1.2
## A unit that has to turn round on the road first lets colleagues pass that arrive within YIELD_SECS at more than
## YIELD_V: across a two-lane road it would stop the whole pack. It waits no longer than YIELD_MAX in a row.
const YIELD_REACH := 250.0
const YIELD_V := 5.0
const YIELD_SECS := 5.0
const YIELD_MAX := 6.0

var net: RoadNetwork
var router: Router
var world: World
var units: Array[Unit] = []
var player: CarController
var _ray := PhysicsRayQueryParameters3D.new()
## Planning + scanning time of the current frame (usec), for the budget report.
var spent_usec: int = 0
## Tests: note what the wall rays find in Unit.wall_what.
var debug: bool = false


func setup(network: RoadNetwork, r: Router, w: World) -> void:
	net = network
	router = r
	world = w


# ------------------------------------------------------------------ planning

## Finds the unit's road position: nearest sample within 30 m and the direction it travels along that road.
func locate(u: Unit) -> void:
	var pos := u.car.global_position
	var res := router.nearest(pos, 30.0)
	if res.is_empty():
		u.on_road = false
		u.road_idx = -1
		return
	var r: RoadNetwork.Road = res["road"]
	u.road_idx = r.idx
	u.road_i = int(res["index"])
	u.on_road = absf(float(res["lateral"])) < r.width * 0.5 + r.shoulder + 2.5
	var t := r.flat_tangent_at(float(res["s"]))
	var v := u.car.linear_velocity
	v.y = 0.0
	var along := v.dot(t) if v.length() > 2.5 else u.forward().dot(t)
	u.road_dir = 1 if along >= 0.0 else -1


func replan(u: Unit) -> void:
	var t0 := Time.get_ticks_usec()
	var car := u.car
	var pos := car.global_position
	var path := u.path
	path.clear()
	u.path_i = 0
	path.tyres = car.data.offroad_tires
	path.wet = _wetness()
	locate(u)
	var goal := u.goal
	var flat_d := Vector2(goal.x - pos.x, goal.z - pos.z).length()
	var off_v := OFFROAD_V[u.kind]
	var gr := router.nearest(goal, 16.0)
	var routed := false
	if u.road_idx >= 0 and (u.on_road or flat_d > 150.0):
		if gr.is_empty() and flat_d > 110.0:
			gr = router.nearest(goal, 400.0, 1.0e6)
		if not gr.is_empty() and not (gr["road"] as RoadNetwork.Road).idx == -1:
			var legs := router.route(u.road_idx, u.road_i, (gr["road"] as RoadNetwork.Road).idx, int(gr["index"]),
				u.road_dir if car.speed_ms > 4.0 else 0, 90.0)
			if not legs.is_empty():
				routed = true
				for leg in legs:
					if not path.add_leg(net, leg, PATH_LEN, u.lawful):
						break
				if path.complete and not u.lawful:
					path.trim_past(goal)
					var last := path.pts[path.size() - 1]
					if Vector2(goal.x - last.x, goal.z - last.z).length() > 2.5:
						# The goal itself: on the road it is as fast as the road, off it as fast as open ground.
						path.add_point(goal, 200.0 if float(gr["distance"]) < 12.0 else off_v)
	if not routed:
		if not u.on_road and flat_d > 150.0 and u.road_idx < 0:
			# Lost in the open far from the goal: head for the nearest road first.
			var back := router.nearest(pos, 600.0, 1.0e6)
			if not back.is_empty():
				path.add_point(pos, off_v)
				path.add_point(back["position"], off_v)
		if path.size() == 0 and flat_d <= DIRECT_MAX and passable(pos, goal):
			path.add_point(pos, off_v)
			path.add_point(goal, off_v)
	if path.size() >= 2:
		var grip := car.data.tire_grip
		var end_v := 0.0 if u.stop_at_goal else -1.0
		if u.lawful:
			path.finish(LAWFUL_GRIP, LAWFUL_DECEL, minf(u.speed_cap, 60.0), end_v, true)
		else:
			path.finish(PLAN_GRIP * grip * u.plan_scale, PLAN_DECEL * minf(grip, 1.05), minf(u.speed_cap, car.data.top_speed_kmh / 3.6), end_v)
		u.path_i = maxi(path.nearest_index(pos, 0, 8), 0)
	spent_usec += Time.get_ticks_usec() - t0


func _wetness() -> float:
	var env: Node = Game.env
	if env != null and env.has_method("get_wetness"):
		return clampf(float(env.call("get_wetness")), 0.0, 1.0)
	return 0.0


## Open ground between a and b a car can cross: no water, no cliff (sampled on the terrain).
func passable(a: Vector3, b: Vector3) -> bool:
	if world == null:
		return true
	var d := Vector2(b.x - a.x, b.z - a.z).length()
	var steps := clampi(int(d / 10.0), 1, 26)
	var prev_h := world.height_at(a.x, a.z)
	for k in range(1, steps + 1):
		var p := a.lerp(b, float(k) / float(steps))
		var h := world.height_at(p.x, p.z)
		if world.water_level_at(p.x, p.z) > h + 0.25:
			return false
		if absf(h - prev_h) > (d / float(steps)) * 0.55:
			return false
		prev_h = h
	return true


# ------------------------------------------------------------------ scanning (obstacles, walls)

## Chooses the line round traffic and other units on the path ahead and the speed that line allows; looks for
## walls with three short rays. Runs a few times a second per unit.
func scan(u: Unit, space: PhysicsDirectSpaceState3D) -> void:
	var t0 := Time.get_ticks_usec()
	var car := u.car
	var pos := car.global_position
	var v := car.speed_ms
	var path := u.path
	u.obstacle_v = INF
	if path.size() >= 2:
		_choose_line(u, pos, v)
	_walls(u, space, pos, v)
	spent_usec += Time.get_ticks_usec() - t0


func _choose_line(u: Unit, pos: Vector3, v: float) -> void:
	var path := u.path
	var i := u.path_i
	var reach := clampf(18.0 + v * 4.0, 30.0, 220.0)
	# Oncoming traffic closes fast: it is looked for further out.
	var reach_far := clampf(40.0 + v * 7.5, 90.0, 420.0)
	var me := path.project(pos, i, 12.0)
	var half_w := u.car.data.body_size.x * 0.5
	var half_l := u.car.data.body_size.z * 0.5
	var tan := Vector3(path.right[i].z, 0.0, -path.right[i].x)
	# Obstacles in path coordinates: x = along from the car, y = lateral from the centre line, z = speed along
	# the path, w = half width (+ margin).
	var obs: Array[Vector4] = []
	var half_lens := PackedFloat32Array()
	# Room behind the car in its own track (for a step back).
	var rear := INF
	var t: Node = Game.traffic
	if t != null and t.has_method("obstacles_near"):
		for o: Dictionary in t.call("obstacles_near", pos, reach_far):
			var pr := path.project(o["position"], i, reach_far)
			var along := pr.x - me.x
			var ov := float(o["speed"]) * (o["heading"] as Vector3).dot(tan)
			if along < -3.0 or along > (reach_far if ov < -1.0 else reach):
				if along < 0.0 and along > -16.0 and absf(pr.y - me.y) < float(o["width"]) * 0.5 + half_w + 0.3:
					rear = minf(rear, -along - float(o["length"]) * 0.5 - half_l)
				continue
			obs.append(Vector4(along, pr.y, ov, float(o["width"]) * 0.5))
			half_lens.append(float(o["length"]) * 0.5)
	for w in units:
		if w == u or not w.valid():
			continue
		var wp := w.car.global_position
		if wp.distance_squared_to(pos) > reach * reach:
			continue
		var pr2 := path.project(wp, i, reach)
		var along2 := pr2.x - me.x
		if along2 < 1.0 or along2 > reach:
			continue
		obs.append(Vector4(along2, pr2.y, w.car.linear_velocity.dot(tan), w.car.data.body_size.x * 0.5))
		half_lens.append(w.car.data.body_size.z * 0.5)
	if obs.is_empty():
		u.shift_want = 0.0
		u.boxed_t = maxf(u.boxed_t - SCAN_PERIOD * 2.0, 0.0)
		return
	var lane := path.lane[i]
	var lo := path.lat_min[i]
	var hi := path.lat_max[i]
	# The edges of the road are for walking pace: at speed a line keeps off them (a car runs a metre or two wide
	# in a fast bend, more so in the wet, and past the shoulder stand the sign posts).
	var edge := clampf((v - 25.0) * 0.05, 0.0, EDGE_MARGIN)
	var c_lo := minf(lo + edge, lane)
	var c_hi := maxf(hi - edge, lane)
	var cands: Array[float] = [lane]
	if not u.lawful:
		for c: float in [lane - LANE_STEP, lane + LANE_STEP * 0.8, lane - LANE_STEP * 2.0, c_lo, c_hi]:
			var cc := clampf(c, c_lo, c_hi)
			var dup := false
			for e in cands:
				dup = dup or absf(e - cc) < 0.9
			if not dup:
				cands.append(cc)
	var best_c := lane
	var best_v := -1.0
	var best_score := -INF
	var cur := clampf(lane + u.shift_want, lo, hi)
	var oncoming_side := (path.flags[i] & Path.F_ONCOMING) != 0
	# Standing behind cars that stand (a queue, drivers who pulled up for the light bars): waiting scores best on
	# every count, so after a moment any line that moves at all is worth more the longer the wait.
	var boxed_bonus := clampf((u.boxed_t - BOXED_AFTER) * 4.0, 0.0, 14.0)
	var lane_v := 200.0
	# Room to the nearest car that stands on the unit's own line.
	var lane_stand := INF
	# The standing car that keeps the unit from swinging out to a line that is free otherwise: room to it.
	var tight_gap := INF
	for c in cands:
		var allowed := 200.0
		var tight := INF
		for k in obs.size():
			var o := obs[k]
			var gap := o.x - half_lens[k] - half_l
			if absf(o.y - c) > o.w + half_w + 0.45:
				# Not on this line, but in the way of the move over to it when it is close.
				var between := o.y > minf(me.y, c) - o.w - half_w and o.y < maxf(me.y, c) + o.w + half_w
				if not between or absf(c - me.y) < 1.2 or gap > 4.0 + maxf(v - o.z, 0.0) * 1.1 or gap < -2.0 * half_l:
					continue
				if v < 5.0 and absf(o.z) < 1.0:
					# Round a car that stands right ahead, from a standstill: at walking pace, and not up to its
					# bumper while the unit is not clear of it sideways.
					if absf(o.y - me.y) > o.w + half_w + 0.15:
						allowed = minf(allowed, CREEP_V)
					elif gap > 1.0:
						allowed = minf(allowed, minf(CREEP_V, sqrt(4.0 * (gap - 0.6))))
					else:
						tight = minf(tight, gap)
					continue
			if o.z < -1.0:
				# Oncoming: free only when it will not be met for a few seconds.
				var meet := gap / maxf(v - o.z, 1.0)
				if meet < 6.5:
					allowed = minf(allowed, RoadFollower.follow_speed(gap * 0.5, 0.0, v, 0.5))
			else:
				allowed = minf(allowed, RoadFollower.follow_speed(gap, maxf(o.z, 0.0), v, 0.35 if not u.lawful else 1.5))
				if c == lane and absf(o.z) < 1.0:
					lane_stand = minf(lane_stand, gap)
		if tight < INF:
			if allowed > 2.0:
				tight_gap = minf(tight_gap, tight)
			allowed = 0.0
		# Prefer speed, then the default lane, then staying on the line already taken.
		# (the faster the car, the more its own lane is worth: nobody stays on the shoulder at 190 km/h because
		# of a car passed long ago)
		# Speed counts up to what the unit would drive on an empty road. Not up to the speed it holds now: behind
		# a slow car that is the slow car's speed, and no other line would ever be worth the move.
		var score := minf(allowed, u.free_v + 6.0) - absf(c - lane) * (0.35 + v * 0.012) - (0.0 if absf(c - cur) < 0.5 else 2.5)
		# The oncoming half is the last resort, the more so the faster the car goes.
		if oncoming_side and c < -0.5:
			score -= 5.0 + v * 0.25
		if c == lane:
			lane_v = allowed
		elif allowed > maxf(lane_v + 1.0, 1.0):
			score += boxed_bonus
		if score > best_score:
			best_score = score
			best_c = c
			best_v = allowed
	# (not at the goal itself: units that stand round a stopped car are where they want to be)
	if (lane_v < 1.0 or lane_stand < 14.0) and v < 5.0 and not u.lawful and pos.distance_squared_to(u.goal) > 900.0:
		u.boxed_t += SCAN_PERIOD
	else:
		u.boxed_t = maxf(u.boxed_t - SCAN_PERIOD * 2.0, 0.0)
	if tight_gap < INF and best_v < 0.5 and v < 0.5 and u.boxed_t > BOXED_AFTER + 0.8 and u.reverse_t <= 0.0:
		# Too close to swing out: a step back first, as far as there is room behind, the wheels turned the other
		# way to bring the nose round.
		var back := minf(SWING_ROOM - tight_gap, rear - 0.8)
		if back > 0.5:
			u.reverse_t = 0.25 + sqrt(back * 0.55)
			u.reverse_steer = -signf(u.car.in_steer) if absf(u.car.in_steer) > 0.15 else 0.0
	u.shift_want = best_c - lane
	u.obstacle_v = best_v if best_v < 199.0 else INF


func _walls(u: Unit, space: PhysicsDirectSpaceState3D, pos: Vector3, v: float) -> void:
	u.wall_v = INF
	u.avoid_steer = 0.0
	if debug:
		u.wall_what = ""
	if space == null or v < 1.0:
		return
	var car := u.car
	var path := u.path
	var fwd := -car.global_transform.basis.z
	var from := pos + Vector3.UP * 0.75 + fwd * (car.data.body_size.z * 0.5 - 0.2)
	var reach := clampf(v * 1.3 + 4.0, 7.0, 55.0)
	var dir := car.linear_velocity
	dir = dir.normalized() if dir.length() > 3.0 else fwd
	# On a road the path is trusted: one ray along the chord to the point the car steers for finds what stands
	# on the road itself (a barrier, a parked car, a building corner). On open ground three whiskers along the
	# velocity find trees, walls and rocks.
	var open := not u.on_road or path.size() < 2 or (path.flags[u.path_i] & Path.F_FREE) != 0
	if not open:
		var target := path.target(u.path_i, clampf(5.0 + v * 0.42, 6.0, 42.0), u.shift) + Vector3.UP * 0.75
		var chord := target - from
		if chord.length() < 2.0:
			_sweep(u, space, v)
			return
		reach = minf(reach, chord.length())
		dir = chord.normalized()
	var free := PackedFloat32Array([reach, reach, reach])
	_ray.collision_mask = RAY_MASK
	_ray.exclude = [car.get_rid()]
	for k: int in [1, 0, 2]:
		if not open and k != 1 and free[1] >= reach:
			continue   # side rays on a road only when the middle one found something
		var d := dir.rotated(Vector3.UP, (float(k) - 1.0) * -WHISKER)
		_ray.from = from
		_ray.to = from + d * reach
		var hit := space.intersect_ray(_ray)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		if n.y > 0.55:
			continue   # rising ground, a kerb, a ramp
		var col: Object = hit["collider"]
		if col is CarController or col is AnimatableBody3D:
			continue   # moving cars are handled as obstacles on the path
		free[k] = (hit["position"] as Vector3).distance_to(from)
		if debug and k == 1:
			u.wall_what = "%s %.0fm" % [(col as Node).name, free[k]]
	# k = 0 looks left (+ angle), 2 right.
	if free[1] < reach:
		u.wall_v = sqrt(2.0 * 6.0 * maxf(free[1] - 3.0, 0.0))
	if free[0] < reach or free[1] < reach or free[2] < reach:
		# Positive = steer right (the left whisker is shorter).
		var side := clampf((free[2] - free[0]) / reach, -1.0, 1.0)
		if absf(side) < 0.05 and free[1] < reach:
			side = 0.4 if u.uid % 2 == 0 else -0.4
		u.avoid_steer = side * clampf(1.2 - minf(free[1], minf(free[0], free[2])) / reach, 0.0, 1.0)
	_sweep(u, space, v)

## Near field: where the two front corners of the car will be within the next moments on its present arc. Finds
## what the chord ray cannot: a parked car or a wall beside the path when the car has run wide of it.
func _sweep(u: Unit, space: PhysicsDirectSpaceState3D, v: float) -> void:
	var car := u.car
	var vel := car.linear_velocity
	vel.y = 0.0
	if v < 3.0 or vel.length() < 3.0:
		return
	var dir := vel.normalized()
	var side := Vector3(-dir.z, 0.0, dir.x)
	var half_w := car.data.body_size.x * 0.5 + 0.1
	var nose := car.global_position + Vector3.UP * 0.7 + dir * (car.data.body_size.z * 0.5 - 0.4)
	var turn := clampf(car.angular_velocity.y * SWEEP_TIME, -0.6, 0.6)
	# At speed only the next metres: further out the road itself (rails in a bend) would be found.
	var step := minf(v * SWEEP_TIME, SWEEP_REACH) * 0.5
	var free := PackedFloat32Array([INF, INF])
	_ray.collision_mask = RAY_MASK
	_ray.exclude = [car.get_rid()]
	for k in 2:
		var from := nose + side * half_w * (-1.0 if k == 0 else 1.0)
		for s in 2:
			var d := dir.rotated(Vector3.UP, turn * (0.25 + 0.5 * float(s)))
			_ray.from = from
			_ray.to = from + d * step
			var hit := space.intersect_ray(_ray)
			if hit.is_empty():
				from = _ray.to
				continue
			var col: Object = hit["collider"]
			if (hit["normal"] as Vector3).y <= 0.55 and not (col is CarController or col is AnimatableBody3D):
				free[k] = float(s) * step + (hit["position"] as Vector3).distance_to(from)
			break
	var near := minf(free[0], free[1])
	if near == INF:
		return
	u.wall_v = minf(u.wall_v, sqrt(2.0 * 7.0 * maxf(near - 2.5, 0.0)))
	if debug:
		u.wall_what = "sweep %.1fm" % near
	# Away from the corner that is about to touch (both: the pure pursuit decides, the brake does the rest).
	if absf(free[0] - free[1]) > 0.5:
		var push := clampf(1.3 - near / (step * 2.0), 0.35, 1.0)
		u.avoid_steer = clampf(u.avoid_steer + (push if free[0] < free[1] else -push), -1.0, 1.0)


# ------------------------------------------------------------------ control (every physics tick)

func drive(u: Unit, dt: float) -> void:
	var car := u.car
	var pos := car.global_position
	var v := car.linear_velocity.length()
	if u.hold or u.disabled:
		_stand(car)
		u.want_v = 0.0
		u.why = 9
		return
	if u.reverse_t > 0.0:
		u.reverse_t -= dt
		if u.reverse_t <= 0.0:
			u.replan_t = 0.0
		u.why = 8
		car.in_throttle = 0.0
		car.in_brake = 1.0 if car.forward_speed > -4.0 else 0.0
		car.in_handbrake = 0.0
		car.in_steer = u.reverse_steer
		return
	var path := u.path
	if path.size() < 2:
		_stand(car)
		u.want_v = 0.0
		u.why = 9
		return
	u.path_i = path.nearest_index(pos, u.path_i)
	var i := u.path_i
	var look := clampf(5.0 + v * 0.42, 6.0, 42.0)
	# (at walking pace the line moves over at once: a swing out from behind a standing car has no metres to spare)
	u.shift = move_toward(u.shift, u.shift_want, dt * (SHIFT_RATE if v > 5.0 else SHIFT_RATE * 3.0))
	var remaining := path.length() - path.cum[i]
	var target := path.target(i, look, u.shift)
	var live := path.complete and not u.stop_at_goal and remaining < look + 3.0 and not u.lawful
	if live:
		target = u.goal
	var fwd := u.forward()
	var to := target - pos
	to.y = 0.0
	var dist := to.length()
	var ang := 0.0
	if dist > 0.3:
		ang = fwd.signed_angle_to(to / dist, Vector3.UP)
	# Geometric pure pursuit: wheel angle for the arc through the target, as a share of the lock the controller
	# gives at this speed (see RoadFollower.drive).
	var sa := sin(ang) if absf(ang) < PI * 0.5 else signf(ang)
	var wheel := atan(2.0 * car.data.wheelbase * sa / maxf(dist, 2.0))
	var tt := clampf((absf(car.forward_speed) - 4.0) / 50.0, 0.0, 1.0)
	var range_deg := lerpf(car.data.max_steer_deg, car.data.high_speed_steer_deg * 1.6, pow(tt, 0.9))
	var steer := clampf(-wheel / deg_to_rad(range_deg), -1.0, 1.0)
	if u.avoid_steer != 0.0:
		# Away from a wall: a share of AVOID_ACCEL sideways, whatever the speed (a fixed wheel angle would spin the
		# car at motorway pace).
		var push := atan(absf(u.avoid_steer) * AVOID_ACCEL * car.data.wheelbase / maxf(v * v, 9.0))
		steer = clampf(steer + signf(u.avoid_steer) * push / deg_to_rad(range_deg), -1.0, 1.0)
	if car.forward_speed < -1.5:
		# Rolling backwards after a spin. In reverse gear the pedals swap, and a brake held near a standstill
		# selects it: the throttle stops the roll in either gear; the wheels swing the tail round meanwhile.
		u.why = 7
		u.want_v = 0.0
		car.in_throttle = 1.0
		car.in_brake = 0.0
		car.in_handbrake = 0.0
		car.in_steer = signf(ang) if absf(ang) > 0.3 else 0.0
		return
	# Speed: the plan, the job's cap, the line's obstacles, walls, and keeping station behind a chased car.
	var want := path.plan_speed(i, 3.0 + v * 0.4)
	u.why = 0
	var lims: Array[float] = [u.speed_cap, u.obstacle_v, u.wall_v, INF, INF, INF]
	if u.lawful:
		lims[3] = _signal_limit(u, i, v)
	if u.stop_at_goal:
		lims[4] = sqrt(2.0 * 4.5 * maxf(remaining - 1.5, 0.0))
	elif u.station and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH):
		lims[5] = _station_speed(u, pos, fwd, v)
	var free := want
	for k in lims.size():
		if lims[k] < want:
			want = lims[k]
			u.why = k + 1
		if k != 1:
			free = minf(free, lims[k])
	u.free_v = free
	# Pointing the wrong way: turn round slowly (handbrake turn when there is speed to scrub).
	var handbrake := 0.0
	var tight := u.turn_t > TURN_TIGHT_AFTER
	var yields := absf(ang) > 1.0 and u.job == Unit.Job.PURSUE and u.turn_t < 0.3 and u.yield_t < YIELD_MAX and _pack_coming(u, pos)
	if yields:
		u.yield_t += dt
		want = 0.0
		# Straight on along the road it came on, in its own lane, down to a stop.
		var back := fwd.signed_angle_to(-Vector3.UP.cross(path.right[i]), Vector3.UP)
		steer = clampf(-back * 1.5, -1.0, 1.0) if absf(back) < 0.8 else 0.0
		u.why = 11
	elif absf(ang) > 1.0:
		u.turn_t += dt
		# On a wet road the same lock takes a wider arc: slower, or the turn ends in the verge.
		var turn_v := TURN_TIGHT_V if tight else lerpf(TURN_V, TURN_V * 0.66, path.wet)
		if want > turn_v:
			u.why = 7
		want = minf(want, turn_v)
		# Full lock: the pure-pursuit arc to a point behind the car is far too wide.
		steer = -signf(ang)
		if absf(ang) > 1.75 and v > 9.0:
			handbrake = 1.0
	elif absf(ang) > 0.45 or (not live and absf(fwd.signed_angle_to(Vector3.UP.cross(path.right[i]), Vector3.UP)) > TURNING_ANGLE):
		# Still turning towards the path, or onto the road it has just turned into (the pursuit point is nearly
		# straight ahead while the car still crosses the new lane at an angle): hold the speed, do not power out wide.
		var hold := maxf(v, TURN_TIGHT_V if tight else 7.0)
		if want > hold:
			u.why = 10
		want = minf(want, hold)
		u.turn_t = maxf(u.turn_t - dt * 0.5, 0.0)
	else:
		u.turn_t = maxf(u.turn_t - dt * 2.0, 0.0)
	if not yields:
		u.yield_t = maxf(u.yield_t - dt * 0.25, 0.0)
	u.want_v = want
	car.in_steer = steer
	car.in_handbrake = handbrake
	if want < 0.3 and v < 1.2:
		car.in_throttle = 0.0
		car.in_brake = 0.25
		car.in_handbrake = 1.0
	else:
		var err := want - v
		if err > 0.0:
			car.in_throttle = clampf(err * 0.5, 0.0, 1.0)
			# Full power on full lock pushes the nose wide: ease the throttle with the steering angle.
			car.in_throttle *= lerpf(1.0, 0.4, clampf((absf(steer) - 0.45) / 0.45, 0.0, 1.0))
			car.in_brake = 0.0
		else:
			car.in_throttle = 0.0
			car.in_brake = clampf(-err * 0.45, 0.0, 1.0)
			if car.forward_speed < 1.5:
				car.in_brake = minf(car.in_brake, 0.25)
	_watch_stuck(u, dt, v, want, steer)


## True while another unit comes at this one at speed and is at most YIELD_SECS away.
func _pack_coming(u: Unit, pos: Vector3) -> bool:
	for w in units:
		if w == u or not w.valid() or w.disabled or w.job != Unit.Job.PURSUE:
			continue
		var rel := pos - w.car.global_position
		rel.y = 0.0
		var d := rel.length()
		if d > YIELD_REACH or d < 3.0:
			continue
		var closing := w.car.linear_velocity.dot(rel / d)
		if closing > YIELD_V and d < closing * YIELD_SECS:
			return true
	return false

## A lawful patrol far beyond the view distance is not simulated as a rigid body: the frozen car is carried along
## its lane line at the speed its driver would hold (speed plan, job cap, traffic ahead, signals). The manager
## puts it back on its wheels before it comes near (police_manager.gd: RAILS_ON / RAILS_OFF).
func rails(u: Unit, dt: float) -> void:
	var path := u.path
	var car := u.car
	if u.hold or path.size() < 2:
		u.rail_v = 0.0
		u.want_v = 0.0
		car.speed_ms = 0.0
		car.forward_speed = 0.0
		car.linear_velocity = Vector3.ZERO
		return
	var ground := car.global_position - Vector3.UP * u.rail_h
	if u.rail_new:
		u.rail_new = false
		u.rail_think = 0
		u.rail_s = path.along(ground, 14.0)
	u.path_i = path.index_at(maxf(u.rail_s, 0.0))
	var i := u.path_i
	u.shift = move_toward(u.shift, u.shift_want, dt * SHIFT_RATE)
	u.rail_think -= 1
	if u.rail_think <= 0 or dt > 0.02:
		# The speed to hold changes slowly: thought over every fourth tick, the move itself is made at every tick.
		u.rail_think = RAIL_THINK
		var plan := minf(path.plan_speed(i, 3.0 + u.rail_v * 0.4), u.speed_cap)
		if u.lawful:
			plan = minf(plan, _signal_limit(u, i, u.rail_v))
		u.want_v = plan
		u.free_v = plan
	var want := minf(u.want_v, u.obstacle_v)
	u.why = 0
	u.rail_v = move_toward(u.rail_v, want, dt * (LAWFUL_DECEL * 1.5 if want < u.rail_v else RAIL_ACCEL))
	# The place along the path is counted, not measured: a fix on the path at every step creeps at sharp corners.
	u.rail_s += u.rail_v * dt
	var at := path.target(0, maxf(u.rail_s, 0.0), u.shift)
	if u.rail_s < 0.0:
		# Still short of the first point of a fresh path: straight towards it.
		at = ground.move_toward(at, u.rail_v * dt)
	var dir := path.target(0, maxf(u.rail_s, 0.0) + 5.0, u.shift) - at
	if dir.length() < 0.5:
		# The end of the path: it stands until the next plan.
		u.rail_v = 0.0
		dir = -car.global_transform.basis.z
	else:
		dir = dir.normalized()
		car.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), at + Vector3.UP * u.rail_h)
	car.speed_ms = u.rail_v
	car.forward_speed = u.rail_v
	car.linear_velocity = dir * u.rail_v
	# The wheels turn (CarController._process reads omega).
	for w in car.wheels:
		w.omega = u.rail_v / maxf(w.radius, 0.1)


func _stand(car: CarController) -> void:
	car.in_throttle = 0.0
	car.in_steer = 0.0
	if car.linear_velocity.length() > 1.5:
		car.in_brake = 0.8 if car.forward_speed > 0.0 else 0.0
		car.in_handbrake = 1.0
	else:
		car.in_brake = 0.25
		car.in_handbrake = 1.0


## Speed that brings the unit to its place behind (or beside) the car it chases and keeps it there.
func _station_speed(u: Unit, pos: Vector3, fwd: Vector3, v: float) -> float:
	var rel := u.goal - pos
	rel.y = 0.0
	var d := rel.length()
	if d > 90.0 or u.goal_vel == Vector3.ZERO and u.job == Unit.Job.SEARCH:
		return INF
	var gv := u.goal_vel
	gv.y = 0.0
	var ahead := rel.dot(fwd)
	if ahead < -2.0:
		return INF   # the goal is behind: the path turns the car round
	var lead_v := maxf(gv.dot(fwd), 0.0)
	var room := ahead - u.keep_gap
	if u.contact_ok:
		# Attack: close in, but not at a ramming speed.
		return lead_v + clampf(room * 1.2 + 4.0, 2.0, 22.0)
	var catch_up := lead_v + clampf(room * 0.8, -9.0, 28.0)
	# Never faster than can still be braked off behind the goal.
	var safe := sqrt(lead_v * lead_v + 2.0 * 6.5 * maxf(room, 0.0))
	return maxf(minf(catch_up, safe), 0.0)


## Lawful driving: stop line of a red or amber signal ahead on the path.
func _signal_limit(u: Unit, i: int, v: float) -> float:
	var path := u.path
	var city: Node = Game.city
	if city == null or path.stops_i.is_empty():
		return INF
	var sig: CitySignals = city.get("signals")
	if sig == null:
		return INF
	for k in path.stops_i.size():
		var si := path.stops_i[k]
		if si < i:
			continue
		var d := path.cum[si] - path.cum[i]
		if d > 20.0 + v * v / (2.0 * LAWFUL_DECEL):
			break
		var node_id := path.stops_node[k]
		if not sig.has(node_id) or sig.flashing(node_id):
			# Unsignalled node: cross it slowly.
			return maxf(sqrt(2.0 * LAWFUL_DECEL * maxf(d - 2.0, 0.0)), 5.0)
		if path.stops_arm[k] < 0:
			var nd: Dictionary = city.call("node", node_id)
			var end := -1 - path.stops_arm[k]
			path.stops_arm[k] = maxi(CityRules.arm_index(nd, net.roads[path.road[si]].id, end), 0)
		var st := sig.head_state(node_id, path.stops_arm[k])
		if st == CitySignals.RED or (st == CitySignals.AMBER and d > v * v / (2.0 * 4.0)):
			return sqrt(2.0 * LAWFUL_DECEL * maxf(d - 3.0, 0.0))
		return INF
	return INF


func _watch_stuck(u: Unit, dt: float, v: float, want: float, steer: float) -> void:
	var car := u.car
	if want > 2.0 and v < 0.8 and not car.freeze:
		u.stuck_t += dt
		if u.stuck_t > STUCK_TIME:
			u.stuck_t = 0.0
			u.stuck_count += 1
			u.reverse_t = REVERSE_TIME
			u.reverse_steer = -signf(steer) if absf(steer) > 0.15 else (0.6 if u.stuck_count % 2 == 0 else -0.6)
			u.replan_t = 0.0
	else:
		u.stuck_t = maxf(u.stuck_t - dt * 2.0, 0.0)
		if v > 6.0:
			u.stuck_count = 0
	# Upside down or on its side.
	if car.global_transform.basis.y.y < 0.3:
		u.flip_t += dt
	else:
		u.flip_t = 0.0
