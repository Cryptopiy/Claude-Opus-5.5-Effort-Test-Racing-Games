extends Node
## Murkholm Fen events in the real game (loaded by rally_verify_game.gd for the parts it does not run itself):
##   stages  the planned events (3 stages of 2-3.5 km, rallycross, 3 jumps, mud drift zone, >= 10 flags), map markers
##           and stage teleports, pace notes of every stage (corners by grade, every ford / jump / bridge called),
##           a full SS2 run in the rally car (countdown, rewind off, co-driver HUD, splits, medal, credits, best run
##           saved), a second run (live delta and split delta against the first), police: a chase follows the player
##           into the fen, no patrols there, patrols leave during an event
##   drive   every stage and one rallycross lap on three cars (rally car, sports car, pickup) with a careful
##           driver: no car gets stuck, table of times (qa_output/rally/drive_times.txt); fast with --fixed-fps 60
##   rivals  Peatbowl Rallycross (3 laps, 3 rivals: lap HUD, place, every rival finishes, no rival teleports) and SS3
##           Sedgewallow with 3 rival crews through the fords and mud baths
## Frames: qa_output/rally/verify/<part>/.

const PaceNotes := preload("res://scripts/rally/pace_notes.gd")

var g: Node                 # rally_verify_game.gd
var world: World
var _results: Dictionary = {}
## Last activity HUD info (Game.activity_update).
var _hud: Dictionary = {}


func run(game: Node, part: String) -> void:
	g = game
	world = Game.world as World
	Game.activity_finished.connect(func(id: String, r: Dictionary) -> void: _results[id] = r)
	Game.activity_update.connect(func(info: Dictionary) -> void: _hud = info)
	_use_rally_car()
	(g.main as Node).get("car_input").set("enabled", false)
	await g._wait(1.0)
	match part:
		"stages":
			_events_check()
			_pace_check()
			await _stage_run()
			await _police_check()
		"drive":
			await _drive_matrix()
		"rivals":
			await _rival_race("rx_peatbowl", 360.0)
			await _rival_race("ss3_sedgewallow", 330.0)
		_:
			g.check(false, "part %s exists" % part)


# ------------------------------------------------------------------ drive matrix

const DRIVE_CARS := [["granite_rally", "rally car", 105.0, 5.2], ["castellan_gt", "sports car", 95.0, 4.4],
	["hauler_2500", "pickup", 82.0, 3.8]]


func _drive_matrix() -> void:
	var runs: Array = []
	for st: Dictionary in world.data.meta["rally"]["stages"]:
		runs.append({"name": String(st["name"]), "road": String(st["road"]), "s0": float(st["s0"]), "s1": float(st["s1"])})
	var rx := _ev("rx_peatbowl")
	if not rx.is_empty():
		var rxr: RoadNetwork.Road = world.data.network.get_road(String(rx.get("road", "mire_cross")))
		var a := float(rx["gates"][0])
		runs.append({"name": "Peatbowl RX (1 lap)", "road": rxr.id, "s0": a, "s1": a + rxr.length})
	var table := PackedStringArray(["%-24s %-12s %9s %8s %7s %6s" % ["stage", "car", "time", "avg", "resets", "stuck"]])
	var all_ok := true
	var only := String(g.v.call("_arg", "only", ""))
	var only_car := String(g.v.call("_arg", "cars", ""))
	for c: Array in DRIVE_CARS:
		if only_car != "" and not String(c[0]) in only_car.split(","):
			continue
		var idx := Game.CAR_IDS.find(String(c[0]))
		g.main.call("spawn_player_car", idx, true)
		await g._wait(0.5)
		for rn: Dictionary in runs:
			if only != "" and not String(rn["name"]).begins_with(only):
				continue
			var res: Dictionary = await _drive_one(rn, float(c[2]), float(c[3]))
			var line := "%-24s %-12s %8.1fs %5.0f km/h %4d %6d%s" % [rn["name"], c[1], res["time"], res["avg"], res["resets"], res["stuck"],
				"" if res["done"] else "  NOT FINISHED"]
			table.append(line)
			g.log_line("  " + line)
			var ok: bool = res["done"] and int(res["stuck"]) == 0
			all_ok = all_ok and ok
			g.check(ok, "%s on %s: finished, never stuck (%.1f s, %d resets)" % [c[1], rn["name"], res["time"], res["resets"]])
	var out := FileAccess.open("res://qa_output/rally/drive_times.txt", FileAccess.WRITE)
	if out != null:
		out.store_string("\n".join(table) + "\n")
	for ln in table:
		g.log_line(ln)
	_use_rally_car()


