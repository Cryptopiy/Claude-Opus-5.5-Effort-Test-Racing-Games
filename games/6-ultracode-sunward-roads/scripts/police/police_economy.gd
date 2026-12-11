extends RefCounted
## Money side of the police: the violations of the current chase and their fine, paying it on arrest (never below
## zero credits: the rest becomes a debt that is withheld from later rewards), the escape reward and the chase
## statistics that go into the save.

const Fines := preload("res://scripts/police/police_fines.gd")
const FINES_PATH := "res://data/police/fines.tres"

var table: Fines
## Violations of the running chase: id -> count.
var counts: Dictionary = {}
## Order in which the violations first happened (protocol order).
var order: Array[String] = []
var debt: int = 0
var stats := {"busts": 0, "tickets": 0, "escapes": 0, "longest_chase": 0.0, "best_escape_level": 0,
	"fines_paid": 0, "rewards": 0, "chases": 0}


func _init() -> void:
	if ResourceLoader.exists(FINES_PATH):
		table = load(FINES_PATH) as Fines
	if table == null:
		table = Fines.new()


func reset_chase() -> void:
	counts.clear()
	order.clear()


func add(id: String) -> void:
	if not counts.has(id):
		counts[id] = 0
		order.append(id)
	counts[id] = int(counts[id]) + 1


func heat_of(id: String) -> float:
	return float(table.heat.get(id, 30.0))


func title_of(id: String) -> String:
	return String(table.titles.get(id, id.capitalize()))


## Fine of the chase so far at a level multiplier.
func fine(multiplier: float) -> int:
	var sum := 0
	for id in order:
		sum += int(table.fines.get(id, 100)) * mini(int(counts[id]), table.max_count)
	return int(round(float(sum) * multiplier / 10.0)) * 10


## Protocol lines: [{title, count, amount}] with the amounts before the multiplier.
func lines() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in order:
		var n := mini(int(counts[id]), table.max_count)
		out.append({"id": id, "title": title_of(id), "count": int(counts[id]), "amount": int(table.fines.get(id, 100)) * n})
	return out


## Takes the fine from the player's credits; what they cannot pay becomes debt. Returns {paid, owed}.
func charge(amount: int) -> Dictionary:
	var paid := clampi(amount, 0, maxi(Game.credits, 0))
	Game.credits -= paid
	var owed := amount - paid
	debt += owed
	stats["fines_paid"] = int(stats["fines_paid"]) + paid
	Game.stats_changed.emit()
	return {"paid": paid, "owed": owed}


## A reward is about to be paid: part of it goes to the debt. Returns what the player keeps.
func withhold(credits: int) -> int:
	if debt <= 0 or credits <= 0:
		return credits
	var cut := mini(int(ceil(float(credits) * table.debt_share)), debt)
	debt -= cut
	stats["fines_paid"] = int(stats["fines_paid"]) + cut
	return credits - cut


func escape_reward(base: int, chase_time: float) -> int:
	var bonus := mini(int(chase_time * table.escape_bonus_per_s), table.escape_bonus_max)
	return int(round(float(base + bonus) / 10.0)) * 10


func save_data() -> Dictionary:
	return {"debt": debt, "stats": stats.duplicate()}


func load_data(d: Dictionary) -> void:
	debt = maxi(int(d.get("debt", 0)), 0)
	var s: Dictionary = d.get("stats", {})
	for k: String in stats.keys():
		if s.has(k):
			stats[k] = float(s[k]) if k == "longest_chase" else int(s[k])
