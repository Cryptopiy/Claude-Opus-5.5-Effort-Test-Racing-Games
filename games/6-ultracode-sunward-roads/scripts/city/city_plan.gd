extends RefCounted
## Velmora build plan (deterministic, from the baked road network + CityLayout): lots along the street fronts,
## generic buildings (box parts with roofs, see tools/bake_city.gd for the meshes), hero buildings, Southgate
## houses (kit props), street lamps, signal posts and heads, parking spots and roof props. tools/bake_city.gd
## runs it once and writes data/city/city.json; the game only reads that file (scripts/city/city_buildings.gd).
##
## Method: an occupancy grid (CELL m) over the city box marks streets (kerb + sidewalk + margin), nodes, squares,
## parks, heroes, water and everything outside the outline. Then every street side is walked from end to end and
## plots of a district-dependent width are cut along it; a plot becomes a building of a district-dependent depth
## (tried deep, then shallower) where its footprint is still free, so blocks fill from their fronts and corners
## stay clear of the cross streets.

const CityLayout := preload("res://scripts/city/city_layout.gd")
const PropLibrary := preload("res://scripts/world/prop_library.gd")

const CELL := 1.0
enum Occ { FREE, STREET, SQUARE, PARK, HERO, BUILT, OUT }

## Wall styles (city_building.gdshader): window pattern of a facade.
enum Style { BLANK, HOMES, OFFICE, OLD, CURTAIN, SHED }

## Per district: plot width / depth ranges (m), setback from the sidewalk, gap between buildings, floors, floor
## height, wall sets with weights, roof kind, ground-floor shop share.
const DIST := {
	"downtown": {"w": [18.0, 30.0], "d": [22.0, 38.0], "set": 0.3, "gap": [0.0, 0.0], "floors": [5, 10], "fh": 3.6,
		"walls": ["concrete", "stone_block", "plaster", "brick", "concrete"], "roof": "flat", "shop": 0.85,
		"style": Style.OFFICE},
	"old": {"w": [9.0, 16.0], "d": [11.0, 16.0], "set": 0.2, "gap": [0.0, 0.0], "floors": [2, 4], "fh": 3.3,
		"walls": ["plaster", "plaster", "plaster", "stone_block", "brick"], "roof": "pitched", "shop": 0.55,
		"style": Style.OLD},
	"residential": {"w": [16.0, 30.0], "d": [11.0, 15.0], "set": 2.5, "gap": [3.0, 8.0], "floors": [3, 7], "fh": 3.0,
		"walls": ["plaster", "brick", "concrete", "plaster", "stucco"], "roof": "flat", "shop": 0.2,
		"style": Style.HOMES},
	"yards": {"w": [22.0, 40.0], "d": [16.0, 30.0], "set": 5.0, "gap": [4.0, 9.0], "floors": [1, 1], "fh": 8.0,
		"walls": ["metal_corrugated", "brick", "concrete", "metal_corrugated"], "roof": "shed", "shop": 0.0,
		"style": Style.SHED},
	"southgate": {"w": [11.0, 15.0], "d": [10.0, 14.0], "set": 4.5, "gap": [3.0, 7.0], "floors": [1, 2], "fh": 3.0,
		"walls": ["plaster"], "roof": "house", "shop": 0.0, "style": Style.HOMES},
}
const TINTS := {
	"plaster": [Color(0.93, 0.88, 0.76), Color(0.9, 0.78, 0.6), Color(0.86, 0.68, 0.6), Color(0.94, 0.93, 0.9),
		Color(0.9, 0.86, 0.66), Color(0.78, 0.82, 0.84), Color(0.84, 0.74, 0.62), Color(0.75, 0.8, 0.72)],
	"stucco": [Color(0.95, 0.94, 0.9), Color(0.9, 0.88, 0.82), Color(0.88, 0.84, 0.76)],
	"brick": [Color(0.62, 0.34, 0.26), Color(0.48, 0.27, 0.22), Color(0.76, 0.64, 0.46), Color(0.58, 0.4, 0.32)],
	"concrete": [Color(0.74, 0.73, 0.7), Color(0.66, 0.66, 0.65), Color(0.8, 0.77, 0.7), Color(0.6, 0.62, 0.64)],
	"stone_block": [Color(0.8, 0.74, 0.62), Color(0.7, 0.68, 0.64), Color(0.84, 0.8, 0.7)],
	"metal_corrugated": [Color(0.62, 0.66, 0.68), Color(0.46, 0.56, 0.6), Color(0.7, 0.62, 0.5), Color(0.56, 0.6, 0.52)],
}
const ROOF_SETS := {"gable": ["roof_tile", "roof_tile", "roof_slate"], "shed": ["metal_corrugated"]}
## Downtown towers: centre of the high-rise cluster, count, height range, spacing.
const TOWER_CENTRE := Vector2(-40.0, -95.0)
const TOWER_MAX := 9
const TOWER_SPACING := 55.0
## Houses of Southgate (buildings kit props).
const HOUSES := ["House_Cottage_A", "House_Cottage_B", "House_Townhouse", "House_Cottage_A", "House_Chalet"]
## Hero buildings: kit object, LANDMARKS id (position), or "auto" (picked from the downtown plots).
const HEROES := {"crown_tower": "Hero_Crown_Tower", "town_hall": "Hero_Town_Hall", "cathedral": "Hero_Cathedral",
	"station": "Hero_Station", "theatre": "Hero_Theatre", "mall": "Hero_Galleria", "hospital": "Hero_Hospital",
	"arena": "Hero_Arena", "museum": "Hero_Museum", "school": "Hero_School"}