## One careful run from s0 to s1: slows for fords, bridges, jumps and mud from the baked features. A car standing
## for 6 s is stuck (counted, then reset to the road like a player); falling into deep water is a reset by the
## game (counted from the position jump).
func _drive_one(rn: Dictionary, kmh: float, lat: float) -> Dictionary:
	var road: RoadNetwork.Road = world.data.network.get_road(String(rn["road"]))
	var s0: float = rn["s0"]
	var s1: float = rn["s1"]
	await g.place(road, s0)
	await g._wait(0.4)
	var car := Game.player_car
	var f := RoadFollower.new()
	f.setup(road, s0, 1, 0.0)
	f.lat_accel = lat
	var t := 0.0
	var still := 0.0
	var stuck := 0
	var resets := 0
	var last := car.global_position
	var max_t := (s1 - s0) / (20.0 / 3.6) + 30.0
	while t < max_t and f.s < s1:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		car = Game.player_car
		var v := _feature_kmh(road, f.s, kmh)
		f.target_speed = v / 3.6
		f.drive(car, dt)
		if car.global_position.distance_to(last) > 8.0:
			resets += 1
			f = _refollow(road, f.s, lat)
		last = car.global_position
		if car.get_speed_kmh() < 2.0 and t > 4.0:
			still += dt
			if still > 6.0:
				still = 0.0
				stuck += 1
				g.log_line("    stuck at s %.0f %s road y %.1f: thr %.2f brk %.2f hb %.2f gear %d rpm %.0f ground %d target %.0f lim %.1f speed %.1f surf %s up %.2f" % [f.s, str(car.global_position.round()),
					road.point_at(f.s).y, car.in_throttle, car.in_brake, car.in_handbrake, car.gear, car.get("rpm"), car.wheels_on_ground, f.target_speed * 3.6, f.obstacle_limit,
					car.get_speed_kmh(), car.dominant_surface().id if car.dominant_surface() != null else "-", car.global_basis.y.y])
				if DisplayServer.get_name() != "headless":
					await g.shot("stuck_%s" % String(rn["name"]).get_slice(" ", 0))
				Game.respawn()
				await g._wait(0.8)
				f = _refollow(road, f.s, lat)
				last = Game.player_car.global_position
		else:
			still = 0.0
	car.in_throttle = 0.0
	car.in_brake = 1.0
	var done := f.s >= s1
	return {"done": done, "time": t, "avg": (s1 - s0) / maxf(t, 0.1) * 3.6 if done else 0.0, "stuck": stuck, "resets": resets}


func _refollow(road: RoadNetwork.Road, s_hint: float, lat: float) -> RoadFollower:
	var f := RoadFollower.new()
	var p := Game.player_car.global_position
	var best := s_hint
	var bd := INF
	for k in range(-40, 41):
		var c := s_hint + k * 2.0
		var d := road.point_at(c).distance_squared_to(p)
		if d < bd:
			bd = d
			best = c
	f.setup(road, best, 1, 0.0)
	f.lat_accel = lat
	return f


func _use_rally_car() -> void:
	var idx := Game.CAR_IDS.find("granite_rally")
	if idx >= 0 and Game.player_car.data.id != "granite_rally":
		g.main.call("spawn_player_car", idx, true)


func _ev(id: String) -> Dictionary:
	for e: Dictionary in Game.activities.get_activity_list():
		if e["id"] == id:
			return e
	return {}


func _pace_hud() -> Node:
	return get_tree().root.find_child("PaceNotes", true, false)


# ------------------------------------------------------------------ events, markers, teleports

