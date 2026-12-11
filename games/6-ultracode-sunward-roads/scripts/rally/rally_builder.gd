extends Node3D
## Murkholm Fen places and stage furniture from the rally kit (tools/blender/rally/rally_kit.py), built once on the
## main thread after the world (RallyWorld.setup defers build() so the dressing exclusions are registered before the
## dressing snapshot them):
##   service park: arch over Fen Gate Road, team tents, recovery trucks, tyre stacks, hay bales, flags, a stand;
##   Old Hollin Sawmill: shed, flume and turning water wheel, log stacks, the fen hut;
##   stage signs at every stage start / finish, ford gauges at every ford, log corduroy over the causeways;
##   spectator areas at the jumps and around the rallycross: tape lines on posts, hay bales, stands.
## Repeated props are MultiMeshes per site; big props get box colliders (layer 1); people and tape have none.
## `spectators` lists the standing places for the pedestrian crowd (pedestrian_manager._build_rally_spots).

const PropLibrary := preload("res://scripts/world/prop_library.gd")
const Rules := preload("res://scripts/world/dressing_rules.gd")
const RL := preload("res://scripts/rally/rally_layout.gd")

const FAR := 650.0            # visibility range of the big props
const NEAR := 260.0           # small props (tyres, posts, flags, bales)
const TAPE_H := 0.95
const TAPE_W := 0.07
const WHEEL_SPEED := 0.55     # rad/s
## Service arch banner text: height and offset from the banner centre plane (both faces).
const ARCH_TEXT_Y := 4.62
const ARCH_TEXT_Z := 0.14
## Props that block cars (box from the prop bounds, shrunk a little).
const SOLID := {"Sawmill_Shed": true, "Hut_Fen": true, "Recovery_Truck": true, "Log_Stack": true, "Service_Tent": true,
	"Spectator_Stand": true, "Sawmill_Flume": true}
const SMALL := {"Tyre_Stack": true, "Tape_Post": true, "Flag_Marker": true, "Hay_Bale_Round": true, "Ford_Gauge": true}

var world: Node3D
var data: WorldData
var net: RoadNetwork
## Standing places for spectators: {"pos": Vector3, "yaw": float (faces the action), "kind": "stand" | "phone" | "talk"}.
var spectators: Array = []
## Placed props: site -> prop name -> Array[Transform3D] (also read by the tests).
var placed: Dictionary = {}
var wheel: Node3D
var built := false
## Lamp heads of the service park posts (the lamp pool lights them after dusk like the settlement lamps).
var lamp_heads: Array[Transform3D] = []
var _tapes: Dictionary = {}   # site -> PackedVector3Array of segment pairs
var _rng := RandomNumberGenerator.new()


func build(w: Node3D) -> void:
	if built:
		return
	built = true
	world = w
	data = w.get("data")
	net = data.network
	_rng.seed = 90417
	var t0 := Time.get_ticks_msec()
	_service_park()
	_sawmill()
	_stage_signs()
	_fords()
	_corduroy()
	_jumps()
	_rallycross()
	_commit()
	var n := 0
	for site: String in placed:
		for nm: String in placed[site]:
			n += (placed[site][nm] as Array).size()
	print("[rally] places: %d props, %d spectator spots, %d sites in %d ms" % [n, spectators.size(), placed.size(), Time.get_ticks_msec() - t0])


# ------------------------------------------------------------------ helpers

func _y(x: float, z: float) -> float:
	return data.height_at(x, z)


func _wet(x: float, z: float) -> bool:
	return float(world.call("water_level_at", x, z)) > _y(x, z) - 0.05


## Clear of every road edge by `clear` metres and dry.
func _free(x: float, z: float, clear: float) -> bool:
	return net.edge_clearance(Vector3(x, 0.0, z), clear + 12.0) > clear and not _wet(x, z)


## Yaw that turns a prop's front (-Z) towards `d` (xz direction).
static func _face(d: Vector2) -> float:
	return atan2(-d.x, -d.y)


func _put(site: String, nm: String, x: float, z: float, yaw: float, clear := -1.0, lift := 0.0, scale := Vector3.ONE) -> bool:
	if clear >= 0.0 and not _free(x, z, clear):
		return false
	var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(scale), Vector3(x, _y(x, z) + lift, z))
	_add(site, nm, xf)
	return true


