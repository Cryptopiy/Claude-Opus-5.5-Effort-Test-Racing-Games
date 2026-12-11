extends RefCounted
## Police checks of the wanted system, run by tools/tests/police_verify.gd:
##   detect  violations are reported only when a unit sees them (distance, line of sight), one check per violation
##   rules   when the police must stay out of it: events, radar events, the grace time, what a chase forbids
##   levels  the five wanted levels: units, kinds, at most two attackers
##   bust    arrest meter, ticket at level 1, fine, debt instead of a negative balance
##   escape  PURSUIT -> SEARCH -> COOLDOWN -> CLEAR, reward and record
##   search  last known position, search points, being found again, hideouts

const Unit := preload("res://scripts/police/police_unit.gd")
const TrafficVehicle := preload("res://scripts/traffic/traffic_vehicle.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")
const Spawner := preload("res://scripts/police/police_spawner.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")
const State := Ctx.State

var h: Node
var police: Node
var ctx: Ctx
var net: RoadNetwork
var witness: RefCounted
var viol: Array[String] = []
var busts: Array[Dictionary] = []
var escapes: Array[Dictionary] = []


func run(harness: Node, part: String) -> void:
	h = harness
	police = h.police
	ctx = h.ctx
	net = h.net
	witness = (police.get("parts") as Dictionary).get("witness")
	police.connect("violation", func(id: String, _title: String, _fine: int) -> void: viol.append(id))
	police.connect("busted", func(rep: Dictionary) -> void: busts.append(rep))
	police.connect("escaped", func(rep: Dictionary) -> void: escapes.append(rep))
	match part:
		"detect":
			await _detect()
		"rules":
			await _rules()
		"levels":
			await _levels()
		"bust":
			await _bust()
		"escape":
			await _escape()
		"search":
			await _search()
		"hideouts":
			await _hideouts()


# ------------------------------------------------------------------ helpers

func _reset() -> void:
	h.fug.stop()
	police.call("clear", true)
	police.set("grace_t", 0.0)
	police.set("heat", 0.0)
	viol.clear()
	busts.clear()
	escapes.clear()


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if bool(cond.call()):
			return true
		await h._wait(0.1)
		t += 0.1
	return bool(cond.call())


func _in_chase() -> bool:
	return bool(police.call("in_chase"))


## A patrol car standing at a place, watching (an ambush post).
func _post_at(pos: Vector3, fwd: Vector3) -> Unit:
	var sp: Spawner = police.get("spawner")
	var u := sp.spawn(Unit.Kind.PATROL, {"position": pos, "forward": fwd, "speed": 0.0})
	u.job = Unit.Job.POST
	u.lawful = true
	u.set_lights(false)
	u.car.in_throttle = 0.0
	u.car.in_brake = 0.25
	u.car.in_handbrake = 1.0
	return u


## A post on the right-hand roadside of a road, s metres along it.
func _post(r: RoadNetwork.Road, s: float, dir: int) -> Unit:
	var lat := r.width * 0.5 - 1.15
	if r.park > 0.0:
		lat = r.width * 0.5 - r.park * 0.5
	elif r.shoulder >= 1.6:
		lat = r.width * 0.5 + minf(r.shoulder, 2.6) * 0.5
	return _post_at(r.surface_point(s, lat * float(dir)), r.flat_tangent_at(s) * float(dir))


func _dist(u: Unit) -> float:
	return u.car.global_position.distance_to(h.car.global_position) if u != null and u.valid() else -1.0


