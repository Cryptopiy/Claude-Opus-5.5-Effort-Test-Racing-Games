extends Node3D
## Velmora at run time (Game.city): owns the traffic signals (the single source of truth for every system that
## reads them), and the city's visual layers that are added on top of the baked world.

const CitySignals := preload("res://scripts/city/city_signals.gd")

const CityBuildings := preload("res://scripts/city/city_buildings.gd")

var signals: CitySignals
var buildings: Node3D
var nodes: Array = []
## Zebra crossings in use: node id -> PackedInt32Array (people on the crossing over each arm). Written by the
## PedestrianManager, read by the traffic node controller (no vehicle enters the node towards a used zebra).
var zebra_peds: Dictionary = {}


## True while somebody is on the zebra over arm `arm` of node `node_id`.
func zebra_busy(node_id: String, arm: int) -> bool:
	var a: PackedInt32Array = zebra_peds.get(node_id, PackedInt32Array())
	return arm >= 0 and arm < a.size() and a[arm] > 0


func _ready() -> void:
	signals = CitySignals.new()
	var w := Game.world as World
	if w == null or w.data == null:
		return
	nodes = w.data.network.nodes
	signals.setup(nodes, w.data.network)
	signals.hour = Game.get_time_of_day()
	print("[city] %d nodes, %d signal plans" % [nodes.size(), signals.plans.size()])
	if not "--no-city-buildings" in OS.get_cmdline_user_args():
		buildings = CityBuildings.new()
		buildings.name = "Buildings"
		add_child(buildings)


func _physics_process(delta: float) -> void:
	signals.clock += delta
	signals.hour = Game.get_time_of_day()


func node(id: String) -> Dictionary:
	for nd: Dictionary in nodes:
		if nd["id"] == id:
			return nd
	return {}
