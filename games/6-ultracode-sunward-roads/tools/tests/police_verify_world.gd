extends RefCounted
## Police checks against the rest of the world, run by tools/tests/police_verify.gd:
##   peds     people never get colliders, driving through them is no violation, they run from police cars too
##   traffic  civilian traffic makes room for light bars and stops short of a roadblock
##   soak     chases one after another on a roaming flight for 15 minutes (--secs=)
##   perf     frame rate of the same drive without police, with patrols only and with a level 5 chase
##            (--where=open|city, --secs= per leg)
##   rails    a far patrol is carried along its lane and is a full car again 165 m from the player; a parked
##            post is a frozen body until the player comes near
##   cost     what ambient units cost with the player parked (same view): legs without units, with a parked post,
##            with two cruising patrols, three rounds; frame, physics and process time per leg

const Unit := preload("res://scripts/police/police_unit.gd")
const Shapes := preload("res://scripts/police/police_hud_shapes.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")
const Spawner := preload("res://scripts/police/police_spawner.gd")
const State := Ctx.State

const PERF := {
	"open": {"road": "ring", "s": 400.0, "speed": 105.0, "avg": 90.0, "p5": 60.0},
	"city": {"road": "rt_night_run", "s": 30.0, "speed": 55.0, "avg": 70.0, "p5": 50.0},
}

var h: Node
var police: Node
var ctx: Ctx
var net: RoadNetwork
var parts: Dictionary
var viol: Array[String] = []
var ends: Array[String] = []


func run(harness: Node, part: String) -> void:
	h = harness
	police = h.police
	ctx = h.ctx
	net = h.net
	parts = police.get("parts")
	police.connect("violation", func(id: String, _title: String, _fine: int) -> void: viol.append(id))
	police.connect("busted", func(_rep: Dictionary) -> void: ends.append("bust"))
	police.connect("escaped", func(_rep: Dictionary) -> void: ends.append("escape"))
	match part:
		"peds":
			await _peds()
		"traffic":
			await _traffic()
		"soak":
			await _soak()
		"perf":
			await _perf()
		"cost":
			await _cost()
		"rails":
			await _rails()


func _reset() -> void:
	h.fug.stop()
	police.call("clear", true)
	police.set("grace_t", 0.0)
	police.set("heat", 0.0)
	viol.clear()
	ends.clear()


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


