extends RefCounted
## Sunward UI tokens (calm minimal look): one typeface, white text in three alpha tiers, one accent, one
## warning colour, thin lines, soft dark backings. The HUD, the maps and (through menu_style.gd) the menus
## take every colour, size and box from here, so new widgets match by using the same names:
##   text      TEXT / TEXT_DIM / TEXT_FAINT (primary / secondary / muted), fade(color, a)
##   colour    ACCENT (the only accent: progress, route, selection, "yours"), WARN (warnings, redline)
##   sizes     SIZE_MICRO .. SIZE_HERO, font(weight, condensed, spacing)
##   boxes     SCRIM / SCRIM_STRONG backings, LINE, TRACK, panel(), pill(), draw_round_rect(), draw_pill()
##   values    speed_value() / speed_unit() / distance_text() (units setting), credits_text()
##   drawing   draw_text() (readable on bright sky / snow: soft dark halo, no outline), draw_bar() (thin
##             progress bar), label() / label_settings() for Label nodes
## Design canvas is 1920x1080 (stretch mode canvas_items), so every size here is a 1080p pixel.

# ------------------------------------------------------------------ colours

## Text: white with alpha. Multiply by a fade with fade(), never Color(TEXT, a) (that drops the tier).
const TEXT := Color(1.0, 1.0, 1.0, 0.96)
const TEXT_DIM := Color(1.0, 1.0, 1.0, 0.7)
const TEXT_FAINT := Color(1.0, 1.0, 1.0, 0.45)
## The single accent (warm amber) and the warning colour (soft red).
const ACCENT := Color(0.99, 0.71, 0.34)
const WARN := Color(1.0, 0.43, 0.38)
const GOOD := Color(0.56, 0.86, 0.62)
const BAD := WARN
## GPS route (maps, minimap, 3D guide): the accent.
const ROUTE := ACCENT
## Soft dark backing under a block of HUD text, and the stronger one for cards / tooltips on the map.
const SCRIM := Color(0.0, 0.0, 0.0, 0.3)
const SCRIM_STRONG := Color(0.02, 0.025, 0.04, 0.72)
## Thin line / frame and the track of a progress bar.
const LINE := Color(1.0, 1.0, 1.0, 0.14)
const TRACK := Color(1.0, 1.0, 1.0, 0.18)
## Dark ink for text on a light or accent-filled chip.
const INK := Color(0.06, 0.05, 0.07)
## Panels of the developer overlays (telemetry) and full-screen backdrops.
const BG := Color(0.035, 0.04, 0.07, 0.62)
const BG_STRONG := Color(0.04, 0.05, 0.085, 0.86)
const BG_SOLID := Color(0.05, 0.06, 0.1, 0.94)
const SHADOW := Color(0.0, 0.0, 0.0, 0.55)
## Medal tints (results only).
const MEDAL_GOLD := Color(0.98, 0.82, 0.45)
const MEDAL_SILVER := Color(0.84, 0.87, 0.92)
const MEDAL_BRONZE := Color(0.86, 0.62, 0.42)
## Legacy tokens of the developer overlays (telemetry, console, F2 menu). Not for new HUD work.
const ACCENT_2 := Color(0.93, 0.25, 0.53)
const GOLD := Color(1.0, 0.8, 0.34)
const SKY := Color(0.38, 0.78, 1.0)

# ------------------------------------------------------------------ type scale (1080p pixels)

const SIZE_MICRO := 12   # units, lamps, caps captions
const SIZE_SMALL := 14   # secondary lines, map labels
const SIZE_BODY := 16    # toast titles, hints
const SIZE_TITLE := 20   # region line, small values
const SIZE_VALUE := 30   # the value of a live panel (speed, time, score)
const SIZE_HERO := 58    # the speed read-out

const FONT_NAMES: PackedStringArray = ["Bahnschrift", "Segoe UI", "Roboto", "Noto Sans", "Arial"]

static var _fonts: Dictionary = {}
static var _theme: Theme
static var _rr: StyleBoxFlat


## weight 300..700; condensed uses the font's width axis when it has one (Bahnschrift);
## spacing adds letter spacing in pixels (for small caps captions).
static func font(weight := 500, condensed := false, spacing := 0) -> Font:
	var key := Vector3i(weight, 1 if condensed else 0, spacing)
	if _fonts.has(key):
		return _fonts[key]
	var sf := SystemFont.new()
	sf.font_names = FONT_NAMES
	sf.font_weight = weight
	sf.font_stretch = 75 if condensed else 100
	sf.allow_system_fallback = true
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	var fv := FontVariation.new()
	fv.base_font = sf
	var ts := TextServerManager.get_primary_interface()
	if ts != null:
		fv.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): 75 if condensed else 100}
	if spacing != 0:
		fv.spacing_glyph = spacing
	_fonts[key] = fv
	return fv


## `color` with its alpha multiplied by `a` (fades keep the text tier).
static func fade(color: Color, a: float) -> Color:
	return Color(color.r, color.g, color.b, color.a * a)


