extends RefCounted
## QA mode "uishots" (qa_director.gd): fixed scenes for before / after frames of the HUD, the world markings of
## the activities, the map and the menus, plus the measured HUD coverage.
##   --qa=uishots [--shot-dir=res://qa_output/ui_minimal/before] [--only=drive,region,zone]
## Groups: menus map drive region zone trap race city (the before / after pairs), drift jump tt flag gps toast
## read flicker. Options: --zone=<id> --trap=<id> --race=<id> --drift=<id>
## --jump=<id> --city-race=<id> --drive-road=<id> --drive-s=<arclength> --region-s=<ring arclength of a border> --gps-s=<arclength> --gps-road=<id, default ring>
## --car=<id>. --only=scan lists straight stretches and region borders of the ring (to choose those spots).
## Every scene sets its own time, weather and car position (traffic off unless --traffic is given, day clock
## stopped, every event discovered) and is captured at a fixed spot of the road, so two runs give the same
## frame apart from the UI.
## HUD coverage: with the tree paused and the HUD frozen, each visible HUD widget is drawn alone over a black
## and then a white backdrop placed under the HUD layer; alpha = 1 - (white - black) per pixel. "touched" is
## the number of pixels with alpha above 3 %, "ink" the alpha-weighted area. The total is the union of the
## widgets (a sampled full-frame pass is printed as a cross-check). The 3D route ribbon and the floating
## labels of gates are world geometry and are not part of the number.
## Writes <shot-dir>/<scene>.png, <scene>_hudmask.png (alpha of the HUD), <scene>_onwhite.png (the HUD over pure
## white: worst case for legibility), coverage.json and coverage.txt.

const MenuBase := preload("res://scripts/ui/menu_base.gd")

const GROUPS: PackedStringArray = ["menus", "map", "drive", "region", "zone", "trap", "race", "city", "drift", "jump", "tt",
	"flag", "gps", "toast", "read", "flicker"]
const START_CAR := "kestrel_r4"
const DRIVE_ROAD := "expressway"
const DRIVE_S := 30.0
## Ring arclength of the GPS scene (bends ahead, so the route ribbon is not hidden behind the car).
const GPS_S := 9861.0
## Alpha (0..255) above which a pixel counts as covered by the HUD.
const TOUCH_MIN := 8
## A toast lives this long at most (ms): scenes wait it out.
const QUIET_MS := 6200
## The controls hint shown after loading is gone after this (ms).
const HINT_MS := 14500
const FAKE_ACTIVITY := {"id": "qa_ui", "title": "Gale Ridge", "kind": "speed_zone", "primary": "176 km/h",
	"secondary": "Average speed  ·  420 m to go  ·  Gold 165 km/h", "progress": 0.62}

var qa: QaDirector
var tree: SceneTree
var ui: Node
var mgr: Node
var world: World
var net: RoadNetwork
var car: CarController
var follower: RoadFollower
var coverage: Dictionary = {}
var _only: PackedStringArray = []
var _loaded_ms := 0
var _note_ms := 0
var _hint_until := 0
var _finished := ""
var _info: Dictionary = {}
var _zone := ""
var _zone_changes := 0
var _fake := false


static func run(director: QaDirector) -> void:
	var r: Variant = new()
	await r.go(director)


func go(director: QaDirector) -> void:
	qa = director
	tree = qa.get_tree()
	ui = Game.hud
	mgr = Game.activities
	world = Game.world as World
	if ui == null or mgr == null or world == null:
		qa.log_line("uishots needs the open world, the activities and the UI")
		return
	net = world.data.network
	_loaded_ms = Time.get_ticks_msec()
	_note_ms = _loaded_ms
	_hint_until = _loaded_ms + HINT_MS
	var only := QaDirector._arg("only", "")
	_only = only.split(",", false) if only != "" else GROUPS
	var ci: Variant = Game.main.get("car_input")
	if ci is CarInput:
		(ci as CarInput).enabled = false
	# The HUD the player gets from a fresh settings file, whatever this PC's settings say (memory only).
	var args := " ".join(OS.get_cmdline_user_args())
	for kv: Array in [["units_mph", false], ["show_fps", true], ["show_minimap", true], ["hud_visible", true], ["show_telemetry", false]]:
		if not args.contains("--set=%s=" % String(kv[0])):
			Settings.set_value(String(kv[0]), kv[1], false)
	if QaDirector._arg("traffic", "") == "" and Game.traffic != null and Game.traffic.has_method("set_density"):
		Game.traffic.call("set_density", 0.0)
	var seen: Dictionary = Game.discovered.get("events", {})
	for ev: Dictionary in mgr.call("get_activity_list"):
		seen[String(ev["id"])] = true
	Game.discovered["events"] = seen
	# The same player whatever this PC's save file holds (QA mode never writes the save): stock starter car,
	# no personal bests, fixed credits.
	Game.personal_bests = {}
	Game.upgrades = {}
	Game.tuning = {}
	Game.paints = {}
	Game.credits = 12500
	Game.spawn_car(maxi(Game.find_car_index(QaDirector._arg("car", START_CAR)), 0), true)
	Game.stats_changed.emit()
	await qa._wait(0.5)
	Game.set_time_scale(0.0)
	if Game.camera_rig != null:
		Game.camera_rig.call("set_mode", CameraRig.Mode.CHASE_NEAR, false)
	Game.notification.connect(_on_note)
	Game.activity_finished.connect(_on_finished)
	Game.activity_update.connect(_on_update)
	Game.region_changed.connect(_on_region)
	tree.physics_frame.connect(_on_physics)
	car = Game.player_car
	for g in _only:
		qa.log_line("uishots group %s" % g)
		match g:
			"scan":
				_g_scan()
			"menus":
				await _g_menus()
			"map":
				await _g_map()
			"drive":
				await _g_drive()
			"region":
				await _g_region()
			"zone":
				await _g_zone(QaDirector._arg("zone", "sz_vale"), "speed_zone", 150.0)
			"trap":
				await _g_trap()
			"race":
				await _g_race()
			"city":
				await _g_city()
			"drift":
				await _g_zone(QaDirector._arg("drift", "dz_highmoor"), "drift_zone", 85.0)
			"jump":
				await _g_jump()
			"tt":
				await _g_tt()
			"flag":
				await _g_flag()
			"gps":
				await _g_gps()
			"toast":
				await _g_toast()
			"read":
				await _g_read()
			"flicker":
				await _g_flicker()
		await _reset()
	tree.physics_frame.disconnect(_on_physics)
	_write_coverage()