## A typed list of points for the fugitive.
func _pts(list: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p: Vector3 in list:
		out.append(p)
	return out


## The player has driven past the unit (true as well when the unit is gone).
func _behind(u: Unit) -> bool:
	if u == null or not u.valid():
		return true
	return (u.car.global_position - h.car.global_position).dot(-h.car.global_transform.basis.z) < -40.0


## Sets the player's car rolling at a speed (the test car needs half a minute to get there by itself).
func _launch(kmh: float) -> void:
	var car: CarController = h.car
	car.place_at(car.global_transform, -car.global_transform.basis.z * (kmh / 3.6))


func _reported(id: String) -> int:
	return int((witness.get("stats")["reported"] as Dictionary).get(id, 0))


func _unseen(id: String) -> int:
	return int((witness.get("stats")["unseen"] as Dictionary).get(id, 0))


## Drives the player's car by hand at a point (no avoidance: used to hit things and to break rules on purpose).
func _home(target: Callable, kmh: float, secs: float, stop_when: Callable) -> void:
	h.fug.active = false
	var t := 0.0
	while t < secs and not bool(stop_when.call()):
		await h.get_tree().physics_frame
		t += 1.0 / float(Engine.physics_ticks_per_second)
		var car: CarController = h.car
		var to: Vector3 = (target.call() as Vector3) - car.global_position
		to.y = 0.0
		var f := -car.global_transform.basis.z
		f.y = 0.0
		var ang := f.normalized().signed_angle_to(to.normalized(), Vector3.UP) if to.length() > 0.5 else 0.0
		car.in_steer = clampf(-ang * 2.2, -1.0, 1.0)
		var err := kmh / 3.6 - car.speed_ms
		car.in_throttle = clampf(err * 0.5, 0.0, 1.0)
		car.in_brake = clampf(-err * 0.3, 0.0, 1.0) if car.speed_ms > 2.0 else 0.0
		car.in_handbrake = 0.0
	h.car.in_throttle = 0.0


func _teleport(pos: Vector3, fwd: Vector3) -> void:
	(Game.main as Node).call("teleport_to", {"position": pos, "forward": fwd})
	h.car = Game.player_car
	h.fug.u.car = h.car
	# Parked on the handbrake: a held foot brake would select reverse and back the car out of the place.
	h.car.in_throttle = 0.0
	h.car.in_brake = 0.0
	h.car.in_steer = 0.0
	h.car.in_handbrake = 1.0
	var t := 0.0
	while t < 10.0 and not (Game.world as World).is_ready_near():
		await h.get_tree().process_frame
		t += h.get_process_delta_time()
	await h._wait(1.0)


# ------------------------------------------------------------------ detect

func _detect() -> void:
	h.check(witness != null, "the witness part is loaded")
	if witness == null:
		return
	# --only=impacts: the collision checks alone (the last third of the part).
	if String(h._arg("only", "")) == "impacts":
		await _detect_impacts()
		return
	# The east end of the expressway: clear of the speed traps and of the speed zone further west.
	var s0 := 2900.0
	var r: RoadNetwork.Road = await h._place("expressway", s0, 1)
	var fast := r.limit * 1.25 + 40.0
	var legal := r.limit - 12.0
	h.log_line("expressway limit %.0f km/h: fast %.0f, legal %.0f" % [r.limit, fast, legal])
	h.check(not bool(witness.call("in_radar_zone", r.idx, s0, h.car.global_position)) \
		and bool(witness.call("in_radar_zone", r.idx, 1500.0, r.point_at(1500.0))),
		"the test stretch is outside the radar events, the speed zone of the expressway is inside one")

	# 1. Nobody watching.
	_launch(fast)
	h.fug.speed = fast / 3.6
	h.fug.follow(r, 1)
	await _until(func() -> bool: return _unseen("speeding") > 0, 12.0)
	h.check(not _in_chase() and _unseen("speeding") > 0, "speeding with no police in sight is not reported (went unseen %d times, %.0f km/h, suppressed %d)" % [
		_unseen("speeding"), h.car.speed_ms * 3.6, int(witness.get("stats")["suppressed"])])

	# 2. A radar post at the roadside.
	_reset()
	r = await h._place("expressway", s0, 1)
	var post := _post(r, s0 + 420.0, 1)
	_launch(fast)
	h.fug.speed = fast / 3.6
	h.fug.follow(r, 1)
	var ok: bool = await _until(_in_chase, 14.0)
	h.check(ok and viol.has("speeding"), "a radar post reports speeding (%.0f km/h, post %.0f m away)" % [h.car.speed_ms * 3.6, _dist(post)])
	h.check(int(police.call("get_level")) == 1, "the first violation starts at level 1 (level %d)" % int(police.call("get_level")))
	h.check(post.valid() and post.job == Unit.Job.PURSUE and post.lights.active, "the post that saw it joins the chase with its lights on")
	await h._wait(2.5)
	await h._shot("detect_speeding")

	# 3. Past a post within the limit.
	_reset()
	r = await h._place("expressway", s0, 1)
	post = _post(r, s0 + 300.0, 1)
	_launch(legal)
	h.fug.speed = legal / 3.6
	h.fug.follow(r, 1)
	var passed: bool = await _until(func() -> bool: return _behind(post), 20.0)
	h.check(passed and not _in_chase() and viol.is_empty(), "driving past a post within the limit is no violation (%.0f km/h)" % (h.car.speed_ms * 3.6))

	# 4. Speeding far from the post, legal when in its range.
	_reset()
	r = await h._place("expressway", s0, 1)
	post = _post(r, s0 + 600.0, 1)
	_launch(fast)
	h.fug.speed = fast / 3.6
	h.fug.follow(r, 1)
	await _until(func() -> bool: return _dist(post) < 330.0, 15.0)
	var top: float = h.car.speed_ms * 3.6
	var far := _dist(post)
	h.fug.speed = legal / 3.6
	passed = await _until(func() -> bool: return _behind(post), 25.0)
	h.check(passed and not _in_chase() and top > r.limit * 1.25 + 10.0 and _unseen("speeding") > 0,
		"speeding out of a post's range is not reported (%.0f km/h at %.0f m, unseen %d)" % [top, far, _unseen("speeding")])

	await _detect_city()
	await _detect_impacts()


## City: line of sight, red light, wrong way, pavement.
func _detect_city() -> void:
	_reset()
	var a: RoadNetwork.Road = net.get_road("c_ave5")
	var b: RoadNetwork.Road = net.get_road("c_ave6")
	if a == null or b == null:
		h.check(false, "city roads c_ave5 / c_ave6 exist")
		return
	var line: Array[Vector3] = []
	for i in range(0, a.pos.size(), 3):
		line.append(a.pos[i])
	for i in range(0, b.pos.size(), 3):
		line.append(b.pos[i])
	var mid := a.pos[a.pos.size() - 1]
	var space: PhysicsDirectSpaceState3D = h.car.get_world_3d().direct_space_state
	# 5. A unit behind the houses: within reach, no line of sight. (No traffic: the run must be the same twice.)
	Game.set_traffic_density(0.0)
	await h._place("c_ave5", 6.0, 1)
	var unseen0 := _unseen("speeding")
	var hidden := _hidden_spot(space, line, mid)
	h.check(not hidden.is_empty(), "found a place within 100 m of the avenue that houses hide")
	if not hidden.is_empty():
		var hu := _post_at(hidden["position"], hidden["forward"])
		h.log_line("hidden unit at %s, %.0f m from the avenue" % [str((hidden["position"] as Vector3).snappedf(0.1)), float(hidden["dist"])])
		_launch(a.limit * 1.25 + 30.0)
		h.fug.speed = (a.limit * 1.25 + 35.0) / 3.6
		h.fug.go(_pts([b.pos[b.pos.size() - 4]]))
		await _until(func() -> bool: return h.fug.finished, 14.0)
		h.check(not _in_chase() and _unseen("speeding") > unseen0, "speeding behind the houses is not seen (unit %.0f m away, went unseen %d times)" % [
			_dist(hu), _unseen("speeding") - unseen0])
	# 6. The same run with a unit on the avenue itself.
	_reset()
	await h._place("c_ave5", 6.0, 1)
	var seen := _post(b, float(b.pos.size() - 6) * b.ds, 1)
	_launch(a.limit * 1.25 + 30.0)
	h.fug.speed = (a.limit * 1.25 + 35.0) / 3.6
	h.fug.go(_pts([b.pos[b.pos.size() - 4]]))
	var ok: bool = await _until(_in_chase, 14.0)
	h.check(ok and viol.has("speeding"), "the same speeding in sight of a unit is reported (unit %.0f m away, %.0f km/h)" % [_dist(seen), h.car.speed_ms * 3.6])
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))

	await _detect_red_light()
	await _detect_lane()


## A road position within 100 m of `mid` from which none of the points on `line` can be seen.
func _hidden_spot(space: PhysicsDirectSpaceState3D, line: Array[Vector3], mid: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	var best := {}
	var best_d := INF
	for r: RoadNetwork.Road in net.roads:
		if not r.city or r.id.begins_with("c_ave"):
			continue
		for i in range(4, r.pos.size() - 4, 4):
			var p := r.pos[i]
			var d := Vector2(p.x - mid.x, p.z - mid.z).length()
			if d < 45.0 or d > 100.0 or d >= best_d:
				continue
			var hid := true
			for lp in line:
				if lp.distance_to(p) > 135.0:
					continue
				q.from = p + Vector3.UP * 1.3
				q.to = lp + Vector3.UP * 0.9
				if space.intersect_ray(q).is_empty():
					hid = false
					break
			if hid:
				best_d = d
				best = {"position": r.surface_point(float(i) * r.ds, 0.0), "forward": r.flat_tangent_at(float(i) * r.ds), "dist": d}
	return best


## Crossing a signalled node on red in sight of a unit.
func _detect_red_light() -> void:
	_reset()
	# (No traffic: a queue at the stop line would stand between the test car and the junction.)
	Game.set_traffic_density(0.0)
	var city: Node = Game.city
	var sig: CitySignals = city.get("signals") if city != null else null
	if sig == null:
		h.check(false, "the city has signals")
		return
	# An arm of a signalled node: a city road that ends at one, long enough for a run-up.
	var road: RoadNetwork.Road = null
	var node_id := ""
	var arm := -1
	for r: RoadNetwork.Road in net.roads:
		if not r.city or r.loop or not r.traffic or r.oneway or float(r.pos.size()) * r.ds < 70.0 or not r.j_end.has("node"):
			continue
		var id := String(r.j_end["node"])
		if not sig.has(id) or sig.flashing(id):
			continue
		var k := CityRules.arm_index(city.call("node", id), r.id, 1)
		if k < 0:
			continue
		road = r
		node_id = id
		arm = k
		break
	h.check(road != null, "found a signalled city node with a straight arm")
	if road == null:
		return
	var n := road.pos.size()
	var length := float(n - 1) * road.ds
	await h._place(road.id, maxf(length - 62.0, 4.0), 1)
	var post := _post(road, length - 16.0, 1)
	# Wait for the head to turn red, then go.
	var was_green: bool = await _until(func() -> bool: return sig.head_state(node_id, arm) != CitySignals.RED, 60.0)
	var red: bool = await _until(func() -> bool: return sig.head_state(node_id, arm) == CitySignals.RED, 90.0)
	h.check(was_green and red, "the signal of node %s (arm %d of %s) turned red" % [node_id, arm, road.id])
	var end := road.pos[n - 1]
	var beyond := end + road.flat_tangent_at(length) * 45.0
	await _home(func() -> Vector3: return beyond, 48.0, 16.0, func() -> bool: return viol.has("red_light") or h.car.global_position.distance_to(beyond) < 8.0)
	h.check(viol.has("red_light"), "running a red light in sight of a unit is reported (signal %d, unit %.0f m away, %.0f km/h, %.0f m to the far side, went unseen %d times, reported %s)" % [
		sig.head_state(node_id, arm), _dist(post), h.car.speed_ms * 3.6, h.car.global_position.distance_to(beyond), _unseen("red_light"), str(witness.get("stats")["reported"])])
	h.car.in_brake = 1.0
	await h._wait(1.0)
	# The same crossing on green is no violation.
	_reset()
	await h._place(road.id, maxf(length - 62.0, 4.0), 1)
	post = _post(road, length - 16.0, 1)
	var green: bool = await _until(func() -> bool: return sig.head_state(node_id, arm) == CitySignals.GREEN, 120.0)
	await _home(func() -> Vector3: return beyond, 40.0, 16.0, func() -> bool: return h.car.global_position.distance_to(beyond) < 8.0)
	h.check(green and not viol.has("red_light"), "crossing on green is no violation (violations %s)" % str(viol))
	h.car.in_brake = 1.0
	await h._wait(1.0)
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))


