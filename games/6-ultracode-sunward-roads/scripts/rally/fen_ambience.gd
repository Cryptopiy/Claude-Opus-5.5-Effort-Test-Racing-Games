extends Node3D
## Murkholm Fen ambience (child "Ambience" of RallyWorld): low mist sheets over the streams and pools and fireflies
## around the camera at night. Density follows the time of day (thick at dawn, at dusk and at night, thin at noon),
## the weather (fog thickens it, wind and rain thin it) and the graphics preset (one sheet on Low, three above).
## Fireflies only inside the zone, at night, out of the rain. The zone fog itself is EnvironmentController's
## (fen_factor()). Nothing here touches the world outside the fen.

const LAYERS_Y: Array[float] = [0.3, 0.85, 1.55]
const MIST_PAD := 5.0               # sheet reaches this far over the banks (m)
const CHUNK := 40
const FIREFLY_BOX := Vector3(38.0, 2.6, 38.0)
const FIREFLIES: Array[int] = [70, 140, 200, 240]

var rally: Node3D
var _mist_mats: Array[ShaderMaterial] = []
var _mist_nodes: Array[MeshInstance3D] = []
var _flies: GPUParticles3D
var _fly_mat: ShaderMaterial
var _fly_k := 0.0
var _mist_k := -1.0
var _last_hour := -1.0
var _last_weather: StringName = &""


func setup(rw: Node3D) -> void:
	rally = rw
	# Photo mode changes time / weather while paused: keep updating then too.
	add_to_group(Game.TIME_REACTIVE_GROUP)
	var q := clampi(int(Settings.get_value("quality", 2)), 0, 3)
	var layers := 1 if q == 0 else 3
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.generate_mipmaps = true
	var fn := FastNoiseLite.new()
	fn.seed = 71
	fn.frequency = 0.012
	fn.fractal_octaves = 4
	nt.noise = fn
	var shader: Shader = load("res://assets/shaders/fen_mist.gdshader")
	for li in layers:
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("noise", nt)
		m.set_shader_parameter("layer", float(li) / 2.0)
		m.render_priority = -1 - li
		_mist_mats.append(m)
	_build_mist(rw.get("gen"))
	_build_flies(FIREFLIES[q])


func _build_mist(gen: RefCounted) -> void:
	for st: Dictionary in gen.get("streams"):
		var pts: PackedVector2Array = st["pts"]
		var ys: PackedFloat32Array = st["y"]
		var hw: float = float(st["water_hw"]) + MIST_PAD
		var n := pts.size()
		var k0 := 0
		while k0 < n - 1:
			var k1 := mini(k0 + CHUNK, n - 1)
			var verts := PackedVector3Array()
			var uvs := PackedVector2Array()
			var idx := PackedInt32Array()
			for k in range(k0, k1 + 1):
				var a := pts[maxi(k - 1, 0)]
				var b := pts[mini(k + 1, n - 1)]
				var t := (b - a).normalized()
				var rt := Vector3(-t.y, 0.0, t.x)
				var p := Vector3(pts[k].x, ys[k], pts[k].y)
				verts.append(p - rt * hw)
				verts.append(p + rt * hw)
				uvs.append(Vector2(0, k))
				uvs.append(Vector2(1, k))
				if k > k0:
					var qd := (k - k0) * 2
					idx.append_array([qd - 2, qd, qd - 1, qd - 1, qd, qd + 1])
			_add_sheets("Mist_%s_%d" % [st["id"], k0], verts, uvs, idx)
			k0 = k1
	for pd: Dictionary in gen.get("ponds"):
		var c: Vector2 = pd["c"]
		var r: float = float(pd["r"]) * 1.15 + MIST_PAD
		var lvl: float = pd["level"]
		var verts2 := PackedVector3Array([Vector3(c.x, lvl, c.y)])
		var uvs2 := PackedVector2Array([Vector2(0.5, 0.0)])
		var idx2 := PackedInt32Array()
		var seg := 32
		for i in seg:
			var a2 := TAU * i / seg
			verts2.append(Vector3(c.x + cos(a2) * r, lvl, c.y + sin(a2) * r))
			# UV.x 0.5 in the middle, 0 at the rim: the same edge fade as a ribbon.
			uvs2.append(Vector2(0.0, 0.0))
			idx2.append_array([0, 1 + i, 1 + (i + 1) % seg])
		_add_sheets("Mist_%s" % pd["id"], verts2, uvs2, idx2)


func _add_sheets(nm: String, verts: PackedVector3Array, uvs: PackedVector2Array, idx: PackedInt32Array) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	for li in _mist_mats.size():
		var mi := MeshInstance3D.new()
		mi.name = "%s_L%d" % [nm, li]
		mi.mesh = am
		mi.material_override = _mist_mats[li]
		mi.position.y = LAYERS_Y[li]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 420.0
		mi.extra_cull_margin = 2.0
		add_child(mi)
		_mist_nodes.append(mi)