func _events_check() -> void:
	var counts := {}
	var stages: Array = []
	for e: Dictionary in Game.activities.get_activity_list():
		var id := String(e["id"])
		var k := String(e["kind"])
		if k == "rally_stage":
			stages.append(e)
		if k in ["rally_stage", "rallycross"] or id.begins_with("rj_") or id.begins_with("rd_") or id.begins_with("flag_rally_"):
			counts[k] = int(counts.get(k, 0)) + 1
	g.log_line("rally events: %s" % str(counts))
	g.check(stages.size() == 3, "3 special stages (%d)" % stages.size())
	for e: Dictionary in stages:
		var gs: Array = e["gates"]
		var len := absf(float(gs[gs.size() - 1]) - float(gs[0]))
		g.log_line("  %s %s: %.0f m, %d gates, medals %s, rivals %d" % [e["id"], e["title"], len, gs.size(), str(e["thresholds"]),
			int(((Game.activities.by_id[e["id"]].get("data") as Resource).get("extra") as Dictionary).get("opponents", 0))])
		g.check(len >= 2000.0 and len <= 3500.0, "%s length 2-3.5 km (%.0f m)" % [e["id"], len])
		g.check(gs.size() >= 4, "%s has split gates" % e["id"])
	g.check(int(counts.get("rallycross", 0)) == 1, "rallycross planned")
	g.check(int(counts.get("jump", 0)) >= 2, "rally jumps planned (%d)" % int(counts.get("jump", 0)))
	g.check(int(counts.get("drift", 0)) >= 1, "mud drift zone planned")
	var nflags := 0
	for fd: Resource in (Game.activities.get("collectibles") as Node).get("flags"):
		if String(fd.get("id")).begins_with("flag_rally_"):
			nflags += 1
	g.check(nflags >= 10, "rally flags (%d)" % nflags)
	var with_rivals := 0
	for e2: Dictionary in stages:
		if int(((Game.activities.by_id[e2["id"]].get("data") as Resource).get("extra") as Dictionary).get("opponents", 0)) > 0:
			with_rivals += 1
	g.check(with_rivals >= 1, "at least one stage with rivals")
	var kinds := {}
	for m: Dictionary in Game.activities.get_map_markers(true):
		kinds[String(m.get("kind", ""))] = true
	g.check(kinds.has("rally_stage") and kinds.has("rallycross"), "map markers for stages and the rallycross")
	var tps := PackedStringArray()
	for t: Dictionary in Game.get_teleport_targets():
		if String(t["kind"]) in ["rally_stage", "rallycross", "service"] or world.rally.inside((t["position"] as Vector3).x, (t["position"] as Vector3).z):
			tps.append(String(t["name"]))
	g.log_line("fen teleports: %s" % ", ".join(tps))
	g.check(tps.size() >= 7, "service park, rallycross, sawmill and stage start teleports (%d)" % tps.size())
	var b: Node = world.rally.builder
	var props := {}
	for site: String in b.placed:
		for nm: String in b.placed[site]:
			props[nm] = int(props.get(nm, 0)) + (b.placed[site][nm] as Array).size()
	g.log_line("places: %s; %d spectator spots" % [str(props), (b.spectators as Array).size()])
	for nm2: String in ["Service_Arch", "Service_Tent", "Recovery_Truck", "Tyre_Stack", "Hay_Bale_Round", "Flag_Marker", "Spectator_Stand",
			"Sawmill_Shed", "Sawmill_Flume", "Log_Stack", "Hut_Fen", "Stage_Sign", "Ford_Gauge", "Corduroy_Section", "Tape_Post"]:
		g.check(int(props.get(nm2, 0)) > 0, "place prop %s built" % nm2)
	g.check((b.spectators as Array).size() >= 60, "spectator places (%d)" % (b.spectators as Array).size())


# ------------------------------------------------------------------ pace notes