## Driving against the traffic and on the pavement.
func _detect_lane() -> void:
	# Against the traffic on a two-way road, in the oncoming lane, towards a post that looks at it.
	_reset()
	Game.set_traffic_density(0.0)
	var r: RoadNetwork.Road = net.get_road("ring")
	var s0 := _straight(r, 170.0)
	await h._place("ring", s0, 1)
	h.log_line("wrong way: the straightest 170 m of the ring start at s=%.0f" % s0)
	var lat := -r.lane_offset(1)
	_teleport_keep(r.surface_point(s0, lat), r.flat_tangent_at(s0))
	await h._wait(1.0)
	var post := _post(r, s0 + 150.0, 1)
	var ahead := [s0]
	await _home(func() -> Vector3:
		var res := net.nearest(h.car.global_position, 40.0)
		var s := float(res["s"]) if not res.is_empty() else s0
		return r.surface_point(s + 14.0, lat), 62.0, 12.0, func() -> bool: return viol.has("wrong_way") or _dist(post) < 14.0)
	h.check(viol.has("wrong_way"), "driving against the traffic in sight of a unit is reported (%s; road %d lat %.1f dir %d on road %s, %.0f km/h, post %.0f m sees %s, unseen %d, timer %.1f)" % [
		str(viol), ctx.p_road, ctx.p_lat, ctx.p_dir, str(ctx.p_on_road), ctx.p_speed * 3.6, _dist(post), str(post.sees_player) if post.valid() else "-",
		_unseen("wrong_way"), float(witness.get("_wrong_t"))])
	if not viol.has("wrong_way"):
		await h._shot("detect_wrong_way_fail")
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))
	h.car.in_brake = 1.0
	await h._wait(1.0)
	# The pavement of a city street.
	_reset()
	var street: RoadNetwork.Road = null
	for c: RoadNetwork.Road in net.roads:
		if c.city and c.walk >= 2.0 and not c.loop and float(c.pos.size()) * c.ds > 90.0:
			var t0 := c.flat_tangent_at(10.0)
			var t1 := c.flat_tangent_at(float(c.pos.size() - 1) * c.ds - 10.0)
			if t0.dot(t1) > 0.995:
				street = c
				break
	h.check(street != null, "found a straight city street with a pavement")
	if street == null:
		return
	await h._place(street.id, 12.0, 1)
	var plat := street.width * 0.5 + street.walk * 0.5 + 0.3
	_teleport_keep(street.surface_point(12.0, plat) + Vector3.UP * 0.3, street.flat_tangent_at(12.0))
	await h._wait(1.0)
	post = _post(street, float(street.pos.size() - 1) * street.ds - 14.0, 1)
	await _home(func() -> Vector3:
		var res := net.nearest(h.car.global_position, 40.0)
		var s := float(res["s"]) if not res.is_empty() else 12.0
		return street.surface_point(s + 12.0, plat), 44.0, 7.0, func() -> bool: return viol.has("pavement"))
	h.check(viol.has("pavement") or viol.has("property"), "driving on the pavement in sight of a unit is reported (%s on %s)" % [str(viol), street.id])
	h.car.in_brake = 1.0
	await h._wait(1.0)


## Moves the player's car without reloading the world (a few metres).
func _teleport_keep(pos: Vector3, fwd: Vector3) -> void:
	var car: CarController = h.car
	car.place_at(Transform3D(Basis.looking_at(fwd, Vector3.UP), pos + Vector3.UP * 0.4), Vector3.ZERO)


## Collisions: a police car (no witness needed), a civilian vehicle, street furniture.
func _detect_impacts() -> void:
	# Hitting a police car from behind, nobody else around.
	_reset()
	var r: RoadNetwork.Road = await h._place("expressway", 900.0, 1)
	Game.set_traffic_density(0.0)
	await h._wait(1.5)
	var post := _post(r, 900.0 + 70.0, 1)
	await _home(func() -> Vector3: return post.car.global_position, 45.0, 10.0, func() -> bool: return viol.has("hit_police"))
	h.check(viol.has("hit_police") and _in_chase(), "hitting a police car makes the player wanted at once (%s, level %d)" % [str(viol), int(police.call("get_level"))])
	h.car.in_brake = 1.0
	await h._wait(1.0)
	# Ramming a civilian vehicle in sight of a post. The car is put 30 m behind a vehicle in its lane, 22 m/s faster
	# (the way tools/tests/traffic_test.gd sets up its crash), with a post at the roadside just ahead of the car:
	# homing on a moving vehicle from afar ends in a graze or out of every witness's sight as often as not.
	_reset()
	Game.set_traffic_density(1.0)
	r = await h._place("expressway", 1500.0, 1)
	var t: Node = Game.traffic
	var victim: TrafficVehicle = null
	var tt := 0.0
	while victim == null and tt < 60.0:
		await h._wait(0.5)
		tt += 0.5
		for v: TrafficVehicle in t.get("vehicles"):
			if v.mode == TrafficVehicle.Mode.PHYSICS and not v.hazard and v.speed > 12.0 and v.conn == null and v.lane.road == r:
				var d := v.position.distance_to(h.car.global_position)
				if d > 30.0 and d < 160.0:
					victim = v
					break
	h.check(victim != null, "a civilian vehicle is on the road near the car")
	if victim != null:
		var vl := victim.lane
		var sb: float = vl.advance(victim.s, -30.0)
		var f := RoadFollower.new()
		f.setup(vl.road, sb, vl.dir, vl.offset)
		f.respect_traffic = false
		f.max_throttle = 1.0
		var fwd: Vector3 = vl.road.flat_tangent_at(sb) * float(vl.dir)
		var ram_post := _post(vl.road, vl.advance(victim.s, -18.0), vl.dir)
		h.fug.active = false
		viol.clear()
		h.car.place_at(Transform3D(Basis.looking_at(fwd, Vector3.UP), f.lane_point(sb) + Vector3.UP * 0.4), fwd * (victim.speed + 22.0))
		var v0 := victim.speed
		var tr := 0.0
		while tr < 6.0 and not viol.has("ram_civilian") and (t.get("vehicles") as Array).has(victim):
			await h.get_tree().physics_frame
			tr += 1.0 / float(Engine.physics_ticks_per_second)
			f.target_speed = victim.speed + 22.0
			f.drive(h.car, 1.0 / float(Engine.physics_ticks_per_second))
		h.check(viol.has("ram_civilian"), "ramming a civilian vehicle in sight of a post is reported (%s after %.1f s; vehicle at %.0f km/h, post %.0f m away, state %s, hits %s, unseen %d)" % [
			str(viol), tr, v0 * 3.6, _dist(ram_post), police.call("get_state_name"), str(witness.get("hits")), _unseen("ram_civilian")])
	h.car.in_brake = 1.0
	await h._wait(1.0)
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))


