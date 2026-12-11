extends Node3D
## Police helicopter "Warden Skyeye" (wanted level 5, or the console command "police heli").
## It has no physics body and no collider: it flies a smooth course above the terrain and the roofs, keeps
## station behind and above the player and holds a searchlight on them in the dark. While it is up the police see
## the player wherever there is open sky: only a roof hides the car (tunnel, under a bridge, deep forest), or
## simply outrunning it.
## Model: assets/imported/police/police_heli.glb (Body, Rotor_Main, Rotor_Tail, Lights_Nav, Socket_Searchlight);
## without the file a plain stand-in is built from boxes.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const State := Ctx.State

const MODEL := "res://assets/imported/police/police_heli.glb"
## Height above the player on station, and the least height above ground and roofs anywhere.
const ALT := 40.0
const CLEAR_GROUND := 26.0
const CLEAR_ROOF := 14.0
## Station: this far behind the player along their travel (closer in the city, to look down into the streets).
const BACK := 32.0
const BACK_CITY := 12.0
const MAX_SPEED := 72.0
const ACCEL := 16.0
const CLIMB := 14.0
## Horizontal distance within which the crew sees a car in the open: in pursuit, and while searching.
const SEE_DIST := 380.0
const SEE_SEARCH := 230.0
const ARRIVE_FROM := 560.0
const GONE_DIST := 640.0
const ROOF_CELL := 32.0
const BEAM_ANGLE := 7.5
const NAV_RATE := 1.1

var manager: Node
var ctx: Ctx
## In the air (arriving, on station or leaving).
var up: bool = false
var leaving: bool = false
## Called in by hand ("police heli"): stays for the rest of the chase whatever the level.
var forced: bool = false
var vel: Vector3 = Vector3.ZERO
## Counters for the tests.
var stats := {"flights": 0, "appeared_in_view": 0, "min_clearance": INF}

var _sees: bool = false
var _see_t: float = 0.0
var _model: Node3D
var _rotor_main: Node3D
var _rotor_tail: Node3D
var _light: SpotLight3D
var _beam: MeshInstance3D
var _beam_mat: ShaderMaterial
var _mount: Node3D
## The lamp housing of the model; at rest it points 32 degrees below the horizon towards the nose.
var _scene: PackedScene
var _lamp: Node3D
var _lamp_rest := Basis(Vector3.RIGHT, 0.5585)
var _nav: Array[StandardMaterial3D] = []
var _aim: Vector3 = Vector3.ZERO
var _orbit: float = 0.0
var _t: float = 0.0
var _yaw: float = 0.0
var _bank: float = 0.0
var _pitch: float = 0.0
var _roofs: Dictionary = {}
var _city := PackedVector2Array()
var _ray := PhysicsRayQueryParameters3D.new()
var _built: bool = false


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	visible = false
	# Read now, built when the helicopter is first called in.
	if ResourceLoader.exists(MODEL):
		_scene = load(MODEL) as PackedScene
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_city = CityLayout.outline()
	var city: Node = Game.city
	var b: Node = city.get("buildings") if city != null else null
	if b != null:
		var data: Dictionary = b.get("data")
		for it: Dictionary in data.get("buildings", []):
			for bx: Array in it.get("boxes", []):
				var top := float(bx[1]) + float(bx[4]) * 0.5
				var reach := maxf(float(bx[3]), float(bx[5])) * 0.5
				var x0 := floori((float(bx[0]) - reach) / ROOF_CELL)
				var x1 := floori((float(bx[0]) + reach) / ROOF_CELL)
				var z0 := floori((float(bx[2]) - reach) / ROOF_CELL)
				var z1 := floori((float(bx[2]) + reach) / ROOF_CELL)
				for cx in range(x0, x1 + 1):
					for cz in range(z0, z1 + 1):
						var key := Vector2i(cx, cz)
						_roofs[key] = maxf(float(_roofs.get(key, -INF)), top)


# ------------------------------------------------------------------ API

func is_up() -> bool:
	return up and not leaving


func sees_player() -> bool:
	return _sees


## Console: bring the helicopter in for this chase.
func call_in() -> void:
	forced = true


## {up, position, heading, sees, light}: for the HUD, the minimap and the tests.
func info() -> Dictionary:
	return {"up": up, "leaving": leaving, "position": global_position, "heading": Vector3(-sin(_yaw), 0.0, -cos(_yaw)),
		"sees": _sees, "light": _light != null and _light.visible}


func reset() -> void:
	up = false
	leaving = false
	forced = false
	_sees = false
	visible = false
	vel = Vector3.ZERO


