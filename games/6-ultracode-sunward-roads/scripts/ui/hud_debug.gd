extends Control
## Top-left FPS / frame time / coordinates readout (Settings "show_fps"), refreshed at 4 Hz: two tiny muted
## lines without a panel. The FPS number takes a colour only when the frame rate is low. Speed and region
## are on the speedometer and under the minimap.

const Style := preload("res://scripts/ui/ui_style.gd")

var _timer: float = 0.0
var _fps: float = 0.0
var _ms: float = 0.0
var _worst: float = 0.0
var _worst_acc: float = 0.0
var _sum: float = 0.0
var _frames: int = 0
var _pos := Vector3.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(24, 16)
	size = Vector2(300, 40)


func _process(delta: float) -> void:
	_worst_acc = maxf(_worst_acc, delta)
	_sum += delta
	_frames += 1
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.25
	_fps = Engine.get_frames_per_second()
	_ms = _sum / maxf(_frames, 1) * 1000.0
	_sum = 0.0
	_frames = 0
	_worst = _worst_acc * 1000.0
	_worst_acc = 0.0
	var car := Game.player_car
	if car != null and is_instance_valid(car):
		_pos = car.global_position
	queue_redraw()


func _draw() -> void:
	var fps := "%d" % int(round(_fps))
	var fc := Style.TEXT if _fps >= 55.0 else (Style.ACCENT if _fps >= 30.0 else Style.WARN)
	Style.draw_text(self, fps, Vector2(0, 14), Style.SIZE_SMALL, fc, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 600)
	var x := Style.text_width(fps, Style.SIZE_SMALL, 600) + 5.0
	Style.draw_text(self, "FPS   %.1f ms   worst %.1f ms" % [_ms, _worst], Vector2(x, 14), Style.SIZE_MICRO, Style.TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 600)
	Style.draw_text(self, "X %.1f   Y %.1f   Z %.1f" % [_pos.x, _pos.y, _pos.z], Vector2(0, 32), Style.SIZE_MICRO, Style.TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 600)