func _build_flies(amount: int) -> void:
	_flies = GPUParticles3D.new()
	_flies.name = "Fireflies"
	_flies.amount = amount
	_flies.lifetime = 7.0
	_flies.preprocess = 7.0
	_flies.local_coords = false
	_flies.emitting = false
	_flies.visible = false
	_flies.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flies.visibility_aabb = AABB(-FIREFLY_BOX - Vector3(10, 4, 10), (FIREFLY_BOX + Vector3(10, 4, 10)) * 2.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = FIREFLY_BOX
	pm.direction = Vector3(0, 0.3, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.45
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.2
	pm.turbulence_noise_scale = 3.0
	pm.turbulence_influence_min = 0.04
	pm.turbulence_influence_max = 0.1
	pm.scale_min = 0.7
	pm.scale_max = 1.25
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.15, 0.8, 1.0])
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	pm.color_ramp = gt
	_flies.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	_fly_mat = ShaderMaterial.new()
	_fly_mat.shader = load("res://assets/shaders/fen_firefly.gdshader")
	quad.material = _fly_mat
	_flies.draw_pass_1 = quad
	add_child(_flies)


## Mist density 0..1 for the time of day and weather (also used by the tests).
static func mist_amount(hour: float, weather: StringName, wind: float, rain: float) -> float:
	var dawn := smoothstep(3.5, 5.5, hour) * (1.0 - smoothstep(8.5, 11.0, hour))
	var night := 1.0 - smoothstep(5.0, 7.0, hour) + smoothstep(18.5, 21.0, hour)
	var k := maxf(0.32, maxf(dawn, clampf(night, 0.0, 1.0) * 0.8))
	if weather == &"fog":
		k = 1.0
	return clampf(k * (1.0 - 0.55 * wind) * (1.0 - 0.3 * rain), 0.0, 1.0)


func _process(delta: float) -> void:
	var env: Node = Game.env
	var cam := get_viewport().get_camera_3d()
	if env == null or cam == null:
		return
	var p := cam.global_position
	var near_zone: bool = rally.call("inside", p.x, p.z) or (rally.get("box") as Rect2).grow(300.0).has_point(Vector2(p.x, p.z))
	var hour: float = env.call("get_time_of_day")
	var light: float = env.call("get_light_level")
	# Mist: density and colour (the haze light, dim at night).
	var weather: StringName = env.call("get_weather")
	var mk := mist_amount(hour, weather, env.call("get_wind_strength"), env.call("get_rain"))
	# A time jump (menu, photo mode, teleport to an event) or a weather pick snaps the mist, else it drifts slowly.
	var jump := absf(hour - _last_hour) > 0.5 and absf(hour - _last_hour) < 23.5 or weather != _last_weather
	_last_hour = hour
	_last_weather = weather
	_mist_k = mk if _mist_k < 0.0 or jump else move_toward(_mist_k, mk, delta * 0.05)
	var e: Environment = env.get("environment")
	var haze := e.fog_light_color if e != null else Color(0.7, 0.75, 0.8)
	var col := haze.lerp(Color(0.82, 0.86, 0.84) * (0.1 + 0.9 * light), 0.5)
	for li in _mist_mats.size():
		var m := _mist_mats[li]
		m.set_shader_parameter("density", _mist_k * (0.78 - 0.18 * li))
		m.set_shader_parameter("tint", Color(col.r, col.g, col.b))
	for mi in _mist_nodes:
		mi.visible = near_zone and _mist_k > 0.02
	# Fireflies: inside the zone, dark, no rain; they fade in / out over a few seconds.
	var want := 0.0
	if rally.call("inside", p.x, p.z) and float(env.call("get_precipitation")) < 0.12:
		want = 1.0 - smoothstep(0.12, 0.3, light)
	_fly_k = want if jump else move_toward(_fly_k, want, delta * 0.35)
	var on := _fly_k > 0.01
	if on != _flies.emitting:
		_flies.emitting = on
		if on:
			_flies.visible = true
			_flies.restart()
	if not on and _fly_k <= 0.0 and _flies.visible and not _flies.emitting:
		_flies.visible = false
	if _flies.visible:
		var gy := float(Game.world.call("height_at", p.x, p.z))
		_flies.global_position = Vector3(p.x, maxf(gy, float(Game.world.call("water_level_at", p.x, p.z))) + 2.0, p.z)
		_fly_mat.set_shader_parameter("fade", _fly_k)


func debug_state() -> Dictionary:
	return {"mist": _mist_k, "mist_nodes": _mist_nodes.size(), "layers": _mist_mats.size(), "fireflies": _fly_k,
		"emitting": _flies.emitting, "amount": _flies.amount}