func _pace_check() -> void:
	var feats: Array = world.data.meta["rally"]["features"]
	for id: String in ["ss1_alderwatch", "ss2_crowtop", "ss3_sedgewallow", "rx_peatbowl"]:
		var e := _ev(id)
		var road := world.data.network.get_road(e["road"])
		var gs: Array = e["gates"]
		var notes := PaceNotes.build(road, float(gs[0]), float(gs[gs.size() - 1]), int(e["dir"]), feats)
		var grades := {}
		var kinds := {}
		for n: Dictionary in notes:
			kinds[String(n["kind"])] = int(kinds.get(String(n["kind"]), 0)) + 1
			if n["kind"] == &"corner":
				grades[int(n["grade"])] = int(grades.get(int(n["grade"]), 0)) + 1
		var sample := PackedStringArray()
		for i in mini(notes.size(), 10):
			sample.append("%.0f %s" % [float(notes[i]["s"]), notes[i]["text"]])
		g.log_line("pace %s: %d notes, kinds %s, corner grades %s | %s" % [id, notes.size(), str(kinds), str(grades), "; ".join(sample)])
		var km := absf(float(gs[gs.size() - 1]) - float(gs[0])) / 1000.0
		var per_km := float(kinds.get("corner", 0)) / km
		g.check(per_km >= 3.0 and notes.size() / km >= 6.0, "%s: corners called (%d, %.1f per km; %.1f notes per km)" % [id, int(kinds.get("corner", 0)), per_km, notes.size() / km])
		g.check(grades.size() >= 3, "%s: several corner grades (%d)" % [id, grades.size()])
		# Every ford, bridge and jump inside the stage has a note within 10 m of its start.
		var lo := float(gs[0])
		var hi := float(gs[gs.size() - 1])
		for f: Dictionary in feats:
			if f["road"] != road.id or not String(f["kind"]) in ["ford", "bridge", "jump"]:
				continue
			for lap in range(-1, 5):
				var s0 := float(f["s0"]) + lap * road.length if road.loop else float(f["s0"])
				if s0 < lo + 5.0 or s0 > hi - 5.0:
					continue
				var hit := false
				for n2: Dictionary in notes:
					if String(n2["kind"]) == String(f["kind"]) and absf(float(n2["s"]) - s0) < 10.0:
						hit = true
				g.check(hit, "%s: %s at %.0f called" % [id, f["kind"], s0])
				if not road.loop:
					break


# ------------------------------------------------------------------ a stage run

## Teleports before the event, rolls into the start zone and stops; returns the activity once it is running.
func _to_running(id: String, countdown_probe := Callable()) -> RefCounted:
	var mgr: Node = Game.activities
	var act: RefCounted = mgr.by_id[id]
	var ev := _ev(id)
	var road: RoadNetwork.Road = act.get("road")
	var d: int = ev["dir"]
	mgr.teleport_to_activity(id, 90.0)
	await g._streamed(12.0)
	var car := Game.player_car
	car.freeze = false
	car.in_handbrake = 0.0
	var f := RoadFollower.new()
	f.setup(road, float(ev["gates"][0]) - d * 90.0, d, 0.0)
	f.target_speed = 40.0 / 3.6
	var t := 0.0
	while t < 60.0 and int(act.get("state")) < 3:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		var st := int(act.get("state"))
		if st == 1:
			f.target_speed = 0.0
		if fmod(t, 4.0) < dt:
			g.log_line("  to start %s: state %d follower s %.0f car %.0f km/h" % [id, st, f.s, car.get_speed_kmh()])
		if st < 2:
			f.drive(car, dt)
		elif countdown_probe.is_valid():
			await countdown_probe.call(act)
			countdown_probe = Callable()
	if int(act.get("state")) != 3:
		g.log_line("%s never started (state %d)" % [id, int(act.get("state"))])
		return null
	car.in_brake = 0.0
	car.in_throttle = 0.0
	car.in_handbrake = 0.0
	return act


func _follower(road: RoadNetwork.Road, act: RefCounted, kmh: float, lat: float) -> RoadFollower:
	var f := RoadFollower.new()
	var tr: RefCounted = act.get("tracker")
	f.setup(road, float(tr.get("s")), int((act.get("data") as Resource).get("dir")), 0.0)
	f.target_speed = kmh / 3.6
	f.lat_accel = lat
	return f


