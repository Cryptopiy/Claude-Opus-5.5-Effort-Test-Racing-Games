extends RefCounted
## Murkholm Fen vegetation, planted by the world dressing (scripts/world/dressing_rules.gd build_chunk) per 128 m
## chunk on the worker threads: dense spruce / birch forest on the dry ground, willow and alder along the water,
## bog birch and snags on the wet ground, standing snags in the pools; reeds on the banks, lily pads on the pools,
## sedge, moss hummocks and ferns underneath, stumps and fallen logs. Inside the zone (rally mask R above a
## dithered threshold) this replaces the generic vegetation; the generic rules stay untouched elsewhere
## (`replaces()` is the filter, so the two never overlap and nothing changes outside the zone).
## Everything is deterministic from the chunk key; thread-safe reads only (the context is immutable).

const RL := preload("res://scripts/rally/rally_layout.gd")
const Nature := preload("res://scripts/world/dressing_nature_meshes.gd")

const TREE_STEP := 4.0           # m, tree grid
const PLANT_STEP := 2.6          # m, undergrowth grid
const TREE_ROAD := 5.5           # m from a road edge (rally roads included) to a trunk
const LOG_ROAD := 4.5            # stumps and fallen logs
const PLANT_ROAD := 2.2          # sedge, ferns, moss, reeds
const RIVER_HW := 14.0           # m, the Wend water edge from its centreline (approximate, see water_near)
const RIVER_NEAR := 30.0         # m, the Wend is only asked within this distance of its centreline

## Per-world immutable snapshot (built on the main thread by make()).
class FenCtx:
	extends RefCounted
	var ok := false
	var data: WorldData
	var gen: Object                   # RallyGen
	var box := Rect2()
	var mask := PackedByteArray()     # rally_mask RGBA8, 2 m
	var mw: int = 0
	var mh: int = 0
	var clear: Array[Vector3] = []    # (x, z, radius): service park, sawmill, the rallycross bowl
	var river_pts := PackedVector2Array()   # the Wend (WorldGen centreline and water levels): the zone borders it
	var river_y := PackedFloat32Array()
	var river_box := Rect2()
	var n_stand := FastNoiseLite.new()
	var n_mix := FastNoiseLite.new()


static func make(data: WorldData) -> FenCtx:
	var f := FenCtx.new()
	if data.rally_mask == null or data.rally_box.size.x <= 0.0 or OS.get_cmdline_user_args().has("--qa-no-fen"):
		return f
	f.ok = true
	f.data = data
	f.gen = data.gen.rally
	f.box = data.rally_box
	f.mask = data.rally_mask.get_data()
	f.mw = data.rally_mask.get_width()
	f.mh = data.rally_mask.get_height()
	f.river_pts = data.gen._river_pts
	f.river_y = data.gen._river_y
	f.river_box = data.gen._river_box.grow(30.0)
	f.clear.append(Vector3(RL.SERVICE_PARK["pos"][0], RL.SERVICE_PARK["pos"][1], float(RL.SERVICE_PARK["radius"]) + 14.0))
	f.clear.append(Vector3(RL.SAWMILL["pos"][0], RL.SAWMILL["pos"][1], float(RL.SAWMILL["radius"]) + 10.0))
	# The rallycross bowl: open ground inside the loop and a spectator ring around it.
	var rx: RoadNetwork.Road = data.network.get_road(RL.RALLYCROSS["road"])
	if rx != null:
		var c := Vector3.ZERO
		for p in rx.pos:
			c += p
		c /= maxf(rx.count(), 1)
		var rad := 0.0
		for p in rx.pos:
			rad = maxf(rad, Vector2(p.x - c.x, p.z - c.z).length())
		f.clear.append(Vector3(c.x, c.z, rad + 22.0))
	f.n_stand.seed = 8801
	f.n_stand.frequency = 1.0 / 70.0
	f.n_stand.fractal_octaves = 2
	f.n_mix.seed = 8802
	f.n_mix.frequency = 1.0 / 140.0
	f.n_mix.fractal_octaves = 2
	return f


