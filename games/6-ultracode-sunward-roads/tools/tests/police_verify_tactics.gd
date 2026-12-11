extends RefCounted
## Police checks of the heavier tactics, run by tools/tests/police_verify.gd:
##   roadblock  where a block is put (distance, out of view, not on a bridge / in a tunnel / at a junction),
##              the open gap, the player gets through, the cars join the chase, the props go away out of view
##   spikes     a strip punctures the wheels that cross it, the effect ends by itself and leaves the car exactly
##              as it was; a strip that was pulled in does nothing
##   heli       the helicopter comes at level 5 from out of view, keeps the player in sight in the open, loses
##              them in a tunnel, keeps clear of the ground and leaves after the chase

const Unit := preload("res://scripts/police/police_unit.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")
const State := Ctx.State

var h: Node
var police: Node
var ctx: Ctx
var net: RoadNetwork
var parts: Dictionary
var hits: Array[float] = []
var stuck_shots: int = 0
var crashed: bool = false


func run(harness: Node, part: String) -> void:
	h = harness
	police = h.police
	ctx = h.ctx
	net = h.net
	parts = police.get("parts")
	match part:
		"roadblock":
			await _roadblock()
		"spikes":
			await _spikes()
		"heli":
			await _heli()


func _reset() -> void:
	h.fug.stop()
	police.call("clear", true)
	police.set("grace_t", 0.0)
	police.set("heat", 0.0)
	hits.clear()


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if bool(cond.call()):
			return true
		await h._wait(0.1)
		t += 0.1
	return bool(cond.call())


func _on_impact(strength: float, _at: Vector3) -> void:
	hits.append(strength)


# ------------------------------------------------------------------ roadblock

const BLOCK_RUNS: Array[Dictionary] = [
	{"key": "highway", "road": "expressway", "s": 150.0, "dir": 1, "speed": 120.0, "level": 3},
	{"key": "ring", "road": "ring", "s": 400.0, "dir": 1, "speed": 100.0, "level": 4},
	{"key": "mountain", "road": "canyon_link", "s": 60.0, "dir": 1, "speed": 90.0, "level": 4},
	# In town the block stands on the straightest way on, which is not where the race route turns: the car heads for it.
	{"key": "city", "road": "rt_night_run", "s": 30.0, "dir": 1, "speed": 70.0, "level": 3, "seek": true},
]


func _roadblock() -> void:
	if not parts.has("roadblocks"):
		h.check(false, "roadblock: the roadblock part exists")
		return
	var rb: Node = parts["roadblocks"]
	var where: String = h._arg("where", "all")
	var placed := 0
	var runs := 0
	for run: Dictionary in BLOCK_RUNS:
		if where != "all" and not where.split(",").has(String(run["key"])):
			continue
		runs += 1
		# A fugitive that crashes in traffic and is arrested on the way never sees the block: that drive is run again.
		for attempt in 3:
			crashed = false
			var ok: bool = await _block_run(rb, run, attempt == 2)
			if crashed and attempt < 2:
				h.log_line("roadblock %s: the fugitive was caught on the way to the block, again" % String(run["key"]))
				continue
			if ok:
				placed += 1
			break
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))
	h.check(placed >= mini(runs, 3), "roadblock: a block was put up in %d of %d places" % [placed, runs])
	h.check(int(rb.get("stats")["in_view"]) == 0, "roadblock: no block appeared in view")
	h.check(int(police.get("spawner").stats["spawn_in_view"]) == 0, "roadblock: no roadblock car appeared in view")


## --trace=1: what the test driver does on its way, twice a second (runs beside the scenario).
func _fug_log(key: String, secs: float) -> void:
	var u: Unit = h.fug.u
	for k in int(secs * 2.0):
		await h._wait(0.5)
		if not is_instance_valid(u.car):
			return
		var lat := 0.0
		var lane := 0.0
		if u.path != null and u.path.size() > 1:
			var pi := clampi(u.path_i, 0, u.path.size() - 1)
			lat = u.path.project(u.car.global_position, pi, 12.0).y
			lane = u.path.lane[pi]
		h.log_line("roadblock %s: driver %.1f s: at %s, %.0f km/h, state %d, wants %.0f km/h, lat %.1f, lane %.1f, shift %.1f (%.1f), steer %.2f, stuck %.1f, wall %s, level %d" % [key,
			0.5 * float(k + 1), str(u.car.global_position.snappedf(0.1)), u.car.speed_ms * 3.6, u.why, u.want_v * 3.6, lat, lane, u.shift,
			u.shift_want, u.car.in_steer, u.stuck_t, u.wall_what, int(police.call("get_level"))])


