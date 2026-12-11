extends RefCounted
## Police checks of the interface and the controls, run by tools/tests/police_verify.gd:
##   hud      the chase read-out, the tension vignette, the marks on the minimap and the world map, the arrest
##            and escape sheets; all of it hides with the HUD
##   console  the "police" console command and the Police setting

const Unit := preload("res://scripts/police/police_unit.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")
const MenuBase := preload("res://scripts/ui/menu_base.gd")
const Manager := preload("res://scripts/police/police_manager.gd")
const State := Ctx.State

var h: Node
var police: Node
var ctx: Ctx
var net: RoadNetwork
var parts: Dictionary


func run(harness: Node, part: String) -> void:
	h = harness
	police = h.police
	ctx = h.ctx
	net = h.net
	parts = police.get("parts")
	match part:
		"hud":
			await _hud()
		"console":
			await _console()


func _reset() -> void:
	h.fug.stop()
	police.call("clear", true)
	police.set("grace_t", 0.0)
	police.set("heat", 0.0)


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if bool(cond.call()):
			return true
		await h._wait(0.1)
		t += 0.1
	return bool(cond.call())


# ------------------------------------------------------------------ hud

func _hud() -> void:
	if not parts.has("hud"):
		h.check(false, "hud: the interface part exists")
		return
	var hud: Node = parts["hud"]
	_reset()
	var r: RoadNetwork.Road = await h._place("expressway", 150.0, 1)
	var view: Control = hud.get("view")
	var vig: ColorRect = hud.get("vignette")
	var sheet: Control = hud.get("report")
	h.check(view != null and vig != null and sheet != null, "hud: read-out, vignette and sheet are attached to the game's UI")
	if view == null or vig == null or sheet == null:
		return
	await h._wait(0.5)
	h.check(not view.visible and not vig.visible, "hud: nothing is shown without a chase")
	h.fug.speed = 110.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	police.call("force_level", 3)
	await _until(func() -> bool: return ctx.nearest_unit_dist() < 60.0, 30.0)
	police.call("report", "speeding")
	await h._wait(0.7)
	h.check(view.visible and int(view.get("_level")) == ctx.level and ctx.level >= 3, "hud: the read-out shows the wanted level (%d of %d)" % [
		int(view.get("_level")), ctx.level])
	h.check(String(view.get("_line")).contains("fine"), "hud: nearest unit and the running fine ('%s')" % String(view.get("_line")))
	h.check(String(view.get("_note")).contains("Speeding"), "hud: a new violation is named ('%s')" % String(view.get("_note")))
	h.check(vig.visible, "hud: the tension vignette is on in a pursuit")
	await h._shot("pursuit", "game")
	var mb: Control = hud.get("map_blips")
	h.check(mb != null and mb.is_visible_in_tree(), "hud: police marks on the minimap")
	# F3 hides the police read-out with the rest of the HUD.
	var ui: Node = Game.hud
	ui.call("set_hud_visible", false)
	await h._wait(0.3)
	h.check(not view.is_visible_in_tree() and not vig.is_visible_in_tree(), "hud: hidden together with the HUD")
	ui.call("set_hud_visible", true)
	await h._wait(0.3)
	# Search: the escape bar, and on the maps the last known position with the view sectors.
	for u in ctx.units:
		u.sees_player = false
		u.see_t = 7.0
	police.get("tactics").call("begin_search")
	police.call("_set_state", State.SEARCH)
	await h._wait(1.0)
	h.check(ctx.state == State.SEARCH and int(view.get("_state")) == State.SEARCH and int(view.get("_bar_kind")) == 2,
		"hud: a search shows the escape bar (state %s)" % police.call("get_state_name"))
	await h._shot("search", "game")
	ui.call("open_map")
	await h._wait(0.8)
	var wb: Control = hud.get("world_blips")
	h.check(wb != null and wb.is_visible_in_tree(), "hud: police marks on the world map")
	await h._shot("world_map", "game")
	ui.call("close_map")
	await h._wait(0.3)
	# Arrest: the car stops among the police.
	police.call("force_level", 3)
	h.fug.park()
	var filling: bool = await _until(func() -> bool: return float(police.get("arrest")) > 0.35, 60.0)
	await h._wait(0.2)
	h.check(filling and int(view.get("_bar_kind")) == 1, "hud: stopped among the police, the arrest bar fills (%.2f)" % float(police.get("arrest")))
	await h._shot("arrest", "game")
	hud.set("live_report", true)
	var busted: bool = await _until(func() -> bool: return not bool(police.call("in_chase")), 40.0)
	await h._wait(0.7)
	h.check(busted and bool(sheet.get("is_open")), "hud: the arrest sheet opens")
	await h._shot("sheet_arrest", "game")
	sheet.call("close_menu")
	await h._wait(0.3)
	h.check(not bool(sheet.get("is_open")) and not Game.is_overlay_open(), "hud: the sheet closes and gives the game back")
	# In the game the sheet pauses the world until it is closed.
	var rep: Dictionary = police.get("last_report")
	hud.call("show_report", rep, true, true)
	var paused: bool = h.get_tree().paused
	sheet.call("close_menu")
	h.check(paused and not h.get_tree().paused, "hud: the sheet pauses the game and closing it resumes")
	# Escape sheet.
	_reset()
	await h._wait(0.5)
	police.call("force_level", 2)
	await h._wait(1.0)
	var before := Game.credits
	# A reward needs a real chase behind it (pressure_t), which this short cut does not have.
	police.set("pressure_t", 10.0)
	police.call("_escape")
	await h._wait(0.7)
	h.check(bool(sheet.get("is_open")) and Game.credits > before, "hud: the escape sheet opens, the reward is paid (+%d CR)" % (Game.credits - before))
	await h._shot("sheet_escape", "game")
	sheet.call("close_menu")
	hud.set("live_report", false)
	await h._wait(1.5)
	h.check(not view.visible and not vig.visible, "hud: after the chase the read-out and the vignette are gone (read-out %s, vignette %s)" % [
		str(view.visible), str(vig.visible)])
	_reset()