## Rally mask at (x, z) (nearest 2 m texel), black outside the box.
static func mask_at(f: FenCtx, x: float, z: float) -> Color:
	if not f.ok or not f.box.has_point(Vector2(x, z)):
		return Color(0, 0, 0, 0)
	var i := clampi(int(round((x - f.box.position.x) * 0.5)), 0, f.mw - 1)
	var j := clampi(int(round((z - f.box.position.y) * 0.5)), 0, f.mh - 1)
	var o := (j * f.mw + i) * 4
	return Color(f.mask[o] / 255.0, f.mask[o + 1] / 255.0, f.mask[o + 2] / 255.0, f.mask[o + 3] / 255.0)


## Dithered hand-over threshold of the zone edge (8 m cells), shared by the filter and the planting.
static func _edge_thr(x: float, z: float) -> float:
	var hcell := hash(Vector2i(floori(x / 8.0), floori(z / 8.0))) & 0xffff
	return 0.2 + 0.45 * float(hcell) / 65535.0


## True where the fen vegetation owns the ground (the generic rules drop their props there).
static func replaces(f: FenCtx, x: float, z: float) -> bool:
	if not f.ok or not f.box.has_point(Vector2(x, z)):
		return false
	return mask_at(f, x, z).r > _edge_thr(x, z)


static func touches(f: FenCtx, org: Vector3, size: float) -> bool:
	return f.ok and f.box.intersects(Rect2(org.x, org.z, size, size))


## Water near (x, z): Vector3(signed distance to the water edge (negative = in the water), level, kind 1 stream /
## 2 pool / 3 the Wend / 0 none). The Wend edge is approximate (RIVER_HW from the centreline), but ground under its
## level always counts as in the water, so nothing of the fen is planted in the river.
static func water_near(f: FenCtx, x: float, z: float) -> Vector3:
	var best := Vector3(INF, 0.0, 0.0)
	var sf: Vector3 = f.gen.stream_field(x, z)
	if sf.z >= 0.0:
		var st: Dictionary = f.gen.streams[int(sf.z)]
		best = Vector3(sf.x - float(st.get("water_hw", 0.0)), sf.y, 1.0)
	for pd: Dictionary in f.gen.ponds:
		var c: Vector2 = pd["c"]
		var d := Vector2(x, z).distance_to(c) - float(pd["r"]) * 1.1
		if d < best.x:
			best = Vector3(d, float(pd["level"]), 2.0)
	if f.river_box.has_point(Vector2(x, z)):
		var rq := WorldGen.polyline_query(Vector2(x, z), f.river_pts, f.river_y)
		if rq.x < RIVER_NEAR:
			var d := rq.x - RIVER_HW
			if f.data.height_at(x, z) < rq.y + 0.05:
				d = minf(d, -0.1)
			if d < best.x:
				best = Vector3(d, rq.y, 3.0)
	return best


static func _cleared(f: FenCtx, x: float, z: float, extra: float) -> bool:
	for c in f.clear:
		var r := c.z + extra
		if (x - c.x) * (x - c.x) + (z - c.y) * (z - c.y) < r * r:
			return true
	return false


static func _road_dist(d: WorldData, x: float, z: float) -> float:
	var n := d.map_n
	var fx := clampf((x + d.half) / 4.0, 0.0, n - 1.001)
	var fz := clampf((z + d.half) / 4.0, 0.0, n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var k := j * n + i
	var m := d.road_dist
	var a: int = m[k]
	var b: int = m[k + 1]
	var c: int = m[k + n]
	var e: int = m[k + n + 1]
	if a == 255 or b == 255 or c == 255 or e == 255:
		return float(mini(mini(a, b), mini(c, e)))
	return lerpf(lerpf(a, b, fx - i), lerpf(c, e, fx - i), fz - j)


## Plants the chunk (org = chunk corner). `out` is a dressing_rules Out; `ex` the settlement exclusions.
static func build(f: FenCtx, out: Variant, org: Vector3, size: float, key: Vector2i, density: float, ex: Array[Vector4]) -> void:
	if not touches(f, org, size):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, 41)) & 0x7fffffff
	_trees(f, out, org, size, rng, density, ex)
	rng.seed = hash(Vector3i(key.x, key.y, 42)) & 0x7fffffff
	_plants(f, out, org, size, rng, density, ex)


