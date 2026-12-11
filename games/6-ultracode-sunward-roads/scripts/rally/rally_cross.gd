extends "res://scripts/activities/road_race.gd"
## Peatbowl Rallycross (kind "rallycross", EventPlanner._rallycross): `extra.laps` laps of the mire_cross loop with
## rivals. data.gates holds every gate of every lap (cumulative arclengths); the gate nodes are those of one lap
## (`extra.per_lap`: the start arch, which closes each lap and is the finish, and the checkpoints).
## Start flow, rivals, rewind off and the place medal come from road_race.gd.


## Rally crews: rally-capable cars that plan their corners with the grip of the mud and gravel under them.
func _configure_opponents() -> void:
	opponents.set("surface_plan", true)


func _start_banner() -> String:
	return "RALLYCROSS"


func laps() -> int:
	return maxi(int(data.extra.get("laps", 1)), 1)


func per_lap() -> int:
	return maxi(int(data.extra.get("per_lap", 1)), 1)


func build() -> void:
	for i in per_lap():
		if i == 0:
			gates.append(manager.make_gate(self, 0, gate_s(0), &"arch", _start_banner(), true, data.dir))
		else:
			var g: Node3D = manager.make_gate(self, i, gate_s(i), &"checkpoint", "CHECKPOINT", false, data.dir)
			g.visible = false
			gates.append(g)


func _node(i: int) -> int:
	return i % per_lap()


func _finish_visible_idle() -> bool:
	return false


func lap() -> int:
	return clampi(int((tracker.s - gate_s(0)) * data.dir / road.length) + 1, 1, laps())


func _show_upcoming() -> void:
	for k in range(1, gates.size()):
		gates[k].visible = false
	for i in [_next, _next + 1]:
		if i < data.gates.size() and _node(i) != 0:
			gates[_node(i)].visible = true
			manager.set_gate_dim(gates[_node(i)], 1.0 if i == _next else 0.35)


func _hud_running() -> void:
	var line: String
	if _wrong_t > 1.5:
		line = "WRONG WAY"
	elif _missed:
		line = "MISSED CHECKPOINT - turn back"
	elif _msg_t > 0.0:
		line = _msg
	else:
		line = "Lap %d/%d" % [lap(), laps()]
		if opponents != null:
			line += "  ·  %s of %d" % [ordinal(_position()), _opponent_count() + 1]
	var n := data.gates.size() - 1
	hud(fmt_time(_t), line, clampf((tracker.s - gate_s(0)) / (gate_s(n) - gate_s(0)), 0.0, 1.0))


func _pass(i: int, car: CarController) -> void:
	super(i, car)
	if state == State.RUNNING and _node(i) == 0:
		_msg = "LAP %d/%d  ·  %s" % [i / per_lap() + 1, laps(), fmt_time(_t)]
		_msg_t = 2.5
	elif state == State.RUNNING:
		_msg = "Lap %d/%d  ·  %s" % [lap(), laps(), fmt_time(_t)]
		_msg_t = 1.5
