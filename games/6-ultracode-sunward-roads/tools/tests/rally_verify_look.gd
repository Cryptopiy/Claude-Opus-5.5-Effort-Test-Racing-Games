extends Node
## Murkholm Fen look, performance and showcase frames (loaded by rally_verify_game.gd):
##   look   polish rounds: views x conditions (hour@weather), frames to qa_output/rally/verify/look_r<N>/
##          args --round=N --views=ford,bridge,... --conds=7@clear,21.5@clear,...
##   perf   FPS on the stages (1920x1080 high): average, p5, worst frame; memory; the rest of the map is measured
##          with the existing drive QA (see docs/RALLY_REPORT.md)
##   shots  the showcase frames (qa_output/rally/verify/shots/), the best go to docs/screenshots/rally/
## Views are picked from the baked features (first ford, bridge, mud bath, corduroy, jump of the stages), the
## places (service park, sawmill, rallycross) and a camera over the zone.

const VIEWS := ["ford", "bridge", "mud", "corduroy", "jump", "park", "sawmill", "rx", "forest", "crossroads", "aerial"]
const CONDS := ["7@clear", "13@cloudy", "16@rain", "10@fog", "18.5@storm", "21.3@clear", "1@clear"]

var g: Node
var world: World
var _cam: Camera3D
var _game_cam: Camera3D


