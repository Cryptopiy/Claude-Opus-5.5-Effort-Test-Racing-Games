extends RefCounted
## Brings police cars into the world and takes them out again, always where the player cannot see it:
## a spawn spot is a road position some hundred metres of driving away from the player that the camera does not
## show (outside the frustum, or hidden by terrain / buildings) and that is clear of traffic and other units.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")

## Straight-line distance a spawn keeps from the player, whatever the road distance is.
const MIN_STRAIGHT := 130.0
## A spot the camera could see is still allowed this far away (a few pixels in the haze, like traffic spawns).
const FAR_OK := 420.0
const UNIT_CLEAR := 28.0
const FAST_PLAYER := 25.0
## A spot on another road than the player's lies just past a junction the unit has to turn at on its way back: it
## starts no faster than it can brake for that turn (at road pace it overshoots and has to turn round).
const JUNCTION_V := 5.0
const JUNCTION_BRAKE := 4.0
const TRAFFIC_CLEAR := 7.0
const DIST_STEPS: Array[float] = [1.0, 1.3, 0.8, 1.7]

var ctx: Ctx
var _next_uid: int = 1
## Counters for the tests: spawns, spawns that were in view (must stay 0), removals in view (must stay 0).
var stats := {"spawned": 0, "spawn_in_view": 0, "removed": 0, "removed_in_view": 0, "no_spot": 0}


func setup(c: Ctx) -> void:
	ctx = c
	# The car scenes are read here, while the game still loads: the first unit of a kind costs no disk read in
	# the middle of a chase.
	for k in Unit.KIND_IDS.size():
		CarFactory.load_model(Unit.car_data(k).model_path)


## Creates a unit at a spot ({position, forward, speed}) and returns it.
func spawn(kind: int, spot: Dictionary) -> Unit:
	var u := Unit.new()
	u.build(kind, _next_uid, ctx.root)
	_next_uid += 1
	u.place(spot["position"], spot["forward"], float(spot.get("speed", 0.0)))
	ctx.units.append(u)
	stats["spawned"] += 1
	if ctx.in_view(spot["position"]) and (spot["position"] as Vector3).distance_to(ctx.p_pos) < FAR_OK:
		stats["spawn_in_view"] += 1
	return u


## Road spot `dist` metres of driving from the player. side: +1 ahead of the player's travel, -1 behind, 0 any.
## Returns {} when nothing suitable exists right now (the caller tries again later).
func find_spot(dist: float, side: int, origin_road := -1, origin_i := 0) -> Dictionary:
	var road := origin_road
	var at := origin_i
	if road < 0:
		road = ctx.p_road
		at = ctx.p_i
	if road < 0:
		var res := ctx.router.nearest(ctx.p_pos, 500.0, 1.0e6)
		if res.is_empty():
			return {}
		road = (res["road"] as RoadNetwork.Road).idx
		at = int(res["index"])
	var heading := ctx.p_vel
	heading.y = 0.0
	heading = heading.normalized() if heading.length() > 3.0 else ctx.p_fwd
	var fast := ctx.p_speed > FAST_PLAYER
	var best := {}
	var best_score := -INF
	# First the wanted side only, then anywhere.
	for attempt: int in ([0, 1, 2, 3, 4, 5, 6, 7] if side != 0 else [4, 5, 6, 7]):
		var d := dist * DIST_STEPS[attempt % 4]
		var strict := attempt < 4
		for e in ctx.router.fan(road, at, d, 16):
			var spot := _spot(e)
			if spot.is_empty():
				continue
			if int(spot["road"]) != road:
				spot["speed"] = minf(float(spot["speed"]), sqrt(JUNCTION_V * JUNCTION_V + 2.0 * JUNCTION_BRAKE * maxf(float(e[3]) - 8.0, 0.0)))
			var pos: Vector3 = spot["position"]
			var rel := pos - ctx.p_pos
			rel.y = 0.0
			var straight := rel.length()
			if straight < MIN_STRAIGHT:
				continue
			if straight < FAR_OK and ctx.in_view(pos):
				continue
			var ahead := rel.normalized().dot(heading)
			if strict and ahead * float(side) < 0.2:
				continue
			# Behind a fast player only their own road will do: a unit that first has to take a junction at walking
			# pace is 300 m back and out of sight before it is up to speed.
			if strict and side < 0 and fast and int(spot["road"]) != road:
				continue
			var score := -absf(straight - dist) * 0.01 + ctx.rng.randf() * 0.3
			if side != 0:
				score += ahead * float(side) * 2.0
			# A road that leads straight at the player beats one that reaches them round a junction.
			score += (spot["forward"] as Vector3).dot(-rel.normalized()) * 0.6 + (0.5 if int(spot["road"]) == road else 0.0)
			if score > best_score:
				best_score = score
				best = spot
		if not best.is_empty():
			break
	if best.is_empty():
		stats["no_spot"] += 1
	return best


## Spot on the lane that leads back to the fan's origin, or {} when it is not usable.
func _spot(e: PackedInt32Array) -> Dictionary:
	var r: RoadNetwork.Road = ctx.net.roads[e[0]]
	var i := e[1]
	var n := r.pos.size()
	if not r.loop and (i < 3 or i > n - 4):
		return {}
	if (r.flags[i] & 3) != 0:
		return {}   # not on a bridge or in a tunnel
	var dir := -e[2]
	var s := float(i) * r.ds
	var lat := 0.0
	if r.traffic:
		lat = r.lane_offset(1) if r.oneway else r.lane_offset(1) * float(dir)
	var pos := r.surface_point(s, lat)
	var fwd := r.flat_tangent_at(s) * float(dir)
	if ctx.world != null and ctx.world.water_level_at(pos.x, pos.z) > pos.y + 0.2:
		return {}
	for u in ctx.units:
		if u.valid() and u.car.global_position.distance_to(pos) < UNIT_CLEAR:
			return {}
	var t: Node = Game.traffic
	if t != null and t.has_method("spot_margin") and float(t.call("spot_margin", pos, fwd, false)) < TRAFFIC_CLEAR:
		return {}
	return {"position": pos, "forward": fwd, "speed": minf(r.limit / 3.6, 22.0), "road": r.idx, "index": i, "dir": dir}


## Takes a unit out of the world. Returns false (and keeps it) while the camera could see it go, unless forced.
func remove(u: Unit, force := false) -> bool:
	if u.valid():
		var seen := ctx.in_view(u.car.global_position)
		if seen and not force:
			return false
		if seen:
			stats["removed_in_view"] += 1
	u.free_car()
	ctx.units.erase(u)
	stats["removed"] += 1
	return true


func remove_all() -> void:
	for u in ctx.units.duplicate():
		u.free_car()
	ctx.units.clear()
