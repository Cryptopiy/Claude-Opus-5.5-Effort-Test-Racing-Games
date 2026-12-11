extends Control
## Bottom-right speed read-out: the speed with its unit, the gear and a thin rev arc around them (redline from
## car data, start-up sweep). TCS / STM / ABS show only while they intervene, the surface name only off dry
## tarmac, the damage bar only when the car is damaged. Limiter = the gear turns to the warning colour,
## manual shift point = the gear blinks in the accent.
## Split into layers that redraw only when their own state changes; nothing is allocated per frame.

const Style := preload("res://scripts/ui/ui_style.gd")

const W := 330.0
const H := 214.0
const R := 84.0
const A0 := 0.75 * PI
const SWEEP := 1.5 * PI
const SWEEP_TIME := 1.3
## Assist lamps: a row of three fixed slots under the arc (centre offsets from _center()).
const LAMP_SIZE := Vector2(36, 16)
const LAMP_DX := 40.0
const LAMP_Y := R + 16.0
const LAMP_NAMES: Array[String] = ["TCS", "STM", "ABS"]
const DIGITS_Y := 18.0
const UNIT_Y := 38.0
const GEAR_Y := 77.0
## Notes left of the arc (right-aligned): surface name, damage bar.
const NOTE_W := 150.0
const DMG_BAR := Vector2(56, 3)

var _car: CarController
var _rpm: float = 0.0
var _speed: float = 0.0
var _sweep: float = 0.0
var _limiter: float = 0.0
var _lamps := PackedFloat32Array([0.0, 0.0, 0.0])
var _t: float = 0.0

var _static: Control
var _dial: Control
var _digits: Control
var _gear: Control
var _lamp_layer: Control
var _strip: Control
var _static_dirty: bool = true
var _max_drawn: int = -1
var _red_drawn: int = -1
var _rpm_drawn: float = -1.0
var _digits_v: int = -1
var _gear_key: int = -1000
var _lamps_key: int = -1
var _note: StringName = &""
var _dmg_step: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -W - 30.0
	offset_right = -30.0
	offset_top = -H - 14.0
	offset_bottom = -14.0
	_static = _layer(_draw_static)
	_dial = _layer(_draw_dial)
	_lamp_layer = _layer(_draw_lamps)
	_digits = _layer(_draw_digits)
	_gear = _layer(_draw_gear)
	_strip = _layer(_draw_strip)
	Game.car_spawned.connect(func(_c: CarController) -> void: _sweep = SWEEP_TIME)
	Settings.changed.connect(_on_setting)


func _on_setting(key: String, _value: Variant) -> void:
	if key == "units_mph":
		_static_dirty = true
		_digits_v = -1