# ------------------------------------------------------------------ signals / driving

func _on_note(_title: String, _body: String, _kind: StringName) -> void:
	_note_ms = Time.get_ticks_msec()


func _on_finished(id: String, _result: Dictionary) -> void:
	_finished = id


func _on_update(info: Dictionary) -> void:
	_info = info


func _on_region(zone: String) -> void:
	_zone = zone
	_zone_changes += 1


func _on_physics() -> void:
	if tree.paused:
		return
	if _fake:
		Game.activity_update.emit(FAKE_ACTIVITY)
	car = Game.player_car
	if follower != null and car != null and is_instance_valid(car):
		follower.drive(car, 1.0 / Engine.physics_ticks_per_second)


func _prep(hour: float, weather: String) -> void:
	Game.set_time_of_day(hour)
	Game.set_weather(weather, true)


func _park() -> void:
	follower = null
	_fake = false
	car = Game.player_car
	if car != null and is_instance_valid(car):
		car.in_throttle = 0.0
		car.in_brake = 0.0
		car.in_steer = 0.0
		car.in_hold = true


## Puts the parked car on `road` at arclength s, facing travel direction d, and waits for the streaming.
func _place(road: RoadNetwork.Road, s: float, d: int) -> void:
	_park()
	var lane := road.lane_offset(1) if road.traffic else 0.0
	Game.main.call("teleport_to", {"position": road.surface_point(s, lane * d), "forward": road.flat_tangent_at(s) * d})
	await qa._wait_streamed()
	car = Game.player_car
	car.freeze = false
	if Game.env != null and Game.env.has_method("is_night"):
		car.headlights_on = bool(Game.env.call("is_night"))
	await qa._wait(0.5)


## Sets the parked car rolling at kmh along the road with the lane follower.
func _go(road: RoadNetwork.Road, s: float, d: int, kmh: float) -> void:
	var lane := road.lane_offset(1) if road.traffic else 0.0
	car = Game.player_car
	car.in_hold = false
	await tree.physics_frame
	_launch(road.flat_tangent_at(s) * d, kmh)
	var f := RoadFollower.new()
	f.setup(road, s, d, lane)
	f.target_speed = kmh / 3.6
	f.lat_accel = 6.0 if road.surface == &"asphalt" else 3.4
	f.respect_traffic = false
	follower = f
	await tree.physics_frame
	await tree.physics_frame
	qa.log_line("uishots: go %s s=%.0f dir %d at %s -> %.0f km/h" % [road.id, s, d, str(car.global_position.round()), car.get_speed_kmh()])


func _launch(fwd: Vector3, kmh: float) -> void:
	var v := kmh / 3.6
	car.linear_velocity = fwd * v
	var radius := car.wheels[0].radius if not car.wheels.is_empty() else 0.33
	var best := 1
	for g in car.data.gear_ratios.size():
		var rpm := v / radius * car.data.gear_ratios[g] * car.data.final_drive * 60.0 / TAU
		best = g + 1
		if rpm < car.data.redline_rpm * 0.85:
			break
	car.gear = best
	for w in car.wheels:
		w.omega = v / w.radius


## Drives until the lane follower has reached arclength `s_target` of its road (in its travel direction; the
## follower's arclength is continuous, also over the seam of a loop road). False on timeout.
func _drive_to(s_target: float, timeout := 30.0) -> bool:
	for i in int(timeout * Engine.physics_ticks_per_second):
		await tree.physics_frame
		if follower == null or (follower.s - s_target) * follower.dir >= 0.0:
			return true
	qa.log_line("uishots: drive_to %.0f timed out at %.0f" % [s_target, follower.s])
	return false


