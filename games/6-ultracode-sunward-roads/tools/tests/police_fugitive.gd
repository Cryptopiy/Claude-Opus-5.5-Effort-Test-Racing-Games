extends RefCounted
## Test driver for the player's car in the police tests (tools/tests/police_verify.gd): flees along a road (also a
## race route such as rt_night_run) or through a list of free waypoints, using the same path driver as the police
## (scripts/police/police_drive.gd), so it also steers round traffic and police cars. `speed` caps its pace, which
## is how a test picks a slow, an average or a fast driver.

const Unit := preload("res://scripts/police/police_unit.gd")
const Drive := preload("res://scripts/police/police_drive.gd")
const Router := preload("res://scripts/police/police_router.gd")

const AHEAD := 240.0

var u := Unit.new()
var drive := Drive.new()
var track: RoadNetwork.Road
var dir: int = 1
var speed: float = 40.0
var points: Array[Vector3] = []
var point_i: int = 0
var active: bool = false
var finished: bool = false
## Pulling over (park()): braking to a standstill, then held on the handbrake.
var _stopping: bool = false
## After stop(): the car is held still until a test writes the inputs itself (a pedal left pressed would select
## reverse after a quarter of a second and back the car away while the test waits for something).
var _resting: bool = false
var _mine := Vector4.ZERO
## A track that ends stops the car there; otherwise the car roams on from the end of the track.
var stop_at_end: bool = false
var _ti: int = -1
## Roaming: no fixed track, keeps picking a road position some hundred metres ahead (endless flight).
var roaming: bool = false
var _roam_goal: Vector3 = Vector3.INF
var _rng := RandomNumberGenerator.new()


func setup(car: CarController, net: RoadNetwork, router: Router, world: World, police_units: Array[Unit]) -> void:
	u.car = car
	u.kind = Unit.Kind.SUV
	u.job = Unit.Job.CRUISE
	u.uid = 9000
	u.plan_scale = 0.9
	drive.setup(net, router, world)
	drive.units = police_units
	car.assist_steer = false


func follow(road: RoadNetwork.Road, direction: int) -> void:
	track = road
	roaming = false
	dir = direction
	points.clear()
	_ti = -1
	active = true
	_stopping = false
	finished = false
	u.replan_t = 0.0


func go(pts: Array[Vector3]) -> void:
	track = null
	roaming = false
	points = pts
	point_i = 0
	active = true
	_stopping = false
	finished = false
	u.replan_t = 0.0


## Flees along the road network without a fixed route: at every fork the way that keeps the heading best.
func roam() -> void:
	track = null
	points.clear()
	roaming = true
	_roam_goal = Vector3.INF
	active = true
	_stopping = false
	finished = false
	u.replan_t = 0.0


func _pick_roam_goal(pos: Vector3) -> void:
	drive.locate(u)
	if u.road_idx < 0:
		var back := drive.router.nearest(pos, 800.0, 1.0e6)
		_roam_goal = back["position"] if not back.is_empty() else pos
		return
	var heading := u.forward()
	var best := -INF
	var far := 0.0
	for e in drive.router.fan(u.road_idx, u.road_i, 340.0, 16):
		var p: Vector3 = drive.net.roads[e[0]].pos[e[1]]
		var rel := p - pos
		rel.y = 0.0
		if rel.length() < 120.0:
			# A dead end: the farthest point there is, when nothing better turns up.
			if best == -INF and rel.length() > far:
				far = rel.length()
				_roam_goal = p
			continue
		var score := rel.normalized().dot(heading) + _rng.randf() * 0.35
		if score > best:
			best = score
			_roam_goal = p


## The driver lets go: the route is dropped and the car is braked to a standstill and held there, until a test
## that drives by hand writes the inputs itself.
func stop() -> void:
	active = false
	_stopping = false
	_resting = true
	u.car.in_steer = 0.0
	_hold_still()


## Pulls over: brakes to a standstill on the route it was driving and stays there on the handbrake (a held brake
## pedal would select reverse, and the handbrake at speed would spin the car).
func park() -> void:
	_stopping = true


func _hold_still() -> void:
	var v := u.car.forward_speed
	u.car.in_throttle = 0.0
	u.car.in_brake = 1.0 if v > 1.2 else 0.0
	if absf(v) < 3.0:
		u.car.in_handbrake = 1.0
		u.car.in_steer = 0.0
	else:
		u.car.in_handbrake = 0.0
	_mine = Vector4(u.car.in_throttle, u.car.in_brake, u.car.in_steer, u.car.in_handbrake)


func tick(dt: float, space: PhysicsDirectSpaceState3D) -> void:
	if u.car == null or not is_instance_valid(u.car):
		return
	if not active:
		if _stopping:
			_hold_still()
		elif _resting:
			if Vector4(u.car.in_throttle, u.car.in_brake, u.car.in_steer, u.car.in_handbrake) != _mine:
				# Somebody else drives now.
				_resting = false
			else:
				_hold_still()
		return
	_resting = false
	var pos := u.car.global_position
	u.speed_cap = speed
	u.stop_at_goal = false
	u.lawful = false
	if track != null:
		var n := track.pos.size()
		var lo := 0
		var hi := n
		if _ti >= 0:
			lo = _ti - 8
			hi = _ti + 40
		var bd := INF
		for k in range(lo, hi):
			var i := posmod(k, n) if track.loop else clampi(k, 0, n - 1)
			var d := Vector2(track.pos[i].x - pos.x, track.pos[i].z - pos.z).length_squared()
			if d < bd:
				bd = d
				_ti = i
		var gi := _ti + dir * int(AHEAD / track.ds)
		if track.loop:
			gi = posmod(gi, n)
		else:
			var left := float(n - 1 - _ti if dir > 0 else _ti) * track.ds
			if not stop_at_end and left < maxf(u.car.speed_ms * u.car.speed_ms / 14.0, 6.0 * track.ds):
				# The road ends within braking distance: from here on the way is chosen fork by fork.
				roam()
				return
			if stop_at_end and ((dir > 0 and _ti >= n - 6) or (dir < 0 and _ti <= 5)):
				finished = true
			gi = clampi(gi, 0, n - 1)
		u.goal = track.pos[gi]
		u.stop_at_goal = finished
	elif roaming:
		if _roam_goal == Vector3.INF or Vector2(pos.x - _roam_goal.x, pos.z - _roam_goal.z).length() < 150.0:
			_pick_roam_goal(pos)
		u.goal = _roam_goal
	elif not points.is_empty():
		if pos.distance_to(points[point_i]) < 14.0:
			if point_i < points.size() - 1:
				point_i += 1
			else:
				finished = true
		u.goal = points[point_i]
		u.stop_at_goal = finished
	u.replan_t -= dt
	u.scan_t -= dt
	if u.replan_t <= 0.0:
		u.replan_t = 0.4
		drive.replan(u)
	if u.scan_t <= 0.0:
		u.scan_t = Drive.SCAN_PERIOD
		drive.scan(u, space)
	drive.drive(u, dt)
	if _stopping:
		_hold_still()
