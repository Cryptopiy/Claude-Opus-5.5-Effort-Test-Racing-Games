extends RefCounted
## Places where the police lose a car more easily: a tunnel, the ground under a bridge or viaduct, deep forest and
## a gap between buildings (a back alley in the city, a yard in a village). Sets PoliceManager.hideout four times
## a second; while the player stays in one, the units see less far and the search runs out sooner (most of all
## at walking pace). The roofed ones also hide the car from the helicopter.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Rules := preload("res://scripts/world/dressing_rules.gd")

const PERIOD := 0.25
const CELL := 32.0
## A bridge deck covers a car that is this far below it (m) and within DECK_REACH of its centre line.
const DECK_MIN := 3.2
const DECK_MAX := 45.0
const DECK_REACH := 8.0
const FOREST_MIN := 0.6
## Walls on two opposite sides within this distance make a gap between buildings.
const WALL_REACH := 6.5
const TITLES := {"tunnel": "Tunnel", "viaduct": "Under the bridge", "forest": "Deep forest", "alley": "Back alley",
	"yard": "Village yard"}
## Hideouts with something overhead: the helicopter cannot look into them.
const ROOFED: Array[String] = ["tunnel", "viaduct", "forest"]

var manager: Node
var ctx: Ctx
var _t: float = 0.0
## Vector2i cell -> PackedVector3Array of bridge deck points.
var _decks: Dictionary = {}
var _ray := PhysicsRayQueryParameters3D.new()
var _city := PackedVector2Array()


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	_city = CityLayout.outline()
	# Collected in plain arrays first: a packed array taken out of a dictionary is a copy.
	var cells: Dictionary = {}
	for r: RoadNetwork.Road in ctx.net.roads:
		for i in r.pos.size():
			if (r.flags[i] & 1) == 0:
				continue
			var p := r.pos[i]
			var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
			if not cells.has(key):
				cells[key] = []
			(cells[key] as Array).append(p)
	for key: Vector2i in cells.keys():
		_decks[key] = PackedVector3Array(cells[key] as Array)