func _arg(key: String, default: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
	return default


func run(game: Node, part: String) -> void:
	g = game
	world = Game.world as World
	(g.main as Node).get("car_input").set("enabled", false)
	var idx := Game.CAR_IDS.find("granite_rally")
	if idx >= 0 and Game.player_car.data.id != "granite_rally":
		g.main.call("spawn_player_car", idx, true)
	await g._wait(1.0)
	match part:
		"look":
			g.part = "look_r%s" % _arg("round", "1")
			var views := _arg("views", ",".join(VIEWS)).split(",")
			var conds := _arg("conds", ",".join(CONDS)).split(",")
			await _look(views, conds)
		"perf":
			await _perf()
		"shots":
			await _shots()
		"cost":
			await _cost()
		_:
			g.check(false, "part %s exists" % part)


# ------------------------------------------------------------------ views

func _feature(kind: String, nth := 0) -> Dictionary:
	var stage_roads := {}
	for st: Dictionary in world.data.meta["rally"]["stages"]:
		stage_roads[String(st["road"])] = true
	var k := 0
	for f: Dictionary in world.data.meta["rally"]["features"]:
		if String(f["kind"]) == kind and stage_roads.has(String(f.get("road", ""))):
			if k == nth:
				return f
			k += 1
	return {}


func _target(name: String) -> Dictionary:
	for t: Dictionary in Game.get_teleport_targets():
		if String(t["name"]) == name:
			return t
	return {}


## Puts the car and camera for a view; returns false when the view does not exist.
func _set_view(v: String) -> bool:
	_free_cam(false)
	match v:
		"ford", "bridge":
			var f := _feature(v)
			if f.is_empty():
				return false
			var r: RoadNetwork.Road = world.data.network.get_road(String(f["road"]))
			await g.place_back(r, float(f["s1"]) + 26.0)
		"mud", "corduroy", "jump":
			var f2 := _feature(v)
			if f2.is_empty():
				return false
			var r2: RoadNetwork.Road = world.data.network.get_road(String(f2["road"]))
			var s := float(f2.get("s0", f2.get("s", 0.0)))
			await g.place(r2, s - (45.0 if v == "jump" else 22.0))
		"park", "sawmill", "rx":
			var nm := {"park": "Murkholm Service Park", "sawmill": "Old Hollin Sawmill", "rx": "Peatbowl Rallycross"}[v] as String
			var t := _target(nm)
			if t.is_empty():
				return false
			g.main.call("teleport_to", t)
			await g._streamed(10.0)
		"forest":
			var st: Dictionary = world.data.meta["rally"]["stages"][0]
			var r3: RoadNetwork.Road = world.data.network.get_road(String(st["road"]))
			await g.place(r3, float(st["s0"]) + 420.0)
		"crossroads":
			# Hollin Mill Track crosses SS3 at grade (a forest crossroads).
			await g.place(world.data.network.get_road("mire_loop"), 4110.0)
		"aerial":
			var c := world.data.rally_box.get_center()
			var p := Vector3(c.x + 260.0, 0.0, c.y + 420.0)
			p.y = float(world.height_at(p.x, p.z)) + 230.0
			g.main.call("teleport_to", {"position": Vector3(c.x, world.height_at(c.x, c.y), c.y), "forward": Vector3(0, 0, -1)})
			await g._streamed(10.0)
			_free_cam(true)
			_cam.global_position = p
			_cam.look_at(Vector3(c.x - 60.0, world.height_at(c.x, c.y), c.y - 120.0), Vector3.UP)
			await g._wait(1.5)
		_:
			return false
	var car := Game.player_car
	car.in_throttle = 0.0
	car.in_brake = 1.0
	return true


func _free_cam(on: bool) -> void:
	if on:
		if _cam == null:
			_cam = Camera3D.new()
			_cam.fov = 62.0
			_cam.far = 4000.0
			add_child(_cam)
		_game_cam = get_viewport().get_camera_3d()
		_cam.make_current()
	elif _cam != null and _cam.current and _game_cam != null:
		_game_cam.make_current()


func _cond(c: String) -> void:
	var hour := float(c.get_slice("@", 0))
	var w := StringName(c.get_slice("@", 1))
	Game.env.call("set_time_of_day", hour)
	Game.env.call("set_weather", w, true)


func _look(views: PackedStringArray, conds: PackedStringArray) -> void:
	var n := 0
	for v in views:
		if not await _set_view(v):
			g.log_line("view %s: none" % v)
			continue
		for c in conds:
			_cond(c)
			await g._wait(1.2)
			# Debug: --hide=Name hides every node of that name (e.g. Curtain) before the frame.
			var hide := _arg("hide", "")
			if hide != "":
				for nd: Node in get_tree().root.find_children(hide, "", true, false):
					(nd as Node3D).visible = false
			await g.shot("%s_%s" % [v, c.replace("@", "h_").replace(".", "_")])
			n += 1
		_log_state(v)
	_free_cam(false)
	g.log_line("look frames: %d" % n)
	g.check(n > 0, "look frames taken (%d)" % n)


func _log_state(v: String) -> void:
	if _arg("curtains", "") != "":
		var cam := get_viewport().get_camera_3d()
		for nd: Node in get_tree().root.find_children("Curtain", "", true, false):
			var c3 := nd as MeshInstance3D
			if c3 != null and c3.is_visible_in_tree() and c3.global_position.distance_to(cam.global_position) < 120.0:
				g.log_line("  curtain %s at %s dist %.1f size %s mat %s" % [c3.get_parent().name, str(c3.global_position.round()),
					c3.global_position.distance_to(cam.global_position), str((c3.mesh as QuadMesh).size), str(c3.material_override.get("shader").resource_path) if c3.material_override else "-"])
	var amb: Node = world.rally.get("ambience")
	var env: Node = Game.env
	g.log_line("  %s: ambience %s fen %.2f lamps lit %d" % [v, str(amb.call("debug_state")) if amb != null else "-",
		float(env.call("fen_factor")), int(env.get("lamps").call("lit_count")) if env.get("lamps") != null else -1])


# ------------------------------------------------------------------ perf

var _ft := PackedFloat32Array()
var _sampling := false
var _last_us := 0
var _slow: PackedStringArray = []
var _nodes_last := 0
var _objs_last := 0
var _tex_last := 0.0
var _buf_last := 0.0


func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	if _sampling and _last_us > 0:
		_ft.append((now - _last_us) / 1000.0)
		if _ft[_ft.size() - 1] > 40.0 and _slow.size() < 12 and Game.player_car != null:
			var cp := Game.player_car.global_position
			_slow.append("%.1f ms at frame %d (%.0f, %.0f) %.0f km/h, %.1f s; process %.1f ms, physics %.1f ms, nodes %+d, objects %+d, draws %d, tex %+.1f MB, buf %+.1f MB, rcpu %.1f ms, gpu %.1f ms" % [_ft[_ft.size() - 1], _ft.size(), cp.x, cp.z, Game.player_car.get_speed_kmh(), Time.get_ticks_msec() / 1000.0,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - _nodes_last, int(Performance.get_monitor(Performance.OBJECT_COUNT)) - _objs_last,
				int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0 - _tex_last, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0 - _buf_last,
				RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu(), RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())])
	_last_us = now
	_nodes_last = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_objs_last = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	_tex_last = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0
	_buf_last = Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0


