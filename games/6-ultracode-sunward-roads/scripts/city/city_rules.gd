extends RefCounted
## Right-of-way rules of the Velmora intersection nodes, shared by the road markings (stop / give-way bars,
## zebras), the signs, the traffic node controller and the pedestrians, so all of them agree.

const L := preload("res://scripts/world/world_layout.gd")
const CityLayout := preload("res://scripts/city/city_layout.gd")

enum Ctl { FREE, YIELD, STOP }

## Priority rank of a road class at a node (lower = more important). Non-city roads and the roundabout ring
## always have the right of way.
static func rank(cls: int) -> int:
	match cls:
		L.RoadClass.CITY_AVENUE:
			return 1
		L.RoadClass.CITY_MAIN:
			return 2
		L.RoadClass.CITY_STREET:
			return 3
		L.RoadClass.CITY_LANE:
			return 4
	return 0


static func _dir(arm: Dictionary) -> Vector2:
	var d: Array = arm["dir"]
	return Vector2(float(d[0]), float(d[1]))


## Indices of the two arms of the major road at a PRIORITY node: the best ranked arm plus the best ranked other
## arm, ties broken by the straightest pair (most opposite directions).
static func major_arms(node: Dictionary) -> Array[int]:
	var arms: Array = node["arms"]
	var best: Array[int] = []
	var best_score := INF
	for i in arms.size():
		for j in range(i + 1, arms.size()):
			var ri := rank(int(arms[i]["class"]))
			var rj := rank(int(arms[j]["class"]))
			var straight := _dir(arms[i]).dot(_dir(arms[j]))   # -1 = straight through
			var score := float(ri + rj) * 10.0 + float(absi(ri - rj)) * 2.0 + straight
			if score < best_score:
				best_score = score
				best = [i, j]
	return best


## How traffic arriving on arm `ai` of a node is controlled.
static func arm_control(node: Dictionary, ai: int) -> Ctl:
	match int(node["kind"]):
		CityLayout.Kind.SIGNAL, CityLayout.Kind.ALLWAY:
			return Ctl.STOP
		CityLayout.Kind.PRIORITY:
			return Ctl.FREE if ai in major_arms(node) else Ctl.YIELD
	return Ctl.YIELD


## A zebra crossing across arm `ai` (pedestrians cross there; drivers stop behind it).
static func arm_zebra(node: Dictionary, ai: int) -> bool:
	var kind := int(node["kind"])
	if kind == CityLayout.Kind.SIGNAL or kind == CityLayout.Kind.ALLWAY:
		return true
	if kind == CityLayout.Kind.PRIORITY:
		return int(node["arms"][ai]["class"]) != L.RoadClass.CITY_LANE and rank(int(node["arms"][ai]["class"])) > 0
	return false


static func find_node(nodes: Array, id: String) -> Dictionary:
	for nd: Dictionary in nodes:
		if nd["id"] == id:
			return nd
	return {}


static func arm_index(node: Dictionary, road: String, end: int) -> int:
	var arms: Array = node["arms"]
	for i in arms.size():
		if arms[i]["road"] == road and int(arms[i]["end"]) == end:
			return i
	return -1


## Bit flags of the end markings of a city road for road.gdshader (city_a.w): 1 one-way, 2 / 4 stop bar at the
## start / end, 8 / 16 give-way bar at the start / end, 32 / 64 zebra at the start / end.
static func end_flags(nodes: Array, road_id: String, oneway: bool, j_start: Dictionary, j_end: Dictionary) -> int:
	var f := 1 if oneway else 0
	for e in 2:
		var j: Dictionary = j_start if e == 0 else j_end
		if j.is_empty():
			continue
		var stop_bit := 2 if e == 0 else 4
		var give_bit := 8 if e == 0 else 16
		var zebra_bit := 32 if e == 0 else 64
		if j.has("node"):
			var nd := find_node(nodes, j["node"])
			if nd.is_empty():
				continue
			var ai := arm_index(nd, road_id, e)
			if ai < 0:
				continue
			match arm_control(nd, ai):
				Ctl.STOP:
					f |= stop_bit
				Ctl.YIELD:
					f |= give_bit
			if arm_zebra(nd, ai):
				f |= zebra_bit
		elif j.has("road"):
			f |= give_bit   # T-junction onto a through road or a roundabout circle: give way
	return f


## Movement through a node from arm `ai` to arm `aj`: 0 right, 1 straight, 2 left, -1 U-turn.
static func move(node: Dictionary, ai: int, aj: int) -> int:
	var arms: Array = node["arms"]
	var h_in := -_dir(arms[ai])                # heading while driving into the node
	var h_out := _dir(arms[aj])                # heading while leaving it
	var ang := rad_to_deg(acos(clampf(h_in.dot(h_out), -1.0, 1.0)))
	if ang > 150.0:
		return -1
	if ang < 40.0:
		return 1
	return 0 if Vector2(-h_in.y, h_in.x).dot(h_out) > 0.0 else 2


## Turns banned by the street signs: no left turn across the avenue median at a node without signals (and no
## left turn off a median road there either).
static func banned(node: Dictionary, ai: int, aj: int, mv: int, median_in: bool, median_out: bool) -> bool:
	if mv != 2 or int(node["kind"]) == CityLayout.Kind.SIGNAL:
		return false
	return median_in or (median_out and arm_control(node, ai) != Ctl.FREE)
