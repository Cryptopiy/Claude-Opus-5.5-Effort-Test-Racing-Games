extends Control
## Activity HUD (Game.activity_update / activity_finished contract): a compact live block top-centre (title,
## value, one detail line, thin progress bar) that hides 1.5 s after the last update, and a compact result
## block under it on finish (event, score, medal / place, personal best, credits). No full-screen effects:
## a speed trap only tints its score for a moment (flash()).

signal banner_started()

const Style := preload("res://scripts/ui/ui_style.gd")
const Icons := preload("res://scripts/ui/hud_icons.gd")

const PANEL_W := 250.0
const MAX_W := 900.0
const PANEL_Y := 22.0
const HIDE_AFTER := 1.5
const BANNER_Y := 118.0
const BANNER_IN := 0.3
const BANNER_HOLD := 3.4
const BANNER_OUT := 0.6
const FLASH_TIME := 0.5

var _info: Dictionary = {}
## Detail line of the live block (the event title is not repeated in it).
var _sec: String = ""
var _since: float = 99.0
var _alpha: float = 0.0
var _kinds: Dictionary = {}
var _result: Dictionary = {}
var _result_kind: String = ""
## Race finishing place / field size of the shown result ((0, 0) for other events).
var _place := Vector2i.ZERO
var _rt: float = -1.0
var _flash: float = 0.0
var _panel_w: float = 0.0
var _dirty: bool = true
var _alpha_drawn: float = -1.0
var _banner_was: bool = false
## Process frame in which the shown result arrived (notifications.gd drops the toast that repeats it).
var _result_frame: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Game.activity_update.connect(_on_update)
	Game.activity_finished.connect(_on_finished)


func _on_update(info: Dictionary) -> void:
	# The benchmark drives through event gates on autopilot: keep its banner area clear.
	if Game.benchmark_mode:
		return
	if info != _info:
		_dirty = true
		_sec = String(info.get("secondary", ""))
		var head := String(info.get("title", "")) + "  ·  "
		if head.length() > 5 and _sec.to_lower().begins_with(head.to_lower()):
			_sec = _sec.substr(head.length())
	_info = info
	_since = 0.0
	if info.has("id"):
		_kinds[String(info["id"])] = String(info.get("kind", ""))


func _on_finished(activity_id: String, result: Dictionary) -> void:
	if Game.benchmark_mode:
		return
	_result = result
	_result_kind = String(result.get("kind", _kinds.get(activity_id, "")))
	_place = _race_place(result, _result_kind)
	_dirty = true
	_rt = 0.0
	_result_frame = Engine.get_process_frames()
	_since = maxf(_since, HIDE_AFTER)
	banner_started.emit()
	if _result_kind == "speed_trap":
		flash()


## Brief accent tint of the result score (the speed-trap "shutter").
func flash() -> void:
	_flash = FLASH_TIME


## True while the result block is on screen (the region line waits for it).
func banner_visible() -> bool:
	return _rt >= 0.0


## True when a toast with this title / kind only repeats the result that arrived in this frame.
func repeats_result(title: String, kind: StringName) -> bool:
	if _rt < 0.0 or _result_frame != Engine.get_process_frames():
		return false
	return (kind == &"activity" and title == String(_result.get("title", ""))) or (kind == &"collectible" and _result_kind == "collectible")


func _process(delta: float) -> void:
	_since += delta
	var want := 1.0 if _since < HIDE_AFTER else 0.0
	_alpha = move_toward(_alpha, want, delta * (6.0 if want > _alpha else 3.0))
	if _alpha <= 0.0:
		_panel_w = 0.0
	if _rt >= 0.0:
		_rt += delta
		if _rt > BANNER_IN + BANNER_HOLD + BANNER_OUT:
			_rt = -1.0
	_flash = maxf(_flash - delta, 0.0)
	var banner := _rt >= 0.0
	if _dirty or banner or _banner_was or absf(_alpha - _alpha_drawn) > 0.001:
		_dirty = false
		_alpha_drawn = _alpha
		queue_redraw()
	_banner_was = banner