## Drives the stage road (SS1 start on) with a careful driver for --secs seconds and measures every rendered frame:
## average FPS, p5 FPS (95th percentile frame time), worst frame, frames over 50 ms, memory. Frames within 2 s of a
## reset (teleport) are left out like a loading screen would be. Run at 1920x1080, quality 2 (high).
func _perf() -> void:
	var secs := float(_arg("secs", "180"))
	g.log_line("perf: load to first drive %.1f s (engine start to streamed world), quality %s, window %s" % [
		Time.get_ticks_msec() / 1000.0, str(Settings.get_value("quality", 2)), str(get_viewport().get_visible_rect().size)])
	var st: Dictionary = world.data.meta["rally"]["stages"][0]
	var road: RoadNetwork.Road = world.data.network.get_road(String(st["road"]))
	var race: Node = (load("res://tools/tests/rally_verify_race.gd") as GDScript).new()
	race.set("world", world)
	add_child(race)
	await g.place(road, float(st["s0"]))
	await g._wait(float(_arg("wait", "2")))
	var f := RoadFollower.new()
	f.setup(road, float(st["s0"]), 1, 0.0)
	f.lat_accel = 4.8
	var t := 0.0
	var still := 0.0
	var skip := 0.0
	var resets := 0
	var last := Game.player_car.global_position
	var dist := 0.0
	_ft.clear()
	_slow.clear()
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_last_us = 0
	_sampling = true
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	var vmem0 := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	while t < secs:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		var car := Game.player_car
		f.target_speed = float(race.call("_feature_kmh", road, f.s, 100.0)) / 3.6
		f.drive(car, dt)
		var step := car.global_position.distance_to(last)
		if step > 8.0:
			resets += 1
			_sampling = false
			skip = 2.0
		else:
			dist += step
		last = car.global_position
		if skip > 0.0:
			skip -= dt
			if skip <= 0.0:
				_last_us = 0
				_sampling = true
		if car.get_speed_kmh() < 2.0 and t > 4.0:
			still += dt
			if still > 4.0:
				still = 0.0
				Game.respawn()
				var p := Game.player_car.global_position
				var best := f.s
				var bd := INF
				for k in range(-40, 41):
					var d := road.point_at(f.s + k * 2.0).distance_squared_to(p)
					if d < bd:
						bd = d
						best = f.s + k * 2.0
				f = RoadFollower.new()
				f.setup(road, best, 1, 0.0)
				f.lat_accel = 4.8
		else:
			still = 0.0
	_sampling = false
	var mem1 := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	var vmem1 := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	for sl in _slow:
		g.log_line("perf slow frame: " + sl)
	var sorted := _ft.duplicate()
	sorted.sort()
	var total := 0.0
	var over := 0
	for x in _ft:
		total += x
		if x > 50.0:
			over += 1
	var n := sorted.size()
	var avg := n / (total / 1000.0) if total > 0.0 else 0.0
	var p95 := sorted[int(n * 0.95)] if n > 0 else 0.0
	var p99 := sorted[int(n * 0.99)] if n > 0 else 0.0
	var worst := sorted[n - 1] if n > 0 else 0.0
	g.log_line("perf fen: %d frames in %.1f s, %.2f km, avg %.1f FPS, p5 %.1f FPS, p1 %.1f FPS, worst %.1f ms, over 50 ms %d, resets %d" % [
		n, total / 1000.0, dist / 1000.0, avg, 1000.0 / maxf(p95, 0.001), 1000.0 / maxf(p99, 0.001), worst, over, resets])
	g.log_line("perf fen: memory static %.0f -> %.0f MB, video %.0f -> %.0f MB" % [mem0, mem1, vmem0, vmem1])
	var rep := {"avg_fps": avg, "p5_fps": 1000.0 / maxf(p95, 0.001), "p1_fps": 1000.0 / maxf(p99, 0.001), "worst_frame_ms": worst,
		"frames_over_50ms": over, "mem_static_mb": mem1, "video_mb": vmem1, "distance_km": dist / 1000.0, "resets": resets,
		"quality": Settings.get_value("quality", 2), "size": str(get_viewport().get_visible_rect().size)}
	var out := FileAccess.open("res://qa_output/rally/perf_%s.json" % _arg("tag", "fen"), FileAccess.WRITE)
	if out != null:
		out.store_string(JSON.stringify(rep, "  "))
	g.check(avg >= 80.0, "fen average FPS >= 80 (%.1f)" % avg)
	g.check(1000.0 / maxf(p95, 0.001) >= 55.0, "fen p5 FPS >= 55 (%.1f)" % (1000.0 / maxf(p95, 0.001)))
	g.check(worst <= 50.0, "no frame over 50 ms (worst %.1f ms, %d over)" % [worst, over])


