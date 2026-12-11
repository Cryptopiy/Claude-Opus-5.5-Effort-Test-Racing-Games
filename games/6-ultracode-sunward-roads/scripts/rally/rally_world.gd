class_name RallyWorld
extends Node3D
## Murkholm Fen at runtime (built by World after its water): the stream ribbons and pool surfaces at the baked
## levels (murky peat water), and the zone queries (inside, name). The places (service park, sawmill, signs,
## gauges, spectator areas) are the RallyBuilder child; vegetation fen_dressing.gd; events EventPlanner.

const RL := preload("res://scripts/rally/rally_layout.gd")
const RG := preload("res://scripts/rally/rally_gen.gd")
const Builder := preload("res://scripts/rally/rally_builder.gd")
const Ambience := preload("res://scripts/rally/fen_ambience.gd")
const CHUNK := 48                    # stream samples per ribbon mesh (4 m each)

var world: Node3D
var data: WorldData
var gen: RG
var outline := PackedVector2Array()
var box := Rect2()
var water_meshes: Array[MeshInstance3D] = []
## Places and stage furniture (rally_builder.gd), built at the end of the first frame.
var builder: Node3D
## Mist over the water and fireflies at night (fen_ambience.gd).
var ambience: Node3D


func setup(w: Node3D, water_mat: ShaderMaterial) -> void:
	world = w
	data = w.get("data")
	gen = data.gen.rally
	outline = RL.zone_outline()
	box = data.rally_box
	if data.meta.get("rally", {}).is_empty():
		return
	_build_water(water_mat)
	ambience = Ambience.new()
	ambience.name = "Ambience"
	add_child(ambience)
	ambience.call("setup", self)
	builder = Builder.new()
	builder.name = "Places"
	add_child(builder)
	# Deferred: after Settlements cleared the dressing exclusions and before the dressing snapshots them.
	builder.build.call_deferred(w)


## Rain softens the fen (Surfaces.MAP_IDS indices): gravel turns wet first, then mud deepens and dirt turns to mud,
## patch by patch (4 m cells) as the wetness rises; the storm leaves about half the mud deep.
static func soften(id: int, x: float, z: float, wet: float) -> int:
	if wet < 0.35:
		return id
	var h := float(hash(Vector2i(floori(x * 0.25), floori(z * 0.25))) & 0xffff) / 65535.0
	match id:
		3:
			return 11 if wet > 0.35 + 0.3 * h else id
		8:
			return 9 if wet > 0.55 + 0.8 * h else id
		1:
			return 8 if wet > 0.6 + 0.6 * h else id
	return id


## Inside the zone outline (the band around it not included).
func inside(x: float, z: float) -> bool:
	return box.has_point(Vector2(x, z)) and Geometry2D.is_point_in_polygon(Vector2(x, z), outline)


func _murky(base: ShaderMaterial, flow: Vector2) -> ShaderMaterial:
	var m: ShaderMaterial = base.duplicate()
	m.set_shader_parameter("flow", flow)
	m.set_shader_parameter("shallow_color", Color(0.2, 0.19, 0.11))
	m.set_shader_parameter("deep_color", Color(0.05, 0.045, 0.025))
	m.set_shader_parameter("clarity", 0.22)
	m.set_shader_parameter("foam_amount", 0.45)
	return m


func _build_water(base: ShaderMaterial) -> void:
	var stream_mat := _murky(base, Vector2(0.0, 0.11))
	for st: Dictionary in gen.streams:
		var pts: PackedVector2Array = st["pts"]
		var ys: PackedFloat32Array = st["y"]
		var hw: float = st["water_hw"]
		var n := pts.size()
		var k0 := 0
		var along := 0.0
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
				if k > k0:
					along += pts[k].distance_to(pts[k - 1])
				verts.append(p - rt * hw)
				verts.append(p + rt * hw)
				uvs.append(Vector2(0, along))
				uvs.append(Vector2(1, along))
				if k > k0:
					var q := (k - k0) * 2
					idx.append_array([q - 2, q, q - 1, q - 1, q, q + 1])
			water_meshes.append(_mesh_node("Stream_%s_%d" % [st["id"], k0], verts, uvs, idx, stream_mat))
			k0 = k1
	var pool_mat := _murky(base, Vector2(0.003, 0.002))
	for pd: Dictionary in gen.ponds:
		var c: Vector2 = pd["c"]
		var r: float = float(pd["r"]) * 1.15
		var lvl: float = pd["level"]
		var verts2 := PackedVector3Array([Vector3(c.x, lvl, c.y)])
		var uvs2 := PackedVector2Array([Vector2(0.5, 0.5)])
		var idx2 := PackedInt32Array()
		var seg := 40
		for i in seg:
			var a2 := TAU * i / seg
			verts2.append(Vector3(c.x + cos(a2) * r, lvl, c.y + sin(a2) * r))
			uvs2.append(Vector2(0.5 + cos(a2) * 0.5, 0.5 + sin(a2) * 0.5))
			idx2.append_array([0, 1 + i, 1 + (i + 1) % seg])
		water_meshes.append(_mesh_node("Pool_%s" % pd["id"], verts2, uvs2, idx2, pool_mat))


func _mesh_node(nm: String, verts: PackedVector3Array, uvs: PackedVector2Array, idx: PackedInt32Array, mat: Material) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	norms.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 900.0
	add_child(mi)
	return mi
