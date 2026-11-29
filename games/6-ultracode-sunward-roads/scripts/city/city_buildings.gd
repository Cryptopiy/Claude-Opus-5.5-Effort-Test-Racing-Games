extends Node3D
## Velmora's built fabric at run time ("Buildings" under City): the baked chunk meshes of the generic buildings
## (tools/bake_city.gd, city_building.gdshader) with visibility ranges (tall chunks stay up for the skyline), one
## box collider per building section (layer 1), occluders for the big blocks, the kit props handed to Settlements
## (city_items.gd: houses, heroes, lamps, furniture, signal poles and heads) and the signal lenses: one MultiMesh
## whose per-instance colour follows Game.city.signals (the single source of truth) ten times a second.

const CityItems := preload("res://scripts/city/city_items.gd")
const CitySignals := preload("res://scripts/city/city_signals.gd")
const PropLibrary := preload("res://scripts/world/prop_library.gd")
const Mats := preload("res://scripts/world/dressing_materials.gd")
const PbrLibrary := preload("res://scripts/world/pbr_library.gd")
const SHADER := "res://assets/shaders/city_building.gdshader"
const LENS_SHADER := "res://assets/shaders/city_lens.gdshader"

const VIS_LOW := 1700.0
const VIS_TALL := 5200.0
const VIS_LENS := 650.0
const LENS_HZ := 10.0
## Lens colours (linear-ish, emission does the rest) per CityItems.Light.
const LENS_COL := [Color(1.0, 0.08, 0.04), Color(1.0, 0.5, 0.02), Color(0.1, 1.0, 0.55), Color(0.1, 1.0, 0.55),
	Color(1.0, 0.32, 0.06), Color(0.85, 0.95, 1.0)]
const ROOF_SETS := {"roof_flat": "concrete"}

var data: Dictionary = {}
var items := CityItems.new()
var stats := {"chunks": 0, "tris": 0, "boxes": 0, "lenses": 0, "props": 0}
var _mats: Dictionary = {}
var _lens_mm: RID
var _lens_inst: RID
var _lens_buf := PackedFloat32Array()
var _lens_t := 0.0
var _blink := false
var _beacon_mm: RID
var _beacon_inst: RID
var _beacon_on := true


func _ready() -> void:
	items.build()
	data = items.data
	if data.is_empty():
		push_warning("City: data/city/city.json missing - run tools/bake_city.gd")
		return
	var t0 := Time.get_ticks_msec()
	_chunks()
	_colliders()
	_occluders()
	var st: Node = Game.main.get_node_or_null(^"Settlements") if Game.main != null else null
	if st != null and st.has_method("add_items"):
		st.add_items(items.items)
		stats["props"] = items.items.size()
	_lenses()
	_beacons()
	print("[city] buildings: %d chunk meshes (%d tris), %d boxes, %d kit props, %d lenses in %d ms" % [stats["chunks"],
		stats["tris"], stats["boxes"], stats["props"], stats["lenses"], Time.get_ticks_msec() - t0])


func _exit_tree() -> void:
	if _lens_inst.is_valid():
		RenderingServer.free_rid(_lens_inst)
	if _lens_mm.is_valid():
		RenderingServer.free_rid(_lens_mm)
	if _beacon_inst.is_valid():
		RenderingServer.free_rid(_beacon_inst)
	if _beacon_mm.is_valid():
		RenderingServer.free_rid(_beacon_mm)


func material(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var set_name: String = ROOF_SETS.get(key, key.trim_prefix("wall_").trim_prefix("roof_"))
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	PbrLibrary.bind(m, "s", set_name)
	var roofish := key.begins_with("roof")
	m.set_shader_parameter("grime", 0.0 if roofish else 1.0)
	m.set_shader_parameter("roughness", 0.75 if set_name.begins_with("metal") else 0.9)
	m.set_shader_parameter("metallic", 0.35 if set_name.begins_with("metal") and roofish else 0.0)
	_mats[key] = Mats._register(m)
	return m


func _chunks() -> void:
	for c: Dictionary in data.get("chunks", []):
		var mesh := load(String(c["file"])) as ArrayMesh
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = String(c["file"]).get_file().get_basename()
		mi.mesh = mesh
		for i in mesh.get_surface_count():
			mi.set_surface_override_material(i, material(mesh.surface_get_name(i)))
		var tall: bool = c["tall"]
		mi.visibility_range_end = VIS_TALL if tall else VIS_LOW
		mi.visibility_range_end_margin = 120.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mi)
		stats["chunks"] += 1
		stats["tris"] += int(c.get("tris", 0))


