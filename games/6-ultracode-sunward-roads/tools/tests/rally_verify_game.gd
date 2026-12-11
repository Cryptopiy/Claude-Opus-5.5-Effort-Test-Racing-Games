extends Node
## Murkholm Fen checks in the real game (main scene), run by tools/tests/rally_verify.gd:
##   water     ford depths, decks above the water, a drive through a ford (drag, splash, washed and wet paint,
##             no water reset)
##   surfaces  the new surfaces on the rally roads, tyre differences, rain softening, a drive through a mud bath
##             (mud on the paint, clods, lasting ruts), a road car pulls out of deep mud from standstill
## Stages, rivals, perf and shots: rally_verify_race.gd (added with the events).
## Frames: qa_output/rally/verify/<part>/.

const RL := preload("res://scripts/rally/rally_layout.gd")
const Autopilot := preload("res://scripts/main/qa_autopilot.gd")

var v: Node                  # rally_verify.gd (check / log_line)
var main: Node
var part := ""
var world: World
var _shot_n := 0


func run(owner: Node, p: String) -> int:
	v = owner
	part = p
	SaveGame.enabled = false
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await _wait(1.0)
	world = Game.world as World
	await _streamed()
	match part:
		"water":
			await _part_water()
		"surfaces":
			await _part_surfaces()
		"look", "perf", "shots", "cost":
			var lk: Node = (load("res://tools/tests/rally_verify_look.gd") as GDScript).new()
			add_child(lk)
			await lk.run(self, part)
		_:
			var ext: GDScript = load("res://tools/tests/rally_verify_race.gd") if ResourceLoader.exists("res://tools/tests/rally_verify_race.gd") else null
			if ext == null:
				v.check(false, "part %s exists" % part)
			else:
				var t: Node = ext.new()
				add_child(t)
				await t.run(self, part)
	return 0


func check(ok: bool, what: String) -> void:
	v.check(ok, what)


