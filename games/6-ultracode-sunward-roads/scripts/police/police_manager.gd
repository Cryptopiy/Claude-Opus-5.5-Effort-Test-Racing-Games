extends Node3D
## Police of the open world ("Sunward Road Wardens"). Optional subsystem, attached by main.gd as Game.police.
## Runs the wanted state (PATROL -> PURSUIT -> SEARCH -> COOLDOWN -> CLEAR), the five wanted levels
## (data/police/level_N.tres), the arrest meter and the money side, and ticks the units: every police car is a
## real CarController driven by police_drive.gd. API and contracts: docs/SYSTEM_CONTRACTS.md, design:
## docs/POLICE_DESIGN.md.

signal state_changed(state: int)
signal level_changed(level: int)
signal violation(id: String, title: String, fine: int)
## report: {level, time, lines, multiplier, fine, paid, owed, debt, ticket}
signal busted(report: Dictionary)
## report: {level, time, reward, kept, record, debt, earned (false: nobody got near, no reward)}
signal escaped(report: Dictionary)

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const Drive := preload("res://scripts/police/police_drive.gd")
const Router := preload("res://scripts/police/police_router.gd")
const Spawner := preload("res://scripts/police/police_spawner.gd")
const Tactics := preload("res://scripts/police/police_tactics.gd")
const Economy := preload("res://scripts/police/police_economy.gd")
const Level := preload("res://scripts/police/police_level.gd")
const ActivityBase := preload("res://scripts/activities/activity_base.gd")
const State := Ctx.State

## Optional parts, loaded when their script exists (each one is a Node child or a RefCounted helper).
const PARTS := {
	"witness": "res://scripts/police/police_witness.gd",
	"patrols": "res://scripts/police/police_patrols.gd",
	"hideouts": "res://scripts/police/police_hideouts.gd",
	"roadblocks": "res://scripts/police/police_roadblocks.gd",
	"heli": "res://scripts/police/police_heli.gd",
	"spikes": "res://scripts/police/police_spikes.gd",
	"hud": "res://scripts/police/police_hud.gd",
	"console": "res://scripts/police/police_console.gd",
	"qa": "res://scripts/police/police_qa.gd",
}

## Heat at which each wanted level starts (index = level - 1).
const HEAT_LEVELS: Array[float] = [0.0, 100.0, 250.0, 450.0, 700.0]
const FREQUENCY_NAMES: Array[String] = ["Off", "Rare", "Normal", "Often"]
## How far a unit sees the player (m, with a free line of sight): in a pursuit, while searching.
const SEE_PURSUIT := 250.0
const SEE_SEARCH := 115.0
## A pursuer this close on the player's own road, with no junction between them, keeps contact without a clear
## line of sight (a bend round a hill hides the car, but leaves it no other way to go).
const TAIL_REACH := 140.0
const SEE_PERIOD := 0.2
## Arrest: the player is slower than this (m/s, ~15 km/h) with a unit this close (m).
const ARREST_SPEED := 4.2
const ARREST_DIST := 9.5
const ARREST_DRAIN := 0.35
## Level 1: seconds the player may ignore the stop order before it counts as fleeing.
const FLEE_TIME := 12.0
## A unit this far behind the chase with the camera elsewhere is taken out (a fresh one is sent instead).
const DROP_DIST := 520.0
const PHYS_POINT_MIN := 185.0
const REAL_LIGHTS := 3
const REAL_LIGHT_DIST := 110.0
const GRACE_AFTER := 20.0
## An escape pays only after a real chase: a moving pursuer within PRESSURE_DIST with the player in sight for
## PRESSURE_MIN seconds in all. Flying past a radar post that never gets going is no escape worth a reward.
const PRESSURE_DIST := 130.0
const PRESSURE_SPEED := 8.0
const PRESSURE_MIN := 4.0
## A cruising patrol further away than RAILS_ON is carried along its lane (police_drive.gd: rails()) instead of
## being simulated; nearer than RAILS_OFF it is a full car again. Civilian traffic does the same at 150 / 175 m
## (TrafficManager.PHYSICS_IN / PHYSICS_OUT). Nearer than RAILS_SMOOTH it is moved every tick, further away every
## RAILS_EVERY ticks.
const RAILS_ON := 105.0
const RAILS_OFF := 90.0
const RAILS_SMOOTH := 340.0
const RAILS_EVERY := 4
## A parked post is a frozen body while the player is further away than this (m).
const POST_WAKE := 80.0
## The same for the cars of a roadblock (the player arrives faster there).
const BLOCK_WAKE := 120.0
## Police cars cast shadows up to this distance from the camera (m).
const SHADOW_DIST := 130.0
## A chase that starts without a unit in sight (a report by radio): the dispatcher tracks the player this long.
const TIP_TIME := 30.0
## In a chase that began without a witness the dispatcher lets go only when a unit has the player in sight this
## close (m): a glimpse from 240 m by a unit that then has to take a junction is no contact yet.
const TIP_CONTACT := 120.0

