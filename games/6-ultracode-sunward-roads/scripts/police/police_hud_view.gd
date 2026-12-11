extends Control
## Chase read-out of the driving HUD, drawn in the quiet style of ui_style.gd (text with a halo, no panels):
## five wanted marks and the state word, one thin bar (arrest while the police are on the player, escape while
## they search), a line with the nearest unit and the running fine, and a short note (new violation, hideout,
## flat tyres). Small arrows at the screen edge point to pursuers that are out of view.
## Lives under the HUD root, so F3, photo mode and the world map hide it with the rest.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const Style := preload("res://scripts/ui/ui_style.gd")
const Shapes := preload("res://scripts/police/police_hud_shapes.gd")

const TOP := 22.0
const WIDTH := 240.0
const MARK := 6.0
const MARK_GAP := 18.0
const BAR_W := 168.0
const BAR_H := 3.0
const SIZE_MICRO := 12
const SIZE_SMALL := 14
const NOTE_TIME := 3.2
const FADE := 5.0
const REFRESH := 0.1
const ARROWS := 4
const ARROW_R := 8.0
const RED := Color(1.0, 0.36, 0.34)
const BLUE := Color(0.42, 0.62, 1.0)
const STATE_WORDS: Array[String] = ["", "PURSUIT", "SEARCH", "COOLING DOWN", ""]

var manager: Node
var ctx: Ctx
var _alpha: float = 0.0
var _t: float = 0.0
var _refresh: float = 0.0
var _note: String = ""
var _note_t: float = 0.0
var _note_color := Color.WHITE
var _flash: float = 0.0
# What the last draw used (redrawn only when something changes).
var _level: int = 0
var _state: int = 0
var _bar: float = 0.0
var _bar_kind: int = 0
var _line: String = ""
var _sub: String = ""
var _arrows: Array[Vector3] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


## A short line under the read-out (a new violation, a higher level).
func note(text: String, color := Style.TEXT) -> void:
	_note = text
	_note_color = color
	_note_t = NOTE_TIME
	queue_redraw()


func level_up() -> void:
	_flash = 1.0


func _process(dt: float) -> void:
	if manager == null or ctx == null:
		return
	var on := bool(manager.call("in_chase"))
	var target := 1.0 if on else 0.0
	if _alpha == target and not on:
		if visible:
			visible = false
		return
	visible = true
	_t += dt
	var a := move_toward(_alpha, target, dt * FADE)
	var dirty := a != _alpha
	_alpha = a
	if _flash > 0.0:
		_flash = maxf(_flash - dt * 1.4, 0.0)
		dirty = true
	if _note_t > 0.0:
		_note_t -= dt
		if _note_t <= 0.6:
			dirty = true
	_refresh -= dt
	if _refresh <= 0.0 and on:
		_refresh = REFRESH
		dirty = _read() or dirty
	if _bar_kind == 1:
		dirty = true
	var had := not _arrows.is_empty()
	_find_arrows(on)
	if dirty or had or not _arrows.is_empty():
		queue_redraw()


## Takes the numbers from the manager; true when what is shown has changed.
func _read() -> bool:
	var level := ctx.level
	var state := ctx.state
	var arrest := float(manager.get("arrest"))
	var bar := 0.0
	var kind := 0
	if state == Ctx.State.PURSUIT:
		if arrest > 0.01:
			bar = arrest
			kind = 1
	else:
		bar = float(manager.get("escape"))
		kind = 2
	var near := ctx.nearest_unit_dist()
	var line := ""
	if near < 2000.0:
		line = Style.distance_text(near) + "  ·  "
	line += "fine %s CR" % _fmt(int(manager.call("current_fine")))
	var sub := ""
	var flat := 0.0
	var parts: Dictionary = manager.get("parts")
	if parts.has("spikes") and ctx.player != null and is_instance_valid(ctx.player):
		flat = float(parts["spikes"].call("time_left", ctx.player))
	if kind == 1:
		sub = "BEING ARRESTED: DRIVE OFF"
	elif flat > 0.0:
		sub = "TYRES FLAT  %d s" % int(ceilf(flat))
	elif String(manager.get("hideout")) != "" and state != Ctx.State.PURSUIT:
		sub = "OUT OF SIGHT: %s" % String(manager.get("hideout")).to_upper()
	var changed := level != _level or state != _state or kind != _bar_kind or absf(bar - _bar) > 0.004 or line != _line \
		or sub != _sub
	_level = level
	_state = state
	_bar = bar
	_bar_kind = kind
	_line = line
	_sub = sub
	return changed


static func _fmt(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out


func _find_arrows(on: bool) -> void:
	_arrows.clear()
	if not on:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var rect := Rect2(Vector2.ZERO, size).grow(-24.0)
	var found: Array[Vector3] = []
	for u in ctx.units:
		if not u.valid() or u.disabled or (u.job != Unit.Job.PURSUE and u.job != Unit.Job.SEARCH):
			continue
		if u.dist > 260.0:
			continue
		var p := u.car.global_position + Vector3.UP * 0.8
		var behind := cam.is_position_behind(p)
		var sp := cam.unproject_position(p)
		if not behind and rect.has_point(sp):
			continue
		# Direction on screen from the centre towards the unit.
		var local := cam.global_transform.affine_inverse() * p
		var dir := Vector2(local.x, -local.y)
		if behind:
			dir.y = absf(dir.y) + absf(local.z) * 0.35
		if dir.length() < 0.001:
			dir = Vector2.DOWN
		found.append(Vector3(dir.x, dir.y, u.dist))
	found.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z < b.z)
	for k in mini(found.size(), ARROWS):
		_arrows.append(found[k])


