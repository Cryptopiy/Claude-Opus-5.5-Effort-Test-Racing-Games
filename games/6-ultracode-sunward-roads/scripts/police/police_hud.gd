extends Node
## Chase interface of the police, attached to the game's UI once it exists (the police work without it, as in
## headless tests): the read-out on the driving HUD (police_hud_view.gd), a light tension vignette, the marks on
## the minimap and the world map (police_hud_blips.gd) and the end-of-chase sheet (police_report.gd).
## Everything hangs under the UI's own nodes, so F3, photo mode and the menus hide it with the rest of the HUD.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const View := preload("res://scripts/police/police_hud_view.gd")
const Blips := preload("res://scripts/police/police_hud_blips.gd")
const Report := preload("res://scripts/police/police_report.gd")
const Style := preload("res://scripts/ui/ui_style.gd")
const VIGNETTE := "res://assets/shaders/police_vignette.gdshader"

var manager: Node
var ctx: Ctx
var view: View
var report: Report
var vignette: ColorRect
var map_blips: Blips
var world_blips: Blips
## Tests: the end-of-chase sheet opens even in a test run, without pausing the game.
var live_report: bool = false
var _vmat: ShaderMaterial
var _attached: bool = false
var _retry: float = 0.0
var _v: float = 0.0
var _v_shown: float = -1.0
var _heat_shown: float = -1.0


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	m.connect(&"violation", _on_violation)
	m.connect(&"level_changed", _on_level)
	m.connect(&"busted", _on_end.bind(true))
	m.connect(&"escaped", _on_end.bind(false))
	_attach()


func update(dt: float) -> void:
	if not _attached:
		_retry -= dt
		if _retry <= 0.0:
			_retry = 0.5
			_attach()
		return
	if vignette == null:
		return
	# Tension: a little while they search, more in a pursuit, most while the arrest bar fills.
	var arrest := clampf(float(manager.get("arrest")) * 1.5, 0.0, 1.0)
	var want := 0.0
	match ctx.state:
		Ctx.State.PURSUIT:
			want = 0.55 + 0.45 * arrest
		Ctx.State.SEARCH:
			want = 0.35
		Ctx.State.COOLDOWN:
			want = 0.18
	_v = move_toward(_v, want, dt * 0.9)
	if absf(_v - _v_shown) > 0.004 or absf(arrest - _heat_shown) > 0.01 or (_v <= 0.0 and _v_shown > 0.0):
		_v_shown = _v
		_heat_shown = arrest
		vignette.visible = _v > 0.001
		_vmat.set_shader_parameter(&"strength", _v)
		_vmat.set_shader_parameter(&"heat", arrest)


func reset() -> void:
	_v = 0.0
	_v_shown = -1.0
	if vignette != null:
		vignette.visible = false


## Opens the end-of-chase sheet for a report (also used by tests and the console).
func show_report(r: Dictionary, bust: bool, pause := true) -> void:
	if report != null and is_instance_valid(report):
		report.show_report(r, bust, pause)


func _attach() -> void:
	var ui := Game.hud
	if ui == null or not is_instance_valid(ui):
		return
	var hud := ui.get("hud") as Control
	var root := ui.get("hud_root") as Control
	if hud == null or root == null:
		return
	_attached = true
	if ResourceLoader.exists(VIGNETTE):
		_vmat = ShaderMaterial.new()
		_vmat.shader = load(VIGNETTE) as Shader
		vignette = ColorRect.new()
		vignette.name = "PoliceVignette"
		vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vignette.material = _vmat
		vignette.visible = false
		root.add_child(vignette)
		vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.move_child(vignette, 0)
	view = View.new()
	view.name = "PoliceChase"
	view.manager = manager
	view.ctx = ctx
	hud.add_child(view)
	var mm := ui.get("minimap") as Control
	if mm != null and mm.has_method("world_to_map") and mm.has_method("in_circle"):
		map_blips = _blips(mm, false)
		# Under the rim, the player's arrow and the compass mark of the map.
		var ring := mm.get_node_or_null("Ring")
		if ring != null:
			mm.move_child(map_blips, ring.get_index())
	var wm := ui.get("world_map") as Control
	if wm != null and wm.has_method("_to_screen"):
		world_blips = _blips(wm, true)
		var dyn := wm.get("_dyn") as Control
		if dyn != null:
			wm.move_child(world_blips, dyn.get_index() + 1)
	report = Report.new()
	report.name = "PoliceReport"
	ui.add_child(report)
	var menus: Variant = ui.get("menus")
	if menus is Array:
		(menus as Array).append(report)
	# A chase that was cut off by quitting the game was charged when the save loaded.
	var st: Dictionary = manager.get("settled")
	if not st.is_empty():
		var body := "Fine %s CR" % View._fmt(int(st.get("fine", 0)))
		if int(st.get("owed", 0)) > 0:
			body += ", %s CR of it as debt" % View._fmt(int(st.get("owed", 0)))
		Game.notify("Chase abandoned", body, &"warning")
		manager.set("settled", {})


func _blips(host: Control, on_map: bool) -> Blips:
	var b := Blips.new()
	b.name = "PoliceBlips"
	b.manager = manager
	b.ctx = ctx
	b.host = host
	b.on_map = on_map
	host.add_child(b)
	return b


func _on_violation(_id: String, title: String, _fine: int) -> void:
	# (The running fine is on the line above the note.)
	if view != null:
		view.note(title, Style.TEXT)


func _on_level(level: int) -> void:
	if view != null and level > 0:
		view.level_up()


func _on_end(r: Dictionary, bust: bool) -> void:
	var quiet := (Settings.test_run or Game.benchmark_mode) and not live_report
	if quiet or report == null:
		if bust:
			Game.notify("Ticket" if bool(r.get("ticket", false)) else "Arrested", "Fine %s CR" % View._fmt(int(r.get("fine", 0))), &"warning")
		else:
			Game.notify("Escaped", "Reward %s CR" % View._fmt(int(r.get("kept", 0))) if bool(r.get("earned", true)) else "They never got close: no reward", &"reward")
		return
	# Deferred: this arrives in the middle of a physics tick, and the sheet pauses the game.
	report.show_report.call_deferred(r, bust, not live_report)
