extends Node3D
## Red-blue light bar of one police car (child "PoliceLights" of its CarController).
## The bar and the grille strobes are emissive materials of the model (materials named LightbarRed / LightbarBlue /
## StrobeRed / StrobeBlue, see docs/ASSET_CONVENTIONS.md); a model without them gets a small code-built bar.
## Emission flashes on every car; a real light (one OmniLight3D that alternates red and blue) is only switched on
## for the few cars nearest to the camera, chosen by the PoliceManager within the lamp budget.

const RED := Color(1.0, 0.06, 0.04)
const BLUE := Color(0.05, 0.22, 1.0)
const RATE := 1.9
const GLOW := 9.0
const LIGHT_ENERGY := 5.5
const LIGHT_RANGE := 16.0

var active: bool = false
## Set by the manager: this car carries one of the real lights.
var real_light: bool = false
var _red: Array[StandardMaterial3D] = []
var _blue: Array[StandardMaterial3D] = []
var _light: OmniLight3D
var _t: float = 0.0
var _last_r: float = -1.0
var _last_b: float = -1.0
var _roof: Vector3 = Vector3(0.0, 1.5, 0.0)


func setup(car: CarController) -> void:
	_t = float(car.get_instance_id() % 97) * 0.13
	var vis := car.get_node_or_null(^"Visual") as Node3D
	var model: Node3D = null
	if vis != null:
		model = vis.get_node_or_null(^"Model") as Node3D
	if model != null:
		_collect(model)
	var size := car.data.body_size if car.data != null else Vector3(1.9, 1.45, 4.7)
	_roof = Vector3(0.0, size.y + 0.2, 0.0)
	if vis is CarVisuals:
		var sockets: Dictionary = (vis as CarVisuals).sockets
		if sockets.has("Socket_LightbarL") and sockets.has("Socket_LightbarR"):
			_roof = ((sockets["Socket_LightbarL"] as Transform3D).origin + (sockets["Socket_LightbarR"] as Transform3D).origin) * 0.5
	if _red.is_empty() and _blue.is_empty():
		_build_bar(size)
	_apply(0.0, 0.0)


func _collect(model: Node3D) -> void:
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i)
			if mat == null:
				continue
			var mname := mat.resource_name
			var red := mname.begins_with("LightbarRed") or mname.begins_with("StrobeRed")
			var blue := mname.begins_with("LightbarBlue") or mname.begins_with("StrobeBlue")
			if not (red or blue):
				continue
			var m := _lamp_material(RED if red else BLUE)
			mi.set_surface_override_material(i, m)
			if red:
				_red.append(m)
			else:
				_blue.append(m)


static func _lamp_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c.darkened(0.55)
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 0.0
	return m


## Stand-in bar for a model that has none: a dark base with a red (left) and a blue (right) lens.
func _build_bar(size: Vector3) -> void:
	var w := size.x * 0.62
	var y := size.y + 0.07
	var z := -size.z * 0.02
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w + 0.06, 0.05, 0.3)
	base.mesh = bm
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.03, 0.035)
	dark.roughness = 0.5
	base.material_override = dark
	base.position = Vector3(0.0, y, z)
	add_child(base)
	for side in 2:
		var lens := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(w * 0.46, 0.1, 0.26)
		lens.mesh = lm
		var m := _lamp_material(RED if side == 0 else BLUE)
		lens.material_override = m
		lens.position = Vector3((-0.25 if side == 0 else 0.25) * w, y + 0.07, z)
		add_child(lens)
		if side == 0:
			_red.append(m)
		else:
			_blue.append(m)
	_roof = Vector3(0.0, y + 0.3, z)


func _process(delta: float) -> void:
	if not active:
		if _last_r != 0.0 or _last_b != 0.0:
			_apply(0.0, 0.0)
		if _light != null and _light.visible:
			_light.visible = false
		return
	_t += delta
	# Left and right halves alternate; each half gives a quick double flash.
	var ph := fposmod(_t * RATE, 1.0)
	var sub := fposmod(ph * 2.0, 1.0)
	var blink := 1.0 if (sub < 0.22 or (sub > 0.36 and sub < 0.58)) else 0.0
	var r := blink if ph < 0.5 else 0.0
	var b := blink if ph >= 0.5 else 0.0
	_apply(r, b)
	if real_light:
		if _light == null:
			_light = OmniLight3D.new()
			_light.name = "BarLight"
			_light.omni_range = LIGHT_RANGE
			_light.omni_attenuation = 1.4
			_light.shadow_enabled = false
			_light.light_specular = 0.6
			_light.position = _roof + Vector3(0.0, 0.25, 0.0)
			add_child(_light)
		_light.visible = true
		_light.light_color = RED if ph < 0.5 else BLUE
		_light.light_energy = LIGHT_ENERGY * (0.25 + 0.75 * blink)
	elif _light != null and _light.visible:
		_light.visible = false


func _apply(r: float, b: float) -> void:
	if r != _last_r:
		_last_r = r
		for m in _red:
			m.emission_energy_multiplier = r * GLOW
	if b != _last_b:
		_last_b = b
		for m in _blue:
			m.emission_energy_multiplier = b * GLOW
