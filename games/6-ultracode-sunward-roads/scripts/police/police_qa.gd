extends RefCounted
## A chase for QA runs that needs no test scene, so it also works in the exported game:
##   --police-qa=<level>[,<delay s>]   that wanted level <delay> seconds after the world is up (default 8)
##   --police-qa-out=<folder>          where the frames go (default user://)
## Prints a "[police-qa] ..." line every two seconds and saves three frames (12, 24 and 36 s into the chase) as
## police_qa_<n>.png. Meant for `--qa=drive`, where the autopilot drives the player car. Does nothing without
## the argument.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")

const LOG_PERIOD := 2.0
const SHOT_PERIOD := 12.0
const SHOTS := 3

var manager: Node
var ctx: Ctx
var level: int = 0
var delay: float = 8.0
var out_dir: String = "user://"
var _t: float = 0.0
var _next: float = 0.0
var _shots: int = 0
var _started: bool = false
var _ended: String = ""


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--police-qa="):
			var v := a.trim_prefix("--police-qa=").split(",")
			level = clampi(int(v[0]), 1, 5)
			if v.size() > 1:
				delay = maxf(float(v[1]), 1.0)
		elif a.begins_with("--police-qa-out="):
			out_dir = a.trim_prefix("--police-qa-out=")
	if level == 0:
		return
	manager.connect("busted", func(_rep: Dictionary) -> void: _ended = "bust")
	manager.connect("escaped", func(_rep: Dictionary) -> void: _ended = "escape")


func update(dt: float) -> void:
	if level == 0:
		return
	_t += dt
	if not _started:
		if _t < delay:
			return
		_started = true
		_t = 0.0
		_next = LOG_PERIOD
		manager.call("force_level", level)
		print("[police-qa] wanted level %d forced" % level)
		return
	if _t >= _next:
		_next += LOG_PERIOD
		_log()
	if _shots < SHOTS and _t >= SHOT_PERIOD * float(_shots + 1):
		_shots += 1
		_shot(_shots)


func _log() -> void:
	var units := 0
	var nearest := INF
	var kinds := {}
	for u: Unit in ctx.units:
		if not u.valid() or u.disabled:
			continue
		if u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH:
			units += 1
			kinds[u.kind] = true
			nearest = minf(nearest, u.dist)
	print("[police-qa] t=%.0f state=%s level=%d units=%d kinds=%s nearest=%.0f m v=%.0f km/h fine=%d ended=%s logic=%.2f ms" % [_t,
		String(manager.call("get_state_name")), int(manager.call("get_level")), units, str(kinds.keys()), nearest, ctx.p_speed * 3.6,
		int(manager.call("current_fine")), _ended if _ended != "" else "-", float(manager.get("logic_ms_avg"))])


func _shot(n: int) -> void:
	var img := manager.get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	var path := out_dir.path_join("police_qa_%d.png" % n)
	var err := img.save_png(path)
	print("[police-qa] frame %s (%s)" % [ProjectSettings.globalize_path(path), "ok" if err == OK else "error %d" % err])
