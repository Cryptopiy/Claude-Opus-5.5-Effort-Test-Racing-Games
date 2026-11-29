extends RefCounted
## Traffic signals of Velmora: the single source of truth for every signal-controlled node (Game.city.signals).
## Vehicles (node_control.gd), the 3D signal heads, the pedestrians, the minimap and the street race all ask
## state() / ped_state(). Stateless: a node's state is a pure function of the signal clock and the node's
## offset, so rewind, save / load, photo mode and teleport need nothing stored.
##
## Plans are generated from the arm geometry: opposite arms pair into axes, each axis is a phase (left turns
## permissive) and an axis with a two-lane approach gets an extra protected-left phase. Every phase ends with
## amber (AMBER_S) and all-red (ALL_RED_S). Crown Avenue runs a green wave (offset = distance / wave speed in a
## common cycle). At night the outskirt signals flash amber and their node works as a priority node.

const CityLayout := preload("res://scripts/city/city_layout.gd")
const CityRules := preload("res://scripts/city/city_rules.gd")

enum { RED, AMBER, GREEN, FLASH, OFF }
enum Ped { DONT, WALK, CLEARING, OFF }

const AMBER_S := 3.0
const ALL_RED_S := 1.5
const PED_CLEAR := 6.0
const WAVE_SPEED := 50.0 / 3.6
const WAVE_CYCLE := 80.0
## Outskirt signals flash amber between these hours.
const NIGHT_FROM := 23.5
const NIGHT_TO := 5.5
const CORE_DISTRICTS: Array[String] = ["downtown", "old"]
const WAVE_ROAD_PREFIX := "c_ave"

## Signal clock (s): advanced by the City node while the game runs.
var clock: float = 0.0
## Hour of day (set by the City node), for the night flashing.
var hour: float = 12.0
## node id -> plan {phases: [{start, green, moves: {arm: bits}}], cycle, offset, core, arms, ped: {arm: [[a, b]]}}
var plans: Dictionary = {}
## Race hold (a street race in progress): node id -> arm indices of the race route, held green; every other arm
## of the node (signal or not) is red, its pedestrians wait. Set and cleared by RoadRace.
var hold: Dictionary = {}


func setup(nodes: Array, net: RoadNetwork) -> void:
	plans.clear()
	var wave_d := _wave_distances(nodes, net)
	for nd: Dictionary in nodes:
		if int(nd["kind"]) != CityLayout.Kind.SIGNAL:
			continue
		plans[String(nd["id"])] = _plan(nd, net, wave_d)


func has(node_id: String) -> bool:
	return plans.has(node_id) or hold.has(node_id)


## Outskirt signals flash amber at night (the node then runs on priority rules).
func flashing(node_id: String) -> bool:
	if hold.has(node_id):
		return false
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty() or pl["core"]:
		return false
	return hour >= NIGHT_FROM or hour < NIGHT_TO


## Signal shown to traffic arriving on arm `arm` for movement mv (CityRules.move: 0 right, 1 straight, 2 left).
func state(node_id: String, arm: int, mv: int) -> int:
	if hold.has(node_id):
		return GREEN if (hold[node_id] as Array).has(arm) else RED
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty():
		return OFF
	if flashing(node_id):
		return FLASH
	return _state_at(pl, arm, 1 << clampi(mv, 0, 2), _t(pl))


## Seconds until the state of (arm, mv) changes (for the amber dilemma and the minimap).
func time_left(node_id: String, arm: int, mv: int) -> float:
	if hold.has(node_id):
		return INF
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty() or flashing(node_id):
		return INF
	var bit := 1 << clampi(mv, 0, 2)
	var t := _t(pl)
	var now := _state_at(pl, arm, bit, t)
	var step := 0.25
	var dt := step
	while dt < float(pl["cycle"]):
		if _state_at(pl, arm, bit, fposmod(t + dt, pl["cycle"])) != now:
			return dt
		dt += step
	return INF


## Main head of an arm (the through aspect; for a turn-only arm its first movement).
func head_state(node_id: String, arm: int) -> int:
	if hold.has(node_id):
		return state(node_id, arm, 1)
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty():
		return OFF
	var mv := 1
	var am: Dictionary = pl["arm_moves"]
	var bits := int(am.get(arm, 2))
	if bits & 2 == 0:
		mv = 0 if bits & 1 != 0 else 2
	return state(node_id, arm, mv)


