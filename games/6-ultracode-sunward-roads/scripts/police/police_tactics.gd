extends RefCounted
## Who does what in a chase: gives every pursuing unit a role and, each physics tick, the point it drives to.
## Roles: LEAD sits on the player's tail, FLANK_L / FLANK_R come alongside, BOX_FRONT gets in front and slows
## down, HEAD_ON arrives from ahead and blocks the lane. At most two units attack (nudge, PIT) at any moment and
## every attack is followed by a cooldown, so a single hit never decides a chase.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")

const ROLE_PERIOD := 0.5
## Gap the lead keeps to the player's rear bumper while it only follows (m).
const FOLLOW_GAP := 7.0
## Where the lead car pulls up when the player stops: at the rear quarter on the traffic side, not straight behind
## (that is where the chase camera sits).
const STOP_BACK := 6.2
const STOP_SIDE := 2.7
const SUPPORT_GAP := 15.0
const FLANK_SIDE := 3.1
const MAX_ATTACKERS := 2
## A PIT / nudge is broken off after this long without contact.
const ATTACK_TIME := 5.0
## Police never attack above this speed (m/s): a PIT at motorway speed is a crash, not a tactic.
const ATTACK_MAX_SPEED := 50.0
const SEARCH_SPEED := 24.0
const SEARCH_REACH := 14.0
## Out of sight the units drive to where the player would be by now, at most this far past the last known place.
const GHOST_REACH := 170.0
## A search starts with one unit that sweeps on along the road the player took, at pursuit pace, this far past
## the last known place (or to the end of that road). Turning off, hiding or simply being faster shakes it off;
## driving on at the same pace does not.
const SWEEP_REACH := 1200.0
## The sweeping unit aims this far ahead of where it is on that road.
const SWEEP_AHEAD := 260.0

var ctx: Ctx
var _role_t: float = 0.0
var _search_pts: Array[Vector3] = []
var _search_next: int = 0
var _sweeper: int = -1
var _sweep_road: int = -1
var _sweep_dir: int = 1
## Road index the sweeping unit has reached and the metres of road it still has to sweep.
var _sweep_i: int = 0
var _sweep_left: float = 0.0
## Attacks started (tests, report).
var stats := {"nudges": 0, "pits": 0, "boxes": 0}


func setup(c: Ctx) -> void:
	ctx = c


func update(dt: float) -> void:
	_role_t -= dt
	if _role_t <= 0.0:
		_role_t = ROLE_PERIOD
		_assign_roles()
	for u in ctx.units:
		if not u.valid() or u.disabled:
			continue
		u.attack_cd = maxf(u.attack_cd - dt, 0.0)
		match u.job:
			Unit.Job.PURSUE:
				_pursue(u, dt)
			Unit.Job.SEARCH:
				_search(u)


# ------------------------------------------------------------------ roles

func _assign_roles() -> void:
	var ch: Array[Unit] = []
	for u in ctx.units:
		if u.valid() and not u.disabled and u.job == Unit.Job.PURSUE:
			u.dist = u.car.global_position.distance_to(ctx.p_pos)
			ch.append(u)
	ch.sort_custom(func(a: Unit, b: Unit) -> bool: return a.dist < b.dist)
	var cfg := ctx.cfg
	var behind: Array[Unit] = []
	for u in ch:
		var rel := u.car.global_position - ctx.p_pos
		var ahead := rel.dot(_travel())
		# A unit well in front of the player that drives towards them blocks; everyone else chases.
		if ahead > 35.0 and cfg != null and cfg.head_on and u.dist < 320.0:
			u.role = Unit.Role.HEAD_ON
		else:
			behind.append(u)
	var k := 0
	for u in behind:
		match k:
			0:
				u.role = Unit.Role.LEAD
			1:
				u.role = Unit.Role.FLANK_L
			2:
				u.role = Unit.Role.FLANK_R
			3:
				u.role = Unit.Role.BOX_FRONT if (cfg != null and cfg.box_in) else Unit.Role.LEAD
			_:
				u.role = Unit.Role.LEAD
		u.rank = k
		k += 1


## Where the player would be by now had they kept going the way they were last seen to go, along their road.
func _dead_reckoning() -> Vector3:
	var v := ctx.lkp_vel
	v.y = 0.0
	var reach := minf(v.length() * ctx.unseen_t, GHOST_REACH)
	if reach < 6.0 or ctx.lkp_road < 0:
		return ctx.lkp
	var r: RoadNetwork.Road = ctx.net.roads[ctx.lkp_road]
	var n := r.pos.size()
	var i := ctx.lkp_i + ctx.lkp_dir * int(reach / r.ds)
	i = posmod(i, n) if r.loop else clampi(i, 0, n - 1)
	return r.pos[i]


## Direction the player travels (their heading when standing).
func _travel() -> Vector3:
	var v := ctx.p_vel
	v.y = 0.0
	return v.normalized() if v.length() > 2.5 else ctx.p_fwd


func attackers() -> int:
	var n := 0
	for u in ctx.units:
		if u.valid() and u.attack_t > 0.0:
			n += 1
	return n


