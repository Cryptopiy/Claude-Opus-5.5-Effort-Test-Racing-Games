extends RefCounted
## Ambient police outside a chase: patrol cars that cruise the roads and obey the rules, and ambush posts (a car
## parked at the roadside with a radar) on the player's way. How many there are follows the "Police" setting.
## They are the witnesses of police_witness.gd; when a chase starts the manager enlists the ones nearby.
## Everything appears and disappears out of the player's view (police_spawner.gd).

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const Spawner := preload("res://scripts/police/police_spawner.gd")

## Per "Police" setting (off, rare, normal, often): patrols and posts kept round the player, seconds between
## two arrivals (min, max).
const PATROLS: Array[int] = [0, 1, 2, 3]
const POSTS: Array[int] = [0, 1, 1, 2]
const PATROL_GAP: Array[Vector2] = [Vector2.ZERO, Vector2(70.0, 130.0), Vector2(28.0, 55.0), Vector2(12.0, 24.0)]
const POST_GAP: Array[Vector2] = [Vector2.ZERO, Vector2(150.0, 240.0), Vector2(70.0, 120.0), Vector2(35.0, 60.0)]
const DROP_DIST := 560.0
const PATROL_LIFE := 240.0
const POST_BEHIND := 220.0
const ROAM_AHEAD := 340.0
## Seconds between two looks at where a patrol roams next and whether a post has been left behind.
const LOOK_PERIOD := 0.1

var mgr: Node
var ctx: Ctx
var stats := {"patrols": 0, "posts": 0, "post_fail": 0}
var _patrol_t: float = 6.0
var _post_t: float = 18.0
var _event: bool = false
var _look_t: float = 0.0


func setup(manager: Node) -> void:
	mgr = manager
	ctx = manager.get("ctx")


func reset() -> void:
	_patrol_t = 6.0
	_post_t = 18.0


func on_chase_end() -> void:
	_patrol_t = maxf(_patrol_t, 25.0)
	_post_t = maxf(_post_t, 40.0)


func update(dt: float) -> void:
	var freq: int = mgr.get("frequency")
	var patrols := 0
	var posts := 0
	var acts: Node = Game.activities
	var event := acts != null and acts.get("session") != null
	_look_t -= dt
	var look := _look_t <= 0.0 or event != _event
	if look:
		_look_t = LOOK_PERIOD
	for u: Unit in (ctx.units.duplicate() if look else ctx.units):
		if not u.valid() or u.disabled:
			continue
		if u.job == Unit.Job.CRUISE:
			patrols += 1
			if look:
				_cruise(u, event)
		elif u.job == Unit.Job.POST:
			posts += 1
			if look:
				_stand_post(u, event)
	_event = event
	if not bool(mgr.get("ambient")) or freq <= 0 or event or bool(mgr.call("in_chase")) or float(mgr.get("grace_t")) > 0.0:
		return
	_patrol_t -= dt
	if _patrol_t <= 0.0:
		_patrol_t = 2.0
		if patrols < PATROLS[freq] and _spawn_patrol():
			_patrol_t = ctx.rng.randf_range(PATROL_GAP[freq].x, PATROL_GAP[freq].y)
	_post_t -= dt
	if _post_t <= 0.0:
		_post_t = 3.0
		if posts < POSTS[freq] and _spawn_post():
			_post_t = ctx.rng.randf_range(POST_GAP[freq].x, POST_GAP[freq].y)


# ------------------------------------------------------------------ patrols

func _spawn_patrol() -> bool:
	var spawner: Spawner = mgr.get("spawner")
	var spot := spawner.find_spot(ctx.rng.randf_range(300.0, 440.0), 0)
	if spot.is_empty() or in_fen(spot["position"]):
		return false
	var kind := Unit.Kind.PATROL if ctx.rng.randf() < 0.8 else Unit.Kind.SUV
	var u := spawner.spawn(kind, spot)
	u.job = Unit.Job.CRUISE
	u.lawful = true
	u.speed_cap = 60.0
	u.stop_at_goal = false
	u.goal = Vector3.ZERO
	u.set_lights(false)
	stats["patrols"] = int(stats["patrols"]) + 1
	return true


