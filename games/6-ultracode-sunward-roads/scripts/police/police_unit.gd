extends RefCounted
## One police vehicle on the ground: a real CarController (same physics as every other car, honest stats from
## data/police/cars/*.tres) plus the state its driver (police_drive.gd), the tactics and the manager keep for it.

const Path := preload("res://scripts/police/police_path.gd")
const Lights := preload("res://scripts/police/police_lights.gd")
const EFFECTS_SCRIPT := "res://scripts/vehicle/car_effects.gd"

enum Kind { PATROL, INTERCEPTOR, SUV }
## What the unit is doing for the manager.
enum Job {
	CRUISE,      # ambient patrol on the roads, obeys the rules
	POST,        # parked ambush post
	PURSUE,      # chasing the player (role says how)
	SEARCH,      # driving to a search point
	BLOCK,       # roadblock car: stands where it was put
	LEAVE,       # driving off after the chase, despawns out of view
}
enum Role { LEAD, FLANK_L, FLANK_R, HEAD_ON, BOX_FRONT }

## Interior, steering wheel and brake calipers of a police car are drawn up to this distance.
const DETAIL_RANGE := 45.0
const KIND_IDS: Array[String] = ["police_patrol", "police_interceptor", "police_suv"]
## Garage models standing in while a police model is not imported yet (development only).
const STAND_INS: Array[String] = ["aurelia_sedan", "castellan_gt", "ridgeback_sx"]

static var _data_cache: Dictionary = {}

var uid: int = 0
var kind: int = Kind.PATROL
var car: CarController
var lights: Lights
var job: int = Job.CRUISE
var role: int = Role.LEAD

# --- goal (set by the manager / tactics) ---
## Where the unit drives to, and the velocity of that target (a chased car).
var goal: Vector3 = Vector3.ZERO
var goal_vel: Vector3 = Vector3.ZERO
## Stop at the goal (posts, roadblocks, boxing in) instead of driving through it.
var stop_at_goal: bool = false
## Speed limit set by the job (m/s): patrol cruising, search pace.
var speed_cap: float = 90.0
## Obey road speed limits and signals (cruise).
var lawful: bool = false
## Distance the unit keeps behind its goal when it follows a car (m, bumper to bumper).
var keep_gap: float = 7.0
## The driver may touch the player (PIT, nudge, block); otherwise the player is an obstacle like any car.
var contact_ok: bool = false
## Share of the cornering grip the speed plan uses (1 = a police driver; the test fugitive drives a little below).
var plan_scale: float = 1.0
## Keep station on the goal (a car that is followed); false while driving to where the player was last seen.
var station: bool = true

# --- driver state (police_drive.gd) ---
var path: Path = Path.new()
var path_i: int = 0
var shift: float = 0.0
var shift_want: float = 0.0
var obstacle_v: float = INF
var avoid_steer: float = 0.0
var wall_v: float = INF
## What the wall rays found last (debugging, filled when the driver's `debug` is on).
var wall_what: String = ""
var replan_t: float = 0.0
var scan_t: float = 0.0
var hold: bool = false
var reverse_t: float = 0.0
var reverse_steer: float = 0.0
var stuck_t: float = 0.0
var stuck_count: int = 0
## How long the unit has stood behind something that does not move (police_drive.gd: the way round it).
var boxed_t: float = 0.0
## How long the unit has been turning round (police_drive.gd: a long turn is taken at walking pace).
var turn_t: float = 0.0
## Seconds a turn round has been put off to let colleagues pass (see PoliceDrive.YIELD_MAX).
var yield_t: float = 0.0
var flip_t: float = 0.0
var wet_t: float = 0.0
var want_v: float = 0.0
## The wanted speed without the traffic on the unit's line: what another line can be worth at most.
var free_v: float = 0.0
## What limits the speed right now (for traces): 0 plan, 1 job cap, 2 traffic, 3 wall, 4 signal, 5 stop, 6 station
## behind the chased car, 7 turning round, 8 reversing, 9 standing, 10 lining up with the road after a turn,
## 11 letting colleagues pass before a turn round.
var why: int = 0
var on_road: bool = true
var road_idx: int = -1
var road_i: int = 0
var road_dir: int = 1
## A lawful patrol far beyond the view distance is carried along its lane instead of being simulated
## (police_drive.gd: rails()): its speed there and the height of the body above the lane line.
var rails: bool = false
var rail_v: float = 0.0
var rail_h: float = 0.5
var rail_dt: float = 0.0
## Metres along the current path (negative: short of its first point); rail_new: the path was planned anew.
var rail_s: float = 0.0
var rail_new: bool = true
## Ticks until the rail speed is thought over again (police_drive.gd: rails()).
var rail_think: int = 0
## Far from the camera the car casts no shadow (it is a few pixels tall there).
var far_look: bool = false
var _casters: Array[GeometryInstance3D] = []

# --- manager state ---
var disabled: bool = false
var disabled_reason: String = ""
var unseen_t: float = 0.0
var sees_player: bool = false
var see_t: float = 0.0
var dist: float = INF
var attack_cd: float = 0.0
var attack_t: float = 0.0
## The running attack is a PIT (else a side nudge), and the side of the player it comes from (+1 right).
var attack_pit: bool = false
var attack_side: float = 1.0
## Place in the pursuit order (0 = nearest to the player).
var rank: int = 0
var age: float = 0.0
var search_point: Vector3 = Vector3.INF
var hits_on_player: int = 0
var phys_point: Vector3 = Vector3.INF


