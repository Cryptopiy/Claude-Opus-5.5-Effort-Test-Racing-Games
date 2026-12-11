extends RefCounted
## Police road props: barrier, cone, spike strip, warning sign. The meshes come from
## assets/imported/police/police_kit.glb (nodes Barrier, Cone, SpikeStrip, Sign); while the kit is not imported they
## are built from primitives so the game logic can be developed and tested without it.
## Barriers, cones and signs are light rigid bodies on the barrier layer (32): a car knocks them over, the wheel
## rays ignore them.

const KIT := "res://assets/imported/police/police_kit.glb"
const NAMES: Array[String] = ["Barrier", "Cone", "SpikeStrip", "Sign"]
const PROP_LAYER := 32
const PROP_MASK := 1 | 2 | 4 | 32
const BARRIER_SIZE := Vector3(2.4, 1.0, 0.5)
const CONE_HEIGHT := 0.66
## Length of one spike strip segment (the kit mesh is tiled along X).
const STRIP_SEGMENT := 1.0
const STRIP_WIDTH := 0.36

## name -> Array[Dictionary] of {mesh: Mesh, xform: Transform3D}
static var _parts: Dictionary = {}
static var _loaded: bool = false
static var _from_kit: bool = false


static func uses_kit() -> bool:
	_load()
	return _from_kit


static func parts(name: String) -> Array:
	_load()
	return _parts.get(name, [])


## Mesh-only copy of a prop (no collider).
static func visual(name: String) -> Node3D:
	var n := Node3D.new()
	n.name = name
	for p: Dictionary in parts(name):
		var mi := MeshInstance3D.new()
		mi.mesh = p["mesh"]
		mi.transform = p["xform"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 420.0
		n.add_child(mi)
	return n


static func barrier() -> RigidBody3D:
	var shape := BoxShape3D.new()
	shape.size = BARRIER_SIZE
	return _body("Barrier", shape, BARRIER_SIZE.y * 0.5, 34.0)


static func cone() -> RigidBody3D:
	var shape := CylinderShape3D.new()
	shape.radius = 0.19
	shape.height = CONE_HEIGHT
	return _body("Cone", shape, CONE_HEIGHT * 0.5, 2.6)


static func sign() -> RigidBody3D:
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.9, 1.2, 0.55)
	return _body("Sign", shape, 0.6, 9.0)


## A spike strip `length` metres long, lying along local X with its centre at the origin (visual only: the spikes
## themselves are a geometric test in police_spikes.gd).
static func strip(length: float) -> Node3D:
	var root := Node3D.new()
	root.name = "SpikeStrip"
	var count := maxi(int(round(length / STRIP_SEGMENT)), 1)
	var scale := length / (float(count) * STRIP_SEGMENT)
	for p: Dictionary in parts("SpikeStrip"):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = p["mesh"]
		mm.instance_count = count
		for k in count:
			var x := (float(k) - float(count - 1) * 0.5) * STRIP_SEGMENT * scale
			var t: Transform3D = p["xform"]
			t = Transform3D(Basis.from_scale(Vector3(scale, 1.0, 1.0)), Vector3(x, 0.0, 0.0)) * t
			mm.set_instance_transform(k, t)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 260.0
		root.add_child(mmi)
	return root


static func _body(name: String, shape: Shape3D, centre_y: float, mass: float) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.name = name
	b.mass = mass
	b.collision_layer = PROP_LAYER
	b.collision_mask = PROP_MASK
	b.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	b.center_of_mass = Vector3(0.0, centre_y * 0.6, 0.0)
	b.angular_damp = 0.6
	b.linear_damp = 0.15
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.05
	b.physics_material_override = pm
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(0.0, centre_y, 0.0)
	b.add_child(cs)
	b.add_child(visual(name))
	b.set_meta(&"police_prop", true)
	return b


# ------------------------------------------------------------------ meshes

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if ResourceLoader.exists(KIT):
		var ps := load(KIT) as PackedScene
		if ps != null:
			var root := ps.instantiate()
			for n in NAMES:
				var node := root.find_child(n, true, false) as Node3D
				if node == null:
					continue
				var out: Array[Dictionary] = []
				_collect(node, Transform3D(node.transform.basis, Vector3.ZERO), out)
				if not out.is_empty():
					_parts[n] = out
			root.free()
	_from_kit = _parts.size() == NAMES.size()
	for n in NAMES:
		if not _parts.has(n):
			_parts[n] = _stand_in(n)