## Left-turn arrow of an arm with a protected left phase (OFF when the arm has none).
func arrow_state(node_id: String, arm: int) -> int:
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty() or not (pl["protected"] as Dictionary).has(arm) or hold.has(node_id):
		return OFF
	if flashing(node_id):
		return FLASH
	var t := _t(pl)
	for ph: Dictionary in pl["phases"]:
		if ph.get("left_only", false) and int((ph["moves"] as Dictionary).get(arm, 0)) & 4 != 0:
			var a := t - float(ph["start"])
			a = fposmod(a, pl["cycle"])
			if a < float(ph["green"]):
				return GREEN
			if a < float(ph["green"]) + AMBER_S:
				return AMBER
	return OFF


## Pedestrian signal of the crossing over arm `arm`.
func ped_state(node_id: String, arm: int) -> int:
	if hold.has(node_id):
		return Ped.DONT if plans.has(node_id) else Ped.OFF
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty():
		return Ped.OFF
	if flashing(node_id):
		return Ped.OFF
	var t := _t(pl)
	for w: Array in (pl["ped"] as Dictionary).get(arm, []):
		var a := fposmod(t - float(w[0]), pl["cycle"])
		if a < float(w[1]):
			return Ped.WALK
		if a < float(w[1]) + PED_CLEAR:
			return Ped.CLEARING
	return Ped.DONT


## Seconds of WALK + CLEARING left on the crossing over arm `arm` (0 when it shows DONT / OFF).
func ped_time_left(node_id: String, arm: int) -> float:
	if hold.has(node_id) or flashing(node_id):
		return 0.0
	var pl: Dictionary = plans.get(node_id, {})
	if pl.is_empty():
		return 0.0
	var t := _t(pl)
	for w: Array in (pl["ped"] as Dictionary).get(arm, []):
		var a := fposmod(t - float(w[0]), pl["cycle"])
		if a < float(w[1]) + PED_CLEAR:
			return float(w[1]) + PED_CLEAR - a
	return 0.0


func _t(pl: Dictionary) -> float:
	return fposmod(clock + float(pl["offset"]), float(pl["cycle"]))


func _state_at(pl: Dictionary, arm: int, bit: int, t: float) -> int:
	var phases: Array = pl["phases"]
	var n := phases.size()
	for i in n:
		var ph: Dictionary = phases[i]
		if int((ph["moves"] as Dictionary).get(arm, 0)) & bit == 0:
			continue
		var a := fposmod(t - float(ph["start"]), pl["cycle"])
		var g := float(ph["green"])
		if a < g:
			return GREEN
		if a < g + AMBER_S + ALL_RED_S:
			var nx: Dictionary = phases[(i + 1) % n]
			if int((nx["moves"] as Dictionary).get(arm, 0)) & bit != 0:
				return GREEN
			return AMBER if a < g + AMBER_S else RED
	return RED