func _add(site: String, nm: String, xf: Transform3D) -> void:
	if not placed.has(site):
		placed[site] = {}
	var d: Dictionary = placed[site]
	if not d.has(nm):
		d[nm] = []
	(d[nm] as Array).append(xf)
	var bb := PropLibrary.aabb(nm)
	var r := maxf(bb.size.x, bb.size.z) * 0.55
	Rules.register_exclusion(xf.origin.x, xf.origin.z, r + 0.6, r + 3.0)


func _spot(pos: Vector3, look: Vector3, kind := "") -> void:
	var k := kind
	if k == "":
		k = "phone" if _rng.randf() < 0.3 else "stand"
	spectators.append({"pos": pos, "yaw": _face(Vector2(look.x - pos.x, look.z - pos.z)), "kind": k})


func _road_xf(r: RoadNetwork.Road, s: float, off: float) -> Vector3:
	var p := r.surface_point(s, off)
	return Vector3(p.x, _y(p.x, p.z), p.z)


func _features(kind: String) -> Array:
	var out: Array = []
	for f: Dictionary in (data.meta.get("rally", {}) as Dictionary).get("features", []):
		if f["kind"] == kind:
			out.append(f)
	return out


## Side (+1 right / -1 left) of road r at s whose ground at `off` is dry and closest to the road height.
func _dry_side(r: RoadNetwork.Road, s: float, off: float) -> int:
	var best := 1
	var bd := INF
	for sd: int in [1, -1]:
		var p := r.surface_point(s, off * sd)
		var cost := absf(_y(p.x, p.z) - r.point_at(s).y) + (100.0 if _wet(p.x, p.z) else 0.0) \
			+ (50.0 if net.edge_clearance(p, 30.0) < 1.5 else 0.0)
		if cost < bd:
			bd = cost
			best = sd
	return best


## A tape line on posts along road r from s0 to s1 at lateral `off`, with spectators `behind` metres further out.
func _tape_line(site: String, r: RoadNetwork.Road, s0: float, s1: float, off: float, behind: float, crowd: float, look_s := NAN) -> void:
	var prev := Vector3.INF
	var s := s0
	var segs: PackedVector3Array = _tapes.get(site, PackedVector3Array())
	while s <= s1:
		var p := r.surface_point(s, off)
		if not _free(p.x, p.z, 0.8):
			prev = Vector3.INF
			s += 5.0
			continue
		var q := Vector3(p.x, _y(p.x, p.z), p.z)
		_add(site, "Tape_Post", Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), q))
		if prev != Vector3.INF and prev.distance_to(q) < 7.0:
			segs.append(prev + Vector3.UP * TAPE_H)
			segs.append(q + Vector3.UP * TAPE_H)
		prev = q
		if _rng.randf() < crowd:
			var b := r.surface_point(s + _rng.randf_range(-1.5, 1.5), off + signf(off) * (behind + _rng.randf_range(0.0, 2.5)))
			if _free(b.x, b.z, 1.0):
				var look := r.point_at(look_s if not is_nan(look_s) else s)
				if _rng.randf() < 0.2:
					_spot(Vector3(b.x, _y(b.x, b.z), b.z), look, "talk")
				else:
					_spot(Vector3(b.x, _y(b.x, b.z), b.z), look)
		s += 5.0
	_tapes[site] = segs


# ------------------------------------------------------------------ sites