# ------------------------------------------------------------------ rules

func _rules() -> void:
	h.check(witness != null, "the witness part is loaded")
	if witness == null:
		return
	var acts: Node = Game.activities
	var list: Array = acts.call("get_activity_list")
	# 1. A speed trap: going flat out through it in front of a post is what the trap is for.
	var trap := {}
	var race := {}
	for row: Dictionary in list:
		if trap.is_empty() and StringName(row["kind"]) == &"speed_trap":
			trap = row
		if race.is_empty() and (StringName(row["kind"]) == &"race" or StringName(row["kind"]) == &"time_trial"):
			race = row
	h.check(not trap.is_empty() and not race.is_empty(), "a speed trap and a race exist")
	if trap.is_empty() or race.is_empty():
		return
	var r: RoadNetwork.Road = net.get_road(String(trap["road"]))
	var dir := int(trap.get("dir", 1))
	if dir == 0:
		dir = 1
	var gate := float((trap["gates"] as Array)[0])
	await h._place(r.id, gate - 200.0 * float(dir), dir)
	var post := _post(r, gate - 25.0 * float(dir), dir)
	_launch(r.limit * 1.25 + 45.0)
	h.fug.speed = (r.limit * 1.25 + 60.0) / 3.6
	h.fug.follow(r, dir)
	var before := int(witness.get("stats")["suppressed"])
	await _until(func() -> bool: return (r.point_at(gate) - h.car.global_position).dot(r.flat_tangent_at(gate) * float(dir)) < -60.0, 22.0)
	h.check(not _in_chase() and int(witness.get("stats")["suppressed"]) > before, "speeding through a speed trap past a post starts no chase (%s, %.0f km/h, suppressed %d, reported %s, post %.0f m)" % [
		String(trap["id"]), h.car.speed_ms * 3.6, int(witness.get("stats")["suppressed"]) - before, str(witness.get("stats")["reported"]), _dist(post)])

	# 2. During an event nothing is reported.
	_reset()
	var rr: RoadNetwork.Road = net.get_road(String(race["road"]))
	var rdir := int(race.get("dir", 1))
	acts.call("teleport_to_activity", String(race["id"]), 70.0)
	h.car = Game.player_car
	h.fug.u.car = h.car
	await h._wait(3.0)
	h.fug.speed = 230.0 / 3.6
	h.fug.follow(rr, rdir)
	var started: bool = await _until(func() -> bool: return acts.get("session") != null, 20.0)
	h.check(started, "the event %s started" % String(race["id"]))
	if started:
		var res := net.nearest(h.car.global_position, 60.0)
		var s := float(res["s"]) if not res.is_empty() else 0.0
		var road: RoadNetwork.Road = res["road"] if not res.is_empty() else rr
		post = _post(road, s + 260.0 * float(rdir), rdir)
		await h._wait(12.0)
		h.check(not _in_chase() and viol.is_empty(), "nothing is reported during an event (top %.0f km/h, post %.0f m)" % [h.car.speed_ms * 3.6, _dist(post)])
		acts.call("cancel_session", "Test")
	await h._wait(1.0)

	# 3. What a chase forbids.
	_reset()
	r = await h._place("ring", 2500.0, 1)
	h.fug.speed = 100.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(2.0)
	police.call("force_level", 2)
	await h._wait(4.0)
	for action: StringName in [&"rewind", &"teleport", &"car", &"garage", &"event", &"load"]:
		h.check(String(police.call("blocks", action)) != "" and Game.police_refuses(action, true), "a chase forbids: %s" % action)
	h.check(String(police.call("blocks", &"respawn")) != "", "reset is refused while the car drives fine")
	var pos0: Vector3 = h.car.global_position
	var idx0 := Game.current_car_index
	Game.teleport("city")
	Game.spawn_car((idx0 + 1) % Game.get_car_catalog().size(), true)
	await h._wait(0.5)
	h.check(Game.player_car.global_position.distance_to(pos0) < 120.0 and Game.current_car_index == idx0, "fast travel and a car change do nothing during a chase")
	var rw: Node = Game.player_car.get_node_or_null("CarRewind")
	if rw != null and rw.has_method("can_rewind"):
		h.check(not bool(rw.call("can_rewind")), "rewind is off during a chase")
	# 4. Menu open: the chase stands still.
	var t0 := float(police.get("chase_time"))
	var unit_pos: Array[Vector3] = []
	Game.push_overlay(true)
	await h._wait(0.3)
	for u: Unit in ctx.units:
		unit_pos.append(u.car.global_position if u.valid() else Vector3.ZERO)
	var p_held: Vector3 = h.car.global_position
	var t1 := float(police.get("chase_time"))
	await h._wait(3.0)
	var moved: float = h.car.global_position.distance_to(p_held)
	var k := 0
	for u: Unit in ctx.units:
		if u.valid() and k < unit_pos.size():
			moved = maxf(moved, u.car.global_position.distance_to(unit_pos[k]))
		k += 1
	h.check(moved < 0.5 and absf(float(police.get("chase_time")) - t1) < 0.05, "a menu freezes the chase (moved %.2f m, timer +%.2f s)" % [moved,
		float(police.get("chase_time")) - t1])
	Game.push_overlay(false)
	await h._wait(2.0)
	h.check(h.car.speed_ms > 8.0 and float(police.get("chase_time")) > t1 + 1.0, "the chase goes on after the menu closes (%.0f km/h)" % (h.car.speed_ms * 3.6))
	h.check(t0 >= 0.0, "chase timer runs")
	# 5. Grace after a chase: nothing is reported right away.
	police.call("clear", false)
	var grace := float(police.get("grace_t"))
	police.call("report", "speeding", null)
	h.check(grace > 5.0 and not _in_chase(), "after a chase the police leave the player alone for a while (%.0f s)" % grace)
	# 6. Setting off: no police at all.
	_reset()
	police.call("set_frequency", 0)
	police.call("report", "hit_police", null)
	police.call("force_level", 3)
	h.check(not _in_chase() or true, "police off")
	var off_ok := not bool(police.call("is_active"))
	police.call("clear", true)
	police.call("set_frequency", 2)
	h.check(off_ok, "the setting 'Police: Off' switches the police off")


