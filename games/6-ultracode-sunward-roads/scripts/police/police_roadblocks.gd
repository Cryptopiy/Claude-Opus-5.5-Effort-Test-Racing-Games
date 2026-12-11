extends Node3D
## Roadblocks. From wanted level 3 the police close the road ahead of the player: patrol cars parked across the
## lanes, barriers and cones, from level 4 a spike strip as well. A block is put 255-400 m ahead along the way the
## player is most likely to take, where the camera does not see it appear, never on a bridge, in a tunnel or at a
## junction, and only where it can be seen in time from the road. One side always stays open (GAP metres of clean
## road): a roadblock is an obstacle, not a wall.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const Props := preload("res://scripts/police/police_props.gd")

const PERIOD := 0.2
const AHEAD_MIN := 255.0
const AHEAD_MAX := 400.0
const SITE_STEP := 12.0
## Distance a block keeps from a junction or the end of a road, and from a bridge or tunnel (m along the road).
const NODE_CLEAR := 45.0
const NODE_CITY := 24.0
## Where the player's way turns into another road, no block stands within this distance after the turn: a block
## must be seen in time, not met round a corner.
const TURN_CLEAR := 48.0
const FLAG_CLEAR := 30.0
## The road must lead straight on to the block: free view from this far before it.
const SEE_BEFORE := 75.0
const SEE_CITY := 44.0
const GAP := 3.6
const SPIKE_LEN := 3.2
const SPIKE_MIN := 1.6
## The least turn of a block car that still reads as "standing across the road" (rad).
const CAR_ACROSS := 0.6
const CAR_LEN := 5.15
const CAR_WID := 2.05
const CAR_ANGLE := 1.19
const BARRIER_PITCH := 2.6
const FIRST_DELAY := 9.0
const MIN_SPEED := 10.0
## The player is past the block when this far beyond it.
const PASSED := 14.0
const STALE_TIME := 50.0
const WAKE_DIST := 130.0
## Traffic waits this far before a block (m), and for this long after it was opened (s).
const TRAFFIC_HOLD := 34.0
const HOLD_AFTER := 6.0

var manager: Node
var ctx: Ctx
## Blocks in the world: {centre, forward, right, units, props, strips, age, passed, released, awake, gap_centre,
## gap_width, width, spikes}.
var blocks: Array[Dictionary] = []
var stats := {"placed": 0, "no_site": 0, "passed": 0, "in_view": 0}
## The block that was put up last (tests, console): {centre, forward, right, distance, road, index, hidden,
## gap_centre, gap_width, cars, barriers, cones, spikes}.
var last: Dictionary = {}
## Why the candidate places of the last search were turned down: reason -> count (tuning, tests).
var rejects: Dictionary = {}
## Console: a block was asked for and goes up as soon as a fair place comes up (also below the levels that have them).
var ordered: bool = false
var _t: float = 0.0
var _timer: float = FIRST_DELAY
var _lost_t: float = 0.0


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	name = "Roadblocks"
	# Reads the prop kit now, not when the first block goes up.
	Props.uses_kit()