func _service_park() -> void:
	var c2 := Vector2(RL.SERVICE_PARK["pos"][0], RL.SERVICE_PARK["pos"][1])
	var rad: float = RL.SERVICE_PARK["radius"]
	var site := "service_park"
	# The arch over Fen Gate Road where it reaches the park.
	var entry := net.get_road("mire_entry_s")
	if entry != null:
		var s := entry.length - 48.0
		var p := entry.point_at(s)
		var t := entry.flat_tangent_at(s)
		var xf := Transform3D(Basis(Vector3.UP, _face(Vector2(t.x, t.z))), Vector3(p.x, p.y - 0.05, p.z))
		_add(site, "Service_Arch", xf)
		# The banner reads both ways.
		for sd: float in [1.0, -1.0]:
			var bl := Label3D.new()
			bl.text = "MURKHOLM SERVICE PARK"
			bl.font_size = 96
			bl.pixel_size = 0.0045
			bl.outline_size = 0
			bl.modulate = Color(0.1, 0.08, 0.06)
			bl.shaded = true
			bl.double_sided = false
			bl.visibility_range_end = 200.0
			bl.basis = xf.basis * Basis(Vector3.UP, 0.0 if sd > 0.0 else PI)
			bl.position = xf * Vector3(0.0, ARCH_TEXT_Y, ARCH_TEXT_Z * sd)
			add_child(bl)
		for k in 8:
			var sd := -1.0 if k % 2 == 0 else 1.0
			var b := entry.surface_point(s - 6.0 - (k / 2) * 3.5, sd * (entry.width * 0.5 + 2.5 + _rng.randf_range(0.0, 1.5)))
			if _free(b.x, b.z, 1.0):
				_spot(Vector3(b.x, _y(b.x, b.z), b.z), entry.point_at(s - 8.0))
	# Team tents in an arc facing the middle, a recovery truck and tyre stacks by each, bales and flags round the edge.
	var tents := 0
	for k in 9:
		if tents >= 5:
			break
		var a := deg_to_rad(150.0 + k * 22.0)
		var p2 := c2 + Vector2(cos(a), sin(a)) * rad * 0.62
		if not _put(site, "Service_Tent", p2.x, p2.y, _face(c2 - p2), 3.5):
			continue
		tents += 1
		var side := Vector2(-sin(a), cos(a))
		var ts := p2 + side * 4.2 + (c2 - p2).normalized() * 1.0
		for j in 3:
			var o := ts + side * j * 0.85
			_put(site, "Tyre_Stack", o.x, o.y, _rng.randf() * TAU, 0.5, 0.0)
		_add_circle_spot(Vector3(p2.x, _y(p2.x, p2.y), p2.y) + Vector3((c2 - p2).normalized().x, 0, (c2 - p2).normalized().y) * 4.5)
	for k in 3:
		var a2 := deg_to_rad(110.0 + k * 85.0)
		var p3 := c2 + Vector2(cos(a2), sin(a2)) * rad * 0.3
		_put(site, "Recovery_Truck", p3.x, p3.y, a2 + PI * 0.5, 3.0)
	for k in 26:
		var a3 := TAU * k / 26.0
		var p4 := c2 + Vector2(cos(a3), sin(a3)) * (rad + 2.0)
		if k % 3 == 0:
			_put(site, "Flag_Marker", p4.x, p4.y, a3, 1.0)
		else:
			_put(site, "Hay_Bale_Round", p4.x, p4.y, a3 + PI * 0.5, 1.0)
	# Lamp posts round the park, heads over the tents and the trucks: lit at night by the lamp pool.
	for k in 7:
		var a5 := deg_to_rad(28.0 + k * 51.4)
		var p5 := c2 + Vector2(cos(a5), sin(a5)) * rad * 0.84
		var yaw := _face(c2 - p5)
		if _put(site, "Lamp_Street", p5.x, p5.y, yaw, 1.4):
			var base := Vector3(p5.x, _y(p5.x, p5.y), p5.y)
			var to_c := Vector3(c2.x - p5.x, 0.0, c2.y - p5.y).normalized()
			lamp_heads.append(Transform3D(Basis.looking_at(to_c, Vector3.UP), Transform3D(Basis(Vector3.UP, yaw), base) * Vector3(0.0, 6.2, -1.75)))
	# A stand on the park edge looking at the stage road.
	var loop := net.get_road("mire_loop")
	if loop != null:
		var near := _nearest_s(loop, Vector3(c2.x, 0, c2.y))
		_stand(site, loop, near + 30.0, 14.0)


func _add_circle_spot(c: Vector3) -> void:
	var n := 2 + _rng.randi() % 2
	var a0 := _rng.randf() * TAU
	for k in n:
		var a := a0 + TAU * k / n
		var m := c + Vector3(cos(a), 0.0, sin(a)) * 0.8
		m.y = _y(m.x, m.z)
		spectators.append({"pos": m, "yaw": _face(Vector2(c.x - m.x, c.z - m.z)), "kind": "talk"})