# ------------------------------------------------------------------ cost

## Frame cost of the zone at a fixed spot (default: the Ring beside the zone): the car stands, the frame time, the
## draw calls and the render CPU time are averaged over --win seconds per setup, the setups alternate --cycles times.
## Setups: all on; the rally node off (not processing, hidden); the dressing over the zone by part hidden (fen tree
## full models, their shadow proxies, low models, far stand-ins, the fen plants, the rest); the zone dressing without
## shadows; all zone dressing hidden.
func _cost() -> void:
	g.part = "cost"
	var road: RoadNetwork.Road = world.data.network.get_road(_arg("road", "ring"))
	await g.place(road, float(_arg("s", "2300")))
	var car := Game.player_car
	car.in_throttle = 0.0
	car.in_brake = 1.0
	await g._wait(5.0)
	var rally: Node = world.get("rally")
	var box: Rect2 = rally.get("box")
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	# mesh RID -> part
	var Rules: GDScript = load("res://scripts/world/dressing_rules.gd")
	var far_meshes: Dictionary = Rules.get("far_meshes")
	var PropLibrary: GDScript = load("res://scripts/world/prop_library.gd")
	var part_of := {}
	for nm: String in ["Tree_Spruce_A", "Tree_Spruce_B", "Tree_Willow", "Tree_Alder", "Tree_Birch_Swamp", "Tree_Snag"]:
		for pair: Array in [["tree_full", PropLibrary.mesh(nm)], ["tree_proxy", PropLibrary.shadow_proxy(nm)],
				["tree_low", PropLibrary.low(nm)], ["tree_far", far_meshes.get(nm)]]:
			if pair[1] != null:
				part_of[(pair[1] as Mesh).get_rid()] = pair[0]
	for nm: String in ["Stump_Roots", "Log_Fallen", "Reeds_Tall", "Sedge_Tuft", "Moss_Hummock", "Lily_Pads", "Fern_Clump"]:
		var pm: Mesh = PropLibrary.mesh(nm)
		if pm != null:
			part_of[pm.get_rid()] = "plant"
	var name_of := {}
	var kits: Dictionary = PropLibrary.get("KITS")
	for kit: String in kits:
		for nm: String in kits[kit]:
			for pair: Array in [[nm, PropLibrary.mesh(nm)], [nm + "_Low", PropLibrary.low(nm)], [nm + "_Proxy", PropLibrary.shadow_proxy(nm)],
					[nm + "_Cards", PropLibrary.cards(nm)], [nm + "_Far", far_meshes.get(nm)]]:
				if pair[1] != null:
					name_of[(pair[1] as Mesh).get_rid()] = pair[0]
	var rest_names := {}
	var dressing: Node = Game.get_meta(&"dressing") as Node
	var parts := {}
	var fen_inst := 0
	var chunks: Dictionary = dressing.get("chunks")
	for key: Vector2i in chunks:
		var r := Rect2(-2048.0 + key.x * 128.0, -2048.0 + key.y * 128.0, 128.0, 128.0)
		if not box.intersects(r):
			continue
		var c: Object = chunks[key]
		fen_inst += int(c.get("instances"))
		var rids: Array = c.get("rids")
		for i in range(0, rids.size() - 1, 2):  # instance, multimesh pairs
			var mrid: RID = RenderingServer.multimesh_get_mesh(rids[i + 1])
			var p: String = part_of.get(mrid, "rest")
			if p == "rest":
				var rn: String = name_of.get(mrid, "?")
				rest_names[rn] = int(rest_names.get(rn, 0)) + 1
			if not parts.has(p):
				parts[p] = []
			(parts[p] as Array).append(rids[i])
	var counts := []
	for p: String in parts:
		counts.append("%s %d" % [p, (parts[p] as Array).size()])
	g.log_line("cost rest by mesh: %s" % str(rest_names))
	g.log_line("cost at %s s=%s: %d dressing instances over the zone; render instances: %s" % [road.id, _arg("s", "2300"), fen_inst, ", ".join(counts)])
	var win := float(_arg("win", "4"))
	var setups: Array = _arg("setups", "all,rally_off,tree_full,tree_proxy,tree_low,tree_far,plant,rest,no_shadow,zone_off").split(",")
	var res := {}
	for k: String in setups:
		res[k] = [[], [], []]
	for cyc in int(_arg("cycles", "3")):
		for k: String in setups:
			var r_off := k == "rally_off"
			rally.process_mode = Node.PROCESS_MODE_DISABLED if r_off else Node.PROCESS_MODE_INHERIT
			(rally as Node3D).visible = not r_off
			for p: String in parts:
				for rid: RID in parts[p]:
					# no_shadow: the proxies hidden and the low models without shadows (the fen plants cast none)
					RenderingServer.instance_set_visible(rid, not (k == p or k == "zone_off" or (k == "no_shadow" and p == "tree_proxy")))
					if p == "tree_low":
						RenderingServer.instance_geometry_set_cast_shadows_setting(rid, RenderingServer.SHADOW_CASTING_SETTING_OFF if k == "no_shadow"
							else RenderingServer.SHADOW_CASTING_SETTING_ON)
			await g._wait(1.0)
			_ft.clear()
			_last_us = 0
			_sampling = true
			var draws := 0.0
			var rcpu := 0.0
			var n := 0
			var t := 0.0
			while t < win:
				await get_tree().process_frame
				t += get_process_delta_time()
				draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
				rcpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
				n += 1
			_sampling = false
			var tot := 0.0
			for x in _ft:
				tot += x
			(res[k][0] as Array).append(tot / maxf(_ft.size(), 1))
			(res[k][1] as Array).append(draws / maxf(n, 1))
			(res[k][2] as Array).append(rcpu / maxf(n, 1))
	rally.process_mode = Node.PROCESS_MODE_INHERIT
	(rally as Node3D).visible = true
	var b := [0.0, 0.0, 0.0]
	for k: String in setups:
		var m := [0.0, 0.0, 0.0]
		for i in 3:
			var arr: Array = res[k][i]
			for x in arr:
				m[i] += float(x)
			m[i] /= maxf(arr.size(), 1)
		if k == "all":
			b = m
		g.log_line("cost %-10s frame %.3f ms (%s) draws %.0f render cpu %.3f ms | diff frame %+.3f draws %+.0f rcpu %+.3f" % [k, m[0],
			", ".join((res[k][0] as Array).map(func(x): return "%.2f" % x)), m[1], m[2], m[0] - b[0], m[1] - b[1], m[2] - b[2]])
	g.log_line("cost nodes %d, rally nodes %d" % [get_tree().get_node_count(), _count_nodes(rally)])