static func medal_color(medal: String) -> Color:
	var l := medal.to_lower()
	if l.contains("gold"):
		return MEDAL_GOLD
	if l.contains("silver"):
		return MEDAL_SILVER
	if l.contains("bronze"):
		return MEDAL_BRONZE
	return TEXT


# ------------------------------------------------------------------ boxes

## Flat box for PanelContainer / Panel: a soft backing, no frame unless `border` > 0.
static func panel(bg := SCRIM, radius := 10, border := 0, border_color := LINE, pad := 10.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_color
	s.content_margin_left = pad + 4.0
	s.content_margin_right = pad + 4.0
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	s.anti_aliasing = true
	s.corner_detail = 6
	return s


## Fully rounded chip for one short line of text.
static func pill(bg := SCRIM, pad_x := 12.0, pad_y := 4.0) -> StyleBoxFlat:
	var s := panel(bg, 64, 0, LINE, pad_y)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	return s


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = SIZE_BODY
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.5))
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_stylebox("panel", "PanelContainer", panel())
	t.set_stylebox("panel", "Panel", panel())
	_theme = t
	return t


## Label look; `shadow` adds the same soft dark halo as draw_text() (text over the 3D view).
static func label_settings(size: int, color := TEXT, weight := 600, condensed := false, spacing := 0, shadow := true) -> LabelSettings:
	var ls := LabelSettings.new()
	ls.font = font(weight, condensed, spacing)
	ls.font_size = size
	ls.font_color = color
	if shadow:
		ls.shadow_color = Color(0, 0, 0, 0.5)
		ls.shadow_size = halo_px(size)
		ls.shadow_offset = Vector2(0, 1)
	return ls


static func label(text: String, size: int, color := TEXT, weight := 600, spacing := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.label_settings = label_settings(size, color, weight, false, spacing)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ------------------------------------------------------------------ drawing (from a CanvasItem's draw)

static func halo_px(size: int) -> int:
	return 2 if size < 34 else 3


## Text that stays readable over bright sky, snow, night lights and rain: a soft dark halo (2-3 px, low
## alpha) plus a 1 px drop shadow, no outline. pos = left end of the baseline. shadow = halo strength 0..1
## (0 for text on a panel).
static func draw_text(ci: CanvasItem, text: String, pos: Vector2, size: int, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT,
		width := -1.0, weight := 600, condensed := false, spacing := 0, shadow := 1.0) -> void:
	var f := font(weight, condensed, spacing)
	if shadow > 0.0:
		var k := minf(shadow * 1.6, 1.0) * color.a
		var p := pos + Vector2(0, 1)
		ci.draw_string_outline(f, p, text, align, width, size, halo_px(size), Color(0, 0, 0, 0.34 * k))
		ci.draw_string(f, p, text, align, width, size, Color(0, 0, 0, 0.5 * k))
	ci.draw_string(f, pos, text, align, width, size, color)


static func text_width(text: String, size: int, weight := 600, condensed := false, spacing := 0) -> float:
	return font(weight, condensed, spacing).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Rounded rectangle via one shared StyleBoxFlat (draw_style_box records geometry immediately).
static func draw_round_rect(ci: CanvasItem, rect: Rect2, color: Color, radius := 10, border := 0, border_color := LINE) -> void:
	if _rr == null:
		_rr = StyleBoxFlat.new()
		_rr.anti_aliasing = true
		_rr.corner_detail = 6
	_rr.bg_color = color
	_rr.set_corner_radius_all(radius)
	_rr.set_border_width_all(border)
	_rr.border_color = border_color
	ci.draw_style_box(_rr, rect)


## Fully rounded backing (SCRIM by default) under one line of text.
static func draw_pill(ci: CanvasItem, rect: Rect2, color := SCRIM) -> void:
	draw_round_rect(ci, rect, color, int(ceilf(rect.size.y * 0.5)))


## Thin progress bar: `rect` is the whole track (2-4 px high), value 0..1.
static func draw_bar(ci: CanvasItem, rect: Rect2, value: float, color := ACCENT, track := TRACK) -> void:
	ci.draw_rect(rect, track)
	if value > 0.0:
		ci.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(value, 0.0, 1.0), rect.size.y)), color)


## Orange -> magenta ramp of the developer overlays (telemetry). Not for new HUD work.
static func accent_at(t: float) -> Color:
	return Color(1.0, 0.56, 0.16).lerp(ACCENT_2, clampf(t, 0.0, 1.0))


# ------------------------------------------------------------------ units

static func use_mph() -> bool:
	return bool(Settings.get_value("units_mph", false))


static func speed_value(kmh: float) -> float:
	return kmh * 0.621371 if use_mph() else kmh


static func speed_unit() -> String:
	return "MPH" if use_mph() else "KM/H"


static func distance_text(m: float) -> String:
	if use_mph():
		var mi := m / 1609.344
		return "%.1f mi" % mi if mi >= 0.2 else "%d ft" % int(round(m * 3.28084 / 10.0) * 10.0)
	if m >= 1000.0:
		return "%.1f km" % (m / 1000.0)
	return "%d m" % int(round(m / 10.0) * 10.0)


## Credits with grouped thousands: 12400 -> "12 400 CR" (the same form as the police report sheet).
static func credits_text(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out + " CR"