func _block_run(rb: Node, run: Dictionary, last_try: bool) -> bool:
	var key := String(run["key"])
	_reset()
	# In the city the block itself is the subject: the queues at the lights would hold the test driver up until
	# the police have it (what traffic does at a block is checked by --part=traffic).
	Game.set_traffic_density(0.0 if bool(run.get("seek", false)) else float(h._arg("traffic", "0.6")))
	var road_id := String(run["road"])
	var r: RoadNetwork.Road = net.routes.get(road_id) if net.routes.has(road_id) else net.get_road(road_id)
	if r == null:
		h.check(false, "roadblock %s: road %s exists" % [key, road_id])
		return false
	var car: CarController
	if net.routes.has(road_id):
		var pos := r.surface_point(float(run["s"]), 0.0)
		(Game.main as Node).call("teleport_to", {"position": pos, "forward": r.flat_tangent_at(float(run["s"]))})
		h.car = Game.player_car
		h.fug.u.car = h.car
		await h._wait(3.0)
	else:
		await h._place(road_id, float(run["s"]), int(run["dir"]))
	car = h.car
	if not car.impact.is_connected(_on_impact):
		car.impact.connect(_on_impact)
	h.fug.speed = float(run["speed"]) / 3.6
	h.fug.follow(r, int(run["dir"]))
	if h._arg("trace", "0") == "1":
		_fug_log(key, 24.0)
	await h._wait(4.0)
	police.call("force_level", int(run["level"]))
	var cfg: Resource = ctx.cfg
	var want_spikes := bool(cfg.get("spikes"))
	# The part places blocks by itself; the test asks for one right away and keeps asking for a while.
	var ok := false
	var t := 0.0
	while t < 25.0 and not ok:
		if int(rb.call("standing")) > 0:
			ok = true
			break
		ok = bool(rb.call("place", want_spikes))
		if not ok:
			await h._wait(1.0)
			t += 1.0
	if not ok:
		h.log_line("roadblock %s: no fair place found in 25 s (stats %s, turned down %s)" % [key, rb.get("stats"), rb.get("rejects")])
		return false
	var lead := _way_ahead(430.0)
	var last: Dictionary = rb.get("last")
	var centre: Vector3 = last["centre"]
	var fwd: Vector3 = last["forward"]
	var right: Vector3 = last["right"]
	var br: RoadNetwork.Road = net.roads[int(last["road"])]
	var gc: Vector3 = last["gap_centre"]
	var seek := bool(run.get("seek", false)) or br.idx != r.idx
	if seek:
		# The fugitive's own way turns off before the block: from now on it drives straight on at every junction,
		# which is the way the block was put on.
		var to_block: Array[Vector3] = []
		var first := 0
		for k in lead.size():
			if lead[k].distance_to(car.global_position) < lead[first].distance_to(car.global_position):
				first = k
		for k in range(first + 1, lead.size()):
			if lead[k].distance_to(centre) < 60.0:
				break
			to_block.append(lead[k])
		to_block.append(gc - fwd * 42.0)
		to_block.append(gc + fwd * 60.0)
		h.fug.go(to_block)
	var bi := int(last["index"])
	h.log_line("roadblock %s: %d cars, %d barriers, %d cones, spikes %s, %.0f m ahead on %s, hidden %s, gap %.1f m" % [key,
		int(last["cars"]), int(last["barriers"]), int(last["cones"]), str(last["spikes"]), float(last["distance"]), br.id,
		str(last["hidden"]), float(last["gap_width"])])
	var d := float(last["distance"])
	h.check(d >= 250.0 and d <= 405.0, "roadblock %s: 250-400 m ahead along the road (%.0f m)" % [key, d])
	h.check((br.flags[bi] & 3) == 0, "roadblock %s: not on a bridge or in a tunnel" % key)
	var gap_node := float(ctx.router.call("node_gap", br.idx, bi))
	h.check(gap_node >= (22.0 if br.city else 40.0), "roadblock %s: not at a junction (%.0f m to the nearest)" % [key, gap_node])
	h.check(int(last["cars"]) >= 1, "roadblock %s: police cars stand in it" % key)
	# This block (the part may put up the next one as soon as this one is passed).
	var mine: Dictionary = (rb.get("blocks") as Array).back()
	var lit := 0
	var blockers := 0
	for u in ctx.units:
		if u.valid() and u.job == Unit.Job.BLOCK:
			blockers += 1
			if u.lights != null and u.lights.active:
				lit += 1
	h.check(blockers == int(last["cars"]) and lit == blockers, "roadblock %s: the cars block with their light bars on (%d)" % [key, lit])
	await h._wait(1.5)
	# The gap: a car-sized box moved through it touches nothing.
	var space: PhysicsDirectSpaceState3D = h.main.get_viewport().world_3d.direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(2.1, 1.0, 4.6)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 4 | 32
	var blocked := 0
	for k in range(-3, 4):
		q.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), gc + fwd * float(k) * 3.0 + Vector3.UP * 0.9)
		if not space.intersect_shape(q, 2).is_empty():
			blocked += 1
	h.check(blocked == 0, "roadblock %s: the gap is open for a car (%.1f m wide)" % [key, float(last["gap_width"])])
	# Drive on: shots as the block comes up, then through it.
	var shot_far := false
	var shot_near := false
	var passed := false
	var direct := false
	var pace := minf(float(run["speed"]), 55.0) / 3.6
	var pass_speed := 0.0
	hits.clear()
	t = 0.0
	while t < 40.0:
		await h.get_tree().physics_frame
		t += 1.0 / float(Engine.physics_ticks_per_second)
		var rel := car.global_position - centre
		var along := rel.dot(fwd)
		if rel.length() > 130.0:
			if not bool(police.call("in_chase")):
				h.log_line("roadblock %s: the chase is over on the way to the block: %s" % [key, str(police.get("last_report"))])
				crashed = true
				break
			if seek and int(t * 120.0) % 360 == 0:
				h.log_line("roadblock %s: on the way: %.0f m to the block, %.0f km/h, driver state %d, wants %.0f km/h, at %s" % [key,
					rel.length(), car.speed_ms * 3.6, h.fug.u.why, h.fug.u.want_v * 3.6, str(car.global_position.round())])
				if car.speed_ms < 3.0 and t > 6.0:
					# Held up: what stands around the car.
					var near := ""
					for u: Unit in ctx.units:
						if u.valid() and u.dist < 60.0:
							near += " [#%d job %d %.0f m %.0f km/h%s%s]" % [u.uid, u.job, u.dist, u.car.speed_ms * 3.6, " frozen" if u.car.freeze else "", " rails" if u.rails else ""]
					h.log_line("roadblock %s: held up, units near:%s" % [key, near])
					if stuck_shots < 2:
						stuck_shots += 1
						await h._shot("%s_held_%d" % [key, stuck_shots], "back")
						await h._shot("%s_held_%d_top" % [key, stuck_shots], "top")
			continue
		if not direct and along < 16.0:
			var side := (car.global_position - gc).dot(right)
			var facing := (-car.global_basis.z).dot(fwd)
			# A town street is only straight for a short way before the block.
			var from := 38.0 if br.city else 80.0
			if (along > -from and absf(side) < 10.0 and facing > 0.7) or (along > -minf(from, 45.0) and absf(side) < 14.0 and facing > 0.3):
				# A driver who sees the block slows down and steers for the gap by hand.
				direct = true
				h.fug.stop()
				h.log_line("roadblock %s: block at %s, forward %s; the car takes the gap from %.0f m, %.1f m to the side, %.0f km/h" % [
					key, str(centre.round()), str(fwd.snapped(Vector3.ONE * 0.01)), -along, side, car.speed_ms * 3.6])
		if direct:
			_thread_gap(car, space, gc, centre, fwd, right, pace)
		if not shot_far and along > -85.0:
			shot_far = true
			await h._shot("%s_approach" % key, "game")
		if not shot_near and along > -32.0:
			shot_near = true
			await h._shot_from("%s_block" % key, centre - fwd * 21.0 + right * 7.0 * -signf((gc - centre).dot(right)) + Vector3.UP * 4.2,
				centre + Vector3.UP * 0.7)
		if along > 16.0:
			passed = true
			pass_speed = car.speed_ms * 3.6
			if seek:
				h.fug.roam()
			else:
				h.fug.follow(r, int(run["dir"]))
			break
		if not bool(police.call("in_chase")):
			h.log_line("roadblock %s: the chase is over before the block: %s" % [key, str(police.get("last_report"))])
			break
	if crashed and not last_try:
		return true
	var worst := 0.0
	for s: float in hits:
		worst = maxf(worst, s)
	h.log_line("roadblock %s: passed %s at %.0f km/h, hardest hit %.1f, tyres %d" % [key, str(passed), pass_speed, worst,
		int(parts["spikes"].call("flat_mask", car)) if parts.has("spikes") else 0])
	if not passed:
		h.log_line("roadblock %s: not passed: %.0f m from the block, state %d, in chase %s, speed %.0f km/h" % [key,
			car.global_position.distance_to(centre), int(ctx.state), str(police.call("in_chase")), car.speed_ms * 3.6])
	h.check(passed, "roadblock %s: the fugitive gets through the block" % key)
	h.check(worst < 12.0, "roadblock %s: without a hard crash (%.1f)" % [key, worst])
	await h._wait(1.5)
	var still := 0
	for u: Unit in mine["units"]:
		if u.valid() and u.job == Unit.Job.BLOCK:
			still += 1
	h.check(still == 0, "roadblock %s: once passed, the block cars join the chase or drive off" % key)
	# Out of sight the props are cleared away.
	var gone := await _until(func() -> bool: return not (rb.get("blocks") as Array).has(mine), 30.0)
	h.check(gone, "roadblock %s: the props are cleared away behind the player" % key)
	if parts.has("spikes"):
		parts["spikes"].call("heal_all")
	return true