func _pts(list: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p: Vector3 in list:
		out.append(p)
	return out


## Physics bodies and areas below a node.
func _bodies(n: Node) -> int:
	var count := 1 if n is CollisionObject3D else 0
	for c in n.get_children():
		count += _bodies(c)
	return count


# ------------------------------------------------------------------ peds

func _peds() -> void:
	var peds: Node = Game.pedestrians
	h.check(peds != null, "peds: the pedestrians are there")
	if peds == null:
		return
	_reset()
	Game.set_pedestrian_density(1.0)
	var r: RoadNetwork.Road = await h._place("rt_night_run", 30.0, 1)
	await h._wait(8.0)
	var out := int(peds.call("active_count"))
	h.check(out > 0, "peds: people are out in the city (%d)" % out)
	h.check(_bodies(peds) == 0, "peds: no collider anywhere under the pedestrians")
	# 1. Straight through a person, a patrol right behind watching.
	var car: CarController = h.car
	var fwd := -car.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var at := car.global_position + fwd * 34.0
	at.y = (Game.world as World).height_at(at.x, at.z)
	var yaw := atan2(-fwd.x, -fwd.z)
	var person: Variant = peds.call("spawn_test", 0, at, yaw + PI * 0.5)
	h.check(person != null, "peds: a test person stands in the road ahead")
	var sp: Spawner = police.get("spawner")
	var post := sp.spawn(Unit.Kind.PATROL, {"position": car.global_position - fwd * 16.0, "forward": fwd, "speed": 0.0})
	post.job = Unit.Job.POST
	post.lawful = true
	post.car.in_brake = 0.3
	post.car.in_handbrake = 1.0
	var hits := [0]
	var on_impact := func(_strength: float, _at: Vector3) -> void: hits[0] += 1
	car.impact.connect(on_impact)
	var damage := car.damage
	var credits := Game.credits
	h.fug.speed = 44.0 / 3.6
	h.fug.go(_pts([at + fwd * 30.0]))
	await _until(func() -> bool: return h.fug.finished or (car.global_position - at).dot(fwd) > 12.0, 14.0)
	var passed := (car.global_position - at).dot(fwd) > 4.0
	h.check(passed, "peds: the car drove through the place where the person stood (%.0f km/h)" % (car.speed_ms * 3.6))
	h.check(hits[0] == 0 and is_equal_approx(car.damage, damage), "peds: no collision and no damage from a person (%d hits)" % hits[0])
	# A red light crossed on the way is a violation of its own (the same patrol saw it), nothing to do with the person.
	var about: Array = []
	for id: String in viol:
		if id != "red_light":
			about.append(id)
	var lights := viol.size() > about.size()
	h.check(about.is_empty() and Game.credits == credits and (lights or not _in_chase()),
		"peds: no violation, no wanted level, no fine for a person (%s)" % str(viol))
	h.check(_bodies(peds) == 0, "peds: still no collider under the pedestrians")
	car.impact.disconnect(on_impact)
	# 2. A chase through the city: people run from the police cars as they do from the player, nobody gets a body.
	_reset()
	r = await h._place("rt_night_run", 30.0, 1)
	await h._wait(2.0)
	var flee0 := int((peds.call("get_stats") as Dictionary)["flee_events"])
	h.fug.speed = 62.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	police.call("force_level", 3)
	var t := 0.0
	var max_units := 0
	var bodies := 0
	while t < 70.0 and ends.is_empty():
		await h._wait(0.5)
		t += 0.5
		max_units = maxi(max_units, ctx.chasers().size())
		bodies = maxi(bodies, _bodies(peds))
		if absf(t - 35.0) < 0.26:
			await h._shot("peds_chase")
	var flee := int((peds.call("get_stats") as Dictionary)["flee_events"]) - flee0
	h.check(max_units >= 2, "peds: a level 3 chase ran through the city (%d units, %.0f s, %s)" % [max_units, t, str(ends)])
	h.check(bodies == 0, "peds: no collider under the pedestrians during the chase")
	h.check(flee > 0, "peds: people got out of the way of the cars (%d times)" % flee)
	for id in viol:
		h.check(not id.contains("ped") and not id.contains("person") and not id.contains("people"), "peds: violation '%s' is not about people" % id)
	Game.set_pedestrian_density(0.6)
	_reset()


# ------------------------------------------------------------------ traffic

func _traffic() -> void:
	var traffic: Node = Game.traffic
	h.check(traffic != null, "traffic: the traffic is there")
	if traffic == null:
		return
	_reset()
	Game.set_traffic_density(1.0)
	# 1. Light bars: on the expressway the traffic makes room for the pursuit.
	var r: RoadNetwork.Road = await h._place("expressway", 150.0, 1)
	await h._wait(8.0)
	var y0 := int(traffic.get("yield_ticks"))
	h.fug.speed = 115.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	police.call("force_level", 3)
	var t := 0.0
	var max_em := 0
	while t < 60.0 and ends.is_empty():
		await h._wait(0.5)
		t += 0.5
		max_em = maxi(max_em, (traffic.get("emergencies") as Array).size())
		if absf(t - 30.0) < 0.26:
			await h._shot("traffic_yield")
	var yields := int(traffic.get("yield_ticks")) - y0
	h.check(max_em >= 1, "traffic: the traffic knows about the cars with light bars (%d at once)" % max_em)
	h.check(yields > 0, "traffic: vehicles made room for the pursuit (%d planning ticks)" % yields)
	# 2. A roadblock closes the road: traffic stops short of it instead of driving through.
	if parts.has("roadblocks"):
		var rb: Object = parts["roadblocks"]
		var placed: bool = await _until(func() -> bool:
			if (rb.get("blocks") as Array).is_empty() and bool(police.call("in_chase")):
				rb.call("order")
			return not (rb.get("blocks") as Array).is_empty(), 40.0)
		h.check(placed, "traffic: a roadblock stands (%s)" % str(ends))
		if placed:
			await h._wait(1.0)
			var cl: Array = traffic.get("closures")
			h.check(not cl.is_empty(), "traffic: the traffic knows the closed stretch (%d)" % cl.size())
			# No kinematic vehicle may be inside the closed stretch while it stands.
			var inside := 0
			var checks := 0
			var tt := 0.0
			while tt < 12.0 and not (rb.get("blocks") as Array).is_empty():
				await h._wait(0.25)
				tt += 0.25
				for c: Dictionary in traffic.get("closures"):
					var cp: Vector3 = c["position"]
					var cf: Vector3 = c["forward"]
					for o: Dictionary in traffic.call("obstacles_near", cp, 30.0):
						var rel: Vector3 = (o["position"] as Vector3) - cp
						var along := rel.dot(cf)
						var side := rel.dot(cf.cross(Vector3.UP))
						checks += 1
						if absf(along) < float(c["half_len"]) - 1.0 and absf(side) < float(c["half_width"]) and float(o["speed"]) > 3.0:
							inside += 1
			h.check(inside == 0, "traffic: no vehicle drove through the roadblock (%d of %d samples inside)" % [inside, checks])
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))
	_reset()


# ------------------------------------------------------------------ frame times

class Frames:
	var ms: Array[float] = []
	var last: int = 0

	func begin() -> void:
		ms.clear()
		last = Time.get_ticks_usec()

	func frame() -> void:
		var now := Time.get_ticks_usec()
		ms.append(float(now - last) / 1000.0)
		last = now

	func stats() -> Dictionary:
		if ms.is_empty():
			return {"avg": 0.0, "p5": 0.0, "worst": 0.0, "over50": 0, "frames": 0}
		var s := ms.duplicate()
		s.sort()
		var sum := 0.0
		var over := 0
		for v: float in s:
			sum += v
			if v > 50.0:
				over += 1
		var n := s.size()
		return {"avg": 1000.0 * float(n) / sum, "p5": 1000.0 / s[mini(int(float(n) * 0.95), n - 1)], "worst": s[n - 1],
			"over50": over, "frames": n}


## Drives on for `secs` while every frame is timed; `each` runs twice a second.
func _timed(secs: float, each: Callable) -> Dictionary:
	var fr := Frames.new()
	var vp := h.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	fr.begin()
	var t := 0.0
	var next := 0.5
	var phys := 0.0
	var proc := 0.0
	var rcpu := 0.0
	var gpu := 0.0
	var draws := 0.0
	var ticks0 := Engine.get_physics_frames()
	while t < secs:
		await h.get_tree().process_frame
		fr.frame()
		t += fr.ms[fr.ms.size() - 1] / 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		rcpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		if t >= next:
			next += 0.5
			each.call(t)
	var st := fr.stats()
	var n := maxf(float(st["frames"]), 1.0)
	# Where the frame goes: physics is per frame here (tick time x ticks per frame).
	var tpf := float(Engine.get_physics_frames() - ticks0) / n
	st["parts"] = "frame %.2f ms = physics %.2f (tick %.2f x %.2f) + process %.2f + render cpu %.2f, gpu %.2f, draws %.0f" % [1000.0 / maxf(float(st["avg"]), 1.0),
		phys / n * tpf, phys / n, tpf, proc / n, rcpu / n, gpu / n, draws / n]
	return st


