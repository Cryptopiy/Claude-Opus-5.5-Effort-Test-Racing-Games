extends RefCounted
## Violations: watches what the player does and reports it to the manager when the police can see it.
## Speeding (against the road's limit), running a red light (city signals), ramming civilian vehicles, damage to
## property, hitting a police vehicle (needs no witness), driving against the traffic, driving on the pavement.
## Nothing is reported during an event (race, time trial, speed zone...) or right after one, and speeding is no
## violation on the stretch of a radar event (speed trap, speed zone, jump, drift zone) with its run-up: those
## invite the player to go fast.
## Pedestrians have no colliders and are never part of this: there is no violation "for people".

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")

## How far a unit on duty sees a violation (m, free line of sight); a parked post measures speed further.
const SEE_DIST := 120.0
const RADAR_DIST := 160.0
## Speeding: this much over the limit (factor and km/h on top) for this long (s).
const SPEED_FACTOR := 1.25
const SPEED_MARGIN := 10.0
const SPEED_TIME := 1.5
const WRONG_WAY_SPEED := 40.0 / 3.6
const WRONG_WAY_TIME := 3.5
const PAVEMENT_SPEED := 30.0 / 3.6
const PAVEMENT_TIME := 0.8
const RED_SPEED := 5.0
## Impact strength (delta-v, m/s) that counts: vehicles, the police, street furniture and walls.
const RAM_STRENGTH := 2.0
const POLICE_STRENGTH := 1.5
## A hit on a police car counts from this closing speed of the player (m/s): slower is a bump, not ramming.
const BUMP_SPEED := 5.0
const PROPERTY_STRENGTH := 6.5
## Seconds before the same violation can be reported again.
const REPEAT := {"speeding": 20.0, "red_light": 2.0, "ram_civilian": 4.0, "property": 8.0, "hit_police": 5.0,
	"wrong_way": 20.0, "pavement": 15.0}
## Speeding is not reported on the stretch of a radar event and this far before and after it along its road (m:
## the run-up and the run-out), nor this long after an event ends (s).
const RADAR_RUN := 220.0
const AFTER_EVENT := 8.0
const RADAR_KINDS: Array[StringName] = [&"speed_trap", &"speed_zone", &"jump", &"drift"]

var mgr: Node
var ctx: Ctx
## Counters for the tests: reported[id], unseen[id] (it happened, nobody saw it), suppressed (event / radar zone).
var stats := {"reported": {}, "unseen": {}, "suppressed": 0}
var last_id: String = ""
## What the last collisions of the player were taken for (tests and the debug read-out), newest last.
var hits: Array[String] = []

var _cd: Dictionary = {}
var _speed_t: float = 0.0
var _wrong_t: float = 0.0
var _pave_t: float = 0.0
var _after_event: float = 0.0
# Radar zones: road index -> Array of Vector2(s from, s to); events off the road network as points.
var _radar_spans: Dictionary = {}
var _radar_pts := PackedVector3Array()
var _radar_built: bool = false
var _car: CarController
var _impacts: Array[Dictionary] = []
# Red light: the stop line the player is driving at (road index, end 0 / 1, the point of the line, the way out
# over it) and what its signal showed last.
var _red_road: int = -1
var _red_end: int = 0
var _red_line: Vector3 = Vector3.ZERO
var _red_out: Vector3 = Vector3.FORWARD
var _red_state: int = -1
var _red_tick: int = 0
## Velocities of the last ticks, of the player and of every unit: what they did before a collision, not after it.
const VEL_KEEP := 5
const VEL_RANGE := 90.0
var _p_vels: Array[Vector3] = []
var _u_vels: Dictionary = {}


func setup(manager: Node) -> void:
	mgr = manager
	ctx = manager.get("ctx")


func reset() -> void:
	_p_vels.clear()
	_u_vels.clear()
	_speed_t = 0.0
	_wrong_t = 0.0
	_pave_t = 0.0
	_impacts.clear()
	_red_road = -1
	_cd.clear()