## A patrol keeps driving: at every fork the way that keeps its heading. Old and far ones leave.
func _cruise(u: Unit, event: bool) -> void:
	var spawner: Spawner = mgr.get("spawner")
	if (u.dist > DROP_DIST or event) and spawner.remove(u):
		return
	var pos := u.car.global_position
	if u.age > PATROL_LIFE or event or in_fen(pos):
		mgr.call("dismiss", u)
		return
	if u.goal != Vector3.ZERO and Vector2(pos.x - u.goal.x, pos.z - u.goal.z).length() > 130.0:
		return
	if u.road_idx < 0:
		var back := ctx.router.nearest(pos, 600.0, 1.0e6)
		if not back.is_empty():
			u.goal = back["position"]
		return
	var heading := u.forward()
	var best := -INF
	for e in ctx.router.fan(u.road_idx, u.road_i, ROAM_AHEAD, 12):
		var r: RoadNetwork.Road = ctx.net.roads[e[0]]
		var p := r.pos[e[1]]
		var rel := p - pos
		rel.y = 0.0
		if rel.length() < 110.0 or WorldLayout.is_rally(r.cls) or in_fen(p):
			continue
		# Patrols keep to the roads that carry traffic.
		var score := rel.normalized().dot(heading) + ctx.rng.randf() * 0.5 + (0.0 if r.traffic else -1.5)
		if score > best:
			best = score
			u.goal = p
	u.replan_t = 0.0


## Murkholm Fen has no patrols (a chase may still follow the player in; RallyWorld.inside).
func in_fen(p: Vector3) -> bool:
	var w: Node = Game.world
	var rw: Variant = w.get("rally") if w != null else null
	return rw != null and bool(rw.call("inside", p.x, p.z))


# ------------------------------------------------------------------ posts

## Parks a patrol car at the roadside some hundred metres along the player's predicted way.
func _spawn_post() -> bool:
	if ctx.p_road < 0 or not ctx.p_on_road or ctx.p_speed < 8.0:
		return false
	var legs := ctx.router.ahead(ctx.p_road, ctx.p_i, ctx.p_dir, ctx.rng.randf_range(400.0, 560.0))
	if legs.is_empty():
		return false
	var leg := legs[legs.size() - 1]
	var r: RoadNetwork.Road = ctx.net.roads[leg[0]]
	var i := leg[2]
	var d := leg[3]
	var n := r.pos.size()
	if not r.traffic or (not r.loop and (i < 5 or i > n - 6)) or (r.flags[i] & 3) != 0:
		return _post_failed()
	var s := float(i) * r.ds
	# On the shoulder (or the parking strip, or the edge of the lane) on the right of the travel direction.
	var lat := r.width * 0.5 - 1.15
	if r.park > 0.0:
		lat = r.width * 0.5 - r.park * 0.5
	elif r.shoulder >= 1.6:
		lat = r.width * 0.5 + minf(r.shoulder, 2.6) * 0.5
	var pos := r.surface_point(s, lat * float(d))
	var fwd := r.flat_tangent_at(s) * float(d)
	# A speed trap is no place for a police radar.
	var witness: Variant = (mgr.get("parts") as Dictionary).get("witness")
	if witness != null and bool(witness.call("in_radar_zone", leg[0], s, pos)):
		return _post_failed()
	var spawner: Spawner = mgr.get("spawner")
	if pos.distance_to(ctx.p_pos) < 300.0:
		return _post_failed()
	if pos.distance_to(ctx.p_pos) < Spawner.FAR_OK and ctx.in_view(pos):
		return _post_failed()
	if ctx.world.water_level_at(pos.x, pos.z) > pos.y - 0.3 or absf(ctx.world.height_at(pos.x, pos.z) - pos.y) > 1.4:
		return _post_failed()
	for w in ctx.units:
		if w.valid() and w.car.global_position.distance_to(pos) < 60.0:
			return _post_failed()
	var t: Node = Game.traffic
	if t != null and t.has_method("spot_margin") and float(t.call("spot_margin", pos, fwd, false)) < 4.0:
		return _post_failed()
	var u := spawner.spawn(Unit.Kind.PATROL, {"position": pos, "forward": fwd, "speed": 0.0})
	u.job = Unit.Job.POST
	u.lawful = true
	u.set_lights(false)
	u.car.in_throttle = 0.0
	u.car.in_brake = 0.3
	u.car.in_handbrake = 1.0
	stats["posts"] = int(stats["posts"]) + 1
	return true


func _post_failed() -> bool:
	stats["post_fail"] = int(stats["post_fail"]) + 1
	return false


## A post that the player has left behind (or that is far off its way) is taken away out of view.
func _stand_post(u: Unit, event: bool) -> void:
	var rel := u.car.global_position - ctx.p_pos
	var behind := rel.dot(ctx.p_fwd) < -30.0 and u.dist > POST_BEHIND
	if behind or u.dist > DROP_DIST + 150.0 or event or u.age > 300.0:
		(mgr.get("spawner") as Spawner).remove(u)
