extends Control
## Top-right toast stack (under the credits line) for Game.notification(title, body, kind): small quiet cards
## (title + one detail line, a thin tone line on the left), newest on top, soft fade, smooth reflow, auto-expire
## (longer bodies stay longer). Duplicates refresh instead of stacking, and the toast that only repeats the activity result block
## shown in the same frame is dropped (the result carries score, medal, personal best and credits).

const Style := preload("res://scripts/ui/ui_style.gd")

const W := 300.0
const GAP := 6.0
const LIFE := 4.2
const MAX_VISIBLE := 3
const IN_TIME := 0.3
const OUT_TIME := 0.5
## Tone of the thin line per kind: 0 neutral, 1 accent (rewards, discoveries), 2 warning.
const KIND_TONE := {
	"info": 0, "route": 0, "car": 0, "hub": 1, "success": 1, "discovery": 1, "activity": 1, "pb": 1, "reward": 1, "collectible": 1,
	"warning": 2, "error": 2,
}

var _toasts: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -W - 28.0
	offset_right = -28.0
	offset_top = 44.0
	offset_bottom = 560.0
	Game.notification.connect(push)


static func tone_color(kind: StringName) -> Color:
	match int(KIND_TONE.get(String(kind), 0)):
		1:
			return Style.ACCENT
		2:
			return Style.WARN
	return Color(1.0, 1.0, 1.0, 0.5)


func push(title: String, body := "", kind: StringName = &"info") -> void:
	# The debug benchmark owns the screen: prompts from event gates its autopilot passes are not shown.
	if Game.benchmark_mode:
		return
	if _repeats_result(title, kind):
		return
	for t: Dictionary in _toasts:
		if t["title"] == title and t["body"] == body and float(t["age"]) < float(t["life"]) - OUT_TIME:
			t["age"] = minf(float(t["age"]), IN_TIME)
			return
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := Style.panel(Style.SCRIM, 8, 0, Style.LINE, 7.0)
	sb.border_width_left = 2
	sb.border_color = tone_color(kind)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 12.0
	p.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(vb)
	var inner := W - 14.0 - 12.0
	vb.add_child(_label(title, Style.SIZE_BODY, Style.TEXT, 600, inner))
	if body != "":
		vb.add_child(_label(body, Style.SIZE_SMALL, Style.TEXT_DIM, 500, inner))
	p.size = Vector2(W, 10)
	p.modulate.a = 0.0
	add_child(p)
	var life := clampf(LIFE + body.length() * 0.025, LIFE, 7.5)
	_toasts.push_front({"node": p, "title": title, "body": body, "age": 0.0, "life": life, "y": -10.0})


## True when the activity HUD shows a result block for the same event in this very frame.
func _repeats_result(title: String, kind: StringName) -> bool:
	if kind != &"activity" and kind != &"collectible":
		return false
	var ui: Node = Game.hud
	var hud: Node = ui.get("hud") if ui != null else null
	var act: Node = hud.get("activity") if hud != null else null
	return act != null and act.is_visible_in_tree() and bool(act.call(&"repeats_result", title, kind))


func _label(text: String, size_px: int, color: Color, weight: int, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.label_settings = Style.label_settings(size_px, color, weight)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _process(delta: float) -> void:
	if _toasts.is_empty():
		return
	# Expire from the back so the pass below can index forward without a copy.
	for j in range(_toasts.size() - 1, -1, -1):
		var d: Dictionary = _toasts[j]
		if j >= MAX_VISIBLE:
			d["life"] = minf(float(d["life"]), float(d["age"]) + OUT_TIME)
		d["age"] = float(d["age"]) + delta
		if float(d["age"]) >= float(d["life"]):
			(d["node"] as Node).queue_free()
			_toasts.remove_at(j)
	var y := 0.0
	for t: Dictionary in _toasts:
		var p: PanelContainer = t["node"]
		var age: float = t["age"]
		var life: float = t["life"]
		var h := p.get_combined_minimum_size().y
		p.size = Vector2(W, h)
		var k_in := clampf(age / IN_TIME, 0.0, 1.0)
		var e_in := 1.0 - pow(1.0 - k_in, 3.0)
		var k_out := clampf((age - (life - OUT_TIME)) / OUT_TIME, 0.0, 1.0)
		t["y"] = lerpf(float(t["y"]), y, clampf(delta * 12.0, 0.0, 1.0))
		p.position = Vector2((1.0 - e_in) * 24.0, float(t["y"]))
		p.modulate.a = e_in * (1.0 - k_out)
		y += (h + GAP) * (1.0 - k_out)