func on_player_changed(car: CarController) -> void:
	if _car != null and is_instance_valid(_car) and _car.impact.is_connected(_on_impact):
		_car.impact.disconnect(_on_impact)
	_car = car
	if car != null:
		car.impact.connect(_on_impact)
	_impacts.clear()


func update(dt: float) -> void:
	if not bool(mgr.call("is_active")):
		_impacts.clear()
		return
	for id: String in _cd.keys():
		_cd[id] = float(_cd[id]) - dt
	var acts: Node = Game.activities
	if acts != null and acts.get("session") != null:
		# An event is running: its rules apply, not the traffic code.
		_after_event = AFTER_EVENT
		_speed_t = 0.0
		_wrong_t = 0.0
		_pave_t = 0.0
		_red_road = -1
		_impacts.clear()
		return
	_after_event = maxf(_after_event - dt, 0.0)
	_check_impacts()
	_keep_velocities()
	_check_speeding(dt)
	_check_lane(dt)
	_check_red_light()


# ------------------------------------------------------------------ who saw it

## [seen, unit]: a unit on duty with the player in sight (or the pursuit as a whole: helicopter, dispatcher).
func _witness(radar := false) -> Array:
	var best: Unit = null
	var best_d := INF
	for u in ctx.units:
		if not u.valid() or u.disabled or u.job == Unit.Job.LEAVE or u.job == Unit.Job.BLOCK:
			continue
		var d := u.car.global_position.distance_to(ctx.p_pos)
		var reach := RADAR_DIST if (radar and u.job == Unit.Job.POST) else SEE_DIST
		if d > reach or d >= best_d:
			continue
		if ctx.los(u.car.global_position + Vector3.UP * 1.3, ctx.p_pos + Vector3.UP * 0.9):
			best = u
			best_d = d
	if best != null:
		return [true, best]
	if ctx.state == Ctx.State.PURSUIT and ctx.seen:
		return [true, null]
	return [false, null]


func _report(id: String, radar := false, need_witness := true) -> bool:
	if float(_cd.get(id, 0.0)) > 0.0:
		return false
	var w := _witness(radar)
	if need_witness and not bool(w[0]):
		stats["unseen"][id] = int(stats["unseen"].get(id, 0)) + 1
		_cd[id] = 1.0
		return false
	_cd[id] = float(REPEAT.get(id, 5.0))
	stats["reported"][id] = int(stats["reported"].get(id, 0)) + 1
	last_id = id
	mgr.call("report", id, w[1])
	return true


# ------------------------------------------------------------------ speeding

func _check_speeding(dt: float) -> void:
	if not ctx.p_on_road or ctx.p_road < 0:
		_speed_t = 0.0
		return
	var r: RoadNetwork.Road = ctx.net.roads[ctx.p_road]
	var kmh := ctx.p_speed * 3.6
	if r.limit <= 0.0 or kmh < r.limit * SPEED_FACTOR + SPEED_MARGIN:
		_speed_t = maxf(_speed_t - dt * 2.0, 0.0)
		return
	_speed_t += dt
	if _speed_t < SPEED_TIME:
		return
	if _after_event > 0.0 or in_radar_zone(ctx.p_road, ctx.p_s, ctx.p_pos):
		stats["suppressed"] = int(stats["suppressed"]) + 1
		_speed_t = 0.0
		return
	if _report("speeding", true):
		_speed_t = 0.0
	else:
		_speed_t = SPEED_TIME * 0.6


## The place (road index, metres along it, position) is on the stretch of a radar event or on the run-up to it.
## No posts are parked there either (police_patrols.gd).
func in_radar_zone(road: int, s: float, pos: Vector3) -> bool:
	if not _radar_built:
		_build_radar_zones()
	if road >= 0 and _radar_spans.has(road):
		for span: Vector2 in _radar_spans[road]:
			if s >= span.x and s <= span.y:
				return true
	for q in _radar_pts:
		if Vector2(q.x - pos.x, q.z - pos.z).length() < RADAR_RUN:
			return true
	return false


