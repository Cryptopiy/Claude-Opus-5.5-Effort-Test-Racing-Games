extends Node
## Police checks in the real game:
##   Godot_console.exe --path . res://tools/tests/police_verify.tscn -- --part=<part> [--where=..] [--secs=..]
## Parts: chase (pursuit driving on highway / ring / city / dirt / open ground), and the parts listed in
## docs/POLICE_REPORT.md. The player's car is driven by tools/tests/police_fugitive.gd.
## Prints "[police] PASS|FAIL ..." and "failures: N" (exit code 1 on failure). Screenshots: qa_output/police/<part>/.

const Unit := preload("res://scripts/police/police_unit.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")
const Fugitive := preload("res://tools/tests/police_fugitive.gd")
const Wanted := preload("res://tools/tests/police_verify_wanted.gd")
const TacticsTest := preload("res://tools/tests/police_verify_tactics.gd")
const UiTest := preload("res://tools/tests/police_verify_ui.gd")
const WorldTest := preload("res://tools/tests/police_verify_world.gd")

var main: Node
var fails := 0
var part := "chase"
var police: Node
var ctx: Ctx
var car: CarController
var fug: Fugitive
var net: RoadNetwork
var shot_cam: Camera3D
var _shot_n := 0


func _arg(key: String, default: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
	return default


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveGame.enabled = false
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	_run.call_deferred()


func log_line(s: String) -> void:
	print("[police] ", s)


func check(ok: bool, what: String) -> void:
	log_line(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _physics_process(dt: float) -> void:
	if fug != null and fug.active and not get_tree().paused:
		fug.tick(dt, main.get_viewport().world_3d.direct_space_state if main != null else null)


## Screenshot from a camera beside the chase, looking back at the pursuers (the game camera sits behind the
## player and would not show them). mode: "back" (default), "game" (the player's own view with the HUD), "top".
## Folder of this run's screenshots and traces: qa_output/police/<part>, or qa_output/police/<tag>/<part> with
## --tag=<name> (rounds by night, in the rain and so on keep their frames apart).
func _out() -> String:
	var tag := _arg("tag", "")
	return "qa_output/police/%s" % part if tag == "" else "qa_output/police/%s/%s" % [tag, part]


func _shot(fname: String, mode := "back") -> void:
	var dir := "res://" + _out()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var prev := get_viewport().get_camera_3d()
	if mode != "game":
		if shot_cam == null:
			shot_cam = Camera3D.new()
			shot_cam.fov = 62.0
			shot_cam.far = 3000.0
			# The project interpolates physics: a camera that jumps must not glide there from its last place.
			shot_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			add_child(shot_cam)
		var f := -car.global_transform.basis.z
		f.y = 0.0
		f = f.normalized()
		var r := Vector3(-f.z, 0.0, f.x)
		var p := car.global_position
		var eye := p + f * 11.0 + r * 5.5 + Vector3.UP * 3.6
		var look := p - f * 9.0 + Vector3.UP * 0.8
		if mode == "top":
			eye = p - f * 6.0 + Vector3.UP * 38.0
			look = p - f * 5.0
		var ground: float = Game.world.height_at(eye.x, eye.z)
		eye.y = maxf(eye.y, ground + 1.6)
		eye = _clear_eye(p + Vector3.UP * 1.4, eye)
		shot_cam.global_position = eye
		shot_cam.look_at(look, Vector3.UP if mode != "top" else f)
		shot_cam.make_current()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png("%s/%s.png" % [dir, fname])
		log_line("shot %s/%s.png" % [_out(), fname])
	if mode != "game" and prev != null and is_instance_valid(prev):
		prev.make_current()
	_shot_n += 1


## The camera place pulled out of a wall, a roof or a deck: the nearest free point on the line from the car.
func _clear_eye(from: Vector3, eye: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(from, eye, 1)
	var hit: Dictionary = car.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return eye
	var at: Vector3 = hit["position"]
	return at.move_toward(from, minf(1.2, at.distance_to(from) * 0.5))


## Screenshot from a free camera at `eye` looking at `look`.
func _shot_from(fname: String, eye: Vector3, look: Vector3) -> void:
	var dir := "res://" + _out()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var prev := get_viewport().get_camera_3d()
	if shot_cam == null:
		shot_cam = Camera3D.new()
		shot_cam.fov = 62.0
		shot_cam.far = 3000.0
		# The project interpolates physics: a camera that jumps must not glide there from its last place.
		shot_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(shot_cam)
	var ground: float = Game.world.height_at(eye.x, eye.z)
	eye.y = maxf(eye.y, ground + 1.2)
	eye = _clear_eye(look + Vector3.UP * 1.0, eye)
	shot_cam.global_position = eye
	shot_cam.look_at(look, Vector3.UP)
	shot_cam.make_current()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png("%s/%s.png" % [dir, fname])
		log_line("shot %s/%s.png" % [_out(), fname])
	if prev != null and is_instance_valid(prev):
		prev.make_current()


func _boot() -> void:
	while Game.main == null or bool(Game.main.get("is_loading")) or Game.player_car == null:
		await get_tree().process_frame
	police = Game.police
	if police == null:
		check(false, "Game.police exists")
		return
	(Game.main as Node).car_input.enabled = false
	car = Game.player_car
	net = (Game.world as World).data.network
	Game.set_time_scale(0.0)
	Game.set_time_of_day(float(_arg("hour", "13")))
	Game.set_weather(_arg("weather", "clear"), true)
	Game.set_traffic_density(float(_arg("traffic", "0.6")))
	var t := 0.0
	while not bool(police.get("_setup_done")) and t < 20.0:
		await get_tree().physics_frame
		t += 1.0 / 120.0
	ctx = police.get("ctx")
	var want_car := _arg("car", "")
	if want_car != "":
		Game.spawn_car(Game.find_car_index(want_car), true)
		await get_tree().physics_frame
		car = Game.player_car
	fug = Fugitive.new()
	fug.setup(car, net, ctx.router, Game.world as World, ctx.units)
	log_line("boot ok: router nodes %d, car %s" % [ctx.router.node_count(), car.data.id])


## Puts the player into another car (a test that needs a fast or a heavy one).
func _use_car(id: String) -> void:
	if car != null and is_instance_valid(car) and car.data.id == id:
		return
	Game.spawn_car(Game.find_car_index(id), true)
	await get_tree().physics_frame
	car = Game.player_car
	fug.setup(car, net, ctx.router, Game.world as World, ctx.units)
	log_line("car: %s" % car.data.id)


## Puts the player on a road (lane of travel direction dir) and waits for the world around it.
func _place(road_id: String, s: float, dir: int) -> RoadNetwork.Road:
	var r: RoadNetwork.Road = net.get_road(road_id)
	if r == null:
		check(false, "road %s exists" % road_id)
		return null
	var lat := 0.0
	if r.traffic:
		lat = r.lane_offset(1) if r.oneway else r.lane_offset(1) * float(dir)
	var pos := r.surface_point(s, lat)
	var fwd := r.flat_tangent_at(s) * float(dir)
	(Game.main as Node).call("teleport_to", {"position": pos, "forward": fwd})
	car = Game.player_car
	fug.u.car = car
	var t := 0.0
	while t < 10.0 and not (Game.world as World).is_ready_near():
		await get_tree().process_frame
		t += get_process_delta_time()
	await _wait(1.0)
	return r


func _run() -> void:
	await _boot()
	if police != null:
		part = _arg("part", "chase")
		match part:
			"chase":
				await _part_chase()
			"look":
				await _part_look()
			"route":
				await _part_route()
			"detect", "rules", "levels", "bust", "escape", "search", "hideouts":
				await Wanted.new().run(self, part)
			"roadblock", "spikes", "heli":
				await TacticsTest.new().run(self, part)
			"hud", "console":
				await UiTest.new().run(self, part)
			"peds", "traffic", "soak", "perf", "cost", "rails":
				await WorldTest.new().run(self, part)
			_:
				check(false, "unknown part %s" % part)
	log_line("failures: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------ chase: pursuit driving

const CHASES := {
	"highway": {"road": "expressway", "s": 150.0, "dir": 1, "speed": 150.0, "level": 2, "secs": 70.0},
	"ring": {"road": "ring", "s": 2500.0, "dir": 1, "speed": 120.0, "level": 3, "secs": 110.0},
	"city": {"road": "rt_night_run", "s": 30.0, "dir": 1, "speed": 75.0, "level": 3, "secs": 100.0},
	"dirt": {"road": "forest_track", "s": 420.0, "dir": 1, "speed": 75.0, "level": 2, "secs": 70.0},
	"mountain": {"road": "canyon_link", "s": 60.0, "dir": 1, "speed": 110.0, "level": 3, "secs": 80.0},
}


func _part_chase() -> void:
	var where := _arg("where", "all")
	for key: String in CHASES.keys():
		if where != "all" and not where.split(",").has(key):
			continue
		await _chase(key, CHASES[key])


func _chase(key: String, sc: Dictionary) -> void:
	var secs := float(_arg("secs", str(sc["secs"])))
	var level := int(_arg("level", str(sc["level"])))
	var kmh := float(_arg("speed", str(sc["speed"])))
	var r := await _place(String(sc["road"]), float(sc["s"]), int(sc["dir"]))
	if r == null:
		return
	fug.speed = kmh / 3.6
	fug.follow(r, int(sc["dir"]))
	await _wait(4.0)
	police.call("force_level", level)
	var t := 0.0
	var samples: Array[float] = []
	var near_late := 0
	var late := 0
	var max_units := 0
	var max_disabled := 0
	var speed_sum := 0.0
	var shots := [secs * 0.35, secs * 0.6, secs * 0.85]
	var si := 0
	var impacts := [0]
	var on_impact := func(strength: float, at: Vector3) -> void:
		impacts[0] += 1
		log_line("hit player strength=%.1f v=%.0f km/h at %s with %s" % [strength, car.speed_ms * 3.6, str(at.snappedf(0.1)), _who_at(at, car)])
	car.impact.connect(on_impact)
	(police.get("drive") as RefCounted).set("debug", true)
	var ended := [""]
	var on_bust := func(_rep: Dictionary) -> void: ended[0] = "bust"
	var on_escape := func(_rep: Dictionary) -> void: ended[0] = "escape"
	police.connect("busted", on_bust)
	police.connect("escaped", on_escape)
	var trace := _trace_open(key)
	while t < secs and not fug.finished and ended[0] == "":
		await _wait(0.25)
		t += 0.25
		var nearest := INF
		var nu: Unit = null
		var units := 0
		var disabled := 0
		for u: Unit in ctx.units:
			if not u.valid():
				continue
			if u.disabled:
				disabled += 1
				continue
			if u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH:
				units += 1
				var du := u.car.global_position.distance_to(car.global_position)
				if du < nearest:
					nearest = du
					nu = u
		samples.append(nearest)
		_trace_rows(trace, t)
		max_units = maxi(max_units, units)
		max_disabled = maxi(max_disabled, disabled)
		speed_sum += car.speed_ms
		if t > secs * 0.4:
			late += 1
			if nearest < 45.0:
				near_late += 1
		if si < shots.size() and t >= shots[si]:
			await _shot("%s_%d" % [key, si], "back" if si != 1 else "top")
			si += 1
		if int(t * 4.0) % 20 == 0:
			log_line("%s t=%.0f state=%s lvl=%d units=%d dis=%d nearest=%.0f v=%.0f km/h arrest=%.2f" % [key, t,
				police.call("get_state_name"), int(police.call("get_level")), units, disabled, nearest, car.speed_ms * 3.6,
				float(police.get("arrest"))])
			if nu != null:
				log_line("   unit %d kind %d role %d v=%.0f want=%.0f obst=%.0f wall=%.0f path=%d seen=%s | player want=%.0f obst=%.0f wall=%.0f" % [nu.uid, nu.kind, nu.role,
					nu.car.speed_ms * 3.6, nu.want_v * 3.6, minf(nu.obstacle_v, 999.0) * 3.6, minf(nu.wall_v, 999.0) * 3.6, nu.path.size(), str(nu.sees_player),
					fug.u.want_v * 3.6, minf(fug.u.obstacle_v, 999.0) * 3.6, minf(fug.u.wall_v, 999.0) * 3.6])
	car.impact.disconnect(on_impact)
	police.disconnect("busted", on_bust)
	police.disconnect("escaped", on_escape)
	if ended[0] != "":
		log_line("%s: the chase ended after %.0f s: %s" % [key, t, ended[0]])
	if trace != null:
		trace.close()
	samples.sort()
	var median := samples[samples.size() / 2] if not samples.is_empty() else INF
	var sp: Dictionary = police.get("spawner").stats
	log_line("%s: median nearest %.0f m, near share %.2f, max units %d, wrecked %d, avg speed %.0f km/h, player impacts %d, spawn %s, logic avg %.2f max %.2f ms" % [
		key, median, float(near_late) / maxf(float(late), 1.0), max_units, max_disabled, speed_sum / maxf(float(samples.size()), 1.0) * 3.6,
		impacts[0], str(sp), float(police.get("logic_ms_avg")), float(police.get("logic_ms_max"))])
	check(max_units >= 1, "%s: units joined the chase (%d)" % [key, max_units])
	check(ended[0] != "escape", "%s: a player at a steady %.0f km/h does not get away" % [key, kmh])
	check(ended[0] == "bust" or float(near_late) / maxf(float(late), 1.0) > 0.6, "%s: pursuers keep within 45 m of the player most of the time (or stop them)" % key)
	check(max_disabled <= 1, "%s: at most one unit wrecked (%d)" % [key, max_disabled])
	check(int(sp["spawn_in_view"]) == 0 and int(sp["removed_in_view"]) == 0, "%s: no unit appeared or vanished in view" % key)
	check(float(police.get("logic_ms_avg")) < 2.0, "%s: police logic %.2f ms per tick on average" % [key, float(police.get("logic_ms_avg"))])
	fug.stop()
	police.call("clear", true)
	await _wait(1.0)


# ------------------------------------------------------------------ traces

## CSV with one row per unit (and the player, uid 0) four times a second: qa_output/police/<part>/<key>_trace.csv.
func _trace_open(key: String) -> FileAccess:
	var dir := "res://" + _out()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var f := FileAccess.open("%s/%s_trace.csv" % [dir, key], FileAccess.WRITE)
	if f != null:
		f.store_line("t,uid,kind,job,role,x,y,z,v,want,why,dist,ahead,on_road,road,path,sees,stuck,reverse,state,level,wall")
	return f


func _trace_rows(f: FileAccess, t: float) -> void:
	if f == null:
		return
	var pp := car.global_position
	var pf := -car.global_transform.basis.z
	var st := int(police.call("get_state"))
	var lv := int(police.call("get_level"))
	f.store_line("%.2f,0,-1,-1,-1,%.1f,%.1f,%.1f,%.1f,%.1f,%d,0,0,%d,%s,%d,0,%d,%.1f,%d,%d,%s" % [t, pp.x, pp.y, pp.z,
		car.speed_ms * 3.6, fug.u.want_v * 3.6, fug.u.why, int(fug.u.on_road), _road_name(fug.u.road_idx), fug.u.path.size(),
		fug.u.stuck_count, fug.u.reverse_t, st, lv, fug.u.wall_what.replace(",", ";")])
	for u: Unit in ctx.units:
		if not u.valid():
			continue
		_watch_hits(u)
		var p := u.car.global_position
		# Where the car is across its path: lateral position, its lane, the room to the right, the line it wants.
		var across := "-"
		if u.path.size() >= 2:
			var pi := clampi(u.path_i, 0, u.path.size() - 1)
			across = "lat %.1f lane %.1f room %.1f..%.1f shift %.1f want %.1f flags %d" % [u.path.project(p, pi, 12.0).y, u.path.lane[pi], u.path.lat_min[pi], u.path.lat_max[pi], u.shift, u.shift_want, u.path.flags[pi]]
		f.store_line("%.2f,%d,%d,%d,%d,%.1f,%.1f,%.1f,%.1f,%.1f,%d,%.1f,%.1f,%d,%s,%d,%d,%d,%.1f,%d,%d,%s,%s" % [t, u.uid, u.kind,
			u.job, u.role, p.x, p.y, p.z, u.car.speed_ms * 3.6, minf(u.want_v, 999.0) * 3.6, u.why, p.distance_to(pp),
			(p - pp).dot(pf), int(u.on_road), _road_name(u.road_idx), u.path.size(), int(u.sees_player),
			u.stuck_count + (100 if u.disabled else 0), u.reverse_t, st, lv, u.wall_what.replace(",", ";"), across])
	# Traffic within 140 m of a unit (uid -2; `want` = heading in degrees): what a unit braked for or ran into.
	if _arg("trace", "0") == "1" and Game.traffic != null:
		var seen: Dictionary = {}
		for u: Unit in ctx.units:
			if not u.valid():
				continue
			for o: Dictionary in Game.traffic.call("obstacles_near", u.car.global_position, 140.0):
				var op: Vector3 = o["position"]
				if seen.has(op):
					continue
				seen[op] = true
				var oh: Vector3 = o["heading"]
				f.store_line("%.2f,-2,-1,-1,-1,%.1f,%.1f,%.1f,%.1f,%.0f,0,%.1f,0,1,,0,0,0,0.0,%d,%d," % [t, op.x, op.y, op.z, float(o["speed"]) * 3.6,
					rad_to_deg(atan2(oh.x, -oh.z)), op.distance_to(pp), st, lv])


## Logs every hard contact of a police car (what it hit, where, how fast): the first thing to read after a wreck.
func _watch_hits(u: Unit) -> void:
	if u.car.has_meta(&"hit_watch"):
		return
	u.car.set_meta(&"hit_watch", true)
	var c := u.car
	var id := u.uid
	c.impact.connect(func(strength: float, at: Vector3) -> void:
		log_line("hit unit=%d strength=%.1f v=%.0f km/h at %s with %s" % [id, strength, c.speed_ms * 3.6, str(at.snappedf(0.1)), _who_at(at, c)]))


## What stands at a point of impact (bodies within 1.5 m, the car itself left out).
func _who_at(at: Vector3, me: CarController) -> String:
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 1.5
	q.shape = sh
	q.transform = Transform3D(Basis.IDENTITY, at)
	q.collision_mask = 1 | 2 | 4 | 32
	q.exclude = [me.get_rid()]
	var names: Array[String] = []
	for hit: Dictionary in me.get_world_3d().direct_space_state.intersect_shape(q, 6):
		var b := hit["collider"] as Node
		if b == null or b.has_meta(&"terrain"):
			continue
		var tag := "%s:%s" % [b.get_class(), b.name]
		if b.get_parent() != null:
			tag += "<%s" % b.get_parent().name
		if not names.has(tag):
			names.append(tag)
	return str(names)


func _road_name(idx: int) -> String:
	return net.roads[idx].id if idx >= 0 and idx < net.roads.size() else "-"


# ------------------------------------------------------------------ look: screenshots of a place

## --part=look --pos=x,z [--yaw=deg] [--name=tag]: puts the player's car there and takes back / top / game shots.
func _part_look() -> void:
	var xz := _arg("pos", "0,0").split(",")
	var x := float(xz[0])
	var z := float(xz[1])
	var yaw := deg_to_rad(float(_arg("yaw", "0")))
	var tag := _arg("name", "look")
	var y: float = (Game.world as World).height_at(x, z)
	var res := ctx.router.nearest(Vector3(x, y, z), 12.0, 1.0e6)
	if not res.is_empty():
		y = maxf(y, (res["position"] as Vector3).y)
	var fwd := Vector3(sin(yaw), 0.0, -cos(yaw))
	(Game.main as Node).call("teleport_to", {"position": Vector3(x, y + 0.6, z), "forward": fwd})
	car = Game.player_car
	await _wait(3.0)
	log_line("look at %s: car at %s, speed %.1f, up %.2f, road %s" % [tag, str(car.global_position.snappedf(0.1)), car.speed_ms,
		car.global_transform.basis.y.y, str(res.get("road").id if not res.is_empty() else "-")])
	for mode: String in ["back", "top", "game"]:
		await _shot("%s_%s" % [tag, mode], mode)


# ------------------------------------------------------------------ route: the path the driver plans

## --part=route --pos=x,z --yaw=deg --to=x,z: puts the player's car at pos and prints the path the police driver
## plans from there to the goal (road, lane, room, planned speed per point), with a top view of the start.
func _part_route() -> void:
	var a := _arg("pos", "0,0").split(",")
	var b := _arg("to", "0,0").split(",")
	var yaw := deg_to_rad(float(_arg("yaw", "0")))
	var world := Game.world as World
	var from := Vector3(float(a[0]), 0.0, float(a[1]))
	var res := ctx.router.nearest(from, 30.0, 1.0e6)
	from.y = (res["position"] as Vector3).y if not res.is_empty() else world.height_at(from.x, from.z)
	(Game.main as Node).call("teleport_to", {"position": from + Vector3.UP * 0.6, "forward": Vector3(sin(yaw), 0.0, -cos(yaw))})
	car = Game.player_car
	fug.u.car = car
	await _wait(2.5)
	var goal := Vector3(float(b[0]), 0.0, float(b[1]))
	var gres := ctx.router.nearest(goal, 40.0, 1.0e6)
	goal.y = (gres["position"] as Vector3).y if not gres.is_empty() else world.height_at(goal.x, goal.z)
	var u := fug.u
	u.goal = goal
	u.lawful = _arg("lawful", "0") == "1"
	u.speed_cap = 200.0
	var drive: RefCounted = police.get("drive")
	drive.call("replan", u)
	var p := u.path
	log_line("route from %s (road %s i %d dir %d on_road %s) to %s: %d points, %.0f m, complete %s, route_end %d" % [
		str(car.global_position.snappedf(0.1)), _road_name(u.road_idx), u.road_i, u.road_dir, str(u.on_road), str(goal.snappedf(0.1)),
		p.size(), p.length(), str(p.complete), p.route_end])
	for i in p.size():
		log_line("  %3d  x %7.1f z %7.1f  cum %6.1f  lane %5.2f [%5.2f %5.2f]  v %5.1f km/h  %s  fl %d" % [i, p.pts[i].x, p.pts[i].z,
			p.cum[i], p.lane[i], p.lat_min[i], p.lat_max[i], p.v_plan[i] * 3.6, _road_name(p.road[i]), p.flags[i]])
	await _shot("%s_top" % _arg("name", "route"), "top")