func on_chase_end() -> void:
	forced = false
	_sees = false
	if up:
		leaving = true


# ------------------------------------------------------------------ tick (PoliceManager._physics_process)

func update(dt: float) -> void:
	var cfg := ctx.cfg
	var want := cfg != null and (cfg.helicopter or forced) and (ctx.state == State.PURSUIT or ctx.state == State.SEARCH)
	if want and not up:
		_arrive()
	elif want and leaving:
		leaving = false
	elif up and not want and not leaving:
		leaving = true
		_sees = false
	if not up:
		return
	_t += dt
	_fly(dt)
	_animate(dt)
	_search_light(dt)
	_see_t -= dt
	if _see_t <= 0.0:
		_see_t = 0.2
		_sees = _look()
	var flat := Vector2(global_position.x - ctx.p_pos.x, global_position.z - ctx.p_pos.z).length()
	if leaving and (flat > GONE_DIST or (flat > 260.0 and not ctx.in_view(global_position, 8.0))):
		up = false
		leaving = false
		visible = false


func _arrive() -> void:
	_build()
	up = true
	leaving = false
	stats["flights"] += 1
	# From behind the camera, far out and high: it flies into the picture, it does not pop up in it.
	var dir := -ctx.p_fwd
	if ctx.cam != null and is_instance_valid(ctx.cam):
		dir = ctx.cam.global_transform.basis.z
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else Vector3.BACK
	dir = dir.rotated(Vector3.UP, ctx.rng.randf_range(-0.5, 0.5))
	var p := ctx.p_pos + dir * ARRIVE_FROM
	p.y = maxf(_floor_at(p), ctx.p_pos.y) + 70.0
	global_position = p
	reset_physics_interpolation()
	vel = -dir * MAX_SPEED * 0.8
	_yaw = atan2(-vel.x, -vel.z)
	_aim = ctx.p_pos
	visible = true
	if ctx.in_view(p, 8.0):
		stats["appeared_in_view"] += 1


## Height the helicopter must stay above at a place: ground or water, and the roofs of the city.
func _floor_at(p: Vector3) -> float:
	var w := ctx.world
	var h := maxf(w.height_at(p.x, p.z), w.water_level_at(p.x, p.z)) + CLEAR_GROUND
	if not _roofs.is_empty():
		var cx := floori(p.x / ROOF_CELL)
		var cz := floori(p.z / ROOF_CELL)
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var top: Variant = _roofs.get(Vector2i(cx + dx, cz + dz))
				if top != null:
					h = maxf(h, float(top) + CLEAR_ROOF)
	return h


func _fly(dt: float) -> void:
	var pos := global_position
	var station := pos
	if leaving:
		var away := pos - ctx.p_pos
		away.y = 0.0
		away = away.normalized() if away.length() > 1.0 else Vector3.RIGHT
		station = pos + away * 400.0
		station.y = pos.y + 30.0
	elif ctx.seen and ctx.state == State.PURSUIT:
		var t := ctx.p_vel
		t.y = 0.0
		t = t.normalized() if t.length() > 3.0 else ctx.p_fwd
		var in_city := Geometry2D.is_point_in_polygon(Vector2(ctx.p_pos.x, ctx.p_pos.z), _city)
		station = ctx.p_pos + ctx.p_vel * 1.2 - t * (BACK_CITY if in_city else BACK) + Vector3(-t.z, 0.0, t.x) * 9.0
		station.y = ctx.p_pos.y + ALT
	else:
		# Nobody sees the car: circle the place it was last seen.
		_orbit += dt * 0.42
		station = ctx.lkp + Vector3(cos(_orbit), 0.0, sin(_orbit)) * 58.0
		station.y = ctx.lkp.y + ALT
	# Never below the terrain or the roofs, here and where the next two seconds lead.
	var floor_y := maxf(_floor_at(pos), _floor_at(pos + vel * 1.2))
	floor_y = maxf(floor_y, _floor_at(pos + vel * 2.4))
	station.y = maxf(station.y, floor_y)
	var to := station - pos
	var flat := Vector3(to.x, 0.0, to.z)
	var want := flat * 0.9
	if want.length() > MAX_SPEED:
		want = want.normalized() * MAX_SPEED
	var hv := Vector3(vel.x, 0.0, vel.z).move_toward(want, ACCEL * dt)
	var vy := move_toward(vel.y, clampf(to.y * 1.2, -CLIMB * 0.6, CLIMB), 18.0 * dt)
	# Below the floor: climb first, whatever the station says.
	if pos.y < floor_y:
		vy = maxf(vy, minf((floor_y - pos.y) * 3.0, CLIMB * 1.6))
	var acc := (hv - Vector3(vel.x, 0.0, vel.z)) / maxf(dt, 0.001)
	vel = Vector3(hv.x, vy, hv.z)
	pos += vel * dt
	global_position = pos
	stats["min_clearance"] = minf(float(stats["min_clearance"]), pos.y - maxf(ctx.world.height_at(pos.x, pos.z), ctx.world.water_level_at(pos.x, pos.z)))
	# Attitude: nose along the flight path (towards the player when hovering), banking into turns.
	var speed := hv.length()
	var look := hv if speed > 6.0 else (ctx.p_pos - pos)
	if Vector2(look.x, look.z).length() > 0.5:
		_yaw = lerp_angle(_yaw, atan2(-look.x, -look.z), clampf(dt * 1.8, 0.0, 1.0))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	_bank = lerpf(_bank, clampf(-acc.dot(right) * 0.03, -0.45, 0.45), clampf(dt * 2.5, 0.0, 1.0))
	_pitch = lerpf(_pitch, clampf(-speed / MAX_SPEED * 0.2 - acc.dot(fwd) * 0.012, -0.34, 0.25), clampf(dt * 2.0, 0.0, 1.0))
	global_transform.basis = Basis.from_euler(Vector3(_pitch, _yaw, _bank), EULER_ORDER_YXZ)