func _fmt(st: Dictionary) -> String:
	return "avg %.1f FPS, p5 %.1f, worst frame %.0f ms, frames over 50 ms: %d" % [float(st["avg"]), float(st["p5"]), float(st["worst"]),
		int(st["over50"])]


# ------------------------------------------------------------------ perf

func _perf() -> void:
	var where := String(h._arg("where", "open"))
	var sc: Dictionary = PERF.get(where, PERF["open"])
	var secs := float(h._arg("secs", "60"))
	var res: Dictionary = {}
	var legs := String(h._arg("legs", "off,patrols,chase")).split(",")
	for leg: String in legs:
		_reset()
		police.call("set_ambient", leg == "patrols")
		police.call("set_frequency", 0 if leg == "off" else 2)
		var r: RoadNetwork.Road = await h._place(String(sc["road"]), float(sc["s"]), 1)
		h.fug.speed = float(sc["speed"]) / 3.6
		h.fug.follow(r, 1)
		await h._wait(6.0)
		police.set("logic_ms_max", 0.0)
		var units := [0]
		# Diagnostic legs: chase_l4 (no helicopter), chase_nolights, chase_nofx, chase_novis, chase_nohud, chase_notraffic.
		var chase := leg.begins_with("chase")
		var lvl := 4 if leg == "chase_l4" else 5
		if leg == "chase_notraffic":
			Game.set_traffic_density(0.0)
		if leg == "chase_nohud" and Game.hud != null:
			Game.hud.visible = false
		var far := [0, 0, 0, 0, 0]
		var each := func(_t: float) -> void:
			units[0] = maxi(units[0], ctx.units.size())
			far[4] += 1
			for u in ctx.units:
				if u.valid():
					far[0 if u.dist < 150.0 else (1 if u.dist < 320.0 else 2)] += 1
					if u.car.freeze:
						far[3] += 1
			if chase:
				# The chase stays at its level for the whole leg, whatever happens to it.
				if not bool(police.call("in_chase")) or ctx.level < lvl:
					police.set("grace_t", 0.0)
					police.call("force_level", lvl)
				for u in ctx.units:
					if not u.valid():
						continue
					match leg:
						"chase_nolights":
							u.lights.process_mode = Node.PROCESS_MODE_DISABLED
							u.lights.visible = false
						"chase_nofx":
							var fx := u.car.get_node_or_null("CarEffects")
							if fx != null:
								fx.process_mode = Node.PROCESS_MODE_DISABLED
								if fx is Node3D:
									(fx as Node3D).visible = false
						"chase_novis":
							(u.car.get_node("Visual") as Node3D).visible = false
		if chase:
			police.call("force_level", lvl)
			await h._wait(14.0)
		var st: Dictionary = await _timed(secs, each)
		st["units"] = units[0]
		res[leg] = st
		h.log_line("perf %s %s: %s, units up to %d, police logic avg %.2f ms, max %.2f ms" % [where, leg, _fmt(st), units[0],
			float(police.get("logic_ms_avg")), float(police.get("logic_ms_max"))])
		h.log_line("perf %s %s: %s" % [where, leg, String(st["parts"])])
		var ns := maxf(float(far[4]), 1.0)
		h.log_line("perf %s %s: units on average %.1f within 150 m, %.1f up to 320 m, %.1f further; %.1f of them frozen; traffic %d cars" % [where, leg,
			float(far[0]) / ns, float(far[1]) / ns, float(far[2]) / ns, float(far[3]) / ns, int(Game.traffic.call("active_count")) if Game.traffic != null else 0])
		if leg == "chase":
			await h._shot("perf_%s" % where)
		if leg == "chase_notraffic":
			Game.set_traffic_density(float(h._arg("traffic", "0.6")))
		if leg == "chase_nohud" and Game.hud != null:
			Game.hud.visible = true
	police.call("set_ambient", false)
	if not (res.has("off") and res.has("patrols") and res.has("chase")):
		_reset()
		return
	var off: Dictionary = res["off"]
	var pat: Dictionary = res["patrols"]
	var ch: Dictionary = res["chase"]
	var loss := (1.0 - float(pat["avg"]) / maxf(float(off["avg"]), 1.0)) * 100.0
	h.check(loss <= 3.0, "perf %s: patrols without a chase cost %.1f %% of the frame rate (budget 3 %%)" % [where, loss])
	h.check(float(ch["avg"]) >= float(sc["avg"]) and float(ch["p5"]) >= float(sc["p5"]),
		"perf %s: level 5 chase %.1f FPS avg, p5 %.1f (budget %.0f / %.0f)" % [where, float(ch["avg"]), float(ch["p5"]), float(sc["avg"]), float(sc["p5"])])
	h.check(int(ch["over50"]) <= int(off["over50"]), "perf %s: the chase adds no frame over 50 ms (%d, without police %d)" % [where, int(ch["over50"]),
		int(off["over50"])])
	h.check(float(police.get("logic_ms_avg")) < 2.0, "perf %s: police logic %.2f ms per tick on average" % [where, float(police.get("logic_ms_avg"))])
	_reset()


# ------------------------------------------------------------------ rails

