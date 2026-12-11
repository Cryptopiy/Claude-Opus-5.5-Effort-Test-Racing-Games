extends Control
## Co-driver panel (left edge, a third down the screen) during a Murkholm Fen stage or the rallycross: the next pace
## note large (corner arrow bent by the grade with the grade number, or a caution glyph: ford, bridge, jump, crest,
## mud, logs, finish) with the distance to it, the two notes after it small, and on stages the live delta to the
## best run plus the split delta for a few seconds after each split. Visible from the countdown until the finish;
## drawn with the ui_style tokens like the rest of the HUD (hud.gd adds it). Notes come from pace_notes.gd.

const Style := preload("res://scripts/ui/ui_style.gd")
const PaceNotes := preload("res://scripts/rally/pace_notes.gd")
const ActivityData := preload("res://scripts/activities/activity_data.gd")

const X := 28.0
const Y_FRAC := 0.3
const W := 292.0
const BIG := 74.0
const ROW := 30.0
const CALL_AHEAD := 260.0     # m: a note further away than this is shown dimmed as "later"
const FADE := 5.0
## Kinds that warn (accent) instead of steering (white).
const CAUTION := {&"ford": true, &"bridge": true, &"jump": true, &"mud": true, &"logs": true, &"crest": true}

var notes: Array = []
## Session the notes were built for.
var _session: RefCounted = null
var _next := 0
var _s := 0.0
var _dir := 1
var _alpha := 0.0
var _delta := NAN
var _split := NAN
var _split_a := 0.0
var _progress := 0.0
var _total := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## The running rally session (stage or rallycross) in its countdown or run, else null.
static func rally_session() -> RefCounted:
	if Game.activities == null:
		return null
	var s: RefCounted = Game.activities.get("session")
	if s == null or s.get("data") == null:
		return null
	var kind := String((s.get("data") as ActivityData).kind)
	if kind != "rally_stage" and kind != "rallycross":
		return null
	var st := int(s.get("state"))
	return s if st == 2 or st == 3 else null


func _process(dt: float) -> void:
	var s := rally_session()
	var target := 1.0 if s != null else 0.0
	_alpha = move_toward(_alpha, target, dt * FADE)
	if s != null:
		if s != _session:
			_build(s)
		var tr: Object = s.get("tracker")
		_s = float(tr.get("s"))
		if int(s.get("state")) == 2:
			_s = float(s.call("gate_s", 0))
		_next = PaceNotes.next_index(notes, _s, _dir, _next)
		var d: Variant = s.get("delta")
		_delta = float(d) if d != null else NAN
		var sd: Variant = s.get("split_delta")
		_split = float(sd) if sd != null else NAN
		_split_a = clampf(float(s.get("split_delta_t")) if s.get("split_delta_t") != null else 0.0, 0.0, 1.0)
		_progress = (_s - float(s.call("gate_s", 0))) * _dir
	elif _alpha <= 0.0:
		_session = null
	if _alpha > 0.0 or visible:
		queue_redraw()


func _build(s: RefCounted) -> void:
	_session = s
	var data: ActivityData = s.get("data")
	var road: RoadNetwork.Road = s.get("road")
	_dir = data.dir if data.dir != 0 else 1
	var sa := float(data.gates[0])
	var sb := float(data.gates[data.gates.size() - 1])
	_total = absf(sb - sa)
	var feats: Array = []
	var wd: WorldData = Game.world.get("data") if Game.world != null else null
	if wd != null:
		feats = (wd.meta.get("rally", {}) as Dictionary).get("features", [])
	notes = PaceNotes.build(road, sa, sb, _dir, feats)
	_next = 0
	print("[rally] pace notes %s: %d notes" % [data.id, notes.size()])


## Snapshot for tests: {"visible", "next": note, "distance", "count"}.
func debug_state() -> Dictionary:
	var n: Dictionary = notes[_next] if _next < notes.size() else {}
	return {"visible": _alpha > 0.5, "next": n, "distance": (float(n.get("s", 0.0)) - _s) * _dir if not n.is_empty() else -1.0,
		"count": notes.size(), "delta": _delta}