## The way the roadblock part expects the player to take (straight on at every junction), as points on the
## driving side of the road every 24 m.
func _way_ahead(dist: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var legs: Array[PackedInt32Array] = ctx.router.call("ahead", ctx.p_road, ctx.p_i, ctx.p_dir, dist)
	for leg in legs:
		var road: RoadNetwork.Road = net.roads[leg[0]]
		var n := road.pos.size()
		var d: int = leg[3]
		var steps := (leg[2] - leg[1]) * d
		if steps < 0:
			steps += n
		var side := 0.0
		if not road.oneway:
			side = (maxf(road.median, 0.0) * 0.5 + 1.75) * float(d)
		var stride := maxi(int(24.0 / road.ds), 1)
		var k := 0
		while k <= steps:
			var i := leg[1] + d * k
			i = posmod(i, n) if road.loop else clampi(i, 0, n - 1)
			out.append(road.surface_point(float(i) * road.ds, side))
			k += stride
	return out


## The last metres to a block by hand, as a driver who sees it would: lines the car up with the gap (beside the
## traffic that waits before the block, if it stands in that lane) and holds `pace` through it.
func _thread_gap(car: CarController, space: PhysicsDirectSpaceState3D, gc: Vector3, centre: Vector3, fwd: Vector3,
		right: Vector3, pace: float) -> void:
	var pos := car.global_position
	var along := (pos - gc).dot(fwd)
	var off := 0.0
	if along < -30.0:
		var inward := signf((centre - gc).dot(right))
		for k in 3:
			var cand := inward * 3.4 * float(k)
			if _lane_free(space, gc + right * cand, fwd, along + 5.0, -28.0):
				off = cand
				break
	# From far to the side the car comes over at a shallow angle, it does not cut straight across the road.
	var side := absf((pos - gc - right * off).dot(right))
	var aim := gc + right * off + fwd * (along + maxf(clampf(car.speed_ms * 0.75, 9.0, 18.0), side * 2.2))
	var to := aim - pos
	to.y = 0.0
	var heading := -car.global_basis.z
	heading.y = 0.0
	var ang := heading.normalized().signed_angle_to(to.normalized(), Vector3.UP)
	# Same pure pursuit and steering share as the police driver (scripts/police/police_drive.gd).
	var wheel := atan(2.0 * car.data.wheelbase * sin(ang) / maxf(to.length(), 2.0))
	var tt := clampf((absf(car.forward_speed) - 4.0) / 50.0, 0.0, 1.0)
	var range_deg := lerpf(car.data.max_steer_deg, car.data.high_speed_steer_deg * 1.6, pow(tt, 0.9))
	car.in_steer = clampf(-wheel / deg_to_rad(range_deg), -1.0, 1.0)
	var err := pace - car.forward_speed
	car.in_throttle = clampf(err * 0.5, 0.0, 1.0)
	car.in_brake = clampf(-err * 0.45, 0.0, 1.0)
	car.in_handbrake = 0.0


## True when no traffic or police car stands on the line from `from` to `to` metres along `fwd` past `origin`.
func _lane_free(space: PhysicsDirectSpaceState3D, origin: Vector3, fwd: Vector3, from: float, to: float) -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 10.0, 4.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 4
	var s := from
	while s < to:
		q.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), origin + fwd * s)
		if not space.intersect_shape(q, 1).is_empty():
			return false
		s += 4.0
	return true