func _rails() -> void:
	_reset()
	police.call("set_ambient", false)
	Game.set_traffic_density(0.0)
	var r: RoadNetwork.Road = await h._place("ring", 400.0, 1)
	var sp: Spawner = police.get("spawner")
	var s := 400.0 + 300.0
	var u := sp.spawn(Unit.Kind.PATROL, {"position": r.surface_point(s, r.lane_offset(1)), "forward": r.flat_tangent_at(s), "speed": 12.0})
	u.job = Unit.Job.CRUISE
	u.lawful = true
	u.speed_cap = 11.0
	u.stop_at_goal = false
	# It keeps to the ring (a patrol that picks its own way may turn off where the test driver does not).
	u.goal = r.surface_point(s + 1100.0, r.lane_offset(1))
	u.set_lights(false)
	await h._wait(3.0)
	h.check(u.valid() and u.rails and u.car.freeze, "a patrol %.0f m away is carried along its lane, not simulated" % u.dist)
	var p0 := u.car.global_position
	await h._wait(4.0)
	var moved := u.car.global_position.distance_to(p0)
	var res := ctx.router.nearest(u.car.global_position, 30.0)
	h.check(moved > 20.0 and moved < 60.0 and not res.is_empty() and absf(float(res["lateral"])) < 6.0,
		"it keeps its pace on the road (%.0f m in 4 s, %.1f m from the centre line)" % [moved, float(res.get("lateral", 99.0))])
	# The player catches up.
	h.fug.speed = 150.0 / 3.6
	h.fug.follow(r, 1)
	var last := [""]
	var woke: bool = await _until(func() -> bool:
		if u.valid():
			last[0] = "%.0f m, job %d, age %.1f, rails %s, disabled %s, v %.1f, player %.0f km/h" % [u.dist, u.job, u.age, str(u.rails), str(u.disabled), u.rail_v, h.car.speed_ms * 3.6]
			if h._arg("trace", "") != "" and Engine.get_physics_frames() % 240 == 0:
				h.log_line("rails trace: %s; unit at %s road %d i %d goal %s; player at %s road %d" % [last[0], str(u.car.global_position.snappedf(1.0)), u.road_idx, u.road_i, str(u.goal.snappedf(1.0)), str(ctx.p_pos.snappedf(1.0)), ctx.p_road])
		return not u.valid() or not u.rails, 40.0)
	if not u.valid():
		h.log_line("rails: the unit is gone; last seen: %s; spawner %s" % [last[0], str(sp.stats)])
	var at := u.dist if u.valid() else -1.0
	var v0 := u.car.speed_ms if u.valid() else 0.0
	h.check(woke and u.valid() and not u.car.freeze and at > 80.0, "it is a full car again well before the player reaches it (%.0f m away, %.0f km/h)" % [at, v0 * 3.6])
	h.fug.speed = 60.0 / 3.6
	await h._wait(3.5)
	h.check(u.valid() and not u.disabled and u.car.speed_ms > 6.0 and absf(u.car.speed_ms - v0) < 5.0 and u.on_road and u.stuck_count == 0,
		"and drives on at its pace (%.0f km/h, on the road %s)" % [u.car.speed_ms * 3.6 if u.valid() else -1.0, str(u.on_road)])
	await h._shot("rails_woken")
	# A parked post.
	_reset()
	r = await h._place("ring", 400.0, 1)
	var ps := 400.0 + 230.0
	var post := sp.spawn(Unit.Kind.PATROL, {"position": r.surface_point(ps, r.width * 0.5 - 1.0), "forward": r.flat_tangent_at(ps), "speed": 0.0})
	post.job = Unit.Job.POST
	post.lawful = true
	post.set_lights(false)
	post.car.in_brake = 0.3
	post.car.in_handbrake = 1.0
	await h._wait(4.5)
	var y0 := post.car.global_position.y
	h.check(post.valid() and post.car.freeze, "a parked post %.0f m away is a frozen body" % post.dist)
	h.fug.speed = 70.0 / 3.6
	h.fug.follow(r, 1)
	woke = await _until(func() -> bool: return not post.valid() or not post.car.freeze, 30.0)
	h.check(woke and post.valid() and post.dist > 60.0 and post.dist < 100.0, "it is a rigid body again when the player comes near (%.0f m)" % post.dist)
	await h._wait(1.5)
	h.check(post.valid() and absf(post.car.global_position.y - y0) < 0.1 and post.car.speed_ms < 0.5, "and stands where it stood (height %+.2f m)" % (post.car.global_position.y - y0))
	await _boxed(sp)
	await _turn_round()
	_reset()
	Game.set_traffic_density(float(h._arg("traffic", "0.6")))


## Standing right behind a car that stands, with another standing in the oncoming lane a little further on (a
## queue; this is where the driver of the 15 minute run stood for good): the driver finds the way round.
func _boxed(sp: Spawner) -> void:
	_reset()
	var r: RoadNetwork.Road = await h._place("ring", 400.0, 1)
	# No report from a touch on the way round: the standing cars are to stay where they are.
	police.set("grace_t", 60.0)
	var lane := r.lane_offset(1)
	var stands: Array[Unit] = []
	for spot: Array in [[7.8, lane, 1.0], [30.0, -lane, -1.0]]:
		var s := 400.0 + float(spot[0])
		var w := sp.spawn(Unit.Kind.PATROL, {"position": r.surface_point(s, float(spot[1])), "forward": r.flat_tangent_at(s) * float(spot[2]), "speed": 0.0})
		w.job = Unit.Job.POST
		w.lawful = true
		w.hold = true
		w.set_lights(false)
		stands.append(w)
	await h._wait(1.0)
	var me: CarController = h.car
	var p0: Vector3 = me.global_position
	var fwd := r.flat_tangent_at(400.0)
	var gap: float = (stands[0].car.global_position - p0).dot(fwd) - stands[0].car.data.body_size.z * 0.5 - me.data.body_size.z * 0.5
	h.fug.speed = 60.0 / 3.6
	h.fug.follow(r, 1)
	var t := [0.0]
	var past: bool = await _until(func() -> bool:
		t[0] += 0.1
		if h._arg("trace", "") != "" and int(t[0] * 10.0) % 10 == 0:
			var fu: Unit = h.fug.u
			h.log_line("boxed %.0f s: %.1f m on, %.0f km/h, wants %.0f (why %d), line %+.1f, obstacle %.1f, waited %.1f s, stuck %d, reversing %.1f" % [t[0],
				(me.global_position - p0).dot(fwd), me.speed_ms * 3.6, fu.want_v * 3.6, fu.why, fu.shift_want, minf(fu.obstacle_v, 99.0), fu.boxed_t, fu.stuck_count, fu.reverse_t])
		return (me.global_position - p0).dot(fwd) > 45.0, 30.0)
	h.check(past, "a driver standing %.1f m behind a standing car, the oncoming lane blocked further on, gets round both (%.0f m on after %.0f s)" % [gap,
		(me.global_position - p0).dot(fwd), t[0]])
	await h._shot("boxed_past")