const LAMP_STEP := {7: 32.0, 8: 32.0, 9: 30.0, 10: 26.0, 11: 30.0}

var wd: WorldData
var net: RoadNetwork
var ox := 0.0
var oz := 0.0
var gw := 0
var gh := 0
var occ := PackedByteArray()
var outline := PackedVector2Array()

var buildings: Array = []
var houses: Array = []
var heroes: Array = []
var lamps: Array = []
var signal_posts: Array = []
var parking: Array = []
var props: Array = []
var log_lines: PackedStringArray = []


func build(w: WorldData) -> void:
	wd = w
	net = w.network
	outline = CityLayout.outline()
	var box := Rect2(outline[0], Vector2.ZERO)
	for p in outline:
		box = box.expand(p)
	box = box.grow(10.0)
	ox = box.position.x
	oz = box.position.y
	gw = int(ceil(box.size.x / CELL))
	gh = int(ceil(box.size.y / CELL))
	occ.resize(gw * gh)
	occ.fill(Occ.FREE)
	_mark_outside()
	_mark_streets()
	_mark_squares()
	_place_heroes()
	_walk_fronts()
	_pick_towers()
	_place_street_furniture()
	_place_signals()
	_place_parking()
	log_lines.append("towers %d" % buildings.filter(func(b: Dictionary) -> bool: return b.get("tower", false)).size())
	var per := {}
	for b: Dictionary in buildings:
		per[b["dist"]] = int(per.get(b["dist"], 0)) + 1
	log_lines.append("buildings %d %s, houses %d, heroes %d, lamps %d, signal posts %d, parking spots %d, props %d" % [
		buildings.size(), str(per), houses.size(), heroes.size(), lamps.size(), signal_posts.size(), parking.size(),
		props.size()])


# ------------------------------------------------------------------ grid

func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor((x - ox) / CELL)), int(floor((z - oz) / CELL)))


func occ_at(x: float, z: float) -> int:
	var c := _cell(x, z)
	if c.x < 0 or c.y < 0 or c.x >= gw or c.y >= gh:
		return Occ.OUT
	return occ[c.y * gw + c.x]


func _mark(c: Vector2i, v: int, only_free := false) -> void:
	if c.x < 0 or c.y < 0 or c.x >= gw or c.y >= gh:
		return
	var i := c.y * gw + c.x
	if only_free and occ[i] != Occ.FREE:
		return
	occ[i] = v


func _disc(p: Vector2, r: float, v: int, only_free := false) -> void:
	var c0 := _cell(p.x - r, p.y - r)
	var c1 := _cell(p.x + r, p.y + r)
	for j in range(c0.y, c1.y + 1):
		for i in range(c0.x, c1.x + 1):
			var q := Vector2(ox + (i + 0.5) * CELL, oz + (j + 0.5) * CELL)
			if q.distance_squared_to(p) <= r * r:
				_mark(Vector2i(i, j), v, only_free)


func _poly(pts: PackedVector2Array, v: int, grow := 0.0) -> void:
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	box = box.grow(grow + CELL)
	var c0 := _cell(box.position.x, box.position.y)
	var c1 := _cell(box.end.x, box.end.y)
	for j in range(c0.y, c1.y + 1):
		for i in range(c0.x, c1.x + 1):
			var q := Vector2(ox + (i + 0.5) * CELL, oz + (j + 0.5) * CELL)
			if CityLayout.polygon_distance(q, pts) <= grow:
				_mark(Vector2i(i, j), v)