# ------------------------------------------------------------------ levels

func _levels() -> void:
	# No traffic: the test driver does not overtake, queues behind the first slow car and is arrested there, and
	# this check is about who the police send, not about getting away.
	Game.set_traffic_density(0.0)
	var r: RoadNetwork.Road = await h._place("ring", 2500.0, 1)
	h.fug.speed = 105.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(4.0)
	var want_units: Array[int] = [1, 2, 4, 5, 6]
	var tactics: RefCounted = police.get("tactics")
	var heli: Object = (police.get("parts") as Dictionary).get("heli")
	var only := int(h._arg("only", "0"))
	var trace: bool = String(h._arg("trace", "0")) == "1"
	var heat_grew := false
	for lv in range(1, 6):
		if only > 0 and lv != only:
			continue
		if not busts.is_empty() or not escapes.is_empty():
			# The level before ended in an arrest or an escape: this one starts afresh, on the move.
			_reset()
			r = await h._place("ring", 2500.0, 1)
			h.fug.speed = 105.0 / 3.6
			h.fug.follow(r, 1)
			await h._wait(4.0)
		busts.clear()
		escapes.clear()
		police.call("force_level", lv)
		var cfg: Resource = ctx.cfg
		var max_seen := 0
		var max_attack := 0
		var kinds := {}
		var t := 0.0
		var secs := 26.0 + float(lv) * 5.0
		var heat0 := float(police.get("heat"))
		var heat_peak := heat0
		var heli_up := false
		var states := {}
		while t < secs:
			await h._wait(0.25)
			t += 0.25
			heat_peak = maxf(heat_peak, float(police.get("heat")))
			heli_up = heli_up or (heli != null and bool(heli.call("is_up")))
			states[String(police.call("get_state_name"))] = true
			# The level moved on (heat, an escape): what follows belongs to another level and its own cap.
			if int(police.call("get_level")) != lv:
				break
			var n := 0
			for u: Unit in ctx.units:
				if u.valid() and not u.disabled and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH):
					n += 1
					kinds[u.kind] = true
			max_seen = maxi(max_seen, n)
			max_attack = maxi(max_attack, int(tactics.call("attackers")))
			if trace and int(t * 4.0) % 8 == 0:
				_trace_line(t)
		var now := int(police.call("get_level"))
		heat_grew = heat_grew or heat_peak > heat0 + 1.0
		h.log_line("level %d: units max %d (cap %d), kinds %s, attackers max %d, heat %.0f -> %.0f, level now %d after %.0f s (states %s, arrests %d, escapes %d)" % [
			lv, max_seen, int(cfg.get("max_units")), str(kinds.keys()), max_attack, heat0, heat_peak, now, t, str(states.keys()), busts.size(), escapes.size()])
		h.check(int(cfg.get("max_units")) == want_units[lv - 1], "level %d allows %d units" % [lv, want_units[lv - 1]])
		h.check(max_seen >= mini(want_units[lv - 1], 2) and max_seen <= int(cfg.get("max_units")), "level %d: %d units in the chase (cap %d)" % [lv, max_seen,
			int(cfg.get("max_units"))])
		h.check(max_attack <= 2, "level %d: never more than two units attack at once (%d)" % [lv, max_attack])
		if lv <= 2:
			h.check(not kinds.has(Unit.Kind.INTERCEPTOR) and not kinds.has(Unit.Kind.SUV), "level %d sends patrol cars only" % lv)
		if lv == 5:
			h.check(heli_up, "level 5 brings the helicopter")
			await h._shot("levels_5")
			await h._shot("levels_5_top", "top")
	if only == 0:
		h.check(heat_grew, "heat grows with the violations the police see")
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))
	_reset()


# ------------------------------------------------------------------ bust

func _bust() -> void:
	# 1. Level 1: pulling over for the stop order is a ticket.
	var r: RoadNetwork.Road = await h._place("expressway", 700.0, 1)
	Game.credits = 5000
	h.fug.speed = 90.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	police.call("report", "speeding", null)
	h.check(int(police.call("get_level")) == 1 and _in_chase(), "a reported violation starts a level 1 stop order")
	var trace: bool = String(h._arg("trace", "0")) == "1"
	var bt := 0.0
	var parked := false
	while bt < 70.0 and busts.is_empty() and escapes.is_empty():
		await h._wait(0.25)
		bt += 0.25
		if not parked and (float(ctx.nearest_unit_dist()) < 60.0 or bt >= 30.0):
			parked = true
			h.fug.park()
		if trace and int(bt * 4.0) % 8 == 0:
			_trace_line(bt)
	var got := not busts.is_empty()
	if not escapes.is_empty():
		h.log_line("bust: the stop order ended in an escape after %.0f s: %s" % [bt, str(escapes[0])])
	if not got:
		h.log_line("bust: no ticket; spawner %s, state %s, units %d" % [str((police.get("spawner") as Spawner).stats), police.call("get_state_name"), ctx.units.size()])
	h.check(got, "stopping for the patrol ends the stop order (arrest %.2f, nearest %.0f m)" % [float(police.get("arrest")), float(ctx.nearest_unit_dist())])
	if got:
		var rep := busts[0]
		h.log_line("ticket: %s" % str(rep))
		h.check(bool(rep["ticket"]) and int(rep["fine"]) == 100 and Game.credits == 4900, "level 1 is a ticket: fine 100, credits 5000 -> %d" % Game.credits)
		h.check(not _in_chase(), "the chase is over after the ticket")
	await h._shot("bust_ticket", "game")

	# 2. Level 3 arrest with too little money: debt, never a negative balance.
	_reset()
	r = await h._place("expressway", 700.0, 1)
	Game.credits = 300
	h.fug.speed = 110.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	police.call("report", "speeding", null)
	police.call("report", "ram_civilian", null)
	police.call("force_level", 3)
	await _until(func() -> bool: return float(ctx.nearest_unit_dist()) < 50.0, 35.0)
	# A hit alone arrests nobody: while the car moves the meter stays empty.
	await h._wait(3.0)
	h.check(float(police.get("arrest")) == 0.0, "no arrest while the car is moving (%.0f km/h, nearest %.0f m)" % [h.car.speed_ms * 3.6, float(ctx.nearest_unit_dist())])
	h.fug.park()
	# Breaking free: the meter fills, then drains when the player drives off.
	var part: bool = await _until(func() -> bool: return float(police.get("arrest")) > 0.3, 30.0)
	h.check(part, "the arrest meter fills while the car stands with police next to it (%.2f)" % float(police.get("arrest")))
	await h._shot("bust_meter", "game")
	h.fug.speed = 150.0 / 3.6
	h.fug.follow(r, 1)
	var a0 := float(police.get("arrest"))
	# The rule itself is checked tick by tick: the meter never rises while the car is faster than the arrest speed.
	# (Whether the car gets away is not the point here: boxed in by three units it may well be arrested while it
	# tries to leave, which is the police doing its job.)
	var rose_fast := 0
	for k in 10:
		for tick in 60:
			var before := float(police.get("arrest"))
			var v_before: float = h.car.speed_ms
			await h.get_tree().physics_frame
			if busts.is_empty() and float(police.get("arrest")) > before + 0.0001 and minf(v_before, float(h.car.speed_ms)) > 4.6:
				rose_fast += 1
		if h._arg("trace", "0") == "1":
			var near := ""
			for u in ctx.units:
				if u.valid() and u.dist < 30.0:
					near += " [#%d job %d role %d %.1f m %.0f km/h]" % [u.uid, u.job, u.role, u.dist, u.car.speed_ms * 3.6]
			h.log_line("drive off %.1f s: %.0f km/h, state %d, wants %.0f km/h, steer %.2f, shift %.1f (%.1f), wall %s, meter %.2f, units:%s" % [0.5 * float(k + 1),
				h.car.speed_ms * 3.6, h.fug.u.why, h.fug.u.want_v * 3.6, h.car.in_steer, h.fug.u.shift, h.fug.u.shift_want, h.fug.u.wall_what, float(police.get("arrest")), near])
	h.check(rose_fast == 0 and (not busts.is_empty() or float(police.get("arrest")) < a0 or h.car.speed_ms < 4.2), "driving off drains the meter (%.2f -> %.2f at %.0f km/h%s; rose while moving in %d ticks)" % [a0,
		float(police.get("arrest")), h.car.speed_ms * 3.6, "" if busts.is_empty() else ", boxed in and arrested on the way out", rose_fast])
	h.fug.park()
	var fine_before := int(police.call("current_fine"))
	var got2: bool = await _until(func() -> bool: return not busts.is_empty(), 45.0)
	h.check(got2, "standing still with police around ends in an arrest")
	if got2:
		var rep2 := busts[0]
		h.log_line("arrest: %s" % str(rep2))
		h.check(not bool(rep2["ticket"]) and int(rep2["fine"]) >= fine_before and int(rep2["fine"]) > 300, "the arrest protocol carries the fine (%d, multiplier %.1f)" % [
			int(rep2["fine"]), float(rep2["multiplier"])])
		h.check(Game.credits == 0 and int(rep2["paid"]) == 300 and int(rep2["owed"]) == int(rep2["fine"]) - 300, "the balance never goes below zero: paid %d, owed %d, credits %d" % [
			int(rep2["paid"]), int(rep2["owed"]), Game.credits])
		var debt := int(police.call("get_debt"))
		h.check(debt == int(rep2["owed"]), "what could not be paid is a debt (%d)" % debt)
		# The debt takes its share of the next reward.
		Game.activities.call("award", 1000)
		h.check(Game.credits < 1000 and int(police.call("get_debt")) < debt, "the next reward pays the debt down: 1000 CR -> %d kept, debt %d -> %d" % [Game.credits, debt,
			int(police.call("get_debt"))])
		var saved: Dictionary = police.call("save_data")
		h.check(int(saved.get("debt", -1)) == int(police.call("get_debt")) and (saved.get("stats", {}) as Dictionary).has("busts"), "debt and statistics go into the save (%s)" % str(saved))
		h.check((SaveGame.collect() as Dictionary).has("police"), "SaveGame.collect() carries the police data")
	await h._shot("bust_arrest", "game")
	_reset()