func update(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = PERIOD
	var kind := ""
	if bool(manager.call("in_chase")) and ctx.player != null:
		kind = kind_at(ctx.p_pos)
	if kind != String(manager.get("hideout")):
		manager.set("hideout", kind)


func reset() -> void:
	manager.set("hideout", "")


func on_chase_end() -> void:
	manager.set("hideout", "")


static func title(kind: String) -> String:
	return String(TITLES.get(kind, ""))


func roofed(kind: String) -> bool:
	return ROOFED.has(kind)


## Kind of hideout at a place a car stands on: "tunnel", "viaduct", "forest", "alley", "yard" or "".
func kind_at(pos: Vector3) -> String:
	var res := ctx.router.nearest(pos, 40.0)
	var on_road := false
	if not res.is_empty():
		var r: RoadNetwork.Road = res["road"]
		on_road = absf(float(res["lateral"])) < r.width * 0.5 + r.shoulder + 1.5 and absf((res["position"] as Vector3).y - pos.y) < 4.0
		if on_road and (r.flag_at(float(res["s"])) & 2) != 0:
			return "tunnel"
	if _under_deck(pos):
		return "viaduct"
	var in_city := Geometry2D.is_point_in_polygon(Vector2(pos.x, pos.z), _city)
	if not on_road and not in_city and _forest(pos) >= FOREST_MIN:
		return "forest"
	var walls := _walls(pos)
	if walls != "":
		return walls
	return ""


func _under_deck(pos: Vector3) -> bool:
	var cx := floori(pos.x / CELL)
	var cz := floori(pos.z / CELL)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var arr: Variant = _decks.get(Vector2i(cx + dx, cz + dz))
			if arr == null:
				continue
			for p: Vector3 in (arr as PackedVector3Array):
				var up := p.y - pos.y
				if up > DECK_MIN and up < DECK_MAX and Vector2(p.x - pos.x, p.z - pos.z).length() < DECK_REACH:
					return true
	return false


## How wooded the ground is (0 .. 1), from the same rules that plant the trees.
func _forest(pos: Vector3) -> float:
	var w := ctx.world
	# The dressing is an optional part of the game, kept by main.gd as a meta of Game.
	var dressing: Node = Game.get_meta(&"dressing") if Game.has_meta(&"dressing") else null
	if w == null or dressing == null or not is_instance_valid(dressing):
		return 0.0
	var rc: Rules.Ctx = dressing.get("ctx")
	if rc == null:
		return 0.0
	var d := w.data
	var h := d.height_at(pos.x, pos.z)
	var slope := 1.0 - d.normal_at(pos.x, pos.z).y
	var rw := d.region_weights_at(pos.x, pos.z)
	var nl := Rules.nl_at(rc, pos.x, pos.z)
	var crop := Rules.field_zone(h, slope, rw.r, nl) * Rules.field_edge(pos.x, pos.z, nl)
	return Rules.forest_amount(rc, pos.x, pos.z, h, slope, rw, crop)


## Buildings close by on two opposite sides: "alley" (city blocks), "yard" (village houses) or "".
func _walls(pos: Vector3) -> String:
	var space := ctx.space
	if space == null:
		return ""
	_ray.collision_mask = 1
	_ray.exclude = []
	var from := pos + Vector3.UP * 1.1
	var found: Array[String] = ["", "", "", "", "", "", "", ""]
	for k in 8:
		var d := Vector3.FORWARD.rotated(Vector3.UP, float(k) * PI * 0.25)
		_ray.from = from
		_ray.to = from + d * WALL_REACH
		var hit := space.intersect_ray(_ray)
		if hit.is_empty() or absf((hit["normal"] as Vector3).y) > 0.4:
			continue
		var n := String((hit["collider"] as Node).name)
		if n.begins_with("CityCol"):
			found[k] = "alley"
		elif n.begins_with("SettlementCol"):
			found[k] = "yard"
	for k in 4:
		if found[k] != "" and found[k + 4] != "":
			return found[k]
	return ""


# ------------------------------------------------------------------ tests

## One place per kind of hideout that exists in the world: [{kind, position, forward}] (tests, console).
func test_spots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var net := ctx.net
	# Tunnel: the middle of the first tunnelled stretch.
	for r: RoadNetwork.Road in net.roads:
		var a := -1
		var b := -1
		for i in r.pos.size():
			if (r.flags[i] & 2) != 0:
				if a < 0:
					a = i
				b = i
			elif a >= 0:
				break
		if a >= 0 and b - a >= 6:
			var s := float((a + b) / 2) * r.ds
			out.append({"kind": "tunnel", "position": r.surface_point(s, r.lane_offset(1) if r.traffic else 0.0), "forward": r.flat_tangent_at(s)})
			break
	# Viaduct: dry, fairly level ground under a deck, clear of the roads down there.
	var w := ctx.world
	var done := false
	for key: Vector2i in _decks.keys():
		for p: Vector3 in (_decks[key] as PackedVector3Array):
			var h := w.height_at(p.x, p.z)
			if p.y - h < DECK_MIN + 1.5 or p.y - h > 30.0 or w.water_level_at(p.x, p.z) > h - 0.3:
				continue
			if w.data.normal_at(p.x, p.z).y < 0.93:
				continue
			var near := ctx.router.nearest(Vector3(p.x, h, p.z), 12.0)
			if not near.is_empty() and absf((near["position"] as Vector3).y - h) < 3.0:
				continue
			out.append({"kind": "viaduct", "position": Vector3(p.x, h + 0.2, p.z), "forward": Vector3.FORWARD})
			done = true
			break
		if done:
			break
	# Forest: the most wooded level ground on a coarse grid, away from the roads.
	var best := Vector3.ZERO
	var best_f := 0.0
	for gx in range(-30, 31):
		for gz in range(-30, 31):
			var x := float(gx) * 60.0
			var z := float(gz) * 60.0
			var pos := Vector3(x, w.height_at(x, z), z)
			if w.water_level_at(x, z) > pos.y - 0.5 or w.data.normal_at(x, z).y < 0.96:
				continue
			if Geometry2D.is_point_in_polygon(Vector2(x, z), _city):
				continue
			var f := _forest(pos)
			if f > best_f and ctx.router.nearest(pos, 40.0).is_empty():
				best_f = f
				best = pos
	if best_f >= FOREST_MIN:
		out.append({"kind": "forest", "position": best + Vector3.UP * 0.2, "forward": Vector3.FORWARD})
	return out


## A gap between buildings of one kind ("alley" or "yard") within `radius` of a place whose colliders are loaded
## (they stream in round the car), with room for a car: {kind, position, forward} or {} (tests).
func scan_walls(kind: String, around: Vector3, radius: float) -> Dictionary:
	var space := ctx.space
	if space == null:
		return {}
	var w := ctx.world
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	var best := {}
	var best_d := INF
	var steps := int(radius / 3.0)
	for gx in range(-steps, steps + 1):
		for gz in range(-steps, steps + 1):
			var d := Vector2(float(gx), float(gz)).length() * 3.0
			if d >= best_d or d > radius:
				continue
			var x := around.x + float(gx) * 3.0
			var z := around.z + float(gz) * 3.0
			var gy := w.height_at(x, z)
			var pos := Vector3(x, gy + 0.2, z)
			if not ctx.router.nearest(pos, 12.0).is_empty():
				continue
			# Open ground, not a roof: the first thing under the sky is the terrain.
			q.from = pos + Vector3.UP * 400.0
			q.to = pos - Vector3.UP * 3.0
			var hit := space.intersect_ray(q)
			if hit.is_empty() or absf((hit["position"] as Vector3).y - gy) > 0.6:
				continue
			if _walls(pos) != kind:
				continue
			var fwd := _free_axis(pos)
			if fwd == Vector3.ZERO:
				continue
			best = {"kind": kind, "position": pos, "forward": fwd}
			best_d = d
	return best


## Direction a car can stand in at a place between walls (a car's length free both ways), ZERO when it is too tight.
func _free_axis(pos: Vector3) -> Vector3:
	var free: Array[float] = []
	var from := pos + Vector3.UP * 1.1
	_ray.collision_mask = 1
	_ray.exclude = []
	for k in 8:
		var d := Vector3.FORWARD.rotated(Vector3.UP, float(k) * PI * 0.25)
		_ray.from = from
		_ray.to = from + d * WALL_REACH
		var hit := ctx.space.intersect_ray(_ray)
		free.append(WALL_REACH if hit.is_empty() else (hit["position"] as Vector3).distance_to(from))
	for k in 4:
		var a := (k + 2) % 8
		var b := (k + 6) % 8
		if free[k] >= 1.5 and free[k + 4] >= 1.5 and free[a] >= 3.4 and free[b] >= 3.4:
			return Vector3.FORWARD.rotated(Vector3.UP, float(a) * PI * 0.25)
	return Vector3.ZERO
