extends Node3D
## Spike strips. A strip is a line on the road (no collider): a wheel that rolls across it is punctured. A car on
## flat tyres sits lower on those corners, loses grip and pull and throws sparks from the rims; the tyres seal
## themselves again after FLAT_TIME. Nothing here touches a car that never crossed a strip: the effect works
## through CarController.grip_multiplier / power_multiplier and the wheel radius, and all three are put back
## exactly when it ends.

const Props := preload("res://scripts/police/police_props.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")

const FLAT_TIME := 18.0
## Grip left with one punctured wheel, and what every further one takes away.
const GRIP_ONE := 0.8
const GRIP_STEP := 0.07
const POWER_FLAT := 0.82
const RADIUS_DROP := 0.03
## Rolling drag of one flat tyre (N per m/s, capped): a car on rims does not hold its top speed.
const DRAG_PER_WHEEL := 38.0
const DRAG_MAX := 1500.0
const SPARK_SPEED := 6.0
const HALF_WIDTH := 0.22
const RETRACT_TIME := 1.1
const CHECK_DIST := 80.0

var manager: Node
var ctx: Ctx
## Strips on the road: {id, node, centre, along, half, t_retract, gone}.
var strips: Array[Dictionary] = []
## Cars on flat tyres: instance id -> {car, flat: Array[bool], radius: Array[float], t, sparks: Array}.
var flats: Dictionary = {}
var stats := {"laid": 0, "punctures": 0, "police_punctured": 0}
var _next_id: int = 1
var _spark_mat: StandardMaterial3D


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	name = "Spikes"


# ------------------------------------------------------------------ strips

## Lays a strip `length` metres long centred on `centre`, lying along `along` (across the road). Returns its id.
func lay(centre: Vector3, along: Vector3, length: float) -> int:
	var a := Vector3(along.x, 0.0, along.z).normalized()
	var node := Props.strip(length)
	add_child(node)
	# The strip follows the cross fall of the road: its ends sit on the ground.
	var e0 := _ground(centre - a * length * 0.5)
	var e1 := _ground(centre + a * length * 0.5)
	var x := (e1 - e0).normalized()
	var up := Vector3.UP
	var z := x.cross(up).normalized()
	node.global_transform = Transform3D(Basis(x, z.cross(x).normalized(), z), (e0 + e1) * 0.5 + Vector3.UP * 0.01)
	var id := _next_id
	_next_id += 1
	strips.append({"id": id, "node": node, "centre": (e0 + e1) * 0.5, "along": x, "half": length * 0.5,
		"t_retract": -1.0, "gone": false, "pull": a, "origin": (e0 + e1) * 0.5})
	stats["laid"] += 1
	return id


## The crew pulls the strip off the road (towards `side`, a direction along the strip) once the player is past.
func retract(id: int, side := 1.0) -> void:
	for s in strips:
		if int(s["id"]) == id and float(s["t_retract"]) < 0.0:
			s["t_retract"] = 0.0
			s["pull"] = (s["along"] as Vector3) * signf(side)


func remove(id: int) -> void:
	for i in strips.size():
		if int(strips[i]["id"]) == id:
			var node: Node3D = strips[i]["node"]
			if is_instance_valid(node):
				node.queue_free()
			strips.remove_at(i)
			return


func active_strips() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in strips:
		if not bool(s["gone"]):
			out.append({"position": s["centre"], "along": s["along"], "length": float(s["half"]) * 2.0})
	return out


func _ground(p: Vector3) -> Vector3:
	var space := ctx.space
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.5, p - Vector3.UP * 4.0, 1 | 16)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			return hit["position"]
	return p


# ------------------------------------------------------------------ tick

func update(dt: float) -> void:
	if not strips.is_empty():
		_move_strips(dt)
		var player := ctx.player
		if player != null and is_instance_valid(player):
			_check(player, dt, false)
		for u in ctx.units:
			if u.valid() and not u.disabled and u.job != Unit.Job.BLOCK:
				_check(u.car, dt, true)
	if not flats.is_empty():
		_update_flats(dt)