# ------------------------------------------------------------------ pursuit goals

func _pursue(u: Unit, dt: float) -> void:
	var cfg := ctx.cfg
	var t := _travel()
	var right := Vector3(-t.z, 0.0, t.x)
	# Out of sight: drive to where the player was last seen.
	var target := ctx.p_pos if ctx.seen else ctx.lkp
	var tv := ctx.p_vel if ctx.seen else Vector3.ZERO
	u.goal_vel = tv
	u.stop_at_goal = false
	u.contact_ok = false
	u.speed_cap = 200.0
	u.lawful = false
	u.station = ctx.seen
	if not ctx.seen:
		u.goal = _dead_reckoning()
		u.keep_gap = 0.0
		u.attack_t = 0.0
		return
	var slow := ctx.p_speed < 6.0
	if u.attack_t > 0.0:
		u.attack_t -= dt
		if u.attack_t <= 0.0 or ctx.p_speed > ATTACK_MAX_SPEED + 6.0:
			_end_attack(u)
	match u.role:
		Unit.Role.LEAD:
			u.goal = target
			u.keep_gap = FOLLOW_GAP + float(maxi(u.rank - 3, 0)) * SUPPORT_GAP * 0.6 + (SUPPORT_GAP if u.rank >= 3 else 0.0)
			if u.rank == 0 and slow:
				u.goal = target - t * STOP_BACK - right * STOP_SIDE
				u.keep_gap = 0.0
			if u.rank == 0 and cfg != null and not slow:
				if u.attack_t > 0.0:
					_attack_goal(u, t, right)
				elif cfg.pit and _may_attack(u):
					_begin_attack(u, true)
		Unit.Role.FLANK_L, Unit.Role.FLANK_R:
			var side := -1.0 if u.role == Unit.Role.FLANK_L else 1.0
			# Alongside the player, a car's width away; closing in when it presses.
			var off := FLANK_SIDE
			if u.attack_t > 0.0:
				off = 1.7
				u.contact_ok = true
			elif cfg != null and cfg.nudge and not slow and _may_attack(u) and _alongside(u, t):
				_begin_attack(u, false)
			u.goal = target + right * side * off + t * (0.5 if not slow else -0.5)
			u.keep_gap = 0.0
		Unit.Role.BOX_FRONT:
			# In front of the player, a little slower than they are: the box closes when the flanks are in place.
			u.goal = target + t * (9.0 if not slow else 5.5)
			u.goal_vel = tv * 0.82
			u.keep_gap = 0.0
		Unit.Role.HEAD_ON:
			_head_on(u, t)


func _may_attack(u: Unit) -> bool:
	return u.attack_cd <= 0.0 and u.attack_t <= 0.0 and attackers() < MAX_ATTACKERS and ctx.p_speed < ATTACK_MAX_SPEED \
		and ctx.p_speed > 8.0 and u.dist < 22.0


func _alongside(u: Unit, t: Vector3) -> bool:
	var rel := u.car.global_position - ctx.p_pos
	return absf(rel.dot(t)) < 3.5


func _begin_attack(u: Unit, pit: bool) -> void:
	u.attack_t = ATTACK_TIME
	u.attack_pit = pit
	# Hit the side the unit is already on (the rear quarter that is nearer).
	var t := _travel()
	var right := Vector3(-t.z, 0.0, t.x)
	u.attack_side = 1.0 if (u.car.global_position - ctx.p_pos).dot(right) >= 0.0 else -1.0
	stats["pits" if pit else "nudges"] += 1


func _end_attack(u: Unit) -> void:
	u.attack_t = 0.0
	u.attack_cd = ctx.cfg.attack_cooldown if ctx.cfg != null else 12.0


## A hit on the player was felt by this unit: the attack is over, the cooldown runs.
func on_contact(u: Unit) -> void:
	if u.attack_t > 0.0:
		_end_attack(u)
	else:
		u.attack_cd = maxf(u.attack_cd, 3.0)


## PIT: come up beside the rear wheel, then turn into the rear quarter.
func _attack_goal(u: Unit, t: Vector3, right: Vector3) -> void:
	var rel := u.car.global_position - ctx.p_pos
	var along := rel.dot(t)
	var side := u.attack_side
	u.contact_ok = true
	u.keep_gap = 0.0
	if along < -5.5 or absf(rel.dot(right)) < 1.4:
		# Still behind: move out to the side first.
		u.goal = ctx.p_pos + right * side * 2.6 - t * 2.0
	else:
		# Beside the rear axle: steer into it (the goal lies across the player's tail).
		u.goal = ctx.p_pos - right * side * 0.6 + t * 1.2
		u.goal_vel = ctx.p_vel * 1.04