## Arclength `to_s` taken one lap further when it lies behind `from_s` in travel direction d on a loop road.
func _ahead(road: RoadNetwork.Road, from_s: float, to_s: float, d: int) -> float:
	if road.loop and (to_s - from_s) * d < 0.0:
		return to_s + d * road.length
	return to_s


func _drive_for(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await tree.physics_frame


## Waits until the toasts, the controls hint, the region popup and a result banner are gone.
func _quiet(max_s := 24.0) -> void:
	var t0 := Time.get_ticks_msec()
	var hud: Variant = ui.get("hud")
	while Time.get_ticks_msec() - t0 < max_s * 1000.0:
		var now := Time.get_ticks_msec()
		var busy := now - _note_ms < QUIET_MS or now < _hint_until
		if not busy and hud is Node:
			busy = _popup_showing() or _banner_showing()
		if not busy:
			return
		await tree.process_frame
	qa.log_line("uishots: HUD not quiet after %.0f s" % max_s)


func _popup_showing() -> bool:
	var hud: Variant = ui.get("hud")
	var rp: Variant = (hud as Node).get("region_popup") if hud is Node else null
	return rp is Node and (rp as Node).has_method("is_showing") and bool((rp as Node).call("is_showing"))


func _banner_showing() -> bool:
	var hud: Variant = ui.get("hud")
	var act: Variant = (hud as Node).get("activity") if hud is Node else null
	return act is Node and (act as Node).has_method("banner_visible") and bool((act as Node).call("banner_visible"))


func _event(id: String) -> Dictionary:
	for ev: Dictionary in mgr.call("get_activity_list"):
		if String(ev["id"]) == id:
			return ev
	qa.log_line("uishots: no event %s" % id)
	return {}


func _target(target_name: String) -> Dictionary:
	for t: Dictionary in Game.get_teleport_targets():
		if String(t["name"]) == target_name:
			return t
	qa.log_line("uishots: no teleport target %s" % target_name)
	return {}


## Arclength on `road` next to a teleport target (fallback when the target is elsewhere).
func _target_s(road: RoadNetwork.Road, target_name: String, fallback: float) -> float:
	var t := _target(target_name)
	if t.is_empty():
		return fallback
	var res := net.nearest(t["position"], 80.0, func(r: RoadNetwork.Road) -> bool: return r == road)
	return float(res.get("s", fallback))


func _session_state() -> int:
	var sess: Variant = mgr.get("session")
	if sess is RefCounted and "state" in sess:
		return int((sess as RefCounted).get("state"))
	return 0


func _reset() -> void:
	_park()
	mgr.call("cancel_session", "QA scene done")
	Game.clear_waypoint()
	var m := MenuBase.open_menu_node(tree)
	if m != null:
		m.call("close_menu")
	if tree.paused:
		tree.paused = false
	await qa._wait(0.3)


# ------------------------------------------------------------------ capture / coverage

func _freeze(on: bool) -> void:
	tree.paused = on
	var hr: Variant = ui.get("hud_root")
	if hr is Node:
		(hr as Node).process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT


## Screenshot of the current moment (world and HUD frozen for it) and, with `measure`, its HUD coverage.
func _capture(scene: String, measure := true) -> void:
	var c := Game.player_car
	qa.log_line("uishots: %s at %s, %.0f km/h, %.2f h %s" % [scene, str(c.global_position.round()), c.get_speed_kmh(),
		Game.get_time_of_day(), String(Game.get_weather())])
	_freeze(true)
	await tree.process_frame
	await qa.shot(scene)
	if measure:
		await _measure(scene)
	_freeze(false)
	await tree.process_frame


func _widgets(hud_root: Node) -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	var hud: Variant = ui.get("hud")
	for c in hud_root.get_children():
		if hud is Node and c == hud:
			for cc in c.get_children():
				if cc is CanvasItem:
					out.append(cc as CanvasItem)
		elif c is CanvasItem:
			out.append(c as CanvasItem)
	return out


func _grab(back: ColorRect, col: Color) -> Image:
	back.color = col
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var img := qa.get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


func _measure(scene: String) -> void:
	var hr: Variant = ui.get("hud_root")
	if not (hr is CanvasItem):
		return
	var hud_root := hr as CanvasItem
	var layer := CanvasLayer.new()
	layer.layer = int(ui.get("layer")) - 1
	var back := ColorRect.new()
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(back)
	qa.add_child(layer)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var black := await _grab(back, Color.BLACK)
	var white := await _grab(back, Color.WHITE)
	# The whole HUD over pure white: the worst case for its legibility (snow, bright sky).
	white.save_png(qa.out_dir.path_join(scene + "_onwhite.png"))
	var iw := black.get_width()
	var ih := black.get_height()
	var sampled := _scan(black, white, PackedByteArray(), 3)
	var mask := PackedByteArray()
	mask.resize(iw * ih)
	mask.fill(0)
	var widgets := _widgets(hud_root)
	var vis: Array[bool] = []
	for w in widgets:
		vis.append(w.visible)
	var rows: Array = []
	var touched := 0
	var ink := 0.0
	if hud_root.is_visible_in_tree():
		for i in widgets.size():
			if not vis[i]:
				continue
			for k in widgets.size():
				widgets[k].visible = k == i
			var wb := await _grab(back, Color.BLACK)
			var ww := await _grab(back, Color.WHITE)
			var st := _scan(wb, ww, mask, 1)
			if int(st["touched"]) == 0:
				continue
			touched += int(st["new"])
			ink += float(st["ink"])
			var r: Rect2i = st["rect"]
			rows.append({"name": String(widgets[i].name), "touched": int(st["touched"]), "touched_pct": 100.0 * int(st["touched"]) / (iw * ih),
				"ink_pct": 100.0 * float(st["ink"]) / (iw * ih), "rect": [r.position.x, r.position.y, r.size.x, r.size.y]})
		for k in widgets.size():
			widgets[k].visible = vis[k]
	layer.queue_free()
	Image.create_from_data(iw, ih, false, Image.FORMAT_L8, mask).save_png(qa.out_dir.path_join(scene + "_hudmask.png"))
	var screen := iw * ih
	coverage[scene] = {"screen": [iw, ih], "touched": touched, "touched_pct": 100.0 * touched / screen, "ink_pct": 100.0 * ink / screen,
		"sampled_pct": 100.0 * int(sampled["touched"]) * 9.0 / screen, "widgets": rows}
	qa.log_line(_coverage_line(scene))


## Pixels the HUD covers in a black / white pair. step 1: exact, marks `mask` (alpha per pixel, max of the
## widgets) and counts the pixels no earlier widget marked ("new"); step 3: sampled, no mask.
static func _scan(black: Image, white: Image, mask: PackedByteArray, step: int) -> Dictionary:
	var bd := black.get_data()
	var wd := white.get_data()
	var iw := black.get_width()
	var ih := black.get_height()
	var lim := 255 - TOUCH_MIN
	var x0 := iw
	var y0 := ih
	var x1 := -1
	var y1 := -1
	var coarse := 0
	# Sampled pass: bounding box of what was drawn.
	for y in range(0, ih, 3):
		var i := y * iw * 3
		for x in range(0, iw, 3):
			if mini(mini(wd[i] - bd[i], wd[i + 1] - bd[i + 1]), wd[i + 2] - bd[i + 2]) < lim:
				coarse += 1
				x0 = mini(x0, x)
				x1 = maxi(x1, x)
				y0 = mini(y0, y)
				y1 = maxi(y1, y)
			i += 9
	if step != 1 or x1 < 0:
		return {"touched": coarse, "new": 0, "ink": 0.0, "rect": Rect2i()}
	x0 = maxi(x0 - 16, 0)
	y0 = maxi(y0 - 16, 0)
	x1 = mini(x1 + 16, iw - 1)
	y1 = mini(y1 + 16, ih - 1)
	var touched := 0
	var fresh := 0
	var ink := 0
	var bx0 := iw
	var by0 := ih
	var bx1 := -1
	var by1 := -1
	for y in range(y0, y1 + 1):
		var i := (y * iw + x0) * 3
		var m := y * iw + x0
		for x in range(x0, x1 + 1):
			var d := mini(mini(wd[i] - bd[i], wd[i + 1] - bd[i + 1]), wd[i + 2] - bd[i + 2])
			if d < lim:
				var a := 255 - maxi(d, 0)
				touched += 1
				ink += a
				if mask[m] == 0:
					fresh += 1
				if a > mask[m]:
					mask[m] = a
				bx0 = mini(bx0, x)
				bx1 = maxi(bx1, x)
				by0 = mini(by0, y)
				by1 = maxi(by1, y)
			i += 3
			m += 1
	return {"touched": touched, "new": fresh, "ink": ink / 255.0, "rect": Rect2i(bx0, by0, bx1 - bx0 + 1, by1 - by0 + 1)}


func _coverage_line(scene: String) -> String:
	var c: Dictionary = coverage[scene]
	var parts := PackedStringArray()
	for w: Dictionary in c["widgets"]:
		var r: Array = w["rect"]
		parts.append("%s %.2f%% (%dx%d at %d,%d)" % [w["name"], w["touched_pct"], r[2], r[3], r[0], r[1]])
	return "coverage %-20s touched %7d px = %5.2f %%  ink %5.2f %%  (sampled %5.2f %%)  |  %s" % [scene, c["touched"], c["touched_pct"],
		c["ink_pct"], c["sampled_pct"], "  |  ".join(parts)]


## Merges this run's numbers into <shot-dir>/coverage.json (runs are made group by group) and rewrites the table.
func _write_coverage() -> void:
	var path := qa.out_dir.path_join("coverage.json")
	var all: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			all = parsed
	for k: String in coverage:
		all[k] = coverage[k]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(all, "\t"))
		f.close()
	var names := all.keys()
	names.sort()
	var lines := PackedStringArray()
	for k: String in names:
		var c: Dictionary = all[k]
		var parts := PackedStringArray()
		for w: Dictionary in c["widgets"]:
			parts.append("%s %.2f%%" % [w["name"], w["touched_pct"]])
		lines.append("%-22s touched %6.2f %%  ink %6.2f %%  |  %s" % [k, c["touched_pct"], c["ink_pct"], "  |  ".join(parts)])
	var t := FileAccess.open(qa.out_dir.path_join("coverage.txt"), FileAccess.WRITE)
	if t != null:
		t.store_string("\n".join(lines) + "\n")
		t.close()