## A driver that faces the wrong way on a two-lane road turns round within the road and its verges, and soon.
func _turn_round() -> void:
	_reset()
	var r: RoadNetwork.Road = await h._place("ring", 400.0, 1)
	await h._wait(1.0)
	var me: CarController = h.car
	var p0: Vector3 = me.global_position
	var fwd := r.flat_tangent_at(400.0)
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	# Lateral position from the centre line (the car stands in its lane).
	var lat0 := r.lane_offset(1)
	var wide := [0.0]
	h.fug.speed = 60.0 / 3.6
	h.fug.follow(r, -1)
	var t := [0.0]
	var done: bool = await _until(func() -> bool:
		t[0] += 0.1
		var rel := me.global_position - p0
		var lat := lat0 + rel.dot(right)
		wide[0] = maxf(wide[0], absf(lat))
		if h._arg("trace", "") != "" and int(t[0] * 10.0) % 5 == 0:
			var fu: Unit = h.fug.u
			h.log_line("turn %.1f s: %.1f m along, %+.1f m across, %.0f km/h, wants %.0f (why %d), steer %+.2f, reversing %.1f" % [t[0],
				rel.dot(fwd), lat, me.speed_ms * 3.6, fu.want_v * 3.6, fu.why, me.in_steer, fu.reverse_t])
		return rel.dot(fwd) < -25.0 and me.linear_velocity.dot(fwd) < -5.0, 30.0)
	h.check(done and t[0] <= 12.0, "a driver facing the wrong way turns round and is 25 m back along the road in %.1f s (at most 12)" % t[0])
	h.check(wide[0] <= r.width * 0.5 + 4.5, "the turn stays within the road and its verges: %.1f m from the centre line at most (road half width %.1f + 4.5)" % [
		wide[0], r.width * 0.5])
	await h._shot("turned_round")


# ------------------------------------------------------------------ cost