## A spectator stand beside road r at s (the dry side, `off` from the centre) facing the road, with people.
func _stand(site: String, r: RoadNetwork.Road, s: float, off: float) -> void:
	var sd := _dry_side(r, s, off)
	for tries in 4:
		var p := r.surface_point(s + tries * 9.0, off * sd)
		var look := r.point_at(s + tries * 9.0)
		var yaw := _face(Vector2(look.x - p.x, look.z - p.z))
		if _put(site, "Spectator_Stand", p.x, p.z, yaw, 3.5):
			var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
			var rt := Vector3(fwd.z, 0.0, -fwd.x)
			for k in 7:
				var q := Vector3(p.x, 0.0, p.z) + rt * _rng.randf_range(-2.6, 2.6) - fwd * _rng.randf_range(-0.3, 0.6) + fwd * 2.2
				q.y = _y(q.x, q.z)
				_spot(q, look)
			return


func _nearest_s(r: RoadNetwork.Road, p: Vector3) -> float:
	var best := INF
	var bi := 0
	for i in r.pos.size():
		var d := Vector2(r.pos[i].x - p.x, r.pos[i].z - p.z).length_squared()
		if d < best:
			best = d
			bi = i
	return bi * r.ds


func _sawmill() -> void:
	var c := Vector2(RL.SAWMILL["pos"][0], RL.SAWMILL["pos"][1])
	var yaw: float = RL.SAWMILL["yaw"]
	var site := "sawmill"
	var b := Basis(Vector3.UP, yaw)
	var y0 := _y(c.x, c.y)
	var at := func(lx: float, lz: float) -> Vector3:
		var v := b * Vector3(lx, 0.0, lz)
		return Vector3(c.x + v.x, 0.0, c.y + v.z)
	_add(site, "Sawmill_Shed", Transform3D(b, Vector3(c.x, y0, c.y)))
	var fl: Vector3 = at.call(12.4, 0.0)
	_add(site, "Sawmill_Flume", Transform3D(b, Vector3(fl.x, _y(fl.x, fl.z), fl.z)))
	var wp: Vector3 = at.call(12.4, 7.4)
	wheel = Node3D.new()
	wheel.name = "SawmillWheel"
	wheel.position = Vector3(wp.x, maxf(_y(wp.x, wp.z), y0 - 0.5) + 2.45, wp.z)
	wheel.basis = b
	var wm := MeshInstance3D.new()
	wm.mesh = PropLibrary.mesh("Sawmill_Wheel")
	wm.visibility_range_end = FAR
	wheel.add_child(wm)
	add_child(wheel)
	Rules.register_exclusion(wp.x, wp.z, 3.5, 5.0)
	for spec: Array in [[-5.0, 9.5, 0.1], [4.5, 10.5, -0.15], [-14.0, -1.5, 1.45], [-14.5, 4.0, 1.6]]:
		var lp: Vector3 = at.call(spec[0], spec[1])
		_add(site, "Log_Stack", Transform3D(Basis(Vector3.UP, yaw + float(spec[2])), Vector3(lp.x, _y(lp.x, lp.z), lp.z)))
	var hp: Vector3 = at.call(-6.0, -17.0)
	_add(site, "Hut_Fen", Transform3D(Basis(Vector3.UP, yaw + PI * 0.5), Vector3(hp.x, _y(hp.x, hp.z), hp.z)))
	for k in 5:
		var lg: Vector3 = at.call(_rng.randf_range(-16.0, 16.0), _rng.randf_range(14.0, 20.0))
		if _free(lg.x, lg.z, 3.0):
			_add(site, "Log_Fallen", Transform3D(Basis(Vector3.UP, yaw + PI * 0.5 + _rng.randf_range(-0.25, 0.25)), Vector3(lg.x, _y(lg.x, lg.z), lg.z)))
	set_process(true)


## Stage boards before each stage start and after each finish (the right-hand verge).
func _stage_signs() -> void:
	var stages: Array = (data.meta.get("rally", {}) as Dictionary).get("stages", [])
	for st: Dictionary in stages:
		var r := net.get_road(st["road"])
		if r == null:
			continue
		var nm := String(st["name"])
		for spec: Array in [[float(st["s0"]) - 60.0, nm.get_slice(" ", 0), "START"], [float(st["s1"]) + 30.0, nm.get_slice(" ", 0), "FINISH"]]:
			var s: float = spec[0]
			for tries in 6:
				var ss := s - tries * 6.0
				var sd := 1 if tries % 2 == 0 else -1
				var p := r.surface_point(ss, sd * (r.width * 0.5 + 2.2))
				var t := r.flat_tangent_at(ss)
				# The board faces oncoming cars (its front, -Z, against the travel direction).
				var yaw := _face(Vector2(-t.x, -t.z))
				if _put("signs", "Stage_Sign", p.x, p.z, yaw, 0.8):
					_sign_label(Vector3(p.x, _y(p.x, p.z), p.z), yaw, "%s\n%s" % [spec[1], spec[2]],
						nm.substr(nm.find(" ") + 1).to_upper() if spec[2] == "START" else "")
					break


