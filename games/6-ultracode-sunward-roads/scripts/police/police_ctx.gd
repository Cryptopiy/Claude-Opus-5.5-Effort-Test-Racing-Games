extends RefCounted
## Shared state of the police subsystem: the world, the road graph, the units and what is known about the player
## this tick. The manager owns it; every police component (driver, spawner, tactics, witness, roadblocks,
## helicopter, HUD) reads it instead of reaching into the manager.

const Unit := preload("res://scripts/police/police_unit.gd")
const Router := preload("res://scripts/police/police_router.gd")
const Level := preload("res://scripts/police/police_level.gd")

enum State { PATROL, PURSUIT, SEARCH, COOLDOWN, CLEAR }
const STATE_NAMES: Array[String] = ["PATROL", "PURSUIT", "SEARCH", "COOLDOWN", "CLEAR"]

## A point further than this from the camera never counts as "in view" for spawning and recovering units.
const VIEW_DIST := 260.0
const LOS_MASK := 1

var net: RoadNetwork
var router: Router
var world: World
## Parent of the police cars and props.
var root: Node3D
var units: Array[Unit] = []
var rng := RandomNumberGenerator.new()

var state: int = State.PATROL
var level: int = 0
var cfg: Level
var levels: Array[Level] = []

# --- the player this tick ---
var player: CarController
var p_pos: Vector3 = Vector3.ZERO
var p_vel: Vector3 = Vector3.ZERO
var p_fwd: Vector3 = Vector3.FORWARD
var p_speed: float = 0.0
## Road under (or next to) the player: index into net.roads, -1 off the network.
var p_road: int = -1
var p_i: int = 0
var p_s: float = 0.0
var p_dir: int = 1
var p_lat: float = 0.0
var p_on_road: bool = false
var p_flags: int = 0
var _road_t: float = 0.0

# --- what the police know ---
## Somebody (a unit or the helicopter) sees the player right now.
var seen: bool = false
var unseen_t: float = 0.0
## Last known position, velocity and road position of the player.
var lkp: Vector3 = Vector3.ZERO
var lkp_vel: Vector3 = Vector3.ZERO
var lkp_road: int = -1
var lkp_i: int = 0
var lkp_dir: int = 1

var space: PhysicsDirectSpaceState3D
var cam: Camera3D
var _ray := PhysicsRayQueryParameters3D.new()


func update_player(dt: float) -> void:
	p_pos = player.global_position
	p_vel = player.linear_velocity
	p_speed = p_vel.length()
	var f := -player.global_transform.basis.z
	f.y = 0.0
	p_fwd = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	_road_t -= dt
	if _road_t <= 0.0:
		_road_t = 0.1
		_locate_player()


func _locate_player() -> void:
	var res := router.nearest(p_pos, 45.0)
	if res.is_empty():
		p_road = -1
		p_on_road = false
		p_flags = 0
		return
	var r: RoadNetwork.Road = res["road"]
	p_road = r.idx
	p_i = int(res["index"])
	p_s = float(res["s"])
	p_lat = float(res["lateral"])
	p_on_road = absf(p_lat) < r.width * 0.5 + r.shoulder + 1.5
	p_flags = r.flag_at(p_s) if p_on_road else 0
	var t := r.flat_tangent_at(p_s)
	var v := Vector3(p_vel.x, 0.0, p_vel.z)
	var along := v.dot(t) if v.length() > 2.0 else p_fwd.dot(t)
	if absf(along) > 0.3 or v.length() <= 2.0:
		p_dir = 1 if along >= 0.0 else -1


## The player is where the police last saw them.
func mark_seen() -> void:
	lkp = p_pos
	lkp_vel = p_vel
	lkp_road = p_road
	lkp_i = p_i
	lkp_dir = p_dir


## Nothing solid (terrain, buildings, walls) between a and b.
func los(a: Vector3, b: Vector3) -> bool:
	if space == null:
		return true
	_ray.from = a
	_ray.to = b
	_ray.collision_mask = LOS_MASK
	_ray.exclude = []
	return space.intersect_ray(_ray).is_empty()


## The camera can see the point: inside the frustum (with a margin), near enough and not hidden by the terrain or
## a building. Units are only spawned, recovered or removed where this is false.
func in_view(p: Vector3, radius := 3.0) -> bool:
	if cam == null or not is_instance_valid(cam):
		return false
	var c := cam.global_position
	var d := c.distance_to(p)
	if d > VIEW_DIST:
		return false
	if d < 25.0:
		return true
	for pl: Plane in cam.get_frustum():
		if pl.distance_to(p) > radius + 2.0:
			return false
	return los(c, p + Vector3.UP * 1.2)


## Units that take part in the chase (not parked roadblock cars, not units driving away).
func chasers() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in units:
		if u.valid() and not u.disabled and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH):
			out.append(u)
	return out


func nearest_unit_dist() -> float:
	var best := INF
	for u in units:
		if u.valid() and not u.disabled and u.job != Unit.Job.LEAVE:
			best = minf(best, u.car.global_position.distance_to(p_pos))
	return best