static func _excluded(ex: Array[Vector4], x: float, z: float, trees: bool) -> bool:
	for e in ex:
		var r := e.w if trees else e.z
		if (x - e.x) * (x - e.x) + (z - e.y) * (z - e.y) < r * r:
			return true
	return false


static func _trees(f: FenCtx, out: Variant, org: Vector3, size: float, rng: RandomNumberGenerator, density: float, ex: Array[Vector4]) -> void:
	var d := f.data
	var n := int(size / TREE_STEP)
	for gj in n:
		for gi in n:
			var x := org.x + (gi + rng.randf()) * TREE_STEP
			var z := org.z + (gj + rng.randf()) * TREE_STEP
			var roll := rng.randf()
			var pick := rng.randf()
			var sroll := rng.randf()
			if not replaces(f, x, z):
				continue
			var h := d.height_at(x, z)
			var wn := water_near(f, x, z)
			var m := mask_at(f, x, z)
			var name := ""
			var scale := 1.0
			var lean := 0.0
			if wn.x < 0.0 or h < wn.y + 0.05:
				# in the water: a few drowned snags in the pools, nothing in the streams
				if wn.z == 2.0 and wn.y - h < 1.4 and roll < 0.045 * density:
					name = "Tree_Snag"
					scale = rng.randf_range(0.7, 1.05)
					lean = rng.randf_range(0.02, 0.16)
				else:
					continue
			else:
				var slope := 1.0 - d.normal_at(x, z).y
				if slope > 0.55:
					continue
				var stand := f.n_stand.get_noise_2d(x, z)
				var mix := f.n_mix.get_noise_2d(x, z)
				var wet := m.b
				var mud := m.g
				var bank := 1.0 - smoothstep(2.0, 16.0, wn.x)
				# glades: the stand noise opens clearings; deep mud stays open
				var p := 0.78 * smoothstep(-0.38, -0.05, stand) * (1.0 - smoothstep(0.62, 0.85, mud))
				p = maxf(p, 0.55 * bank)
				if roll > p * density:
					continue
				if bank > 0.45:
					name = "Tree_Willow" if pick < 0.42 else ("Tree_Alder" if pick < 0.86 else "Tree_Birch_Swamp")
					scale = rng.randf_range(0.8, 1.15)
					lean = rng.randf_range(0.0, 0.08)
				elif wet > 0.55:
					name = "Tree_Birch_Swamp" if pick < 0.42 else ("Tree_Alder" if pick < 0.7 else ("Tree_Spruce_B" if pick < 0.88 else "Tree_Snag"))
					scale = rng.randf_range(0.75, 1.05)
				else:
					var conifer := smoothstep(-0.25, 0.25, mix) * 0.6 + smoothstep(32.0, 50.0, h) * 0.4
					if pick < conifer * 0.92:
						name = "Tree_Spruce_A" if sroll < 0.55 else "Tree_Spruce_B"
						scale = rng.randf_range(0.75, 1.2)
					elif pick < 0.97:
						name = "Tree_Birch_Swamp" if sroll < 0.55 else "Tree_Alder"
						scale = rng.randf_range(0.8, 1.15)
					else:
						name = "Tree_Snag"
						scale = rng.randf_range(0.8, 1.1)
			if _road_dist(d, x, z) < TREE_ROAD or _cleared(f, x, z, 0.0) or _excluded(ex, x, z, true):
				continue
			_add_tree(out, name, Vector3(x, h, z), org, scale, rng, lean)


static func _add_tree(out: Variant, name: String, p: Vector3, org: Vector3, scale: float, rng: RandomNumberGenerator, lean: float) -> void:
	var yaw := rng.randf() * TAU
	var sy := scale * rng.randf_range(0.9, 1.12)
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(scale, sy, scale))
	if lean > 0.0:
		var la := rng.randf() * TAU
		b = Basis(Vector3(cos(la), 0.0, sin(la)), lean) * b
	var origin := p - org - Vector3(0, 0.08, 0)
	var seed := rng.randf()
	var tint := Color(1.0 + rng.randf_range(-0.08, 0.05), 1.0 + rng.randf_range(-0.06, 0.04), 1.0 + rng.randf_range(-0.08, 0.03))
	var cust := Color(tint.r, tint.g, tint.b, seed)
	out.add("tree|" + name, Transform3D(b, origin), cust)
	var sp: Dictionary = Nature.SPECIES.get(name, {})
	if int(sp.get("far", -1)) >= 0:
		out.add("far|" + name, Transform3D(b, origin), cust)
	var tr: float = sp.get("trunk", 0.0)
	if tr > 0.0:
		out.colliders.append_array([p.x, p.y, p.z, tr * scale, 7.0 * sy, 0.0])