func _sign_label(base: Vector3, yaw: float, big: String, small: String) -> void:
	var l := Label3D.new()
	l.text = big if small == "" else big + "\n" + small
	l.font_size = 64
	l.outline_size = 0
	l.pixel_size = 0.0042
	l.modulate = Color(0.08, 0.07, 0.06)
	l.double_sided = false
	l.no_depth_test = false
	l.shaded = true
	l.visibility_range_end = 120.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	l.position = base + Vector3.UP * 1.95 + fwd * 0.14
	# Label3D text reads from +Z: turn it to the board's front (-Z).
	l.basis = Basis(Vector3.UP, yaw + PI)
	add_child(l)


## Depth gauges on both banks of every ford (at the middle of the wet run).
func _fords() -> void:
	for f: Dictionary in _features("ford"):
		var r := net.get_road(f["road"])
		if r == null:
			continue
		var s := (float(f["s0"]) + float(f["s1"])) * 0.5
		for sd: float in [-1.0, 1.0]:
			for off: float in [0.6, 1.2, 2.0, 3.0]:
				var p := r.surface_point(s + sd * 2.0, sd * (r.width * 0.5 + r.shoulder + off))
				if net.edge_clearance(p, 20.0) > 0.3:
					var t := r.flat_tangent_at(s)
					var bed := minf(_y(p.x, p.z), r.point_at(s).y)
					_add("fords", "Ford_Gauge", Transform3D(Basis(Vector3.UP, _face(Vector2(-t.x, -t.z) * sd)), Vector3(p.x, bed - 0.1, p.z)))
					break


## Log corduroy over the causeways: 4 m tiles following the road (pitch included), log tops just above the deck.
func _corduroy() -> void:
	for f: Dictionary in _features("corduroy"):
		var r := net.get_road(f["road"])
		if r == null:
			continue
		var sx := (r.width + 0.5) / 6.56
		var s := float(f["s0"]) + 2.0
		while s <= float(f["s1"]) - 2.0:
			var p := r.point_at(s)
			var t := r.tangent_at(s)
			var z := -t
			var x := Vector3.UP.cross(z).normalized()
			var y := z.cross(x).normalized()
			_add("corduroy_%s" % f["road"], "Corduroy_Section", Transform3D(Basis(x * sx, y, z), p - Vector3.UP * 0.1))
			s += 4.0


## Jumps: a tape line along the landing on the dry side, a crowd behind it, a stand at the bigger ones.
func _jumps() -> void:
	var k := 0
	for f: Dictionary in _features("jump"):
		var r := net.get_road(f["road"])
		if r == null:
			continue
		var site := "jump_%d" % k
		k += 1
		var crest := float(f["s"])
		var sd := _dry_side(r, crest + 10.0, r.width * 0.5 + 6.0)
		var off := sd * (r.width * 0.5 + 3.2)
		_tape_line(site, r, crest - 30.0, crest + 40.0, off, 1.6, 0.75, crest)
		var o2 := -off
		_tape_line(site, r, crest - 10.0, crest + 20.0, o2, 1.6, 0.35, crest)
		if float(f.get("h", 0.0)) >= 1.0:
			_stand(site, r, crest + 22.0, r.width * 0.5 + 11.0)


