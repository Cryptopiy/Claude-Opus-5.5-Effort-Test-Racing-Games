extends RefCounted
## Shared materials for dressing, settlements and placeholder props. A handful of ShaderMaterials
## shared by everything keeps state changes low; global look parameters (wind, wetness, snow, night)
## are pushed to all of them through set_param().

const FOLIAGE_SHADER := "res://assets/shaders/foliage.gdshader"
const GRASS_SHADER := "res://assets/shaders/grass.gdshader"
const CARDS_SHADER := "res://assets/shaders/foliage_cards.gdshader"
const PbrLibrary := preload("res://scripts/world/pbr_library.gd")
const BUILDING_SHADER := "res://assets/shaders/building_props.gdshader"
const ROCK_SHADER := "res://assets/shaders/rock.gdshader"
const RETRO_SHADER := "res://assets/shaders/retro_sign.gdshader"
const FACADE_SHADER := "res://assets/shaders/building_facade.gdshader"
const GLASS_SHADER := "res://assets/shaders/window_glass.gdshader"

static var _foliage: ShaderMaterial
static var _foliage_2s: Shader
static var _grass: ShaderMaterial
static var _solid: ShaderMaterial
static var _rocks: Dictionary = {}
static var _retro_by_name: Dictionary = {}
static var _facades: Dictionary = {}
static var _glass: ShaderMaterial
## Retroreflective materials (signs, reflectors): the environment controller feeds them the beam.
static var retro: Array[ShaderMaterial] = []
static var _all: Array[ShaderMaterial] = []
static var _params: Dictionary = {}


static func _register(m: ShaderMaterial) -> ShaderMaterial:
	_all.append(m)
	for k: StringName in _params:
		_apply(m, k, _params[k])
	return m


static func _apply(m: ShaderMaterial, key: StringName, value: Variant) -> void:
	if m.shader == null:
		return
	for u: Dictionary in m.shader.get_shader_uniform_list():
		if StringName(u["name"]) == key:
			m.set_shader_parameter(key, value)
			return


static func foliage() -> ShaderMaterial:
	if _foliage == null:
		_foliage = ShaderMaterial.new()
		_foliage.shader = load(FOLIAGE_SHADER)
		_register(_foliage)
	return _foliage


static func grass() -> ShaderMaterial:
	if _grass == null:
		_grass = ShaderMaterial.new()
		_grass.shader = load(GRASS_SHADER)
		_grass.set_shader_parameter("ground_grass", PbrLibrary.mean("grass"))
		_grass.set_shader_parameter("ground_sand", PbrLibrary.mean("sand"))
		_register(_grass)
	return _grass


static func solid() -> ShaderMaterial:
	if _solid == null:
		_solid = ShaderMaterial.new()
		_solid.shader = load(BUILDING_SHADER)
		_register(_solid)
	return _solid


## Wind-enabled replacement for a kit (Blender) vegetation material. Keeps albedo colour/texture.
static func foliage_from(src: Material, leaf: bool) -> ShaderMaterial:
	if _foliage_2s == null:
		var base: Shader = load(FOLIAGE_SHADER)
		_foliage_2s = Shader.new()
		_foliage_2s.code = base.code.replace("cull_back", "cull_disabled")
	var m := ShaderMaterial.new()
	m.shader = _foliage_2s
	m.set_shader_parameter("leaf_override", 1.0 if leaf else 0.0)
	var sm := src as BaseMaterial3D
	if sm != null:
		m.set_shader_parameter("albedo", sm.albedo_color)
		if sm.albedo_texture != null:
			m.set_shader_parameter("albedo_tex", sm.albedo_texture)
			m.set_shader_parameter("use_texture", true)
	return _register(m)


## Distance LOD of a dressing mesh (foliage.gdshader `lod_range`) on each surface material; a material shared
## with other props (the placeholder foliage material) is replaced by a mesh-private copy first.
## lod = (mode, band start, band end): 1 = drawn up to the band, 2 = drawn from the band on, 0 = always.
static func set_mesh_lod(m: Mesh, lod: Vector3) -> void:
	if lod.x > 1.5:
		set_mesh_lod_range(m, Vector4(lod.y, lod.z, 1.0e9, 1.0e9))
	elif lod.x > 0.5:
		set_mesh_lod_range(m, Vector4(-1.0, -1.0, lod.y, lod.z))
	else:
		set_mesh_lod_range(m, Vector4(-1.0, -1.0, 1.0e9, 1.0e9))


## Drawn while the instance distance lies in [range.xy band, range.zw band) (see foliage.gdshader).
static func set_mesh_lod_range(m: Mesh, lod_range: Vector4) -> void:
	set_mesh_param(m, &"lod_range", lod_range, true)


## A copy of a dressing material that still follows the global parameters (wind, wetness, snow).
static func own_copy(m: ShaderMaterial) -> ShaderMaterial:
	return _register(m.duplicate() as ShaderMaterial)


## Sets a shader parameter on every surface material of a mesh (`private`: un-share the common foliage material).
static func set_mesh_param(m: Mesh, key: StringName, value: Variant, private := false) -> void:
	if m == null:
		return
	var am := m as ArrayMesh
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i) as ShaderMaterial
		if mat == null:
			continue
		if private and mat == _foliage and am != null:
			mat = _register(mat.duplicate() as ShaderMaterial)
			am.surface_set_material(i, mat)
		mat.set_shader_parameter(key, value)


