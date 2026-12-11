extends Control
## Bottom controls hint: one quiet centred row of small outlined key caps with labels, shown for a few
## seconds after the game has loaded and then faded out. show_hint() brings it back (console / pause menu).

const Style := preload("res://scripts/ui/ui_style.gd")

const KEYS := [["`", "Console"], ["F1", "Garage"], ["F2", "Debug"], ["M", "Map"], ["C", "Camera"], ["V", "Pin cam"], ["N", "Env"], ["R", "Reset"], ["Backspace", "Rewind"], ["P", "Photo"]]
const SHOW_TIME := 8.0
const FADE_TIME := 1.5
const KEY_H := 20.0
const KEY_GAP := 6.0
const ITEM_GAP := 18.0

var _t: float = -1.0
var _row_w: float = -1.0
var _alpha_drawn: float = -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -520.0
	offset_right = 520.0
	offset_top = -50.0
	offset_bottom = -22.0


func show_hint() -> void:
	_t = 0.0


func _process(delta: float) -> void:
	if _t < 0.0:
		var main: Node = Game.main
		if main == null or not bool(main.get("is_loading")):
			_t = 0.0
		return
	if _t > SHOW_TIME + FADE_TIME:
		return
	_t += delta
	var a := _alpha()
	if not is_equal_approx(a, _alpha_drawn):
		_alpha_drawn = a
		queue_redraw()


func _alpha() -> float:
	if _t < 0.0:
		return 0.0
	return clampf(_t / 0.6, 0.0, 1.0) * (1.0 - clampf((_t - SHOW_TIME) / FADE_TIME, 0.0, 1.0))


static func _key_w(key: String) -> float:
	return maxf(Style.text_width(key, Style.SIZE_MICRO, 600) + 12.0, KEY_H + 2.0)


func _draw() -> void:
	var a := _alpha()
	if a <= 0.0:
		return
	if _row_w < 0.0:
		_row_w = -ITEM_GAP
		for kv: Array in KEYS:
			_row_w += _key_w(String(kv[0])) + KEY_GAP + Style.text_width(String(kv[1]), Style.SIZE_SMALL, 500) + ITEM_GAP
	var x := (size.x - _row_w) * 0.5
	for kv: Array in KEYS:
		var key := String(kv[0])
		var lab := String(kv[1])
		var kw := _key_w(key)
		var kr := Rect2(Vector2(x, 4.0), Vector2(kw, KEY_H))
		Style.draw_round_rect(self, kr, Style.fade(Style.SCRIM, a), 5, 1, Color(1.0, 1.0, 1.0, 0.4 * a))
		Style.draw_text(self, key, kr.position + Vector2(0.0, 14.5), Style.SIZE_MICRO, Style.fade(Style.TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, kw, 600, false, 0, 0.0)
		Style.draw_text(self, lab, Vector2(x + kw + KEY_GAP, 19.0), Style.SIZE_SMALL, Style.fade(Style.TEXT_DIM, a), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 500)
		x += kw + KEY_GAP + Style.text_width(lab, Style.SIZE_SMALL, 500) + ITEM_GAP
