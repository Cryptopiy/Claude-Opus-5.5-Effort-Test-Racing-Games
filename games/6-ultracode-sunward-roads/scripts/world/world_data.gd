class_name WorldData
extends RefCounted
## Runtime access to the baked world (data/world/*): heights, surfaces, regions, road distance, holes,
## POIs, lakes and the road network. All lookups are thread-safe reads after load().

const DIR := "res://data/world/"

var n: int = 2049
var cell: float = 2.0
var half: float = 2048.0
var heights := PackedFloat32Array()
var surface := PackedByteArray()
var road_dist := PackedByteArray()
var regions := PackedByteArray()
var map_n: int = 1025
var reg_n: int = 513
var holes: Dictionary = {}
var meta: Dictionary = {}
var network := RoadNetwork.new()
var gen: WorldGen          # for the natural height function (far terrain)
## City ground mask (data/world/city_mask.png, see CityGen.mask_image) and its rect x0, z0, width, depth.
var city_mask: Image
var city_rect := Vector4.ZERO
## Murkholm Fen (rally zone) maps: rally_surface (L8, Surfaces.MAP_IDS or 255) and rally_mask (RGBA zone, mud, wet, moss).
var rally_surface := PackedByteArray()
var rally_mask: Image
var rally_box := Rect2()
var _rs_w := 0
var _rs_h := 0


