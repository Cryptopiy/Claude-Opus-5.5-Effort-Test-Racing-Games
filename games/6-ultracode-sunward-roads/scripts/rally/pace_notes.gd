extends RefCounted
## Co-driver pace notes for a stretch of a rally road (Murkholm Fen stages and the rallycross laps), built once per
## event from the road centreline and the baked feature list (WorldData.meta.rally.features):
##   corners: grade 1 (slowest) .. 6 (flat out) from the tightest radius, 0 = hairpin; direction -1 left / +1 right;
##            modifiers "long" (over 100 degrees), "tightens" / "opens" (radius at the exit vs the entry);
##   cautions: ford, bridge, jump, mud, logs (corduroy) from the features, crest from the height profile.
## Arclengths are cumulative from `sa` towards `sb` (loops past the seam and several laps work), so the HUD can
## compare them with the race tracker directly. Pure data: no nodes, safe to call from tests.

## Minimum radius (m) of each grade, slowest first: below 12 m is a hairpin (grade 0), above 260 m not a corner.
const GRADE_R: Array[float] = [12.0, 24.0, 42.0, 68.0, 105.0, 160.0]
const CORNER_R := 260.0
const STEP := 4.0
const SPAN := 10.0          # half span of the heading difference that measures curvature
const GAP := 10.0           # straight bits shorter than this do not split a corner
const MIN_TURN := 0.26      # rad: gentler bends are not called
const CREST_DROP := 1.1     # m of height below the chord over +-18 m that makes a crest
const CAUTION_KINDS := {"ford": &"ford", "bridge": &"bridge", "jump": &"jump", "mud": &"mud", "corduroy": &"logs"}


## Notes between sa and sb (cumulative arclengths, sb > sa for dir +1) sorted by distance travelled. Every note:
## {"s": start arclength, "end": end arclength, "kind": &"corner" | &"ford" | &"bridge" | &"jump" | &"mud" | &"logs" |
## &"crest" | &"finish", "dir": -1 / 0 / +1, "grade": 0..6 (corners), "mods": PackedStringArray, "name": String,
## "text": the call ("Left 3 tightens", "Ford", "Jump · Rook's Leap")}.
static func build(road: RoadNetwork.Road, sa: float, sb: float, dir: int, features: Array) -> Array:
	var notes: Array = []
	var span := absf(sb - sa)
	var n := int(span / STEP)
	if road == null or n < 3:
		return notes
	# Signed curvature per sample along the travel direction (+ = turning right).
	var kap := PackedFloat32Array()
	kap.resize(n + 1)
	for k in n + 1:
		var s := sa + dir * k * STEP
		var t1 := road.flat_tangent_at(s - dir * SPAN) * dir
		var t2 := road.flat_tangent_at(s + dir * SPAN) * dir
		var ang := atan2(t1.x * t2.z - t1.z * t2.x, t1.x * t2.x + t1.z * t2.z)
		kap[k] = ang / (2.0 * SPAN)
	var k0 := 0
	while k0 <= n:
		if absf(kap[k0]) < 1.0 / CORNER_R:
			k0 += 1
			continue
		var sg := signf(kap[k0])
		var k1 := k0
		var gap := 0
		var last := k0
		while k1 + 1 <= n:
			var q := kap[k1 + 1]
			if signf(q) == sg and absf(q) >= 1.0 / CORNER_R:
				gap = 0
				last = k1 + 1
			elif signf(q) == -sg and absf(q) >= 1.0 / CORNER_R:
				break
			else:
				gap += 1
				if gap * STEP > GAP:
					break
			k1 += 1
		var parts: Array = []
		_split(kap, k0, last, parts)
		for pr: Array in parts:
			var note := _corner(kap, pr[0], pr[1], sg)
			if not note.is_empty():
				note["s"] = sa + dir * int(pr[0]) * STEP
				note["end"] = sa + dir * int(pr[1]) * STEP
				notes.append(note)
		k0 = last + 1
	_add_crests(notes, road, sa, dir, n)
	_add_features(notes, road, sa, sb, dir, features)
	notes.append({"s": sb, "end": sb, "kind": &"finish", "dir": 0, "grade": -1, "mods": PackedStringArray(), "name": "",
		"text": "Finish"})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (float(a["s"]) - sa) * dir < (float(b["s"]) - sa) * dir)
	return notes


## A same-hand run with a clear easing in the middle is two corners (an S of one hand, a double apex): split
## recursively at the weakest sample when both sides peak at more than twice its curvature.
static func _split(kap: PackedFloat32Array, a: int, b: int, out: Array) -> void:
	if (b - a) * STEP >= 36.0:
		var mi := -1
		var mv := INF
		for k in range(a + 3, b - 2):
			if absf(kap[k]) < mv:
				mv = absf(kap[k])
				mi = k
		if mi > 0:
			var la := 0.0
			var lb := 0.0
			for k in range(a, mi):
				la = maxf(la, absf(kap[k]))
			for k in range(mi + 1, b + 1):
				lb = maxf(lb, absf(kap[k]))
			if mv < 0.5 * minf(la, lb):
				_split(kap, a, mi, out)
				_split(kap, mi + 1, b, out)
				return
	out.append([a, b])


