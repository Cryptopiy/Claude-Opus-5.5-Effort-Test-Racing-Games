extends RefCounted
## Procedural PBR texture sets (tools/make_pbr_library.py -> assets/textures/pbr, see docs/ASSET_CONVENTIONS.md).
## <name>_a.png: sRGB albedo + height in alpha. <name>_n.png: normal x, y in RG, roughness in B, AO in A.
## library.json: tile size in metres, mean linear albedo and mean roughness of every set.

const DIR := "res://assets/textures/pbr/"

static var _meta: Dictionary = {}


static func meta(set_name: String) -> Dictionary:
	if _meta.is_empty():
		var f := FileAccess.open(DIR + "library.json", FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_meta = parsed
		if _meta.is_empty():
			push_error("PBR library metadata missing: " + DIR + "library.json")
			_meta = {"_": {}}
	return _meta.get(set_name, {})


static func albedo(set_name: String) -> Texture2D:
	return load(DIR + set_name + "_a.png") as Texture2D


static func normal(set_name: String) -> Texture2D:
	return load(DIR + set_name + "_n.png") as Texture2D


## Mean linear albedo of the set (tint = wanted colour / mean keeps an authored palette).
static func mean(set_name: String) -> Vector3:
	var m: Array = meta(set_name).get("mean", [0.5, 0.5, 0.5])
	return Vector3(float(m[0]), float(m[1]), float(m[2]))


static func tile_m(set_name: String) -> float:
	return float(meta(set_name).get("tile_m", 2.0))


static func rough(set_name: String) -> float:
	return float(meta(set_name).get("rough", 0.85))


## Binds a set to a ShaderMaterial that declares `tex_<slot>_a`, `tex_<slot>_n` and `set_<slot>`
## (vec4: 1 / mean.rgb is not needed there, so xyz = mean linear albedo, w = repeats per metre).
static func bind(mat: ShaderMaterial, slot: String, set_name: String) -> void:
	mat.set_shader_parameter("tex_%s_a" % slot, albedo(set_name))
	mat.set_shader_parameter("tex_%s_n" % slot, normal(set_name))
	var m := mean(set_name)
	mat.set_shader_parameter("set_%s" % slot, Vector4(m.x, m.y, m.z, 1.0 / tile_m(set_name)))