func _count_nodes(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count_nodes(ch)
	return c


# ------------------------------------------------------------------ shots

## Showcase frames: still views under chosen light and weather, and driving frames (splash through a ford, a jump in
## the air, mud spray, the muddy car) taken while the careful driver is at the spot.
func _shots() -> void:
	g.part = "shots"
	var still := [["aerial", "7@clear"], ["aerial", "15@cloudy"], ["ford", "6.6@clear"], ["bridge", "10@fog"], ["park", "21.4@clear"],
		["park", "13@clear"], ["sawmill", "18.6@clear"], ["forest", "1@clear"], ["rx", "16@storm"], ["corduroy", "14@rain"],
		["jump", "12@clear"]]
	# --still=0 retakes only the driving frames
	if _arg("still", "1") == "0":
		still.clear()
	for sv: Array in still:
		if await _set_view(String(sv[0])):
			_cond(String(sv[1]))
			await g._wait(1.5)
			await g.shot("%s_%s" % [sv[0], String(sv[1]).replace("@", "h_").replace(".", "_")])
	_free_cam(false)
	await _drive_shot("ford", "15@rain", 52.0, "in")
	await _drive_shot("jump", "16@clear", 78.0, "air")
	await _drive_shot("ford", "21.6@clear", 45.0, "in")
	await _drive_shot("mud", "11@cloudy", 55.0, "in")
	# The car after the mud bath.
	await g._wait(1.0)
	await g.shot("muddy_car")


func _drive_shot(kind: String, cond: String, kmh: float, trigger: String) -> void:
	var ft := _feature(kind, 1 if kind == "ford" and cond.begins_with("21") else 0)
	if ft.is_empty():
		return
	var road: RoadNetwork.Road = world.data.network.get_road(String(ft["road"]))
	var s0 := float(ft.get("s0", ft.get("s", 0.0)))
	_cond(cond)
	await g.place(road, s0 - 90.0)
	await g._wait(0.8)
	var f := RoadFollower.new()
	f.setup(road, s0 - 90.0, 1, 0.0)
	f.lat_accel = 4.8
	f.target_speed = kmh / 3.6
	var t := 0.0
	var shot := false
	while t < 20.0 and not shot:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		var car := Game.player_car
		f.drive(car, dt)
		var go := false
		if trigger == "air":
			go = f.s > s0 and car.wheels_on_ground == 0 and car.global_position.y > road.point_at(f.s).y + 0.6
		else:
			go = f.s >= s0 + 4.0
		if go:
			shot = true
			await g.shot("drive_%s_%s" % [kind, cond.replace("@", "h_").replace(".", "_")])
	# Drive on a little so the next frame shows the car after it.
	var t2 := 0.0
	while t2 < 2.5:
		await get_tree().physics_frame
		t2 += get_physics_process_delta_time()
		f.drive(Game.player_car, get_physics_process_delta_time())
	Game.player_car.in_throttle = 0.0
	Game.player_car.in_brake = 1.0
	g.log_line("drive shot %s %s: %s" % [kind, cond, "taken" if shot else "missed"])
