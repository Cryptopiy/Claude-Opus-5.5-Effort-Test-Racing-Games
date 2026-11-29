extends RefCounted
## Graphics QA for QaDirector: a fixed screenshot matrix for before / after comparisons.
##   --qa=matrix [--locs=vale,mesa] [--combos=13:clear,19:clear] [--mviews=chase,side,wide] [--hud]
## Every location is shot in every time:weather combo; the side / wide views only in the "key" combos.
## File names: <loc>_<view>_t<hh>_<weather>.png in --shot-dir.

## id, teleport target, side-view yaw in degrees (+ = right of the travel direction).
const MenuBase := preload("res://scripts/ui/menu_base.gd")
const LOCATIONS: Array = [
	["vale", "Ring Road - Festival Start", 55.0],
	["farm", "Wend Farm", 60.0],
	["lake", "Mirror Lake", 50.0],
	["highlands", "Ring Road - Alpine Pass", -55.0],
	["pass", "Ironcrest Pass", 55.0],
	["mesa", "Ring Road - Mesa Straight", 55.0],
	["gorge", "Ring Road - Ochre Gorge", -55.0],
	["coast", "Ring Road - Cliff Road", 55.0],
	["lighthouse", "Saltwind Lighthouse", 40.0],
	["millbrook", "Millbrook", -60.0],
	["gullhaven", "Gullhaven", 60.0],
	["festival", "Sunward Festival", 60.0],
	["tunnel", "Ember Spur Tunnel", 30.0],
	["bridge", "Estuary Bridge", 60.0],
]
const COMBOS: Array = ["13:clear", "19:clear", "6:clear", "23:clear", "13:cloudy", "13:rain", "13:fog", "13:storm"]
## Combos in which the extra views are shot too.
const KEY_COMBOS: Array = ["13:clear", "19:clear", "23:clear", "13:rain"]


static func run(qa: QaDirector) -> void:
	var main := Game.main as Node
	main.car_input.enabled = false
	Game.set_time_scale(0.0)
	if qa._arg("hud", "") == "" and Game.hud != null and Game.hud.has_method(&"set_hud_visible"):
		Game.hud.call(&"set_hud_visible", false)
	var want_locs := qa._arg("locs", "")
	var combos: Array = Array(qa._arg("combos", "").split(",", false)) if qa._arg("combos", "") != "" else COMBOS
	var views: PackedStringArray = qa._arg("mviews", "chase,side,wide").split(",")
	var rig := Game.camera_rig as CameraRig
	for loc: Array in LOCATIONS:
		if want_locs != "" and not (String(loc[0]) in want_locs.split(",")):
			continue
		if not Game.teleport(String(loc[1])):
			qa.log_line("teleport failed: " + String(loc[1]))
			continue
		await qa._wait_streamed()
		Game.player_car.freeze = false
		await qa._wait(2.0)
		var car := Game.player_car
		var t := car.global_transform
		var fwd := -t.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		for combo: String in combos:
			var hour := combo.get_slice(":", 0).to_float()
			var weather := combo.get_slice(":", 1)
			Game.set_time_of_day(hour)
			Game.set_weather(weather, true)
			await qa._wait(1.3)
			var tag := "t%02d_%s" % [int(hour), weather]
			for v in views:
				if v != "chase" and not (combo in KEY_COMBOS) and qa._arg("combos", "") == "":
					continue
				if v == "chase":
					rig.active = true
					rig.set_mode(CameraRig.Mode.CHASE_NEAR, false)
					rig.snap()
				elif v == "hood" or v == "cockpit" or v == "bumper":
					rig.active = true
					rig.set_mode({"hood": CameraRig.Mode.HOOD, "cockpit": CameraRig.Mode.COCKPIT, "bumper": CameraRig.Mode.BUMPER}[v], false)
				else:
					rig.active = false
					var eye: Vector3
					var look: Vector3
					if v == "side":
						var dir := fwd.rotated(Vector3.UP, -deg_to_rad(float(loc[2])))
						eye = t.origin + Vector3.UP * 1.9 + dir * 1.5
						look = eye + dir * 20.0 + Vector3.UP * 1.2
					else:
						eye = t.origin - fwd * 34.0 + Vector3.UP * 24.0
						var w := Game.world as World
						if w != null:
							eye.y = maxf(eye.y, w.height_at(eye.x, eye.z) + 10.0)
						look = t.origin + fwd * 60.0
					rig.global_transform = Transform3D(Basis(), eye).looking_at(look, Vector3.UP)
					rig.camera.fov = 62.0
				await qa._wait(0.45)
				await qa.shot("%s_%s_%s" % [loc[0], v, tag])
			rig.active = true
		qa.log_line("fps at %s: %.1f" % [loc[1], Engine.get_frames_per_second()])