func _layer(fn: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size = Vector2(W, H)
	c.draw.connect(fn)
	add_child(c)
	return c


func _center() -> Vector2:
	return Vector2(W - R - 12.0, R + 10.0)


## Slot of assist lamp i (0 TCS, 1 STM, 2 ABS) in this control's coordinates.
func lamp_rect(i: int) -> Rect2:
	return Rect2(_center() + Vector2((i - 1) * LAMP_DX, LAMP_Y) - LAMP_SIZE * 0.5, LAMP_SIZE)


## Box of the speed digits (widest value) and of the gear, in this control's coordinates.
func digits_rect() -> Rect2:
	var w := Style.text_width("888", Style.SIZE_HERO, 600, true)
	return Rect2(_center() + Vector2(-w * 0.5, DIGITS_Y - Style.SIZE_HERO * 0.74), Vector2(w, Style.SIZE_HERO * 0.76))


func gear_rect() -> Rect2:
	return Rect2(_center() + Vector2(-14.0, GEAR_Y - 20.0), Vector2(28.0, 22.0))


func _process(delta: float) -> void:
	_t += delta
	var car := Game.player_car if Game.player_car != null and is_instance_valid(Game.player_car) else null
	if car != _car:
		_car = car
		_static_dirty = true
	if _car == null or _car.data == null:
		return
	var target := _car.rpm
	if _sweep > 0.0:
		_sweep = maxf(_sweep - delta, 0.0)
		var k := 1.0 - _sweep / SWEEP_TIME
		target = _max_disp() * sin(k * PI) * 0.98 + _car.rpm * k
	_rpm = lerpf(_rpm, target, clampf(delta * (30.0 if _sweep > 0.0 else 16.0), 0.0, 1.0))
	_speed = lerpf(_speed, absf(_car.get_speed_kmh()), clampf(delta * 12.0, 0.0, 1.0))
	if _car.limiter_hit:
		_limiter = 0.22
	_limiter = maxf(_limiter - delta, 0.0)
	_lamps[0] = 0.25 if _car.tcs_active else maxf(_lamps[0] - delta, 0.0)
	_lamps[1] = 0.25 if _car.stm_active else maxf(_lamps[1] - delta, 0.0)
	_lamps[2] = 0.25 if _car.abs_active else maxf(_lamps[2] - delta, 0.0)
	# Redraw each layer only when what it shows changed.
	var maxd := int(_max_disp())
	var red := int(_car.data.redline_rpm)
	if _static_dirty or maxd != _max_drawn or red != _red_drawn:
		_static_dirty = false
		_max_drawn = maxd
		_red_drawn = red
		_rpm_drawn = -1.0
		_digits_v = -1
		_gear_key = -1000
		_lamps_key = -1
		_static.queue_redraw()
		_strip.queue_redraw()
	if absf(_rpm - _rpm_drawn) > 3.0:
		_rpm_drawn = _rpm
		_dial.queue_redraw()
	var v := int(round(Style.speed_value(_speed)))
	if v != _digits_v:
		_digits_v = v
		_digits.queue_redraw()
	var flash := _limiter > 0.0 and fmod(_t, 0.12) < 0.07
	var hint := _shift_hint() and fmod(_t, 0.2) < 0.1
	var gkey := _car.gear * 4 + (2 if flash else 0) + (1 if hint else 0)
	if gkey != _gear_key:
		_gear_key = gkey
		_gear.queue_redraw()
	var bits := (1 if _lamps[0] > 0.0 else 0) | (2 if _lamps[1] > 0.0 else 0) | (4 if _lamps[2] > 0.0 else 0)
	if bits != _lamps_key:
		_lamps_key = bits
		_lamp_layer.queue_redraw()
	var surf := _car.dominant_surface()
	var note: StringName = &"air" if surf == null else surf.id
	var dmg := int(clampf(_car.damage, 0.0, 1.0) * 40.0)
	if note != _note or dmg != _dmg_step:
		_note = note
		_dmg_step = dmg
		_strip.queue_redraw()


func _gear_text() -> String:
	var g := _car.gear
	return "R" if g < 0 else ("N" if g == 0 else str(g))


func _shift_hint() -> bool:
	return not _car.auto_gearbox and _car.gear >= 1 and _car.rpm > _car.data.redline_rpm * 0.95 and _car.gear < _car.data.gear_ratios.size()


func _max_disp() -> float:
	return ceilf(maxf(_car.data.max_rpm, _car.data.redline_rpm + 300.0) / 1000.0) * 1000.0


func _angle(rpm: float) -> float:
	return A0 + clampf(rpm / _max_disp(), 0.0, 1.0) * SWEEP


func _draw_static() -> void:
	if _car == null or _car.data == null:
		return
	var ci := _static
	var c := _center()
	var data := _car.data
	var a_red := _angle(data.redline_rpm)
	var a_end := A0 + SWEEP
	# Soft dark bed so the thin arc reads over snow and bright sky, then the track and its redline part.
	ci.draw_arc(c, R, A0, a_end, 72, Color(0, 0, 0, 0.2), 6.0, true)
	ci.draw_arc(c, R, A0, a_red, 64, Color(1, 1, 1, 0.3), 2.0, true)
	ci.draw_arc(c, R, a_red, a_end, 16, Style.fade(Style.WARN, 0.85), 2.0, true)
	var maxd := _max_disp()
	var rpm_i := 1000.0
	while rpm_i < maxd - 1.0:
		var a := _angle(rpm_i)
		var dir := Vector2(cos(a), sin(a))
		var tc := Style.fade(Style.WARN, 0.8) if rpm_i >= data.redline_rpm - 1.0 else Color(1, 1, 1, 0.42)
		ci.draw_line(c + dir * (R - 8.0), c + dir * (R - 3.5), tc, 1.5, true)
		rpm_i += 1000.0
	Style.draw_text(ci, Style.speed_unit(), c + Vector2(-60.0, UNIT_Y), Style.SIZE_MICRO, Style.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, 120.0,
		600, false, 2)


func _draw_dial() -> void:
	if _car == null or _car.data == null:
		return
	var ci := _dial
	var c := _center()
	var a_red := _angle(_car.data.redline_rpm)
	var a_now := _angle(_rpm)
	if a_now <= A0 + 0.01:
		return
	var a_white := minf(a_now, a_red)
	# Dark edge under the live part: the white arc keeps its shape over snow and a white sky.
	ci.draw_arc(c, R, A0, a_now, maxi(int((a_now - A0) / SWEEP * 72.0), 2), Color(0, 0, 0, 0.26), 6.5, true)
	ci.draw_arc(c, R, A0, a_white, maxi(int((a_white - A0) / SWEEP * 72.0), 2), Style.TEXT, 3.5, true)
	if a_now > a_red:
		ci.draw_arc(c, R, a_red, a_now, maxi(int((a_now - a_red) / SWEEP * 72.0), 2), Style.WARN, 3.5, true)
	ci.draw_circle(c + Vector2(cos(a_now), sin(a_now)) * R, 3.2, Style.WARN if a_now > a_red else Color.WHITE, true, -1.0, true)


func _draw_lamps() -> void:
	if _car == null:
		return
	for i in 3:
		if _lamps[i] > 0.0:
			var r := lamp_rect(i)
			Style.draw_text(_lamp_layer, LAMP_NAMES[i], r.position + Vector2(0.0, 13.0), Style.SIZE_MICRO, Style.ACCENT, HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x, 700, false, 1)


func _draw_digits() -> void:
	if _car == null:
		return
	Style.draw_text(_digits, str(maxi(_digits_v, 0)), _center() + Vector2(-110.0, DIGITS_Y), Style.SIZE_HERO, Style.TEXT, HORIZONTAL_ALIGNMENT_CENTER,
		220.0, 600, true)


func _draw_gear() -> void:
	if _car == null:
		return
	var flash := (_gear_key & 2) != 0
	var hint := (_gear_key & 1) != 0
	var col := Style.WARN if flash else (Style.ACCENT if hint else Style.TEXT)
	Style.draw_text(_gear, _gear_text(), _center() + Vector2(-30.0, GEAR_Y), 24, col, HORIZONTAL_ALIGNMENT_CENTER, 60.0, 600)


## Text of the surface note: nothing on dry tarmac / concrete.
func _note_text() -> String:
	var surf := _car.dominant_surface()
	if surf == null:
		return "AIRBORNE"
	if surf.id == &"asphalt" or surf.id == &"concrete":
		return ""
	return surf.display_name.to_upper()


func _draw_strip() -> void:
	if _car == null:
		return
	var ci := _strip
	var right := _center().x - R - 18.0
	var y := _center().y + 62.0
	var dmg := clampf(_car.damage, 0.0, 1.0)
	if _dmg_step > 0:
		var bar := Rect2(Vector2(right - DMG_BAR.x, y - 7.0), DMG_BAR)
		ci.draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.25))
		Style.draw_bar(ci, bar, dmg, Style.ACCENT.lerp(Style.WARN, clampf(dmg * 1.6 - 0.3, 0.0, 1.0)))
		Style.draw_text(ci, "DAMAGE", Vector2(right - DMG_BAR.x - 8.0 - NOTE_W, y), Style.SIZE_MICRO, Style.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT,
			NOTE_W, 600, false, 2)
		y -= 20.0
	var note := _note_text()
	if note != "":
		Style.draw_text(ci, note, Vector2(right - NOTE_W, y), Style.SIZE_MICRO, Style.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT, NOTE_W, 600, false, 2)