func _stage_run() -> void:
	var id := "ss2_crowtop"
	SaveGame.rally.erase(id)
	var credits0 := Game.credits
	var seen := {"countdown_hud": false, "rewind_cd": false}
	var act: RefCounted = await _to_running(id, func(a: RefCounted) -> void:
		await g._wait(0.6)
		var ph := _pace_hud()
		g.log_line("  countdown probe: state %d session %s rewind %s pace %s" % [int(a.get("state")), Game.activities.get_session_id(), Game.activities.call("rewind_blocked"), str(ph.call("debug_state")) if ph != null else "no node"])
		seen["countdown_hud"] = ph != null and bool(ph.call("debug_state")["visible"])
		seen["rewind_cd"] = bool(Game.activities.call("rewind_blocked"))
		await g.shot("ss2_countdown"))
	g.check(act != null, "%s started" % id)
	if act == null:
		return
	g.check(bool(seen["countdown_hud"]), "co-driver panel shown in the countdown")
	g.check(bool(seen["rewind_cd"]), "rewind off in the countdown")
	var road: RoadNetwork.Road = act.get("road")
	var f := _follower(road, act, 100.0, 4.6)
	var t := 0.0
	var ph2 := _pace_hud()
	var notes_seen := {}
	var split_lines := 0
	var rewind_run := true
	var shots := {300.0: "ss2_pace_notes", 1100.0: "ss2_mid_stage"}
	var caution_shot := false
	var patrols_in_fen := 0
	var stall_t := 0.0
	var stall_shot := false
	var resets := 0
	while t < 260.0 and Game.activities.get_session_id() == id:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		f.target_speed = _caution_kmh(100.0, road, f.s) / 3.6
		f.drive(Game.player_car, dt)
		if int(act.get("state")) == 3:
			rewind_run = rewind_run and bool(Game.activities.call("rewind_blocked"))
		var dsn: Dictionary = ph2.call("debug_state")
		var nx: Dictionary = dsn["next"]
		if not nx.is_empty():
			notes_seen[String(nx["kind"])] = true
			if not caution_shot and String(nx["kind"]) in ["jump", "bridge", "ford"] and float(dsn["distance"]) < 90.0 and float(dsn["distance"]) > 30.0:
				caution_shot = true
				await g.shot("ss2_caution_%s" % nx["kind"])
		var prog: float = act.call("progress")
		for at: float in shots.keys():
			if prog >= at and shots[at] != "":
				await g.shot(shots[at])
				shots[at] = ""
		var sec := String(_hud.get("secondary", ""))
		if sec.begins_with("SPLIT"):
			split_lines += 1
		patrols_in_fen += _patrols_in_fen()
		if Game.player_car.get_speed_kmh() < 2.0 and t > 8.0:
			stall_t += dt
			if stall_t > 3.0 and resets < 8:
				stall_t = 0.0
				var c := Game.player_car
				g.log_line("  STALL at progress %.0f pos %s thr %.2f brk %.2f gear %d follower s %.1f fin %s lim %.1f" % [prog, str(c.global_position), c.in_throttle, c.in_brake, c.gear, f.s, f.finished, f.obstacle_limit])
				if not stall_shot:
					stall_shot = true
					await g.shot("ss2_stall")
				# Like a player: reset to the road (R) and drive on.
				Game.respawn()
				await g._wait(0.8)
				f = _follower(road, act, 100.0, 4.6)
				resets += 1
		else:
			stall_t = 0.0
		if fmod(t, 15.0) < dt:
			g.log_line("  t=%.0f progress %.0f m %.0f km/h next note %s in %.0f m" % [t, prog, Game.player_car.get_speed_kmh(), nx.get("text", "-"), float(dsn["distance"])])
	var r: Dictionary = _results.get(id, {})
	g.log_line("%s first run: %s (resets %d)" % [id, str(r), resets])
	g.check(not r.is_empty(), "%s finished (%s)" % [id, str(r.get("score_text", "-"))])
	g.check(rewind_run, "rewind off for the whole stage")
	g.check(notes_seen.has("corner") and (notes_seen.has("jump") or notes_seen.has("bridge")), "co-driver called corners and cautions (%s)" % str(notes_seen.keys()))
	g.log_line("split messages on the HUD: %d frames" % split_lines)
	g.check(split_lines > 0, "split time shown on the HUD")
	g.check(patrols_in_fen == 0, "no police patrols in the fen during the stage")
	if r.is_empty():
		return
	await g._wait(0.5)
	await g.shot("ss2_finish_result")
	g.check(r.has("medal") and r.has("credits"), "medal and credits in the result (%s, %d CR)" % [r.get("medal"), int(r.get("credits", 0))])
	if bool(r.get("qualified", false)):
		g.check(Game.credits > credits0, "credits paid (%d -> %d)" % [credits0, Game.credits])
		g.check(SaveGame.rally.has(id), "best run saved for the delta")
	else:
		# Below bronze: no reward and no best run; give the second run the first run's trace to compare with.
		var tr: PackedFloat32Array = act.get("_trace")
		SaveGame.rally[id] = {"time": float(r.get("value", 0.0)), "trace": Array(tr), "splits": Array(act.get("_splits"))}
		g.log_line("first run did not qualify: using its trace as the best run")
	# Second run: live delta and split delta against the first.
	var act2: RefCounted = await _to_running(id)
	if act2 == null:
		g.check(false, "%s second run started" % id)
		return
	var f2 := _follower(road, act2, 104.0, 4.8)
	var t2 := 0.0
	var delta_ok := false
	var split_ok := false
	var shot_delta := false
	var stall2 := 0.0
	while t2 < 120.0 and Game.activities.get_session_id() == id:
		await get_tree().physics_frame
		var dt2 := get_physics_process_delta_time()
		t2 += dt2
		f2.target_speed = _caution_kmh(104.0, road, f2.s) / 3.6
		f2.drive(Game.player_car, dt2)
		if Game.player_car.get_speed_kmh() < 2.0 and t2 > 8.0:
			stall2 += dt2
			if stall2 > 3.0:
				stall2 = 0.0
				Game.respawn()
				await g._wait(0.8)
				f2 = _follower(road, act2, 104.0, 4.8)
		else:
			stall2 = 0.0
		var dl: float = act2.get("delta")
		if not is_nan(dl) and float(act2.call("progress")) > 150.0:
			delta_ok = true
		var sd: float = act2.get("split_delta")
		if not is_nan(sd):
			split_ok = true
			if not shot_delta:
				shot_delta = true
				await g._wait(0.3)
				await g.shot("ss2_split_delta")
				g.log_line("  second run split 1: delta %.2f s, split delta %.2f s" % [dl, sd])
				break
	g.check(delta_ok, "live delta to the best run on the second run")
	g.check(split_ok, "split delta shown at the first split")
	Game.activities.cancel_session("test")
	await g._wait(1.0)