static func car_data(k: int) -> CarData:
	var id := KIND_IDS[k]
	if _data_cache.has(id):
		return _data_cache[id]
	var d: CarData = null
	var path := "res://data/police/cars/%s.tres" % id
	if ResourceLoader.exists(path):
		d = (load(path) as CarData).duplicate()
	if d == null:
		var src: CarData = load("res://data/cars/%s.tres" % STAND_INS[k])
		d = src.duplicate()
		d.id = id
	if not ResourceLoader.exists(d.model_path):
		d.model_path = "res://assets/imported/cars/%s.glb" % STAND_INS[k]
	_data_cache[id] = d
	return d


func build(k: int, id: int, parent: Node) -> void:
	kind = k
	uid = id
	var cd := car_data(k)
	car = CarFactory.build(cd, {"color": Color(0.93, 0.94, 0.95), "finish": 0}, false)
	car.name = "Police_%d_%s" % [uid, cd.id]
	# The steering assist is a keyboard aid; an AI that sets the wheel angle itself drives without it (as the
	# race rivals do).
	car.assist_steer = false
	car.set_meta(&"police", true)
	var vis := car.get_node("Visual") as CarVisuals
	vis.add_headlights()
	for l in vis.headlights:
		l.distance_fade_enabled = true
		l.distance_fade_begin = 95.0
		l.distance_fade_length = 45.0
	_trim_visual(vis)
	if ResourceLoader.exists(EFFECTS_SCRIPT):
		var fx: Node = (load(EFFECTS_SCRIPT) as Script).new()
		fx.name = "CarEffects"
		car.add_child(fx)
	lights = Lights.new()
	lights.name = "PoliceLights"
	car.add_child(lights)
	lights.setup(car)
	parent.add_child(car)


## Small parts are not drawn from far away and only the body and the wheels cast a shadow: a level-5 chase puts
## nine of these cars on the screen.
func _trim_visual(vis: Node3D) -> void:
	for n in vis.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		var small := nm.begins_with("Interior") or nm.begins_with("SteeringWheel") or nm.begins_with("Caliper")
		if small:
			mi.visibility_range_end = DETAIL_RANGE
			mi.visibility_range_end_margin = 6.0
		if small or nm.begins_with("Lights_") or nm.begins_with("Strobes") or nm.begins_with("Glass") or nm.begins_with("Lightbar"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func free_car() -> void:
	if car != null and is_instance_valid(car):
		car.queue_free()
	car = null


func valid() -> bool:
	return car != null and is_instance_valid(car) and not car.is_queued_for_deletion()


func position() -> Vector3:
	return car.global_position


func forward() -> Vector3:
	var f := -car.global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


## Puts the car on the ground at pos facing fwd, moving at `speed` (a spawn out of the player's view).
func place(pos: Vector3, fwd: Vector3, speed := 0.0) -> void:
	var f := Vector3(fwd.x, 0.0, fwd.z).normalized()
	if f.length() < 0.1:
		f = Vector3.FORWARD
	car.place_at(Transform3D(Basis.looking_at(f, Vector3.UP), pos + Vector3.UP * 0.4), f * speed)
	path.clear()
	path_i = 0
	shift = 0.0
	shift_want = 0.0
	replan_t = 0.0
	stuck_t = 0.0
	reverse_t = 0.0
	boxed_t = 0.0
	turn_t = 0.0
	yield_t = 0.0
	flip_t = 0.0
	wet_t = 0.0
	hold = false
	rails = false


## On: the body is frozen and police_drive.rails() moves it. Off: back on its wheels at the speed it had.
func set_rails(on: bool) -> void:
	if on == rails or not valid():
		return
	rails = on
	if on:
		rail_v = car.linear_velocity.length()
		rail_dt = 0.0
		rail_new = true
		rail_h = 0.5
		if path.size() >= 2:
			var i := path.nearest_index(car.global_position, path_i)
			rail_h = clampf(car.global_position.y - path.target(i, path.project(car.global_position, i, 12.0).x, shift).y, 0.2, 1.0)
		# A static body: the car's own force integration does not run, and the velocity written by rails() is
		# what the traffic and the other units read.
		car.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		car.freeze = true
	else:
		car.place_at(car.global_transform, -car.global_transform.basis.z * rail_v)


func set_far_look(on: bool) -> void:
	if on == far_look or not valid():
		return
	far_look = on
	if _casters.is_empty():
		for n in car.find_children("*", "GeometryInstance3D", true, false):
			var g := n as GeometryInstance3D
			if g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				_casters.append(g)
	for g in _casters:
		if is_instance_valid(g):
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## Out of every frozen state (rails, a parked post): the unit is a rigid body again.
func wake() -> void:
	if rails:
		set_rails(false)
	elif valid() and car.freeze:
		car.freeze = false


func set_lights(on: bool) -> void:
	if lights != null:
		lights.active = on
