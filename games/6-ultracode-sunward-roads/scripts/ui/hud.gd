extends Control
## Driving HUD layer: speed read-out (bottom-right), region line, activity panel / result block, credits line
## (top-right), FPS readout (Settings "show_fps") and the controls hint. Map, notifications and telemetry are
## siblings built by ui_root.gd. A new HUD widget is one more _add(Script, "Name") line in _ready(); it draws
## with the tokens of ui_style.gd and is hidden with the rest of the HUD (F3, photo mode, world map).

const SpeedoScript := preload("res://scripts/ui/hud_speedo.gd")
const RegionScript := preload("res://scripts/ui/hud_region.gd")
const ActivityScript := preload("res://scripts/ui/hud_activity.gd")
const DebugScript := preload("res://scripts/ui/hud_debug.gd")
const HintScript := preload("res://scripts/ui/hud_hint.gd")
const CreditsScript := preload("res://scripts/ui/hud_credits.gd")
const PaceScript := preload("res://scripts/rally/pace_hud.gd")
const Style := preload("res://scripts/ui/ui_style.gd")

## Font styles drawn once while loading (text and its halo) so their glyph caches exist before popups first
## appear: [size, weight, condensed, spacing].
const WARM_STYLES := [[58, 600, true, 0], [38, 600, true, 0], [30, 600, true, 0], [24, 600, false, 0], [20, 600, false, 4],
	[16, 600, false, 0], [14, 600, false, 0], [14, 600, false, 1], [14, 500, false, 0], [12, 700, false, 1], [12, 600, false, 2],
	[12, 600, false, 0], [12, 500, false, 0]]
const WARM_TEXT := "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz 0123456789 .,:/%·-+°!"

var speedo: Control
var region_popup: Control
var activity: Control
var debug_readout: Control
var hint: Control
var credits: Control
## Murkholm Fen co-driver (pace notes, delta) during rally events.
var pace: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	region_popup = _add(RegionScript, "RegionPopup")
	activity = _add(ActivityScript, "Activity")
	# Both use the band below the activity panel: the region popup gives way to the result banner.
	region_popup.set(&"banner_source", activity)
	activity.connect(&"banner_started", Callable(region_popup, &"yield_to_banner"))
	speedo = _add(SpeedoScript, "Speedometer")
	hint = _add(HintScript, "ControlsHint")
	credits = _add(CreditsScript, "Credits")
	pace = _add(PaceScript, "PaceNotes")
	debug_readout = _add(DebugScript, "DebugReadout")
	debug_readout.visible = bool(Settings.get_value("show_fps", true))
	Settings.changed.connect(_on_setting)
	_prewarm_fonts()


func _add(script: Script, node_name: String) -> Control:
	var c: Control = script.new()
	c.name = node_name
	add_child(c)
	return c


func _on_setting(key: String, value: Variant) -> void:
	if key == "show_fps":
		debug_readout.visible = bool(value)


func _prewarm_fonts() -> void:
	var warm := Control.new()
	warm.name = "FontWarmup"
	warm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warm.modulate.a = 0.0
	warm.draw.connect(func() -> void:
		var y := 0.0
		for st: Array in WARM_STYLES:
			var px := int(st[0])
			var f := Style.font(int(st[1]), bool(st[2]), int(st[3]))
			y += float(px)
			warm.draw_string_outline(f, Vector2(0, y), WARM_TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, Style.halo_px(px))
			warm.draw_string(f, Vector2(0, y), WARM_TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px))
	add_child(warm)
	await get_tree().process_frame
	await get_tree().process_frame
	warm.queue_free()