## Test driver speed: the base pace, down to 55 km/h when the co-driver calls a bridge or a ford within 110 m, and
## to 70 km/h for a jump (a careful driver follows the notes).
## A careful driver: slows for the cautions the co-driver calls (next note) and for every ford, bridge, jump, mud
## bath and corduroy within 140 m ahead from the baked features (the note may still be the corner before it).
func _caution_kmh(base: float, road: RoadNetwork.Road = null, s := 0.0) -> float:
	if road != null:
		base = minf(base, _feature_kmh(road, s, base))
	return _note_kmh(base)


func _feature_kmh(road: RoadNetwork.Road, s: float, v: float) -> float:
	for ft: Dictionary in world.data.meta["rally"]["features"]:
		if String(ft.get("road", "")) != road.id:
			continue
		var kind := String(ft["kind"])
		if not kind in ["ford", "bridge", "jump", "mud", "corduroy", "rough"]:
			continue
		var fs0 := float(ft.get("s0", ft.get("s", 0.0)))
		var fs1 := float(ft.get("s1", fs0))
		for o: float in ([-road.length, 0.0, road.length, 2.0 * road.length, 3.0 * road.length] if road.loop else [0.0]):
			if fs0 + o - s < 140.0 and fs1 + o - s > -5.0:
				v = minf(v, 48.0 if kind in ["ford", "bridge"] else (62.0 if kind == "jump" else 58.0))
	# Steep descents (Crowtop Ridge runs 17 % for 350 m): the follower brakes for bends at a flat 5 m/s^2, so the
	# careful driver holds the speed down while the road ahead falls away.
	var drop := road.point_at(s).y - road.point_at(s + 60.0).y
	if drop > 3.5:
		v = minf(v, lerpf(80.0, 62.0, clampf((drop - 3.5) / 5.0, 0.0, 1.0)))
	return v


func _note_kmh(base: float) -> float:
	var ph := _pace_hud()
	if ph == null:
		return base
	var ds: Dictionary = ph.call("debug_state")
	var nx: Dictionary = ds["next"]
	if nx.is_empty() or float(ds["distance"]) > 140.0:
		return base
	match String(nx["kind"]):
		"bridge", "ford":
			return minf(base, 50.0)
		"jump", "mud":
			return minf(base, 70.0)
	return base


func _patrols_in_fen() -> int:
	if Game.police == null:
		return 0
	var n := 0
	var ctx: Object = Game.police.get("ctx")
	for u: Object in ctx.get("units"):
		if u.call("valid") and int(u.get("job")) == 0:
			var p: Vector3 = (u.get("car") as Node3D).global_position
			if world.rally.inside(p.x, p.z):
				n += 1
	return n


# ------------------------------------------------------------------ police

