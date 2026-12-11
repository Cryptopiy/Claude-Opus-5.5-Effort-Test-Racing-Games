extends RefCounted
## Murkholm Fen generator (owned by WorldGen as `rally`, like CityGen): the terrain overlay inside the zone
## (fen micro relief, bog hollows, stream channels, pools, the Wend riffle, levelled pads), the stream and pool
## water (levels from the terrain), water queries, the crossing / feature shaping of the rally road profiles, and
## the zone maps written by the bake (rally_surface.png 1 m surface ids, rally_mask.png 2 m RGBA).
## Outside RallyLayout.ZONE everything returns its input unchanged. See docs/RALLY_DESIGN.md.
## Bake: WorldGen creates it in _init, compute_levels() before the natural terrain, shape_profile() per rally
## road and bake_maps() after the carve. Runtime: WorldData calls load_meta() with world_meta.json "rally".

const RL := preload("res://scripts/rally/rally_layout.gd")
const WL := preload("res://scripts/world/world_layout.gd")

const GRID := 2.0                 # field grid (aligned with the WorldGen height grid)
const ZGRID := 4.0                # zone weight grid
const STREAM_REACH := 40.0        # stream distance field reach (m)
const FREEBOARD := 0.5            # stream level below the lowest ground beside it
const SURF_CELL := 1.0            # rally_surface.png resolution
const MASK_CELL := 2.0            # rally_mask.png resolution
const NO_SURFACE := 255           # rally_surface value: use the world surface map
## Road flag bits (RoadNetwork flags) added by the rally roads.
const FLAG_FORD := 16
const FLAG_TIMBER := 32

var box := Rect2()
var poly := PackedVector2Array()
## {id, name, pts: PackedVector2Array, y: PackedFloat32Array, hw, depth, bank, box: Rect2}
var streams: Array = []
## {id, name, c: Vector2, r, depth, level, shelf: Vector2, splash: bool}
var ponds: Array = []
var levels_ok := false
## While true, apply() leaves out streams and pools (the levels are computed from that ground).
var no_water := false
## Bake results for the runtime (world_meta.json "rally").
var features: Array = []
var stage_ranges: Array = []

var n_hum := FastNoiseLite.new()
var n_hum2 := FastNoiseLite.new()
var n_bog := FastNoiseLite.new()
var n_mud := FastNoiseLite.new()

var _fields_ok := false
var _fmutex := Mutex.new()
var _gw := 0
var _gh := 0
var _zw := PackedFloat32Array()    # zone weight on ZGRID
var _zgw := 0
var _zgh := 0
var _sd := PackedFloat32Array()    # nearest stream: distance (GRID)
var _sy := PackedFloat32Array()    # its water level
var _si := PackedByteArray()       # its stream index + 1 (0 = none)
var _pads: Array = []              # [centre, radius, y]


func _init() -> void:
	poly = RL.zone_outline()
	var b := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		b = b.expand(p)
	box = Rect2(Vector2(floorf(b.position.x / 8.0) * 8.0 - 8.0, floorf(b.position.y / 8.0) * 8.0 - 8.0), Vector2.ZERO)
	box = box.expand(Vector2(ceilf(b.end.x / 8.0) * 8.0 + 8.0, ceilf(b.end.y / 8.0) * 8.0 + 8.0))
	var s := WL.SEED + 40
	n_hum.seed = s
	n_hum.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n_hum.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_hum.fractal_octaves = 2
	n_hum.frequency = 1.0 / 16.0
	n_hum2.seed = s + 1
	n_hum2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_hum2.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_hum2.fractal_octaves = 2
	n_hum2.frequency = 1.0 / 70.0
	n_bog.seed = s + 2
	n_bog.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_bog.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_bog.fractal_octaves = 3
	n_bog.frequency = 1.0 / 150.0
	n_mud.seed = s + 3
	n_mud.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n_mud.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_mud.fractal_octaves = 3
	n_mud.frequency = 1.0 / 24.0
	for sd: Dictionary in RL.STREAMS:
		var ctrl := PackedVector2Array()
		for p: Array in sd["pts"]:
			ctrl.append(RL.v2(p))
		var pts := _resample(_catmull(ctrl, 2.0), 4.0)
		var y := PackedFloat32Array()
		y.resize(pts.size())
		streams.append({"id": sd["id"], "name": sd["name"], "pts": pts, "y": y, "hw": float(sd["hw"]), "depth": float(sd["depth"]),
			"bank": float(sd["bank"]), "box": _poly_box(pts, float(sd["bank"]) + 4.0)})
		streams[streams.size() - 1]["water_hw"] = water_half_width(streams[streams.size() - 1])
	for pd: Dictionary in RL.PONDS:
		var ang := float(pd.get("shelf_dir", 0.0))
		ponds.append({"id": pd["id"], "name": pd["name"], "c": RL.v2(pd["pos"]), "r": float(pd["radius"]), "depth": float(pd["depth"]),
			"level": 0.0, "shelf": Vector2(cos(ang), sin(ang)), "splash": bool(pd.get("splash", false))})


# ------------------------------------------------------------------ geometry helpers

