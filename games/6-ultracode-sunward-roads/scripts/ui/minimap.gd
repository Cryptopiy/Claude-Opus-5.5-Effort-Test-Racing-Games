extends Control
## Bottom-left circular heading-up minimap, small and quiet: the map texture rotated in a canvas shader,
## vector roads and the GPS route clipped to the circle, POI / activity icons near the car, waypoint pin
## (clamped to the rim), player arrow, a small "N", distance to the waypoint, road and region name under it.
## Cheap per frame: the whole road network is drawn once in "level pixels" (metres x LEVEL) and only
## rotated / scaled / moved by its transform (speed zoom = NEAR_M..FAR_M); the route redraws when
## it changes; icons are draw-once sprites. Each frame only transforms, uniforms and positions change.
## Other layers (e.g. moving blips) place their own nodes with world_to_map() / in_circle().

const Style := preload("res://scripts/ui/ui_style.gd")
const Icons := preload("res://scripts/ui/hud_icons.gd")
const MapData := preload("res://scripts/ui/hud_map_data.gd")
const Marker := preload("res://scripts/ui/hud_marker.gd")
const SHADER := preload("res://assets/shaders/ui_minimap.gdshader")
const CLIP_SHADER := preload("res://assets/shaders/ui_minimap_overlay.gdshader")

const MAP := 180.0
const PAD := 8.0
const NEAR_M := 150.0
const FAR_M := 320.0
const LEVEL := 0.5
const MARKER_R := 6.5
## Two name lines under the circle: road, then region (small caps).
const ROAD_SIZE := Style.SIZE_SMALL
const REGION_SIZE := Style.SIZE_MICRO
const LABELS_H := 40.0

var gps: Node

var _tex_rect: TextureRect
var _mat := ShaderMaterial.new()
var _clip := ShaderMaterial.new()
var _roads: Node2D
var _route: Node2D
var _ring: Control
var _markers_root: Node2D
var _sprites: Array[Marker] = []
var _marker_key: String = ""
var _pin: Marker
var _north: Marker
var _chip: Control
var _chip_text: String = ""
var _region_label: Label
var _road_label: Label
var _player := Vector2.ZERO
var _heading: float = 0.0
var _radius_m: float = NEAR_M
var _have_pos: bool = false
var _roads_drawn: bool = false
var _route_progress: int = -1
var _route_dirty: bool = true
var _marker_timer: float = 0.0
var _label_timer: float = 0.0
## World XZ (metres) -> local pixels of the current frame.
var _xf := Transform2D.IDENTITY


var _road_now: RoadNetwork.Road = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 28.0
	offset_right = 28.0 + MAP + PAD * 2.0
	offset_top = -(MAP + PAD * 2.0 + LABELS_H) - 14.0
	offset_bottom = -14.0
	_mat.shader = SHADER
	_clip.shader = CLIP_SHADER
	_tex_rect = TextureRect.new()
	_tex_rect.name = "Map"
	_tex_rect.texture = MapData.map_texture()
	_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_tex_rect.position = Vector2(PAD, PAD)
	_tex_rect.size = Vector2(MAP, MAP)
	_tex_rect.material = _mat
	_tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tex_rect)
	_roads = _layer("Roads", _draw_roads)
	_route = _layer("Route", _draw_route)
	_markers_root = Node2D.new()
	_markers_root.name = "Markers"
	add_child(_markers_root)
	_ring = Control.new()
	_ring.name = "Ring"
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.size = Vector2(MAP + PAD * 2.0, MAP + PAD * 2.0)
	_ring.draw.connect(_draw_ring)
	add_child(_ring)
	_pin = Marker.new()
	_pin.setup("_pin", "", 5.0)
	add_child(_pin)
	_north = Marker.new()
	_north.setup("_north", "", 8.0)
	add_child(_north)
	_chip = Control.new()
	_chip.name = "Chip"
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip.size = Vector2(MAP + PAD * 2.0, MAP + PAD * 2.0)
	_chip.draw.connect(_draw_chip)
	add_child(_chip)
	_road_label = _label(ROAD_SIZE, Style.TEXT, 600, 0, MAP + PAD * 2.0 + 1.0, 19.0)
	_region_label = _label(REGION_SIZE, Style.TEXT_DIM, 600, 2, MAP + PAD * 2.0 + 21.0, 16.0)
	Game.region_changed.connect(func(region_name: String) -> void: _set_labels(_short_zone(region_name), _road_label.text))
	if gps != null:
		gps.route_changed.connect(func() -> void: _route_dirty = true)


func _layer(node_name: String, draw_fn: Callable) -> Node2D:
	var n := Node2D.new()
	n.name = node_name
	n.material = _clip
	n.draw.connect(draw_fn)
	add_child(n)
	return n