## The player stands still, so every leg renders the same view: the difference between the legs is what the
## units cost. Prints milliseconds per frame, per physics tick and per process step.
func _cost() -> void:
	var secs := float(h._arg("secs", "12"))
	var road := String(h._arg("road", "ring"))
	var s0 := float(h._arg("s", "400"))
	# --legs=none,post,post_nolamps,post_nofx,post_frozen,post_hidden,post_nobar,cruise2: what part of a unit costs.
	var legs := String(h._arg("legs", "none,post,post_far,cruise2,cruise2_far")).split(",")
	var trace := String(h._arg("trace", "0")) == "1"
	var sum := {}
	# Paired: every leg is compared with the "none" leg of its own round (--rounds=N, the first one warms up).
	var rounds := int(h._arg("rounds", "3"))
	var diffs := {}
	var none_row: Array = []
	var ghosts: Array[Node] = []
	var dot_us := 0.0
	var dot_n := 0
	for round in rounds:
		for leg: String in legs:
			for g in ghosts:
				if is_instance_valid(g):
					g.queue_free()
			ghosts.clear()
			_reset()
			police.set_physics_process(true)
			_show_blips(true)
			police.call("set_ambient", false)
			var r: RoadNetwork.Road = await h._place(road, s0, 1)
			h.car.in_handbrake = 1.0
			var sp: Spawner = police.get("spawner")
			if leg.begins_with("post"):
				# post_far: beyond POST_WAKE, a frozen body.
				var post_at := 150.0 if leg.begins_with("post_f") else 90.0
				var u := sp.spawn(Unit.Kind.PATROL, {"position": r.surface_point(s0 + post_at, r.width * 0.5 - 1.0), "forward": r.flat_tangent_at(s0 + post_at), "speed": 0.0})
				u.job = Unit.Job.POST
				u.lawful = true
				u.set_lights(false)
				u.car.in_brake = 0.3
				u.car.in_handbrake = 1.0
				await h._wait(1.5)
				match leg:
					"post_nolamps":
						for l in (u.car.get_node("Visual") as CarVisuals).headlights:
							l.visible = false
					"post_nofx":
						var fx := u.car.get_node_or_null("CarEffects")
						if fx != null:
							fx.process_mode = Node.PROCESS_MODE_DISABLED
							if fx is Node3D:
								(fx as Node3D).visible = false
					"post_frozen":
						u.car.freeze = true
					"post_hidden":
						(u.car.get_node("Visual") as Node3D).visible = false
					"post_fh", "post_fh_noblips", "post_fh_bare":
						u.car.freeze = true
						u.age = -1000.0
						(u.car.get_node("Visual") as Node3D).visible = false
						if leg == "post_fh_noblips":
							for n in h.get_tree().root.find_children("*", "Control", true, false):
								var sc: Script = n.get_script()
								if sc != null and sc.resource_path.ends_with("police_hud_blips.gd"):
									(n as Control).visible = false
						if leg == "post_fh_bare":
							for c in u.car.get_children():
								if c is Node3D and not (c is CollisionShape3D):
									(c as Node3D).visible = false
								c.process_mode = Node.PROCESS_MODE_DISABLED
							u.car.set_process(false)
					"post_fghost", "post_fghost_bare":
						# The car stays in the scene but the police manager (and with it traffic and people) forget it.
						u.car.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
						u.car.freeze = true
						ghosts.append(u.car)
						ctx.units.erase(u)
						if leg == "post_fghost_bare":
							for c in u.car.get_children():
								if c is Node3D and not (c is CollisionShape3D):
									(c as Node3D).visible = false
								c.process_mode = Node.PROCESS_MODE_DISABLED
							u.car.set_process(false)
					"post_far_noblips", "post_far_nomgr", "post_far_bare":
						# What a unit the manager knows costs outside its own body: the map dots, the manager's tick.
						u.age = 10.0
						await h._wait(0.5)
						if leg != "post_far_nomgr":
							_show_blips(false)
						if leg != "post_far_noblips":
							police.set_physics_process(false)
					"post_nobar":
						u.lights.process_mode = Node.PROCESS_MODE_DISABLED
						u.lights.visible = false
			elif leg.begins_with("cruise2"):
				# cruise2: near, full cars. cruise2_far: beyond RAILS_ON, carried along the lane.
				for k in 2:
					var s := s0 + (350.0 if leg == "cruise2_far" else 60.0) + 50.0 * float(k)
					var u := sp.spawn(Unit.Kind.PATROL, {"position": r.surface_point(s, r.lane_offset(1)), "forward": r.flat_tangent_at(s), "speed": 12.0})
					u.job = Unit.Job.CRUISE
					u.lawful = true
					u.speed_cap = 60.0
					u.stop_at_goal = false
					u.goal = Vector3.ZERO
					u.set_lights(false)
			# none_redraw, none_redraw_dots, none_redraw_zones: what redrawing the (empty) minimap layer every frame costs.
			var forced: Array[CanvasItem] = []
			# none_dot: a dot drawn on the minimap layer every frame with no unit there; none_dot_once: drawn once and kept.
			var dot_on: Callable
			var dot_host: CanvasItem
			if leg.begins_with("none_dot"):
				for nd in h.get_tree().root.find_children("PoliceBlips", "Control", true, false):
					if not bool(nd.get("on_map")):
						dot_host = nd as CanvasItem
						var at: Vector2 = (nd.get("host") as Control).call("map_center") + Vector2(20.0, -30.0)
						dot_on = func() -> void:
							if leg.ends_with("tex"):
								var t0 := Time.get_ticks_usec()
								Shapes.put(dot_host, Shapes.dot(), at, 4.6, Color(0, 0, 0, 0.4))
								Shapes.put(dot_host, Shapes.dot(), at, 3.2, Color(0.6, 0.7, 1.0))
								dot_us += float(Time.get_ticks_usec() - t0)
								dot_n += 1
							elif leg.ends_with("rect") or leg.ends_with("once"):
								dot_host.draw_rect(Rect2(at, Vector2(6.0, 6.0)), Color(0.6, 0.7, 1.0))
							else:
								dot_host.draw_circle(at, 4.0, Color(0.6, 0.7, 1.0))
						dot_host.draw.connect(dot_on)
						dot_host.queue_redraw()
						if not leg.ends_with("once"):
							forced.append(dot_host)
				h.log_line("cost %s: dot host %s" % [leg, str(dot_host)])
			if leg.begins_with("none_redraw"):
				for nd in h.get_tree().root.find_children("PoliceBlips", "Control", true, false):
					if not bool(nd.get("on_map")):
						if leg != "none_redraw_zones":
							forced.append(nd as CanvasItem)
						if leg != "none_redraw_dots":
							forced.append(nd.get_node("Zones") as CanvasItem)
			await h._wait(2.0)
			var fr := Frames.new()
			fr.begin()
			var t := 0.0
			var phys := 0.0
			var proc := 0.0
			var n := 0
			while t < secs:
				await h.get_tree().process_frame
				fr.frame()
				for ci in forced:
					ci.queue_redraw()
				t += fr.ms[fr.ms.size() - 1] / 1000.0
				phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
				proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
				n += 1
				if trace and n % 150 == 0:
					for u in ctx.units:
						if u.valid():
							h.log_line("  #%d %.0f m rails %s v %.1f (rail %.1f, body %.1f) want %.1f cap %.1f obstacle %.1f path %d/%d left %.0f m goal %.0f m hold %s y %.2f" % [u.uid, u.dist, str(u.rails),
								u.car.speed_ms, u.rail_v, u.car.linear_velocity.length(), u.want_v, u.speed_cap, u.obstacle_v, u.path_i, u.path.size(), (u.path.length() - u.path.cum[u.path_i]) if u.path.size() > 0 else -1.0,
								u.car.global_position.distance_to(u.goal), str(u.hold), u.car.global_position.y])
			if dot_host != null:
				dot_host.draw.disconnect(dot_on)
				if dot_n > 0:
					h.log_line("cost %s: two textured dots take %.1f us of script per frame" % [leg, dot_us / float(dot_n)])
				dot_host.queue_redraw()
			var st := fr.stats()
			var sorted := fr.ms.duplicate()
			sorted.sort()
			var row := [1000.0 / float(st["avg"]), phys / float(n), proc / float(n), sorted[sorted.size() / 2]]
			if leg == "none":
				none_row = row
			elif round > 0 and not none_row.is_empty():
				if not diffs.has(leg):
					diffs[leg] = []
				(diffs[leg] as Array).append([float(row[0]) - float(none_row[0]), float(row[3]) - float(none_row[3]), float(row[1]) - float(none_row[1])])
			var state := ""
			for u in ctx.units:
				if u.valid():
					state += " [%.0f m %.0f km/h%s%s]" % [u.dist, u.car.speed_ms * 3.6, " rails" if u.rails else "", " frozen" if u.car.freeze and not u.rails else ""]
			h.log_line("cost round %d %-8s frame %.3f ms, physics tick %.3f ms, process %.3f ms, units %d%s" % [round, leg, row[0], row[1], row[2],
				ctx.units.size(), state])
			if not sum.has(leg):
				sum[leg] = [0.0, 0.0, 0.0, 0]
			if round > 0:
				# The first round warms up.
				for k in 3:
					sum[leg][k] += float(row[k])
				sum[leg][3] += 1
	for leg: String in sum.keys():
		for k in 3:
			sum[leg][k] /= maxf(float(sum[leg][3]), 1.0)
	var base: Array = sum["none"]
	for leg: String in sum.keys():
		if leg == "none":
			continue
		var v: Array = sum[leg]
		h.log_line("cost %s: frame %+.3f ms (%+.1f %%), physics tick %+.3f ms, process %+.3f ms against no units (frame %.3f ms)" % [leg,
			float(v[0]) - float(base[0]), (float(v[0]) / float(base[0]) - 1.0) * 100.0, float(v[1]) - float(base[1]), float(v[2]) - float(base[2]), float(base[0])])
		if diffs.has(leg):
			var names := ["mean frame", "median frame", "physics tick"]
			var line := ""
			for k in 3:
				var m := 0.0
				var list: Array = diffs[leg]
				for d: Array in list:
					m += float(d[k])
				m /= float(list.size())
				var var_sum := 0.0
				for d: Array in list:
					var_sum += (float(d[k]) - m) * (float(d[k]) - m)
				var se := sqrt(var_sum / maxf(float(list.size() - 1), 1.0) / float(list.size()))
				line += "%s %+.3f +- %.3f ms" % [names[k], m, se] + ("" if k == 2 else ", ")
			h.log_line("cost %s, paired over %d rounds: %s" % [leg, (diffs[leg] as Array).size(), line])
	_reset()