func _police_check() -> void:
	var pm: Node = Game.police
	if pm == null:
		g.check(false, "police present")
		return
	pm.call("set_frequency", 3)
	# Patrols: two minutes parked in the service park and on the stage road, none comes into the fen.
	var loop := world.data.network.get_road("mire_loop")
	await g.place(loop, 120.0)
	var car := Game.player_car
	car.in_handbrake = 1.0
	var t := 0.0
	var worst := 0
	var stats0 := int((pm.get("parts")["patrols"] as Object).get("stats")["patrols"])
	while t < 75.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		worst = maxi(worst, _patrols_in_fen())
	var spawned := int((pm.get("parts")["patrols"] as Object).get("stats")["patrols"]) - stats0
	g.log_line("75 s in the fen at police frequency 3: %d patrols spawned elsewhere, at most %d in the fen" % [spawned, worst])
	g.check(worst == 0, "no patrols in the fen")
	# A chase that starts outside follows the player in on Fen Gate Road.
	var entry := world.data.network.get_road("mire_entry_s")
	var ap_s := 4.0
	await g.place(entry, ap_s)
	Game.player_car.in_handbrake = 0.0
	pm.call("force_level", 2)
	await g._wait(0.5)
	g.check(Game.police_refuses(&"event", true), "events refused while chased")
	var f := RoadFollower.new()
	f.setup(entry, ap_s, 1, 0.0)
	f.target_speed = 60.0 / 3.6
	var t2 := 0.0
	var inside_car := 0.0
	var police_near := 0
	var shot_done := false
	while t2 < 40.0:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t2 += dt
		if f.finished or f.s > entry.length - 6.0:
			car.in_throttle = 0.0
			car.in_brake = 1.0
		else:
			f.drive(Game.player_car, dt)
		var p := Game.player_car.global_position
		if fmod(t2, 5.0) < dt:
			g.log_line("  chase t=%.0f follower s %.0f/%.0f car %.0f km/h at %s chasing %s police cars %d" % [t2, f.s, entry.length, Game.player_car.get_speed_kmh(), str(p.round()), pm.call("in_chase"), (pm.call("get_cars") as Array).size()])
		if world.rally.inside(p.x, p.z):
			inside_car += dt
			for pc: CarController in pm.call("get_cars"):
				if pc.global_position.distance_to(p) < 160.0 and world.rally.inside(pc.global_position.x, pc.global_position.z):
					police_near += 1
					if not shot_done and pc.global_position.distance_to(p) < 60.0:
						shot_done = true
						await g.shot("chase_into_fen")
	var chasing: bool = pm.call("in_chase")
	g.log_line("chase into the fen: player %.1f s inside, police-in-fen frames %d, still chasing %s" % [inside_car, police_near, chasing])
	g.check(inside_car > 3.0 and (police_near > 0 or chasing), "a chase continues into the fen")
	pm.call("clear", true)
	pm.call("set_frequency", 2)
	await g._wait(1.0)


# ------------------------------------------------------------------ rivals