## --qa=bench: the F2 menu's 60 s ring-road benchmark, started from code; prints the menu's own result line.
static func run_bench(qa: QaDirector) -> void:
	var menu: Node = null
	for n: Node in Game.hud.get_children() if Game.hud != null else []:
		if n.has_method(&"start_benchmark"):
			menu = n
	if menu == null:
		qa.log_line("bench: debug menu not found")
		return
	await qa._wait(1.0)
	menu.call(&"start_benchmark")
	var t := 0.0
	while t < 2.0 or (int(menu.get(&"bench_phase")) > 0 and t < 150.0):
		await qa.get_tree().process_frame
		t += qa.get_process_delta_time()
	qa.log_line("bench result " + JSON.stringify(menu.get(&"bench_result")))
	if menu.has_method(&"close_menu"):
		menu.call(&"close_menu")


## --qa=gpuprof [--locs=vale,farm] [--frames=90]: GPU cost by ablation. At each location the frame is measured as is,
## then with one feature switched off at a time (the difference is what that feature costs here).
## Lines "[qa] prof <loc> <case> gpu <ms> cpu <ms> fps <n>". The world is restored after each case.
static func run_gpuprof(qa: QaDirector) -> void:
	var main := Game.main as Node
	main.car_input.enabled = false
	Game.set_time_scale(0.0)
	var want_locs := qa._arg("locs", "vale,farm,highlands,mesa,millbrook")
	var frames := int(qa._arg("frames", "90"))
	var vp := qa.get_viewport()
	var vp_rid := vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	var flat := Shader.new()
	flat.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(0.2, 0.25, 0.12); ROUGHNESS = 0.9; }\n"
	var flat_mat := ShaderMaterial.new()
	flat_mat.shader = flat
	var world := Game.world
	var env: Environment = Game.env.environment
	var sun: DirectionalLight3D = Game.env.sun
	var dressing: Node = Game.get_meta(&"dressing", null)
	for loc: Array in LOCATIONS:
		if not (String(loc[0]) in want_locs.split(",")):
			continue
		if not Game.teleport(String(loc[1])):
			continue
		await qa._wait_streamed()
		Game.player_car.freeze = false
		await qa._wait(4.0)
		Game.env.set_process(false)
		var base: Array = await _measure(qa, vp_rid, frames)
		_prof_line(qa, loc[0], "baseline", base, base)
		var cases: Array = ["terrain_flat", "no_terrain", "no_far_terrain", "no_roads", "no_dressing", "dressing_flat", "no_grass",
			"no_sun_shadow", "shadow_100m", "no_sky", "no_ssao", "no_glow", "no_taa", "no_traffic", "half_res", "no_cards", "dress_noshadow"]
		if qa._arg("cases", "") != "":
			cases = Array(qa._arg("cases", "").split(","))
		for c: String in cases:
			var undo: Callable
			match c:
				"terrain_flat":
					var m: ShaderMaterial = world.terrain_mat
					var old := m.shader
					m.shader = flat
					undo = func() -> void: m.shader = old
				"road_flat":
					var m2: ShaderMaterial = world.roads.road_mat
					var old2 := m2.shader
					m2.shader = flat
					undo = func() -> void: m2.shader = old2
				"no_dressing":
					if dressing == null:
						continue
					_dressing_visible(dressing, false)
					undo = func() -> void: _dressing_visible(dressing, true)
				"no_grass":
					if dressing == null:
						continue
					_grass_visible(dressing, false)
					undo = func() -> void: _grass_visible(dressing, true)
				"dressing_flat":
					if dressing == null:
						continue
					_dressing_override(dressing, flat_mat.get_rid())
					undo = func() -> void: _dressing_override(dressing, RID())
				"no_terrain":
					world.terrain.visible = false
					undo = func() -> void: world.terrain.visible = true
				"no_far_terrain":
					var ft: Node3D = world.get_node_or_null("FarTerrain")
					if ft == null:
						continue
					ft.visible = false
					undo = func() -> void: ft.visible = true
				"no_roads":
					world.roads.visible = false
					undo = func() -> void: world.roads.visible = true
				"shadow_100m":
					var was_d := sun.directional_shadow_max_distance
					sun.directional_shadow_max_distance = 100.0
					undo = func() -> void: sun.directional_shadow_max_distance = was_d
				"no_sky":
					env.background_mode = Environment.BG_COLOR
					env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
					env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
					undo = func() -> void:
						env.background_mode = Environment.BG_SKY
						env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
						env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
				"add_sdfgi":
					env.sdfgi_enabled = true
					undo = func() -> void: env.sdfgi_enabled = false
				"add_ssil":
					var was7 := env.ssil_enabled
					env.ssil_enabled = true
					undo = func() -> void: env.ssil_enabled = was7
				"no_ssil":
					var was9 := env.ssil_enabled
					env.ssil_enabled = false
					undo = func() -> void: env.ssil_enabled = was9
				"add_ssr":
					var was8 := env.ssr_enabled
					env.ssr_enabled = true
					undo = func() -> void: env.ssr_enabled = was8
				"no_sun_shadow":
					var was := sun.shadow_enabled
					sun.shadow_enabled = false
					undo = func() -> void: sun.shadow_enabled = was
				"no_ssao":
					var was2 := env.ssao_enabled
					env.ssao_enabled = false
					undo = func() -> void: env.ssao_enabled = was2
				"no_glow":
					env.glow_enabled = false
					undo = func() -> void: env.glow_enabled = true
				"no_vol_fog":
					var was3 := env.volumetric_fog_enabled
					env.volumetric_fog_enabled = false
					undo = func() -> void: env.volumetric_fog_enabled = was3
				"no_taa":
					var was4 := vp.use_taa
					vp.use_taa = false
					undo = func() -> void: vp.use_taa = was4
				"no_fxaa":
					var was5 := vp.screen_space_aa
					vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
					undo = func() -> void: vp.screen_space_aa = was5
				"no_traffic":
					if Game.traffic == null:
						continue
					Game.traffic.visible = false
					undo = func() -> void: Game.traffic.visible = true
				"no_cards":
					if dressing == null:
						continue
					_cards_visible(dressing, false)
					undo = func() -> void: _cards_visible(dressing, true)
				"dress_noshadow":
					if dressing == null:
						continue
					_dressing_shadows(dressing, false)
					undo = func() -> void: _dressing_shadows(dressing, true)
				"aa_fxaa", "aa_smaa", "aa_taa_smaa", "fsr2_native", "fsr1_75", "fsr2_75", "bilinear_75", "fsr2_59":
					# anti-aliasing / upscaler options through the settings (restored afterwards)
					var saved := {}
					for k: String in ["aa_mode", "upscaler", "render_scale"]:
						saved[k] = Settings.values[k]
					var pick: Dictionary = {
						"aa_fxaa": {"aa_mode": 1}, "aa_smaa": {"aa_mode": 2}, "aa_taa_smaa": {"aa_mode": 4},
						"fsr2_native": {"upscaler": 2}, "fsr1_75": {"upscaler": 1, "render_scale": 0.75},
						"fsr2_75": {"upscaler": 2, "render_scale": 0.75}, "bilinear_75": {"upscaler": 0, "render_scale": 0.75},
						"fsr2_59": {"upscaler": 2, "render_scale": 0.59}}[c]
					for k: String in pick:
						Settings.values[k] = pick[k]
					Settings.apply_viewport(vp)
					undo = func() -> void:
						for k: String in saved:
							Settings.values[k] = saved[k]
						Settings.apply_viewport(vp)
				"half_res":
					var was6 := vp.scaling_3d_scale
					vp.scaling_3d_scale = 0.5
					undo = func() -> void: vp.scaling_3d_scale = was6
			await qa._wait(0.4)
			var r: Array = await _measure(qa, vp_rid, frames)
			_prof_line(qa, loc[0], c, r, base)
			undo.call()
			await qa._wait(0.3)
		Game.env.set_process(true)