func _draw() -> void:
	if _alpha <= 0.01 or notes.is_empty():
		return
	var a := _alpha
	var top := floorf(size.y * Y_FRAC)
	var y := top
	# Header: co-driver caps + stage distance.
	Style.draw_text(self, "CO-DRIVER", Vector2(X, y + 12.0), Style.SIZE_MICRO, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_LEFT, -1, 700, false, 2)
	var dist := "%.1f / %.1f km" % [clampf(_progress, 0.0, _total) / 1000.0, _total / 1000.0]
	Style.draw_text(self, dist, Vector2(X, y + 12.0), Style.SIZE_MICRO, Style.fade(Style.TEXT_FAINT, a), HORIZONTAL_ALIGNMENT_RIGHT, W, 600)
	y += 20.0
	var box := Rect2(X, y, W, BIG + 16.0)
	Style.draw_round_rect(self, box, Style.fade(Style.BG, Style.BG.a * a), 10)
	var n: Dictionary = notes[_next]
	var d := (float(n["s"]) - _s) * _dir
	var caution := CAUTION.has(n["kind"])
	var tone := Style.ACCENT if caution else Style.TEXT
	var far := d > CALL_AHEAD
	var ka := a * (0.55 if far else 1.0)
	var gc := Vector2(X + 8.0 + BIG * 0.5, y + 8.0 + BIG * 0.5)
	Style.draw_round_rect(self, Rect2(X + 8.0, y + 8.0, BIG, BIG), Style.fade(Style.ACCENT if caution else Style.TEXT, 0.12 * ka), 8)
	draw_note(self, n, gc, BIG * 0.36, Style.fade(tone, ka))
	var tx := X + BIG + 22.0
	Style.draw_text(self, String(n["text"]), Vector2(tx, y + 36.0), Style.SIZE_TITLE, Style.fade(tone, ka), HORIZONTAL_ALIGNMENT_LEFT,
		W - BIG - 28.0, 600)
	var when := "now" if d < 15.0 else ("%d m" % int(snappedf(d, 10.0)))
	Style.draw_text(self, when, Vector2(tx, y + 62.0), Style.SIZE_BODY, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_LEFT, -1, 600)
	# Distance bar: fills as the note comes closer (the last CALL_AHEAD metres).
	Style.draw_bar(self, Rect2(tx, y + 72.0, W - BIG - 36.0, 3.0), clampf(1.0 - d / CALL_AHEAD, 0.0, 1.0),
		Style.fade(tone, 0.9 * a), Style.fade(Style.TRACK, a))
	y += BIG + 22.0
	# The two notes after it ("into" when they follow within 40 m of the one before).
	for k in range(1, 3):
		if _next + k >= notes.size():
			break
		var m: Dictionary = notes[_next + k]
		var prev: Dictionary = notes[_next + k - 1]
		var gap := (float(m["s"]) - float(prev["end"])) * _dir
		var c2 := CAUTION.has(m["kind"])
		var t2 := Style.ACCENT if c2 else Style.TEXT
		var ra := a * (0.85 if k == 1 else 0.6)
		Style.draw_round_rect(self, Rect2(X, y, W, ROW), Style.fade(Style.BG, Style.BG.a * ra * 0.8), 8)
		draw_note(self, m, Vector2(X + 17.0, y + ROW * 0.5), 9.0, Style.fade(t2, ra))
		var lead := "into " if gap < 40.0 else ""
		Style.draw_text(self, lead + String(m["text"]), Vector2(X + 36.0, y + 20.0), Style.SIZE_SMALL, Style.fade(t2, ra),
			HORIZONTAL_ALIGNMENT_LEFT, W - 90.0, 600)
		Style.draw_text(self, "%d m" % int(snappedf((float(m["s"]) - _s) * _dir, 10.0)), Vector2(X, y + 20.0), Style.SIZE_MICRO,
			Style.fade(Style.TEXT_FAINT, ra), HORIZONTAL_ALIGNMENT_RIGHT, W - 10.0, 600)
		y += ROW + 4.0
	# Delta to the best run, and the split delta while it is fresh.
	if not is_nan(_delta):
		y += 4.0
		var dc := Style.GOOD if _delta <= 0.0 else Style.BAD
		Style.draw_text(self, "DELTA", Vector2(X, y + 16.0), Style.SIZE_MICRO, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_LEFT, -1, 700, false, 2)
		Style.draw_text(self, _delta_text(_delta), Vector2(X + 56.0, y + 18.0), Style.SIZE_TITLE, Style.fade(dc, a), HORIZONTAL_ALIGNMENT_LEFT, -1, 600, true)
		y += 26.0
	if not is_nan(_split) and _split_a > 0.0:
		var sc := Style.GOOD if _split <= 0.0 else Style.BAD
		var sa2 := a * _split_a
		Style.draw_text(self, "SPLIT", Vector2(X, y + 16.0), Style.SIZE_MICRO, Style.fade(Style.TEXT_DIM, sa2), HORIZONTAL_ALIGNMENT_LEFT, -1, 700, false, 2)
		Style.draw_text(self, _delta_text(_split), Vector2(X + 56.0, y + 18.0), Style.SIZE_TITLE, Style.fade(sc, sa2), HORIZONTAL_ALIGNMENT_LEFT, -1, 600, true)


static func _delta_text(d: float) -> String:
	return ("+%.2f s" % d) if d > 0.0 else ("-%.2f s" % -d)