var ctx := Ctx.new()
var drive := Drive.new()
var spawner := Spawner.new()
var tactics := Tactics.new()
var economy := Economy.new()
var parts: Dictionary = {}

## Police on the roads at all: the "Police" setting (0 off .. 3 often). Test and benchmark runs start with the
## ambient police off; a test switches it on with set_frequency() or starts a chase directly.
var frequency: int = 2
var ambient: bool = true

var heat: float = 0.0
var chase_time: float = 0.0
## Seconds of this chase with a pursuer on the player's tail (see PRESSURE_MIN).
var pressure_t: float = 0.0
## Arrest meter 0..1 and escape progress 0..1 (search + cooldown), for the HUD.
var arrest: float = 0.0
var escape: float = 0.0
var search_t: float = 0.0
var cool_t: float = 0.0
var flee_t: float = 0.0
## Seconds after a chase in which nothing is reported (the player just paid or got away).
var grace_t: float = 0.0
var hideout: String = ""
## Logic time of the last tick and the worst / average of the run (ms), for the perf test.
var logic_ms: float = 0.0
var logic_ms_max: float = 0.0
var logic_ms_avg: float = 0.0
## --police-prof: microseconds per tick of every section of the police tick, printed every ten seconds.
var _prof_on: bool = false
var _prof: Dictionary = {}
var _prof_ticks: int = 0
var _prof_bodies: Array[int] = [0, 0, 0]
var _prof_t: int = 0
var last_report: Dictionary = {}
## Fine of a chase that was cut off by quitting, charged when the save was loaded ({} when there was none).
var settled: Dictionary = {}

var _setup_done: bool = false
var _reinforce_t: float = 0.0
var _house_t: float = 0.0
var _hold: Array[Dictionary] = []
var _player_hold: Dictionary = {}
var _holding: bool = false
var _phys_points: Array[Vector3] = []
var _clear_t: float = 0.0
var _replan_turn: int = 0
var _traffic_cap: float = 1.0
var _no_reports: bool = false
var _ticks: int = 0
var _stuck_t: float = 0.0
## Seconds the dispatcher still knows where the player is although no unit sees them (start of a chase).
var _tip_t: float = 0.0
## The chase began without a witness (console, a hit on a parked police car): see TIP_CONTACT.
var _tip_radio: bool = false
var _traffic_info := {"closures": [], "emergencies": []}


func _ready() -> void:
	name = "Police"
	ctx.rng.randomize()
	frequency = clampi(int(Settings.get_value("police_frequency", 2)), 0, 3)
	ambient = not Settings.test_run and not Game.benchmark_mode
	# A test or a benchmark that wants the patrols says so: --police=on.
	if OS.get_cmdline_user_args().has("--police=on"):
		ambient = true
	_prof_on = OS.get_cmdline_user_args().has("--police-prof")
	# Benchmarks of "patrols, no chase": the autopilot's violations are watched for as always but start nothing.
	_no_reports = OS.get_cmdline_user_args().has("--police-lawful")
	Settings.changed.connect(_on_setting)
	for i in range(1, 6):
		var path := "res://data/police/level_%d.tres" % i
		var lv: Level = load(path) as Level if ResourceLoader.exists(path) else null
		if lv == null:
			lv = Level.new()
			lv.level = i
			lv.max_units = mini(i + 1, 6)
		ctx.levels.append(lv)
	var saved: Dictionary = SaveGame.pending.get("police", {}) if SaveGame.pending is Dictionary else {}
	if not saved.is_empty():
		economy.load_data(saved)
		var owed := int(saved.get("pending_fine", 0))
		if owed > 0:
			# The game was closed in the middle of a chase: the fine so far is charged (quitting is no way out).
			var res := economy.charge(owed)
			economy.stats["busts"] = int(economy.stats["busts"]) + 1
			settled = {"fine": owed, "paid": int(res["paid"]), "owed": int(res["owed"]), "debt": economy.debt}
			saved["pending_fine"] = 0


func _try_setup() -> bool:
	var w := Game.world as World
	if w == null or w.data == null or w.data.network == null:
		return false
	if Game.main == null or bool(Game.main.get("is_loading")):
		return false
	ctx.world = w
	ctx.net = w.data.network
	ctx.router = Router.new()
	ctx.router.setup(ctx.net)
	ctx.root = self
	drive.setup(ctx.net, ctx.router, w)
	drive.units = ctx.units
	spawner.setup(ctx)
	tactics.setup(ctx)
	for key: String in PARTS.keys():
		var path: String = PARTS[key]
		if not ResourceLoader.exists(path):
			continue
		var obj: Object = (load(path) as Script).new()
		if obj is Node:
			(obj as Node).name = key.capitalize()
			add_child(obj as Node)
		obj.call("setup", self)
		parts[key] = obj
	_setup_done = true
	return true