## Leaf-card material of the near level of a prop (foliage_cards.gdshader): `kind` = atlas ("broad" / "needle"),
## `leaf` = linear leaf colour of the prop (the atlas is normalised by its mean so the cards match the shell).
static func cards(kind: String, leaf: Color) -> ShaderMaterial:
	var set_name := "leaves_" + kind
	var m := ShaderMaterial.new()
	m.shader = load(CARDS_SHADER)
	m.set_shader_parameter("atlas", load(PbrLibrary.DIR + set_name + "_leaf.png"))
	var mean := PbrLibrary.mean(set_name)
	m.set_shader_parameter("leaf_gain", Vector3(leaf.r / mean.x, leaf.g / mean.y, leaf.b / mean.z))
	return _register(m)


## Stone material for a kit rock surface (rock.gdshader): the PBR set `set_name` tinted to the kit material's
## colour; one shared material per kit material.
static func rock_from(src: Material, set_name: String) -> ShaderMaterial:
	var key := "%s|%s" % [src.resource_name if src != null else "", set_name]
	if _rocks.has(key):
		return _rocks[key]
	var m := ShaderMaterial.new()
	m.shader = load(ROCK_SHADER)
	PbrLibrary.bind(m, "s", set_name)
	var sm := src as BaseMaterial3D
	if sm != null:
		m.set_shader_parameter("albedo", sm.albedo_color)
		m.set_shader_parameter("use_vertex_color", sm.vertex_color_use_as_albedo)
	if set_name == "sandstone":
		m.set_shader_parameter("lichen", Color(0.78, 0.62, 0.44))
		m.set_shader_parameter("lichen_amount", 0.25)
	_rocks[key] = m
	return _register(m)


## Kit building surface -> PBR set (building_facade.gdshader). Materials not listed keep their kit material
## (paint, trim, metal, lights, glass is handled by glass_from).
const FACADE_SETS := {
	"BK_Plaster": "plaster", "BK_Render_White": "stucco", "BK_Adobe": "stucco", "BK_Stone_Light": "stone_block",
	"BK_Stone": "stone_wall", "BK_Brick": "brick", "BK_Concrete": "concrete", "BK_Roof_Tile": "roof_tile",
	"BK_Roof_Slate": "roof_slate", "BK_Roof_Shingle": "roof_slate", "BK_Roof_Metal": "metal_corrugated",
	"BK_Wood": "wood_planks", "BK_Timber_Chalet": "wood_planks", "BK_Barn_Red": "wood_planks",
	"BK_Falu_Red": "wood_planks", "BK_Deck_Wood": "wood_planks", "BK_Metal_Rust": "metal_rust",
}


## PBR set name for a kit material name ("" = keep the kit material). Longest matching prefix wins.
static func facade_set(mat_name: String) -> String:
	var best := ""
	var best_len := 0
	for k: String in FACADE_SETS:
		if mat_name.begins_with(k) and k.length() > best_len:
			best = FACADE_SETS[k]
			best_len = k.length()
	return best


## Facade material for a kit building surface; one shared material per kit material.
static func facade_from(src: Material, set_name: String) -> ShaderMaterial:
	var key := "%s|%s" % [src.resource_name if src != null else "", set_name]
	if _facades.has(key):
		return _facades[key]
	var m := ShaderMaterial.new()
	m.shader = load(FACADE_SHADER)
	PbrLibrary.bind(m, "s", set_name)
	var sm := src as BaseMaterial3D
	if sm != null:
		m.set_shader_parameter("albedo", sm.albedo_color)
		m.set_shader_parameter("roughness", sm.roughness)
		m.set_shader_parameter("metallic", sm.metallic)
		m.set_shader_parameter("use_vertex_color", sm.vertex_color_use_as_albedo)
	var roofish := set_name.begins_with("roof") or set_name.begins_with("metal")
	m.set_shader_parameter("grime", 0.0 if roofish else 1.0)
	_facades[key] = m
	return _register(m)


## Window glass of the building kit (window_glass.gdshader): reflective by day, rooms lit per floor at night.
static func glass_from(src: Material) -> ShaderMaterial:
	if _glass != null:
		return _glass
	_glass = ShaderMaterial.new()
	_glass.shader = load(GLASS_SHADER)
	var sm := src as BaseMaterial3D
	if sm != null:
		_glass.set_shader_parameter("albedo", sm.albedo_color)
		if sm.emission_enabled:
			_glass.set_shader_parameter("glow", sm.emission)
	return _register(_glass)


## Retroreflective version of a kit sign face / reflector material (retro_sign.gdshader). Kept in `retro`,
## which the environment controller updates every frame with the player's beam.
static func retro_from(src: Material, gain: float) -> ShaderMaterial:
	var key := src.resource_name if src != null else ""
	if _retro_by_name.has(key):
		return _retro_by_name[key]
	var m := ShaderMaterial.new()
	m.shader = load(RETRO_SHADER)
	var sm := src as BaseMaterial3D
	if sm != null:
		m.set_shader_parameter("albedo", sm.albedo_color)
		m.set_shader_parameter("roughness", sm.roughness)
		m.set_shader_parameter("metallic", sm.metallic)
		if sm.emission_enabled:
			m.set_shader_parameter("emission", sm.emission)
			m.set_shader_parameter("emission_energy", sm.emission_energy_multiplier)
	m.set_shader_parameter("retro_gain", gain)
	_retro_by_name[key] = m
	retro.append(m)
	return _register(m)


static func get_param(key: StringName, default: Variant = null) -> Variant:
	return _params.get(key, default)


static func set_param(key: StringName, value: Variant) -> void:
	if _params.get(key) == value:
		return
	_params[key] = value
	for m in _all:
		_apply(m, key, value)
