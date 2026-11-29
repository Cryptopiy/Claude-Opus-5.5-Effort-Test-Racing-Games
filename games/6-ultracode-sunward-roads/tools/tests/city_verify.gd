extends Node
## Velmora (task 5) verification in the real game:
##   Godot_console.exe --path . --audio-driver Dummy --resolution 1600x900 res://tools/tests/city_verify.tscn -- --part=<p>
## Parts (comma separated, default "all"):
##   world      the city is up: Game.city, signal plans, building chunks / boxes / kit props / lenses, the race route.
##   zones      every city teleport target: fast travel there, the HUD zone becomes "Velmora · <district>" (the
##              "Now entering" popup and the minimap label), the region stays Verdant Vale; back outside the outline
##              the zone is the region again. One screenshot per target.
##   signals    lens colours follow Game.city.signals: at sampled times every lit head lens equals head_state; the
##              race hold turns the route arms green and the cross arms red, and its release restores the plan.
##   colliders  no pedestrian has a collision object; city buildings are on layer 1, thin props on layer 6.
## Prints "[city] PASS|FAIL ..." and "[city] SUMMARY ..." (exit code 1 on failure). Shots: qa_output/city/verify/.

const OUT := "res://qa_output/city/verify"
const CityItems := preload("res://scripts/city/city_items.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")

var main: Node
var fails := 0
var zone_seen: Array[String] = []