# ------------------------------------------------------------------ scenes

func _at_target(target_name: String, hour: float, weather: String) -> void:
	_prep(hour, weather)
	_park()
	Game.teleport(target_name)
	await qa._wait_streamed()
	car = Game.player_car
	car.freeze = false
	car.in_hold = true
	if Game.env != null and Game.env.has_method("is_night"):
		car.headlights_on = bool(Game.env.call("is_night"))
	await qa._wait(0.8)


func _g_menus() -> void:
	await _at_target("Sunward Festival", 13.0, "clear")
	var pause := MenuBase.find_menu(tree, &"pause")
	if pause != null:
		pause.call("open_menu")
		var pages: PackedStringArray = ["overview", "settings", "controls"]
		for i in pages.size():
			pause.call("show_page", i)
			await qa._wait(0.5)
			await qa.shot("pause_" + pages[i])
		# The overview again with an unpaid fine (memory only): the debt lines under the credits.
		var eco: Variant = Game.police.get("economy") if Game.police != null else null
		if eco is Object and (eco as Object).get("debt") is int:
			var debt_was := int((eco as Object).get("debt"))
			(eco as Object).set("debt", 1500)
			pause.call("show_page", 0)
			await qa._wait(0.5)
			await qa.shot("pause_debt")
			(eco as Object).set("debt", debt_was)
		pause.call("close_menu")
	await qa._wait(0.4)
	var garage := MenuBase.find_menu(tree, &"garage")
	if garage != null:
		garage.call("open_menu")
		await qa._wait(2.0)
		var tabs: PackedStringArray = ["cars", "paint", "upgrades", "tuning"]
		for i in tabs.size():
			garage.call("select_tab", i)
			await qa._wait(0.8)
			await qa.shot("garage_" + tabs[i])
		garage.call("close_menu")
	await qa._wait(0.6)
	var env_panel := MenuBase.find_menu(tree, &"environment")
	if env_panel != null:
		env_panel.call("open_menu")
		await qa._wait(0.6)
		await qa.shot("env_panel")
		env_panel.call("close_menu")
	await qa._wait(0.4)
	var photo := MenuBase.find_menu(tree, &"photo")
	if photo != null:
		photo.call("open_menu")
		await qa._wait(1.0)
		await qa.shot("photo_mode")
		photo.call("close_menu")
	await qa._wait(0.4)
	var debug := MenuBase.find_menu(tree, &"debug")
	if debug != null:
		debug.call("open_menu")
		await qa._wait(0.6)
		await qa.shot("debug_menu")
		debug.call("close_menu")
	await qa._wait(0.4)


