extends RefCounted
## Procedural pictograms for maps and HUD: POI kinds, activity kinds, waypoint pin and player arrow.
## Two tones only: places are a dark disc with a light glyph, events (and the festival hub) an accent disc
## with a dark glyph. Glyphs are defined in a unit box (-1..1, y down) and drawn into any CanvasItem.

const Style := preload("res://scripts/ui/ui_style.gd")

## Kinds that take the accent (things to do); every other kind is a place.
const EVENT_KINDS := {
	"hub": true, "speed_trap": true, "speed_zone": true, "drift": true, "jump": true, "race": true, "time_trial": true, "collectible": true,
	"rally_stage": true, "rallycross": true,
}
const PLACE := Color(0.9, 0.91, 0.94)
const DISC := Color(0.05, 0.055, 0.08)
const KIND_NAMES := {
	"hub": "Festival hub", "city": "City", "village": "Village", "hamlet": "Hamlet", "farm": "Farm", "diner": "Diner",
	"gas": "Fuel station", "landmark": "Landmark", "viewpoint": "Viewpoint", "castle": "Ruins", "harbour": "Harbour",
	"lighthouse": "Lighthouse", "road": "Road start", "speed_trap": "Speed trap", "speed_zone": "Speed zone",
	"drift": "Drift zone", "jump": "Danger sign", "race": "Road race", "time_trial": "Time trial",
	"collectible": "Festival flag",
	"service": "Service park", "rally_stage": "Rally stage", "rallycross": "Rallycross",
}


static func is_event(kind: String) -> bool:
	return EVENT_KINDS.has(kind)


## Tone of a kind: the accent for events, the light neutral for places.
static func color_for(kind: String) -> Color:
	return Style.ACCENT if EVENT_KINDS.has(kind) else PLACE


static func name_for(kind: String) -> String:
	return KIND_NAMES.get(kind, kind.capitalize())


## Round badge with a pictogram. r = badge radius in pixels.
static func draw_badge(ci: CanvasItem, kind: String, c: Vector2, r: float, alpha := 1.0, highlight := false) -> void:
	var event := EVENT_KINDS.has(kind)
	if highlight:
		ci.draw_arc(c, r * 1.5, 0.0, TAU, 32, Color(1, 1, 1, 0.85 * alpha), 1.5, true)
	# Thin dark edge instead of a drop shadow keeps the disc readable on a bright map.
	ci.draw_circle(c, r + 1.0, Color(0, 0, 0, 0.4 * alpha), true, -1.0, true)
	if event:
		var col := Color(Style.ACCENT.r, Style.ACCENT.g, Style.ACCENT.b, alpha)
		ci.draw_circle(c, r, col, true, -1.0, true)
		draw_glyph(ci, kind, c, r * 0.6, Color(Style.INK.r, Style.INK.g, Style.INK.b, alpha), col)
	else:
		var disc := Color(DISC.r, DISC.g, DISC.b, 0.86 * alpha)
		ci.draw_circle(c, r, disc, true, -1.0, true)
		draw_glyph(ci, kind, c, r * 0.6, Color(PLACE.r, PLACE.g, PLACE.b, 0.95 * alpha), disc)