func _label(size_px: int, col: Color, weight: int, spacing: int, y: float, h: float) -> Label:
	var l := Label.new()
	l.label_settings = Style.label_settings(size_px, col, weight, false, spacing)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = Vector2(-20.0, y)
	l.size = Vector2(MAP + PAD * 2.0 + 40.0, h)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


## Centre of the map circle in this control's pixels.
func map_center() -> Vector2:
	return Vector2(PAD + MAP * 0.5, PAD + MAP * 0.5)


## World position -> this control's pixels for the current frame (heading-up, speed zoom).
func world_to_map(world_pos: Vector3) -> Vector2:
	return _xf * Vector2(world_pos.x, world_pos.z)


## True when a point from world_to_map() lies inside the circle, `margin` pixels clear of the rim.
func in_circle(p: Vector2, margin := 0.0) -> bool:
	return p.distance_to(map_center()) < MAP * 0.5 - margin


## Global rectangle the two name lines under the circle occupy (they are centred on the circle).
func labels_rect() -> Rect2:
	var w := maxf(Style.text_width(_road_label.text, ROAD_SIZE, 600), Style.text_width(_region_label.text, REGION_SIZE, 600, false, 2))
	var top := _road_label.position.y
	return Rect2(global_position + Vector2(PAD + MAP * 0.5 - w * 0.5, top), Vector2(w, _region_label.position.y + _region_label.size.y - top))


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var car := Game.player_car
	var target := Vector3.ZERO
	var fwd := Vector3(0, 0, -1)
	var kmh := 0.0
	if car != null and is_instance_valid(car):
		var cxf := car.get_global_transform_interpolated()
		target = cxf.origin
		fwd = -cxf.basis.z
		kmh = car.get_speed_kmh()
	elif Game.camera_rig != null:
		var cam := (Game.camera_rig as CameraRig).camera
		if cam != null:
			target = cam.global_position
			fwd = -cam.global_transform.basis.z
	_player = Vector2(target.x, target.z)
	var flat := Vector2(fwd.x, fwd.z)
	if flat.length_squared() > 0.01:
		var h := atan2(flat.x, -flat.y)
		_heading = h if not _have_pos else lerp_angle(_heading, h, clampf(delta * 14.0, 0.0, 1.0))
	_have_pos = true
	var want := lerpf(NEAR_M, FAR_M, clampf((kmh - 40.0) / 150.0, 0.0, 1.0))
	_radius_m = lerpf(_radius_m, want, clampf(delta * 1.5, 0.0, 1.0))
	var s := (MAP * 0.5) / _radius_m
	var c := map_center()
	var origin := c - (_player * s).rotated(-_heading)
	_xf = Transform2D(-_heading, Vector2(s, s), 0.0, origin)
	_mat.set_shader_parameter("center_uv", (_player + Vector2(MapData.HALF, MapData.HALF)) / (MapData.HALF * 2.0))
	_mat.set_shader_parameter("heading", _heading)
	_mat.set_shader_parameter("zoom_uv", _radius_m / (MapData.HALF * 2.0))
	if not _roads_drawn and MapData.network() != null:
		_roads_drawn = true
		_roads.queue_redraw()
	var k := s / LEVEL
	var lxf := Transform2D(-_heading, Vector2(k, k), 0.0, origin)
	_roads.transform = lxf
	_route.transform = lxf
	_clip.set_shader_parameter("center", _player * LEVEL)
	_clip.set_shader_parameter("radius", MAP * 0.5 / k)
	_clip.set_shader_parameter("feather", 1.5 / k)
	var route_on: bool = gps != null and gps.active
	_route.visible = route_on
	if route_on and (_route_dirty or absi(int(gps.progress) - _route_progress) >= 12):
		_route_dirty = false
		_route_progress = int(gps.progress)
		_route.queue_redraw()
	_marker_timer -= delta
	if _marker_timer <= 0.0:
		_marker_timer = 1.0
		_refresh_markers()
	_place_markers(_xf, c)
	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.5
		_update_labels(target)


func _refresh_markers() -> void:
	var list: Array = MapData.poi_markers()
	list.append_array(MapData.activity_markers())
	var key := ""
	for m: Dictionary in list:
		key += String(m["name"]) + "|"
	if key == _marker_key:
		return
	_marker_key = key
	for sp in _sprites:
		sp.queue_free()
	_sprites.clear()
	for m: Dictionary in list:
		var sp := Marker.new()
		var act := not bool(m.get("travel", false))
		sp.setup(String(m["kind"]), "", MARKER_R + (1.0 if act else 0.0), m)
		sp.visible = false
		_markers_root.add_child(sp)
		_sprites.append(sp)


