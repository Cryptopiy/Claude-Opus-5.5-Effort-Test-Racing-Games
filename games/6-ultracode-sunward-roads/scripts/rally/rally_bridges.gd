extends RefCounted
## Timber bridges of the rally roads (road flag WorldGen FLAG_TIMBER = 32 over a bridge run): a plank deck on
## log stringers, trestles of paired posts down to the stream bed, and log rails on short posts. Built through
## RoadBuilder._push (committed on the main thread a piece at a time). The deck collides as a smooth slab
## (surface "planks"); the rails are barriers (car bodies only).

const PLANK := 0.42          # plank pitch along the deck (m)
const DECK_T := 0.14         # plank thickness
const TRESTLE_EVERY := 6.0   # m between trestles
const RAIL_H := 0.85
const PbrLibrary := preload("res://scripts/world/pbr_library.gd")

static var _mat: StandardMaterial3D


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.albedo_texture = PbrLibrary.albedo("wood_planks")
		_mat.uv1_triplanar = true
		_mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.88
	return _mat


## Deck over samples a..b (inclusive, the flagged run) plus one sample either side to meet the road.
static func build(rb: Node, data: WorldData, r: RoadNetwork.Road, a: int, b: int) -> void:
	var n := r.count()
	var i0 := maxi(a - 1, 0)
	var i1 := mini(b + 1, n - 1)
	var s0 := i0 * r.ds
	var s1 := i1 * r.ds
	var hw := r.width * 0.5 + 0.35
	var origin := r.pos[i0]
	origin.y = 0.0
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	var faces := PackedVector3Array()
	var rails := PackedVector3Array()
	var rnorms := PackedVector3Array()
	var rcolors := PackedColorArray()
	var ridx := PackedInt32Array()
	var rfaces := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(r.id) + a
	# Planks: boxes across the deck, slightly irregular in tone and height.
	var s := s0
	while s < s1:
		var p := r.point_at(s)
		var t := r.flat_tangent_at(s)
		var rt := Vector3(-t.z, 0.0, t.x)
		var len := PLANK * 0.92
		var jitter := rng.randf_range(-0.012, 0.012)
		var tone := rng.randf_range(0.72, 1.0)
		var col := Color(0.55 * tone, 0.43 * tone, 0.3 * tone)
		var c := p - origin + Vector3(0, -DECK_T * 0.5 + jitter, 0)
		_box(verts, norms, colors, idx, c, rt * hw, t * len * 0.5, Vector3(0, DECK_T * 0.5, 0), col)
		s += PLANK
	# Collision slab: the top of the deck as one surface following the profile.
	var k := i0
	while k < i1:
		var pa := r.pos[k] - origin
		var pb := r.pos[k + 1] - origin
		var ta := r.flat_tangent_at(k * r.ds)
		var tb := r.flat_tangent_at((k + 1) * r.ds)
		var ra := Vector3(-ta.z, 0.0, ta.x) * hw
		var rbv := Vector3(-tb.z, 0.0, tb.x) * hw
		faces.append_array([pa - ra, pb - rbv, pa + ra, pa + ra, pb - rbv, pb + rbv])
		k += 1
	# Stringers: three logs under the deck.
	for off: float in [-hw * 0.7, 0.0, hw * 0.7]:
		var prev := Vector3.ZERO
		for j in range(i0, i1 + 1):
			var tj := r.flat_tangent_at(j * r.ds)
			var q := r.pos[j] - origin + Vector3(-tj.z, 0.0, tj.x) * off + Vector3(0, -DECK_T - 0.16, 0)
			if j > i0:
				RoadBuilder._tube(verts, norms, colors, idx, prev, q, 0.16, Color(0.36, 0.28, 0.2))
			prev = q
	# Trestles: paired posts down into the bed with a cap beam, every TRESTLE_EVERY m inside the span.
	var span_len := s1 - s0
	var nt := maxi(int(span_len / TRESTLE_EVERY) - 1, 1)
	for ti in nt:
		var st := s0 + span_len * float(ti + 1) / float(nt + 1)
		var p2 := r.point_at(st)
		var t2 := r.flat_tangent_at(st)
		var rt2 := Vector3(-t2.z, 0.0, t2.x)
		var top := p2.y - DECK_T - 0.3
		var cap_a := p2 - origin + rt2 * (hw + 0.2)
		var cap_b := p2 - origin - rt2 * (hw + 0.2)
		cap_a.y = top
		cap_b.y = top
		RoadBuilder._tube(verts, norms, colors, idx, cap_a, cap_b, 0.17, Color(0.33, 0.26, 0.19))
		for side: float in [-1.0, 1.0]:
			var foot := p2 + rt2 * side * (hw - 0.3)
			var gy := data.height_at(foot.x, foot.z) - 0.6
			var ptop := foot - origin
			ptop.y = top
			var pbot := foot - origin
			pbot.y = minf(gy, top - 0.5)
			RoadBuilder._tube(verts, norms, colors, idx, pbot, ptop, 0.15, Color(0.3, 0.24, 0.17))
	# Rails: log rails on posts every 2 samples, on both sides, solid for car bodies. The end posts flare out and
	# down so a car arriving off line glances along the rail onto the deck instead of hitting a blunt end.
	for side2: float in [-1.0, 1.0]:
		var prev_top := Vector3.ZERO
		for j2 in range(i0, i1 + 1):
			var tj2 := r.flat_tangent_at(j2 * r.ds)
			var rt3 := Vector3(-tj2.z, 0.0, tj2.x)
			var flare := 1.0 if j2 == i0 or j2 == i1 else 0.0
			var base := r.pos[j2] - origin + rt3 * side2 * (hw - 0.12 + flare * 0.9)
			var top2 := base + Vector3(0, RAIL_H - flare * 0.35, 0)
			if (j2 - i0) % 2 == 0 or j2 == i1:
				RoadBuilder._tube(rails, rnorms, rcolors, ridx, base + Vector3(0, -0.1, 0), top2 + Vector3(0, 0.08, 0), 0.09, Color(0.34, 0.27, 0.2), true)
			if j2 > i0:
				RoadBuilder._tube(rails, rnorms, rcolors, ridx, prev_top, top2, 0.085, Color(0.42, 0.33, 0.24))
				# collision: a thin wall from the deck to the rail top
				var bp := prev_top - Vector3(0, RAIL_H, 0)
				var bq := top2 - Vector3(0, RAIL_H, 0)
				rfaces.append_array([bp, prev_top, bq, bq, prev_top, top2])
			prev_top = top2
	rb.call("_push", {"kind": "timber", "arrays": _arrays(verts, norms, colors, idx), "origin": origin, "faces": faces, "surface": &"planks",
		"road_id": r.id, "material": material()})
	rb.call("_push", {"kind": "timber", "arrays": _arrays(rails, rnorms, rcolors, ridx), "origin": origin, "faces": rfaces, "surface": &"planks",
		"backface": true, "barrier": true, "material": material()})


static func _arrays(verts: PackedVector3Array, norms: PackedVector3Array, colors: PackedColorArray, idx: PackedInt32Array) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


## Box centred at c with half-axes ax, az, ay (any orientation), flat-shaded.
static func _box(verts: PackedVector3Array, norms: PackedVector3Array, colors: PackedColorArray, idx: PackedInt32Array,
		c: Vector3, ax: Vector3, az: Vector3, ay: Vector3, col: Color) -> void:
	var dirs := [[ay, ax, az], [-ay, az, ax], [ax, ay, az], [-ax, az, ay], [az, ax, ay], [-az, ay, ax]]
	for d: Array in dirs:
		var nrm: Vector3 = d[0]
		var u: Vector3 = d[1]
		var v: Vector3 = d[2]
		var fc: Vector3 = c + nrm
		var b := verts.size()
		verts.append_array([fc - u - v, fc + u - v, fc + u + v, fc - u + v])
		var nn := nrm.normalized()
		norms.append_array([nn, nn, nn, nn])
		colors.append_array([col, col, col, col])
		# Winding: front faces clockwise seen from outside.
		if u.cross(v).dot(nrm) > 0.0:
			idx.append_array([b, b + 2, b + 1, b, b + 3, b + 2])
		else:
			idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