func _plan(nd: Dictionary, net: RoadNetwork, wave_d: Dictionary) -> Dictionary:
	var arms: Array = nd["arms"]
	var p: Array = nd["pos"]
	var dist: Dictionary = CityLayout.district_at(Vector2(p[0], p[2]))
	var core := CORE_DISTRICTS.has(String(dist.get("id", "")))
	# Movements each arm may make (bits 1 right, 2 straight, 4 left), from the same rules as the lane graph.
	var arm_moves := {}
	var two_lane := {}
	for ai in arms.size():
		var r := net.get_road(String(arms[ai]["road"]))
		if r == null:
			continue
		var inward := 1 if int(arms[ai]["end"]) == 0 else -1
		if r.oneway and inward == 1:
			continue   # one-way leaving the node: nobody arrives on it
		var bits := 0
		for aj in arms.size():
			if aj == ai:
				continue
			var mv := CityRules.move(nd, ai, aj)
			if mv >= 0:
				bits |= 1 << mv
		arm_moves[ai] = bits
		two_lane[ai] = r.lanes >= 2
	# Axes: the most opposite arms pair up, the rest stand alone.
	var axes: Array = []
	var used := {}
	var pairs: Array = []
	for i in arms.size():
		for k in range(i + 1, arms.size()):
			pairs.append([_dir(arms[i]).dot(_dir(arms[k])), i, k])
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for pr: Array in pairs:
		if float(pr[0]) > -0.6 or used.has(pr[1]) or used.has(pr[2]):
			continue
		used[pr[1]] = true
		used[pr[2]] = true
		axes.append([pr[1], pr[2]])
	for i in arms.size():
		if not used.has(i):
			axes.append([i])
	# The avenue (or the best ranked axis) goes first: the green wave keys on phase 0.
	axes.sort_custom(func(a: Array, b: Array) -> bool: return _axis_rank(arms, a) < _axis_rank(arms, b))
	var phases: Array = []
	var protected := {}
	var wave := wave_d.has(String(nd["id"]))
	for ax: Array in axes:
		var through := {}
		var lefts := {}
		var split := false
		if ax.size() == 2 and arms.size() >= 4:
			for ai: int in ax:
				if two_lane.get(ai, false) and int(arm_moves.get(ai, 0)) & 4 != 0:
					split = true
		for ai: int in ax:
			var bits := int(arm_moves.get(ai, 0))
			if bits == 0:
				continue
			if split:
				through[ai] = bits & 3
				if bits & 4 != 0:
					lefts[ai] = 4 | (bits & 1)
					protected[ai] = true
			else:
				through[ai] = bits
		if through.is_empty():
			continue
		var g := _green(core, ax, arms, split)
		phases.append({"moves": through, "green": g})
		if split and not lefts.is_empty():
			phases.append({"moves": lefts, "green": 9.0 if core else 7.0, "left_only": true})
	if phases.is_empty():
		phases.append({"moves": {}, "green": 20.0})
	var cycle := 0.0
	for ph: Dictionary in phases:
		cycle += float(ph["green"]) + AMBER_S + ALL_RED_S
	if wave and cycle < WAVE_CYCLE:
		# Common cycle on the avenue: the spare time goes to the avenue's through phase.
		phases[0]["green"] = float(phases[0]["green"]) + WAVE_CYCLE - cycle
		cycle = WAVE_CYCLE
	var t := 0.0
	for ph2: Dictionary in phases:
		ph2["start"] = t
		t += float(ph2["green"]) + AMBER_S + ALL_RED_S
	var offset := 0.0
	if wave:
		offset = -float(wave_d[String(nd["id"])]) / WAVE_SPEED
	else:
		offset = float(hash(String(nd["id"])) % 997) * 0.37
	# Pedestrian crossings: walk while no traffic leaves from the crossed arm and nothing drives straight into it.
	var ped := {}
	for ai in arms.size():
		var wins: Array = []
		for ph3: Dictionary in phases:
			var mv3: Dictionary = ph3["moves"]
			var ok := int(mv3.get(ai, 0)) == 0
			if ok:
				for ak: int in mv3:
					if int(mv3[ak]) & 2 != 0 and CityRules.move(nd, ak, ai) == 1:
						ok = false
			if ok and float(ph3["green"]) > PED_CLEAR + 4.0:
				wins.append([float(ph3["start"]), float(ph3["green"]) - PED_CLEAR])
		ped[ai] = wins
	return {"phases": phases, "cycle": cycle, "offset": offset, "core": core, "arm_moves": arm_moves,
		"protected": protected, "ped": ped}


func _green(core: bool, ax: Array, arms: Array, split: bool) -> float:
	var best := 4
	for ai: int in ax:
		best = mini(best, maxi(CityRules.rank(int(arms[ai]["class"])), 1))
	var g := (30.0 if core else 20.0) - float(best - 1) * (4.0 if core else 2.0)
	if split:
		g -= 4.0
	return maxf(g, 12.0)


func _axis_rank(arms: Array, ax: Array) -> int:
	var best := 9
	for ai: int in ax:
		var rk := CityRules.rank(int(arms[ai]["class"]))
		best = mini(best, rk if rk > 0 else 0)
	return best


static func _dir(arm: Dictionary) -> Vector2:
	var d: Array = arm["dir"]
	return Vector2(float(d[0]), float(d[1]))


## Distance of each signal node along Crown Avenue (roads c_ave*, from the west end) for the green wave.
func _wave_distances(nodes: Array, net: RoadNetwork) -> Dictionary:
	var out := {}
	var along := 0.0
	var i := 1
	while true:
		var r := net.get_road(WAVE_ROAD_PREFIX + str(i))
		if r == null:
			break
		var je: Dictionary = r.j_end
		if je.has("node"):
			var nd := CityRules.find_node(nodes, String(je["node"]))
			if not nd.is_empty() and int(nd["kind"]) == CityLayout.Kind.SIGNAL:
				out[String(nd["id"])] = along + r.length
		along += r.length + 20.0
		i += 1
	return out