# ------------------------------------------------------------------ public API (Game.police contract)

func in_chase() -> bool:
	return ctx.state == State.PURSUIT or ctx.state == State.SEARCH or ctx.state == State.COOLDOWN


func get_state() -> int:
	return ctx.state


func get_state_name() -> String:
	return Ctx.STATE_NAMES[ctx.state]


func get_level() -> int:
	return ctx.level


## Police cars in the world (pursuers, patrols, roadblock cars): obstacles for traffic, pedestrians and rewind.
func get_cars() -> Array[CarController]:
	var out: Array[CarController] = []
	for u in ctx.units:
		if u.valid():
			out.append(u.car)
	return out


func get_frequency() -> int:
	return frequency


func set_frequency(v: int) -> void:
	frequency = clampi(v, 0, 3)
	Settings.set_value("police_frequency", frequency)
	if frequency == 0:
		clear(true)


func _on_setting(key: String, value: Variant) -> void:
	if key == "police_frequency" and int(value) != frequency:
		frequency = clampi(int(value), 0, 3)
		if frequency == 0:
			clear(true)


## Ambient police (patrols, posts, witnesses) on or off; test runs start with it off.
func set_ambient(on: bool) -> void:
	ambient = on


func is_active() -> bool:
	return _setup_done and frequency > 0


## What a chase forbids. action: &"rewind", &"teleport", &"car", &"garage", &"event", &"respawn", &"load".
## Returns "" when it is allowed, else the message to show.
func blocks(action: StringName) -> String:
	if not in_chase():
		return ""
	match action:
		&"rewind":
			return "Rewind is off during a police chase"
		&"teleport":
			return "Fast travel is off during a police chase"
		&"car":
			return "You cannot change cars during a police chase"
		&"garage":
			return "The garage is closed during a police chase"
		&"event":
			return "Lose the police before starting an event"
		&"load":
			return "Loading is off during a police chase"
		&"respawn":
			return "" if player_stuck() else "Reset only works when you are stuck or flipped during a chase"
	return ""


## The player's car cannot drive on: on its roof or side, in water, or wedged without moving.
func player_stuck() -> bool:
	var car := ctx.player
	if car == null or not is_instance_valid(car):
		return true
	if car.global_transform.basis.y.y < 0.35:
		return true
	if ctx.world != null and ctx.world.water_level_at(ctx.p_pos.x, ctx.p_pos.z) > ctx.p_pos.y + 0.2:
		return true
	return _stuck_t > 2.5


## A violation was witnessed. Starts a chase when there is none, adds heat and the fine otherwise.
func report(id: String, by: Unit = null) -> void:
	if not _setup_done or frequency == 0 or grace_t > 0.0 or _no_reports:
		return
	economy.add(id)
	heat += economy.heat_of(id)
	var lv := _level_for(heat)
	if not in_chase():
		_start_chase(maxi(lv, 1), by)
	elif lv > ctx.level:
		_set_level(lv)
	violation.emit(id, economy.title_of(id), current_fine())
	if ctx.state != State.PURSUIT and by != null:
		_resume_pursuit()


## Console / tests: put the player at a wanted level right away (starts a chase when there is none).
func force_level(lv: int) -> void:
	if not _setup_done:
		return
	lv = clampi(lv, 1, 5)
	heat = maxf(heat, HEAT_LEVELS[lv - 1])
	grace_t = 0.0
	if not in_chase():
		if economy.order.is_empty():
			economy.add("fleeing")
		_start_chase(lv, null)
	else:
		heat = HEAT_LEVELS[lv - 1]
		_set_level(lv)
		if ctx.state != State.PURSUIT:
			_resume_pursuit()


## Ends the chase without fine or reward (console "police clear", events, loading). hard: remove every unit now.
func clear(hard := false) -> void:
	if in_chase():
		_end_chase()
	if hard:
		for key: String in parts.keys():
			if parts[key].has_method("reset"):
				parts[key].call("reset")
		_set_hold(false)
		spawner.remove_all()
		_sync_physics_points(true)


func current_fine() -> int:
	return economy.fine(ctx.cfg.fine_multiplier if ctx.cfg != null else 1.0)


func get_debt() -> int:
	return economy.debt


func get_stats() -> Dictionary:
	var s := economy.stats.duplicate()
	s["debt"] = economy.debt
	return s


## Reward hook (ActivityManager.award): returns the credits the player keeps after the debt share.
func withhold(credits: int) -> int:
	return economy.withhold(credits)


func save_data() -> Dictionary:
	var d := economy.save_data()
	# A chase that is cut off by quitting is settled on the next load (no loophole): the fine so far is kept.
	d["pending_fine"] = current_fine() if in_chase() else 0
	return d


## What the traffic needs to know (TrafficManager pulls it every frame): roads closed by roadblocks and the cars
## that drive with their light bars on. The same dictionary every time, refreshed four times a second.
func traffic_info() -> Dictionary:
	return _traffic_info