func _build_radar_zones() -> void:
	var acts: Node = Game.activities
	if acts == null or not acts.has_method("get_activity_list"):
		_radar_built = true
		return
	var list: Array = acts.call("get_activity_list")
	if list.is_empty():
		return   # not built yet
	_radar_built = true
	for row: Dictionary in list:
		if not RADAR_KINDS.has(StringName(row.get("kind", &""))):
			continue
		var r: RoadNetwork.Road = ctx.net.get_road(String(row.get("road", "")))
		var gates: Array = row.get("gates", [])
		if r == null or gates.is_empty():
			_radar_pts.append(row.get("position", Vector3.ZERO))
			continue
		var a := INF
		var b := -INF
		for g: float in gates:
			a = minf(a, g)
			b = maxf(b, g)
		a -= RADAR_RUN
		b += RADAR_RUN
		var spans: Array = _radar_spans.get(r.idx, [])
		spans.append(Vector2(a, b))
		if r.loop:
			# A loop road: the run-up may reach across the seam.
			var length := float(r.pos.size()) * r.ds
			if a < 0.0:
				spans.append(Vector2(a + length, length))
			if b > length:
				spans.append(Vector2(0.0, b - length))
		_radar_spans[r.idx] = spans


# ------------------------------------------------------------------ wrong way, pavement

func _check_lane(dt: float) -> void:
	if ctx.p_road < 0:
		_wrong_t = 0.0
		_pave_t = 0.0
		return
	var r: RoadNetwork.Road = ctx.net.roads[ctx.p_road]
	var half := r.width * 0.5
	# Against the traffic: the oncoming half of a two-way road, or a one-way street the wrong way round.
	var wrong := false
	if r.traffic and ctx.p_on_road and ctx.p_speed > WRONG_WAY_SPEED and absf(ctx.p_lat) < half:
		if r.oneway:
			wrong = ctx.p_dir < 0
		else:
			wrong = ctx.p_lat * float(ctx.p_dir) < -maxf(r.median * 0.5, 0.0) - 1.1
	if wrong:
		_wrong_t += dt
		if _wrong_t > WRONG_WAY_TIME:
			_wrong_t = 0.0 if _report("wrong_way") else WRONG_WAY_TIME * 0.6
	else:
		_wrong_t = maxf(_wrong_t - dt * 1.5, 0.0)
	# The pavement of a city street: beyond the kerb, at speed.
	var on_pave := r.walk > 0.0 and ctx.p_speed > PAVEMENT_SPEED and absf(ctx.p_lat) > half + 0.5 \
		and absf(ctx.p_lat) < half + r.walk + 0.6
	if on_pave:
		_pave_t += dt
		if _pave_t > PAVEMENT_TIME:
			_pave_t = 0.0 if _report("pavement") else PAVEMENT_TIME * 0.5
	else:
		_pave_t = maxf(_pave_t - dt, 0.0)


# ------------------------------------------------------------------ red light

## The player crosses the stop line of a signalled city node while its head shows red. The approach (road, end,
## line, signal) is remembered while the car drives at the line; the crossing is the moment the car is over the
## line, wherever the road finder puts it then (inside a node a car is on no road at all).
func _check_red_light() -> void:
	if _red_road >= 0:
		var rel := ctx.p_pos - _red_line
		var along := rel.dot(_red_out)
		var side := absf(rel.dot(_red_out.cross(Vector3.UP)))
		if along >= 0.0:
			var ran := _red_state == CitySignals.RED and along < 8.0 and side < 14.0 and ctx.p_speed > RED_SPEED
			_red_road = -1
			if ran:
				_report("red_light")
			return
		if along < -36.0 or side > 22.0:
			_red_road = -1
	var road := ctx.p_road if ctx.p_on_road else -1
	if road < 0:
		return
	if _red_road >= 0 and road != _red_road:
		# In the junction the nearest road may already be the crossing one: the approach that is being watched
		# stays the one that counts until its line is crossed or left behind.
		return
	var r: RoadNetwork.Road = ctx.net.roads[road]
	var end := 1 if ctx.p_dir > 0 else 0
	var je: Dictionary = r.j_end if end == 1 else r.j_start
	if not r.city or r.loop or not je.has("node"):
		return
	var length := float(r.pos.size() - 1) * r.ds
	var dist := (length - ctx.p_s) if end == 1 else ctx.p_s
	if dist < 0.3 or dist > 30.0:
		return
	var fresh := road != _red_road or end != _red_end
	if fresh:
		_red_road = road
		_red_end = end
		_red_line = r.pos[r.pos.size() - 1] if end == 1 else r.pos[0]
		_red_out = r.flat_tangent_at(length if end == 1 else 0.0) * (1.0 if end == 1 else -1.0)
	_red_tick += 1
	if fresh or _red_tick % 4 == 0:
		_red_state = _head_state(r, end, String(je["node"]))


