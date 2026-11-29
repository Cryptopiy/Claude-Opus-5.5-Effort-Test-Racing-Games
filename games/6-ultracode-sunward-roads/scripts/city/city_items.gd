extends RefCounted
## Velmora's kit props as Settlements items (scripts/world/settlements.gd renders them as MultiMeshes and gives
## them colliders): Southgate houses, hero buildings, street lamps (their heads go to the lamp pool), street
## furniture, roof units, signal poles / masts and the signal head housings. Read from data/city/city.json
## (tools/bake_city.gd). Also lists every signal lens for the city's lens MultiMesh (city_buildings.gd).
##
## Item keys beyond the settlement plan's: "heads" (lamp head offsets in the prop frame), "barrier" (thin prop:
## collider on the barrier layer 6), "cyl_r" (collider cylinder radius).

const Plan := preload("res://scripts/world/dressing_settlement_plan.gd")
const PropLibrary := preload("res://scripts/world/prop_library.gd")
const CityTransit := preload("res://scripts/city/city_transit.gd")

const PATH := "res://data/city/city.json"
## Lamp heads relative to the post base (Godot axes; the arm reaches along -Z).
const LAMP_HEADS := {
	"City_Lamp_Double": [Vector3(0.0, 8.6, -2.05), Vector3(0.0, 8.6, 2.05)],
	"City_Lamp_Single": [Vector3(0.0, 7.26, -1.82)],
	"City_Lamp_Park": [Vector3(0.0, 3.9, 0.0)],
	"City_Lantern_Wall": [Vector3(0.0, -0.15, -0.5)],
}
## Signal head mounts (prop frame): mast arm (reaches along +X over the road), post; lens offsets per head kind.
const MAST_HEADS := [Vector3(2.2, 5.46, -0.05), Vector3(5.4, 5.46, -0.05)]
const MAST_ARROW := Vector3(1.75, 5.1, -0.05)
const POST_HEAD := Vector3(0.0, 3.0, -0.12)
const PED_HEAD_Y := 2.0
const LENS := {
	"head": [Vector3(0.0, 0.36, -0.2), Vector3(0.0, 0.0, -0.2), Vector3(0.0, -0.36, -0.2)],
	"arrow": [Vector3(0.0, 0.0, -0.2)],
	"ped": [Vector3(0.0, 0.2, -0.17), Vector3(0.0, -0.2, -0.17)],
}
enum Light { RED, AMBER, GREEN, ARROW, DONT_WALK, WALK }

const SOLID := {"City_Fountain": Plan.Col.TRIMESH, "Hero_Clock_Pavilion": Plan.Col.TRIMESH, "City_Kiosk": Plan.Col.BOX,
	"City_Planter": Plan.Col.BOX}
const THIN := {"City_Bench": [Plan.Col.BOX, 0.0], "City_Bin": [Plan.Col.CYLINDER, 0.3],
	"City_Bollard": [Plan.Col.CYLINDER, 0.12], "City_Bus_Shelter": [Plan.Col.BOX, 0.0]}

var items: Array[Dictionary] = []
## [Transform3D of the lens, node id, arm index, Light]
var lenses: Array = []
var data: Dictionary = {}


static func load_data() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return d if d is Dictionary else {}


func build() -> void:
	data = load_data()
	if data.is_empty():
		return
	for h: Dictionary in data.get("houses", []):
		_add(h["name"], h, Plan.VIS_BUILDING, Plan.Col.TRIMESH)
	for h: Dictionary in data.get("heroes", []):
		var vis := 5200.0 if float(h["h"]) > 40.0 else Plan.VIS_LANDMARK
		_add(h["name"], h, vis, Plan.Col.TRIMESH)
	for l: Dictionary in data.get("lamps", []):
		var it := _add(l["kind"], l, Plan.VIS_MEDIUM, Plan.Col.CYLINDER)
		it["light"] = true
		it["heads"] = LAMP_HEADS.get(l["kind"], [])
		it["barrier"] = true
		it["cyl_r"] = 0.16
	for p: Dictionary in data.get("props", []):
		var nm: String = p["kind"]
		if SOLID.has(nm):
			_add(nm, p, Plan.VIS_MEDIUM if nm != "Hero_Clock_Pavilion" else Plan.VIS_BUILDING, SOLID[nm])
		elif THIN.has(nm):
			var it2 := _add(nm, p, Plan.VIS_SMALL, THIN[nm][0])
			it2["barrier"] = true
			if float(THIN[nm][1]) > 0.0:
				it2["cyl_r"] = THIN[nm][1]
		else:
			_add(nm, p, Plan.VIS_SMALL, Plan.Col.NONE)
	var roof := ["City_Roof_Unit_A", "City_Roof_Unit_B", "City_Roof_Tank", "City_Roof_Unit_A"]
	for b: Dictionary in data.get("buildings", []):
		var k := 0
		for s: Array in b.get("roof_spots", []):
			var nm2: String = roof[(int(abs(s[0] * 7.0 + s[2] * 3.0)) + k) % roof.size()]
			k += 1
			_add(nm2, {"p": [s[0], s[1], s[2]], "yaw": s[3]}, Plan.VIS_MEDIUM, Plan.Col.NONE)
	_shelters()
	_signals()