static func _corner(kap: PackedFloat32Array, k0: int, k1: int, sg: float) -> Dictionary:
	var turn := 0.0
	var kmax := 0.0
	for k in range(k0, k1 + 1):
		turn += absf(kap[k]) * STEP
		kmax = maxf(kmax, absf(kap[k]))
	if turn < MIN_TURN:
		return {}
	var r := 1.0 / maxf(kmax, 0.0001)
	var grade := 6
	for g in GRADE_R.size():
		if r < GRADE_R[g]:
			grade = g
			break
	var mods := PackedStringArray()
	if turn > deg_to_rad(100.0) and grade > 0:
		mods.append("long")
	var third := maxi((k1 - k0 + 1) / 3, 1)
	if k1 - k0 >= 5:
		var a := 0.0
		var b := 0.0
		for k in third:
			a = maxf(a, absf(kap[k0 + k]))
			b = maxf(b, absf(kap[k1 - k]))
		if b > a * 1.45:
			mods.append("tightens")
		elif a > b * 1.45:
			mods.append("opens")
	var d := 1 if sg > 0.0 else -1
	var head := ("Right" if d > 0 else "Left")
	var text := ("Hairpin %s" % head.to_lower()) if grade == 0 else "%s %d" % [head, grade]
	if not mods.is_empty():
		text += " " + " ".join(mods)
	return {"kind": &"corner", "dir": d, "grade": grade, "mods": mods, "name": "", "text": text, "radius": snappedf(r, 1.0),
		"turn": snappedf(rad_to_deg(turn), 1.0)}


## Crests: the road rises to a brow and drops (height below the chord), not already a jump.
static func _add_crests(notes: Array, road: RoadNetwork.Road, sa: float, dir: int, n: int) -> void:
	var last := -INF
	for k in range(5, n - 4):
		var s := sa + dir * k * STEP
		var y := road.point_at(s).y
		var bump := y - (road.point_at(s - 18.0).y + road.point_at(s + 18.0).y) * 0.5
		if bump > CREST_DROP and k * STEP - last > 60.0:
			last = k * STEP
			notes.append({"s": s - dir * 12.0, "end": s, "kind": &"crest", "dir": 0, "grade": -1, "mods": PackedStringArray(),
				"name": "", "text": "Over crest"})


static func _add_features(notes: Array, road: RoadNetwork.Road, sa: float, sb: float, dir: int, features: Array) -> void:
	var lo := minf(sa, sb)
	var hi := maxf(sa, sb)
	for f: Dictionary in features:
		if String(f.get("road", "")) != road.id or not CAUTION_KINDS.has(String(f.get("kind", ""))):
			continue
		var kind: StringName = CAUTION_KINDS[String(f["kind"])]
		var f0 := float(f.get("s0", f.get("s", 0.0)))
		var f1 := float(f.get("s1", f.get("s", 0.0)))
		var offs: Array[float] = [0.0]
		if road.loop:
			offs.clear()
			for lap in range(int(floor(lo / road.length)) - 1, int(ceil(hi / road.length)) + 1):
				offs.append(lap * road.length)
		for o: float in offs:
			var a := (f0 if dir > 0 else f1) + o
			var b := (f1 if dir > 0 else f0) + o
			if a < lo - 1.0 or a > hi + 1.0:
				continue
			# Fords and jumps replace a crest called at the same place.
			if kind == &"jump":
				for i in range(notes.size() - 1, -1, -1):
					if notes[i]["kind"] == &"crest" and absf(float(notes[i]["s"]) - a) < 45.0:
						notes.remove_at(i)
			var nm := String(f.get("name", ""))
			var text := {&"ford": "Water, ford", &"bridge": "Bridge, narrow", &"jump": "Jump", &"mud": "Mud, keep in",
				&"logs": "Logs, bumpy"}[kind] as String
			if kind == &"jump" and nm != "":
				text = "Jump · %s" % nm
			if kind == &"ford" and absf(b - a) > 25.0:
				text = "Long water, ford"
			notes.append({"s": a, "end": b, "kind": kind, "dir": 0, "grade": -1, "mods": PackedStringArray(), "name": nm,
				"text": text})


## Index of the first note whose start is still ahead of `s` (or the last note).
static func next_index(notes: Array, s: float, dir: int, from := 0) -> int:
	var i := clampi(from, 0, maxi(notes.size() - 1, 0))
	while i < notes.size() - 1 and (float(notes[i]["s"]) - s) * dir < -2.0:
		i += 1
	return i