## Rallycross: hay bales on the inside of the corners, tape and crowds on the outside, two stands by the start.
func _rallycross() -> void:
	var r := net.get_road("mire_cross")
	if r == null:
		return
	var site := "rallycross"
	var ctr := Vector3.ZERO
	for p: Vector3 in r.pos:
		ctr += p
	ctr /= float(r.pos.size())
	var start := _nearest_s(r, Vector3(RL.RALLYCROSS["start"][0], 0, RL.RALLYCROSS["start"][1]))
	var s := 0.0
	while s < r.length:
		var rt := r.right_at(s)
		var to_c := Vector3(ctr.x - r.point_at(s).x, 0.0, ctr.z - r.point_at(s).z)
		var inside := 1.0 if rt.dot(to_c) > 0.0 else -1.0
		var turn := r.flat_tangent_at(s - 8.0).cross(r.flat_tangent_at(s + 8.0)).y
		if absf(turn) > 0.12:
			# Bales on the apex side of a corner.
			var apex := -signf(turn)
			var p := r.surface_point(s, apex * (r.width * 0.5 + 1.3))
			_put(site, "Hay_Bale_Round", p.x, p.z, _face(Vector2(r.flat_tangent_at(s).x, r.flat_tangent_at(s).z)) + PI * 0.5, 0.4)
		s += 9.0
	for k in 7:
		var a := fposmod(start + 60.0 + k * r.length / 7.0, r.length)
		var rt2 := r.right_at(a)
		var to_c2 := Vector3(ctr.x - r.point_at(a).x, 0.0, ctr.z - r.point_at(a).z)
		var outside := -1.0 if rt2.dot(to_c2) > 0.0 else 1.0
		_tape_line(site, r, a, a + 36.0, outside * (r.width * 0.5 + 4.0), 1.5, 0.7, a + 18.0)
	_stand(site, r, start - 25.0, r.width * 0.5 + 12.0)
	_stand(site, r, start + r.length * 0.5, r.width * 0.5 + 12.0)


# ------------------------------------------------------------------ nodes

func _commit() -> void:
	for site: String in placed:
		var d: Dictionary = placed[site]
		for nm: String in d:
			var xfs: Array = d[nm]
			var mesh := PropLibrary.mesh(nm)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = xfs.size()
			var org: Vector3 = (xfs[0] as Transform3D).origin
			for i in xfs.size():
				var xf: Transform3D = xfs[i]
				mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - org))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s_%s" % [site, nm]
			mmi.multimesh = mm
			mmi.position = org
			var small := SMALL.has(nm)
			mmi.visibility_range_end = NEAR if small else FAR
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if small else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mmi)
			if SOLID.has(nm) or nm == "Service_Arch" or nm == "Lamp_Street":
				_colliders(nm, xfs)
	for site: String in _tapes:
		var segs: PackedVector3Array = _tapes[site]
		if segs.size() >= 2:
			add_child(_tape_mesh(site, segs))


func _colliders(nm: String, xfs: Array) -> void:
	var bb := PropLibrary.aabb(nm)
	var body := StaticBody3D.new()
	body.name = "Solid_%s" % nm
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for xf: Transform3D in xfs:
		var boxes: Array = []
		if nm == "Service_Arch":
			# Only the two towers: the road passes between them.
			boxes.append(AABB(Vector3(bb.position.x, 0.0, -0.55), Vector3(1.0, 5.0, 1.1)))
			boxes.append(AABB(Vector3(bb.end.x - 1.0, 0.0, -0.55), Vector3(1.0, 5.0, 1.1)))
		elif nm == "Lamp_Street":
			boxes.append(AABB(Vector3(-0.14, 0.0, -0.14), Vector3(0.28, 6.0, 0.28)))
		else:
			boxes.append(bb.grow(-0.08))
		for box: AABB in boxes:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = box.size
			cs.shape = sh
			cs.transform = xf * Transform3D(Basis.IDENTITY, box.get_center())
			body.add_child(cs)


## Red and white tape strips between the posts (segment pairs), both faces, no collision.
func _tape_mesh(site: String, segs: PackedVector3Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, segs.size() - 1, 2):
		var a := segs[i]
		var b := segs[i + 1]
		var n := maxi(int(a.distance_to(b) / 0.9), 1)
		for k in n:
			var p0 := a.lerp(b, float(k) / n) - Vector3.UP * sin(PI * float(k) / n) * 0.08
			var p1 := a.lerp(b, float(k + 1) / n) - Vector3.UP * sin(PI * float(k + 1) / n) * 0.08
			var col := Color(0.82, 0.08, 0.06) if k % 2 == 0 else Color(0.92, 0.92, 0.9)
			var up := Vector3.UP * TAPE_W
			st.set_color(col)
			for v: Vector3 in [p0, p1, p1 + up, p0, p1 + up, p0 + up]:
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Tape_%s" % site
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.7
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = NEAR
	return mi


func _ready() -> void:
	set_process(false)


func _process(dt: float) -> void:
	if wheel == null:
		set_process(false)
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.global_position.distance_squared_to(wheel.global_position) < 300.0 * 300.0:
		wheel.rotate_object_local(Vector3.RIGHT, -WHEEL_SPEED * dt)
