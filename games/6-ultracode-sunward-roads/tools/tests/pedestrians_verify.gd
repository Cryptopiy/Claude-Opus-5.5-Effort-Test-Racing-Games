extends Node
## Pedestrian safety / behaviour checks in the real game:
##   Godot_console.exe --path . res://tools/tests/pedestrians_verify.tscn -- --part=walk|sit|bike|insure|shots|all [--speeds=30,80,160,350]
##   City parts (task 5): --part=signals|crowd|plaza|crossing [--secs=90] (all of them also run in --part=all).
## A car is driven (velocity forced every physics tick) straight at a person on the expressway at several speeds;
## per run it checks: no impact signal, no damage, no credits change, the person ends up clear of the car's body,
## runs (reacts) before the car arrives, never teleports in view and goes back to its activity afterwards.
## "insure": the car is placed right on top of a person (still / moving) -> instant, harmless relocation.
## Prints "[ped] PASS|FAIL ..." and "failures: N" (exit code 1 on failure). Screenshots: qa_output/task3/.

const CityLayout := preload("res://scripts/city/city_layout.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")
const PK_CROSSING := 2   # CityWalks.PathKind
const PK_PLAZA := 3
## Player car parked inside Sunward Square, away from the streets and the zebras.
const CITY_PARK := Vector2(-95.0, -115.0)

const ROAD := "expressway"
const S0 := 590.0
const CAR_HALF_W := 1.1
const CAR_HALF_L := 2.6

var main: Node
var fails := 0
var car: CarController
var mgr: Node
var fwd := Vector3.FORWARD
var driving := false
var drive_v := 0.0
var hold := true
var ped: RefCounted
var impacts := 0
var min_l := INF
var hit := false
var react_a := INF
var react_t := -1.0
var t_run := 0.0
var max_speed := 0.0
var prev_pos := Vector3.INF
var teleport_seen := false
var pass_done := false
var track := false
var pass_frames := 0
var near_impacts := 0
var base_impacts := {}
var base_damage := {}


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
	print("[ped] ", s)