func _g_map() -> void:
	await _at_target("Sunward Festival", 13.0, "clear")
	var wm: Variant = ui.get("world_map")
	if not (wm is Control):
		return
	var map := wm as Control
	map.call("open_menu")
	await qa._wait(0.7)
	await qa.shot("world_map")
	# Closer view of the city with the route to a waypoint, name tags and the card of a hovered marker.
	var city := _target("Velmora - Old Market")
	if not city.is_empty():
		var cp: Vector3 = city["position"]
		Game.set_waypoint(cp)
		map.set("_zoom", float(map.get("_fit")) * 3.4)
		map.set("_center", Vector2(cp.x, cp.z))
		await qa._wait(0.5)
		var best: Node2D = null
		var c: Vector2 = map.call("_to_screen", Vector2(cp.x, cp.z)) + Vector2(160.0, 90.0)
		for sp: Node2D in map.get("_sprites"):
			if sp.visible and (best == null or sp.position.distance_to(c) < best.position.distance_to(c)):
				best = sp
		if best != null:
			map.set("_crosshair", false)
			map.set("_mouse", best.position)
		await qa._wait(0.5)
		await qa.shot("world_map_zoom")
		Game.clear_waypoint()
	map.call("close_menu")
	await qa._wait(0.3)


## Road and start arclength of the ordinary-driving stretch (shared by the drive, gps and toast scenes).
func _drive_road() -> RoadNetwork.Road:
	var r := net.get_road(QaDirector._arg("drive-road", DRIVE_ROAD))
	return r if r != null else net.get_road("ring")


func _drive_s(road: RoadNetwork.Road) -> float:
	var at := QaDirector._arg("drive-at", "")
	if at != "":
		return _target_s(road, at, DRIVE_S)
	return QaDirector._arg("drive-s", str(DRIVE_S)).to_float()