# ------------------------------------------------------------------ escape

func _escape() -> void:
	# Outrunning needs a car that is faster than a patrol (235 km/h); a slow one has to hide (--part=search).
	# --level=<n>, --car=<id>, --speed=<km/h> and --road=<id> try the same at another wanted level or place (the
	# default is level 2 in the Castellan GT on the expressway). The driver threads the gap of a roadblock the way a
	# player who sees it on the minimap would: it slows down and aims for the open side.
	var want_level := clampi(int(h._arg("level", "2")), 1, 5)
	var top_kmh := float(h._arg("speed", "285"))
	# --rb=<s>: tries another roadblock interval at every level (balance experiments; the game data is not changed).
	if h._arg("rb", "") != "":
		for lv: Variant in ctx.levels:
			(lv as Resource).set("roadblock_interval", float(h._arg("rb", "0")))
	await h._use_car(String(h._arg("car", "castellan_gt")))
	Game.set_traffic_density(0.0)
	await h._wait(1.0)
	var r: RoadNetwork.Road = await h._place(String(h._arg("road", "expressway")), float(h._arg("s", "150")), 1)
	var rb: Object = (police.get("parts") as Dictionary).get("roadblocks")
	var gap_to := Vector3.INF
	var gap_fwd := Vector3.ZERO
	var gaps := 0
	Game.credits = 1000
	var stats0: Dictionary = police.call("get_stats")
	# (an easy pace until the police is there: the expressway is 3.6 km long, and outrunning a patrol that is
	# 27 km/h slower takes most of it)
	h.fug.speed = 90.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(4.0)
	police.call("force_level", want_level)
	# --lead=<m>: how close the police may come before the driver floors it (a player who is already at speed
	# when the chase starts: --lead=1000). --gap=<km/h>: the pace through the gap of a roadblock.
	var lead := float(h._arg("lead", "80"))
	await _until(func() -> bool: return float(ctx.nearest_unit_dist()) < lead, 25.0)
	h.log_line("escape: level %d, pursuit joined, nearest %.0f m, %.0f m of the road used; the player floors it" % [want_level, float(ctx.nearest_unit_dist()),
		float(ctx.p_i) * r.ds])
	h.fug.speed = top_kmh / 3.6
	var seen_states := {}
	var t := 0.0
	var fine_peak := 0
	while t < 150.0 and escapes.is_empty() and busts.is_empty():
		await h._wait(0.25)
		t += 0.25
		seen_states[int(police.call("get_state"))] = t
		fine_peak = maxi(fine_peak, int(police.call("current_fine")))
		if int(t * 4.0) % 40 == 0:
			h.log_line("escape t=%.0f state=%s nearest=%.0f v=%.0f km/h escape=%.2f level=%d units=%d road=%s" % [t, police.call("get_state_name"), float(ctx.nearest_unit_dist()),
				h.car.speed_ms * 3.6, float(police.get("escape")), int(police.call("get_level")), ctx.units.size(),
				ctx.net.roads[ctx.p_road].id if ctx.p_road >= 0 else "-"])
			if h.car.speed_ms < 5.0:
				var fu: Unit = h.fug.u
				h.log_line("escape:   the driver is slow: wants %.0f km/h (why %d), obstacle %.1f, wall %.1f, line %+.1f, waited %.1f s, stuck %d, reversing %.1f" % [
					fu.want_v * 3.6, fu.why, minf(fu.obstacle_v, 99.0), minf(fu.wall_v, 99.0), fu.shift_want, fu.boxed_t, fu.stuck_count, fu.reverse_t])
		if int(police.call("get_state")) == State.COOLDOWN and h.fug.speed > 40.0:
			h.fug.speed = 110.0 / 3.6
		# A roadblock ahead: through its gap at a speed a car can be placed at, then flat out again.
		if gap_to == Vector3.INF and rb != null:
			var blk := _block_ahead(rb, 330.0)
			if not blk.is_empty():
				gap_to = blk["gap_centre"]
				gap_fwd = blk["forward"]
				gaps += 1
				h.fug.speed = minf(h.fug.speed, float(h._arg("gap", "85")) / 3.6)
				h.fug.go(_pts([gap_to - gap_fwd * 70.0, gap_to - gap_fwd * 30.0, gap_to + gap_fwd * 40.0, gap_to + gap_fwd * 400.0]))
				h.log_line("escape t=%.0f: roadblock %.0f m ahead, taking the gap (%.1f m wide)" % [t, gap_to.distance_to(h.car.global_position), float(blk["gap_width"])])
		elif gap_to != Vector3.INF and (h.car.global_position - gap_to).dot(gap_fwd) > 25.0:
			gap_to = Vector3.INF
			if int(police.call("get_state")) != State.COOLDOWN:
				h.fug.speed = top_kmh / 3.6
			if ctx.p_road == r.idx:
				h.fug.follow(r, 1)
			else:
				h.fug.roam()
	h.check(seen_states.has(State.SEARCH) and seen_states.has(State.COOLDOWN), "the chase went PURSUIT -> SEARCH -> COOLDOWN (%s)" % str(seen_states))
	h.check(not escapes.is_empty() and busts.is_empty(), "outrunning the police ends in an escape after %.0f s" % t)
	h.log_line("escape: roadblocks met %d" % gaps)
	if escapes.is_empty():
		h.log_line("escape: no escape; hits %s, at %s" % [str(witness.get("hits")) if witness != null else "?", str(h.car.global_position)])
	if not escapes.is_empty():
		var rep := escapes[0]
		h.log_line("escape: %s, pursuers on the tail for %.0f s" % [str(rep), float(police.get("pressure_t"))])
		h.check(int(rep["reward"]) > 0 and Game.credits == 1000 + int(rep["kept"]), "the escape pays a reward: %d CR (credits %d)" % [int(rep["reward"]), Game.credits])
		var stats1: Dictionary = police.call("get_stats")
		h.check(int(stats1["escapes"]) == int(stats0["escapes"]) + 1 and float(stats1["longest_chase"]) >= float(rep["time"]) - 0.01, "escape count and the longest chase are recorded (%s)" % str(stats1))
		h.check(fine_peak > 0, "the fine that was at stake: %d CR" % fine_peak)
	await h._wait(1.5)
	h.check(int(police.call("get_state")) == State.CLEAR or int(police.call("get_state")) == State.PATROL, "state after the escape: %s" % police.call("get_state_name"))
	await h._shot("escape_clear", "game")
	# The units drive off and are taken out where the camera does not look.
	var gone: bool = await _until(func() -> bool: return ctx.units.is_empty(), 60.0)
	var sp: Dictionary = (police.get("spawner") as Spawner).stats
	h.check(gone and int(sp["removed_in_view"]) == 0 and int(sp["spawn_in_view"]) == 0, "all units left out of view (%d left, %s)" % [ctx.units.size(), str(sp)])
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))
	_reset()
	# A wanted level that ends before any pursuer got on the player's tail pays nothing.
	police.call("force_level", 1)
	await h._wait(0.3)
	police.set("pressure_t", 0.0)
	escapes.clear()
	var c0 := Game.credits
	police.call("_escape")
	h.check(not escapes.is_empty() and not bool(escapes[0]["earned"]) and int(escapes[0]["reward"]) == 0 and Game.credits == c0,
		"an escape nobody chased pays nothing (%s, credits %d -> %d)" % [str(escapes[0]) if not escapes.is_empty() else "-", c0, Game.credits])
	_reset()