# ------------------------------------------------------------------ spikes

func _spikes() -> void:
	if not parts.has("spikes"):
		h.check(false, "spikes: the spike part exists")
		return
	var sp: Node = parts["spikes"]
	_reset()
	var r: RoadNetwork.Road = await h._place("expressway", 150.0, 1)
	var car: CarController = h.car
	var radius0: Array[float] = []
	for w in car.wheels:
		radius0.append(w.radius)
	h.check(car.grip_multiplier == 1.0 and car.power_multiplier == 1.0, "spikes: an untouched car has full grip and power")
	# A strip across the player's lane 90 m ahead.
	var lat := r.lane_offset(1)
	var at := r.surface_point(150.0 + 90.0, lat)
	var across := r.right_at(150.0 + 90.0)
	var id := int(sp.call("lay", at, across, 3.6))
	h.fug.speed = 80.0 / 3.6
	h.fug.follow(r, 1)
	var crossed := await _until(func() -> bool: return int(sp.call("flat_mask", car)) != 0, 14.0)
	h.check(crossed, "spikes: the wheels that cross the strip are punctured (mask %d)" % int(sp.call("flat_mask", car)))
	if not crossed:
		return
	await h._wait(0.4)
	var mask := int(sp.call("flat_mask", car))
	h.check(car.grip_multiplier < 0.85 and car.power_multiplier < 1.0, "spikes: flat tyres cost grip (%.2f) and pull (%.2f)" % [
		car.grip_multiplier, car.power_multiplier])
	var lower := true
	for k in car.wheels.size():
		var flat := (mask & (1 << k)) != 0
		if flat != (car.wheels[k].radius < radius0[k] - 0.01):
			lower = false
	h.check(lower, "spikes: the car sits lower on the punctured wheels only")
	var emitting := 0
	for c in sp.get_children():
		if c is GPUParticles3D and (c as GPUParticles3D).emitting:
			emitting += 1
	h.check(emitting > 0, "spikes: the rims throw sparks on the road (%d emitters)" % emitting)
	var f := -car.global_transform.basis.z
	var rt := car.global_transform.basis.x
	await h._shot_from("sparks", car.global_position - f * 5.5 + rt * 3.6 + Vector3.UP * 0.9, car.global_position + Vector3.UP * 0.4)
	h.check(float(sp.call("time_left", car)) > 10.0, "spikes: the effect is timed (%.0f s left)" % float(sp.call("time_left", car)))
	# It ends by itself and leaves nothing behind.
	var healed := await _until(func() -> bool: return int(sp.call("flat_mask", car)) == 0, float(sp.get("FLAT_TIME")) + 4.0)
	h.check(healed, "spikes: the tyres seal again after the time is up")
	var same := car.grip_multiplier == 1.0 and car.power_multiplier == 1.0
	for k in car.wheels.size():
		if car.wheels[k].radius != radius0[k]:
			same = false
	h.check(same, "spikes: afterwards grip, power and wheel radius are exactly what they were")
	# A strip that was pulled in is harmless.
	sp.call("remove", id)
	h.fug.stop()
	await h._wait(2.0)
	r = await h._place("expressway", 150.0, 1)
	car = h.car
	var id2 := int(sp.call("lay", r.surface_point(240.0, lat), r.right_at(240.0), 3.6))
	sp.call("retract", id2, 1.0)
	await h._wait(1.6)
	h.fug.follow(r, 1)
	await _until(func() -> bool: return (car.global_position - r.point_at(240.0)).dot(r.flat_tangent_at(240.0)) > 25.0, 14.0)
	h.check(int(sp.call("flat_mask", car)) == 0, "spikes: a strip that was pulled off the road punctures nothing")
	h.fug.stop()
	sp.call("reset")