## True when an activity of `road` has a gate between s0 and s1, or a zone of it covers part of that stretch.
func _busy(road: RoadNetwork.Road, s0: float, s1: float) -> bool:
	for ev: Dictionary in mgr.call("get_activity_list"):
		if String(ev["road"]) != road.id:
			continue
		var gates: PackedFloat32Array = ev["gates"]
		for g in gates:
			if g >= s0 and g <= s1:
				return true
		if (String(ev["kind"]) == "speed_zone" or String(ev["kind"]) == "drift") and gates.size() > 1:
			if minf(gates[0], gates[1]) <= s1 and maxf(gates[0], gates[1]) >= s0:
				return true
	return false


## Diagnostic: straight stretches of the country roads, the region borders of the ring, the teleport targets on
## it and the events, to choose the fixed spots of the scenes.
func _g_scan() -> void:
	for r in net.roads:
		if r.city:
			continue
		var top := 0.0
		var top_s := 0.0
		var at_s := 0.0
		while at_s < r.length:
			if r.point_at(at_s).y > top:
				top = r.point_at(at_s).y
				top_s = at_s
			at_s += 30.0
		qa.log_line("scan: road %s %s length %.0f, highest %.0f m at s=%.0f" % [r.id, String(r.surface), r.length, top, top_s])
	for r in net.roads:
		if r.city or r.length < 1200.0 or r.surface != &"asphalt":
			continue
		var s := 0.0
		while s < r.length - (0.0 if r.loop else 500.0):
			var a := r.flat_tangent_at(s)
			var bend := 0.0
			for i in range(1, 10):
				bend = maxf(bend, a.angle_to(r.flat_tangent_at(s + i * 50.0)))
			if bend < deg_to_rad(16.0) and not _busy(r, s - 150.0, s + 700.0):
				var p := r.point_at(s)
				qa.log_line("scan: straight %s s=%.0f %s bend %.1f deg, height %.0f, %d lanes" % [r.id, s, world.zone_at(p),
					rad_to_deg(bend), p.y, r.lanes])
			s += 100.0
	var ring := net.get_road("ring")
	var prev := world.zone_at(ring.point_at(0.0))
	var at := 0.0
	while at < ring.length:
		var z := world.zone_at(ring.point_at(at))
		if z != prev:
			qa.log_line("scan: border s=%.0f %s -> %s%s" % [at, prev, z, "  (activity near)" if _busy(ring, at - 450.0, at + 300.0) else ""])
			prev = z
		at += 20.0
	for t: Dictionary in Game.get_teleport_targets():
		var res := net.nearest(t["position"], 80.0, func(r: RoadNetwork.Road) -> bool: return r == ring)
		if not res.is_empty():
			qa.log_line("scan: target %s at ring s=%.0f" % [String(t["name"]), float(res["s"])])
	for ev: Dictionary in mgr.call("get_activity_list"):
		qa.log_line("scan: event %s %s on %s gates %s dir %d length %.0f" % [String(ev["id"]), String(ev["kind"]), String(ev["road"]),
			str(ev["gates"]), int(ev["dir"]), float(ev["length"])])


func _g_drive() -> void:
	_prep(13.0, "clear")
	var road := _drive_road()
	var s := _drive_s(road)
	await _place(road, s, 1)
	await _quiet()
	await _go(road, s, 1, 140.0)
	await _drive_to(s + 240.0)
	await _capture("drive_day")


func _g_region() -> void:
	_prep(13.0, "clear")
	var ring := net.get_road("ring")
	# First border between two regions along the ring with 400 m of one region before it and no activity around
	# (or the one given with --region-s).
	var border := QaDirector._arg("region-s", "-1").to_float()
	var s := 600.0
	var prev := world.zone_at(ring.point_at(s))
	var run := 0.0
	while border < 0.0 and s < ring.length - 400.0:
		s += 20.0
		var z := world.zone_at(ring.point_at(s))
		if z == prev:
			run += 20.0
			continue
		if run >= 400.0 and not z.begins_with(CityLayout.NAME) and not prev.begins_with(CityLayout.NAME) \
				and not _busy(ring, s - 450.0, s + 300.0):
			border = s
			break
		prev = z
		run = 0.0
	if border < 0.0:
		qa.log_line("uishots: no region border found on the ring")
		return
	var s0 := border - 340.0
	await _place(ring, s0, 1)
	await _quiet()
	var n0 := _zone_changes
	await _go(ring, s0, 1, 140.0)
	for i in 20 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _zone_changes != n0:
			break
	for i in 6 * Engine.physics_ticks_per_second:
		if _popup_showing():
			break
		await tree.physics_frame
	await _drive_for(1.1)
	qa.log_line("uishots: region border at ring s=%.0f -> %s" % [border, _zone])
	await _capture("region_enter")