func _draw() -> void:
	if _alpha > 0.0 and not _info.is_empty():
		_draw_panel()
	if _rt >= 0.0:
		_draw_banner()


func _draw_panel() -> void:
	var a := _alpha
	var title := String(_info.get("title", "")).to_upper()
	var primary := String(_info.get("primary", ""))
	var sec := _sec
	var p := float(_info.get("progress", -1.0))
	var inner := maxf(maxf(Style.text_width(primary, Style.SIZE_VALUE, 600, true), Style.text_width(title, Style.SIZE_MICRO, 600, false, 2)),
		Style.text_width(sec, Style.SIZE_SMALL, 500) if sec != "" else 0.0)
	var want_w := clampf(inner + 44.0, PANEL_W, MAX_W)
	_panel_w = want_w if (_panel_w <= 0.0 or want_w > _panel_w) else lerpf(_panel_w, want_w, 0.05)
	var w := _panel_w
	var h := 62.0 + (21.0 if sec != "" else 0.0) + (9.0 if p >= 0.0 else 0.0)
	var x := (size.x - w) * 0.5
	var y := PANEL_Y - (1.0 - a) * 8.0
	Style.draw_round_rect(self, Rect2(Vector2(x, y), Vector2(w, h)), Style.fade(Style.SCRIM, a), 10)
	Style.draw_text(self, title, Vector2(x, y + 19.0), Style.SIZE_MICRO, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_CENTER, w, 600, false, 2)
	Style.draw_text(self, primary, Vector2(x, y + 50.0), Style.SIZE_VALUE, Style.fade(Style.TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, w, 600, true)
	var by := y + 60.0
	if sec != "":
		Style.draw_text(self, sec, Vector2(x, y + 72.0), Style.SIZE_SMALL, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_CENTER, w, 500)
		by += 21.0
	if p >= 0.0:
		Style.draw_bar(self, Rect2(Vector2(x + 16.0, by), Vector2(w - 32.0, 2.0)), p, Style.fade(Style.ACCENT, a), Style.fade(Style.TRACK, a))


func _medal_color(m: String) -> Color:
	var l := m.to_lower()
	if l.contains("gold") or l.contains("3"):
		return Style.MEDAL_GOLD
	if l.contains("silver") or l.contains("2"):
		return Style.MEDAL_SILVER
	if l.contains("bronze") or l.contains("1"):
		return Style.MEDAL_BRONZE
	return Style.TEXT


func _draw_banner() -> void:
	var k_in := clampf(_rt / BANNER_IN, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k_in, 3.0)
	var k_out := clampf((_rt - BANNER_IN - BANNER_HOLD) / BANNER_OUT, 0.0, 1.0)
	var a := e * (1.0 - k_out)
	var place := _place
	var kind_name := Icons.name_for(_result_kind).to_upper() if _result_kind != "" else "EVENT"
	var sub := banner_subtitle(_result, place).to_upper()
	var caption := sub if sub.begins_with(kind_name) else (kind_name if sub == "" else "%s  ·  %s" % [kind_name, sub])
	var score := String(_result.get("score_text", ""))
	# Detail line: [text, colour] parts joined with a middle dot.
	var parts: Array = []
	var medal := String(_result.get("medal", ""))
	if place.x > 0:
		# The place carries the race medal colour (1st gold .. 3rd bronze, plain below).
		parts.append([_place_text(place), _medal_color(["", "Gold", "Silver", "Bronze"][place.x]) if place.x <= 3 else Style.TEXT_DIM])
	elif medal != "":
		parts.append([medal.to_upper(), _medal_color(medal)])
	if bool(_result.get("personal_best", false)):
		# A best time in a race that was not won is noted, not celebrated.
		parts.append(["NEW PERSONAL BEST" if place.x <= 1 else "PERSONAL BEST TIME", Style.ACCENT if place.x <= 1 else Style.TEXT_DIM])
	if not bool(_result.get("qualified", true)):
		parts.append(["TOO LOW TO SCORE", Style.TEXT_DIM])
	elif int(_result.get("credits", 0)) > 0:
		parts.append(["+%s CR" % _fmt_int(int(_result["credits"])), Style.TEXT_DIM])
	var gap := Style.text_width("  ·  ", Style.SIZE_SMALL, 600, false, 1)
	var pw := 0.0
	for pt: Array in parts:
		pw += Style.text_width(String(pt[0]), Style.SIZE_SMALL, 600, false, 1) + gap
	pw = maxf(pw - gap, 0.0)
	var cw := Style.text_width(caption, Style.SIZE_MICRO, 600, false, 2)
	var sw := Style.text_width(score, 38, 600, true)
	var w := clampf(maxf(maxf(cw, sw), pw) + 56.0, 300.0, MAX_W)
	var h := 76.0 + (24.0 if not parts.is_empty() else 0.0)
	var x := (size.x - w) * 0.5
	var y := BANNER_Y - (1.0 - e) * 8.0
	Style.draw_round_rect(self, Rect2(Vector2(x, y), Vector2(w, h)), Style.fade(Style.SCRIM, a), 10)
	Style.draw_text(self, caption, Vector2(x, y + 21.0), Style.SIZE_MICRO, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_CENTER, w, 600, false, 2)
	var sc := Style.TEXT.lerp(Style.ACCENT, clampf(_flash / FLASH_TIME, 0.0, 1.0))
	Style.draw_text(self, score, Vector2(x, y + 60.0), 38, Style.fade(sc, a), HORIZONTAL_ALIGNMENT_CENTER, w, 600, true)
	var px := x + (w - pw) * 0.5
	for i in parts.size():
		var txt := String(parts[i][0])
		if i > 0:
			Style.draw_text(self, "  ·  ", Vector2(px, y + 86.0), Style.SIZE_SMALL, Style.fade(Style.TEXT_FAINT, a), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 600, false, 1)
			px += gap
		Style.draw_text(self, txt, Vector2(px, y + 86.0), Style.SIZE_SMALL, Style.fade(parts[i][1] as Color, a), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 600, false, 1)
		px += Style.text_width(txt, Style.SIZE_SMALL, 600, false, 1)


static func _fmt_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Title line of the result: the event title, plus the detail (e.g. the festival flag's name) unless the
## detail is the race position, which is shown as the place.
static func banner_subtitle(result: Dictionary, place: Vector2i) -> String:
	var sub := String(result.get("title", ""))
	var detail := String(result.get("detail", ""))
	if detail != "" and place.x == 0 and detail != sub:
		sub = detail if sub == "" else "%s  ·  %s" % [sub, detail]
	return sub


## Race result position as (place, field size), (0, 0) when the result has none. Reads "position" /
## "field" when the producer sends them, else the "4th of 4" detail of road_race.gd.
static func _race_place(result: Dictionary, kind: String) -> Vector2i:
	var pos := int(result.get("position", 0))
	var field := int(result.get("field", 0))
	if pos <= 0 and kind == "race":
		var re := RegEx.create_from_string("^\\s*(\\d+)\\s*(?:st|nd|rd|th)?\\s+of\\s+(\\d+)")
		var m := re.search(String(result.get("detail", "")))
		if m != null:
			pos = m.get_string(1).to_int()
			field = m.get_string(2).to_int()
	return Vector2i(pos, field) if pos > 0 else Vector2i.ZERO


static func _place_text(place: Vector2i) -> String:
	var n := place.x
	var suffix := "TH"
	if n % 100 < 11 or n % 100 > 13:
		suffix = ["TH", "ST", "ND", "RD", "TH", "TH", "TH", "TH", "TH", "TH"][n % 10]
	return "%d%s OF %d" % [n, suffix, place.y] if place.y > 1 else "%d%s PLACE" % [n, suffix]