static func _poly(c: Vector2, s: float, pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in pts:
		out.append(c + p * s)
	return out


static func draw_glyph(ci: CanvasItem, kind: String, c: Vector2, s: float, ink: Color, bg: Color) -> void:
	var lw := maxf(s * 0.2, 1.4)
	match kind:
		"hub":
			var star := PackedVector2Array()
			for i in 10:
				var a := -PI * 0.5 + i * PI / 5.0
				var rr := 1.0 if i % 2 == 0 else 0.45
				star.append(c + Vector2(cos(a), sin(a)) * rr * s * 1.05)
			ci.draw_colored_polygon(star, ink)
		"city":
			ci.draw_rect(Rect2(c + Vector2(-0.9, -0.1) * s, Vector2(0.5, 1.0) * s), ink)
			ci.draw_rect(Rect2(c + Vector2(-0.3, -0.95) * s, Vector2(0.55, 1.85) * s), ink)
			ci.draw_rect(Rect2(c + Vector2(0.35, -0.45) * s, Vector2(0.55, 1.35) * s), ink)
			ci.draw_rect(Rect2(c + Vector2(-0.12, -0.7) * s, Vector2(0.2, 0.2) * s), bg)
		"village", "hamlet":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.8, 0.85), Vector2(0.8, 0.85), Vector2(0.8, -0.1), Vector2(0, -0.85), Vector2(-0.8, -0.1)]), ink)
			ci.draw_rect(Rect2(c + Vector2(-0.2, 0.25) * s, Vector2(0.4, 0.6) * s), bg)
		"farm":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.85, 0.85), Vector2(0.85, 0.85), Vector2(0.85, -0.2), Vector2(0.45, -0.75), Vector2(-0.45, -0.75), Vector2(-0.85, -0.2)]), ink)
			ci.draw_line(c + Vector2(-0.4, 0.15) * s, c + Vector2(0.4, 0.75) * s, bg, lw * 0.6, true)
			ci.draw_line(c + Vector2(0.4, 0.15) * s, c + Vector2(-0.4, 0.75) * s, bg, lw * 0.6, true)
		"diner":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.75, -0.35), Vector2(0.4, -0.35), Vector2(0.3, 0.75), Vector2(-0.65, 0.75)]), ink)
			ci.draw_arc(c + Vector2(0.45, 0.1) * s, s * 0.3, -PI * 0.5, PI * 0.5, 10, ink, lw * 0.8, true)
			ci.draw_line(c + Vector2(-0.35, -0.95) * s, c + Vector2(-0.35, -0.55) * s, ink, lw * 0.6, true)
			ci.draw_line(c + Vector2(0.0, -0.95) * s, c + Vector2(0.0, -0.55) * s, ink, lw * 0.6, true)
		"gas":
			var drop := PackedVector2Array([c + Vector2(0, -0.95) * s])
			for i in 13:
				var a := deg_to_rad(-30.0 + i * 20.0)
				drop.append(c + (Vector2(0, 0.25) + Vector2(cos(a), sin(a)) * 0.62) * s)
			ci.draw_colored_polygon(drop, ink)
		"landmark":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(0, -0.95), Vector2(0.72, 0), Vector2(0, 0.95), Vector2(-0.72, 0)]), ink)
			ci.draw_circle(c, s * 0.24, bg, true, -1.0, true)
		"viewpoint":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.95, 0.75), Vector2(-0.3, -0.55), Vector2(0.05, 0.05), Vector2(0.4, -0.35), Vector2(0.95, 0.75)]), ink)
		"castle":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.7, 0.85), Vector2(0.7, 0.85), Vector2(0.7, -0.55), Vector2(0.42, -0.55), Vector2(0.42, -0.85),
				Vector2(0.14, -0.85), Vector2(0.14, -0.55), Vector2(-0.14, -0.55), Vector2(-0.14, -0.85), Vector2(-0.42, -0.85),
				Vector2(-0.42, -0.55), Vector2(-0.7, -0.55)]), ink)
			ci.draw_rect(Rect2(c + Vector2(-0.18, 0.3) * s, Vector2(0.36, 0.55) * s), bg)
		"harbour":
			ci.draw_line(c + Vector2(0, -0.55) * s, c + Vector2(0, 0.8) * s, ink, lw, true)
			ci.draw_line(c + Vector2(-0.45, -0.25) * s, c + Vector2(0.45, -0.25) * s, ink, lw, true)
			ci.draw_arc(c + Vector2(0, -0.75) * s, s * 0.2, 0.0, TAU, 12, ink, lw * 0.8, true)
			ci.draw_arc(c + Vector2(0, 0.1) * s, s * 0.7, deg_to_rad(15.0), deg_to_rad(165.0), 14, ink, lw, true)
		"lighthouse":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.38, 0.9), Vector2(0.38, 0.9), Vector2(0.22, -0.35), Vector2(-0.22, -0.35)]), ink)
			ci.draw_rect(Rect2(c + Vector2(-0.26, -0.8) * s, Vector2(0.52, 0.35) * s), ink)
			ci.draw_line(c + Vector2(0.35, -0.65) * s, c + Vector2(0.95, -0.85) * s, ink, lw * 0.6, true)
			ci.draw_line(c + Vector2(-0.35, -0.65) * s, c + Vector2(-0.95, -0.85) * s, ink, lw * 0.6, true)
		"road":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(0, -0.9), Vector2(0.75, 0.65), Vector2(0, 0.3), Vector2(-0.75, 0.65)]), ink)
		"speed_trap":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.85, -0.4), Vector2(-0.35, -0.4), Vector2(-0.25, -0.7), Vector2(0.25, -0.7),
				Vector2(0.35, -0.4), Vector2(0.85, -0.4), Vector2(0.85, 0.7), Vector2(-0.85, 0.7)]), ink)
			ci.draw_circle(c + Vector2(0, 0.12) * s, s * 0.38, bg, true, -1.0, true)
			ci.draw_circle(c + Vector2(0, 0.12) * s, s * 0.18, ink, true, -1.0, true)
		"speed_zone":
			ci.draw_arc(c + Vector2(0, 0.25) * s, s * 0.78, deg_to_rad(195.0), deg_to_rad(345.0), 16, ink, lw, true)
			ci.draw_line(c + Vector2(0, 0.25) * s, c + Vector2(0.5, -0.3) * s, ink, lw, true)
			ci.draw_circle(c + Vector2(0, 0.25) * s, s * 0.2, ink, true, -1.0, true)
		"drift":
			var pts := PackedVector2Array()
			for i in 13:
				var t := float(i) / 12.0
				pts.append(c + Vector2(sin(t * TAU) * 0.5, 0.85 - t * 1.5) * s)
			ci.draw_polyline(pts, ink, lw, true)
			ci.draw_colored_polygon(_poly(c, s, [Vector2(0, -0.95), Vector2(0.38, -0.5), Vector2(-0.38, -0.5)]), ink)
		"jump":
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.9, 0.75), Vector2(0.15, 0.75), Vector2(0.15, 0.05)]), ink)
			ci.draw_arc(c + Vector2(0.55, 0.15) * s, s * 0.45, deg_to_rad(200.0), deg_to_rad(340.0), 10, ink, lw * 0.8, true)
			ci.draw_circle(c + Vector2(0.9, 0.55) * s, s * 0.14, ink, true, -1.0, true)
		"race":
			ci.draw_line(c + Vector2(-0.65, -0.9) * s, c + Vector2(-0.65, 0.9) * s, ink, lw * 0.8, true)
			ci.draw_rect(Rect2(c + Vector2(-0.6, -0.85) * s, Vector2(1.45, 0.9) * s), ink)
			for i in 4:
				for j in 2:
					if (i + j) % 2 == 0:
						ci.draw_rect(Rect2(c + Vector2(-0.6 + i * 0.3625, -0.85 + j * 0.45) * s, Vector2(0.3625, 0.45) * s), bg)
		"time_trial":
			ci.draw_arc(c + Vector2(0, 0.15) * s, s * 0.66, 0.0, TAU, 20, ink, lw, true)
			ci.draw_rect(Rect2(c + Vector2(-0.16, -0.95) * s, Vector2(0.32, 0.3) * s), ink)
			ci.draw_line(c + Vector2(0, 0.15) * s, c + Vector2(0.28, -0.22) * s, ink, lw * 0.8, true)
		"collectible":
			ci.draw_line(c + Vector2(-0.5, -0.9) * s, c + Vector2(-0.5, 0.9) * s, ink, lw * 0.8, true)
			ci.draw_colored_polygon(_poly(c, s, [Vector2(-0.45, -0.9), Vector2(0.85, -0.5), Vector2(-0.45, -0.1)]), ink)
		"service":
			# Spanner: a ring head with a notch and a handle.
			ci.draw_line(c + Vector2(-0.55, 0.6) * s, c + Vector2(0.2, -0.15) * s, ink, lw * 1.3, true)
			ci.draw_circle(c + Vector2(0.38, -0.38) * s, s * 0.42, ink, true, -1.0, true)
			ci.draw_colored_polygon(_poly(c, s, [Vector2(0.38, -0.38), Vector2(0.95, -0.7), Vector2(0.7, -0.95)]), bg)
			ci.draw_circle(c + Vector2(0.4, -0.4) * s, s * 0.16, bg, true, -1.0, true)
		"rally_stage":
			# A stage arrow over a splash: the road turning, with mud drops.
			var pts2 := PackedVector2Array()
			for i in 9:
				var t2 := float(i) / 8.0
				pts2.append(c + Vector2(-0.6 + t2 * 0.9, 0.85 - t2 * 1.3 + sin(t2 * PI) * -0.25) * s)
			ci.draw_polyline(pts2, ink, lw * 1.1, true)
			ci.draw_colored_polygon(_poly(c, s, [Vector2(0.6, -0.75), Vector2(0.05, -0.62), Vector2(0.42, -0.2)]), ink)
			ci.draw_circle(c + Vector2(0.55, 0.55) * s, s * 0.17, ink, true, -1.0, true)
			ci.draw_circle(c + Vector2(0.85, 0.2) * s, s * 0.11, ink, true, -1.0, true)
		"rallycross":
			# A closed loop with a joker kink.
			ci.draw_arc(c, s * 0.72, deg_to_rad(20.0), deg_to_rad(340.0), 20, ink, lw, true)
			ci.draw_line(c + Vector2(cos(deg_to_rad(20.0)), sin(deg_to_rad(20.0))) * 0.72 * s, c + Vector2(0.95, 0.0) * s, ink, lw, true)
			ci.draw_line(c + Vector2(cos(deg_to_rad(340.0)), sin(deg_to_rad(340.0))) * 0.72 * s, c + Vector2(0.95, 0.0) * s, ink, lw, true)
			ci.draw_circle(c, s * 0.2, ink, true, -1.0, true)
		_:
			ci.draw_circle(c, s * 0.45, ink, true, -1.0, true)