## Speed / drift zone: the start arch ahead, just inside the zone, the end arch ahead with the panel, the result.
func _g_zone(id: String, tag: String, kmh: float) -> void:
	_prep(13.0, "clear")
	var ev := _event(id)
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var d := 1
	var g0 := gates[0]
	var g1 := gates[1]
	var s0 := g0 - 240.0
	if not road.loop and s0 < 40.0:
		d = -1
		g0 = gates[1]
		g1 = gates[0]
		s0 = g0 + 240.0
	await _place(road, s0, d)
	await _quiet()
	_finished = ""
	await _go(road, s0, d, kmh)
	await _drive_to(g0 - d * 45.0)
	await _capture(tag + "_approach")
	await _drive_to(g0 + d * 70.0)
	await _capture(tag + "_start")
	await _drive_to(_ahead(road, g0, g1, d) - d * 60.0, 60.0)
	await _capture(tag)
	for i in 12 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _finished != "":
			break
	await _drive_for(0.7)
	qa.log_line("uishots: %s finished '%s'" % [id, _finished])
	if _finished == "":
		return
	await _capture(tag + "_result")


func _g_trap() -> void:
	_prep(13.0, "clear")
	var ev := _event(QaDirector._arg("trap", "st_valley_express"))
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var th: PackedFloat32Array = ev["thresholds"]
	var d := 1
	var g0 := gates[0]
	var s0 := g0 - 300.0
	if not road.loop and s0 < 40.0:
		d = -1
		s0 = g0 + 300.0
	await _place(road, s0, d)
	await _quiet()
	_finished = ""
	await _go(road, s0, d, minf(th[1] + 12.0, 210.0) if th.size() > 1 else 170.0)
	await _drive_to(g0 - d * 60.0)
	await _capture("speed_trap_approach")
	for i in 10 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _finished != "":
			break
	await tree.process_frame
	await tree.process_frame
	qa.log_line("uishots: trap finished '%s'" % _finished)
	await _capture("speed_trap_trigger")
	await _drive_for(0.9)
	await _capture("speed_trap_result")


func _g_race() -> void:
	_prep(13.0, "clear")
	var ev := _event(QaDirector._arg("race", "rc_highmoor"))
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var d := int(ev["dir"]) if int(ev["dir"]) != 0 else 1
	var g0 := gates[0]
	var s0 := g0 - d * 150.0
	await _place(road, s0, d)
	await _quiet()
	await _go(road, s0, d, 55.0)
	await _drive_to(g0 - d * 55.0)
	await _capture("race_start_approach")
	for i in 12 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _session_state() == 1:
			break
	if follower != null:
		follower.target_speed = 0.0
	for i in 20 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _session_state() == 2:
			break
	for i in 5 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if String(_info.get("primary", "")) == "2":
			break
	await _drive_for(0.3)
	qa.log_line("uishots: race state %d hud '%s'" % [_session_state(), String(_info.get("primary", ""))])
	await _capture("race_start")
	for i in 6 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _session_state() == 3:
			break
	var res := net.nearest(Game.player_car.global_position, 40.0, func(r: RoadNetwork.Road) -> bool: return r == road)
	await _go(road, float(res.get("s", g0)), d, 30.0)
	follower.target_speed = 150.0 / 3.6
	await _drive_for(3.5)
	await _capture("race_running")


## Velmora at 22:30 on the street of the night race, the start arch of the race ahead (not crossed).
func _g_city() -> void:
	_prep(22.5, "clear")
	var ev := _event(QaDirector._arg("city-race", "rc_night_run"))
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var d := int(ev["dir"]) if int(ev["dir"]) != 0 else 1
	var g0 := gates[0]
	var s0 := g0 - d * 130.0
	if not road.loop:
		s0 = clampf(s0, 6.0, road.length - 6.0)
	await _place(road, s0, d)
	await _quiet()
	await _go(road, s0, d, 60.0)
	await _drive_to(g0 - d * 42.0, 16.0)
	await _capture("night_city")


func _g_jump() -> void:
	_prep(13.0, "clear")
	var ev := _event(QaDirector._arg("jump", "dj_hedgerow"))
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var d := int(ev["dir"]) if int(ev["dir"]) != 0 else 1
	var g0 := gates[0]
	var s0 := g0 - d * 230.0
	if not road.loop:
		s0 = clampf(s0, 15.0, road.length - 15.0)
	await _place(road, s0, d)
	await _quiet()
	_finished = ""
	await _go(road, s0, d, 120.0 if road.surface == &"asphalt" else 95.0)
	await _drive_to(g0 - d * 38.0)
	await _capture("jump_sign")
	if gates.size() > 1:
		await _drive_to(_ahead(road, g0, gates[1], d) - d * 45.0, 20.0)
		await _capture("jump_ramp")
		for i in 5 * Engine.physics_ticks_per_second:
			await tree.physics_frame
			if String(_info.get("secondary", "")).begins_with("Airborne"):
				break
		await _drive_for(0.35)
		await _capture("jump_air")
	for i in 8 * Engine.physics_ticks_per_second:
		await tree.physics_frame
		if _finished != "":
			break


func _g_tt() -> void:
	_prep(13.0, "clear")
	var ev := _event("tt_sunward_ring")
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var d := int(ev["dir"]) if int(ev["dir"]) != 0 else 1
	var g0 := gates[0]
	var s0 := g0 - d * 150.0
	await _place(road, s0, d)
	await _quiet()
	await _go(road, s0, d, 60.0)
	await _drive_to(g0 - d * 60.0)
	await _capture("time_trial_start")