## One static body per 128 m chunk on layer 1 (the car, traffic and the camera collide; pedestrians have none).
func _colliders() -> void:
	var bodies := {}
	for b: Dictionary in data.get("buildings", []):
		for bx: Array in b.get("boxes", []):
			var key := Vector2i(floori(float(bx[0]) / 128.0), floori(float(bx[2]) / 128.0))
			var body: StaticBody3D = bodies.get(key)
			if body == null:
				body = StaticBody3D.new()
				body.name = "CityCol_%d_%d" % [key.x, key.y]
				body.collision_layer = 1
				body.collision_mask = 0
				add_child(body)
				bodies[key] = body
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = Vector3(bx[3], bx[4], bx[5])
			cs.shape = sh
			cs.transform = Transform3D(Basis(Vector3.UP, float(bx[6])), Vector3(bx[0], bx[1], bx[2]))
			body.add_child(cs)
			stats["boxes"] += 1


## Box occluders inside every section taller than 12 m (shrunk so they never poke out of the walls).
func _occluders() -> void:
	for b: Dictionary in data.get("buildings", []):
		for bx: Array in b.get("boxes", []):
			if float(bx[4]) < 12.0 or float(bx[3]) < 8.0 or float(bx[5]) < 8.0:
				continue
			var oi := OccluderInstance3D.new()
			var bo := BoxOccluder3D.new()
			bo.size = Vector3(float(bx[3]) - 0.8, float(bx[4]) - 2.0, float(bx[5]) - 0.8)
			oi.occluder = bo
			oi.transform = Transform3D(Basis(Vector3.UP, float(bx[6])), Vector3(bx[0], float(bx[1]), bx[2]))
			add_child(oi)