## Map pin whose tip sits at `tip`. s = pin head radius.
static func draw_pin(ci: CanvasItem, tip: Vector2, s: float, col := Style.ROUTE, alpha := 1.0) -> void:
	var head := tip + Vector2(0, -s * 2.0)
	col.a = alpha
	var edge := PackedVector2Array([tip + Vector2(0, 1.5)])
	var body := PackedVector2Array([tip])
	for i in 15:
		var a := deg_to_rad(150.0 + i * (240.0 / 14.0))
		edge.append(head + Vector2(cos(a), sin(a)) * (s + 1.2))
		body.append(head + Vector2(cos(a), sin(a)) * s)
	ci.draw_colored_polygon(edge, Color(0, 0, 0, 0.45 * alpha))
	ci.draw_colored_polygon(body, col)
	ci.draw_circle(head, s * 0.36, Color(Style.INK.r, Style.INK.g, Style.INK.b, 0.9 * alpha), true, -1.0, true)


## Player arrow pointing along `angle` (0 = up). s = half length. Plain white with a thin dark edge.
static func draw_player_arrow(ci: CanvasItem, c: Vector2, angle: float, s: float, alpha := 1.0) -> void:
	var pts: Array[Vector2] = [Vector2(0, -1.0), Vector2(0.74, 0.8), Vector2(0, 0.42), Vector2(-0.74, 0.8)]
	var poly := PackedVector2Array()
	var outline := PackedVector2Array()
	for p in pts:
		poly.append(c + p.rotated(angle) * s)
		outline.append(c + (p * 1.26 + Vector2(0, 0.04)).rotated(angle) * s)
	ci.draw_colored_polygon(outline, Color(0.03, 0.03, 0.05, 0.7 * alpha))
	ci.draw_colored_polygon(poly, Color(1, 1, 1, alpha))
