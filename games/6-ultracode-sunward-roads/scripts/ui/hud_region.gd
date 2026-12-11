extends Control
## Region line: the name of the region or city district just entered, one small quiet line under the top
## edge that fades in, holds ~2.5 s and fades out. Queued until the loading screen is gone and while an
## activity result (same band) is up; a line the result interrupts early is shown again after it.
## No flicker on borders: a change that arrives while the line is up swaps the text in place, a return to
## the zone left less than BOUNCE_GAP ago is not announced, and inside the city district lines are spaced
## CITY_GAP apart. The minimap label always carries the current zone.

const Style := preload("res://scripts/ui/ui_style.gd")

const IN_TIME := 0.45
const HOLD := 2.4
const OUT_TIME := 0.8
## A line interrupted by a result before it was shown this long is replayed afterwards.
const REPLAY_BEFORE := IN_TIME + 1.0
const BOUNCE_GAP := 8.0
const CITY_GAP := 30.0
const BASELINE := 38.0

## Optional node with banner_visible() -> bool (the activity HUD), set by hud.gd.
var banner_source: Node
var _name: String = ""
var _text: String = ""
var _t: float = -1.0
var _queued: String = ""
var _clock: float = 0.0
## Zone bookkeeping for the border rules: current zone, when it was entered, the zone before it.
var _cur: String = ""
var _cur_since: float = -1000.0
var _prev: String = ""
var _city_line_at: float = -1000.0
var _alpha_drawn: float = -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -500.0
	offset_right = 500.0
	offset_top = 112.0
	offset_bottom = 168.0
	Game.region_changed.connect(_on_region_changed)


## Region change from the world: applies the border rules, then shows (or queues) the line.
func _on_region_changed(region_name: String) -> void:
	if region_name == _cur:
		return
	var in_city := region_name.begins_with(CityLayout.NAME)
	var bounce := region_name == _prev and _clock - _cur_since < BOUNCE_GAP
	var crowded := in_city and _cur.begins_with(CityLayout.NAME) and _clock - _city_line_at < CITY_GAP
	_prev = _cur
	_cur = region_name
	_cur_since = _clock
	if bounce or crowded:
		# The line still up names the zone just left: let it go rather than contradict the minimap.
		if _t >= 0.0 and _t < IN_TIME + HOLD:
			_t = IN_TIME + HOLD
		_queued = ""
		return
	show_region(region_name)


## Shows the line for a zone name now (or as soon as the loading screen / result banner is gone).
func show_region(region_name: String) -> void:
	if _blocked():
		_queued = region_name
		return
	_name = region_name
	_text = region_name.to_upper()
	if region_name.begins_with(CityLayout.NAME):
		_city_line_at = _clock
	# Already up: swap the text in place and hold again, no second fade-in.
	_t = minf(_t, IN_TIME) if _t >= IN_TIME else maxf(_t, 0.0)
	_alpha_drawn = -1.0


func is_showing() -> bool:
	return _t >= 0.0


func _blocked() -> bool:
	var main: Node = Game.main
	return (main != null and bool(main.get("is_loading"))) or _banner_up()


func _banner_up() -> bool:
	return banner_source != null and is_instance_valid(banner_source) and bool(banner_source.call(&"banner_visible"))


## A result banner takes the band: drop the line now, and replay it afterwards if it was barely readable.
func yield_to_banner() -> void:
	if _t < 0.0:
		return
	if _t < REPLAY_BEFORE and _queued == "":
		_queued = _name
	_t = -1.0
	queue_redraw()


func _process(delta: float) -> void:
	_clock += delta
	if _t >= 0.0 and _banner_up():
		yield_to_banner()
	if _queued != "" and not _blocked():
		var q := _queued
		_queued = ""
		show_region(q)
	if _t < 0.0:
		return
	_t += delta
	if _t > IN_TIME + HOLD + OUT_TIME:
		_t = -1.0
	var a := _alpha()
	if not is_equal_approx(a, _alpha_drawn):
		_alpha_drawn = a
		queue_redraw()


func _alpha() -> float:
	if _t < 0.0:
		return 0.0
	var k_in := clampf(_t / IN_TIME, 0.0, 1.0)
	var k_out := clampf((_t - IN_TIME - HOLD) / OUT_TIME, 0.0, 1.0)
	return k_in * k_in * (3.0 - 2.0 * k_in) * (1.0 - k_out * k_out * (3.0 - 2.0 * k_out))


func _draw() -> void:
	var a := _alpha()
	if a <= 0.0 or _text == "":
		return
	Style.draw_text(self, _text, Vector2(0.0, BASELINE + (1.0 - a) * 4.0), Style.SIZE_TITLE, Style.fade(Style.TEXT, a), HORIZONTAL_ALIGNMENT_CENTER,
		size.x, 600, false, 4)