## Screenshots of the graphics options in the menus: pause settings scrolled to the Graphics block, the F2
## debug menu (graphics quick switches) and the environment panel (preset row).
static func run_menus(qa: QaDirector) -> void:
	var tree := qa.get_tree()
	var p: Node = MenuBase.find_menu(tree, &"pause")
	if p != null:
		p.open_menu()
		await qa._wait(0.5)
		p.show_page(1)
		await qa._wait(0.3)
		for sc: Node in p.find_children("*", "ScrollContainer", true, false):
			if (sc as ScrollContainer).is_visible_in_tree():
				var bar := (sc as ScrollContainer).get_v_scroll_bar()
				(sc as ScrollContainer).scroll_vertical = int(bar.max_value)
		await qa._wait(0.3)
		await qa.shot("menu_pause_graphics")
		p.close_menu()
		await qa._wait(0.3)
	for id: StringName in [&"debug", &"environment"]:
		var m: Node = MenuBase.find_menu(tree, id)
		if m == null:
			continue
		m.open_menu()
		await qa._wait(0.6)
		await qa.shot("menu_" + String(id))
		m.close_menu()
		await qa._wait(0.3)


static func _measure(qa: QaDirector, vp_rid: RID, frames: int) -> Array:
	var gpu := 0.0
	var cpu := 0.0
	var dt := 0.0
	for i in frames:
		await qa.get_tree().process_frame
		dt += qa.get_process_delta_time()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
	return [gpu / frames, cpu / frames, frames / maxf(dt, 0.0001),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)]