static func _collect(node: Node, xf: Transform3D, out: Array[Dictionary]) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append({"mesh": (node as MeshInstance3D).mesh, "xform": xf})
	for c in node.get_children():
		if c is Node3D:
			_collect(c, xf * (c as Node3D).transform, out)


static func _mat(color: Color, rough := 0.7, emission := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


static func _box(size: Vector3, pos: Vector3, mat: Material, rot := Basis.IDENTITY) -> Dictionary:
	var m := BoxMesh.new()
	m.size = size
	m.material = mat
	return {"mesh": m, "xform": Transform3D(rot, pos)}


## Red and white diagonal stripes (barrier boards).
static func _stripes() -> StandardMaterial3D:
	var img := Image.create(64, 16, false, Image.FORMAT_RGB8)
	for y in 16:
		for x in 64:
			var red := posmod(x + y, 16) < 8
			img.set_pixel(x, y, Color(0.78, 0.1, 0.08) if red else Color(0.92, 0.92, 0.9))
	var m := _mat(Color.WHITE, 0.6)
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_scale = Vector3(3.0, 1.0, 1.0)
	return m


static func _stand_in(name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match name:
		"Barrier":
			var st := _stripes()
			var steel := _mat(Color(0.32, 0.33, 0.35), 0.5)
			out.append(_box(Vector3(2.4, 0.26, 0.05), Vector3(0.0, 0.84, 0.0), st))
			out.append(_box(Vector3(2.4, 0.2, 0.05), Vector3(0.0, 0.46, 0.0), st))
			for sx: float in [-1.0, 1.0]:
				out.append(_box(Vector3(0.06, 1.0, 0.06), Vector3(sx * 1.05, 0.5, 0.0), steel))
				out.append(_box(Vector3(0.08, 0.05, 0.5), Vector3(sx * 1.05, 0.025, 0.0), steel))
		"Cone":
			var orange := _mat(Color(0.95, 0.38, 0.05), 0.55)
			var c := CylinderMesh.new()
			c.top_radius = 0.035
			c.bottom_radius = 0.15
			c.height = CONE_HEIGHT - 0.04
			c.radial_segments = 10
			c.rings = 1
			c.material = orange
			out.append({"mesh": c, "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, CONE_HEIGHT * 0.5 + 0.02, 0.0))})
			var band := CylinderMesh.new()
			band.top_radius = 0.075
			band.bottom_radius = 0.1
			band.height = 0.12
			band.radial_segments = 10
			band.rings = 1
			band.material = _mat(Color(0.94, 0.94, 0.92), 0.4)
			out.append({"mesh": band, "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.4, 0.0))})
			out.append(_box(Vector3(0.38, 0.035, 0.38), Vector3(0.0, 0.018, 0.0), _mat(Color(0.08, 0.08, 0.08), 0.8)))
		"SpikeStrip":
			var dark := _mat(Color(0.06, 0.06, 0.065), 0.75)
			var metal := _mat(Color(0.72, 0.74, 0.78), 0.3)
			metal.metallic = 0.9
			out.append(_box(Vector3(STRIP_SEGMENT, 0.025, STRIP_WIDTH), Vector3(0.0, 0.0125, 0.0), dark))
			for k in 5:
				var pr := PrismMesh.new()
				pr.size = Vector3(0.05, 0.07, 0.05)
				pr.material = metal
				var x := (float(k) - 2.0) * 0.2
				var z := 0.08 if k % 2 == 0 else -0.08
				out.append({"mesh": pr, "xform": Transform3D(Basis.IDENTITY, Vector3(x, 0.06, z))})
		"Sign":
			var steel2 := _mat(Color(0.3, 0.31, 0.33), 0.5)
			out.append(_box(Vector3(0.9, 0.62, 0.03), Vector3(0.0, 0.86, 0.0), _mat(Color(0.86, 0.1, 0.08), 0.5),
				Basis(Vector3.RIGHT, deg_to_rad(-12.0))))
			out.append(_box(Vector3(0.66, 0.12, 0.035), Vector3(0.0, 0.86, 0.004), _mat(Color(0.95, 0.95, 0.93), 0.5),
				Basis(Vector3.RIGHT, deg_to_rad(-12.0))))
			for sx2: float in [-1.0, 1.0]:
				out.append(_box(Vector3(0.04, 1.1, 0.04), Vector3(sx2 * 0.36, 0.55, 0.12), steel2, Basis(Vector3.RIGHT, deg_to_rad(-12.0))))
				out.append(_box(Vector3(0.04, 1.1, 0.04), Vector3(sx2 * 0.36, 0.55, -0.18), steel2, Basis(Vector3.RIGHT, deg_to_rad(16.0))))
	return out