## Everything the HUD and the map draw: {state, level, arrest, escape, fine, nearest, time, seen, units:
## [{position, heading, kind, job, lights}], search: [Vector3], lkp, hideout, roadblocks: [{position, right, width,
## spikes, passed}], heli: {up, position, heading, sees, light}, flat: seconds of punctured tyres left}.
func snapshot() -> Dictionary:
	var us: Array[Dictionary] = []
	for u in ctx.units:
		if u.valid():
			us.append({"position": u.car.global_position, "heading": u.forward(), "kind": u.kind, "job": u.job,
				"lights": u.lights != null and u.lights.active, "disabled": u.disabled})
	var blocks: Array = parts["roadblocks"].call("active") if parts.has("roadblocks") else []
	var heli: Dictionary = parts["heli"].call("info") if parts.has("heli") else {}
	var flat := 0.0
	if parts.has("spikes") and ctx.player != null and is_instance_valid(ctx.player):
		flat = float(parts["spikes"].call("time_left", ctx.player))
	return {"roadblocks": blocks, "heli": heli, "flat": flat, "state": ctx.state, "level": ctx.level, "arrest": arrest, "escape": escape, "fine": current_fine(),
		"nearest": ctx.nearest_unit_dist(), "time": chase_time, "seen": ctx.seen, "units": us,
		"search": tactics.search_points() if ctx.state == State.SEARCH else [], "lkp": ctx.lkp, "hideout": hideout}


# ------------------------------------------------------------------ tick

func _physics_process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	if not _setup_done and not _try_setup():
		return
	var pc := Game.player_car
	if pc == null or not is_instance_valid(pc) or bool(Game.main.get("is_loading")):
		return
	if pc != ctx.player:
		ctx.player = pc
		_connect_player(pc)
	ctx.space = get_world_3d().direct_space_state
	ctx.cam = get_viewport().get_camera_3d()
	drive.player = pc
	_prof_t = t0
	ctx.update_player(dt)
	_lap("ctx")
	var hold := in_chase() and Game.is_overlay_open()
	if hold != _holding:
		_set_hold(hold)
	if _holding:
		return
	grace_t = maxf(grace_t - dt, 0.0)
	_stuck_t = _stuck_t + dt if (ctx.p_speed < 0.7 and absf(pc.in_throttle) > 0.4) else 0.0
	_update_vision(dt)
	_update_state(dt)
	_lap("state")
	for key: String in parts.keys():
		parts[key].call("update", dt)
		_lap(key)
	tactics.update(dt)
	_reinforce(dt)
	_lap("tactics")
	_tick_units(dt)
	_lap("units")
	_house_t -= dt
	if _house_t <= 0.0:
		_house_t = 0.25
		_housekeeping()
	_lap("house")
	if _prof_on:
		_prof_report()
	logic_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	if not ctx.units.is_empty():
		_ticks += 1
		logic_ms_max = maxf(logic_ms_max, logic_ms)
		logic_ms_avg += (logic_ms - logic_ms_avg) / float(mini(_ticks, 600))


func _lap(key: String) -> void:
	if not _prof_on:
		return
	var now := Time.get_ticks_usec()
	_prof[key] = int(_prof.get(key, 0)) + now - _prof_t
	_prof_t = now


func _prof_report() -> void:
	_prof_ticks += 1
	# How many units are full rigid bodies, on average.
	for u in ctx.units:
		if u.valid():
			_prof_bodies[0 if not u.car.freeze else (1 if u.rails else 2)] += 1
	if _prof_ticks < 1200:
		return
	var line := ""
	var total := 0
	for key: String in _prof.keys():
		total += int(_prof[key])
		if int(_prof[key]) / _prof_ticks >= 2:
			line += " %s %d" % [key, int(_prof[key]) / _prof_ticks]
	var jobs := {}
	for u in ctx.units:
		if u.valid():
			jobs[u.job] = int(jobs.get(u.job, 0)) + 1
	var nt := float(_prof_ticks)
	line += " | bodies %.2f, on rails %.2f, parked frozen %.2f" % [float(_prof_bodies[0]) / nt, float(_prof_bodies[1]) / nt, float(_prof_bodies[2]) / nt]
	_prof_bodies = [0, 0, 0]
	print("[police-prof] %d us/tick:%s | units by job %s | physics %.2f ms/tick, state %s" % [total / _prof_ticks, line, str(jobs),
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, get_state_name()])
	_prof.clear()
	_prof_ticks = 0


func _connect_player(_car: CarController) -> void:
	for key: String in parts.keys():
		if parts[key].has_method("on_player_changed"):
			parts[key].call("on_player_changed", _car)


# ------------------------------------------------------------------ vision