func _move_strips(dt: float) -> void:
	for s in strips:
		var t := float(s["t_retract"])
		if t < 0.0 or bool(s["gone"]):
			continue
		t += dt
		s["t_retract"] = t
		var node: Node3D = s["node"]
		var k := clampf(t / RETRACT_TIME, 0.0, 1.0)
		var at: Vector3 = (s["origin"] as Vector3) + (s["pull"] as Vector3) * (float(s["half"]) * 2.0 + 1.5) * k * k * (3.0 - 2.0 * k)
		if is_instance_valid(node):
			node.global_position = at + Vector3.UP * 0.01
		s["centre"] = at
		if k >= 1.0:
			s["gone"] = true


func _check(car: CarController, dt: float, police: bool) -> void:
	var pos := car.global_position
	var reach := car.speed_ms * dt + HALF_WIDTH
	for s in strips:
		if bool(s["gone"]):
			continue
		var c: Vector3 = s["centre"]
		if absf(pos.x - c.x) > CHECK_DIST or absf(pos.z - c.z) > CHECK_DIST or absf(pos.y - c.y) > 4.0:
			continue
		var along: Vector3 = s["along"]
		var across := Vector3(-along.z, 0.0, along.x)
		var half := float(s["half"])
		for k in car.wheels.size():
			var w := car.wheels[k]
			if not w.contact:
				continue
			var rel := w.point - c
			if absf(rel.dot(along)) <= half + 0.12 and absf(rel.dot(across)) <= reach:
				_puncture(car, k, police)


func _puncture(car: CarController, wheel: int, police: bool) -> void:
	var key := car.get_instance_id()
	if not flats.has(key):
		var flat: Array[bool] = []
		var radius: Array[float] = []
		var sparks: Array[Node] = []
		for w in car.wheels:
			flat.append(false)
			radius.append(w.radius)
			sparks.append(null)
		flats[key] = {"car": car, "flat": flat, "radius": radius, "t": FLAT_TIME, "sparks": sparks, "police": police}
	var f: Dictionary = flats[key]
	var flat_now: Array = f["flat"]
	if bool(flat_now[wheel]):
		return
	flat_now[wheel] = true
	f["t"] = FLAT_TIME
	car.wheels[wheel].radius = float((f["radius"] as Array)[wheel]) - RADIUS_DROP
	stats["punctures"] += 1
	_apply(f)
	if police:
		stats["police_punctured"] += 1
		# A patrol car on rims is out of the chase.
		for u in ctx.units:
			if u.valid() and u.car == car and not u.disabled:
				u.disabled = true
				u.disabled_reason = "tyres"
	elif _count(f) == 1:
		Game.notify("Spike strip", "Tyres punctured: less grip for %d s" % int(FLAT_TIME), &"warn")


func _count(f: Dictionary) -> int:
	var n := 0
	for b: bool in f["flat"]:
		if b:
			n += 1
	return n


func _apply(f: Dictionary) -> void:
	var car: CarController = f["car"]
	var n := _count(f)
	car.grip_multiplier = GRIP_ONE - GRIP_STEP * float(n - 1)
	car.power_multiplier = POWER_FLAT


## Punctured wheels of a car (bit k = wheel k), 0 when its tyres are fine.
func flat_mask(car: CarController) -> int:
	var f: Dictionary = flats.get(car.get_instance_id(), {})
	if f.is_empty():
		return 0
	var m := 0
	var flat: Array = f["flat"]
	for k in flat.size():
		if bool(flat[k]):
			m |= 1 << k
	return m


## Seconds until the player's tyres are whole again (0 = they are).
func time_left(car: CarController) -> float:
	var f: Dictionary = flats.get(car.get_instance_id(), {})
	return float(f.get("t", 0.0)) if not f.is_empty() else 0.0


func _update_flats(dt: float) -> void:
	for key: int in flats.keys():
		var f: Dictionary = flats[key]
		# Untyped on purpose: a police car on rims may have been retired and freed since.
		var who: Variant = f["car"]
		if not is_instance_valid(who):
			_drop_sparks(f)
			flats.erase(key)
			continue
		var car: CarController = who
		f["t"] = float(f["t"]) - dt
		if float(f["t"]) <= 0.0:
			_heal(f)
			flats.erase(key)
			if not bool(f["police"]):
				Game.notify("Tyres sealed", "Grip is back to normal", &"info")
			continue
		var n := _count(f)
		var v := car.linear_velocity
		var speed := v.length()
		if speed > 1.0 and car.wheels_on_ground > 0:
			car.apply_central_force(-v / speed * minf(DRAG_PER_WHEEL * speed * float(n), DRAG_MAX))
		_sparks(f, speed)