func _draw() -> void:
	if _alpha <= 0.0:
		return
	var a := _alpha
	var cx := size.x * 0.5
	var y := TOP
	# Wanted marks: filled up to the level; the row brightens for a moment when the level rises.
	var row_w := MARK_GAP * 4.0
	var hot := Style.TEXT.lerp(Style.BAD, 0.55 if _state == Ctx.State.PURSUIT else 0.0)
	for k in 5:
		var c := Vector2(cx - row_w * 0.5 + MARK_GAP * float(k), y + MARK)
		var r := MARK + (1.6 * _flash if k < _level else 0.0)
		# (textures and plain lines, not polygons: see police_hud_shapes.gd)
		Shapes.put(self, Shapes.diamond(), c, r + 1.5, Color(0, 0, 0, 0.3 * a))
		if k < _level:
			Shapes.put(self, Shapes.diamond(), c, r, Color(hot, hot.a * a))
		else:
			var pts: Array[Vector2] = [c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)]
			for i in 4:
				draw_line(pts[i], pts[(i + 1) % 4], Color(Style.TEXT_FAINT, Style.TEXT_FAINT.a * a), 1.2, true)
	y += MARK * 2.0 + 17.0
	var word := STATE_WORDS[clampi(_state, 0, STATE_WORDS.size() - 1)]
	if word != "":
		var wc := Style.BAD if _state == Ctx.State.PURSUIT else (Style.ACCENT if _state == Ctx.State.SEARCH else Style.GOOD)
		_edge(word, Vector2(cx - WIDTH * 0.5, y), SIZE_MICRO, a, 700, 2)
		Style.draw_text(self, word, Vector2(cx - WIDTH * 0.5, y), SIZE_MICRO, Color(wc, a), HORIZONTAL_ALIGNMENT_CENTER, WIDTH,
			700, false, 2, 1.0)
	y += 9.0
	# One thin bar: arrest (red) while they are on the player, escape (green) while they search.
	if _bar_kind != 0:
		var bx := cx - BAR_W * 0.5
		draw_rect(Rect2(bx - 1.0, y - 1.0, BAR_W + 2.0, BAR_H + 2.0), Color(0, 0, 0, 0.28 * a))
		draw_rect(Rect2(bx, y, BAR_W, BAR_H), Color(1, 1, 1, 0.18 * a))
		var bc := Style.BAD if _bar_kind == 1 else Style.GOOD
		draw_rect(Rect2(bx, y, BAR_W * clampf(_bar, 0.0, 1.0), BAR_H), Color(bc, a))
	y += BAR_H + 18.0
	Style.draw_text(self, _line, Vector2(cx - WIDTH * 0.5, y), SIZE_SMALL, Color(Style.TEXT, 0.94 * a),
		HORIZONTAL_ALIGNMENT_CENTER, WIDTH, 600, false, 0, 1.0)
	y += 18.0
	var sub := _sub
	var sc := Style.TEXT_DIM
	var sa := a
	var ss := SIZE_MICRO
	if _bar_kind == 1:
		# The one line that asks for an action right now: red, a size up, breathing. It outranks the notes.
		sc = Style.BAD
		ss = SIZE_SMALL
		sa = a * (0.74 + 0.26 * sin(_t * 6.0))
	elif _note_t > 0.0:
		sub = _note
		sc = _note_color
		sa = a * clampf(_note_t / 0.6, 0.0, 1.0)
	if sub != "":
		if sc != Style.TEXT_DIM:
			_edge(sub, Vector2(cx - WIDTH * 0.5, y), ss, sa, 700 if _bar_kind == 1 else 600, 1)
		Style.draw_text(self, sub, Vector2(cx - WIDTH * 0.5, y), ss, Color(sc, sc.a * sa), HORIZONTAL_ALIGNMENT_CENTER,
			WIDTH, 700 if _bar_kind == 1 else 600, false, 1, 1.0)
	_draw_arrows(a)


## A thin dark edge under a coloured word: red and amber on a grey or bright sky need it, white text does not.
func _edge(text: String, pos: Vector2, size: int, alpha: float, weight: int, spacing: int) -> void:
	draw_string_outline(Style.font(weight, false, spacing), pos, text, HORIZONTAL_ALIGNMENT_CENTER, WIDTH, size, 3, Color(0, 0, 0, 0.42 * alpha))


func _draw_arrows(a: float) -> void:
	if _arrows.is_empty():
		return
	var half := size * 0.5
	# Clear of the map (bottom left) and the speed read-out (bottom right).
	var box := Vector2(half.x - 34.0, half.y - 40.0)
	var blink := fmod(_t * 2.2, 1.0) < 0.5
	for k in _arrows.size():
		var e := _arrows[k]
		var dir := Vector2(e.x, e.y).normalized()
		var scale := minf(box.x / maxf(absf(dir.x), 0.001), box.y / maxf(absf(dir.y), 0.001))
		var p := half + dir * scale
		if p.y > size.y - 70.0:
			p.x = clampf(p.x, 290.0, size.x - 370.0)
		var near := clampf(1.0 - e.z / 260.0, 0.0, 1.0)
		var r := ARROW_R + 3.0 * near
		var col := RED if (k % 2 == 0) == blink else BLUE
		Shapes.put(self, Shapes.arrow(), p, r * 1.28, Color(0, 0, 0, 0.3 * a), dir.angle())
		Shapes.put(self, Shapes.arrow(), p, r, Color(col, (0.55 + 0.4 * near) * a), dir.angle())