## Pace note glyph centred on c (s = half size): a corner arrow bent by the grade with the grade digit, or a caution
## sign. Static so the map / tests can draw notes too.
static func draw_note(ci: CanvasItem, n: Dictionary, c: Vector2, s: float, col: Color) -> void:
	var lw := maxf(s * 0.22, 2.0)
	match n["kind"]:
		&"corner":
			var grade := int(n["grade"])
			var dir := float(n["dir"])
			var bend := deg_to_rad(lerpf(178.0, 28.0, clampf(grade / 6.0, 0.0, 1.0)))
			var r := s * 0.62
			var base := c + Vector2(-dir * s * 0.35, s * 0.95)
			var knee := base + Vector2(0, -s * 0.75)
			ci.draw_line(base, knee, col, lw, true)
			var ctr := knee + Vector2(dir * r, 0)
			var a0 := PI if dir > 0 else 0.0
			var pts := PackedVector2Array()
			for i in 13:
				var t := a0 + dir * bend * i / 12.0
				pts.append(ctr + Vector2(cos(t), sin(t)) * r)
			ci.draw_polyline(pts, col, lw, true)
			var tip := pts[pts.size() - 1]
			var tg := (tip - pts[pts.size() - 2]).normalized()
			var nrm := Vector2(-tg.y, tg.x)
			ci.draw_colored_polygon(PackedVector2Array([tip + tg * lw * 1.6, tip + nrm * lw * 1.4, tip - nrm * lw * 1.4]), col)
			if s >= 14.0:
				var label := "H" if grade == 0 else str(grade)
				Style.draw_text(ci, label, c + Vector2(dir * -s * 0.05 - (s * 0.95 if dir > 0 else -s * 0.45), s * 0.95),
					int(s * 0.9), col, HORIZONTAL_ALIGNMENT_LEFT, -1, 700, true, 0, 0.6)
		&"ford":
			for k in 3:
				var pts2 := PackedVector2Array()
				for i in 13:
					var x := -0.9 + i * 0.15
					pts2.append(c + Vector2(x, -0.45 + k * 0.45 + sin(x * 6.0) * 0.13) * s)
				ci.draw_polyline(pts2, col, lw * 0.8, true)
		&"bridge":
			ci.draw_rect(Rect2(c + Vector2(-0.95, -0.1) * s, Vector2(1.9, 0.3) * s), col)
			for x2 in [-0.7, -0.2, 0.3, 0.8]:
				ci.draw_line(c + Vector2(x2, -0.1) * s, c + Vector2(x2, -0.6) * s, col, lw * 0.6, true)
			ci.draw_line(c + Vector2(-0.95, -0.6) * s, c + Vector2(0.95, -0.6) * s, col, lw * 0.6, true)
			ci.draw_arc(c + Vector2(0, 0.85) * s, s * 0.55, PI, TAU, 10, col, lw * 0.6, true)
		&"jump":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.95, 0.7) * s, c + Vector2(0.1, 0.7) * s, c + Vector2(0.1, -0.05) * s]), col)
			ci.draw_arc(c + Vector2(0.5, 0.1) * s, s * 0.5, deg_to_rad(200.0), deg_to_rad(330.0), 10, col, lw * 0.7, true)
			ci.draw_circle(c + Vector2(0.88, 0.5) * s, s * 0.15, col, true, -1.0, true)
		&"crest":
			ci.draw_arc(c + Vector2(0, 0.9) * s, s * 1.0, deg_to_rad(205.0), deg_to_rad(335.0), 14, col, lw, true)
			ci.draw_line(c + Vector2(0, -0.75) * s, c + Vector2(0, -0.2) * s, col, lw * 0.6, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.95) * s, c + Vector2(0.22, -0.6) * s, c + Vector2(-0.22, -0.6) * s]), col)
		&"mud":
			ci.draw_circle(c + Vector2(-0.35, 0.25) * s, s * 0.42, col, true, -1.0, true)
			ci.draw_circle(c + Vector2(0.35, 0.35) * s, s * 0.32, col, true, -1.0, true)
			ci.draw_circle(c + Vector2(0.25, -0.45) * s, s * 0.17, col, true, -1.0, true)
			ci.draw_circle(c + Vector2(-0.5, -0.5) * s, s * 0.12, col, true, -1.0, true)
		&"logs":
			for k2 in 4:
				ci.draw_circle(c + Vector2(-0.72 + k2 * 0.48, 0.2) * s, s * 0.21, col, false, lw * 0.6, true)
			ci.draw_line(c + Vector2(-0.95, 0.5) * s, c + Vector2(0.95, 0.5) * s, col, lw * 0.6, true)
		&"finish":
			for i2 in 4:
				for j2 in 3:
					if (i2 + j2) % 2 == 0:
						ci.draw_rect(Rect2(c + Vector2(-0.8 + i2 * 0.4, -0.6 + j2 * 0.4) * s, Vector2(0.4, 0.4) * s), col)
			ci.draw_rect(Rect2(c + Vector2(-0.8, -0.6) * s, Vector2(1.6, 1.2) * s), col, false, lw * 0.4)
		_:
			ci.draw_circle(c, s * 0.4, col, true, -1.0, true)