func _head_state(r: RoadNetwork.Road, end: int, node_id: String) -> int:
	var city: Node = Game.city
	if city == null:
		return -1
	var sig: CitySignals = city.get("signals")
	if sig == null or not sig.has(node_id) or sig.flashing(node_id):
		return -1
	var nd: Dictionary = city.call("node", node_id)
	var arm := CityRules.arm_index(nd, r.id, end)
	return sig.head_state(node_id, arm) if arm >= 0 else -1


# ------------------------------------------------------------------ collisions

func _on_impact(strength: float, pos: Vector3) -> void:
	if _impacts.size() < 4 and _car != null and is_instance_valid(_car):
		# The bodies are noted now: by the next tick the cars may have bounced apart.
		_impacts.append({"strength": strength, "position": pos, "velocity": ctx.p_vel, "bodies": _car.get_colliding_bodies()})


func _check_impacts() -> void:
	if _impacts.is_empty():
		return
	var list := _impacts.duplicate()
	_impacts.clear()
	if _car == null or not is_instance_valid(_car):
		return
	var now: Array = _car.get_colliding_bodies()
	for hit: Dictionary in list:
		var bodies: Array = []
		for b: Variant in (hit["bodies"] as Array) + now:
			if is_instance_valid(b) and not bodies.has(b):
				bodies.append(b)
		_classify(hit, bodies)


func _classify(hit: Dictionary, bodies: Array) -> void:
	var strength: float = hit["strength"]
	var pos: Vector3 = hit["position"]
	var vel: Vector3 = hit["velocity"]
	# A police car?
	var unit := _unit_at(pos, bodies)
	if unit != null:
		var mine := _closing(_p_vels, vel, unit.car.global_position)
		var theirs := _closing(_u_vels.get(unit.uid, []), unit.car.linear_velocity, ctx.p_pos, unit.car.global_position)
		# A bump at walking pace (pulling over, boxed in) and a hit by a unit that attacks are not the player's doing.
		var fault := mine >= BUMP_SPEED and mine > theirs + 0.8 and unit.attack_t <= 0.0
		_note_hit("police %.1f at %.0f km/h%s" % [strength, mine * 3.6, "" if fault else " (not the player's fault)"])
		if strength >= POLICE_STRENGTH and fault:
			_report("hit_police", false, false)
		return
	# A civilian vehicle: promoted traffic (a CarController), kinematic or parked traffic (layer 4).
	for b: Variant in bodies:
		var body := b as CollisionObject3D
		if body == null or (body.collision_layer & 4) == 0:
			continue
		if body is CarController and (body as CarController).has_meta(&"police"):
			continue
		if body.global_position.distance_to(pos) > 7.0:
			continue
		var bv := Vector3.ZERO
		if body is RigidBody3D:
			bv = (body as RigidBody3D).linear_velocity
		elif body is AnimatableBody3D:
			bv = _traffic_velocity(body.global_position)
		var fault := _player_at_fault(vel, bv, body.global_position)
		_note_hit("vehicle %.1f%s" % [strength, "" if fault else " (not the player's fault)"])
		if strength >= RAM_STRENGTH and fault:
			_report("ram_civilian")
		return
	var tv := _traffic_near(pos)
	if not tv.is_empty():
		var fault2 := _player_at_fault(vel, tv["velocity"], tv["position"])
		_note_hit("traffic %.1f%s" % [strength, "" if fault2 else " (not the player's fault)"])
		if strength >= RAM_STRENGTH and fault2:
			_report("ram_civilian")
		return
	_note_hit("other %.1f" % strength)
	# Street furniture, walls, barriers (not the ground, not a road surface).
	if strength < PROPERTY_STRENGTH:
		return
	for b2: Variant in bodies:
		var sb := b2 as StaticBody3D
		if sb == null or (sb.collision_layer & 4) != 0:
			continue
		if sb.has_meta(&"terrain") or sb.has_meta(&"road") or sb.has_meta(&"surface"):
			continue
		_note_hit("property %.1f" % strength)
		_report("property")
		return