# ------------------------------------------------------------------ helicopter

func _heli() -> void:
	if not parts.has("heli"):
		h.check(false, "heli: the helicopter part exists")
		return
	var heli: Node3D = parts["heli"]
	_reset()
	Game.set_time_of_day(float(h._arg("hour", "22.5")))
	var r: RoadNetwork.Road = await h._place("expressway", 150.0, 1)
	var car: CarController = h.car
	h.fug.speed = 110.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	police.call("force_level", 4)
	await h._wait(3.0)
	h.check(not bool(heli.call("is_up")), "heli: no helicopter below level 5")
	police.call("force_level", 5)
	var came := await _until(func() -> bool: return bool(heli.call("is_up")), 20.0)
	h.check(came, "heli: the helicopter is called in at level 5")
	if not came:
		return
	h.check(int(heli.get("stats")["appeared_in_view"]) == 0, "heli: it comes in from out of view")
	# Give it time to arrive overhead, then watch what it sees for a while.
	await _until(func() -> bool: return Vector2(heli.global_position.x - car.global_position.x,
		heli.global_position.z - car.global_position.z).length() < 90.0, 30.0)
	var seen := 0
	var n := 0
	var shots := 0
	var lit := 0
	var t := 0.0
	while t < 30.0 and bool(police.call("in_chase")):
		await h._wait(0.25)
		t += 0.25
		if (ctx.p_flags & 2) == 0:
			n += 1
			if bool((heli.call("info") as Dictionary).get("light", false)):
				lit += 1
			if bool(heli.call("sees_player")):
				seen += 1
		if shots < 3 and t > 4.0 + 8.0 * float(shots):
			shots += 1
			var f := -car.global_transform.basis.z
			var rt := car.global_transform.basis.x
			await h._shot_from("heli_%d" % shots, car.global_position - f * 60.0 + rt * (26.0 - 22.0 * float(shots - 1)) + Vector3.UP * 9.0,
				car.global_position.lerp(heli.global_position, 0.4))
	var share := float(seen) / maxf(float(n), 1.0)
	h.check(share > 0.9, "heli: in the open it does not lose the player (sees them %.0f %% of the time)" % (share * 100.0))
	var clr := float(heli.get("stats")["min_clearance"])
	h.check(clr > 15.0, "heli: it keeps clear of the ground (lowest %.0f m)" % clr)
	if bool(Game.env.call("lights_needed")):
		h.check(lit > n / 2, "heli: the searchlight is on in the dark (%d of %d looks)" % [lit, n])
	else:
		h.check(lit == 0, "heli: the searchlight is off in daylight (%d of %d looks)" % [lit, n])
	# In a tunnel the helicopter sees nothing.
	if parts.has("hideouts"):
		for spot: Dictionary in parts["hideouts"].call("test_spots"):
			if String(spot["kind"]) != "tunnel":
				continue
			h.fug.stop()
			var p: Vector3 = spot["position"]
			var fw: Vector3 = spot["forward"]
			car.place_at(Transform3D(Basis.looking_at(fw, Vector3.UP), p + Vector3.UP * 0.4))
			await h._wait(2.5)
			h.check(not bool(heli.call("sees_player")), "heli: a car in the tunnel is out of its sight")
			break
	# After the chase it flies away.
	police.call("clear")
	var left := await _until(func() -> bool: return not bool(heli.call("is_up")), 60.0)
	h.check(left, "heli: it leaves when the chase is over")
	Game.set_time_of_day(13.0)