static func _pts(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Array in arr:
		out.append(Vector2(q[0], q[1]))
	return out


func _mark_outside() -> void:
	for j in gh:
		for i in gw:
			var q := Vector2(ox + (i + 0.5) * CELL, oz + (j + 0.5) * CELL)
			var d := CityLayout.polygon_distance(q, outline)
			if d > -12.0:
				occ[j * gw + i] = Occ.OUT
				continue
			# water and anything off the levelled ground
			var h := wd.height_at(q.x, q.y)
			if absf(h - CityLayout.ground_y(q.x, q.y)) > 1.2:
				occ[j * gw + i] = Occ.OUT


func _mark_streets() -> void:
	var box := Rect2(Vector2(ox, oz), Vector2(gw, gh) * CELL)
	for r: RoadNetwork.Road in net.roads:
		var near := false
		for p in r.pos:
			if box.has_point(Vector2(p.x, p.z)):
				near = true
				break
		if not near:
			continue
		var rad := r.kerb_hw() + r.walk - 0.2 if r.city else r.width * 0.5 + r.shoulder + 5.0
		for k in r.pos.size():
			var p := r.pos[k]
			_disc(Vector2(p.x, p.z), rad, Occ.STREET)
			if k + 1 < r.pos.size():
				var q := r.pos[k + 1]
				_disc(Vector2((p.x + q.x) * 0.5, (p.z + q.z) * 0.5), rad, Occ.STREET)
	for nd: Dictionary in net.nodes:
		var c := Vector2(float(nd["pos"][0]), float(nd["pos"][2]))
		if int(nd["kind"]) == CityLayout.Kind.ROUNDABOUT:
			_disc(c, float(nd["r"]) + 9.0, Occ.STREET)
		else:
			# the junction box: a band from the centre to every arm mouth, a disc for the corner sidewalks
			var widest := 0.0
			for arm: Dictionary in nd["arms"]:
				var r := net.get_road(String(arm["road"]))
				var a := (r.kerb_hw() + r.walk if r != null and r.city else float(arm["hw"]) + 3.0) - 0.2
				widest = maxf(widest, a)
				var m := Vector2(float(arm["pos"][0]), float(arm["pos"][2]))
				var n := int(ceil(c.distance_to(m) / 1.5)) + 1
				for k in n + 1:
					_disc(c.lerp(m, float(k) / n), a, Occ.STREET)
			_disc(c, widest * 1.3, Occ.STREET)


func _mark_squares() -> void:
	for sq: Dictionary in CityLayout.SQUARES:
		_poly(_pts(sq["poly"]), Occ.PARK if sq["kind"] == "park" else Occ.SQUARE)
	for d: Dictionary in CityLayout.DISTRICTS:
		if d["id"] == "park":
			_poly(_pts(d["poly"]), Occ.PARK)


func district(x: float, z: float) -> String:
	return String(CityLayout.district_at(Vector2(x, z)).get("id", ""))


# ------------------------------------------------------------------ footprints

## Rectangle (centre c, unit axis t along its width w, depth d) free on the grid (shrunk by `shrink`).
func _free(c: Vector2, t: Vector2, w: float, d: float, shrink := 0.5) -> bool:
	var n := Vector2(-t.y, t.x)
	var nw := maxi(2, int(ceil((w - 2.0 * shrink) / 1.5)))
	var nd := maxi(2, int(ceil((d - 2.0 * shrink) / 1.5)))
	for a in nw + 1:
		for b in nd + 1:
			var u := -w * 0.5 + shrink + (w - 2.0 * shrink) * a / nw
			var v := -d * 0.5 + shrink + (d - 2.0 * shrink) * b / nd
			var q := c + t * u + n * v
			if occ_at(q.x, q.y) != Occ.FREE:
				return false
	return true


func _claim(c: Vector2, t: Vector2, w: float, d: float, v: int) -> void:
	var n := Vector2(-t.y, t.x)
	var nw := int(ceil(w / 1.0))
	var nd := int(ceil(d / 1.0))
	for a in nw + 1:
		for b in nd + 1:
			var q := c + t * (-w * 0.5 + w * a / nw) + n * (-d * 0.5 + d * b / nd)
			_mark(_cell(q.x, q.y), v)


## Lowest (or highest: kit props with a floor at the origin and a plinth below) ground under a footprint.
func _ground(c: Vector2, t: Vector2, w: float, d: float, high := false) -> float:
	var n := Vector2(-t.y, t.x)
	var lo := INF
	var hi := -INF
	for su: float in [-0.5, 0.5]:
		for sv: float in [-0.5, 0.5]:
			var q := c + t * (w * su) + n * (d * sv)
			var h := wd.height_at(q.x, q.y)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi if high else lo


static func _rng(key: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(key)
	return r


# ------------------------------------------------------------------ heroes

func _place_heroes() -> void:
	var order: Array = []
	for lm: Dictionary in CityLayout.LANDMARKS:
		var nm: String = HEROES.get(lm["id"], "")
		if nm != "":
			var bb := PropLibrary.aabb(nm)
			order.append([-bb.size.x * bb.size.z, lm, nm])
	# biggest first: they have the fewest places to go
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for it: Array in order:
		var lm: Dictionary = it[1]
		var nm: String = it[2]
		var p := Vector2(float(lm["pos"][0]), float(lm["pos"][1]))
		var placed := {}
		for sc: float in [1.0, 0.88, 0.76, 0.66]:
			placed = _fit_hero(nm, p, sc)
			if not placed.is_empty():
				break
		if placed.is_empty():
			log_lines.append("hero %s does not fit near %s" % [nm, str(p)])
			continue
		placed["id"] = lm["id"]
		placed["label"] = lm["name"]
		heroes.append(placed)
		var q: Array = placed["p"]
		log_lines.append("hero %s at (%.0f, %.0f) scale %.2f, %.0f m from its landmark spot" % [nm, q[0], q[2],
			placed["s"], Vector2(q[0], q[2]).distance_to(p)])


## Searches outwards from the landmark spot (rings of 4 m up to 200 m) for a free footprint; the front (model -Z)
## faces the nearest city street, the other three quarter turns are tried too.
func _fit_hero(nm: String, p: Vector2, sc: float) -> Dictionary:
	var bb := PropLibrary.aabb(nm)
	var w := bb.size.x * sc
	var d := bb.size.z * sc
	var only_city := func(r: RoadNetwork.Road) -> bool: return r.city and r.rb_node == ""
	for ring in 126:
		var rad := ring * 4.0
		var n := maxi(1, int(TAU * rad / 4.0))
		for k in n:
			var c := p + Vector2.from_angle(TAU * k / n) * rad
			if occ_at(c.x, c.y) != Occ.FREE:
				continue
			var face := Vector2(0, -1)
			var hit := net.nearest(Vector3(c.x, 0, c.y), 250.0, only_city)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				var f: Vector3 = hit["forward"]
				var nrm := Vector2(-f.z, f.x)
				face = nrm if nrm.dot(Vector2(hp.x, hp.z) - c) > 0 else -nrm
			for turn in 4:
				var fr := face.rotated(PI * 0.5 * turn)
				var t := Vector2(-fr.y, fr.x)          # model +X in plan (front = fr)
				if _free(c, t, w + 2.0, d + 2.0, 0.6):
					_claim(c, t, w + 2.0, d + 2.0, Occ.HERO)
					var y := _ground(c, t, w, d, true)
					return {"name": nm, "p": [c.x, y, c.y], "yaw": atan2(-fr.x, -fr.y), "s": sc, "w": w, "d": d,
						"h": bb.size.y * sc}
	return {}


# ------------------------------------------------------------------ street fronts

func _walk_fronts() -> void:
	var roads: Array = []
	for r: RoadNetwork.Road in net.roads:
		if r.city and r.rb_node == "":
			roads.append(r)
	# main streets first: they get the corners
	roads.sort_custom(func(a: RoadNetwork.Road, b: RoadNetwork.Road) -> bool:
		return a.cls < b.cls if a.cls != b.cls else a.id < b.id)
	for r: RoadNetwork.Road in roads:
		for side: float in [1.0, -1.0]:
			_walk_side(r, side)


func _walk_side(r: RoadNetwork.Road, side: float) -> void:
	var rng := _rng("%s|%d" % [r.id, int(side)])
	var front := r.kerb_hw() + r.walk
	var s := 4.0
	while s < r.length - 6.0:
		var p := r.point_at(s)
		var dist := district(p.x, p.z)
		if not DIST.has(dist):
			s += 6.0
			continue
		var P: Dictionary = DIST[dist]
		var w := rng.randf_range(P["w"][0], P["w"][1])
		w = minf(w, r.length - 4.0 - s)
		if w < float(P["w"][0]) * 0.65:
			break
		var dmax := rng.randf_range(P["d"][0], P["d"][1])
		var w0 := w
		var placed := false
		# full plot first, then a narrower one (the next plot starts right after it)
		for wk: float in [1.0, 0.68]:
			w = w0 * wk
			if w < float(P["w"][0]) * 0.6:
				break
			var sc := s + w * 0.5
			var pc3 := r.point_at(sc)
			var f3 := r.flat_tangent_at(sc)
			var t := Vector2(f3.x, f3.z)
			var right := Vector2(-t.y, t.x) * side
			var pc := Vector2(pc3.x, pc3.z)
			for k: float in [1.0, 0.78, 0.6]:
				var dd := dmax * k
				if dd < 8.0:
					break
				var c := pc + right * (front + float(P["set"]) + dd * 0.5)
				if _free(c, t, w, dd):
					_claim(c, t, w, dd, Occ.BUILT)
					_make_building(r, dist, P, c, t, right, w, dd, rng)
					placed = true
					break
			if placed:
				break
		if placed:
			s += w + rng.randf_range(P["gap"][0], P["gap"][1])
		else:
			s += 3.0


func _make_building(r: RoadNetwork.Road, dist: String, P: Dictionary, c: Vector2, t: Vector2, face: Vector2,
		w: float, d: float, rng: RandomNumberGenerator) -> void:
	var y := _ground(c, t, w, d)
	# model frame: front (-Z) faces the street, +X along the street
	var yaw := atan2(-face.x, -face.y)
	if dist == "southgate":
		var nm: String = HOUSES[rng.randi() % HOUSES.size()]
		var bb := PropLibrary.aabb(nm)
		if bb.size.x > w + 1.0 or bb.size.z > d + 1.0:
			nm = "House_Cottage_A"
		houses.append({"name": nm, "p": [c.x, _ground(c, t, w, d, true), c.y], "yaw": yaw, "w": w, "d": d})
		return
	var walls: Array = P["walls"]
	var set_name: String = walls[rng.randi() % walls.size()]
	var tints: Array = TINTS.get(set_name, [Color(0.8, 0.8, 0.8)])
	var tint: Color = tints[rng.randi() % tints.size()]
	var floors := rng.randi_range(P["floors"][0], P["floors"][1])
	var fh := float(P["fh"])
	if dist == "residential" and r.cls >= CityLayout.STREET and rng.randf() < 0.35:
		floors = rng.randi_range(2, 3)
	if dist == "downtown" and r.cls == CityLayout.AVE:
		floors += 2
	var style: int = P["style"]
	var shop := rng.randf() < float(P["shop"]) and r.cls != CityLayout.RING
	var h := floors * fh + (1.2 if shop else 0.0)
	var roof := "flat"
	match String(P["roof"]):
		"pitched":
			roof = "gable" if rng.randf() < 0.65 else "hip"
		"shed":
			roof = "gable" if rng.randf() < 0.6 else "flat"
			h = rng.randf_range(7.0, 12.0)
			if set_name == "brick":
				floors = rng.randi_range(2, 3)
				h = floors * 4.0
				style = Style.HOMES
	var roof_sets: Array = ROOF_SETS["shed"] if dist == "yards" else ROOF_SETS["gable"]
	var b := {"p": [c.x, y, c.y], "yaw": yaw, "w": w, "d": d, "h": h, "dist": dist, "road": r.id,
		"set": set_name, "tint": [tint.r, tint.g, tint.b], "style": style, "fh": fh, "bay": rng.randf_range(2.6, 3.6),
		"shop": shop, "roof": roof, "roof_set": roof_sets[rng.randi() % roof_sets.size()],
		"rise": minf(w, d) * (0.32 if dist == "old" else 0.18), "parts": []}
	if dist == "yards" and set_name == "metal_corrugated":
		b["bay"] = 6.0
	buildings.append(b)


# ------------------------------------------------------------------ towers

## Turns the best downtown plots near the centre into high-rises (podium + shaft, optionally a setback) and
## gives two of them to the hand-made hero towers.
func _pick_towers() -> void:
	var cand: Array = []
	for i in buildings.size():
		var b: Dictionary = buildings[i]
		if b["dist"] != "downtown" or float(b["w"]) < 20.0 or float(b["d"]) < 18.0:
			continue
		var c := Vector2(float(b["p"][0]), float(b["p"][2]))
		cand.append([c.distance_to(TOWER_CENTRE) - float(b["w"]) * float(b["d"]) * 0.02, i])
	cand.sort_custom(func(a: Array, b2: Array) -> bool: return a[0] < b2[0])
	var taken: Array = []
	for hr: Dictionary in heroes:
		if float(hr["h"]) > 40.0:
			taken.append(Vector2(float(hr["p"][0]), float(hr["p"][2])))
	var n := 0
	var hero_towers := ["Hero_Tower_Prism", "Hero_Tower_Twin"]
	var drop: Array = []
	for cd: Array in cand:
		if n >= TOWER_MAX + hero_towers.size():
			break
		var b: Dictionary = buildings[cd[1]]
		var c := Vector2(float(b["p"][0]), float(b["p"][2]))
		var ok := true
		for q: Vector2 in taken:
			if q.distance_to(c) < TOWER_SPACING:
				ok = false
				break
		if not ok:
			continue
		taken.append(c)
		n += 1
		# hero towers take the two biggest plots that fit their footprint
		var used_hero := false
		for hi in hero_towers.size():
			var nm: String = hero_towers[hi]
			var bb := PropLibrary.aabb(nm)
			if bb.size.x <= float(b["w"]) + 4.0 and bb.size.z <= float(b["d"]) + 6.0:
				heroes.append({"name": nm, "id": nm.to_lower(), "label": "Aster Tower" if hi == 0 else "Regent Twins",
					"p": b["p"], "yaw": b["yaw"], "s": 1.0, "w": bb.size.x, "d": bb.size.z, "h": bb.size.y})
				hero_towers.remove_at(hi)
				drop.append(cd[1])
				used_hero = true
				break
		if used_hero:
			continue
		var rng := _rng("tower%d" % n)
		var dist_k := clampf(1.0 - c.distance_to(TOWER_CENTRE) / 300.0, 0.0, 1.0)
		var h := lerpf(32.0, 96.0, dist_k * rng.randf_range(0.6, 1.0))
		b["h"] = h
		b["tower"] = true
		b["style"] = Style.CURTAIN if rng.randf() < 0.6 else Style.OFFICE
		b["set"] = "concrete" if b["style"] == Style.CURTAIN else ["stone_block", "concrete"][rng.randi() % 2]
		b["roof"] = "flat"
		b["shop"] = true
		b["setback"] = rng.randf() < 0.6
	drop.sort()
	drop.reverse()
	for i: int in drop:
		buildings.remove_at(i)


# ------------------------------------------------------------------ street furniture

func _place_street_furniture() -> void:
	for r: RoadNetwork.Road in net.roads:
		if not r.city:
			continue
		var step: float = LAMP_STEP.get(r.cls, 30.0)
		var dist0 := district(r.pos[r.pos.size() / 2].x, r.pos[r.pos.size() / 2].z)
		var s := 10.0
		var k := 0
		while s < r.length - 8.0:
			var p := r.point_at(s)
			var rt := r.right_at(s)
			var f := r.flat_tangent_at(s)
			var dist := district(p.x, p.z)
			var old := dist == "old" or dist == "park"
			if r.median >= 2.0 and not _in_node_mouth(p):
				lamps.append({"kind": "City_Lamp_Double", "p": _v(p), "yaw": atan2(-rt.x, -rt.z)})
			elif r.median < 2.0:
				var sides: Array = [1.0, -1.0] if r.cls <= CityLayout.MAIN else [1.0 if k % 2 == 0 else -1.0]
				if r.rb_node != "":
					sides = [-1.0 if _rb_outer_side(r) < 0 else 1.0]
				for sd: float in sides:
					var off := r.kerb_hw() + 0.55
					var q := p + rt * sd * off
					q.y = p.y + 0.15
					var kind := "City_Lamp_Park" if old else "City_Lamp_Single"
					# single lamp: its arm (model -Z) reaches over the road
					var to_road := -rt * sd
					if _in_node_mouth(q) or _on_road(q, 0.3):
						continue
					lamps.append({"kind": kind, "p": _v(q), "yaw": atan2(-to_road.x, -to_road.z)})
			# a bench and a bin every few lamps on wide sidewalks, bollards in the old town
			if r.walk >= 3.0 and k % 3 == 1 and r.rb_node == "" and not _in_node_mouth(p + rt * (r.kerb_hw() + r.walk)) \
					and not _on_road(p + rt * (r.kerb_hw() + r.walk - 0.7), 0.5):
				var sd2 := 1.0 if k % 2 == 0 else -1.0
				var q2 := p + rt * sd2 * (r.kerb_hw() + r.walk - 0.7)
				q2.y = p.y + 0.15
				var face := rt * sd2 * -1.0
				props.append({"kind": "City_Bench", "p": _v(q2 + f * 2.0), "yaw": atan2(face.x, face.z)})
				props.append({"kind": "City_Bin", "p": _v(q2 - f * 1.5), "yaw": 0.0})
			s += step
			k += 1
		if dist0 == "old" and r.walk >= 2.0 and r.rb_node == "":
			var s2 := 8.0
			while s2 < r.length - 8.0:
				for sd3: float in [1.0, -1.0]:
					var p3 := r.point_at(s2)
					var q3 := p3 + r.right_at(s2) * sd3 * (r.kerb_hw() + 0.35)
					q3.y = p3.y + 0.15
					if _in_node_mouth(q3) or _on_road(q3, 0.2):
						continue
					props.append({"kind": "City_Bollard", "p": _v(q3), "yaw": 0.0})
				s2 += 7.0
	# fountain and pavilion on the squares, planters around them
	for sq: Dictionary in CityLayout.SQUARES:
		var pts := _pts(sq["poly"])
		var c := Vector2.ZERO
		for q in pts:
			c += q
		c /= pts.size()
		var y := wd.height_at(c.x, c.y)
		if sq["id"] == "sunward_square":
			props.append({"kind": "City_Fountain", "p": [c.x, y, c.y], "yaw": 0.0, "solid": true})
			for a in 8:
				var ang := TAU * a / 8.0
				var q4 := c + Vector2(cos(ang), sin(ang)) * 16.0
				props.append({"kind": "City_Planter", "p": [q4.x, wd.height_at(q4.x, q4.y), q4.y], "yaw": -ang})
			props.append({"kind": "City_Kiosk", "p": [c.x + 30.0, wd.height_at(c.x + 30, c.y + 30), c.y + 30.0], "yaw": 0.0, "solid": true})
		elif sq["id"] == "elm_green" or sq["id"] == "old_market":
			# (Old Market's centre is node M itself: the pavilion stood in the junction)
			var bb := PropLibrary.aabb("Hero_Clock_Pavilion")
			var c2 := _clear_spot(pts, c, maxf(bb.size.x, bb.size.z) * 0.5 + 1.5)
			props.append({"kind": "Hero_Clock_Pavilion", "p": [c2.x, wd.height_at(c2.x, c2.y), c2.y], "yaw": 0.0, "solid": true})


## The point of polygon pts nearest to c that keeps `need` metres clear of every city carriageway and sidewalk
## (c itself when nothing in the polygon does).
func _clear_spot(pts: PackedVector2Array, c: Vector2, need: float) -> Vector2:
	var lo := pts[0]
	var hi := pts[0]
	for q in pts:
		lo = lo.min(q)
		hi = hi.max(q)
	var best := c
	var best_d := INF
	var x := lo.x
	while x <= hi.x:
		var z := lo.y
		while z <= hi.y:
			var p := Vector2(x, z)
			z += 2.0
			if not Geometry2D.is_point_in_polygon(p, pts) or p.distance_to(c) >= best_d:
				continue
			var ok := true
			var hit := net.nearest(Vector3(p.x, 0.0, p.y), 80.0, func(r: RoadNetwork.Road) -> bool: return r.city)
			if not hit.is_empty():
				var r: RoadNetwork.Road = hit["road"]
				var rp: Vector3 = hit["position"]
				ok = Vector2(rp.x, rp.z).distance_to(p) >= r.kerb_hw() + r.walk + need
			for nd: Dictionary in net.nodes:
				if Vector2(float(nd["pos"][0]), float(nd["pos"][2])).distance_to(p) < need + 14.0:
					ok = false
			if ok:
				best = p
				best_d = p.distance_to(c)
		x += 2.0
	return best


## True where furniture would stand in the way of turning traffic: within the mouth of a node arm (the band
## from the node centre out to the arm mouth, and for a roundabout 10 m further along the flared entry), where
## connectors cut the corner. A lamp there was standing in an entry lane of Orchard Circle.
## On (or within `margin` of) the paved surface of any road: a city street running by another road (the
## expressway at the west edge) put lamp posts on its lanes.
func _on_road(q: Vector3, margin: float) -> bool:
	return net.edge_clearance(q, 30.0) < margin


func _in_node_mouth(q: Vector3) -> bool:
	var p := Vector2(q.x, q.z)
	for nd: Dictionary in net.nodes:
		var c := Vector2(float(nd["pos"][0]), float(nd["pos"][2]))
		var rb := int(nd["kind"]) == CityLayout.Kind.ROUNDABOUT
		if c.distance_to(p) > 80.0:
			continue
		if rb:
			# the spokes join the ring as T junctions: clear of each spoke's last 24 m (its flared entry and exit)
			var rr := float(nd.get("r", 20.0))
			for r2: RoadNetwork.Road in _spokes(nd):
				var near0 := Vector2(r2.pos[0].x, r2.pos[0].z).distance_to(c) < rr + 15.0
				var s := 0.0
				while s <= 24.0:
					var sp := r2.point_at(s if near0 else r2.length - s)
					if Vector2(sp.x, sp.z).distance_to(p) < r2.kerb_hw() + 2.5:
						return true
					s += 1.5
		for arm: Dictionary in nd["arms"]:
			var r := net.get_road(String(arm["road"]))
			var hw: float = r.kerb_hw() if r != null and r.city else float(arm["hw"])
			var m := Vector2(float(arm["pos"][0]), float(arm["pos"][2]))
			var dir := (m - c).normalized()
			var e := m + dir * (10.0 if rb else 2.0)
			var ab := e - c
			var t := clampf((p - c).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if p.distance_to(c + ab * t) < hw + (3.0 if rb else 1.5):
				return true
	return false


var _spoke_cache := {}


## City roads (not the ring) with an end within r + 15 m of roundabout node nd.
func _spokes(nd: Dictionary) -> Array:
	var key := String(nd["id"])
	if _spoke_cache.has(key):
		return _spoke_cache[key]
	var c := Vector2(float(nd["pos"][0]), float(nd["pos"][2]))
	var rr := float(nd.get("r", 20.0))
	var out: Array = []
	for r: RoadNetwork.Road in net.roads:
		if not r.city or r.rb_node != "" or r.pos.size() < 2:
			continue
		var a := Vector2(r.pos[0].x, r.pos[0].z)
		var b := Vector2(r.pos[r.pos.size() - 1].x, r.pos[r.pos.size() - 1].z)
		if a.distance_to(c) < rr + 15.0 or b.distance_to(c) < rr + 15.0:
			out.append(r)
	_spoke_cache[key] = out
	return out


func _rb_outer_side(r: RoadNetwork.Road) -> float:
	# roundabout loops: the island is on the left of the travel direction (counter-clockwise loop)
	return 1.0


static func _v(p: Vector3) -> Array:
	return [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]


# ------------------------------------------------------------------ signals

## Signal posts per approach arm of every SIGNAL node: a mast arm (2-lane approaches) or a post on the right,
## and a post on the left corner; car heads face the approaching traffic, pedestrian heads face across the arm.
func _place_signals() -> void:
	for nd: Dictionary in net.nodes:
		if int(nd["kind"]) != CityLayout.Kind.SIGNAL:
			continue
		var arms: Array = nd["arms"]
		for ai in arms.size():
			var arm: Dictionary = arms[ai]
			var r := net.get_road(String(arm["road"]))
			if r == null:
				continue
			var d := Vector2(float(arm["dir"][0]), float(arm["dir"][1]))
			var mouth := Vector2(float(arm["pos"][0]), float(arm["pos"][2]))
			var y := float(arm["pos"][1])
			var inward := int(arm["end"]) == 0     # the road starts at the node: arriving traffic drives towards -dir
			var arrives := not (r.oneway and inward)
			var t_in := -d                          # travel direction of arriving traffic
			var right := Vector2(-t_in.y, t_in.x)
			var hw := r.kerb_hw()
			var at := mouth + d * 1.2
			var face := Vector3(d.x, 0, d.y)        # heads look at the approaching traffic
			var yaw_face := atan2(face.x, face.z)   # model -Z -> +face  (basis looks along -Z: yaw of -face)
			yaw_face = atan2(-(-face.x), -(-face.z))
			if arrives:
				var pr := at + right * (hw + 0.6)
				var mast := r.lanes >= 2 and not r.oneway or (r.oneway and r.lanes >= 2)
				signal_posts.append({"node": nd["id"], "arm": ai, "kind": "mast" if mast else "post",
					"p": [pr.x, y + 0.14, pr.y], "face": [d.x, d.y], "across": [-right.x, -right.y], "ped": true})
				var pl := at - right * (hw + 0.6)
				if r.median > 0.0:
					pl = at - right * (r.median * 0.5 - 0.2)
				signal_posts.append({"node": nd["id"], "arm": ai, "kind": "post", "p": [pl.x, y + 0.14, pl.y],
					"face": [d.x, d.y], "across": [right.x, right.y], "ped": r.median <= 0.0})
			else:
				# departing one-way arm: pedestrian heads only
				for sd: float in [1.0, -1.0]:
					var pp := at + right * sd * (hw + 0.6)
					signal_posts.append({"node": nd["id"], "arm": ai, "kind": "ped", "p": [pp.x, y + 0.14, pp.y],
						"face": [d.x, d.y], "across": [-right.x * sd, -right.y * sd], "ped": true})


# ------------------------------------------------------------------ parking

## Parking spots on the parking strips (6 m), none within 14 m of a road end; occupancy is decided by
## the game (hash per spot, 40..60 %).
func _place_parking() -> void:
	for r: RoadNetwork.Road in net.roads:
		if not r.city or r.park <= 0.0:
			continue
		var off := r.width * 0.5 - 0.3 - r.park * 0.5
		for sd: float in [1.0, -1.0]:
			var s := 14.0
			while s < r.length - 14.0:
				var p := r.point_at(s)
				var rt := r.right_at(s)
				var f := r.flat_tangent_at(s) * sd
				var q := p + rt * sd * off
				parking.append({"road": r.id, "s": snappedf(s, 0.1), "side": int(sd), "p": _v(q),
					"yaw": atan2(-f.x, -f.z)})
				s += 6.0


# ------------------------------------------------------------------ output

func to_dict() -> Dictionary:
	return {"version": 1, "buildings": buildings, "houses": houses, "heroes": heroes, "lamps": lamps,
		"signal_posts": signal_posts, "parking": parking, "props": props,
		"grid": {"origin": [ox, oz], "cell": CELL, "w": gw, "h": gh}}


func debug_image() -> Image:
	var img := Image.create(gw, gh, false, Image.FORMAT_RGB8)
	var cols := [Color(0.45, 0.62, 0.38), Color(0.2, 0.2, 0.22), Color(0.75, 0.72, 0.62), Color(0.2, 0.5, 0.2),
		Color(0.85, 0.3, 0.2), Color(0.7, 0.55, 0.85), Color(0.1, 0.2, 0.35)]
	for j in gh:
		for i in gw:
			img.set_pixel(i, j, cols[occ[j * gw + i]])
	return img