func _place_markers(xf: Transform2D, c: Vector2) -> void:
	var r := MAP * 0.5
	for sp in _sprites:
		var wp: Vector3 = sp.data["position"]
		var lp := xf * Vector2(wp.x, wp.z)
		var d := lp.distance_to(c)
		if d < r - 9.0:
			sp.visible = true
			sp.position = lp
			sp.modulate.a = clampf((r - 9.0 - d) / 14.0, 0.0, 1.0)
		elif sp.visible:
			sp.visible = false
	_pin.visible = Game.waypoint != Vector3.INF
	if _pin.visible:
		var wl := xf * Vector2(Game.waypoint.x, Game.waypoint.z)
		var dv := wl - c
		if dv.length() > r - 10.0:
			_pin.position = c + dv.normalized() * (r - 10.0) + Vector2(0, 6)
			_pin.scale = Vector2.ONE
		else:
			_pin.position = wl
			_pin.scale = Vector2(1.2, 1.2)
	_north.position = c + Vector2(0, -1).rotated(-_heading) * (r - 11.0)
	var txt := Style.distance_text(float(gps.remaining_m)) if (gps != null and gps.active) else ""
	if txt != _chip_text:
		_chip_text = txt
		_chip.queue_redraw()


func _update_labels(pos: Vector3) -> void:
	if Game.world is World:
		var w := Game.world as World
		# Keep the current road through junction mouths while the car is still on it (nearest() alone flips to
		# the side road there).
		if _road_now != null:
			var cur := w.data.network.nearest(pos, 24.0, func(r: RoadNetwork.Road) -> bool: return r == _road_now)
			if not cur.is_empty() and absf(float(cur["lateral"])) <= _road_now.width * 0.5 + _road_now.shoulder:
				_set_labels(_zone_label(w, pos), _road_now.name)
				return
		var res := w.data.network.nearest(pos, 24.0)
		_road_now = res["road"] if not res.is_empty() else null
		_set_labels(_zone_label(w, pos), _road_now.name if _road_now != null else "Off road")


func _set_labels(region: String, road: String) -> void:
	if region == _region_label.text and road == _road_label.text:
		return
	_region_label.text = region
	_road_label.text = road


func _draw_roads() -> void:
	var h := MapData.HALF
	MapData.draw_roads(_roads, Transform2D(0.0, Vector2(LEVEL, LEVEL), 0.0, Vector2.ZERO), Rect2(-h, -h, h * 2.0, h * 2.0), 0.9)


func _draw_route() -> void:
	if gps == null or not gps.active:
		return
	var pts: PackedVector2Array = gps.points_2d
	pts = pts.slice(clampi(int(gps.progress) >> 1, 0, maxi(pts.size() - 2, 0)))
	if pts.size() < 2:
		return
	var lxf := Transform2D(0.0, Vector2(LEVEL, LEVEL), 0.0, Vector2.ZERO)
	var local := lxf * pts
	_route.draw_polyline(local, Color(0.03, 0.03, 0.05, 0.6), 6.4, true)
	_route.draw_polyline(local, Style.ROUTE, 4.0, true)
	var dest: Vector3 = gps.destination
	var re: Vector3 = gps.road_end()
	if dest != Vector3.INF and re != Vector3.INF:
		_route.draw_dashed_line(lxf * Vector2(re.x, re.z), lxf * Vector2(dest.x, dest.z), Style.ROUTE, 2.5, 8.0, true, true)


func _draw_ring() -> void:
	var c := map_center()
	var r := MAP * 0.5
	# Thin frame: a faint dark edge (reads on snow) under a 1 px light line.
	_ring.draw_arc(c, r + 1.0, 0.0, TAU, 96, Color(0, 0, 0, 0.3), 2.5, true)
	_ring.draw_arc(c, r, 0.0, TAU, 96, Color(1, 1, 1, 0.34), 1.0, true)
	Icons.draw_player_arrow(_ring, c, 0.0, 8.5)


func _draw_chip() -> void:
	if _chip_text == "":
		return
	var c := map_center()
	var tw := Style.text_width(_chip_text, Style.SIZE_SMALL, 600)
	var chip := Rect2(Vector2(c.x - tw * 0.5 - 14.0, PAD + MAP - 27.0), Vector2(tw + 24.0, 20.0))
	Style.draw_pill(_chip, chip, Style.SCRIM_STRONG)
	_chip.draw_circle(chip.position + Vector2(9.0, 10.0), 2.5, Style.ROUTE, true, -1.0, true)
	Style.draw_text(_chip, _chip_text, chip.position + Vector2(16.0, 15.0), Style.SIZE_SMALL, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 600, false, 0, 0.0)


## Zone label under the map: the region, or the district inside Velmora ("Velmora · Crown Quarter" -> "CROWN
## QUARTER"; the region line carries the city name).
func _zone_label(w: World, pos: Vector3) -> String:
	return _short_zone(w.zone_at(pos))


static func _short_zone(zone: String) -> String:
	return (zone.get_slice(" · ", 1) if zone.contains(" · ") else zone).to_upper()