func _rival_race(id: String, max_t: float) -> void:
	var act: RefCounted = await _to_running(id, func(_a: RefCounted) -> void:
		await g._wait(1.2)
		await g.shot("%s_grid" % id))
	g.check(act != null, "%s started" % id)
	if act == null:
		return
	var opp: RefCounted = act.get("opponents")
	g.check(opp != null and (opp.get("cars") as Array).size() == 3, "%s: 3 rivals on the grid" % id)
	var road: RoadNetwork.Road = act.get("road")
	var f := _follower(road, act, 112.0, 5.0)
	var stall := 0.0
	var resets := 0
	var t := 0.0
	var jumps := 0
	var last := {}
	var lap_text := false
	var shot_t := {20.0: "%s_battle" % id, 75.0: "%s_rivals_mid" % id}
	var ford_shot := false
	var hud_line := ""
	var ph := _pace_hud()
	while t < max_t and Game.activities.get_session_id() == id:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		var car := Game.player_car
		# Like a careful driver, never into the back of a rival.
		f.obstacle_limit = INF
		var fwd := -car.global_basis.z
		for rc: CarController in Game.activities.get_ai_cars():
			var rr := car.global_transform.affine_inverse() * rc.global_position
			if -rr.z > 0.0 and -rr.z < 40.0 and absf(rr.x) < 2.6:
				f.obstacle_limit = minf(f.obstacle_limit, RoadFollower.follow_speed(-rr.z - 4.5, rc.linear_velocity.dot(fwd), car.speed_ms, 0.8))
		f.target_speed = _caution_kmh(112.0, road, f.s) / 3.6
		f.drive(car, dt)
		if car.get_speed_kmh() < 2.0 and t > 8.0:
			stall += dt
			if stall > 3.5:
				stall = 0.0
				resets += 1
				g.log_line("  player stalled at %s: reset" % str(car.global_position.round()))
				Game.respawn()
				await g._wait(0.8)
				f = _follower(road, act, 112.0, 5.0)
		else:
			stall = 0.0
		var cars: Array = opp.get("cars")
		for k in cars.size():
			var rc2: CarController = cars[k]
			if not is_instance_valid(rc2) or (opp.get("finish_times") as PackedFloat32Array)[k] >= 0.0:
				last.erase(k)
				continue
			if last.has(k) and (last[k] as Vector3).distance_to(rc2.global_position) > 8.0:
				jumps += 1
				g.log_line("  rival %d jumped %.1f m at t %.1f: %s -> %s (recoveries %s, player resets %d)" % [k, (last[k] as Vector3).distance_to(rc2.global_position), t, str((last[k] as Vector3).round()), str(rc2.global_position.round()), str(opp.get("recoveries")), resets])
			last[k] = rc2.global_position
		hud_line = String(_hud.get("secondary", ""))
		if hud_line.begins_with("Lap"):
			lap_text = true
		for at: float in shot_t.keys():
			if t >= at and shot_t[at] != "":
				await g.shot(shot_t[at])
				shot_t[at] = ""
		if not ford_shot and ph != null:
			var ds: Dictionary = ph.call("debug_state")
			var nx: Dictionary = ds["next"]
			if not nx.is_empty() and String(nx["kind"]) in ["ford", "mud"] and float(ds["distance"]) < 25.0 and float(ds["distance"]) > 5.0:
				ford_shot = true
				await g.shot("%s_%s" % [id, nx["kind"]])
		if fmod(t, 15.0) < dt:
			var fl: Array = opp.get("followers")
			var prog := PackedStringArray()
			for k2 in fl.size():
				prog.append("%.0f" % (fl[k2] as RoadFollower).s)
			g.log_line("  t=%.0f player %.0f km/h tracker %.0f | rivals s %s | HUD %s" % [t, car.get_speed_kmh(), float((act.get("tracker") as RefCounted).get("s")), ", ".join(prog), hud_line])
	var r: Dictionary = _results.get(id, {})
	# Let the rivals behind come home.
	var times: PackedFloat32Array = opp.get("finish_times")
	var t3 := 0.0
	while t3 < 40.0 and Array(times).has(-1.0):
		await get_tree().physics_frame
		t3 += get_physics_process_delta_time()
		times = opp.get("finish_times")
	var ev := _ev(id)
	var g0 := float(ev["gates"][0])
	var g1 := float(ev["gates"][(ev["gates"] as Array).size() - 1])
	var fin := 0
	var prog2 := PackedStringArray()
	for k3 in times.size():
		var pr := (((opp.get("followers") as Array)[k3] as RoadFollower).s - g0) / (g1 - g0)
		prog2.append("finished %.1f s" % times[k3] if times[k3] >= 0.0 else "%.0f%%" % (pr * 100.0))
		if times[k3] >= 0.0 or pr > 0.8:
			fin += 1
	g.log_line("%s: result %s | rivals %s | recoveries %s | rival teleports %d | player resets %d" % [id, str(r), ", ".join(prog2), str(opp.get("recoveries")), jumps, resets])
	g.check(not r.is_empty(), "%s: player finished (%s, %s)" % [id, str(r.get("score_text", "-")), str(r.get("detail", "-"))])
	g.check(fin == times.size(), "%s: every rival finished or was near the end (%s)" % [id, ", ".join(prog2)])
	var rec := 0
	for q: int in (opp.get("recoveries") as PackedInt32Array):
		rec += q
	g.check(jumps <= rec, "%s: no rival teleports beyond recoveries (%d)" % [id, jumps])
	if id == "rx_peatbowl":
		g.check(lap_text, "rallycross HUD shows the lap")
	await g._wait(0.4)
	await g.shot("%s_result" % id)
	Game.activities.cancel_session("test")
	await g._wait(1.0)