func log_line(s: String) -> void:
	v.log_line(s)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _streamed(max_s := 25.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while t < max_s and (world.terrain.pending_count() > 0 or not world.roads.done):
		await get_tree().process_frame
		t += get_process_delta_time()
	await _wait(0.6)


func shot(name: String) -> void:
	var dir := "res://qa_output/rally/verify/%s" % part
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_shot_n += 1
	img.save_png("%s/%02d_%s.png" % [dir, _shot_n, name])


func effects(car: CarController) -> Node:
	for c in car.get_children():
		if c.has_method("debug_state"):
			return c
	return null


func features(kind: String) -> Array:
	var out: Array = []
	for f: Dictionary in world.data.meta["rally"]["features"]:
		if f["kind"] == kind:
			out.append(f)
	return out


func place(road: RoadNetwork.Road, s: float) -> void:
	main.teleport_to({"position": road.surface_point(s, 0.0), "forward": road.flat_tangent_at(s)})
	await _streamed(10.0)
	await get_tree().physics_frame


## The player car at s facing back down the road (the chase camera then looks over what it just drove).
func place_back(road: RoadNetwork.Road, s: float) -> void:
	var car := Game.player_car
	car.in_throttle = 0.0
	car.in_brake = 0.0
	car.in_handbrake = 1.0
	var p := road.surface_point(s, 0.0)
	car.place_at(Transform3D(Basis.looking_at(-road.flat_tangent_at(s), Vector3.UP), p + Vector3(0, 0.45, 0)))
	Game.camera_rig.call("snap")
	await _streamed(10.0)
	await get_tree().physics_frame


## Drives the player car along `road` from s0 to s1 at `kmh` with the QA autopilot; calls `probe(car, ap)` every
## physics step. Returns the number of teleports seen (position jumps > 8 m in one step: a reset).
func drive(road: RoadNetwork.Road, s0: float, s1: float, kmh: float, probe: Callable, max_s := 60.0, shot_at := -1.0, shot_name := "") -> int:
	(main as Node).get("car_input").set("enabled", false)
	await place(road, s0)
	var car := Game.player_car
	var ap := Autopilot.new()
	ap.setup(world.data.network, road, s0)
	ap.target_speed = kmh / 3.6
	var jumps := 0
	var last := car.global_position
	var t := 0.0
	while t < max_s:
		await get_tree().physics_frame
		car = Game.player_car
		ap.drive(car)
		var d := car.global_position.distance_to(last)
		if d > 8.0:
			jumps += 1
		last = car.global_position
		probe.call(car, ap)
		if shot_at >= 0.0 and ap.s >= shot_at:
			shot_at = -1.0
			await shot(shot_name)
		t += get_physics_process_delta_time()
		if ap.s >= s1 and (road.loop or ap.s < road.length - 1.0):
			break
	car.in_throttle = 0.0
	car.in_brake = 1.0
	return jumps


# ------------------------------------------------------------------ water

func _part_water() -> void:
	var net := world.data.network
	var fords := features("ford")
	check(fords.size() >= 4, "%d fords" % fords.size())
	var worst := 0.0
	for f: Dictionary in fords:
		var r := net.get_road(f["road"])
		var deepest := 0.0
		var wet := 0
		var at := ""
		var s := float(f["s0"]) - 6.0
		while s <= float(f["s1"]) + 6.0:
			for lat: float in [-r.width * 0.4, 0.0, r.width * 0.4]:
				var p := r.surface_point(s, lat)
				var lvl := world.water_level_at(p.x, p.z)
				if lvl > -1e9:
					if lvl - p.y > deepest:
						deepest = lvl - p.y
						at = "s %.1f lat %.1f: water %.2f road %.2f" % [s, lat, lvl, p.y]
					wet += 1
			s += 1.5
		worst = maxf(worst, deepest)
		log_line("ford %s s %.0f..%.0f (%s): deepest %.2f m over %d probes (%s)" % [f["road"], f["s0"], f["s1"], f.get("water", "?"), deepest, wet, at])
		check(wet > 0 and deepest > 0.12, "ford %s @%.0f has water over the road" % [f["road"], f["s0"]])
	check(worst <= 0.4, "fords at most 0.4 m deep (deepest %.2f m; player reset at 1 m, rivals at 0.5 m)" % worst)
	for b: Dictionary in features("bridge"):
		var r2 := net.get_road(b["road"])
		var low := INF
		var s2 := float(b["s0"])
		while s2 <= float(b["s1"]):
			var p2 := r2.point_at(s2)
			var lvl2 := world.water_level_at(p2.x, p2.z)
			if lvl2 > -1e9:
				low = minf(low, p2.y - lvl2)
			s2 += 3.0
		log_line("timber bridge %s s %.0f..%.0f: deck %.2f m above the water" % [b["road"], b["s0"], b["s1"], low])
		check(low == INF or low >= 0.8, "bridge deck %s @%.0f clear of the water" % [b["road"], b["s0"]])
	# Drive through the deepest-looking ford on the stage loop.
	var pick: Dictionary = {}
	for f2: Dictionary in fords:
		if f2["road"] == "mire_loop" and (pick.is_empty() or float(f2["s1"]) - float(f2["s0"]) > float(pick["s1"]) - float(pick["s0"])):
			pick = f2
	if pick.is_empty():
		pick = fords[0]
	var road := net.get_road(pick["road"])
	var st := {"entry": 0.0, "min_in": INF, "splash": 0.0, "depth": 0.0, "shot": false}
	var fx: Node = effects(Game.player_car)
	if fx != null:
		fx.call("set_dirt_level", 0.8)
	var probe := func(car: CarController, ap: Object) -> void:
		var s: float = ap.get("s")
		if s < float(pick["s0"]) - 2.0:
			st["entry"] = car.speed_ms
		elif s <= float(pick["s1"]):
			st["min_in"] = minf(st["min_in"], car.speed_ms)
			st["depth"] = maxf(st["depth"], car.water_depth)
			var e: Node = effects(car)
			if e != null:
				st["splash"] = maxf(st["splash"], _splash_ratio(e))
	var jumps := await drive(road, float(pick["s0"]) - 70.0, float(pick["s1"]) + 25.0, 55.0, probe, 60.0,
		(float(pick["s0"]) + float(pick["s1"])) * 0.5, "ford_drive")
	var e2: Node = effects(Game.player_car)
	var dirt_after: float = e2.get("dirt") if e2 != null else 1.0
	var wet_after: float = e2.get("_splash_wet") if e2 != null else 0.0
	log_line("ford drive %s @%.0f: entry %.0f km/h, slowest in the water %.0f km/h, depth %.2f m, splash %.2f, dirt 0.80 -> %.2f, paint wet %.2f, resets %d" %
		[pick["road"], pick["s0"], st["entry"] * 3.6, st["min_in"] * 3.6, st["depth"], st["splash"], dirt_after, wet_after, jumps])
	check(st["depth"] > 0.1, "the car's wheels were in the water")
	check(st["min_in"] < st["entry"] * 0.85, "the water slows the car (%.0f -> %.0f km/h)" % [st["entry"] * 3.6, st["min_in"] * 3.6])
	check(st["splash"] > 0.3, "splash fountains in the ford (%.2f)" % st["splash"])
	check(dirt_after < 0.78, "the ford washes the paint (dirt 0.80 -> %.2f)" % dirt_after)
	check(wet_after > 0.5, "the body is wet after the ford")
	check(jumps == 0, "no water reset in the ford")
	await _wait(0.2)
	Game.camera_rig.call("set_mode", 0, false)
	await place_back(road, float(pick["s1"]) + 9.0)
	await _wait(0.8)
	await shot("ford_ruts_back")


func _splash_ratio(e: Node) -> float:
	var best := 0.0
	for fx: Object in e.get("_wheels"):
		var p: GPUParticles3D = fx.get("splash")
		if p != null:
			best = maxf(best, p.amount_ratio)
	return best


# ------------------------------------------------------------------ surfaces

func _part_surfaces() -> void:
	var net := world.data.network
	# 1. Every new surface lies on the rally roads (wheel surface lookup, dry weather).
	CarController.wetness = 0.0
	var counts := {}
	for r: RoadNetwork.Road in net.roads:
		if not WorldLayout.is_rally(r.cls):
			continue
		var s := 0.0
		while s < r.length:
			var p := r.surface_point(s, 0.0)
			var sd := world.surface_at(p)
			counts[sd.id] = int(counts.get(sd.id, 0)) + 1
			s += 2.0
	log_line("rally road surfaces (2 m samples): %s" % str(counts))
	for id: StringName in [&"mud", &"mud_deep", &"water_shallow", &"gravel_wet", &"planks"]:
		check(int(counts.get(id, 0)) > 0, "surface %s on the rally roads" % id)
	# 2. Tyres: road and off-road tyres differ clearly on the soft surfaces.
	for id2: StringName in [&"mud", &"mud_deep", &"water_shallow", &"gravel_wet", &"planks"]:
		var sdat := Surfaces.get_surface(id2)
		var gr := sdat.grip_for(0.0, 0.0)
		var go := sdat.grip_for(1.0, 0.0)
		log_line("%-14s grip road %.2f off-road %.2f wet x%.2f drag %.3f rough %.3f rut %.2f" % [id2, gr, go, sdat.wet_grip, sdat.rolling_drag, sdat.roughness, sdat.rut])
		if id2 != &"planks":
			check(go - gr >= 0.1, "%s: off-road tyres grip clearly better (%.2f vs %.2f)" % [id2, go, gr])
	# 3. Rain softens the fen.
	var soft := {"gravel": 0, "mud": 0, "dirt": 0}
	var tot := {"gravel": 0, "mud": 0, "dirt": 0}
	var box := world.data.rally_box
	for j in range(0, int(box.size.y), 6):
		for i in range(0, int(box.size.x), 6):
			var x := box.position.x + i
			var z := box.position.y + j
			var id3 := world.data.rally_surface_at(x, z)
			var key: String = {3: "gravel", 8: "mud", 1: "dirt"}.get(id3, "")
			if key == "":
				continue
			tot[key] += 1
			if RallyWorld.soften(id3, x, z, 1.0) != id3:
				soft[key] += 1
	log_line("storm softening: gravel->wet %d/%d, mud->deep %d/%d, dirt->mud %d/%d" % [soft["gravel"], tot["gravel"], soft["mud"], tot["mud"], soft["dirt"], tot["dirt"]])
	check(soft["mud"] > tot["mud"] * 0.3 and soft["gravel"] > tot["gravel"] * 0.8, "rain and storm make the fen deeper and slicker")
	check(RallyWorld.soften(8, -1200.0, -300.0, 0.0) == 8, "dry weather leaves the fen as baked")
	# 4. Drive through a mud bath: mud on the paint, clods, lasting ruts.
	var baths := features("mud")
	var bath: Dictionary = baths[0]
	for b: Dictionary in baths:
		if b["road"] == "mire_loop":
			bath = b
			break
	var road := net.get_road(bath["road"])
	var e0: Node = effects(Game.player_car)
	if e0 != null:
		e0.call("set_dirt_level", 0.0)
		e0.set("mud_share", 0.0)
	var st := {"clods": 0.0, "mud_frames": 0}
	var probe := func(car: CarController, _ap: Object) -> void:
		var e: Node = effects(car)
		for w in car.wheels:
			if w.contact and w.surface != null and (w.surface.id == &"mud" or w.surface.id == &"mud_deep"):
				st["mud_frames"] += 1
				break
		if e != null:
			for fx: Object in e.get("_wheels"):
				var p: GPUParticles3D = fx.get("clods")
				if p != null:
					st["clods"] = maxf(st["clods"], p.amount_ratio)
	var ruts0 := _rut_count()
	var jumps := await drive(road, float(bath["s0"]) - 60.0, float(bath["s1"]) + 30.0, 50.0, probe, 60.0,
		float(bath["s"]), "mud_bath_drive")
	var e1: Node = effects(Game.player_car)
	var dirt: float = e1.get("dirt") if e1 != null else 0.0
	var share: float = e1.get("mud_share") if e1 != null else 0.0
	var ruts := _rut_count() - ruts0
	log_line("mud bath drive %s @%.0f: %d physics steps on mud, dirt %.3f (mud share %.2f), clods %.2f, rut segments +%d, resets %d" %
		[bath["road"], bath["s0"], st["mud_frames"], dirt, share, st["clods"], ruts, jumps])
	check(st["mud_frames"] > 30, "the car crossed mud")
	check(dirt > 0.04 and share > 0.5, "mud builds up on the paint and it is mud-coloured (dirt %.3f, share %.2f)" % [dirt, share])
	check(st["clods"] > 0.2, "mud clods fly off the tyres (%.2f)" % st["clods"])
	check(ruts > 20, "lasting ruts laid (+%d segments)" % ruts)
	await _wait(1.0)
	await place_back(road, float(bath["s1"]) + 6.0)
	await _wait(0.8)
	await shot("mud_bath_ruts_back")
	await _wait(20.0)
	check(_rut_count() >= ruts0 + ruts, "ruts still there 20 s later (segments do not age out)")
	# 5. Nobody stays stuck: a road car pulls away from standstill in the deepest mud.
	var road_car := -1
	var cat: Array[CarData] = Game.get_car_catalog()
	var low_off := 2.0
	for i in cat.size():
		if cat[i].offroad_tires < low_off:
			low_off = cat[i].offroad_tires
			road_car = i
	var deep := features("mud")
	var target: Dictionary = deep[0]
	for d: Dictionary in deep:
		var rr := net.get_road(d["road"])
		var pt := rr.surface_point(float(d["s"]), 0.0)
		if world.surface_at(pt).id == &"mud_deep":
			target = d
			break
	var road2 := net.get_road(target["road"])
	CarController.wetness = 1.0
	if road_car >= 0:
		Game.spawn_car(road_car, true)
		await _wait(0.5)
	await place(road2, float(target["s"]))
	var car := Game.player_car
	car.in_brake = 0.0
	car.in_steer = 0.0
	var t := 0.0
	var top := 0.0
	while t < 14.0:
		await get_tree().physics_frame
		car = Game.player_car
		car.in_throttle = 0.7
		car.in_brake = 0.0
		car.in_handbrake = 0.0
		top = maxf(top, car.speed_ms * 3.6)
		t += get_physics_process_delta_time()
		if top > 15.0:
			break
	car.in_throttle = 0.0
	CarController.wetness = 0.0
	log_line("road car %s (off-road tyres %.2f) from standstill in %s under storm wetness: %.0f km/h after %.1f s" %
		[cat[road_car].id if road_car >= 0 else "-", low_off, world.surface_at(road2.surface_point(float(target["s"]), 0.0)).id, top, t])
	check(top > 15.0, "a road car pulls out of the deep mud in the storm (no permanent trap)")


func _rut_count() -> int:
	var n: Node = Game.main.get_node_or_null("RallyRuts") if Game.main != null else null
	return n.call("segment_count") if n != null else 0