func _animate(dt: float) -> void:
	if _rotor_main != null:
		_rotor_main.rotate_y(dt * 38.0)
	if _rotor_tail != null:
		_rotor_tail.rotate_x(dt * 70.0)
	# Navigation lights: a steady glow with a short double flash.
	var ph := fmod(_t * NAV_RATE, 1.0)
	var flash := 1.0 if (ph < 0.06 or (ph > 0.14 and ph < 0.2)) else 0.0
	for m in _nav:
		m.emission_energy_multiplier = 1.2 + flash * 6.0


## The searchlight follows the car while the crew sees it, and sweeps the ground round the last known place
## when they do not. It is lit when vehicles need their lights (dusk, night, rain, fog).
func _search_light(dt: float) -> void:
	if _light == null:
		return
	var env: Node = Game.env
	var dark := env != null and env.has_method("lights_needed") and bool(env.call("lights_needed"))
	var on := dark and not leaving
	_light.visible = on
	_beam.visible = on
	if not on:
		return
	var target := ctx.p_pos
	if not _sees:
		target = ctx.lkp + Vector3(cos(_t * 0.9), 0.0, sin(_t * 1.3)) * 22.0
	_aim = _aim.lerp(target, clampf(dt * (6.0 if _sees else 1.6), 0.0, 1.0))
	var from := _mount.global_position
	var to := _aim - from
	var d := to.length()
	if d < 2.0:
		return
	_light.global_transform = Transform3D(Basis.looking_at(to / d, Vector3.UP if absf(to.y / d) < 0.98 else Vector3.RIGHT), from)
	_light.spot_range = d + 30.0
	if _lamp != null:
		_lamp.global_basis = _light.global_transform.basis * _lamp_rest
	# The visible shaft of light: a thin cone from the lamp to the ground.
	var r := tan(deg_to_rad(BEAM_ANGLE)) * d
	_beam.global_transform = Transform3D(_light.global_transform.basis * Basis(Vector3.RIGHT, PI * 0.5), from + to * 0.5)
	_beam.scale = Vector3(r, d, r)


func _look() -> bool:
	if not up or leaving:
		return false
	var p := ctx.p_pos
	var flat := Vector2(global_position.x - p.x, global_position.z - p.z).length()
	if flat > (SEE_DIST if ctx.state == State.PURSUIT else SEE_SEARCH):
		return false
	# A roof over the car hides it: tunnel, bridge deck, forest canopy.
	var hide: Object = (manager.get("parts") as Dictionary).get("hideouts")
	if hide != null and bool(hide.call("roofed", String(manager.get("hideout")))):
		return false
	if ctx.space == null:
		return true
	_ray.from = global_position + Vector3.DOWN * 1.5
	_ray.to = p + Vector3.UP * 1.2
	_ray.collision_mask = 1
	return ctx.space.intersect_ray(_ray).is_empty()


# ------------------------------------------------------------------ model