func _update_vision(dt: float) -> void:
	var any := false
	var contact := false
	var pressed := false
	var search := ctx.state != State.PURSUIT
	var reach := SEE_SEARCH if search else SEE_PURSUIT
	if hideout != "":
		reach *= 0.4 if ctx.p_speed < 9.0 else 0.75
	for u in ctx.units:
		if not u.valid():
			continue
		u.dist = u.car.global_position.distance_to(ctx.p_pos)
		u.see_t -= dt
		if u.see_t <= 0.0:
			u.see_t = SEE_PERIOD + float(u.uid % 5) * 0.01
			u.sees_player = _unit_sees(u, reach, search)
			# A patrol or post that spots a wanted car joins the chase.
			if u.sees_player and in_chase() and (u.job == Unit.Job.CRUISE or u.job == Unit.Job.POST) \
					and ctx.chasers().size() < ctx.cfg.max_units:
				_enlist(u)
		any = any or u.sees_player
		contact = contact or (u.sees_player and u.dist < TIP_CONTACT)
		if u.sees_player and u.job == Unit.Job.PURSUE and u.dist < PRESSURE_DIST and u.car.speed_ms > PRESSURE_SPEED:
			pressed = true
	if pressed and ctx.state == State.PURSUIT:
		pressure_t += dt
	if not any and parts.has("heli"):
		any = bool(parts["heli"].call("sees_player"))
	if contact or (any and not _tip_radio):
		_tip_t = 0.0
	elif _tip_t > 0.0 and ctx.state == State.PURSUIT:
		_tip_t -= dt
		any = true
	ctx.seen = any
	if any:
		ctx.unseen_t = 0.0
		ctx.mark_seen()
	else:
		ctx.unseen_t += dt


func _unit_sees(u: Unit, reach: float, search: bool) -> bool:
	if u.disabled or u.job == Unit.Job.LEAVE or u.dist > reach:
		return false
	var eye := u.car.global_position + Vector3.UP * 1.3
	if search and u.dist > 28.0:
		# Searching units look where they drive.
		var to := (ctx.p_pos - eye).normalized()
		if u.forward().dot(to) < -0.25:
			return false
	if ctx.los(eye, ctx.p_pos + Vector3.UP * 0.9):
		return true
	# The low line is easily cut by a crest of the road, a kerb or a bridge parapet that hides no car: a second
	# line from above the light bar to the roof decides then. Hills and buildings cut both.
	if ctx.los(eye + Vector3.UP * 0.9, ctx.p_pos + Vector3.UP * 1.7):
		return true
	return _tails(u)


## The unit is close to the player on the same road and nothing branches off between them: it knows where the
## player is although a bend or a hill hides the car. Turning off at a junction, leaving the road, hiding or
## getting TAIL_REACH ahead ends this.
func _tails(u: Unit) -> bool:
	if u.dist > TAIL_REACH or hideout != "" or ctx.p_road < 0 or not ctx.p_on_road:
		return false
	if u.job != Unit.Job.PURSUE and u.job != Unit.Job.SEARCH:
		return false
	var res := ctx.router.nearest(u.car.global_position, 12.0)
	if res.is_empty() or (res["road"] as RoadNetwork.Road).idx != ctx.p_road:
		return false
	return not ctx.router.node_between(ctx.p_road, int(res["index"]), ctx.p_i)


# ------------------------------------------------------------------ wanted state

func _level_for(h: float) -> int:
	var lv := 0
	for i in HEAT_LEVELS.size():
		if h >= HEAT_LEVELS[i]:
			lv = i + 1
	return lv


func _set_state(s: int) -> void:
	if s == ctx.state:
		return
	ctx.state = s
	state_changed.emit(s)


func _set_level(lv: int) -> void:
	lv = clampi(lv, 1, 5)
	if lv == ctx.level:
		return
	var up := lv > ctx.level
	ctx.level = lv
	ctx.cfg = ctx.levels[lv - 1]
	if up:
		_reinforce_t = minf(_reinforce_t, 1.5)
	level_changed.emit(lv)


func _start_chase(lv: int, by: Unit) -> void:
	chase_time = 0.0
	pressure_t = 0.0
	arrest = 0.0
	escape = 0.0
	search_t = 0.0
	cool_t = 0.0
	flee_t = 0.0
	ctx.level = 0
	heat = maxf(heat, HEAT_LEVELS[clampi(lv, 1, 5) - 1])
	_set_level(lv)
	ctx.unseen_t = 0.0
	ctx.mark_seen()
	economy.stats["chases"] = int(economy.stats["chases"]) + 1
	_reinforce_t = 0.0
	_tip_t = TIP_TIME
	_tip_radio = by == null or not by.valid()
	if by != null and by.valid():
		_enlist(by)
		_reinforce_t = ctx.cfg.reinforce_delay
	# Units already on the road nearby join in.
	for u in ctx.units:
		if u.valid() and not u.disabled and (u.job == Unit.Job.CRUISE or u.job == Unit.Job.POST) and u.dist < 260.0:
			if ctx.chasers().size() < ctx.cfg.max_units:
				_enlist(u)
	_set_state(State.PURSUIT)