func _heal(f: Dictionary) -> void:
	var car: CarController = f["car"]
	var radius: Array = f["radius"]
	for k in car.wheels.size():
		car.wheels[k].radius = float(radius[k])
	car.grip_multiplier = 1.0
	car.power_multiplier = 1.0
	_drop_sparks(f)


func _drop_sparks(f: Dictionary) -> void:
	for s: Variant in f["sparks"]:
		if s != null and is_instance_valid(s):
			(s as Node).queue_free()


## Mends every car right away (chase reset, car change, tests).
func heal_all() -> void:
	for key: int in flats.keys():
		var f: Dictionary = flats[key]
		if f["car"] != null and is_instance_valid(f["car"]):
			_heal(f)
		else:
			_drop_sparks(f)
	flats.clear()


func on_player_changed(_car: CarController) -> void:
	# The old car may already be gone; whatever is left is put right.
	for key: int in flats.keys():
		var f: Dictionary = flats[key]
		if not bool(f["police"]):
			if f["car"] != null and is_instance_valid(f["car"]):
				_heal(f)
			else:
				_drop_sparks(f)
			flats.erase(key)


func reset() -> void:
	heal_all()
	for s in strips:
		var node: Node3D = s["node"]
		if is_instance_valid(node):
			node.queue_free()
	strips.clear()


# ------------------------------------------------------------------ sparks

func _sparks(f: Dictionary, speed: float) -> void:
	var car: CarController = f["car"]
	var flat: Array = f["flat"]
	var nodes: Array = f["sparks"]
	for k in car.wheels.size():
		if not bool(flat[k]):
			continue
		var w := car.wheels[k]
		var on := w.contact and speed > SPARK_SPEED and (w.surface == null or w.surface.paved)
		var p: GPUParticles3D = nodes[k]
		if p == null or not is_instance_valid(p):
			if not on:
				continue
			p = _spark_emitter()
			add_child(p)
			nodes[k] = p
		p.emitting = on
		if on:
			var back := -car.linear_velocity.normalized()
			p.global_transform = Transform3D(Basis.looking_at(-back, Vector3.UP) if absf(back.y) < 0.95 else Basis.IDENTITY,
				w.point + Vector3.UP * 0.04)
			p.amount_ratio = clampf(speed / 40.0, 0.25, 1.0)
			# Sparks leave the rim slower than the car: they trail behind it in short bright streaks.
			var pm := p.process_material as ParticleProcessMaterial
			pm.initial_velocity_min = speed * 0.3
			pm.initial_velocity_max = speed * 0.75


func _spark_emitter() -> GPUParticles3D:
	if _spark_mat == null:
		_spark_mat = StandardMaterial3D.new()
		_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spark_mat.albedo_color = Color(1.0, 0.72, 0.3)
		_spark_mat.emission_enabled = true
		_spark_mat.emission = Color(1.0, 0.6, 0.2)
		_spark_mat.emission_energy_multiplier = 6.0
		_spark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_spark_mat.vertex_color_use_as_albedo = true
		_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var p := GPUParticles3D.new()
	p.amount = 36
	p.lifetime = 0.32
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	p.local_coords = false
	p.fixed_fps = 0
	p.visibility_aabb = AABB(Vector3(-6, -2, -6), Vector3(12, 5, 12))
	var pm := ParticleProcessMaterial.new()
	# Thrown up and along the way the car goes (the emitter's -Z), a little slower than the car itself.
	pm.direction = Vector3(0.0, 0.16, -1.0)
	pm.spread = 13.0
	pm.initial_velocity_min = 5.0
	pm.initial_velocity_max = 14.0
	pm.gravity = Vector3(0.0, -9.8, 0.0)
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	fade.set_color(1, Color(1.0, 0.45, 0.1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.014, 0.11)
	q.material = _spark_mat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