## A unit ahead of the player: drive towards them, then stand across their lane a little before they arrive.
func _head_on(u: Unit, t: Vector3) -> void:
	var rel := u.car.global_position - ctx.p_pos
	var ahead := rel.dot(t)
	var closing := ctx.p_speed + u.car.speed_ms
	var eta := ahead / maxf(closing, 1.0)
	if ahead < 8.0:
		# Passed: turn round and chase.
		u.role = Unit.Role.LEAD
		u.goal = ctx.p_pos
		u.keep_gap = FOLLOW_GAP + SUPPORT_GAP
		return
	if eta < 3.2 or ahead < 70.0:
		# Block: stop on the player's line.
		u.goal = u.car.global_position + (ctx.p_pos - u.car.global_position).normalized() * 6.0
		u.goal.y = u.car.global_position.y
		u.goal_vel = Vector3.ZERO
		u.stop_at_goal = true
		u.keep_gap = 0.0
	else:
		u.goal = ctx.p_pos + t * minf(ahead * 0.5, 60.0)
		u.goal_vel = Vector3.ZERO
		u.keep_gap = 0.0
		u.speed_cap = 38.0


# ------------------------------------------------------------------ search

## Search points round the last known position: the place itself, then every way the player could have taken.
func begin_search() -> void:
	_search_pts.clear()
	_search_next = 0
	_search_pts.append(ctx.lkp)
	if ctx.lkp_road >= 0:
		var ahead: Array[Vector3] = []
		var other: Array[Vector3] = []
		for d: float in [140.0, 300.0]:
			for e in ctx.router.fan(ctx.lkp_road, ctx.lkp_i, d, 10):
				var r: RoadNetwork.Road = ctx.net.roads[e[0]]
				var p := r.pos[e[1]]
				# The way the player was heading comes first.
				var v := ctx.lkp_vel
				v.y = 0.0
				if v.length() > 2.0 and (p - ctx.lkp).normalized().dot(v.normalized()) > 0.2:
					ahead.append(p)
				else:
					other.append(p)
		_search_pts.append_array(ahead)
		_search_pts.append_array(other)
	_sweeper = -1
	_sweep_road = -1
	var moving := Vector2(ctx.lkp_vel.x, ctx.lkp_vel.z).length() >= 2.0
	if ctx.lkp_road >= 0 and moving:
		_sweep_road = ctx.lkp_road
		_sweep_dir = ctx.lkp_dir
		_sweep_i = ctx.lkp_i
		_sweep_left = SWEEP_REACH
	var nearest := INF
	for u in ctx.units:
		if u.valid() and not u.disabled and (u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH):
			u.job = Unit.Job.SEARCH
			u.search_point = Vector3.INF
			u.attack_t = 0.0
			# The unit closest to where the player was last seen keeps going the way they went.
			var d := u.car.global_position.distance_to(ctx.lkp)
			if d < nearest:
				nearest = d
				_sweeper = u.uid


## The sweeping unit follows the road the player took, a few hundred metres at a time. False when the sweep is over.
func _sweep(u: Unit) -> bool:
	var r: RoadNetwork.Road = ctx.net.roads[_sweep_road]
	var n := r.pos.size()
	var pos := u.car.global_position
	# Progress: every road point the unit has passed.
	for k in 16:
		if _sweep_left <= 0.0:
			break
		var nxt := _sweep_i + _sweep_dir
		if not r.loop and (nxt < 0 or nxt > n - 1):
			_sweep_left = 0.0
			break
		nxt = posmod(nxt, n)
		if pos.distance_squared_to(r.pos[nxt]) >= pos.distance_squared_to(r.pos[_sweep_i]):
			break
		_sweep_i = nxt
		_sweep_left -= r.ds
	if _sweep_left <= 0.0:
		return false
	var gi := _sweep_i + _sweep_dir * maxi(int(minf(SWEEP_AHEAD, _sweep_left) / r.ds), 1)
	gi = posmod(gi, n) if r.loop else clampi(gi, 0, n - 1)
	u.goal = r.pos[gi]
	u.goal_vel = Vector3.ZERO
	u.station = false
	u.stop_at_goal = false
	u.contact_ok = false
	u.lawful = false
	u.keep_gap = 0.0
	u.speed_cap = 200.0
	return true


func search_points() -> Array[Vector3]:
	return _search_pts


func _search(u: Unit) -> void:
	if u.uid == _sweeper and _sweep_road >= 0:
		if _sweep(u):
			return
		# The end of the sweep: from here on it searches like the others.
		_sweeper = -1
		_sweep_road = -1
	if u.search_point == Vector3.INF or u.car.global_position.distance_to(u.search_point) < SEARCH_REACH:
		if _search_pts.is_empty():
			u.search_point = ctx.lkp
		else:
			u.search_point = _search_pts[_search_next % _search_pts.size()]
			_search_next += 1
	u.goal = u.search_point
	u.goal_vel = Vector3.ZERO
	u.station = false
	u.stop_at_goal = false
	u.contact_ok = false
	u.lawful = false
	u.keep_gap = 0.0
	# Fast to the place, then at a searching pace.
	var far := u.car.global_position.distance_to(u.search_point)
	u.speed_cap = clampf(SEARCH_SPEED + (far - 110.0) * 0.2, SEARCH_SPEED, 55.0)