## Bus line 1 shelters (CityTransit) at the back of the sidewalk; lamps, benches, bins and bollards that stand
## where a shelter goes are dropped.
func _shelters() -> void:
	var w := Game.world as World
	if w == null or w.data == null:
		return
	var tr := CityTransit.new()
	if not tr.build(w.data.network):
		return
	var spots: Array[Vector3] = []
	for st: Dictionary in tr.stops:
		spots.append((st["shelter"] as Transform3D).origin)
	var kept: Array[Dictionary] = []
	for it: Dictionary in items:
		var nm: String = it["name"]
		var drop := false
		if nm.begins_with("City_Lamp") or nm in ["City_Bench", "City_Bin", "City_Bollard"]:
			var o: Vector3 = (it["xf"] as Transform3D).origin
			for q: Vector3 in spots:
				drop = drop or Vector2(o.x - q.x, o.z - q.z).length() < 3.4
		if not drop:
			kept.append(it)
	items = kept
	for st2: Dictionary in tr.stops:
		items.append({"name": "City_Bus_Shelter", "xf": st2["shelter"], "tint": Color(1, 1, 1, 0.5), "vis": Plan.VIS_SMALL,
			"col": Plan.Col.BOX, "anim": "", "barrier": true})


func _xf(p: Dictionary) -> Transform3D:
	var a: Array = p["p"]
	var sc := float(p.get("s", 1.0))
	return Transform3D(Basis(Vector3.UP, float(p.get("yaw", 0.0))).scaled(Vector3.ONE * sc), Vector3(a[0], a[1], a[2]))


func _add(name: String, p: Dictionary, vis: float, col: int) -> Dictionary:
	var xf := _xf(p)
	var seed := fposmod(xf.origin.x * 0.173 + xf.origin.z * 0.311, 1.0)
	var it := {"name": name, "xf": xf, "tint": Color(1, 1, 1, seed), "vis": vis, "col": col, "anim": ""}
	items.append(it)
	return it


## Poles and masts per approach (city_plan._place_signals), the head housings on them, and their lenses.
func _signals() -> void:
	var protected := {}
	if Game.city != null and Game.city.signals != null:
		for nid: String in Game.city.signals.plans:
			protected[nid] = (Game.city.signals.plans[nid] as Dictionary)["protected"]
	for sp: Dictionary in data.get("signal_posts", []):
		var face := Vector2(float(sp["face"][0]), float(sp["face"][1]))
		var across := Vector2(float(sp["across"][0]), float(sp["across"][1]))
		var a: Array = sp["p"]
		var o := Vector3(a[0], a[1], a[2])
		# heads look at the approaching traffic: model -Z along `face`
		var yaw := atan2(-face.x, -face.y)
		var basis := Basis(Vector3.UP, yaw)
		var xf := Transform3D(basis, o)
		var kind: String = sp["kind"]
		var nid: String = sp["node"]
		var arm: int = sp["arm"]
		if kind == "mast":
			_item("City_Signal_Mast", xf, Plan.VIS_MEDIUM, Plan.Col.CYLINDER, 0.18)
			for hp: Vector3 in MAST_HEADS:
				_head("head", xf * Transform3D(Basis.IDENTITY, hp), nid, arm)
			if (protected.get(nid, {}) as Dictionary).has(arm):
				_head("arrow", xf * Transform3D(Basis.IDENTITY, MAST_ARROW), nid, arm)
		else:
			_item("City_Signal_Pole", xf, Plan.VIS_MEDIUM, Plan.Col.CYLINDER, 0.1)
			if kind == "post":
				_head("head", xf * Transform3D(Basis.IDENTITY, POST_HEAD), nid, arm)
		if sp.get("ped", false):
			var pyaw := atan2(-across.x, -across.y)
			var pxf := Transform3D(Basis(Vector3.UP, pyaw), o + Vector3(across.x, 0.0, across.y) * 0.14 + Vector3.UP * PED_HEAD_Y)
			_head("ped", pxf, nid, arm)


func _item(name: String, xf: Transform3D, vis: float, col: int, r: float) -> void:
	items.append({"name": name, "xf": xf, "tint": Color(1, 1, 1, 0.5), "vis": vis, "col": col, "anim": "",
		"barrier": true, "cyl_r": r})


func _head(kind: String, xf: Transform3D, nid: String, arm: int) -> void:
	var nm: String = {"head": "City_Signal_Head", "arrow": "City_Signal_Arrow", "ped": "City_Signal_Ped"}[kind]
	items.append({"name": nm, "xf": xf, "tint": Color(1, 1, 1, 0.5), "vis": Plan.VIS_MEDIUM * 0.6,
		"col": Plan.Col.NONE, "anim": ""})
	var offs: Array = LENS[kind]
	for i in offs.size():
		var light: int
		match kind:
			"head":
				light = [Light.RED, Light.AMBER, Light.GREEN][i]
			"arrow":
				light = Light.ARROW
			_:
				light = [Light.DONT_WALK, Light.WALK][i]
		lenses.append([xf * Transform3D(Basis.IDENTITY, offs[i]), nid, arm, light])