## A unit that stood by (roadblock car, post) joins the pursuit.
func enlist(u: Unit) -> void:
	_enlist(u)


func _enlist(u: Unit) -> void:
	u.job = Unit.Job.PURSUE
	u.lawful = false
	u.hold = false
	u.replan_t = 0.0
	u.set_lights(true)
	u.wake()
	u.car.in_handbrake = 0.0


func _resume_pursuit() -> void:
	search_t = 0.0
	cool_t = 0.0
	escape = 0.0
	ctx.unseen_t = 0.0
	for u in ctx.units:
		if u.valid() and not u.disabled and (u.job == Unit.Job.SEARCH or (u.job == Unit.Job.LEAVE and ctx.state == State.COOLDOWN)):
			_enlist(u)
	_set_state(State.PURSUIT)


func _update_state(dt: float) -> void:
	match ctx.state:
		State.PURSUIT:
			chase_time += dt
			if ctx.seen:
				heat += ctx.cfg.heat_rate * dt
				var lv := _level_for(heat)
				if lv > ctx.level:
					_set_level(lv)
			_stop_order(dt)
			if ctx.unseen_t > ctx.cfg.lose_time:
				search_t = 0.0
				cool_t = 0.0
				tactics.begin_search()
				_set_state(State.SEARCH)
		State.SEARCH:
			chase_time += dt
			if ctx.seen:
				_resume_pursuit()
				return
			search_t += dt * _hide_factor()
			if search_t >= ctx.cfg.search_time:
				cool_t = 0.0
				for u in ctx.units:
					if u.valid() and u.job == Unit.Job.SEARCH:
						dismiss(u)
				_set_state(State.COOLDOWN)
		State.COOLDOWN:
			chase_time += dt
			if ctx.seen:
				_resume_pursuit()
				return
			cool_t += dt * _hide_factor()
			if cool_t >= ctx.cfg.cooldown_time:
				_escape()
		State.CLEAR:
			_clear_t -= dt
			if _clear_t <= 0.0:
				_set_state(State.PATROL)
	if in_chase():
		escape = clampf(search_t / ctx.cfg.search_time * 0.7 + cool_t / ctx.cfg.cooldown_time * 0.3, 0.0, 1.0) \
			if ctx.state != State.PURSUIT else 0.0
		_update_arrest(dt)


## Hidden and slow the search runs out faster; so it does when the police are nowhere near.
func _hide_factor() -> float:
	var f := 1.0
	if hideout != "":
		f = 2.0 if ctx.p_speed < 9.0 else 1.3
	if ctx.nearest_unit_dist() > 420.0:
		f = maxf(f, 1.5)
	return f


## Level 1 is a stop order: pull over and take the ticket, or drive on and it becomes a real pursuit.
func _stop_order(dt: float) -> void:
	if ctx.level != 1 or not ctx.seen:
		return
	var near := ctx.nearest_unit_dist() < 70.0
	if near and ctx.p_speed > 8.0:
		flee_t += dt
		if flee_t > FLEE_TIME:
			flee_t = 0.0
			report("fleeing")
	elif ctx.p_speed < 5.0:
		flee_t = maxf(flee_t - dt * 2.0, 0.0)


func _update_arrest(dt: float) -> void:
	var adjacent := 0
	for u in ctx.units:
		if u.valid() and not u.disabled and u.job != Unit.Job.LEAVE and u.job != Unit.Job.CRUISE and u.dist < ARREST_DIST:
			adjacent += 1
	if adjacent > 0 and ctx.p_speed < ARREST_SPEED:
		arrest += ctx.cfg.arrest_rate * (1.0 + 0.35 * float(adjacent - 1)) * dt
	else:
		arrest = maxf(arrest - ARREST_DRAIN * dt, 0.0)
	if arrest >= 1.0:
		_bust()


func _bust() -> void:
	var ticket := ctx.level <= 1
	var fine := current_fine()
	var res := economy.charge(fine)
	economy.stats["tickets" if ticket else "busts"] = int(economy.stats["tickets" if ticket else "busts"]) + 1
	last_report = {"level": ctx.level, "time": chase_time, "lines": economy.lines(),
		"multiplier": ctx.cfg.fine_multiplier, "fine": fine, "paid": int(res["paid"]), "owed": int(res["owed"]),
		"debt": economy.debt, "ticket": ticket}
	_end_chase()
	busted.emit(last_report)


