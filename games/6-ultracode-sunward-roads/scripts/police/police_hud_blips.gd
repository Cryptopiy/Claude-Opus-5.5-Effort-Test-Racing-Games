extends Control
## Police marks on the minimap (child of scripts/ui/minimap.gd) and on the world map (child of world_map.gd):
## units as small dots (red / blue in turn while their light bar is on, dim otherwise), roadblocks as a bar across
## the road, the helicopter, and during a search the last place the player was seen with the view sectors of the
## searching units. Draws nothing while there is nothing to show.

const Ctx := preload("res://scripts/police/police_ctx.gd")
const Unit := preload("res://scripts/police/police_unit.gd")
const Style := preload("res://scripts/ui/ui_style.gd")
const Shapes := preload("res://scripts/police/police_hud_shapes.gd")
const CLIP_SHADER := "res://assets/shaders/ui_minimap_overlay.gdshader"

const RED := Color(1.0, 0.36, 0.34)
const BLUE := Color(0.42, 0.62, 1.0)
const QUIET := Color(0.62, 0.74, 1.0, 0.7)
const SHADE := Color(0.0, 0.0, 0.0, 0.4)
## Patrols that are not after the player show up only this near (the map is no radar).
const AMBIENT_RANGE := 260.0
## What a searching unit sees (police_manager.gd: SEE_SEARCH and the forward sector of _unit_sees).
const VIEW_RANGE := 115.0
const VIEW_HALF := 1.82

var manager: Node
var ctx: Ctx
var host: Control
## false: minimap (heading-up circle), true: world map.
var on_map: bool = false
var _zones: Control
var _radius: float = 90.0
var _t: float = 0.0
var _shown: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# (the dots are small textures, see police_hud_shapes.gd)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_zones = Control.new()
	_zones.name = "Zones"
	_zones.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zones.draw.connect(_draw_zones)
	add_child(_zones)
	_zones.show_behind_parent = true
	if not on_map:
		# Radius of the map circle, asked from the minimap itself.
		var c: Vector2 = host.call("map_center")
		_radius = c.x
		while _radius > 10.0 and not bool(host.call("in_circle", c + Vector2(_radius, 0.0))):
			_radius -= 1.0
		if ResourceLoader.exists(CLIP_SHADER):
			var mat := ShaderMaterial.new()
			mat.shader = load(CLIP_SHADER) as Shader
			mat.set_shader_parameter("center", c)
			mat.set_shader_parameter("radius", _radius)
			mat.set_shader_parameter("feather", 1.5)
			_zones.material = mat


func _process(dt: float) -> void:
	if manager == null or ctx == null or not is_visible_in_tree():
		return
	if on_map and not bool(host.get("is_open")):
		return
	_t += dt
	var any := bool(manager.call("in_chase"))
	if not any:
		# Outside a chase only the units near enough to be drawn count.
		for u in ctx.units:
			if u.valid() and (u.dist <= AMBIENT_RANGE or u.job == Unit.Job.BLOCK):
				any = true
				break
	if any or _shown:
		_shown = any
		queue_redraw()
		_zones.queue_redraw()


func _px(w: Vector3) -> Vector2:
	if on_map:
		return host.call("_to_screen", Vector2(w.x, w.z))
	return host.call("world_to_map", w)


## Pixels per metre at a world position.
func _scale_at(w: Vector3) -> float:
	return _px(w + Vector3(100.0, 0.0, 0.0)).distance_to(_px(w)) / 100.0


func _inside(p: Vector2, margin: float) -> bool:
	if on_map:
		return Rect2(Vector2.ZERO, size).grow(-margin).has_point(p)
	return bool(host.call("in_circle", p, margin))


func _draw_zones() -> void:
	if not bool(manager.call("in_chase")) or ctx.state == Ctx.State.PURSUIT:
		return
	var k := _scale_at(ctx.lkp)
	# View sectors of the units that search.
	for u in ctx.units:
		if not u.valid() or u.disabled or u.job != Unit.Job.SEARCH:
			continue
		var at := u.car.global_position
		var c := _px(at)
		var f := _px(at + u.forward() * 50.0) - c
		Shapes.put(_zones, Shapes.sector(VIEW_HALF), c, VIEW_RANGE * k, Color(BLUE, 0.11), f.angle())
	# Where the player was last seen.
	var l := _px(ctx.lkp)
	var r := maxf(28.0 * k, 5.0)
	Shapes.put(_zones, Shapes.ring(), l, r, Color(Style.ACCENT, 0.75))
	Shapes.put(_zones, Shapes.dot(), l, 1.8, Color(Style.ACCENT, 0.9))


func _draw() -> void:
	var blink := fmod(_t * 2.4, 1.0) < 0.5
	var parts: Dictionary = manager.get("parts")
	if parts.has("roadblocks"):
		var blocks: Array = parts["roadblocks"].call("active")
		for b: Dictionary in blocks:
			if bool(b["passed"]):
				continue
			var at: Vector3 = b["position"]
			var c := _px(at)
			if not _inside(c, 5.0):
				continue
			var half: Vector3 = (b["right"] as Vector3) * maxf(float(b["width"]) * 0.5, 5.0)
			var a := _px(at - half)
			var e := _px(at + half)
			var mid := (a + e) * 0.5
			var dir := (e - a).normalized() * maxf(a.distance_to(e) * 0.5, 5.0)
			draw_line(mid - dir, mid + dir, SHADE, 5.5, true)
			draw_line(mid - dir, mid + dir, RED if blink else Color.WHITE, 2.6, true)
	for u in ctx.units:
		if not u.valid():
			continue
		var hot := u.job == Unit.Job.PURSUE or u.job == Unit.Job.SEARCH
		var lit := u.lights != null and u.lights.active and not u.disabled
		if not hot and u.job != Unit.Job.BLOCK and u.dist > AMBIENT_RANGE:
			continue
		var p := _px(u.car.global_position)
		var r := 3.6 if on_map else 3.2
		if not _inside(p, r + 1.0):
			if on_map or not hot:
				continue
			# A pursuer beyond the map: on the rim, smaller.
			var c: Vector2 = host.call("map_center")
			p = c + (p - c).normalized() * (_radius - 3.0)
			r = 2.4
		var col := QUIET
		if lit:
			col = RED if ((u.uid % 2 == 0) == blink) else BLUE
		elif u.disabled:
			col = Color(QUIET, 0.35)
		Shapes.put(self, Shapes.dot(), p, r + 1.4, SHADE)
		Shapes.put(self, Shapes.dot(), p, r, col)
	if parts.has("heli"):
		var info: Dictionary = parts["heli"].call("info")
		if bool(info.get("up", false)):
			var p := _px(info["position"])
			if not _inside(p, 6.0) and not on_map:
				var c: Vector2 = host.call("map_center")
				p = c + (p - c).normalized() * (_radius - 6.0)
			# Rotor: a turning cross round a dot.
			var spin := _t * 9.0
			for i in 2:
				var arm := Vector2.RIGHT.rotated(spin + PI * 0.5 * float(i)) * 6.5
				draw_line(p - arm, p + arm, SHADE, 3.4, true)
				draw_line(p - arm, p + arm, Color(1, 1, 1, 0.9), 1.4, true)
			Shapes.put(self, Shapes.dot(), p, 2.6, RED if blink else BLUE)