func _build() -> void:
	if _built:
		return
	_built = true
	if _scene != null:
		_model = _scene.instantiate() as Node3D
	if _model == null:
		_model = _stand_in()
	add_child(_model)
	_rotor_main = _find(_model, "Rotor_Main")
	_rotor_tail = _find(_model, "Rotor_Tail")
	_lamp = _find(_model, "Searchlight")
	_collect_nav(_model)
	var socket := _find(_model, "Socket_Searchlight")
	var at := socket.position if socket != null and socket.get_parent() == _model else Vector3(0.0, -1.0, -1.6)
	if socket != null and socket.get_parent() != _model:
		at = _model.global_transform.affine_inverse() * socket.global_position if socket.is_inside_tree() else at
	_light = SpotLight3D.new()
	_light.name = "Searchlight"
	_light.top_level = true
	_light.light_color = Color(0.86, 0.93, 1.0)
	_light.light_energy = 15.0
	_light.light_specular = 0.4
	_light.spot_angle = BEAM_ANGLE
	_light.spot_angle_attenuation = 0.6
	_light.spot_attenuation = 0.35
	_light.spot_range = 110.0
	_light.shadow_enabled = false
	_light.light_volumetric_fog_energy = 2.5
	_light.visible = false
	var holder := Node3D.new()
	holder.name = "SearchlightMount"
	holder.position = at
	add_child(holder)
	_mount = holder
	holder.add_child(_light)
	_beam = MeshInstance3D.new()
	_beam.name = "Beam"
	_beam.top_level = true
	var cone := CylinderMesh.new()
	cone.top_radius = 0.02
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 20
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	_beam.mesh = cone
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = load("res://assets/shaders/police_beam.gdshader")
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	holder.add_child(_beam)


static func _find(root: Node, prefix: String) -> Node3D:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Node3D and String(n.name).begins_with(prefix):
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


## Navigation light materials of the model (names NavRed / NavGreen / NavWhite) get their own emissive copies.
func _collect_nav(root: Node) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i)
			if mat == null or not mat.resource_name.begins_with("Nav"):
				continue
			var c := Color(1.0, 1.0, 1.0)
			if mat.resource_name.begins_with("NavRed"):
				c = Color(1.0, 0.08, 0.05)
			elif mat.resource_name.begins_with("NavGreen"):
				c = Color(0.1, 1.0, 0.25)
			var m := StandardMaterial3D.new()
			m.albedo_color = c.darkened(0.5)
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 1.2
			mi.set_surface_override_material(i, m)
			_nav.append(m)


## Plain helicopter shape used until the model is imported (development only).
func _stand_in() -> Node3D:
	var root := Node3D.new()
	root.name = "HeliStandIn"
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.93, 0.94, 0.95)
	white.roughness = 0.4
	var navy := StandardMaterial3D.new()
	navy.albedo_color = Color(0.06, 0.1, 0.22)
	navy.roughness = 0.4
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.05, 0.06)
	dark.roughness = 0.6
	_box(root, "Body", Vector3(1.9, 1.9, 4.6), Vector3(0.0, 0.0, 0.0), white)
	_box(root, "Belly", Vector3(1.92, 0.7, 4.62), Vector3(0.0, -0.62, 0.0), navy)
	_box(root, "Boom", Vector3(0.5, 0.55, 5.4), Vector3(0.0, 0.35, 4.6), white)
	_box(root, "Fin", Vector3(0.14, 1.7, 0.9), Vector3(0.0, 1.0, 7.0), navy)
	_box(root, "SkidL", Vector3(0.12, 0.12, 3.8), Vector3(-1.05, -1.55, -0.2), dark)
	_box(root, "SkidR", Vector3(0.12, 0.12, 3.8), Vector3(1.05, -1.55, -0.2), dark)
	var rotor := Node3D.new()
	rotor.name = "Rotor_Main"
	rotor.position = Vector3(0.0, 1.35, 0.2)
	root.add_child(rotor)
	_box(rotor, "BladeA", Vector3(10.6, 0.05, 0.32), Vector3.ZERO, dark)
	_box(rotor, "BladeB", Vector3(0.32, 0.05, 10.6), Vector3.ZERO, dark)
	var tail := Node3D.new()
	tail.name = "Rotor_Tail"
	tail.position = Vector3(0.32, 0.9, 7.0)
	root.add_child(tail)
	_box(tail, "BladeA", Vector3(0.04, 1.9, 0.16), Vector3.ZERO, dark)
	_box(tail, "BladeB", Vector3(0.04, 0.16, 1.9), Vector3.ZERO, dark)
	return root


static func _box(parent: Node3D, n: String, size: Vector3, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