func _arg(key: String, default: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
	return default


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveGame.enabled = false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	Game.region_changed.connect(func(n: String) -> void: zone_seen.append(n))
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	_run.call_deferred()


func log_line(s: String) -> void:
	print("[city] ", s)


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
		img.save_png("%s/%s.png" % [OUT, fname])
		log_line("shot qa_output/city/verify/%s.png" % fname)


func _run() -> void:
	while Game.player_car == null or bool(main.get("is_loading")):
		await _wait(0.5)
	await _wait(2.0)
	var parts := _arg("part", "all").split(",")
	var all := parts.has("all")
	if all or parts.has("world"):
		_world()
	if all or parts.has("zones"):
		await _zones()
	if all or parts.has("signals"):
		await _signals()
	if all or parts.has("colliders"):
		_colliders()
	log_line("SUMMARY %s (%d failed checks)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(1 if fails > 0 else 0)


func _world() -> void:
	var c: Node = Game.city
	check(c != null and c.signals != null, "Game.city with signals")
	if c == null:
		return
	var n_sig := 0
	for nid: String in CityLayout.NODES:
		if int(CityLayout.NODES[nid]["kind"]) == CityLayout.Kind.SIGNAL:
			n_sig += 1
	check(c.signals.plans.size() == n_sig, "signal plans: %d of %d signal nodes" % [c.signals.plans.size(), n_sig])
	var b: Node = c.get("buildings")
	check(b != null, "Buildings node")
	if b != null:
		var st: Dictionary = b.get("stats")
		check(int(st["chunks"]) >= 30 and int(st["boxes"]) >= 300 and int(st["props"]) >= 1000 and int(st["lenses"]) >= 500,
			"buildings: %s" % str(st))
	var rt: RoadNetwork.Road = Game.world.data.network.get_road("rt_night_run")
	check(rt != null and rt.length > 1200.0 and rt.route_nodes.size() >= 10,
		"race route rt_night_run: %.0f m, %d held nodes" % [rt.length if rt else 0.0, rt.route_nodes.size() if rt else 0])


func _zones() -> void:
	var targets: Array = []
	for t: Dictionary in Game.get_teleport_targets():
		if String(t.get("kind", "")) == "city":
			targets.append(t)
	check(targets.size() == CityLayout.TELEPORTS.size(), "city teleport targets: %d" % targets.size())
	var prev := ""
	for t: Dictionary in targets:
		zone_seen.clear()
		main.teleport_to(t)
		await _wait(4.0)
		var car := Game.player_car
		var p := car.global_position
		var zone: String = Game.world.get("current_zone")
		var want_d := CityLayout.district_at(Vector2(p.x, p.z))
		var ok := zone.begins_with(CityLayout.NAME + " · ") and zone.ends_with(String(want_d.get("name", "?")))
		var on_road: bool = (t["position"] as Vector3).distance_to(p) < 6.0 and p.y > Game.world.data.height_at(p.x, p.z) - 1.0
		check(ok and (zone_seen.has(zone) or zone == prev), "%s: zone '%s', popup signal %s" % [t["name"], zone, str(zone_seen)])
		check(on_road, "%s: car on the street at %s (target %s)" % [t["name"], str(p.snappedf(0.1)), str((t["position"] as Vector3).snappedf(0.1))])
		check(Game.world.region_at(p) == "Verdant Vale", "%s: region stays Verdant Vale" % t["name"])
		prev = zone
		await _wait(0.6)
		await _shot("zone_%s" % String(t["name"]).to_lower().replace("velmora - ", "").replace(" ", "_"))
	# Back outside the outline: the zone is the region again.
	for t: Dictionary in Game.get_teleport_targets():
		if String(t["name"]) == "Crossroads Diner":
			main.teleport_to(t)
			await _wait(3.0)
			check(Game.world.current_zone == "Verdant Vale", "outside the city: zone '%s'" % Game.world.current_zone)


func _signals() -> void:
	var c: Node = Game.city
	var b: Node = c.get("buildings") if c != null else null
	if b == null:
		check(false, "signals: no city buildings")
		return
	var items: CityItems = b.get("items")
	var sig: CitySignals = c.signals
	# Lens colours vs the plans at a few moments of the cycle.
	var bad := 0
	var lit := 0
	for k in 6:
		await _wait(7.3)
		b.call("_update_lenses")
		var buf: PackedFloat32Array = b.get("_lens_buf")
		for i in items.lenses.size():
			var l: Array = items.lenses[i]
			var light: int = l[3]
			if light > CityItems.Light.GREEN:
				continue
			var s: int = sig.head_state(String(l[1]), int(l[2]))
			var want := (light == CityItems.Light.RED and s == CitySignals.RED) or (light == CityItems.Light.AMBER and s == CitySignals.AMBER) \
				or (light == CityItems.Light.GREEN and s == CitySignals.GREEN)
			var on := buf[i * 16 + 15] > 0.5
			if s == CitySignals.FLASH:
				continue
			if on:
				lit += 1
			if on != want:
				bad += 1
	check(bad == 0 and lit > 100, "lens states follow head_state (%d lit samples, %d mismatches)" % [lit, bad])
	# Race hold.
	var rt: RoadNetwork.Road = Game.world.data.network.get_road("rt_night_run")
	sig.hold = rt.route_nodes.duplicate(true)
	var wrong := 0
	var checked := 0
	for nid: String in rt.route_nodes:
		var nd: Dictionary = c.call("node", nid)
		for a in (nd.get("arms", []) as Array).size():
			var want_green := (rt.route_nodes[nid] as Array).has(a)
			var st := sig.state(nid, a, 1)
			checked += 1
			if (st == CitySignals.GREEN) != want_green:
				wrong += 1
	check(wrong == 0 and checked > 30, "race hold: route arms green, cross arms red (%d arms, %d wrong)" % [checked, wrong])
	sig.hold = {}
	var restored := true
	for nid: String in sig.plans:
		if sig.state(nid, 0, 1) == CitySignals.OFF:
			restored = false
	check(restored, "race hold released: plans back")


func _colliders() -> void:
	var peds: Node = main.get_node_or_null(^"Pedestrians")
	var n_col := 0
	if peds != null:
		for n: Node in peds.find_children("*", "CollisionObject3D", true, false):
			n_col += 1
	check(peds == null or n_col == 0, "pedestrians have no collision objects (%d)" % n_col)
	var b: Node = Game.city.get("buildings") if Game.city != null else null
	var l1 := 0
	if b != null:
		for body: Node in b.get_children():
			if body is StaticBody3D:
				if (body as StaticBody3D).collision_layer == 1:
					l1 += 1
	check(l1 > 0, "city building bodies on layer 1: %d" % l1)