# ------------------------------------------------------------------ console

func _say(con: Object, line: String) -> String:
	return String(con.call("run", PackedStringArray(line.split(" ", false))))


func _console() -> void:
	if not parts.has("console"):
		h.check(false, "console: the console part exists")
		return
	var con: Object = parts["console"]
	_reset()
	var r: RoadNetwork.Road = await h._place("expressway", 150.0, 1)
	var menu := MenuBase.find_menu(h.get_tree(), &"console")
	h.check(menu != null and (menu.get("_commands") as Dictionary).has("police"), "console: the police command is registered in the console")
	h.fug.speed = 110.0 / 3.6
	h.fug.follow(r, 1)
	await h._wait(3.0)
	var out := _say(con, "3")
	h.check(bool(police.call("in_chase")) and ctx.level == 3, "console: police 3 starts a level 3 chase ('%s')" % out)
	out = _say(con, "5")
	h.check(ctx.level == 5, "console: police 5 raises the level ('%s')" % out)
	out = _say(con, "2")
	h.check(ctx.level == 2, "console: police 2 lowers it ('%s')" % out)
	out = _say(con, "9")
	h.check(out.begins_with("!") and ctx.level == 2, "console: police 9 is refused ('%s')" % out)
	if parts.has("heli"):
		out = _say(con, "heli")
		var up: bool = await _until(func() -> bool: return bool((parts["heli"].call("info") as Dictionary)["up"]), 20.0)
		h.check(up, "console: police heli brings the helicopter in below level 5 ('%s')" % out)
	if parts.has("roadblocks"):
		var rb: Node = parts["roadblocks"]
		out = _say(con, "roadblock")
		var stands: bool = await _until(func() -> bool: return not (rb.get("blocks") as Array).is_empty(), 25.0)
		h.check(stands, "console: police roadblock puts a block up below level 3 ('%s')" % out)
		h.check(int(rb.get("stats")["in_view"]) == 0, "console: the ordered block did not appear in view")
	var busts := int(police.call("get_stats")["busts"]) + int(police.call("get_stats")["tickets"])
	out = _say(con, "bust")
	await h._wait(0.3)
	var after := int(police.call("get_stats")["busts"]) + int(police.call("get_stats")["tickets"])
	h.check(not bool(police.call("in_chase")) and after == busts + 1, "console: police bust arrests now ('%s')" % out)
	out = _say(con, "bust")
	h.check(out.begins_with("!"), "console: police bust without a chase says so ('%s')" % out)
	_say(con, "4")
	await h._wait(2.0)
	out = _say(con, "clear")
	await h._wait(0.3)
	h.check(not bool(police.call("in_chase")) and ctx.units.is_empty(), "console: police clear ends the chase and removes the cars ('%s', %d left)" % [
		out, ctx.units.size()])
	# On / off and the setting.
	var was := int(police.call("get_frequency"))
	out = _say(con, "off")
	police.set("grace_t", 0.0)
	police.call("report", "speeding")
	h.check(int(police.call("get_frequency")) == 0 and not bool(police.call("in_chase")) and int(Settings.get_value("police_frequency", 2)) == 0,
		"console: police off: no chase for a violation, the setting follows ('%s')" % out)
	out = _say(con, "on")
	h.check(int(police.call("get_frequency")) == 2 and int(Settings.get_value("police_frequency", 0)) == 2, "console: police on ('%s')" % out)
	for v: int in [1, 3, 0, 2]:
		Settings.set_value("police_frequency", v)
		h.check(int(police.call("get_frequency")) == v, "setting: Police = %s reaches the police" % Manager.FREQUENCY_NAMES[v])
	Settings.set_value("police_frequency", was)
	_reset()
