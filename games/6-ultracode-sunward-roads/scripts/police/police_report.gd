extends "res://scripts/ui/menu_base.gd"
## End-of-chase sheet of the Sunward Road Wardens: the arrest protocol (violations, level multiplier, the fine,
## what was paid and what stays as debt) or the escape summary (reward, what the debt took, chase time, record).
## Pauses the game; Enter, Space, Esc or the button close it.

const WIDTH := 520.0

var report: Dictionary = {}
var _box: VBoxContainer
var _button: Button


func _init() -> void:
	super._init()
	menu_id = &"police_report"
	pauses_game = true


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.03, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := Style.panel(Color(0.045, 0.05, 0.065, 0.94), 10, 26, 1, Style.LINE)
	panel.custom_minimum_size = Vector2(WIDTH, 0)
	center.add_child(panel)
	_box = Style.vbox(7)
	panel.add_child(_box)


## Fills the sheet and opens it. `pause` false keeps the world running (tests and screenshots).
func show_report(r: Dictionary, bust: bool, pause := true) -> void:
	if is_open:
		close_menu()
	report = r
	pauses_game = pause
	_fill(bust)
	open_menu()


func _on_opened() -> void:
	if _button != null:
		_button.grab_focus()


func _menu_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		close_menu()
		get_viewport().set_input_as_handled()


func _fill(bust: bool) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.free()
	var ticket := bool(report.get("ticket", false))
	var debt := int(report.get("debt", 0))
	_box.add_child(Style.caps("Sunward Road Wardens", Style.SMALL - 3, Style.TEXT_FAINT))
	_box.add_child(Style.title("Escaped" if not bust else ("Ticket" if ticket else "Arrested"), 34))
	_box.add_child(Style.accent_bar(96, 2))
	_box.add_child(Style.label("Wanted level %d   ·   chase %s" % [int(report.get("level", 0)),
		_time(float(report.get("time", 0.0)))], Style.SMALL, Style.TEXT_DIM))
	_box.add_child(Style.spacer(8))
	if bust:
		var lines: Array = report.get("lines", [])
		for l: Dictionary in lines:
			var n := int(l.get("count", 1))
			_row(String(l.get("title", "")) + ("   × %d" % n if n > 1 else ""), _cr(int(l.get("amount", 0))), Style.TEXT)
		_rule()
		_row("Wanted level multiplier", "× %.1f" % float(report.get("multiplier", 1.0)), Style.TEXT_DIM)
		_row("Fine", _cr(int(report.get("fine", 0))), Style.TEXT, 700)
		_row("Paid", "- " + _cr(int(report.get("paid", 0))), Style.TEXT_DIM)
		if int(report.get("owed", 0)) > 0:
			_row("Not covered, added to debt", _cr(int(report.get("owed", 0))), Style.BAD)
	else:
		var reward := int(report.get("reward", 0))
		var kept := int(report.get("kept", reward))
		if bool(report.get("earned", true)):
			_row("Escape reward", "+ " + _cr(reward), Style.TEXT)
		else:
			_row("No reward", "they never got close", Style.TEXT_DIM)
		if kept < reward:
			_row("Withheld for debt", "- " + _cr(reward - kept), Style.BAD)
			_row("Credited", "+ " + _cr(kept), Style.TEXT, 700)
		if bool(report.get("record", false)):
			_row("Longest chase", "new record  " + _time(float(report.get("time", 0.0))), Style.ACCENT)
	_rule()
	if debt > 0:
		_row("Debt (half of every reward goes to it)", _cr(debt), Style.BAD)
	_row("Balance", _cr(Game.credits), Style.TEXT, 700)
	_box.add_child(Style.spacer(10))
	_button = Style.primary(Style.button("Continue", close_menu, 200.0, 44.0))
	var line := Style.hbox(0)
	line.alignment = BoxContainer.ALIGNMENT_END
	line.add_child(_button)
	_box.add_child(line)


func _row(left: String, right: String, color: Color, weight := 500) -> void:
	var h := Style.hbox(16)
	var a := Style.label(left, Style.SMALL, color if color != Style.TEXT else Style.TEXT_DIM, weight)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	h.add_child(Style.label(right, Style.SMALL, color, maxi(weight, 600)))
	_box.add_child(h)


func _rule() -> void:
	var r := ColorRect.new()
	r.color = Style.LINE
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(Style.spacer(2))
	_box.add_child(r)
	_box.add_child(Style.spacer(2))


static func _time(s: float) -> String:
	var t := int(round(s))
	return "%d:%02d" % [floori(float(t) / 60.0), t % 60]


static func _cr(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out + " CR"