static func _smooth(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _poly_box(pts: PackedVector2Array, margin: float) -> Rect2:
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r.grow(margin)


static func _catmull(ctrl: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := ctrl.size()
	for i in n - 1:
		var p0 := ctrl[maxi(i - 1, 0)] if i > 0 else ctrl[0] * 2.0 - ctrl[1]
		var p1 := ctrl[i]
		var p2 := ctrl[i + 1]
		var p3 := ctrl[i + 2] if i + 2 < n else p2 * 2.0 - p1
		var steps := maxi(int(p1.distance_to(p2) / step), 2)
		for s in steps:
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(ctrl[n - 1])
	return out


static func _resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	var carry := 0.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var seg := a.distance_to(b)
		var pos := step - carry
		while pos <= seg:
			out.append(a.lerp(b, pos / seg))
			pos += step
		carry = seg - (pos - step)
	if out[out.size() - 1].distance_to(pts[pts.size() - 1]) > step * 0.3:
		out.append(pts[pts.size() - 1])
	return out


## Distance from p to a polyline: Vector3(distance, interpolated value, segment index + t).
static func _pq(p: Vector2, pts: PackedVector2Array, vals: PackedFloat32Array) -> Vector3:
	var best := INF
	var bv := 0.0
	var bs := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var ab := pts[i + 1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d := p.distance_squared_to(a + ab * t)
		if d < best:
			best = d
			bv = lerpf(vals[i], vals[i + 1], t)
			bs = i + t
	return Vector3(sqrt(best), bv, bs)


static func polygon_distance(p: Vector2, pg: PackedVector2Array) -> float:
	## Signed: > 0 inside.
	var best := INF
	var n := pg.size()
	for i in n:
		var a := pg[i]
		var b := pg[(i + 1) % n]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best if Geometry2D.is_point_in_polygon(p, pg) else -best


# ------------------------------------------------------------------ fields (lazy, bake)

func _ensure_fields() -> void:
	if _fields_ok:
		return
	_fmutex.lock()
	if not _fields_ok:
		_build_fields()
		_fields_ok = true
	_fmutex.unlock()


func _build_fields() -> void:
	var t0 := Time.get_ticks_msec()
	_zgw = int(box.size.x / ZGRID) + 1
	_zgh = int(box.size.y / ZGRID) + 1
	_zw.resize(_zgw * _zgh)
	for j in _zgh:
		for i in _zgw:
			var p := box.position + Vector2(i, j) * ZGRID
			var d := polygon_distance(p, poly)
			_zw[j * _zgw + i] = _smooth(0.0, RL.BAND, d)
	_gw = int(box.size.x / GRID) + 1
	_gh = int(box.size.y / GRID) + 1
	_sd.resize(_gw * _gh)
	_sd.fill(STREAM_REACH * 4.0)
	_sy.resize(_gw * _gh)
	_si.resize(_gw * _gh)
	for k in streams.size():
		var st: Dictionary = streams[k]
		var pts: PackedVector2Array = st["pts"]
		var ys: PackedFloat32Array = st["y"]
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var ab := b - a
			var l2 := maxf(ab.length_squared(), 1e-6)
			var i0 := clampi(int(floor((minf(a.x, b.x) - STREAM_REACH - box.position.x) / GRID)), 0, _gw - 1)
			var i1 := clampi(int(ceil((maxf(a.x, b.x) + STREAM_REACH - box.position.x) / GRID)), 0, _gw - 1)
			var j0 := clampi(int(floor((minf(a.y, b.y) - STREAM_REACH - box.position.y) / GRID)), 0, _gh - 1)
			var j1 := clampi(int(ceil((maxf(a.y, b.y) + STREAM_REACH - box.position.y) / GRID)), 0, _gh - 1)
			for gj in range(j0, j1 + 1):
				for gi in range(i0, i1 + 1):
					var p := box.position + Vector2(gi, gj) * GRID
					var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
					var d := p.distance_to(a + ab * t)
					var idx := gj * _gw + gi
					if d < _sd[idx]:
						_sd[idx] = d
						_sy[idx] = lerpf(ys[i], ys[i + 1], t)
						_si[idx] = k + 1
	print("[rally] fields %dx%d built in %d ms" % [_gw, _gh, Time.get_ticks_msec() - t0])


func zone_weight(x: float, z: float) -> float:
	if not box.has_point(Vector2(x, z)):
		return 0.0
	_ensure_fields()
	var fx := clampf((x - box.position.x) / ZGRID, 0.0, _zgw - 1.001)
	var fz := clampf((z - box.position.y) / ZGRID, 0.0, _zgh - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	return lerpf(lerpf(_zw[j * _zgw + i], _zw[j * _zgw + i + 1], tx), lerpf(_zw[(j + 1) * _zgw + i], _zw[(j + 1) * _zgw + i + 1], tx), tz)


## Nearest stream at (x, z) from the bake field: Vector3(distance, level, stream index) (index -1 = none near).
func stream_field(x: float, z: float) -> Vector3:
	var fx := (x - box.position.x) / GRID
	var fz := (z - box.position.y) / GRID
	var i := int(round(fx))
	var j := int(round(fz))
	if i < 0 or j < 0 or i >= _gw or j >= _gh:
		return Vector3(INF, 0.0, -1.0)
	# bilinear distance / level (index from the nearest cell)
	var i0 := clampi(int(fx), 0, _gw - 2)
	var j0 := clampi(int(fz), 0, _gh - 2)
	var tx := clampf(fx - i0, 0.0, 1.0)
	var tz := clampf(fz - j0, 0.0, 1.0)
	var a := j0 * _gw + i0
	var d := lerpf(lerpf(_sd[a], _sd[a + 1], tx), lerpf(_sd[a + _gw], _sd[a + _gw + 1], tx), tz)
	var y := lerpf(lerpf(_sy[a], _sy[a + 1], tx), lerpf(_sy[a + _gw], _sy[a + _gw + 1], tx), tz)
	return Vector3(d, y, float(_si[j * _gw + i]) - 1.0)


# ------------------------------------------------------------------ terrain overlay

## Natural height h at (x, z) with the fen overlay (rq = WorldGen.river_query there).
func apply(x: float, z: float, h: float, rq: Vector2) -> float:
	var p := Vector2(x, z)
	if not box.has_point(p):
		return h
	var w := zone_weight(x, z)
	if w <= 0.0:
		return h
	# The Wend keeps its channel and banks (fading in from 26 m off its centreline).
	var keep := _smooth(20.0, 44.0, rq.x)
	# Fen ground: hummocks and tussocks everywhere, broad shallow bog hollows on the low ground.
	var low := 1.0 - _smooth(30.0, 52.0, h)
	var hum := n_hum.get_noise_2d(x, z) * (0.28 + 0.32 * low) + n_hum2.get_noise_2d(x, z) * 0.9
	var bog := _smooth(0.05, 0.4, n_bog.get_noise_2d(x, z)) * low
	h += w * keep * (hum - 1.1 * bog)
	# Levelled pads (service park, sawmill yard).
	for pad: Array in _pads:
		var dp := p.distance_to(pad[0])
		var pr: float = pad[1]
		if dp < pr + 24.0:
			h = lerpf(float(pad[2]), h, _smooth(pr, pr + 24.0, dp))
	if no_water:
		return h
	# Pools: a basin under the level with a gentle shelf on one side; a splash pool is a flat ford bed.
	for pd: Dictionary in ponds:
		var c: Vector2 = pd["c"]
		var r: float = pd["r"]
		var d := p.distance_to(c)
		if d > r * 1.9:
			continue
		var lvl: float = pd["level"]
		var bed: float
		if pd["splash"]:
			bed = lvl - float(pd["depth"])
			var ins := lerpf(bed, minf(h, lvl + 0.25), _smooth(r * 0.82, r * 1.35, d))
			h = minf(h, ins) if d < r * 1.35 else lerpf(minf(h, lvl + 0.25), h, _smooth(r * 1.35, r * 1.9, d))
			continue
		var dirv := (p - c) / maxf(d, 0.001)
		var shelf := maxf((pd["shelf"] as Vector2).dot(dirv), 0.0)
		var deep := lvl - float(pd["depth"]) * (1.0 - 0.75 * shelf)
		bed = lerpf(deep, lvl - 0.15, _smooth(r * (0.35 + 0.35 * shelf), r, d))
		var rim := lerpf(bed, maxf(minf(h, lvl + 0.6), lvl + 0.25), _smooth(r * 0.92, r * 1.3, d))
		h = rim if d < r * 1.3 else lerpf(maxf(minf(h, lvl + 0.6), lvl + 0.25), h, _smooth(r * 1.3, r * 1.9, d))
	# Streams: a channel to `depth` under the level with banks to level + 0.45, easing into the ground beyond.
	var sf := stream_field(x, z)
	if sf.z >= 0.0 and sf.x < STREAM_REACH:
		var st: Dictionary = streams[int(sf.z)]
		var hw: float = st["hw"]
		var bank: float = st["bank"]
		var ch := lerpf(sf.y - float(st["depth"]), sf.y + 0.45, _smooth(hw * 0.35, bank, sf.x))
		if sf.x < bank:
			h = minf(h, ch)
		else:
			h = minf(h, lerpf(sf.y + 0.45, maxf(h, sf.y + 0.45), _smooth(bank, bank * 3.2, sf.x)))
	# Stone riffle across the Wend at the ford.
	for rf: Dictionary in RL.RIFFLES:
		var dr := p.distance_to(RL.v2(rf["pos"]))
		var rr: float = rf["radius"]
		if dr < rr and rq.x < 18.0:
			h = maxf(h, lerpf(rq.y - RL.RIFFLE_DEPTH, h, _smooth(rr * 0.6, rr, dr)))
	return h


## Stream and pool levels from the overlaid ground (bake; the runtime loads them with load_meta()).
func compute_levels(gen: Object) -> void:
	var t0 := Time.get_ticks_msec()
	no_water = true
	# Pads first: their level is the natural ground at the centre (without the pad itself).
	_pads.clear()
	var pads := []
	for pl: Dictionary in [RL.SERVICE_PARK, RL.SAWMILL]:
		var c := RL.v2(pl["pos"])
		var y := 0.0
		for k in 9:
			var q := c + Vector2(cos(TAU * k / 9.0), sin(TAU * k / 9.0)) * (float(pl["radius"]) * 0.5 if k > 0 else 0.0)
			y += gen.natural_height(q.x, q.y)
		pads.append([c, float(pl["radius"]), y / 9.0])
	_pads = pads
	for st: Dictionary in streams:
		var pts: PackedVector2Array = st["pts"]
		var n := pts.size()
		var lv := PackedFloat32Array()
		lv.resize(n)
		var bank: float = st["bank"]
		for i in n:
			var t := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
			var nrm := Vector2(-t.y, t.x)
			var lo := INF
			for off: float in [-bank - 4.0, -bank, -bank * 0.5, 0.0, bank * 0.5, bank, bank + 4.0]:
				var q := pts[i] + nrm * off
				lo = minf(lo, gen.natural_height(q.x, q.y))
			lv[i] = lo - FREEBOARD
		for i in range(1, n):
			lv[i] = minf(lv[i], lv[i - 1])
		# The mouth meets the Wend at its level.
		var rq: Vector2 = gen.river_query(pts[n - 1])
		var river_y := rq.y if rq.x < 60.0 else lv[n - 1]
		for i in n:
			lv[i] = maxf(lv[i], river_y)
		st["y"] = lv
	for pd: Dictionary in ponds:
		var c: Vector2 = pd["c"]
		var r: float = pd["r"]
		var lo2 := INF
		for k in 36:
			var q := c + Vector2(cos(TAU * k / 36.0), sin(TAU * k / 36.0)) * r * 1.15
			lo2 = minf(lo2, gen.natural_height(q.x, q.y))
		pd["level"] = lo2 - (0.12 if pd["splash"] else 0.35)
	no_water = false
	# The stream field holds the levels: rebuild it now that they are known.
	_fields_ok = false
	_ensure_fields()
	levels_ok = true
	for st2: Dictionary in streams:
		var ly: PackedFloat32Array = st2["y"]
		print("[rally] stream %s: %d points, water %.2f .. %.2f m" % [st2["id"], ly.size(), ly[0], ly[ly.size() - 1]])
	for pd2: Dictionary in ponds:
		print("[rally] pool %s: level %.2f m" % [pd2["id"], float(pd2["level"])])
	print("[rally] levels in %d ms" % (Time.get_ticks_msec() - t0))


# ------------------------------------------------------------------ water queries

## Water at (x, z) from the streams, pools and the Wend riffle: Vector3(level, depth of water over the bed at the
## centre (not the local depth), kind 1 stream / 2 pool) or Vector3(-INF, 0, 0) when dry.
func water_at(x: float, z: float) -> Vector3:
	var p := Vector2(x, z)
	if not box.has_point(p):
		return Vector3(-INF, 0.0, 0.0)
	_ensure_fields()
	var sf := stream_field(x, z)
	if sf.z >= 0.0:
		var st: Dictionary = streams[int(sf.z)]
		if sf.x < float(st.get("water_hw", 0.0)):
			return Vector3(sf.y, float(st["depth"]), 1.0)
	for pd: Dictionary in ponds:
		var c: Vector2 = pd["c"]
		if p.distance_to(c) < float(pd["r"]) * 1.1:
			return Vector3(float(pd["level"]), float(pd["depth"]), 2.0)
	return Vector3(-INF, 0.0, 0.0)


## Water level at (x, z) or -INF.
func water_level(x: float, z: float) -> float:
	return water_at(x, z).x


## Half width of a stream's water surface (where its channel reaches the level) plus a small overlap with the banks.
static func water_half_width(st: Dictionary) -> float:
	# ch = lerp(y - depth, y + 0.45, smooth(hw*0.35, bank, d)) == y  ->  smooth(..) = depth / (depth + 0.45)
	var depth: float = st["depth"]
	var target := depth / (depth + 0.45)
	var lo: float = float(st["hw"]) * 0.35
	var hi: float = st["bank"]
	var a := 0.0
	var b := 1.0
	for it in 24:
		var m := (a + b) * 0.5
		if m * m * (3.0 - 2.0 * m) < target:
			a = m
		else:
			b = m
	return lerpf(lo, hi, (a + b) * 0.5) + 0.4


## Water crossed at p for a road profile: Vector4(level, kind (1 stream, 2 pool, 3 river), distance from the
## water centreline / pool centre, half width of the wet channel) or level -INF.
func crossing_water(gen: Object, p: Vector2) -> Vector4:
	var w := water_at(p.x, p.y)
	if w.x > -INF:
		if w.z == 1.0:
			for st: Dictionary in streams:
				if (st["box"] as Rect2).has_point(p):
					var q := _pq(p, st["pts"], st["y"])
					if q.x < water_half_width(st):
						return Vector4(w.x, 1.0, q.x, float(st["bank"]))
		for pd: Dictionary in ponds:
			var c: Vector2 = pd["c"]
			if p.distance_to(c) < float(pd["r"]) * 1.02:
				return Vector4(w.x, 2.0, p.distance_to(c), float(pd["r"]))
	var rq: Vector2 = gen.river_query(p)
	if rq.x < 16.0:
		return Vector4(rq.y, 3.0, rq.x, 16.0)
	return Vector4(-INF, 0.0, 0.0, 0.0)


func crossing_kind(p: Vector2) -> String:
	for c: Dictionary in RL.CROSSINGS:
		if p.distance_to(RL.v2(c["pos"])) < 45.0:
			return c["kind"]
	return "ford"


# ------------------------------------------------------------------ road profiles

## Rally road profile shaping (WorldGen._process_road, after its grade limit and vertical smoothing): fords dip
## under the water, timber bridges clear it, jumps and mud baths are added. Returns {prof, flags} (flags: bridge
## bit 1 + FLAG_TIMBER on timber decks, FLAG_FORD on wet samples) and records the features for the runtime.
func shape_profile(gen: Object, def: Dictionary, pts: PackedVector2Array, prof: PackedFloat32Array, terr: PackedFloat32Array,
		grade: float, loop: bool, fixed: Dictionary, ds: float) -> Dictionary:
	var n := pts.size()
	var flags := PackedByteArray()
	flags.resize(n)
	var wet := PackedFloat32Array()      # water level per sample (-INF dry)
	wet.resize(n)
	var kind := PackedByteArray()        # 1 ford, 2 bridge
	kind.resize(n)
	var hw := float(WorldLayout.CLASS_INFO[int(def["class"])]["width"]) * 0.5 + 0.5
	for i in n:
		var cw := crossing_water(gen, pts[i])
		wet[i] = cw.x
		# A ford is graded to the highest water across the carriageway (a stream runs downhill under it, or the
		# road skirts its edge).
		var a := pts[maxi(i - 1, 0)] if not loop else pts[posmod(i - 1, n)]
		var b := pts[mini(i + 1, n - 1)] if not loop else pts[(i + 1) % n]
		var t := (b - a).normalized()
		var rt := Vector2(-t.y, t.x) * hw
		for side: Vector2 in [pts[i] + rt, pts[i] - rt]:
			var cw2 := crossing_water(gen, side)
			if cw2.x > -INF:
				wet[i] = maxf(wet[i], cw2.x)
		if wet[i] > -INF:
			kind[i] = 2 if crossing_kind(pts[i]) == "bridge" else 1
	# Bridge spans reach past the channel banks (no deck ends in the water).
	var span := PackedByteArray()
	span.resize(n)
	var reach := int(ceil(9.0 / ds))
	for i in n:
		if kind[i] == 2:
			for o in range(-reach, reach + 1):
				var k := i + o
				if loop:
					k = posmod(k, n)
				elif k < 0 or k >= n:
					continue
				span[k] = 1
	var out := prof.duplicate()
	# Upper bounds (fords) and lower bounds (bridge decks), spread at the ramp grades.
	var ub := PackedFloat32Array()
	var lb := PackedFloat32Array()
	ub.resize(n)
	lb.resize(n)
	var any_ford := false
	var any_bridge := false
	for i in n:
		ub[i] = INF
		lb[i] = -INF
		if kind[i] == 1:
			ub[i] = wet[i] - RL.FORD_DEPTH
			any_ford = true
		if span[i] == 1:
			# deck level from the highest water under the span
			var lvl := -INF
			for o in range(-reach * 2, reach * 2 + 1):
				var k2 := i + o
				if loop:
					k2 = posmod(k2, n)
				elif k2 < 0 or k2 >= n:
					continue
				if kind[k2] == 2:
					lvl = maxf(lvl, wet[k2])
			if lvl > -INF:
				lb[i] = lvl + RL.BRIDGE_CLEAR
				any_bridge = true
	# The ford bed is never deeper than FORD_DEPTH either (a hollow under the crossing is filled to it).
	var fb := PackedFloat32Array()
	fb.resize(n)
	fb.fill(-INF)
	if any_ford:
		ub = _spread(ub, RL.FORD_GRADE * ds, loop, true)
		for i in n:
			fb[i] = ub[i] if kind[i] == 1 else -INF
		fb = _spread(fb, RL.FORD_GRADE * ds, loop, false)
		for i in n:
			out[i] = maxf(minf(out[i], ub[i]), fb[i])
	if any_bridge:
		lb = _spread(lb, grade * 0.8 * ds, loop, false)
		for i in n:
			out[i] = maxf(out[i], lb[i])
	# Features of this road (jumps, mud baths); corduroy and ruts only mark surfaces.
	var rid: String = def["id"]
	for f: Dictionary in RL.FEATURES:
		if f["road"] != rid:
			continue
		var k0 := _nearest(pts, RL.v2(f["at"]))
		var fk: String = f["kind"]
		if fk == "jump":
			var up := int(round(float(f["up"]) / ds))
			var down := int(round(float(f["down"]) / ds))
			var hh: float = f["h"]
			for o in range(-up, down + 1):
				var k3 := k0 + o
				if loop:
					k3 = posmod(k3, n)
				elif k3 < 0 or k3 >= n:
					continue
				var t := 0.0
				if o <= 0:
					t = _smooth(0.0, 1.0, float(o + up) / up)
					t = t * 0.35 + 0.65 * (float(o + up) / up)
				else:
					var u := float(o) / down
					t = 1.0 - u * u * (3.0 - 2.0 * u)
				out[k3] += hh * t
		elif fk == "mud":
			var half_n := int(round(float(f["len"]) * 0.5 / ds))
			for o in range(-half_n, half_n + 1):
				var k4 := k0 + o
				if loop:
					k4 = posmod(k4, n)
				elif k4 < 0 or k4 >= n:
					continue
				var bell := 0.5 + 0.5 * cos(PI * float(o) / half_n)
				out[k4] = maxf(out[k4] - float(f["depth"]) * bell, fb[k4])
	for k5: int in fixed:
		out[k5] = fixed[k5]
	# Flags: timber decks over the bridge spans, ford samples where the road is under the water.
	for i in n:
		var f2 := 0
		if span[i] == 1 and lb[i] > -INF and out[i] - terr[i] > 0.6:
			f2 |= 1 | FLAG_TIMBER
		if kind[i] == 1 and out[i] < wet[i]:
			f2 |= FLAG_FORD
		flags[i] = f2
	# A bridge run spans whole: fill gaps inside a span, drop runs shorter than 6 m.
	flags = _fill_runs(flags, 1 | FLAG_TIMBER, int(6.0 / ds), loop)
	return {"prof": out, "flags": flags}


static func _nearest(pts: PackedVector2Array, p: Vector2) -> int:
	var best := 0
	var bd := INF
	for i in pts.size():
		var d := pts[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best


## Spreads bounds along the road at max_step per sample (upper bounds rise away from the water, lower fall).
static func _spread(v: PackedFloat32Array, max_step: float, loop: bool, upper: bool) -> PackedFloat32Array:
	var out := v.duplicate()
	var n := out.size()
	for it in 2:
		for i in range(1, n):
			out[i] = minf(out[i], out[i - 1] + max_step) if upper else maxf(out[i], out[i - 1] - max_step)
		if loop:
			out[0] = minf(out[0], out[n - 1] + max_step) if upper else maxf(out[0], out[n - 1] - max_step)
		for i in range(n - 2, -1, -1):
			out[i] = minf(out[i], out[i + 1] + max_step) if upper else maxf(out[i], out[i + 1] - max_step)
		if loop:
			out[n - 1] = minf(out[n - 1], out[0] + max_step) if upper else maxf(out[n - 1], out[0] - max_step)
	return out


static func _fill_runs(flags: PackedByteArray, bits: int, min_len: int, _loop: bool) -> PackedByteArray:
	var f := flags.duplicate()
	var n := f.size()
	var i := 0
	while i < n:
		if (f[i] & 1) == 0:
			i += 1
			continue
		var j := i
		while j < n and (f[j] & 1):
			j += 1
		if j - i < min_len:
			for k in range(i, j):
				f[k] &= ~bits
		i = j
	return f


# ------------------------------------------------------------------ runtime data

## world_meta.json "rally" (bake output, read back by load_meta()).
func meta(gen: Object) -> Dictionary:
	var st_out := []
	for st: Dictionary in streams:
		var flat := []
		var pts: PackedVector2Array = st["pts"]
		var ys: PackedFloat32Array = st["y"]
		for i in pts.size():
			flat.append_array([snappedf(pts[i].x, 0.01), snappedf(pts[i].y, 0.01), snappedf(ys[i], 0.01)])
		st_out.append({"id": st["id"], "name": st["name"], "hw": st["hw"], "depth": st["depth"], "bank": st["bank"],
			"water_hw": snappedf(water_half_width(st), 0.01), "pts": flat})
	var pd_out := []
	for pd: Dictionary in ponds:
		var c: Vector2 = pd["c"]
		pd_out.append({"id": pd["id"], "name": pd["name"], "pos": [c.x, c.y], "radius": pd["r"], "depth": pd["depth"],
			"level": snappedf(float(pd["level"]), 0.01), "splash": pd["splash"]})
	var pads := []
	for pad: Array in _pads:
		pads.append([(pad[0] as Vector2).x, (pad[0] as Vector2).y, pad[1], snappedf(float(pad[2]), 0.01)])
	return {"name": RL.NAME, "box": [box.position.x, box.position.y, box.size.x, box.size.y], "streams": st_out, "ponds": pd_out,
		"pads": pads, "features": features, "stages": stage_ranges,
		"surface_rect": [box.position.x, box.position.y, SURF_CELL], "mask_rect": [box.position.x, box.position.y, MASK_CELL]}


func load_meta(m: Dictionary) -> void:
	if m.is_empty():
		return
	for i in mini(streams.size(), (m.get("streams", []) as Array).size()):
		var sm: Dictionary = m["streams"][i]
		var flat: Array = sm["pts"]
		var pts := PackedVector2Array()
		var ys := PackedFloat32Array()
		for k in range(0, flat.size(), 3):
			pts.append(Vector2(float(flat[k]), float(flat[k + 1])))
			ys.append(float(flat[k + 2]))
		streams[i]["pts"] = pts
		streams[i]["y"] = ys
		streams[i]["box"] = _poly_box(pts, float(streams[i]["bank"]) + 4.0)
	for i in mini(ponds.size(), (m.get("ponds", []) as Array).size()):
		ponds[i]["level"] = float(m["ponds"][i]["level"])
	_pads.clear()
	for pad: Array in m.get("pads", []):
		_pads.append([Vector2(float(pad[0]), float(pad[1])), float(pad[2]), float(pad[3])])
	features = m.get("features", [])
	stage_ranges = m.get("stages", [])
	levels_ok = true
	_fields_ok = false


# ------------------------------------------------------------------ bake: features, stages, maps

## After the rally roads are processed: stage s-ranges and the feature list (fords, timber bridges, jumps, mud
## baths, causeways, ruts) with arclength positions, for the runtime builder, the events and the pace notes.
func record_roads(gen: Object) -> void:
	features.clear()
	stage_ranges.clear()
	var by_id := {}
	for r: Dictionary in gen.roads:
		if r.get("rally", false):
			by_id[r["id"]] = r
	for id: String in by_id:
		var r: Dictionary = by_id[id]
		var flags: PackedByteArray = r["flags"]
		var pos: PackedVector3Array = r["pos"]
		var n := flags.size()
		for spec: Array in [[FLAG_FORD, "ford"], [FLAG_TIMBER, "bridge"]]:
			var bit: int = spec[0]
			var i := 0
			while i < n:
				if (flags[i] & bit) == 0:
					i += 1
					continue
				var j := i
				while j < n and (flags[j] & bit) != 0:
					j += 1
				var mid := pos[(i + j - 1) / 2]
				var cw := crossing_water(gen, Vector2(mid.x, mid.z))
				features.append({"road": id, "kind": spec[1], "s0": snappedf(i * 3.0, 0.1), "s1": snappedf((j - 1) * 3.0, 0.1),
					"pos": [snappedf(mid.x, 0.01), snappedf(mid.y, 0.01), snappedf(mid.z, 0.01)],
					"level": snappedf(cw.x, 0.01) if cw.x > -INF else null, "water": ["", "stream", "pool", "river"][int(cw.y)]})
				i = j
	for f: Dictionary in RL.FEATURES:
		if not by_id.has(f["road"]):
			continue
		var r2: Dictionary = by_id[f["road"]]
		var k := _nearest3(r2["pos"], RL.v2(f["at"]))
		var p: Vector3 = (r2["pos"] as PackedVector3Array)[k]
		var half: float = float(f.get("len", 0.0)) * 0.5
		var e := {"road": f["road"], "kind": f["kind"], "s": snappedf(k * 3.0, 0.1), "s0": snappedf(k * 3.0 - half, 0.1),
			"s1": snappedf(k * 3.0 + half, 0.1), "pos": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]}
		if f.has("name"):
			e["name"] = f["name"]
		if f["kind"] == "jump":
			e["s0"] = snappedf(k * 3.0 - float(f["up"]), 0.1)
			e["s1"] = snappedf(k * 3.0 + float(f["down"]), 0.1)
			e["h"] = f["h"]
		features.append(e)
	for st: Dictionary in RL.STAGES:
		var r3: Dictionary = by_id.get(st["road"], {})
		if r3.is_empty():
			continue
		var pos3: PackedVector3Array = r3["pos"]
		var a := _nearest3(pos3, RL.v2(st["from"]))
		var b := _nearest3(pos3, RL.v2(st["to"]))
		var total: float = r3["length"]
		var len3 := fposmod((b - a) * 3.0, total) if r3["loop"] else (b - a) * 3.0
		stage_ranges.append({"id": st["id"], "name": st["name"], "road": st["road"], "s0": snappedf(a * 3.0, 0.1), "s1": snappedf(b * 3.0, 0.1),
			"length": snappedf(len3, 0.1)})
		print("[rally] stage %s: s %.0f .. %.0f, %.0f m" % [st["id"], a * 3.0, b * 3.0, len3])
	print("[rally] %d features" % features.size())


static func _nearest3(pos: PackedVector3Array, p: Vector2) -> int:
	var best := 0
	var bd := INF
	for i in pos.size():
		var d := Vector2(pos[i].x, pos[i].z).distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best


## Rally surface id at a road sample (Surfaces.MAP_IDS index): fords, decks, causeways, mud baths and ruts from
## the features, otherwise by road and stage.
func _road_surface(rid: String, s: float, flags: int, len_total: float, loop: bool, x: float, z: float) -> int:
	if flags & FLAG_FORD:
		return 10
	if flags & FLAG_TIMBER:
		return 12
	for f: Dictionary in features:
		if f["road"] != rid or not f["kind"] in ["mud", "corduroy", "rough"]:
			continue
		var d := absf(s - float(f["s"]))
		if loop:
			d = minf(d, len_total - d)
		if d <= (float(f["s1"]) - float(f["s0"])) * 0.5:
			return {"mud": 9, "corduroy": 12, "rough": 8}[f["kind"]]
	var nm := n_mud.get_noise_2d(x * 0.6, z * 0.6)
	if rid == "mire_cross":
		return 8 if nm > 0.35 else 11
	if rid == "mire_loop":
		var stage := _stage_at(s, len_total)
		if stage == "ss3_sedgewallow":
			return 8 if nm > 0.05 else 1
		if stage == "ss2_crowtop":
			return 1 if nm > 0.3 else 3
		return 1 if nm > 0.45 else 3
	return 8 if nm > 0.2 else 1


func _stage_at(s: float, total: float) -> String:
	for st: Dictionary in stage_ranges:
		var a: float = st["s0"]
		if fposmod(s - a, total) <= float(st["length"]):
			return st["id"]
	return ""


## The zone maps (after the carve): rally_surface (1 m, Surfaces.MAP_IDS, NO_SURFACE outside the zone) and
## rally_mask (2 m RGBA: R zone, G mud, B wet ground, A moss), both over `box`. Returns {surface: Image, mask: Image}.
func bake_maps(gen: Object) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var sw := int(box.size.x / SURF_CELL) + 1
	var sh := int(box.size.y / SURF_CELL) + 1
	var surf := PackedByteArray()
	surf.resize(sw * sh)
	var mw := int(box.size.x / MASK_CELL) + 1
	var mh := int(box.size.y / MASK_CELL) + 1
	var mask := PackedByteArray()
	mask.resize(mw * mh * 4)
	# Ground: mud, wetness and moss from the low ground, the bog noise and the water.
	for j in mh:
		for i in mw:
			var x := box.position.x + i * MASK_CELL
			var z := box.position.y + j * MASK_CELL
			var w := zone_weight(x, z)
			var o := (j * mw + i) * 4
			if w <= 0.0:
				continue
			var h: float = gen.sample_height(x, z)
			var low := 1.0 - _smooth(30.0, 52.0, h)
			var bog := _smooth(0.05, 0.4, n_bog.get_noise_2d(x, z)) * low
			var near := 0.0
			var sf := stream_field(x, z)
			if sf.z >= 0.0:
				var st: Dictionary = streams[int(sf.z)]
				near = 1.0 - _smooth(float(st["bank"]), float(st["bank"]) * 3.0, sf.x)
			for pd: Dictionary in ponds:
				var dp := Vector2(x, z).distance_to(pd["c"])
				near = maxf(near, 1.0 - _smooth(float(pd["r"]), float(pd["r"]) * 1.8, dp))
			var nm := n_mud.get_noise_2d(x, z) * 0.5 + 0.5
			var mud := clampf(bog * 1.3 + near * 0.55 + (nm - 0.5) * 0.6, 0.0, 1.0)
			var wet := clampf(bog * 1.2 + near * 0.9 + low * 0.25, 0.0, 1.0)
			var moss := clampf((1.0 - mud) * (0.35 + 0.65 * low) * (0.6 + 0.6 * (n_hum2.get_noise_2d(x * 2.0, z * 2.0))), 0.0, 1.0)
			mask[o] = int(w * 255.0)
			mask[o + 1] = int(mud * w * 255.0)
			mask[o + 2] = int(wet * w * 255.0)
			mask[o + 3] = int(moss * w * 255.0)
	for j in sh:
		for i in sw:
			var x2 := box.position.x + i * SURF_CELL
			var z2 := box.position.y + j * SURF_CELL
			var w2 := zone_weight(x2, z2)
			if w2 < 0.35:
				surf[j * sw + i] = NO_SURFACE
				continue
			var h2: float = gen.sample_height(x2, z2)
			var wl := water_level(x2, z2)
			if wl > h2 + 0.03:
				surf[j * sw + i] = 10
				continue
			var mi := ((j / 2) * mw + (i / 2)) * 4
			var mud2 := float(mask[mi + 1]) / 255.0
			var hx: float = gen.sample_height(x2 + 1.0, z2)
			var hz: float = gen.sample_height(x2, z2 + 1.0)
			var slope := Vector2(hx - h2, hz - h2).length()
			var s := 0
			if mud2 > 0.72:
				s = 9
			elif mud2 > 0.5:
				s = 8
			elif slope > 0.7:
				s = 3
			elif n_hum.get_noise_2d(x2 * 0.5, z2 * 0.5) > 0.25:
				s = 1
			surf[j * sw + i] = s
	# Rally roads over the ground surface (and mud on the road in the mask).
	var nroads := 0
	for r: Dictionary in gen.roads:
		if not r.get("rally", false):
			continue
		nroads += 1
		var pos: PackedVector3Array = r["pos"]
		var flags: PackedByteArray = r["flags"]
		var n := pos.size()
		var loop: bool = r["loop"]
		var hw: float = float(r["width"]) * 0.5 + float(r["shoulder"]) * 0.5
		var total: float = r["length"]
		var segs := n if loop else n - 1
		for si in segs:
			var a := Vector2(pos[si].x, pos[si].z)
			var b := Vector2(pos[(si + 1) % n].x, pos[(si + 1) % n].z)
			var ab := b - a
			var l2 := maxf(ab.length_squared(), 1e-6)
			var id := _road_surface(r["id"], si * 3.0, flags[si], total, loop, a.x, a.y)
			var i0 := clampi(int(floor((minf(a.x, b.x) - hw - box.position.x) / SURF_CELL)), 0, sw - 1)
			var i1 := clampi(int(ceil((maxf(a.x, b.x) + hw - box.position.x) / SURF_CELL)), 0, sw - 1)
			var j0 := clampi(int(floor((minf(a.y, b.y) - hw - box.position.y) / SURF_CELL)), 0, sh - 1)
			var j1 := clampi(int(ceil((maxf(a.y, b.y) + hw - box.position.y) / SURF_CELL)), 0, sh - 1)
			for gj in range(j0, j1 + 1):
				for gi in range(i0, i1 + 1):
					var p := box.position + Vector2(gi, gj) * SURF_CELL
					var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
					if p.distance_to(a + ab * t) > hw:
						continue
					surf[gj * sw + gi] = id
					var mo := ((gj / 2) * mw + (gi / 2)) * 4
					var road_mud := 0.85 if id in [8, 9] else (0.3 if id == 1 else 0.0)
					mask[mo + 1] = maxi(mask[mo + 1], int(road_mud * 255.0))
					if id == 9 or id == 10:
						mask[mo + 2] = 255
	var simg := Image.create_from_data(sw, sh, false, Image.FORMAT_L8, surf)
	var mimg := Image.create_from_data(mw, mh, false, Image.FORMAT_RGBA8, mask)
	print("[rally] maps %dx%d / %dx%d, %d roads, %d ms" % [sw, sh, mw, mh, nroads, Time.get_ticks_msec() - t0])
	return {"surface": simg, "mask": mimg}