func update(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = PERIOD
	_tend(PERIOD)
	if ctx.state != Ctx.State.PURSUIT or ctx.cfg == null or not (ctx.cfg.roadblocks or ordered):
		return
	if not ctx.p_on_road or (not ordered and (not ctx.seen or ctx.p_speed < MIN_SPEED)):
		return
	_timer -= PERIOD
	if _timer > 0.0 or (standing() > 0 and not ordered):
		return
	if place(ctx.cfg.spikes):
		ordered = false
		_timer = ctx.cfg.roadblock_interval
	else:
		_timer = 1.0 if ordered else 2.5


## Blocks the player has not reached yet.
func standing() -> int:
	var n := 0
	for b in blocks:
		if not bool(b["released"]):
			n += 1
	return n


## What the map draws: [{position, right, width, spikes, passed}].
func active() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b in blocks:
		out.append({"position": b["centre"], "right": b["right"], "width": b["width"], "spikes": b["spikes"],
			"passed": b["released"]})
	return out


## Stretches of road the traffic must keep out of: [{position, forward, half_len, half_width}].
func closures() -> Array:
	var out: Array = []
	for b in blocks:
		if not bool(b["released"]) or float(b["age_released"]) < HOLD_AFTER:
			out.append({"position": b["centre"], "forward": b["forward"], "half_len": TRAFFIC_HOLD,
				"half_width": float(b["width"]) * 0.5 + 1.0})
	return out


## Console: a roadblock now, or as soon as a fair place comes up ahead. True when it stands already.
func order() -> bool:
	if place(ctx.cfg != null and ctx.cfg.spikes):
		return true
	ordered = true
	_timer = 1.0
	return false


## Puts a roadblock on the road ahead of the player now. Returns false when no fair place exists right now.
func place(spikes: bool) -> bool:
	if ctx.p_road < 0 or ctx.player == null:
		return false
	var site := _find_site(spikes)
	if site.is_empty():
		stats["no_site"] += 1
		return false
	_build(site)
	# The next one is not due at once (a block ordered from the console or by a test included).
	if ctx.cfg != null:
		_timer = maxf(_timer, ctx.cfg.roadblock_interval)
	return true


func on_chase_end() -> void:
	for b in blocks:
		_release(b, false)
	_timer = FIRST_DELAY
	ordered = false


func reset() -> void:
	for b in blocks:
		_free_block(b)
	blocks.clear()
	_timer = FIRST_DELAY
	ordered = false


# ------------------------------------------------------------------ where

func _find_site(spikes: bool) -> Dictionary:
	rejects.clear()
	var legs := ctx.router.ahead(ctx.p_road, ctx.p_i, ctx.p_dir, AHEAD_MAX + 10.0)
	var cam := ctx.p_pos + Vector3.UP * 2.0
	if ctx.cam != null and is_instance_valid(ctx.cam):
		cam = ctx.cam.global_position
	var walked := 0.0
	var best := {}
	var best_score := -INF
	var came := Vector3.ZERO
	for leg in legs:
		var r: RoadNetwork.Road = ctx.net.roads[leg[0]]
		var n := r.pos.size()
		var d: int = leg[3]
		var enters := r.flat_tangent_at(float(leg[1]) * r.ds) * float(d)
		var turned := came != Vector3.ZERO and came.dot(enters) < 0.85
		came = r.flat_tangent_at(float(leg[2]) * r.ds) * float(d)
		var steps := (leg[2] - leg[1]) * d
		if steps < 0:
			steps += n
		var stride := maxi(int(SITE_STEP / r.ds), 1)
		var k := 0
		while k <= steps:
			var dist := walked + float(k) * r.ds
			if dist >= AHEAD_MIN and dist <= AHEAD_MAX and not (turned and float(k) * r.ds < TURN_CLEAR):
				var i := leg[1] + d * k
				i = posmod(i, n) if r.loop else clampi(i, 0, n - 1)
				var site := _site(r, i, d, dist, cam, spikes)
				if not site.is_empty() and float(site["score"]) > best_score:
					best_score = float(site["score"])
					best = site
			k += stride
		walked += float(steps) * r.ds
	return best


func _site(r: RoadNetwork.Road, i: int, d: int, dist: float, cam: Vector3, spikes: bool) -> Dictionary:
	var n := r.pos.size()
	if not r.loop and (i < 4 or i > n - 5):
		return _no(&"end")
	var span := int(FLAG_CLEAR / r.ds)
	for k in range(-span, span + 1):
		var j := posmod(i + k, n) if r.loop else clampi(i + k, 0, n - 1)
		if (r.flags[j] & 3) != 0:
			return _no(&"bridge")
	# City blocks are short: a block may stand closer to a crossing there and is seen from a shorter way off.
	var see := SEE_CITY if r.city else SEE_BEFORE
	if ctx.router.node_gap(r.idx, i) < (NODE_CITY if r.city else NODE_CLEAR):
		return _no(&"junction")
	var s := float(i) * r.ds
	var t := r.flat_tangent_at(s) * float(d)
	var centre := r.point_at(s)
	# A fairly straight stretch: the block stands square to the road and is seen in time.
	var ib := i - d * int(see / r.ds)
	if r.loop:
		ib = posmod(ib, n)
	elif ib < 0 or ib > n - 1:
		# A short street: the approach is what there is of it back to the crossing.
		if not r.city:
			return _no(&"end")
		ib = clampi(ib, 0, n - 1)
		see = minf(see, NODE_CITY)
	var before := r.pos[ib]
	var approach := centre - before
	approach.y = 0.0
	if approach.length() < see * 0.9 or approach.normalized().dot(t) < 0.93:
		return _no(&"bend")
	if not ctx.los(before + Vector3.UP * 1.2, centre + Vector3.UP * 1.1):
		return _no(&"blind")
	# It must not pop up in front of the camera.
	if ctx.in_view(centre, 9.0):
		return _no(&"in_view")
	var hidden := not ctx.los(cam, centre + Vector3.UP * 1.3)
	if not hidden and cam.distance_to(centre) < 300.0:
		return _no(&"seen_near")
	if ctx.world != null and ctx.world.water_level_at(centre.x, centre.z) > centre.y - 0.3:
		return _no(&"water")
	var lay := _layout(r, d, spikes)
	if lay.is_empty():
		return _no(&"narrow")
	# Nothing in the way: no traffic or police car standing where the block goes.
	for u in ctx.units:
		if u.valid() and u.car.global_position.distance_to(centre) < 30.0:
			return _no(&"unit")
	var tm: Node = Game.traffic
	if tm != null and tm.has_method("spot_margin") and float(tm.call("spot_margin", centre, t, false)) < 14.0:
		return _no(&"traffic")
	lay["road"] = r.idx
	lay["index"] = i
	lay["s"] = s
	lay["dir"] = d
	lay["centre"] = centre
	lay["forward"] = t
	lay["distance"] = dist
	lay["hidden"] = hidden
	lay["score"] = (2.0 if hidden else 0.0) - absf(dist - 320.0) / 200.0 + ctx.rng.randf() * 0.3
	return lay


func _no(why: StringName) -> Dictionary:
	rejects[why] = int(rejects.get(why, 0)) + 1
	return {}


## Cross-section of the block in lateral metres of the travel frame (+ = right of the way the player drives):
## {a, b, sign, cars, angle, cover, barriers, slack, spike_len, gap}. {} when the road is too narrow to block
## and still leave a gap.
func _layout(r: RoadNetwork.Road, d: int, spikes: bool) -> Dictionary:
	var sh := minf(r.shoulder, 1.2)
	var hw := r.width * 0.5
	var a := -hw - sh
	var b := hw + sh
	if r.median > 0.5 and not r.oneway:
		# A central reservation: only the player's carriageway is closed.
		var side := signf(ctx.p_lat * float(ctx.p_dir))
		if side == 0.0:
			side = 1.0
		if side > 0.0:
			a = r.median * 0.5
		else:
			b = -r.median * 0.5
	if r.park > 0.0:
		a += r.park
		b -= r.park
	var total := b - a
	# On a narrow road the strip gives way (down to SPIKE_MIN) so that the car can still stand across its lane.
	var spike_len := clampf(total - GAP - _cover(CAR_ACROSS), SPIKE_MIN, SPIKE_LEN) if spikes else 0.0
	var usable := total - GAP - spike_len
	if usable < 2.4 and spike_len > 0.0:
		spike_len = 0.0
		usable = total - GAP
	if usable < CAR_WID + 0.1:
		return {}
	var full := _cover(CAR_ANGLE)
	var max_cars := 2 if ctx.level <= 3 else 3
	var cars := clampi(int((usable + 0.3) / full), 0, max_cars)
	var angle := CAR_ANGLE
	var cover := full
	if cars == 0:
		# One car, turned as far across the road as there is room.
		cars = 1
		angle = 0.0
		var th := 0.0
		while th <= CAR_ANGLE:
			if _cover(th) <= usable:
				angle = th
			th += 0.07
		cover = _cover(angle)
	var rem := maxf(usable - float(cars) * cover, 0.0)
	var barriers := mini(int((rem + 0.2) / BARRIER_PITCH), 4)
	var slack := maxf(rem - float(barriers) * BARRIER_PITCH, 0.0)
	return {"a": a, "b": b, "sign": 1.0 if ctx.rng.randf() < 0.5 else -1.0, "cars": cars, "angle": angle, "cover": cover,
		"barriers": barriers, "slack": slack, "spike_len": spike_len, "gap": GAP, "usable": usable, "width": total}


## Width of road a car covers when it stands turned by `angle` from the road direction.
func _cover(angle: float) -> float:
	return CAR_LEN * sin(angle) + CAR_WID * cos(angle)


# ------------------------------------------------------------------ building

func _build(site: Dictionary) -> void:
	var r: RoadNetwork.Road = ctx.net.roads[int(site["road"])]
	var s := float(site["s"])
	var d := int(site["dir"])
	var t: Vector3 = site["forward"]
	var right := Vector3(-t.z, 0.0, t.x)
	var sgn := float(site["sign"])
	# u runs across the road from the closed edge (0) to the open one: barriers, cars, spike strip, gap.
	var far := float(site["a"]) if sgn > 0.0 else float(site["b"])
	var at := func(u: float, along: float) -> Vector3:
		return r.surface_point(s, (far + sgn * u) * float(d)) + t * along
	var block := {"centre": site["centre"], "forward": t, "right": right, "units": [], "props": [], "strips": [],
		"age": 0.0, "age_released": 0.0, "passed": false, "released": false, "awake": false, "width": site["width"],
		"spikes": float(site["spike_len"]) > 0.0, "sign": sgn}
	var props: Array = block["props"]
	var n_bar := int(site["barriers"])
	var slack := float(site["slack"])
	var u := 0.0
	for k in n_bar:
		var bar := Props.barrier()
		_put(bar, at.call(u + BARRIER_PITCH * 0.5, 0.0), t)
		props.append(bar)
		u += BARRIER_PITCH
	# What is left over between the barriers and the cars is closed with cones.
	var cones := 0
	var c := 0.45
	while c < slack - 0.2 and cones < 4:
		var cn := Props.cone()
		_put(cn, at.call(u + c, 0.0), t)
		props.append(cn)
		cones += 1
		c += 0.9
	u += slack
	var cover := float(site["cover"])
	var angle := float(site["angle"])
	var units: Array = block["units"]
	var in_view := false
	for k in int(site["cars"]):
		var kind := Unit.Kind.PATROL
		if ctx.cfg != null and ctx.cfg.suv_weight > 0.0 and k == 0:
			kind = Unit.Kind.SUV
		var pos: Vector3 = at.call(u + cover * 0.5, 0.0)
		# Noses towards the gap, every other car the other way round.
		var turn := angle * sgn * (1.0 if k % 2 == 0 else -1.0)
		var fwd := t.rotated(Vector3.UP, -turn)
		var unit: Unit = manager.get("spawner").spawn(kind, {"position": pos, "forward": fwd, "speed": 0.0})
		unit.job = Unit.Job.BLOCK
		unit.set_lights(true)
		unit.car.in_throttle = 0.0
		unit.car.in_brake = 0.0
		unit.car.in_steer = 0.0
		unit.car.in_handbrake = 1.0
		units.append(unit)
		in_view = in_view or ctx.in_view(pos)
		u += cover
	var spike_len := float(site["spike_len"])
	if spike_len > 0.0 and manager.get("parts").has("spikes"):
		var id := int(manager.get("parts")["spikes"].call("lay", at.call(u + spike_len * 0.5, 0.0), right, spike_len - 0.2))
		(block["strips"] as Array).append(id)
	u += spike_len
	var gap := float(site["gap"])
	block["gap_centre"] = at.call(u + gap * 0.5, 0.0)
	block["gap_width"] = gap
	# Cones lead the traffic over to the open side, a sign stands before them.
	var usable := float(site["usable"])
	for k in 4:
		if cones >= 8:
			break
		var f := float(k + 1) / 4.0
		var cn2 := Props.cone()
		_put(cn2, at.call(lerpf(0.4, maxf(usable + spike_len - 0.3, 0.5), f), -30.0 + 24.0 * f), t)
		props.append(cn2)
		cones += 1
	var sg := Props.sign()
	_put(sg, at.call(0.3, -42.0), -t)
	props.append(sg)
	blocks.append(block)
	stats["placed"] += 1
	if in_view:
		stats["in_view"] += 1
	last = {"centre": site["centre"], "forward": t, "right": right, "distance": site["distance"], "road": site["road"],
		"index": site["index"], "hidden": site["hidden"], "gap_centre": block["gap_centre"], "gap_width": gap,
		"cars": units.size(), "barriers": n_bar, "cones": cones, "spikes": spike_len > 0.0}


## Props stand frozen where they are put until the player comes near (far away there is no ground collider yet).
func _put(body: RigidBody3D, pos: Vector3, facing: Vector3) -> void:
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.freeze = true
	add_child(body)
	body.global_transform = Transform3D(Basis.looking_at(facing, Vector3.UP), pos + Vector3.UP * 0.02)


# ------------------------------------------------------------------ life of a block

func _tend(dt: float) -> void:
	_lost_t = 0.0 if ctx.state == Ctx.State.PURSUIT else _lost_t + dt
	for b: Dictionary in blocks.duplicate():
		b["age"] = float(b["age"]) + dt
		var rel: Vector3 = ctx.p_pos - (b["centre"] as Vector3)
		var dist := rel.length()
		var along := rel.dot(b["forward"] as Vector3)
		if bool(b["released"]):
			b["age_released"] = float(b["age_released"]) + dt
		if not bool(b["awake"]) and dist < WAKE_DIST:
			_wake(b)
		if not bool(b["released"]):
			if along > PASSED and dist < 80.0:
				b["passed"] = true
				stats["passed"] += 1
				# The next one is due a full interval after this one was passed, not after it was put up.
				if ctx.cfg != null:
					_timer = maxf(_timer, ctx.cfg.roadblock_interval)
				_release(b, true)
			elif dist > 620.0 or _lost_t > 8.0 or (float(b["age"]) > STALE_TIME and dist > 300.0):
				# The player went another way.
				_release(b, false)
		elif dist > 150.0 and not ctx.in_view(b["centre"], 14.0):
			_free_block(b)
			blocks.erase(b)


func _wake(b: Dictionary) -> void:
	b["awake"] = true
	for p: Variant in b["props"]:
		if p == null or not is_instance_valid(p):
			continue
		var body := p as RigidBody3D
		# Stand it on the ground that is really there.
		var from := body.global_position + Vector3.UP * 1.2
		var q := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 3.0, 1 | 16)
		var hit := ctx.space.intersect_ray(q) if ctx.space != null else {}
		if not hit.is_empty():
			body.global_position = (hit["position"] as Vector3) + Vector3.UP * 0.02
		body.freeze = false
		body.sleeping = true


## The block has done its job: the cars join the pursuit (or drive off), the crew pulls the strip in.
func _release(b: Dictionary, join: bool) -> void:
	if bool(b["released"]):
		return
	b["released"] = true
	for u: Unit in b["units"]:
		if not u.valid() or u.job != Unit.Job.BLOCK:
			continue
		u.car.in_handbrake = 0.0
		if join and manager.call("in_chase") and ctx.cfg != null and ctx.chasers().size() < ctx.cfg.max_units:
			manager.call("enlist", u)
		else:
			manager.call("dismiss", u)
	if manager.get("parts").has("spikes"):
		for id: int in b["strips"]:
			manager.get("parts")["spikes"].call("retract", id, -float(b["sign"]))


func _free_block(b: Dictionary) -> void:
	for p: Variant in b["props"]:
		if p != null and is_instance_valid(p):
			(p as Node).queue_free()
	(b["props"] as Array).clear()
	if manager.get("parts").has("spikes"):
		for id: int in b["strips"]:
			manager.get("parts")["spikes"].call("remove", id)
	(b["strips"] as Array).clear()
	for u: Unit in b["units"]:
		if u.valid() and u.job == Unit.Job.BLOCK:
			manager.call("dismiss", u)
