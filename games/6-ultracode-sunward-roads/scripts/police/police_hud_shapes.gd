extends RefCounted
## Small white shapes kept as textures and tinted when drawn: map dots, wanted marks, edge arrows, the view
## sector of a searching unit, the ring round the last known position.
##
## Why not draw_circle() / draw_colored_polygon(): a polygon that is drawn anew every frame gets a new vertex
## buffer every frame, measured at about 0.1 ms each (one patrol dot on the minimap = two circles = 0.2 ms per
## frame). A textured rectangle is batched with the rest of the HUD and costs next to nothing.

## Part of the texture half-size the shape fills; the rest is room for the soft edge.
const FILL := 0.86

static var _cache: Dictionary = {}


static func dot() -> Texture2D:
	return _shape(&"dot", 32)


static func diamond() -> Texture2D:
	return _shape(&"diamond", 32)


## Points along +X.
static func arrow() -> Texture2D:
	return _shape(&"arrow", 64)


## A pie slice opening along +X, `half_angle` to each side.
static func sector(half_angle: float) -> Texture2D:
	return _shape(&"sector", 128, half_angle)


static func ring() -> Texture2D:
	return _shape(&"ring", 64)


## Draws `tex` centred on `at` so that the shape itself has the radius `r` (pixels), turned by `angle`.
static func put(ci: CanvasItem, tex: Texture2D, at: Vector2, r: float, color: Color, angle := 0.0) -> void:
	var h := r / FILL
	if angle == 0.0:
		ci.draw_texture_rect(tex, Rect2(at - Vector2(h, h), Vector2(h, h) * 2.0), false, color)
		return
	ci.draw_set_transform(at, angle)
	ci.draw_texture_rect(tex, Rect2(-h, -h, h * 2.0, h * 2.0), false, color)
	ci.draw_set_transform(Vector2.ZERO, 0.0)


static func _shape(kind: StringName, px: int, param := 0.0) -> Texture2D:
	var key := "%s:%.3f" % [kind, param]
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var half := float(px) * 0.5
	var poly := PackedVector2Array()
	match kind:
		&"diamond":
			poly = PackedVector2Array([Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)])
		&"arrow":
			poly = PackedVector2Array([Vector2(1, 0), Vector2(-0.7, 0.8), Vector2(-0.25, 0), Vector2(-0.7, -0.8)])
	for y in px:
		for x in px:
			# Position in shape units (the shape reaches 1.0) and the signed distance to its edge in pixels.
			var p := Vector2(float(x) + 0.5 - half, float(y) + 0.5 - half) / (half * FILL)
			var d := 0.0
			match kind:
				&"dot":
					d = p.length() - 1.0
				&"ring":
					d = absf(p.length() - 0.93) - 0.07
				&"sector":
					var ang := absf(atan2(p.y, p.x))
					var side := p.length() * sin(clampf(ang - param, -PI * 0.5, PI * 0.5))
					d = maxf(p.length() - 1.0, side)
				_:
					d = _poly_dist(poly, p)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(0.5 - d * half * FILL, 0.0, 1.0)))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func _poly_dist(poly: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	return -best if Geometry2D.is_point_in_polygon(p, poly) else best