func _lenses() -> void:
	var lenses: Array = items.lenses
	if lenses.is_empty():
		return
	var mesh := PropLibrary.mesh("City_Signal_Lens")
	var mat := ShaderMaterial.new()
	mat.shader = load(LENS_SHADER)
	_lens_mm = RenderingServer.multimesh_create()
	RenderingServer.multimesh_allocate_data(_lens_mm, lenses.size(), RenderingServer.MULTIMESH_TRANSFORM_3D, true, false)
	RenderingServer.multimesh_set_mesh(_lens_mm, mesh.get_rid())
	_lens_buf.resize(lenses.size() * 16)
	var k := 0
	for l: Array in lenses:
		var xf: Transform3D = l[0]
		var b := xf.basis
		var o := xf.origin
		var vals := [b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z]
		for v: float in vals:
			_lens_buf[k] = v
			k += 1
		var c: Color = LENS_COL[int(l[3])]
		_lens_buf[k] = c.r
		_lens_buf[k + 1] = c.g
		_lens_buf[k + 2] = c.b
		_lens_buf[k + 3] = 0.0
		k += 4
	RenderingServer.multimesh_set_buffer(_lens_mm, _lens_buf)
	_lens_inst = RenderingServer.instance_create2(_lens_mm, get_world_3d().scenario)
	RenderingServer.instance_geometry_set_material_override(_lens_inst, mat.get_rid())
	RenderingServer.instance_geometry_set_cast_shadows_setting(_lens_inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_geometry_set_visibility_range(_lens_inst, 0.0, VIS_LENS, 0.0, 0.0,
		RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
	Mats._register(mat)
	set_meta(&"lens_material", mat)
	stats["lenses"] = lenses.size()
	_update_lenses()


## Red aircraft warning lights: on the tall heroes (Crown Tower, the cathedral spire) and the four tallest
## generic towers, two per roof corner pair. One small MultiMesh with the lens shader; they flash 1 s in 2,
## visible from across the map (the skyline stays up to VIS_TALL).
func _beacons() -> void:
	var tops: Array = []   # [top Vector3, footprint half extent along x / z, yaw]
	for h: Dictionary in data.get("heroes", []):
		if float(h["h"]) > 40.0:
			var p: Array = h["p"]
			tops.append([Vector3(p[0], float(p[1]) + float(h["h"]) + 0.3, p[2]), 0.0, 0.0])
	var boxes: Array = []
	for b: Dictionary in data.get("buildings", []):
		for bx: Array in b.get("boxes", []):
			boxes.append(bx)
	boxes.sort_custom(func(a: Array, c: Array) -> bool: return float(a[1]) + float(a[4]) * 0.5 > float(c[1]) + float(c[4]) * 0.5)
	for i in mini(4, boxes.size()):
		var bx: Array = boxes[i]
		tops.append([Vector3(bx[0], float(bx[1]) + float(bx[4]) * 0.5 + 0.35, bx[2]), Vector2(float(bx[3]) * 0.5 - 0.6,
			float(bx[5]) * 0.5 - 0.6), float(bx[6])])
	var pts: Array[Vector3] = []
	for t: Array in tops:
		if t[1] is Vector2:
			var e: Vector2 = t[1]
			var bs := Basis(Vector3.UP, float(t[2]))
			pts.append(t[0] + bs * Vector3(e.x, 0.0, e.y))
			pts.append(t[0] + bs * Vector3(-e.x, 0.0, -e.y))
		else:
			pts.append(t[0])
	if pts.is_empty():
		return
	var mesh := SphereMesh.new()
	mesh.radius = 0.45
	mesh.height = 0.9
	mesh.radial_segments = 8
	mesh.rings = 4
	var mat := ShaderMaterial.new()
	mat.shader = load(LENS_SHADER)
	mat.set_shader_parameter("energy_night", 7.0)
	_beacon_mm = RenderingServer.multimesh_create()
	RenderingServer.multimesh_allocate_data(_beacon_mm, pts.size(), RenderingServer.MULTIMESH_TRANSFORM_3D, true, false)
	RenderingServer.multimesh_set_mesh(_beacon_mm, mesh.get_rid())
	for i in pts.size():
		RenderingServer.multimesh_instance_set_transform(_beacon_mm, i, Transform3D(Basis(), pts[i]))
		RenderingServer.multimesh_instance_set_color(_beacon_mm, i, Color(1.0, 0.05, 0.02, 1.0))
	_beacon_inst = RenderingServer.instance_create2(_beacon_mm, get_world_3d().scenario)
	RenderingServer.instance_geometry_set_material_override(_beacon_inst, mat.get_rid())
	RenderingServer.instance_geometry_set_cast_shadows_setting(_beacon_inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	Mats._register(mat)
	set_meta(&"beacon_material", mat)
	set_meta(&"beacon_mesh", mesh)
	stats["beacons"] = pts.size()


func _process(delta: float) -> void:
	if _beacon_mm.is_valid():
		var on := fmod(Time.get_ticks_msec() / 1000.0, 2.0) < 1.0
		if on != _beacon_on:
			_beacon_on = on
			for i in RenderingServer.multimesh_get_instance_count(_beacon_mm):
				RenderingServer.multimesh_instance_set_color(_beacon_mm, i, Color(1.0, 0.05, 0.02, 1.0 if on else 0.0))
	if not _lens_mm.is_valid():
		return
	_lens_t += delta
	if _lens_t < 1.0 / LENS_HZ:
		return
	_lens_t = 0.0
	_update_lenses()


## Lens on/off from the signal plans (FLASH: amber blinks at 1 Hz, pedestrian "clearing" blinks the hand).
func _update_lenses() -> void:
	var sig: RefCounted = Game.city.signals if Game.city != null else null
	if sig == null:
		return
	_blink = fmod(Time.get_ticks_msec() / 1000.0, 1.0) < 0.5
	var lenses: Array = items.lenses
	var changed := false
	var cache := {}
	for i in lenses.size():
		var l: Array = lenses[i]
		var nid: String = l[1]
		var arm: int = l[2]
		var light: int = l[3]
		var on := 0.0
		var col: Color = LENS_COL[light]
		match light:
			CityItems.Light.RED, CityItems.Light.AMBER, CityItems.Light.GREEN:
				var key := "%s|%d" % [nid, arm]
				if not cache.has(key):
					cache[key] = sig.head_state(nid, arm)
				var s: int = cache[key]
				if light == CityItems.Light.RED:
					on = 1.0 if s == CitySignals.RED else 0.0
				elif light == CityItems.Light.AMBER:
					on = 1.0 if s == CitySignals.AMBER or (s == CitySignals.FLASH and _blink) else 0.0
				else:
					on = 1.0 if s == CitySignals.GREEN else 0.0
			CityItems.Light.ARROW:
				var s2: int = sig.arrow_state(nid, arm)
				on = 1.0 if s2 == CitySignals.GREEN or s2 == CitySignals.AMBER else 0.0
				if s2 == CitySignals.AMBER:
					col = LENS_COL[CityItems.Light.AMBER]
			_:
				var p: int = sig.ped_state(nid, arm)
				if light == CityItems.Light.WALK:
					on = 1.0 if p == CitySignals.Ped.WALK else 0.0
				else:
					on = 1.0 if p == CitySignals.Ped.DONT or (p == CitySignals.Ped.CLEARING and _blink) else 0.0
		var k := i * 16 + 12
		if _lens_buf[k + 3] != on or _lens_buf[k] != col.r or _lens_buf[k + 1] != col.g:
			_lens_buf[k] = col.r
			_lens_buf[k + 1] = col.g
			_lens_buf[k + 2] = col.b
			_lens_buf[k + 3] = on
			changed = true
	if changed:
		RenderingServer.multimesh_set_buffer(_lens_mm, _lens_buf)
