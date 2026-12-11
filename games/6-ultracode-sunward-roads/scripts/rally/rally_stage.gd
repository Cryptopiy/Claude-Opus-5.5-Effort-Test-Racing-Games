extends "res://scripts/activities/road_race.gd"
## Murkholm Fen special stage (kind "rally_stage", planned by EventPlanner._rally_stage): a timed point-to-point run
## of the stage road. Same start flow as a road race (stop in the start zone, 3-2-1, rewind off), hidden split gates,
## a live delta to the best run (time at every TRACE_DS metres, kept in SaveGame.rally), split deltas, medals from the
## planned times and credits through ActivityBase.finish. With `extra.opponents` > 0 rival crews start on the grid
## behind the player (the Sedgewallow showdown): the medal still comes from the time, the place is shown.
## The co-driver (pace_hud.gd) reads `delta`, `split_delta` and the running session's road and tracker.

const TRACE_DS := 20.0
const SPLIT_SHOW := 4.0

## Live delta to the best run (s, + = slower) or NAN without a best run.
var delta: float = NAN
## Delta at the last split (shown for SPLIT_SHOW s) or NAN.
var split_delta: float = NAN
var split_delta_t: float = 0.0
var _trace := PackedFloat32Array()
var _splits := PackedFloat32Array()
var _best_trace := PackedFloat32Array()
var _best_splits := PackedFloat32Array()


func _start_banner() -> String:
	return "STAGE START"


func _finish_banner() -> String:
	return "STAGE FINISH"


func build() -> void:
	var last := data.gates.size() - 1
	for i in data.gates.size():
		if i == 0:
			gates.append(manager.make_gate(self, 0, gate_s(0), &"arch", _start_banner(), true, data.dir))
		elif i == last:
			gates.append(manager.make_gate(self, i, gate_s(i), &"arch", _finish_banner(), false, data.dir))
		else:
			var g: Node3D = manager.make_gate(self, i, gate_s(i), &"checkpoint", "SPLIT %d" % i, false, data.dir)
			g.visible = false
			gates.append(g)


func _goal_text() -> String:
	var gold := "Gold %s" % fmt_time(data.thresholds[2]) if data.thresholds.size() >= 3 else ""
	var n := _opponent_count()
	return ("%d rival crews  ·  %s" % [n, gold]) if n > 0 else gold


## Best run of this stage: {"time", "trace", "splits"} or {}.
func best_run() -> Dictionary:
	var rec: Variant = SaveGame.rally.get(data.id)
	return rec if rec is Dictionary else {}


## Rally crews: rally-capable cars that plan their corners with the grip of the mud and gravel under them.
func _configure_opponents() -> void:
	opponents.set("surface_plan", true)


func _start_countdown(car: CarController) -> void:
	super(car)
	_trace = PackedFloat32Array()
	_splits = PackedFloat32Array()
	var best := best_run()
	_best_trace = PackedFloat32Array(best.get("trace", []))
	_best_splits = PackedFloat32Array(best.get("splits", []))
	delta = NAN
	split_delta = NAN
	split_delta_t = 0.0


## Metres driven from the start arch.
func progress() -> float:
	return (tracker.s - gate_s(0)) * data.dir


func _physics_running(dt: float, car: CarController) -> void:
	split_delta_t = maxf(split_delta_t - dt, 0.0)
	super(dt, car)
	if state != State.RUNNING:
		return
	var p := progress()
	while _trace.size() * TRACE_DS <= p:
		_trace.append(_t)
	delta = _delta_at(p)


func _delta_at(p: float) -> float:
	if _best_trace.size() < 2 or p < 0.0:
		return NAN
	var f := p / TRACE_DS
	var i := int(f)
	if i + 1 >= _best_trace.size():
		return NAN
	return _t - lerpf(_best_trace[i], _best_trace[i + 1], f - i)


func _hud_running() -> void:
	var n := data.gates.size() - 1
	var line: String
	if _wrong_t > 1.5:
		line = "WRONG WAY"
	elif _missed:
		line = "MISSED SPLIT %d - turn back" % _next
	elif _msg_t > 0.0:
		line = _msg
	else:
		line = "Split %d/%d" % [mini(_next, n - 1), n - 1] if _next < n else "Final sector"
		if opponents != null:
			line += "  ·  %s of %d" % [ordinal(_position()), _opponent_count() + 1]
		if not is_nan(delta):
			line += "  ·  %s" % delta_text(delta)
	var prog := clampf(progress() / (gate_s(n) - gate_s(0)) * data.dir, 0.0, 1.0)
	hud(fmt_time(_t), line, prog)


func _pass(i: int, car: CarController) -> void:
	var last := data.gates.size() - 1
	super(i, car)
	if i >= last or state != State.RUNNING:
		return
	_splits.append(_t)
	split_delta = _t - _best_splits[i - 1] if _best_splits.size() >= i else NAN
	split_delta_t = SPLIT_SHOW
	_msg = "SPLIT %d  ·  %s" % [i, fmt_time(_t)]
	if not is_nan(split_delta):
		_msg += "  ·  %s" % delta_text(split_delta)
	_msg_t = SPLIT_SHOW


func _finish_race(_car: CarController) -> void:
	var t := _t
	var detail := "Stage time"
	if opponents != null:
		detail = "%s of %d" % [ordinal(_position()), _opponent_count() + 1]
	var full_trace := _trace.duplicate()
	full_trace.append(t)
	var splits := _splits.duplicate()
	var best := best_run()
	print("[activity] %s stage time %.2f (%s)" % [data.id, t, detail])
	var res := finish(t, false, fmt_time(t), -1, detail, time_shown)
	if bool(res.get("qualified", false)) and (best.is_empty() or t < float(best.get("time", INF))):
		SaveGame.rally[data.id] = {"time": t, "trace": Array(full_trace), "splits": Array(splits)}


static func delta_text(d: float) -> String:
	return ("+%.2f" if d >= 0.0 else "-%.2f") % absf(d)