func _note_hit(what: String) -> void:
	hits.append(what)
	if hits.size() > 8:
		hits.pop_front()


## The police unit that was hit: among the colliding bodies, or the one nearest to the contact point.
func _unit_at(pos: Vector3, bodies: Array) -> Unit:
	var best: Unit = null
	var best_d := 4.5
	for u in ctx.units:
		if not u.valid():
			continue
		if bodies.has(u.car):
			return u
		var d := u.car.global_position.distance_to(pos)
		if d < best_d and bodies.is_empty():
			best_d = d
			best = u
	return best


func _traffic_velocity(pos: Vector3) -> Vector3:
	var tv := _traffic_near(pos)
	return tv["velocity"] if not tv.is_empty() else Vector3.ZERO


func _traffic_near(pos: Vector3) -> Dictionary:
	var t: Node = Game.traffic
	if t == null or not t.has_method("obstacles_near"):
		return {}
	var best := {}
	var best_d := INF
	for o: Dictionary in t.call("obstacles_near", pos, 14.0):
		# The contact point lies on the vehicle's hull: within half its length (and a little) of its centre.
		var d := (o["position"] as Vector3).distance_to(pos) - float(o.get("length", 4.5)) * 0.5
		if d < 2.2 and d < best_d:
			best_d = d
			best = {"position": o["position"], "velocity": (o["heading"] as Vector3) * float(o["speed"])}
	return best


## The player drove into the other vehicle (not the other way round): the player closes on it faster than it
## closes on the player.
func _player_at_fault(p_vel: Vector3, o_vel: Vector3, o_pos: Vector3) -> bool:
	# The player drove into the other vehicle: faster towards it than it came towards the player. A car that
	# stands or drives away is never at fault, whatever the other one does after the bounce.
	var mine := _closing(_p_vels, p_vel, o_pos)
	var theirs := _closing([], o_vel, ctx.p_pos, o_pos)
	return mine >= 1.5 and mine > theirs + 0.8


## Fastest approach (m/s) of a vehicle at `from` towards `to` over its last ticks; `from` defaults to the player.
func _closing(history: Array, now: Vector3, to: Vector3, from: Vector3 = Vector3.INF) -> float:
	var n := to - (ctx.p_pos if from == Vector3.INF else from)
	n.y = 0.0
	if n.length() < 0.2:
		return now.length()
	n = n.normalized()
	var best := now.dot(n)
	for v: Vector3 in history:
		best = maxf(best, v.dot(n))
	return best


func _keep_velocities() -> void:
	_p_vels.append(ctx.p_vel)
	if _p_vels.size() > VEL_KEEP:
		_p_vels.pop_front()
	for u in ctx.units:
		# Only a unit that can be hit within the next ticks.
		if not u.valid() or u.dist > VEL_RANGE:
			continue
		if not _u_vels.has(u.uid):
			_u_vels[u.uid] = []
		var list: Array = _u_vels[u.uid]
		list.append(u.car.linear_velocity)
		if list.size() > VEL_KEEP:
			list.pop_front()
	if _u_vels.size() > ctx.units.size() + 4:
		var live: Dictionary = {}
		for u in ctx.units:
			live[u.uid] = true
		for id: Variant in _u_vels.keys():
			if not live.has(id):
				_u_vels.erase(id)
