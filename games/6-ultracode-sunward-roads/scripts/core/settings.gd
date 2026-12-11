extends Node
## Persistent user settings (user://settings.cfg). Autoload "Settings".

signal changed(key: String, value: Variant)

const PATH := "user://settings.cfg"

var values: Dictionary = {
	# display / HUD
	"units_mph": false,
	"show_fps": true,
	"show_telemetry": false,
	"show_minimap": true,
	"hud_visible": true,
	# assists
	"assist_tcs": true,
	"assist_stm": true,
	"assist_abs": true,
	"assist_steer": true,
	"auto_gearbox": true,
	"braking_line": false,
	# camera
	"camera_mode": 0,
	"camera_shake": 1.0,
	"camera_sensitivity": 1.0,
	# world
	"traffic_density": 0.6,
	"pedestrian_density": 0.6,
	# police on the roads: 0 off, 1 rare, 2 normal, 3 often
	"police_frequency": 2,
	# audio
	"volume_master": 0.85,
	"volume_engine": 1.0,
	"volume_effects": 0.9,
	"volume_ambient": 0.7,
	# graphics: 0 low, 1 medium, 2 high, 3 ultra
	"quality": 2,
	"vsync": true,
	"fullscreen": false,
	"render_scale": 1.0,
	# anti-aliasing: index into AA_MODES; upscaler: index into UPSCALERS (used when render_scale < 1, FSR 2 also
	# at 1.0 as a temporal AA); sharpness 0..1 (FSR modes: RCAS strength)
	"aa_mode": 3,
	"upscaler": 1,
	"sharpness": 0.5,
}

const AA_MODES := ["Off", "FXAA", "SMAA", "TAA", "TAA + SMAA"]
const UPSCALERS := ["Bilinear", "FSR 1", "FSR 2"]
const DISPLAY_KEYS := ["vsync", "fullscreen", "render_scale", "aa_mode", "upscaler", "sharpness"]


## True when the game runs under a test harness (a test scene, a --script tool or a --qa mode): the master bus is
## muted so automated test runs are silent. A normal launch of the game keeps its sound. Never saved.
var test_run := false


func _ready() -> void:
	test_run = _detect_test_run()
	load_settings()
	_apply_display()
	if test_run:
		AudioServer.set_bus_mute(0, true)
		print("[settings] test run: master audio muted")


static func _detect_test_run() -> bool:
	for a: String in OS.get_cmdline_args():
		if a.ends_with(".tscn") or a.ends_with(".gd") or a == "-s" or a == "--script":
			return true
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--qa"):
			return true
	return false


func get_value(key: String, default: Variant = null) -> Variant:
	return values.get(key, default)


func set_value(key: String, value: Variant, save := true) -> void:
	values[key] = value
	if key in DISPLAY_KEYS:
		_apply_display()
	changed.emit(key, value)
	if save:
		save_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for key: String in values.keys():
			if cfg.has_section_key("settings", key):
				values[key] = cfg.get_value("settings", key)
	if test_run:
		_apply_test_overrides()


## Test runs only (never saved): `--set=key=value` after "--" overrides a setting, so QA and benchmarks do
## not depend on the player's own settings file (e.g. --set=fullscreen=false --set=quality=2 --set=vsync=false).
func _apply_test_overrides() -> void:
	for a: String in OS.get_cmdline_user_args():
		if not a.begins_with("--set="):
			continue
		var key := a.get_slice("=", 1)
		var raw := a.get_slice("=", 2)
		if not values.has(key):
			push_warning("unknown setting in --set: " + key)
			continue
		match typeof(values[key]):
			TYPE_BOOL:
				values[key] = raw in ["true", "1", "on", "yes"]
			TYPE_INT:
				values[key] = raw.to_int()
			TYPE_FLOAT:
				values[key] = raw.to_float()
			_:
				values[key] = raw


## Test runs never write the player's settings (QA overrides such as --traffic=0 would stick to the next launch).
func save_settings() -> void:
	if test_run:
		return
	var cfg := ConfigFile.new()
	for key: String in values.keys():
		cfg.set_value("settings", key, values[key])
	cfg.save(PATH)


func _apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if values["vsync"] else DisplayServer.VSYNC_DISABLED)
	var want_fs: bool = values["fullscreen"]
	var mode := DisplayServer.window_get_mode()
	if want_fs and mode != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not want_fs and mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var vp := get_viewport()
	if vp:
		apply_viewport(vp)


## Anti-aliasing and 3D scaling of a viewport from the settings (the main window; photo mode and tests reuse it).
## FSR 2 is temporal and replaces TAA, so it is used whenever it is chosen (also at 100 % as a native AA); FSR 1 and
## bilinear only matter below 100 %. Sharpness drives FSR's RCAS pass (Godot: 0 = sharpest, 2 = softest).
func apply_viewport(vp: Viewport) -> void:
	var scale := clampf(float(values["render_scale"]), 0.5, 1.0)
	var aa := clampi(int(values["aa_mode"]), 0, AA_MODES.size() - 1)
	var up := clampi(int(values["upscaler"]), 0, UPSCALERS.size() - 1)
	vp.use_taa = aa >= 3 and up != 2   # before the scaling mode: FSR 2 with TAA on warns
	vp.scaling_3d_scale = scale
	match up:
		2:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		1:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
		_:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.fsr_sharpness = (1.0 - clampf(float(values["sharpness"]), 0.0, 1.0)) * 2.0
	match aa:
		1:
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		2, 4:
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		_:
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