func load_all() -> bool:
	var t0 := Time.get_ticks_msec()
	var f := FileAccess.open_compressed(DIR + "heights.bin", FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_error("WorldData: missing %sheights.bin - run tools/bake_world.gd" % DIR)
		return false
	n = f.get_32()
	var buf := f.get_buffer(n * n * 2)
	f.close()
	heights.resize(n * n)
	for i in n * n:
		heights[i] = buf.decode_u16(i * 2) * 0.01 - 100.0
	var s_img := _png(DIR + "surface.png")
	s_img.convert(Image.FORMAT_L8)
	surface = s_img.get_data()
	map_n = s_img.get_width()
	var r_img := _png(DIR + "road_dist.png")
	r_img.convert(Image.FORMAT_L8)
	road_dist = r_img.get_data()
	var g_img := _png(DIR + "regions.png")
	g_img.convert(Image.FORMAT_RGBA8)
	regions = g_img.get_data()
	reg_n = g_img.get_width()
	var mf := FileAccess.open(DIR + "world_meta.json", FileAccess.READ)
	meta = JSON.parse_string(mf.get_as_text())
	half = float(meta.get("half", 2048.0))
	cell = float(meta.get("cell", 2.0))
	for k in meta.get("holes", []):
		holes[int(k)] = true
	network.load_json(DIR + "roads.json")
	var city: Dictionary = meta.get("city", {})
	if city.has("mask_rect") and FileAccess.file_exists(DIR + "city_mask.png"):
		city_mask = _png(DIR + "city_mask.png")
		city_mask.convert(Image.FORMAT_RGBA8)
		var mr: Array = city["mask_rect"]
		city_rect = Vector4(mr[0], mr[1], mr[2], mr[3])
	gen = WorldGen.new()
	var rmeta: Dictionary = meta.get("rally", {})
	if not rmeta.is_empty():
		gen.rally.load_meta(rmeta)
		var bx: Array = rmeta["box"]
		rally_box = Rect2(bx[0], bx[1], bx[2], bx[3])
		if FileAccess.file_exists(DIR + "rally_surface.png"):
			var ri := _png(DIR + "rally_surface.png")
			ri.convert(Image.FORMAT_L8)
			_rs_w = ri.get_width()
			_rs_h = ri.get_height()
			rally_surface = ri.get_data()
		if FileAccess.file_exists(DIR + "rally_mask.png"):
			rally_mask = _png(DIR + "rally_mask.png")
			rally_mask.convert(Image.FORMAT_RGBA8)
	print("[world] data loaded in %d ms (%d roads, %.1f km)" % [Time.get_ticks_msec() - t0, network.roads.size(), network.total_length() / 1000.0])
	return true


## City mask at (x, z): r = city, g = paved lots, b = park lawn (all 0 outside the city).
func city_at(x: float, z: float) -> Color:
	if city_mask == null:
		return Color(0, 0, 0, 0)
	var u := (x - city_rect.x) / city_rect.z
	var v := (z - city_rect.y) / city_rect.w
	if u < 0.0 or v < 0.0 or u > 1.0 or v > 1.0:
		return Color(0, 0, 0, 0)
	return city_mask.get_pixel(roundi(u * (city_mask.get_width() - 1)), roundi(v * (city_mask.get_height() - 1)))


## The city mask rect as a Rect2 (empty without a city).
func city_box() -> Rect2:
	return Rect2(city_rect.x, city_rect.y, city_rect.z, city_rect.w)


static func _png(path: String) -> Image:
	# Raw PNG bytes (the data/world PNGs use the "keep" importer: exported as-is, never imported as textures).
	var img := Image.new()
	img.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
	return img


func in_bounds(x: float, z: float) -> bool:
	return absf(x) < half and absf(z) < half


func height_at(x: float, z: float) -> float:
	if not in_bounds(x, z):
		return gen.natural_height(x, z)
	var fx := clampf((x + half) / cell, 0.0, n - 1.001)
	var fz := clampf((z + half) / cell, 0.0, n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := heights[j * n + i]
	var b := heights[j * n + i + 1]
	var c := heights[(j + 1) * n + i]
	var d := heights[(j + 1) * n + i + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


## Height at an integer grid vertex (clamped).
func grid_height(i: int, j: int) -> float:
	return heights[clampi(j, 0, n - 1) * n + clampi(i, 0, n - 1)]


func normal_at(x: float, z: float) -> Vector3:
	var e := cell
	var hl := height_at(x - e, z)
	var hr := height_at(x + e, z)
	var hd := height_at(x, z - e)
	var hu := height_at(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


func surface_index_at(x: float, z: float) -> int:
	var i := clampi(int(round((x + half) / 4.0)), 0, map_n - 1)
	var j := clampi(int(round((z + half) / 4.0)), 0, map_n - 1)
	return surface[j * map_n + i]


func road_distance_at(x: float, z: float) -> float:
	var i := clampi(int(round((x + half) / 4.0)), 0, map_n - 1)
	var j := clampi(int(round((z + half) / 4.0)), 0, map_n - 1)
	return float(road_dist[j * map_n + i])


func region_weights_at(x: float, z: float) -> Color:
	var fx := clampf((x + half) / 8.0, 0.0, reg_n - 1.001)
	var fz := clampf((z + half) / 8.0, 0.0, reg_n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var c := Color()
	for k in 4:
		var a := regions[(j * reg_n + i) * 4 + k]
		var b := regions[(j * reg_n + i + 1) * 4 + k]
		var cc := regions[((j + 1) * reg_n + i) * 4 + k]
		var d := regions[((j + 1) * reg_n + i + 1) * 4 + k]
		c[k] = lerpf(lerpf(a, b, tx), lerpf(cc, d, tx), tz) / 255.0
	return c


func region_at(x: float, z: float) -> int:
	var c := region_weights_at(x, z)
	var best := 0
	for k in range(1, 4):
		if c[k] > c[best]:
			best = k
	return best


func region_name(id: int) -> String:
	return WorldLayout.REGIONS[clampi(id, 0, WorldLayout.REGIONS.size() - 1)]["name"]


func is_hole(i: int, j: int) -> bool:
	return holes.has(j * n + i)


func lake_list() -> Array:
	return meta.get("lakes", [])


func pois() -> Array:
	return meta.get("pois", [])


## Rally zone surface override at (x, z): a Surfaces.MAP_IDS index, or -1 outside the zone / where the world map rules.
func rally_surface_at(x: float, z: float) -> int:
	if _rs_w == 0 or not rally_box.has_point(Vector2(x, z)):
		return -1
	var i := clampi(int(round(x - rally_box.position.x)), 0, _rs_w - 1)
	var j := clampi(int(round(z - rally_box.position.y)), 0, _rs_h - 1)
	var v := rally_surface[j * _rs_w + i]
	return -1 if v == 255 else v


## Rally ground mask at (x, z): r = zone weight, g = mud, b = wet ground, a = moss (all 0 outside).
func rally_mask_at(x: float, z: float) -> Color:
	if rally_mask == null or not rally_box.has_point(Vector2(x, z)):
		return Color(0, 0, 0, 0)
	var i := clampi(int(round((x - rally_box.position.x) * 0.5)), 0, rally_mask.get_width() - 1)
	var j := clampi(int(round((z - rally_box.position.y) * 0.5)), 0, rally_mask.get_height() - 1)
	return rally_mask.get_pixel(i, j)