func _escape() -> void:
	var earned := pressure_t >= PRESSURE_MIN
	var reward := economy.escape_reward(ctx.cfg.escape_reward, chase_time) if earned else 0
	var kept := economy.withhold(reward)
	Game.credits += kept
	economy.stats["escapes"] = int(economy.stats["escapes"]) + 1
	economy.stats["rewards"] = int(economy.stats["rewards"]) + kept
	economy.stats["best_escape_level"] = maxi(int(economy.stats["best_escape_level"]), ctx.level)
	var record := chase_time > float(economy.stats["longest_chase"])
	if record:
		economy.stats["longest_chase"] = chase_time
	Game.record_personal_best("police_longest_chase", chase_time, true)
	Game.stats_changed.emit()
	last_report = {"level": ctx.level, "time": chase_time, "reward": reward, "kept": kept, "record": record,
		"debt": economy.debt, "earned": earned}
	_end_chase()
	escaped.emit(last_report)


func _end_chase() -> void:
	for u in ctx.units:
		if u.valid() and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH or u.job == Unit.Job.BLOCK):
			dismiss(u)
	for key: String in parts.keys():
		if parts[key].has_method("on_chase_end"):
			parts[key].call("on_chase_end")
	heat = 0.0
	arrest = 0.0
	escape = 0.0
	ctx.level = 0
	ctx.cfg = null
	economy.reset_chase()
	grace_t = GRACE_AFTER
	_clear_t = 2.0
	_set_state(State.CLEAR)
	level_changed.emit(0)


## The unit's part in the chase is over: lights off, it drives away and is removed out of view.
func dismiss(u: Unit) -> void:
	u.job = Unit.Job.LEAVE
	u.attack_t = 0.0
	u.contact_ok = false
	u.set_lights(false)
	u.lawful = true
	u.stop_at_goal = false
	u.speed_cap = 20.0
	u.keep_gap = 0.0
	u.goal_vel = Vector3.ZERO
	u.wake()
	# Away from the player along the roads.
	u.goal = u.car.global_position + (u.car.global_position - ctx.p_pos).normalized() * 400.0
	drive.locate(u)
	if u.road_idx >= 0:
		var best := -INF
		for e in ctx.router.fan(u.road_idx, u.road_i, 420.0, 8):
			var p := ctx.net.roads[e[0]].pos[e[1]]
			var score := p.distance_to(ctx.p_pos)
			if score > best:
				best = score
				u.goal = p
	u.replan_t = 0.0


# ------------------------------------------------------------------ units

func _reinforce(dt: float) -> void:
	if ctx.state != State.PURSUIT:
		return
	_reinforce_t -= dt
	if _reinforce_t > 0.0:
		return
	var have := 0
	for u in ctx.units:
		if u.valid() and not u.disabled and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH):
			have += 1
	if have >= ctx.cfg.max_units:
		_reinforce_t = 1.0
		return
	var kind := _pick_kind()
	var side := -1
	if ctx.cfg.head_on and have >= 1 and ctx.rng.randf() < 0.45:
		side = 1
	var spot := spawner.find_spot(ctx.rng.randf_range(230.0, 330.0) if have >= 1 else ctx.rng.randf_range(150.0, 190.0), side)
	if spot.is_empty():
		_reinforce_t = 0.7
		return
	# A unit that joins from behind is already at pursuit pace; one that waits ahead rolls slowly.
	var rel: Vector3 = spot["position"] - ctx.p_pos
	spot["speed"] = clampf(ctx.p_speed, 14.0, 42.0) if rel.dot(ctx.p_vel) < 0.0 else 9.0
	var u := spawner.spawn(kind, spot)
	_enlist(u)
	_reinforce_t = ctx.cfg.reinforce_delay if have >= 1 else 2.5


func _pick_kind() -> int:
	var cfg := ctx.cfg
	var total := cfg.patrol_weight + cfg.interceptor_weight + cfg.suv_weight
	if total <= 0.0:
		return Unit.Kind.PATROL
	var r := ctx.rng.randf() * total
	if r < cfg.patrol_weight:
		return Unit.Kind.PATROL
	if r < cfg.patrol_weight + cfg.interceptor_weight:
		return Unit.Kind.INTERCEPTOR
	return Unit.Kind.SUV


func _tick_units(dt: float) -> void:
	var n := ctx.units.size()
	if n == 0:
		return
	_replan_turn += 1
	var replans := 0
	for k in n:
		var u := ctx.units[k]
		if not u.valid():
			continue
		u.age += dt
		if u.job == Unit.Job.POST or u.job == Unit.Job.BLOCK:
			# Parked: no body to simulate until the player comes near.
			var wake_d := POST_WAKE if u.job == Unit.Job.POST else BLOCK_WAKE
			var parked := u.age > 3.0 and u.dist > (wake_d if u.car.freeze else wake_d + 15.0)
			if parked != u.car.freeze:
				u.car.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
				u.car.freeze = parked
			continue
		var far := (u.job == Unit.Job.CRUISE or u.job == Unit.Job.LEAVE) and not u.disabled and u.reverse_t <= 0.0 and (u.rails or u.on_road) and u.dist > (RAILS_OFF if u.rails else RAILS_ON)
		if far != u.rails:
			u.set_rails(far)
		if u.car.freeze and not u.rails:
			continue
		u.replan_t -= dt
		u.scan_t -= dt
		if u.replan_t <= 0.0 and replans < 2 and not u.disabled:
			replans += 1
			drive.replan(u)
			u.rail_new = true
			u.replan_t = (Drive.REPLAN_NEAR if u.dist < 140.0 else Drive.REPLAN_FAR) + float(u.uid % 4) * 0.03
		if u.scan_t <= 0.0 and not u.disabled:
			u.scan_t = Drive.SCAN_PERIOD + float(u.uid % 3) * 0.02
			drive.scan(u, ctx.space)
		if u.rails:
			# Nobody can see it: four ticks in one step.
			u.rail_dt += dt
			if u.dist < RAILS_SMOOTH or (_replan_turn + u.uid) % RAILS_EVERY == 0:
				drive.rails(u, u.rail_dt)
				u.rail_dt = 0.0
		else:
			drive.drive(u, dt)


