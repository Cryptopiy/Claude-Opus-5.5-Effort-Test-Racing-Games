extends RefCounted
## The "police" command of the developer console (registered there when the console exists):
##   police on | off      patrols on the roads (the setting "Police"; off also ends a running chase)
##   police <1..5>        that wanted level right now (starts a chase)
##   police clear         ends the chase without fine or reward and removes every police car
##   police bust          arrest now, with the protocol
##   police roadblock     a roadblock ahead on the player's way (as soon as a fair place comes up)
##   police heli          calls the helicopter into the chase

const MenuBase := preload("res://scripts/ui/menu_base.gd")
const Ctx := preload("res://scripts/police/police_ctx.gd")
const Manager := preload("res://scripts/police/police_manager.gd")
const USAGE := "police <on|off|1..5|clear|bust|roadblock|heli>"
const WORDS: PackedStringArray = ["on", "off", "1", "2", "3", "4", "5", "clear", "bust", "roadblock", "heli"]

var manager: Node
var ctx: Ctx
var console: Node
var _retry: float = 0.0


func setup(m: Node) -> void:
	manager = m
	ctx = m.get("ctx")
	_register()


func update(dt: float) -> void:
	if console != null:
		return
	_retry -= dt
	if _retry <= 0.0:
		_retry = 1.0
		_register()


func _register() -> void:
	var c := MenuBase.find_menu(manager.get_tree(), &"console")
	if c == null or not c.has_method("_cmd"):
		return
	console = c
	c.call("_cmd", "police", USAGE, "Police: patrols on/off, wanted level, end the chase, arrest, roadblock, helicopter", run,
		func(_i: int) -> PackedStringArray: return WORDS)


func _say(how: String, text: String) -> void:
	if console != null and is_instance_valid(console) and console.has_method(how):
		console.call(how, text)


## Runs the command; returns the line that was printed (tests call this without a console).
func run(a: PackedStringArray) -> String:
	var out := _run(a)
	_say("_err" if out.begins_with("!") else "_ok", out.trim_prefix("!"))
	return out


func _run(a: PackedStringArray) -> String:
	var parts: Dictionary = manager.get("parts")
	var names := Manager.FREQUENCY_NAMES
	var chase := bool(manager.call("in_chase"))
	if a.is_empty():
		return "Police: %s; %s. Usage: %s" % [String(names[int(manager.call("get_frequency"))]).to_lower(),
			("wanted level %d, %s" % [ctx.level, String(manager.call("get_state_name")).to_lower()]) if chase else "no chase", USAGE]
	var arg := a[0].to_lower()
	if arg.is_valid_int():
		var lv := arg.to_int()
		if lv < 1 or lv > 5:
			return "!Wanted level must be 1 to 5"
		manager.call("force_level", lv)
		return "Wanted level %d" % lv
	match arg:
		"on":
			if int(manager.call("get_frequency")) == 0:
				manager.call("set_frequency", 2)
			manager.call("set_ambient", true)
			return "Police on (%s)" % String(names[int(manager.call("get_frequency"))]).to_lower()
		"off":
			manager.call("set_frequency", 0)
			return "Police off"
		"clear":
			manager.call("clear", true)
			return "Chase ended, police cars removed"
		"bust":
			if not chase:
				return "!No chase to end: start one with police <1..5>"
			manager.call("_bust")
			return "Arrested"
		"roadblock":
			if not parts.has("roadblocks"):
				return "!Roadblocks are not part of this build"
			if not chase:
				manager.call("force_level", 3)
			if bool(parts["roadblocks"].call("order")):
				var last: Dictionary = parts["roadblocks"].get("last")
				return "Roadblock %d m ahead%s" % [int(float(last.get("distance", 0.0))), " with spikes" if bool(last.get("spikes", false)) else ""]
			return "No fair place ahead yet (needs 250-400 m of road out of view): it goes up as soon as there is one"
		"heli":
			if not parts.has("heli"):
				return "!The helicopter is not part of this build"
			if not chase:
				manager.call("force_level", 5)
			parts["heli"].call("call_in")
			return "Helicopter called"
	return "!Usage: %s" % USAGE