static func _plants(f: FenCtx, out: Variant, org: Vector3, size: float, rng: RandomNumberGenerator, density: float, ex: Array[Vector4]) -> void:
	var d := f.data
	var n := int(size / PLANT_STEP)
	for gj in n:
		for gi in n:
			var x := org.x + (gi + rng.randf()) * PLANT_STEP
			var z := org.z + (gj + rng.randf()) * PLANT_STEP
			var roll := rng.randf()
			var pick := rng.randf()
			var sc := rng.randf_range(0.75, 1.3)
			var yaw := rng.randf() * TAU
			if not replaces(f, x, z):
				continue
			var h := d.height_at(x, z)
			var rd := _road_dist(d, x, z)
			if rd < PLANT_ROAD or _cleared(f, x, z, -6.0) or _excluded(ex, x, z, false):
				continue
			var wn := water_near(f, x, z)
			var depth := wn.y - h
			var name := ""
			var layer := "fen"
			var y := h - 0.06
			var s := Vector3.ONE * sc
			if wn.x < 0.5 and depth > -0.25:
				# in the water or at its edge
				if depth < 0.55:
					if roll < 0.62 * density:
						name = "Reeds_Tall"
						layer = "reed"
						s = Vector3(sc, sc * rng.randf_range(0.85, 1.25), sc)
				elif wn.z == 2.0 and depth < 1.8 and roll < 0.1 * density:
					name = "Lily_Pads"
					y = wn.y + 0.01
				if name == "":
					continue
			else:
				var m := mask_at(f, x, z)
				var bank := 1.0 - smoothstep(0.5, 5.0, wn.x)
				var slope := 1.0 - d.normal_at(x, z).y
				if slope > 0.6:
					continue
				var stand := f.n_stand.get_noise_2d(x, z)
				var forest := smoothstep(-0.38, -0.05, stand)
				if bank > 0.3 and roll < 0.5 * bank * density:
					name = "Reeds_Tall" if pick < 0.6 else "Sedge_Tuft"
					layer = "reed" if name == "Reeds_Tall" else "fen"
				elif roll < (0.02 + 0.016 * forest) * density and rd > LOG_ROAD:
					name = "Stump_Roots" if pick < 0.55 else "Log_Fallen"
					layer = "fenlog"
					s = Vector3.ONE * rng.randf_range(0.8, 1.15)
					y = h - (0.15 if name == "Stump_Roots" else 0.25)
				elif roll < (0.1 + 0.25 * m.b + 0.12 * m.a) * density:
					if m.b > 0.45 and pick < 0.65:
						name = "Sedge_Tuft"
					elif m.a > 0.35 and pick < 0.8:
						name = "Moss_Hummock"
						s = Vector3(sc, sc * rng.randf_range(0.6, 1.0), sc)
						y = h - 0.18
					else:
						name = "Fern_Clump" if forest > 0.4 else "Sedge_Tuft"
				else:
					continue
			var b := Basis(Vector3.UP, yaw).scaled(s)
			if name == "Log_Fallen":
				# lie along the slope: tilt to the ground normal
				var nrm := d.normal_at(x, z)
				var ax := Vector3.UP.cross(nrm)
				if ax.length() > 0.01:
					b = Basis(ax.normalized(), Vector3.UP.angle_to(nrm)) * b
			out.add(layer + "|" + name, Transform3D(b, Vector3(x, y, z) - org), Color(1.0 + rng.randf_range(-0.06, 0.06), 1.0, 1.0, rng.randf()))
			if name == "Stump_Roots":
				out.colliders.append_array([x, h, z, 0.5 * s.x, 1.0, 0.0])