func _housekeeping() -> void:
	# Lockdown and manhunt thin the traffic out (level_N.tres: traffic_cap).
	if Game.traffic != null and Game.traffic.has_method("set_density_cap"):
		var cap := 1.0
		if ctx.cfg != null and ctx.cfg.traffic_cap < 1.0:
			cap = ctx.cfg.traffic_cap * float(Game.traffic.call("get_density"))
		if not is_equal_approx(cap, _traffic_cap):
			_traffic_cap = cap
			Game.traffic.call("set_density_cap", cap)
	var cam_pos := ctx.cam.global_position if ctx.cam != null else ctx.p_pos
	var lit: Array[Unit] = []
	for u: Unit in ctx.units.duplicate():
		if not u.valid():
			ctx.units.erase(u)
			continue
		var pos := u.car.global_position
		u.set_far_look(pos.distance_to(cam_pos) > (SHADOW_DIST - 15.0 if u.far_look else SHADOW_DIST))
		# Wrecked: on its roof, in the water, or stuck for good.
		if not u.disabled:
			if u.flip_t > 2.5:
				_disable(u, "flipped")
			elif ctx.world.water_level_at(pos.x, pos.z) > pos.y + 0.5:
				u.wet_t += 0.25
				if u.wet_t > 1.0:
					_disable(u, "water")
			elif u.stuck_count >= 5:
				_disable(u, "stuck")
			else:
				u.wet_t = 0.0
		var gone := u.disabled or u.job == Unit.Job.LEAVE
		if gone and u.dist > 60.0 and spawner.remove(u):
			continue
		if not gone and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH) and u.dist > DROP_DIST and spawner.remove(u):
			continue
		if u.lights != null and u.lights.active:
			u.lights.real_light = false
			if pos.distance_to(cam_pos) < REAL_LIGHT_DIST:
				lit.append(u)
	lit.sort_custom(func(a: Unit, b: Unit) -> bool:
		return a.car.global_position.distance_squared_to(cam_pos) < b.car.global_position.distance_squared_to(cam_pos))
	for k in mini(lit.size(), REAL_LIGHTS):
		lit[k].lights.real_light = true
	var em: Array = []
	for u in ctx.units:
		if u.valid() and not u.disabled and u.lights != null and u.lights.active and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH):
			em.append({"position": u.car.global_position, "velocity": u.car.linear_velocity})
	_traffic_info["emergencies"] = em
	_traffic_info["closures"] = parts["roadblocks"].call("closures") if parts.has("roadblocks") else []
	_sync_physics_points(false)


func _disable(u: Unit, why: String) -> void:
	u.disabled = true
	u.disabled_reason = why
	u.attack_t = 0.0


## Far units keep the terrain collider under them (World.extra_physics_points), as race rivals do.
func _sync_physics_points(clear_only: bool) -> void:
	var w := ctx.world
	if w == null:
		return
	var pts := w.extra_physics_points
	for p in _phys_points:
		var i := pts.find(p)
		if i >= 0:
			pts.remove_at(i)
	_phys_points.clear()
	if clear_only:
		return
	for u in ctx.units:
		if u.valid() and not u.car.freeze and u.dist > PHYS_POINT_MIN:
			_phys_points.append(u.car.global_position)
	pts.append_array(_phys_points)


## Menu, map or console open mid-chase: everything stands still and resumes with its speed.
func _set_hold(on: bool) -> void:
	if on == _holding:
		return
	_holding = on
	if on:
		_hold.clear()
		for u in ctx.units:
			if u.valid() and u.rails:
				u.set_rails(false)
			_hold.append(ActivityBase.hold_car(u.car) if u.valid() else {})
		_player_hold = ActivityBase.hold_car(ctx.player)
		return
	for snap in _hold:
		ActivityBase.release_car(snap)
	_hold.clear()
	ActivityBase.release_car(_player_hold)
	_player_hold = {}


func _exit_tree() -> void:
	_sync_physics_points(true)