# ------------------------------------------------------------------ soak

## Nodes outside the scene tree that belong to the police: by the script or the name of the node or of its topmost
## parent.
func _police_orphans() -> int:
	var n := 0
	for id: int in Node.get_orphan_node_ids():
		var node := instance_from_id(id) as Node
		if node == null:
			continue
		var top := node
		while top.get_parent() != null:
			top = top.get_parent()
		for x: Node in [node, top]:
			var sc: Script = x.get_script()
			if x.has_meta(&"police") or String(x.name).begins_with("Police") or (sc != null and sc.resource_path.contains("/police/")):
				n += 1
				break
	return n


func _soak() -> void:
	var secs := float(h._arg("secs", "900"))
	_reset()
	var r: RoadNetwork.Road = await h._place("ring", 400.0, 1)
	h.fug.speed = 110.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(4.0)
	h.fug.roam()
	var world := Game.world as World
	var fr := Frames.new()
	fr.begin()
	var t := 0.0
	var next := 1.0
	var chases := 0
	var level := 0
	var chase_t := 0.0
	var idle_t := 0.0
	var still_t := 0.0
	var resets := 0
	var fell := 0
	var max_units := 0
	var nodes0 := 0.0
	var orphans0 := 0.0
	var mem0 := 0.0
	var levels := {}
	while t < secs:
		await h.get_tree().process_frame
		fr.frame()
		t += fr.ms[fr.ms.size() - 1] / 1000.0
		if t < next:
			continue
		next += 1.0
		var car: CarController = h.car
		if _in_chase():
			chase_t += 1.0
			idle_t = 0.0
			levels[ctx.level] = true
			# A chase that lasts is let go (hard clear every third time, as a load of a save would do).
			if chase_t > 75.0 + float(level) * 12.0:
				police.call("clear", chases % 3 == 0)
		else:
			idle_t += 1.0
			chase_t = 0.0
			if idle_t >= 4.0:
				level = level % 5 + 1
				chases += 1
				police.set("grace_t", 0.0)
				police.call("force_level", level)
				h.fug.speed = (85.0 + 12.0 * float(level)) / 3.6
				if not h.fug.active:
					h.fug.roam()
		max_units = maxi(max_units, ctx.units.size())
		for u: Unit in ctx.units:
			if u.valid() and not u.car.freeze:
				var p := u.car.global_position
				if p.y < world.height_at(p.x, p.z) - 6.0 and p.y < world.water_level_at(p.x, p.z) - 6.0:
					fell += 1
					h.log_line("soak: unit %d fell under the world at %s" % [u.uid, str(p.snappedf(0.1))])
		# The test driver itself may get stuck for good: back on the road and on with it.
		still_t = still_t + 1.0 if car.speed_ms < 1.0 else 0.0
		if still_t > 30.0 or car.global_position.y < world.height_at(car.global_position.x, car.global_position.z) - 6.0:
			still_t = 0.0
			resets += 1
			h.log_line("soak: driver reset %d at t=%.0f: state %s level %d, %.0f km/h, on road %s, nearest unit %.0f m, at %s" % [resets, t, String(police.call("get_state_name")), ctx.level,
				car.speed_ms * 3.6, str(ctx.p_on_road), ctx.nearest_unit_dist(), str(car.global_position.snappedf(1.0))])
			var fu: Unit = h.fug.u
			h.log_line("soak: the driver stood: wants %.0f km/h (why %d), line %.1f m aside, obstacle %.1f, wall %.1f, stuck %d, waited behind standing cars %.1f s" % [
				fu.want_v * 3.6, fu.why, fu.shift_want, minf(fu.obstacle_v, 99.0), minf(fu.wall_v, 99.0), fu.stuck_count, fu.boxed_t])
			for pu: Unit in ctx.units:
				if pu.valid() and pu.car.global_position.distance_to(car.global_position) < 80.0:
					h.log_line("soak:   unit %d %.0f m away at %.0f km/h: wants %.0f km/h (why %d), obstacle %.1f, stuck %d, waited %.1f s" % [pu.uid,
						pu.car.global_position.distance_to(car.global_position), pu.car.speed_ms * 3.6, pu.want_v * 3.6, pu.why, minf(pu.obstacle_v, 99.0), pu.stuck_count, pu.boxed_t])
			await h._shot("soak_reset_%d" % resets)
			police.call("clear", true)
			# Back on the road some way off and along it: put down on the same spot the car would stand in the same
			# jam again, and every repeat would be counted as a new failure of the driver.
			var back := ctx.router.nearest(car.global_position, 900.0, 1.0e6)
			var at: Vector3 = back["position"] if not back.is_empty() else r.surface_point(400.0, 0.0)
			var along := Vector3.FORWARD
			if not back.is_empty():
				var spots := ctx.router.fan(ctx.router.road_index((back["road"] as RoadNetwork.Road).id), int(back["index"]), 320.0, 8)
				if not spots.is_empty():
					var e := spots[resets % spots.size()]
					var road: RoadNetwork.Road = ctx.router.net.roads[e[0]]
					var j := clampi(e[1], 1, road.pos.size() - 2)
					at = road.pos[j]
					along = (road.pos[j + 1] - road.pos[j - 1]).normalized() * float(e[2] if e[2] != 0 else 1)
			(Game.main as Node).call("teleport_to", {"position": at, "forward": along})
			h.car = Game.player_car
			h.fug.u.car = h.car
			await h._wait(2.0)
			fr.last = Time.get_ticks_usec()
			h.fug.roam()
		if int(next) == 120:
			nodes0 = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
			orphans0 = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
			if String(h._arg("orphans", "0")) == "1":
				# --orphans=1: every node outside the tree, at the 2 minute mark and at the end (to tell pools from leaks).
				print("ORPHANS_BEGIN first")
				Node.print_orphan_nodes()
				print("ORPHANS_END")
			mem0 = Performance.get_monitor(Performance.MEMORY_STATIC)
		if int(next) % 60 == 0:
			h.log_line("soak t=%.0f chases=%d level=%d state=%s units=%d ends=%d resets=%d nodes=%.0f orphans=%.0f mem=%.0f MB logic avg %.2f max %.2f ms" % [
				t, chases, ctx.level, police.call("get_state_name"), ctx.units.size(), ends.size(), resets,
				Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, float(police.get("logic_ms_avg")), float(police.get("logic_ms_max"))])
		if int(next) % 150 == 0:
			await h._shot("soak_%d" % int(next))
			fr.last = Time.get_ticks_usec()
	var st := fr.stats()
	police.call("clear", true)
	await h._wait(2.0)
	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	if String(h._arg("orphans", "0")) == "1":
		print("ORPHANS_BEGIN last")
		Node.print_orphan_nodes()
		print("ORPHANS_END")
	var mem := Performance.get_monitor(Performance.MEMORY_STATIC)
	var sp: Dictionary = (police.get("spawner") as Spawner).stats
	h.log_line("soak: %.0f s, %d chases (levels %s), ended by themselves %s, units up to %d, driver resets %d, %s" % [t, chases, str(levels.keys()),
		str(ends.size()), max_units, resets, _fmt(st)])
	h.log_line("soak: spawner %s" % str(sp))
	h.check(t >= secs and chases >= int(secs / 150.0), "soak: %d chases in %.0f minutes" % [chases, t / 60.0])
	h.check(levels.size() >= 5 or secs < 600.0, "soak: all five wanted levels were driven (%s)" % str(levels.keys()))
	h.check(fell == 0, "soak: no unit fell under the world (%d)" % fell)
	h.check(int(sp["spawn_in_view"]) == 0 and int(sp["removed_in_view"]) == 0, "soak: no unit appeared or vanished in view (%d / %d)" % [
		int(sp["spawn_in_view"]), int(sp["removed_in_view"])])
	h.check(ctx.units.is_empty(), "soak: no police car is left after the last chase (%d)" % ctx.units.size())
	if nodes0 > 0.0:
		h.check(nodes < nodes0 * 1.15 + 200.0, "soak: the scene does not grow (%.0f nodes after 2 min, %.0f at the end)" % [nodes0, nodes])
		# Nodes outside the tree are the car pools of the traffic (their number follows the traffic density); none
		# of them may be a police car, a prop of a roadblock or a part of one.
		var stray := _police_orphans()
		h.check(stray == 0, "soak: no police node is left outside the scene (%d; all nodes outside it: %.0f after 2 min, %.0f at the end)" % [stray, orphans0, orphans])
		h.check(mem < mem0 * 1.25 + 64.0 * 1048576.0, "soak: memory holds (%.0f MB after 2 min, %.0f MB at the end)" % [mem0 / 1048576.0, mem / 1048576.0])
	h.check(float(police.get("logic_ms_avg")) < 2.0, "soak: police logic %.2f ms per tick on average (max %.2f)" % [float(police.get("logic_ms_avg")),
		float(police.get("logic_ms_max"))])
	h.check(resets <= 5, "soak: the test driver had to be put back on the road %d times (at most 5: one in three minutes)" % resets)
	_reset()


func _show_blips(on: bool) -> void:
	for n in h.get_tree().root.find_children("*", "Control", true, false):
		var sc: Script = n.get_script()
		if sc != null and sc.resource_path.ends_with("police_hud_blips.gd"):
			(n as Control).visible = on