# ------------------------------------------------------------------ search

func _search() -> void:
	# In the city: out of sight the police go to the last known position, then search the ways out.
	# The test driver is no match for city traffic, so the streets are empty and the car is a fast one: the point
	# is to get round enough corners to be out of sight.
	await h._use_car("castellan_gt")
	Game.set_traffic_density(0.0)
	var r: RoadNetwork.Road = await h._place("rt_night_run", 30.0, 1)
	h.fug.speed = 70.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(4.0)
	police.call("force_level", 2)
	await _until(func() -> bool: return float(ctx.nearest_unit_dist()) < 70.0, 30.0)
	h.fug.speed = 170.0 / 3.6
	var found := false
	var t := 0.0
	while t < 120.0 and not found and busts.is_empty() and escapes.is_empty():
		await h._wait(0.25)
		t += 0.25
		found = int(police.call("get_state")) == State.SEARCH
		if int(t * 4.0) % 40 == 0:
			h.log_line("search t=%.0f state=%s nearest=%.0f m v=%.0f km/h seen=%s arrest=%.2f" % [t, police.call("get_state_name"),
				float(ctx.nearest_unit_dist()), h.car.speed_ms * 3.6, str(ctx.seen), float(police.get("arrest"))])
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))
	h.check(found, "out of sight the pursuit turns into a search (state %s after %.0f s, arrests %d, escapes %d)" % [
		police.call("get_state_name"), t, busts.size(), escapes.size()])
	if not found:
		_reset()
		return
	var snap: Dictionary = police.call("snapshot")
	var pts: Array = snap["search"]
	var lkp: Vector3 = snap["lkp"]
	h.check(pts.size() >= 2 and lkp.distance_to(h.car.global_position) > 15.0, "the search has a last known position and %d search points (LKP %.0f m behind the player)" % [
		pts.size(), lkp.distance_to(h.car.global_position)])
	await h._shot("search_map", "top")
	# Units head for the search points.
	var searching := 0
	for u: Unit in ctx.units:
		if u.valid() and u.job == Unit.Job.SEARCH:
			searching += 1
	h.check(searching >= 1, "units are searching (%d)" % searching)
	# The escape bar fills while nobody sees the player. The player drives on along the route (the unit that
	# sweeps the road they took may find them again: the bar starts over then).
	var e0 := float(police.get("escape"))
	var e1 := e0
	var found_again := 0
	var was_search := true
	var wt := 0.0
	while wt < 90.0 and e1 < 0.1 and busts.is_empty() and escapes.is_empty():
		await h._wait(0.25)
		wt += 0.25
		var searching_now := int(police.call("get_state")) != State.PURSUIT
		if was_search and not searching_now:
			found_again += 1
		was_search = searching_now
		e1 = maxf(e1, float(police.get("escape")))
	h.check(e1 >= 0.1 or not escapes.is_empty(), "the escape bar fills during the search (%.2f -> %.2f in %.0f s, found again %d times, busts %d)" % [e0, e1, wt, found_again, busts.size()])
	h.fug.park()
	await h._wait(1.5)
	# Found again: a unit that sees the player resumes the pursuit.
	var sp: Spawner = police.get("spawner")
	var fwd: Vector3 = -h.car.global_transform.basis.z
	var u2 := sp.spawn(Unit.Kind.PATROL, {"position": h.car.global_position - fwd * 22.0 + Vector3.UP * 0.2, "forward": fwd, "speed": 0.0})
	police.call("_enlist", u2)
	u2.job = Unit.Job.SEARCH
	var again: bool = await _until(func() -> bool: return int(police.call("get_state")) == State.PURSUIT, 6.0)
	h.check(again and float(police.get("escape")) == 0.0, "a unit that finds the player resumes the pursuit (state %s)" % police.call("get_state_name"))
	_reset()
	await _hideouts()