func check(ok: bool, what: String) -> void:
	log_line(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(fname: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://qa_output/task3"))
		img.save_png("res://qa_output/task3/%s.png" % fname)
		log_line("shot qa_output/task3/%s.png" % fname)


func _on_impact(_strength: float, pos: Vector3) -> void:
	impacts += 1
	if ped != null and pos.distance_to(ped.pos) < 6.0:
		near_impacts += 1


func _physics_process(_dt: float) -> void:
	if car == null:
		return
	if hold:
		car.in_hold = true
		return
	car.in_hold = false
	if driving:
		var v := fwd * drive_v
		v.y = car.linear_velocity.y
		car.linear_velocity = v
		car.in_throttle = 1.0
		car.in_brake = 0.0
	if track and ped != null:
		var d: Vector3 = ped.pos - car.global_position
		var a := d.dot(fwd)
		var l := d.dot(Vector3(-fwd.z, 0, fwd.x))
		if absf(a) < 3.0:
			min_l = minf(min_l, absf(l))
		if absf(a) < CAR_HALF_L + 0.1 and absf(l) < CAR_HALF_W + 0.05:
			hit = true
		if react_t < 0.0 and int(ped.reacted) > 0:
			react_t = t_run
			react_a = a
		t_run += _dt
		if a < -12.0:
			pass_frames += 1
			if pass_frames > 30:
				pass_done = true


func _process(delta: float) -> void:
	if track and ped != null and delta > 0.0:
		if prev_pos != Vector3.INF:
			var sp: float = (ped.pos - prev_pos).length() / delta
			max_speed = maxf(max_speed, sp)
			if sp > 16.0 and (ped.pos - prev_pos).length() > 0.8 and not bool(ped.get_meta(&"insured", false)):
				teleport_seen = true
		prev_pos = ped.pos


func _road_pose() -> Dictionary:
	var road: RoadNetwork.Road = Game.world.data.network.get_road(ROAD)
	var p := road.surface_point(S0, road.lane_offset(1))
	fwd = road.flat_tangent_at(S0)
	return {"position": p, "forward": fwd}


func _place_car() -> void:
	hold = true
	driving = false
	main.teleport_to(_road_pose())
	await _wait(1.0)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO


func _spawn_target(kind: String, dist: float) -> void:
	var pos := car.global_position + fwd * dist
	pos.y = Game.world.data.height_at(pos.x, pos.z) + 0.05
	var yaw := atan2(-fwd.x, -fwd.z)
	match kind:
		"walk":
			ped = mgr.spawn_test(0, pos, yaw, 3)
		"jog":
			ped = mgr.spawn_test(1, pos, yaw, 8)
		"sit":
			ped = mgr.spawn_seated(pos, yaw)
		"bike":
			ped = mgr.spawn_test_bike(pos, atan2(-fwd.x, -fwd.z) + PI)


func _approach(kind: String, kmh: float) -> void:
	await _place_car()
	var v := kmh / 3.6
	var dist := v * 2.6 + 25.0
	mgr.clear_all()
	ped = null
	if kind != "none":
		_spawn_target(kind, dist)
	if kind != "none" and ped == null:
		check(false, "%s: could not spawn the test person" % kind)
		return
	impacts = 0
	near_impacts = 0
	min_l = INF
	hit = false
	react_a = INF
	react_t = -1.0
	t_run = 0.0
	max_speed = 0.0
	prev_pos = Vector3.INF
	teleport_seen = false
	pass_done = false
	pass_frames = 0
	var dmg0 := car.damage
	var cr0 := Game.credits
	var ins0 := int(mgr.get_stats()["insurance_events"])
	await _wait(0.4)
	drive_v = v
	car.place_at(car.global_transform, fwd * v, Vector3.ZERO)
	hold = false
	driving = true
	track = true
	var guard := 0.0
	while not pass_done and guard < 25.0:
		await get_tree().process_frame
		guard += get_process_delta_time()
	driving = false
	track = false
	car.linear_velocity = Vector3.ZERO
	hold = true
	var tag := "%s @ %d km/h" % [kind, int(kmh)]
	if kind == "none":
		base_impacts[int(kmh)] = impacts
		base_damage[int(kmh)] = not is_equal_approx(car.damage, dmg0)
		log_line("control run without a person @ %d km/h: impacts %d, damage changed %s" % [int(kmh), impacts, str(base_damage[int(kmh)])])
		return
	var lead_t := (react_a - CAR_HALF_L) / maxf(v, 0.1) if react_t >= 0.0 else -1.0
	log_line("%s: min lateral %.2f m, reacted at %.1f m ahead (%.2f s before arrival), top ped speed %.1f m/s" % [tag, min_l, react_a, lead_t, max_speed])
	check(pass_done, "%s: car passed the person" % tag)
	var bi: int = base_impacts.get(int(kmh), 0)
	var bd: bool = base_damage.get(int(kmh), false)
	check(impacts <= bi, "%s: no impact signal from the person (%d, background without a person %d)" % [tag, impacts, bi])
	check(near_impacts == 0, "%s: no impact signal within 6 m of the person (%d)" % [tag, near_impacts])
	check(bd or is_equal_approx(car.damage, dmg0), "%s: no car damage from the person" % tag)
	check(Game.credits == cr0, "%s: no credits / fine change" % tag)
	check(not hit, "%s: person never inside the car's footprint" % tag)
	check(min_l > CAR_HALF_W + 0.5, "%s: clear of the car body by %.2f m" % [tag, min_l - CAR_HALF_W])
	check(react_t >= 0.0 and lead_t > 0.25, "%s: reacted early enough (%.2f s before arrival)" % [tag, lead_t])
	check(not teleport_seen, "%s: no teleport in view (max %.1f m/s)" % [tag, max_speed])
	check(int(mgr.get_stats()["insurance_events"]) == ins0, "%s: insurance not needed" % tag)
	var back := 0.0
	while back < 14.0 and int(ped.state) != 0:
		await _wait(0.5)
		back += 0.5
	check(int(ped.state) == 0, "%s: person calmed down and returned to the activity (%.1f s)" % [tag, back])


func _insure(moving: bool) -> void:
	await _place_car()
	mgr.clear_all()
	var tag := "insurance (%s)" % ("moving car" if moving else "car spawn")
	var v := 80.0 / 3.6 if moving else 0.0
	var pos := car.global_position + fwd * (3.0 if moving else 0.4)
	pos.y = Game.world.data.height_at(pos.x, pos.z) + 0.05
	var dmg0 := car.damage
	var cr0 := Game.credits
	impacts = 0
	ped = mgr.spawn_test(0, pos, 0.0, 5)
	ped.set_meta(&"insured", true)
	var ins0 := int(mgr.get_stats()["insurance_events"])
	drive_v = v
	hold = false
	driving = moving
	if moving:
		car.place_at(car.global_transform, fwd * v, Vector3.ZERO)
	await _wait(0.5)
	driving = false
	var d: Vector3 = ped.pos - car.global_position
	var a := d.dot(fwd)
	var l := d.dot(Vector3(-fwd.z, 0, fwd.x))
	log_line("%s: after 0.5 s the person is at a=%.1f l=%.1f" % [tag, a, l])
	check(int(mgr.get_stats()["insurance_events"]) > ins0, "%s: insurance relocation happened" % tag)
	check(absf(l) > CAR_HALF_W + 0.5 or absf(a) > CAR_HALF_L + 1.0, "%s: person is clear of the car" % tag)
	check(impacts == 0 and is_equal_approx(car.damage, dmg0) and Game.credits == cr0, "%s: no impact, damage or fine" % tag)
	check(not moving or car.linear_velocity.length() > v * 0.8, "%s: car speed not affected (%.1f m/s)" % [tag, car.linear_velocity.length()])
	car.linear_velocity = Vector3.ZERO
	hold = true


func _run() -> void:
	var t := 0.0
	while bool(main.get("is_loading")) and t < 90.0:
		await _wait(0.5)
		t += 0.5
	car = main.player_car
	mgr = Game.pedestrians
	check(car != null and mgr != null, "game ready (car + pedestrian manager)")
	if car == null or mgr == null:
		get_tree().quit(1)
		return
	car.impact.connect(_on_impact)
	main.car_input.enabled = false
	Game.set_traffic_density(0.0)
	Game.set_time_of_day(12.0)
	Game.set_weather("clear", true)
	mgr.set_auto_spawn(false)
	var part := _arg("part", "all")
	var speeds: Array[float] = []
	for s in _arg("speeds", "30,80,160,350").split(","):
		speeds.append(float(s))
	if part in ["walk", "all"]:
		for sp in speeds:
			await _approach("none", sp)
			await _approach("walk", sp)
		await _approach("jog", 80.0)
	if part in ["insure", "all"]:
		await _insure(false)
		await _insure(true)
	if part in ["sit", "all"]:
		for sp in speeds:
			await _approach("none", sp)
			await _approach("sit", sp)
	if part in ["bike", "all"]:
		for sp in speeds:
			await _approach("none", sp)
			await _approach("bike", sp)
	if part == "shots":
		await _shots()
	if part == "places":
		await _places()
	if part == "lineup":
		await _lineup()
	if part in ["signals", "all"]:
		_signals_part()
	if part in ["crowd", "all"]:
		await _crowd_part()
	if part in ["plaza", "all"]:
		await _plaza_part()
	if part in ["crossing", "all"]:
		await _crossing_part()
	log_line("failures: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _shots() -> void:
	hold = false
	Game.set_weather("clear", true)
	mgr.set_auto_spawn(true)
	mgr.spawn_min = 8.0
	mgr.spawn_in_view = true
	Game.set_pedestrian_density(1.0)
	for rid: String in _arg("roads", "millbrook_st,harbour_st").split(","):
		var road: RoadNetwork.Road = Game.world.data.network.get_road(rid)
		var s := road.length * 0.5
		var p := road.surface_point(s, road.lane_offset(1))
		hold = true
		main.teleport_to({"position": p, "forward": road.flat_tangent_at(s)})
		await _wait(6.0)
		log_line("%s: %s" % [rid, str(mgr.get_stats())])
		await _shot("peds_%s" % rid)
		await _wait(4.0)
		await _shot("peds_%s_b" % rid)


func _lineup() -> void:
	var road: RoadNetwork.Road = Game.world.data.network.get_road("millbrook_st")
	var s := road.length * 0.5
	var p := road.surface_point(s, 0.0)
	var f := road.flat_tangent_at(s)
	hold = true
	main.teleport_to({"position": p - f * 9.0, "forward": f})
	await _wait(1.5)
	car.visible = false
	mgr.clear_all()
	mgr.set_auto_spawn(false)
	var right := Vector3(-f.z, 0, f.x)
	var n := int(_arg("looks", "18"))
	for i in n:
		var row := i / 9
		var col := i % 9
		var q := p + right * (float(col - 4) * 1.0) + f * (float(row) * 1.8)
		q.y = Game.world.data.height_at(q.x, q.z) + 0.05
		var kind := 0
		var yaw := atan2(f.x, f.z)
		var e = mgr.spawn_test(kind, q, yaw, i)
		e.top_speed = 0.0
		e.mode = 1
	if _arg("std", "0") == "1":
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		for ch in mgr.get_children():
			if ch is MultiMeshInstance3D:
				ch.material_override = sm
	await _wait(2.0)
	for i in 3:
		var mm: MultiMesh = mgr._mms[i]
		log_line("look %d: visible %d aabb %s verts %d pos0 %s car %s" % [i, mm.visible_instance_count, str(mm.get_aabb()), mm.mesh.surface_get_array_len(0), str(mm.get_instance_transform(0).origin), str(car.global_position)])
	await _shot("lineup")


func _places() -> void:
	mgr.set_auto_spawn(true)
	mgr.spawn_min = 0.0
	mgr.spawn_in_view = true
	Game.set_pedestrian_density(1.0)
	await _wait(3.0)
	log_line("places: %d, stats %s" % [mgr._spots.size(), str(mgr.get_stats())])
	var shown := {}
	for kind in [2, 5, 4, 3]:
		var best := -1
		for i in mgr._spots.size():
			if int(mgr._spots[i]["kind"]) == kind and not shown.has(i):
				best = i
				break
		if best < 0:
			log_line("no place of kind %d" % kind)
			continue
		shown[best] = true
		var sp: Dictionary = mgr._spots[best]
		var pos: Vector3 = sp["pos"]
		var f := Vector3(sin(float(sp["yaw"])), 0, cos(float(sp["yaw"])))
		hold = true
		main.teleport_to({"position": pos + f * 6.0 + Vector3.UP * 1.0, "forward": -f})
		await _wait(6.0)
		car.visible = false
		for k in 400:
			mgr._spawn_spot(Vector2(pos.x, pos.z))
		var cnt := 0
		for p in mgr.get_peds():
			if Vector2(p.pos.x - pos.x, p.pos.z - pos.z).length() < 15.0:
				cnt += 1
		log_line("kind %d at %s: %d people within 15 m" % [kind, str(pos), cnt])
		await _wait(1.0)
		await _shot("places_kind%d" % kind)
		car.visible = true


# ----------------------------------------------------------------- city (task 5)

func _city_shot(fname: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://qa_output/city/after"))
		img.save_png("res://qa_output/city/after/peds_%s.png" % fname)
		log_line("shot qa_output/city/after/peds_%s.png" % fname)


## Puts the player car (held, hidden) at `at` with the crowd on, at `hour`, and lets the city fill up.
func _city_start(at: Vector2, hour: float, traffic: float, settle: float) -> void:
	hold = true
	car.visible = false
	Game.set_time_of_day(hour)
	Game.set_traffic_density(traffic)
	mgr.spawn_in_view = false
	mgr.set_auto_spawn(true)
	Game.set_pedestrian_density(1.0)
	var y: float = Game.world.data.height_at(at.x, at.y)
	main.teleport_to({"position": Vector3(at.x, y + 0.4, at.y), "forward": Vector3(0, 0, -1)})
	await _wait(settle)


func _count_near(c: Vector3, r: float) -> Dictionary:
	var n := 0
	var walk := 0
	var plaza := 0
	for p in mgr.get_peds():
		if Vector2(p.pos.x - c.x, p.pos.z - c.z).length() < r:
			n += 1
			if p.kind <= 1:
				walk += 1
				if p.path != null and p.path.kind == PK_PLAZA:
					plaza += 1
	return {"n": n, "walk": walk, "plaza": plaza}


## Placement checks on every person of the city: not inside a building or a solid prop, not on the carriageway
## outside a crossing (unless running from a car), feet on the surface (ray down: not under the kerb, not in the air).
func _placement(stats: Dictionary) -> void:
	var walks: RefCounted = mgr.city_walks()
	if walks == null:
		return
	var net: RoadNetwork = Game.world.data.network
	var space := get_viewport().world_3d.direct_space_state
	var outline := CityLayout.outline()
	for p in mgr.get_peds():
		if p.kind == 6 or not Geometry2D.is_point_in_polygon(Vector2(p.pos.x, p.pos.z), outline):
			continue
		var q := Vector2(p.pos.x, p.pos.z)
		stats["checked"] = int(stats.get("checked", 0)) + 1
		if walks.call("_in_building", q, -0.25):
			stats["in_building"] = int(stats.get("in_building", 0)) + 1
			stats["ex_building"] = str(p.pos)
		for s: Array in walks.get("_solids"):
			if q.distance_to(s[0]) < float(s[1]) - 0.6 - 0.15:
				stats["in_solid"] = int(stats.get("in_solid", 0)) + 1
				stats["ex_solid"] = str(p.pos)
		var on_xing: bool = p.path != null and p.path.kind == PK_CROSSING
		if p.state == 0 and not on_xing and net.edge_clearance(p.pos, 20.0) < -0.4:
			stats["on_carriageway"] = int(stats.get("on_carriageway", 0)) + 1
			stats["ex_road"] = "%s kind %d path %s" % [str(p.pos), p.kind, str(p.path.kind) if p.path != null else "-"]
		if p.kind != 2 and p.state == 0:
			var rq := PhysicsRayQueryParameters3D.create(p.pos + Vector3.UP * 0.6, p.pos + Vector3.DOWN * 3.0, 1)
			var hit := space.intersect_ray(rq)
			if not hit.is_empty():
				var dy: float = p.pos.y - float((hit["position"] as Vector3).y)
				stats["dy_max"] = maxf(float(stats.get("dy_max", 0.0)), absf(dy))
				if dy < -0.1 or dy > 0.15:
					stats["height_bad"] = int(stats.get("height_bad", 0)) + 1
					var col: Object = hit.get("collider")
					stats["ex_height"] = "%s dy %.2f kind %d path %s on %s" % [str(p.pos), dy, p.kind, ("%d %s %s" % [p.path.kind, p.path.road_id, p.path.area]) if p.path != null else "-",
						str(col.get_parent().name) + "/" + str(col.name) if col is Node else "-"]
					var bad: Dictionary = stats.get("bad_at", {})
					bad[str(p.pos.snapped(Vector3.ONE))] = true
					stats["bad_at"] = bad


func _crowd_part() -> void:
	await _city_start(CITY_PARK, 8.5, 0.0, 20.0)
	var c := car.global_position
	var day := _count_near(c, 120.0)
	var ms := 0.0
	var ns := 0
	var peak := 0
	for k in 20:
		await _wait(0.5)
		ms += float(mgr.get_stats().get("update_ms", 0.0))
		ns += 1
		peak = maxi(peak, int(_count_near(c, 120.0)["n"]))
	ms /= float(ns)
	log_line("crowd day 08:30: %d people within 120 m (%d walking, %d on the square), peak %d, stats %s" % [day["n"], day["walk"], day["plaza"], peak, str(mgr.get_stats())])
	await _city_shot("crowd_day")
	check(int(day["n"]) >= 80 and peak <= 200, "crowd: 80..200 people within 120 m at the morning rush (%d, peak %d)" % [day["n"], peak])
	check(ms <= 1.2, "crowd: pedestrian update %.2f ms per frame (budget 1.2)" % ms)
	var obj := 0
	for ch in mgr.find_children("*", "CollisionObject3D", true, false):
		obj += 1
	check(obj == 0, "crowd: pedestrians have no colliders (%d collision objects under the manager)" % obj)
	Game.set_time_of_day(23.0)
	mgr.clear_all()
	mgr.set("_burst", 3.0)
	await _wait(20.0)
	var night := _count_near(c, 120.0)
	var ratio := float(night["n"]) / maxf(float(day["n"]), 1.0)
	log_line("crowd night 23:00: %d people within 120 m (ratio %.2f), stats %s" % [night["n"], ratio, str(mgr.get_stats())])
	await _city_shot("crowd_night")
	check(ratio > 0.2 and ratio < 0.5, "crowd: night crowd about x0.35 of the day (%.2f)" % ratio)
	Game.set_time_of_day(12.0)


func _plaza_part() -> void:
	await _city_start(CITY_PARK, 12.0, 0.0, 20.0)
	var walks: RefCounted = mgr.city_walks()
	var res := {}
	for sq: Dictionary in CityLayout.SQUARES:
		var poly := PackedVector2Array()
		for v: Array in sq["poly"]:
			poly.append(Vector2(v[0], v[1]))
		var paths := 0
		for pa in walks.get("paths"):
			if pa.kind == PK_PLAZA and pa.area == String(sq["id"]):
				paths += 1
		var spots := 0
		for sp: Dictionary in walks.get("spots"):
			if Geometry2D.is_point_in_polygon(Vector2((sp["pos"] as Vector3).x, (sp["pos"] as Vector3).z), poly):
				spots += 1
		res[sq["id"]] = [paths, spots]
		check(paths >= 2 and spots >= 4, "plaza %s: %d walk paths, %d places for people" % [sq["id"], paths, spots])
	var poly0 := PackedVector2Array()
	for v: Array in CityLayout.SQUARES[0]["poly"]:
		poly0.append(Vector2(v[0], v[1]))
	var on_sq := 0
	var walking := 0
	var sitting := 0
	for k in 10:
		await _wait(1.0)
		var a := 0
		var w := 0
		var s := 0
		for p in mgr.get_peds():
			if Geometry2D.is_point_in_polygon(Vector2(p.pos.x, p.pos.z), poly0):
				a += 1
				if p.kind <= 1:
					w += 1
				elif p.kind == 2:
					s += 1
		on_sq = maxi(on_sq, a)
		walking = maxi(walking, w)
		sitting = maxi(sitting, s)
	log_line("Sunward Square at noon: up to %d people (%d walking, %d sitting)" % [on_sq, walking, sitting])
	var st := {}
	_placement(st)
	log_line("placement %s" % str(st))
	check(on_sq >= 20 and walking >= 5 and sitting >= 3, "plaza: Sunward Square lived in (%d people, %d walking, %d sitting)" % [on_sq, walking, sitting])
	check(int(st.get("in_solid", 0)) == 0 and int(st.get("in_building", 0)) == 0, "plaza: nobody inside a building or a solid prop (%s)" % str(st))
	car.visible = false
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var y: float = Game.world.data.height_at(-65.0, -87.5)
		cam.global_position = Vector3(-30.0, y + 14.0, -40.0)
		cam.look_at(Vector3(-65.0, y, -87.5), Vector3.UP)
	await _city_shot("plaza")


func _crossing_part() -> void:
	await _city_start(CITY_PARK, 8.5, 1.0, 12.0)
	var secs := float(_arg("secs", "90"))
	var s0: Dictionary = mgr.get_stats()
	var st := {}
	var car_on_busy := 0
	var min_gap := INF
	var t := 0.0
	while t < secs:
		await _wait(0.25)
		t += 0.25
		var tm: Node = Game.traffic
		for p in mgr.get_peds():
			if p.xing != 2 or tm == null:
				continue
			for w: RefCounted in tm.vehicles:
				var d: float = Vector2(w.position.x - p.pos.x, w.position.z - p.pos.z).length()
				min_gap = minf(min_gap, d)
				if d < 2.0:
					car_on_busy += 1
					log_line("car #%d %.1f m from a person on the zebra of %s arm %d" % [w.uid, d, p.zb_node, p.zb_arm])
		if int(t * 4.0) % 8 == 0:
			_placement(st)
	var s1: Dictionary = mgr.get_stats()
	var xings := int(s1.get("crossings", 0)) - int(s0.get("crossings", 0))
	var bad := int(s1.get("crossings_against_signal", 0)) - int(s0.get("crossings_against_signal", 0))
	var tstats: Dictionary = Game.traffic.get_stats() if Game.traffic != null else {}
	log_line("crossing: %d crossings in %.0f s, %d against the signal, give-ups %d, closest car to a person on a zebra %.1f m, zebra waits of cars %s, placement %s" % [
		xings, secs, bad, int(s1.get("crossing_giveups", 0)), min_gap, str(tstats.get("zebra_waits", "-")), str(st)])
	await _city_shot("crossing")
	check(xings >= 10, "crossing: people use the zebras (%d crossings in %.0f s)" % [xings, secs])
	check(bad == 0, "crossing: nobody starts across on a red / flashing don't-walk (%d)" % bad)
	check(car_on_busy == 0, "crossing: no car on a zebra in use (%d samples, closest %.1f m)" % [car_on_busy, min_gap])
	check(int(st.get("on_carriageway", 0)) == 0, "crossing: nobody on the carriageway outside a crossing (%s)" % str(st.get("ex_road", "-")))
	check(int(st.get("in_building", 0)) == 0 and int(st.get("in_solid", 0)) == 0, "crossing: nobody inside a building or prop (%s / %s)" % [str(st.get("ex_building", "-")), str(st.get("ex_solid", "-"))])
	check(int(st.get("height_bad", 0)) == 0, "crossing: feet on the surface, not under the kerb or in the air (%d of %d checks, worst %.2f m, %s)" % [
		int(st.get("height_bad", 0)), int(st.get("checked", 0)), float(st.get("dy_max", 0.0)), str(st.get("ex_height", "-"))])
	Game.set_traffic_density(0.0)


## Signal plans, statically over one cycle: no two crossing streams green at once, a bounded cycle in which every
## movement gets green, crossings never walk while traffic leaves the crossed arm or drives straight into it;
## turns into a walking crossing are counted as "with yielding" (the cars give way at the zebra).
func _signals_part() -> void:
	var city: Node = Game.city
	if city == null or city.signals == null:
		check(false, "signals: Game.city present")
		return
	var sig: CitySignals = city.signals
	var nodes := 0
	var hard := 0
	var yielding := 0
	var starved := 0
	var long_cycle := 0
	var ped_bad := 0
	var no_walk := 0
	for nid: String in sig.plans:
		var pl: Dictionary = sig.plans[nid]
		var nd: Dictionary = city.node(nid)
		var arms: Array = nd["arms"]
		nodes += 1
		var cycle := float(pl["cycle"])
		if cycle > 120.0:
			long_cycle += 1
		var am: Dictionary = pl["arm_moves"]
		var seen := {}
		var t := 0.0
		while t < cycle:
			var green: Array = []
			for ai: int in am:
				for mv in 3:
					if int(am[ai]) & (1 << mv) == 0:
						continue
					var stt := sig._state_at(pl, ai, 1 << mv, t)
					if stt == CitySignals.GREEN or stt == CitySignals.AMBER:
						green.append([ai, mv])
						seen["%d/%d" % [ai, mv]] = true
			for i in green.size():
				for k in range(i + 1, green.size()):
					var a: Array = green[i]
					var b: Array = green[k]
					if int(a[0]) == int(b[0]):
						continue
					var opposite := CitySignals._dir(arms[int(a[0])]).dot(CitySignals._dir(arms[int(b[0])])) < -0.6
					if not opposite:
						hard += 1
						if hard <= 5:
							log_line("signals: %s t=%.1f arm %d mv %d green with arm %d mv %d" % [nid, t, a[0], a[1], b[0], b[1]])
			for ai2 in arms.size():
				var walk := false
				for wnd: Array in (pl["ped"] as Dictionary).get(ai2, []):
					var a2 := fposmod(t - float(wnd[0]), cycle)
					if a2 < float(wnd[1]) + CitySignals.PED_CLEAR:
						walk = true
				if not walk:
					continue
				for g: Array in green:
					if int(g[0]) == ai2:
						ped_bad += 1   # traffic leaving over the crossing
					elif CityRules.move(nd, int(g[0]), ai2) == int(g[1]):
						if int(g[1]) == 1:
							ped_bad += 1   # straight into the crossing
						else:
							yielding += 1
			t += 0.5
		for ai3: int in am:
			for mv3 in 3:
				if int(am[ai3]) & (1 << mv3) != 0 and not seen.has("%d/%d" % [ai3, mv3]):
					starved += 1
		var any_walk := false
		for ai4 in arms.size():
			if not ((pl["ped"] as Dictionary).get(ai4, []) as Array).is_empty():
				any_walk = true
		if not any_walk:
			no_walk += 1
	log_line("signals: %d signal nodes, conflicting greens %d, cycles > 120 s %d, movements never green %d, walk vs straight/leaving %d, turn greens over a walking crossing (with yielding) %d samples, nodes without any walk phase %d" % [
		nodes, hard, long_cycle, starved, ped_bad, yielding, no_walk])
	check(nodes > 0, "signals: plans present (%d)" % nodes)
	check(hard == 0, "signals: never green for crossing streams at the same time (%d)" % hard)
	check(long_cycle == 0 and starved == 0, "signals: bounded cycle, every movement gets green (%d long, %d starved)" % [long_cycle, starved])
	check(ped_bad == 0, "signals: crossings never walk across leaving or straight-on traffic (%d)" % ped_bad)
	check(no_walk == 0, "signals: every signal node has walk phases (%d without)" % no_walk)
