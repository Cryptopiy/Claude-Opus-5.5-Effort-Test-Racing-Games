extends Control
## Credits line of the driving HUD (top right, above the toast stack): one small dim line such as
## "12 400 CR", no panel. It follows Game.stats_changed (rewards, fines, a loaded save) and is read again
## when the HUD comes back on screen; the amount is bright for a moment after it changed, then dim again.

const Style := preload("res://scripts/ui/ui_style.gd")

const W := 240.0
const H := 20.0
const BRIGHT_TIME := 2.5
const RELAX_TIME := 1.0
const STEPS := 8

var _amount: int = 0
var _text: String = ""
var _t: float = BRIGHT_TIME + RELAX_TIME
## Brightness step that is drawn: 0 = dim tier .. STEPS = primary tier.
var _level: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -W - 28.0
	offset_right = -28.0
	offset_top = 16.0
	offset_bottom = 16.0 + H
	_amount = Game.credits
	_text = Style.credits_text(_amount)
	_t = BRIGHT_TIME + RELAX_TIME
	_level = 0
	set_process(false)
	Game.stats_changed.connect(_refresh)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready() and is_visible_in_tree():
		_refresh()


## Amount on screen (for tests).
func shown_amount() -> int:
	return _amount


func _refresh() -> void:
	if Game.credits == _amount:
		return
	_amount = Game.credits
	_text = Style.credits_text(_amount)
	_t = 0.0
	_level = STEPS
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	var lv := roundi(clampf(1.0 - (_t - BRIGHT_TIME) / RELAX_TIME, 0.0, 1.0) * STEPS)
	if lv != _level:
		_level = lv
		queue_redraw()
	if _t >= BRIGHT_TIME + RELAX_TIME:
		set_process(false)


func _draw() -> void:
	var col := Style.TEXT_DIM.lerp(Style.TEXT, float(_level) / STEPS)
	Style.draw_text(self, _text, Vector2(0.0, 14.0), Style.SIZE_SMALL, col, HORIZONTAL_ALIGNMENT_RIGHT, W, 600)