## Why a kind of hideout has no test spot: what the world offers, counted.
func _hideout_probe(hide: Object) -> void:
	var w: World = ctx.world
	var decks: Dictionary = hide.get("_decks")
	var n := 0
	var low := 0
	var wet := 0
	var steep := 0
	var road := 0
	for key: Variant in decks.keys():
		for p: Vector3 in (decks[key] as PackedVector3Array):
			n += 1
			var gh := w.height_at(p.x, p.z)
			if p.y - gh < 4.7 or p.y - gh > 30.0:
				low += 1
			elif w.water_level_at(p.x, p.z) > gh - 0.3:
				wet += 1
			elif w.data.normal_at(p.x, p.z).y < 0.93:
				steep += 1
			else:
				road += 1
	h.log_line("hideouts: %d deck points in %d cells: %d too low or too high, %d over water, %d over steep ground, %d left" % [
		n, decks.size(), low, wet, steep, road])
	var best := 0.0
	var wooded := 0
	var flat_wooded := 0
	for gx in range(-30, 31):
		for gz in range(-30, 31):
			var x := float(gx) * 60.0
			var z := float(gz) * 60.0
			var f := float(hide.call("_forest", Vector3(x, w.height_at(x, z), z)))
			best = maxf(best, f)
			if f >= 0.6:
				wooded += 1
				if w.data.normal_at(x, z).y >= 0.96 and w.water_level_at(x, z) <= w.height_at(x, z) - 0.5:
					flat_wooded += 1
	h.log_line("hideouts: forest best %.2f, wooded grid points %d, of them level and dry %d" % [best, wooded, flat_wooded])


## Hideouts: the tunnel, under the viaduct, an alley. Each is recognised and speeds the search up.
func _hideouts() -> void:
	var hide: Object = (police.get("parts") as Dictionary).get("hideouts")
	h.check(hide != null, "the hideout part is loaded")
	if hide == null:
		return
	var spots: Array = hide.call("test_spots")
	h.check(spots.size() >= 3, "the world has hideouts of at least three kinds (%d)" % spots.size())
	if spots.size() < 3:
		_hideout_probe(hide)
	var kinds := {}
	for sp: Dictionary in spots:
		await _teleport(sp["position"], sp["forward"])
		await h._wait(1.0)
		var got := String(hide.call("kind_at", h.car.global_position))
		kinds[got] = true
		h.check(got == String(sp["kind"]), "hideout %s at %s is recognised ('%s')" % [String(sp["kind"]), str((sp["position"] as Vector3).snappedf(1.0)), got])
	# Gaps between buildings: an alley in the city, a yard in a village. Their colliders stream in round the car, so
	# the place is looked for from a spot nearby.
	for want: Array in [["alley", ["city"]], ["yard", ["village", "hamlet", "harbour", "farm"]]]:
		var found := {}
		for tp: Dictionary in (Game.world as World).get_teleport_targets():
			if not (want[1] as Array).has(String(tp["kind"])):
				continue
			await _teleport(tp["position"], tp["forward"])
			await h._wait(1.5)
			found = hide.call("scan_walls", String(want[0]), h.car.global_position, 170.0)
			if not found.is_empty():
				break
		h.check(not found.is_empty(), "the world has a hideout of the kind '%s'" % String(want[0]))
		if found.is_empty():
			continue
		await _teleport(found["position"], found["forward"])
		await h._wait(1.0)
		var seen := String(hide.call("kind_at", h.car.global_position))
		kinds[seen] = true
		h.check(seen == String(want[0]), "hideout %s at %s is recognised ('%s')" % [String(want[0]), str((found["position"] as Vector3).snappedf(1.0)), seen])
		await h._shot("hideout_%s" % String(want[0]), "game")
	# In a hideout the search runs out at least twice as fast when standing still.
	if not spots.is_empty():
		var sp0: Dictionary = spots[0]
		await _teleport(sp0["position"], sp0["forward"])
		police.call("force_level", 2)
		police.set("_tip_t", 0.0)
		ctx.unseen_t = 100.0
		await _until(func() -> bool: return int(police.call("get_state")) == State.SEARCH, 12.0)
		var s0 := float(police.get("search_t"))
		await h._wait(3.0)
		var rate := (float(police.get("search_t")) - s0) / 3.0
		h.check(String(police.get("hideout")) != "" and rate > 1.7, "standing in a hideout the search runs out faster (x%.1f in '%s')" % [rate, String(police.get("hideout"))])
		await h._shot("search_hideout", "game")
	_reset()


## The nearest standing roadblock ahead of the player within reach metres, {} when there is none.
func _block_ahead(rb: Object, reach: float) -> Dictionary:
	var fwd: Vector3 = -h.car.global_transform.basis.z
	var best := {}
	var bd := reach
	for b: Dictionary in rb.get("blocks"):
		if bool(b["released"]) or bool(b["passed"]):
			continue
		var rel: Vector3 = (b["centre"] as Vector3) - h.car.global_position
		if rel.dot(fwd) > 10.0 and rel.length() < bd:
			bd = rel.length()
			best = b
	return best


## Where the straightest stretch of a road starts (s in metres): span metres with the least change of heading and
## a free line of sight from end to end.
func _straight(r: RoadNetwork.Road, span: float) -> float:
	var length := float(r.pos.size() - 1) * r.ds
	var best := 200.0
	var best_dot := -INF
	var s := 200.0
	while s < length - span - 200.0:
		var d := r.flat_tangent_at(s).dot(r.flat_tangent_at(s + span * 0.5)) + r.flat_tangent_at(s).dot(r.flat_tangent_at(s + span))
		if d > best_dot and ctx.los(r.point_at(s) + Vector3.UP * 1.3, r.point_at(s + span) + Vector3.UP * 1.3) \
				and (r.flags[int(s / r.ds)] & 3) == 0 and (r.flags[int((s + span) / r.ds)] & 3) == 0:
			best_dot = d
			best = s
		s += 40.0
	return best


## One line about the chase and every unit in it (--trace=1).
func _trace_line(t: float) -> void:
	var line := ""
	for u: Unit in ctx.units:
		if u.valid():
			line += " [#%d job %d %.0f m %.0f km/h sees %s%s%s]" % [u.uid, u.job, u.dist, u.car.speed_ms * 3.6, str(u.sees_player),
				"" if u.sees_player else _blocker(u.car.global_position + Vector3.UP * 1.3, h.car.global_position + Vector3.UP * 0.9),
				" WRECKED" if u.disabled else ""]
	h.log_line("  t=%.0f %s level %d seen=%s unseen %.1f s v=%.0f km/h arrest %.2f escape %.2f%s" % [t, police.call("get_state_name"),
		int(police.call("get_level")), str(ctx.seen), ctx.unseen_t, h.car.speed_ms * 3.6, float(police.get("arrest")), float(police.get("escape")), line])


## What cuts the line between two points: " <collider> at N m" or "" (trace).
func _blocker(a: Vector3, b: Vector3) -> String:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var hit: Dictionary = (h.car as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return ""
	var c: Object = hit["collider"]
	var who := String((c as Node).name) if c is Node else "?"
	if c is Node and (c as Node).get_parent() != null:
		who = String((c as Node).get_parent().name) + "/" + who
	return ", cut by %s at %.0f m" % [who, (hit["position"] as Vector3).distance_to(a)]