func _g_flag() -> void:
	_prep(13.0, "clear")
	for fl: Dictionary in mgr.call("get_collectibles"):
		if bool(fl["collected"]):
			continue
		var fp: Vector3 = fl["position"]
		var rp: Dictionary = world.nearest_road_point(fp)
		var pos: Vector3 = rp["position"]
		var gap := Vector2(fp.x - pos.x, fp.z - pos.z).length()
		if gap < 25.0 or gap > 110.0:
			continue
		_park()
		Game.main.call("teleport_to", {"position": pos, "forward": (fp - pos).normalized().rotated(Vector3.UP, deg_to_rad(24.0))})
		await qa._wait_streamed()
		Game.player_car.freeze = false
		Game.player_car.in_hold = true
		await qa._wait(1.0)
		await _quiet()
		qa.log_line("uishots: flag %s at %.0f m" % [String(fl["id"]), gap])
		await _capture("flag")
		return
	qa.log_line("uishots: no flag 25..110 m from a road")


## Waypoint 2.6 km ahead on a winding part of the ring: the 3D route ribbon, the minimap route and its distance.
func _g_gps() -> void:
	_prep(13.0, "clear")
	var ring := net.get_road(QaDirector._arg("gps-road", "ring"))
	if ring == null:
		ring = net.get_road("ring")
	var s := QaDirector._arg("gps-s", str(GPS_S)).to_float()
	await _place(ring, s, 1)
	await _quiet()
	Game.set_waypoint(ring.point_at(s + 2600.0))
	await qa._wait(0.6)
	await _go(ring, s, 1, 110.0)
	await _drive_to(s + 200.0)
	await _capture("gps_route")
	Game.clear_waypoint()


func _g_toast() -> void:
	_prep(13.0, "clear")
	var ring := _drive_road()
	var s := _drive_s(ring)
	await _place(ring, s, 1)
	await _quiet()
	await _go(ring, s, 1, 120.0)
	await _drive_for(1.5)
	Game.notify("Speed Zone discovered", "Gale Ridge", &"discovery")
	Game.notify("Festival Flag found  3 / 20", "Old Mill  ·  +500 CR", &"collectible")
	Game.notify("Highmoor Sprint", "Missed checkpoint - turn back", &"warning")
	Game.notify("Screenshot saved", "screenshots/sunward_0001.png", &"info")
	ui.call("show_controls_hint")
	_hint_until = Time.get_ticks_msec() + HINT_MS
	await _drive_for(1.0)
	await _capture("toast_hint")


## The busiest HUD (region popup, activity panel, toast, cluster, minimap) over bright and dark backgrounds.
func _g_read() -> void:
	# [scene, ring arclength, hour, weather]: the highest part of the ring (snow patches, snowfall in a storm),
	# fog by day, a storm at night.
	var cases: Array = [["read_snow", 5730.0, 12.0, "clear"], ["read_snowfall", 5730.0, 12.0, "storm"],
		["read_fog", 9.0, 12.0, "fog"], ["read_storm_night", 14571.0, 23.0, "storm"]]
	var ring := net.get_road("ring")
	for c: Array in cases:
		_prep(float(c[2]), String(c[3]))
		var s := float(c[1])
		await _place(ring, s, 1)
		await _quiet()
		await _go(ring, s, 1, 110.0)
		await _drive_for(2.0)
		Game.region_changed.emit(world.zone_at(Game.player_car.global_position))
		Game.notify("Speed Zone discovered", "Gale Ridge", &"discovery")
		_fake = true
		await _drive_for(1.2)
		await _capture(String(c[0]))
		_fake = false
		_park()
		await qa._wait(2.0)


## District changes in the city: how often the region popup comes up and how long it stays on screen.
func _g_flicker() -> void:
	_prep(13.0, "clear")
	var ev := _event("rc_night_run")
	if ev.is_empty():
		return
	var road := net.get_road(String(ev["road"]))
	var gates: PackedFloat32Array = ev["gates"]
	var d := int(ev["dir"]) if int(ev["dir"]) != 0 else 1
	var s0 := gates[0] + d * 60.0
	await _place(road, s0, d)
	await _quiet()
	await _go(road, s0, d, 75.0)
	var n0 := _zone_changes
	var frames := 40 * Engine.physics_ticks_per_second
	var showing := 0
	var shown := 0
	var was := false
	var shot_in := -1
	var start := Game.player_car.global_position
	var dist := 0.0
	for i in frames:
		await tree.physics_frame
		var p := Game.player_car.global_position
		dist += p.distance_to(start)
		start = p
		var on := _popup_showing()
		if on:
			showing += 1
		if on and not was:
			shown += 1
			if shot_in < 0 and _zone_changes != n0:
				shot_in = i + int(1.1 * Engine.physics_ticks_per_second)
		was = on
		if i == shot_in:
			await _capture("city_district")
	qa.log_line("flicker: %d zone changes in %d s over %.0f m, region popup shown %d times, on screen %.0f %% of the time" % [
		_zone_changes - n0, frames / Engine.physics_ticks_per_second, dist, shown, 100.0 * showing / frames])