static func _prof_line(qa: QaDirector, loc: String, name: String, r: Array, base: Array) -> void:
	qa.log_line("prof %-10s %-14s gpu %6.2f (%+6.2f) cpu %5.2f fps %6.1f vis %5d dc %8d tri | shadow %5d dc %8d tri" % [loc, name, r[0],
		r[0] - base[0], r[1], r[2], int(r[3]), int(r[4]), int(r[5]), int(r[6])])


static func _dressing_visible(dressing: Node, on: bool) -> void:
	for c: Variant in dressing.chunks.values():
		var rids: Array = c.rids + c.card_rids
		for i in range(0, rids.size(), 2):
			RenderingServer.instance_set_visible(rids[i], on)


static func _cards_visible(dressing: Node, on: bool) -> void:
	for c: Variant in dressing.chunks.values():
		var rids: Array = c.card_rids
		for i in range(0, rids.size(), 2):
			RenderingServer.instance_set_visible(rids[i], on)


static func _dressing_override(dressing: Node, mat: RID) -> void:
	for c: Variant in dressing.chunks.values():
		var rids: Array = c.rids + c.card_rids
		for i in range(0, rids.size(), 2):
			RenderingServer.instance_geometry_set_material_override(rids[i], mat)


static func _dressing_shadows(dressing: Node, on: bool) -> void:
	# Profiling only: the original per-layer setting is not kept, the caller restores by re-streaming.
	for c: Variant in dressing.chunks.values():
		var rids: Array = c.rids
		for i in range(0, rids.size(), 2):
			RenderingServer.instance_geometry_set_cast_shadows_setting(rids[i],
				RenderingServer.SHADOW_CASTING_SETTING_ON if on else RenderingServer.SHADOW_CASTING_SETTING_OFF)


static func _grass_visible(dressing: Node, on: bool) -> void:
	for rids: Array in dressing.grass._cells.values():
		for i in range(0, rids.size(), 2):
			if rids[i].is_valid():
				RenderingServer.instance_set_visible(rids[i], on)
