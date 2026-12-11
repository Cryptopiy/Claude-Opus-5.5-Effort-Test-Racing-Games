extends RefCounted
## Procedural props for road activities, kept slim and quiet: thin steel portals with a narrow marker light
## in the event colour, speed-trap portals with a roadside camera, danger signs, crest markers, a faint veil
## in the gate plane, small name tags (near only) and the Festival Flag. Meshes and materials are cached.
## Gate local space: +X = right of travel, +Y = up, -Z = travel direction (the driver approaches from +Z).
## Blender kit props are used through res://scripts/world/prop_library.gd when it exists and returns a real
## (non-placeholder) asset: Speed_Trap_Camera, Sign_Danger_Jump.

const Style := preload("res://scripts/ui/ui_style.gd")
const STRIP_SHADER := preload("res://assets/shaders/activity_strip.gdshader")
const CURTAIN_SHADER := preload("res://assets/shaders/activity_curtain.gdshader")
const SIGN_SHADER := preload("res://assets/shaders/activity_sign.gdshader")
const FLAG_SHADER := preload("res://assets/shaders/activity_flag.gdshader")
const GLOW_SHADER := preload("res://assets/shaders/activity_glow.gdshader")
const RAMP_SHADER := preload("res://assets/shaders/activity_ramp.gdshader")
const PROP_LIBRARY := "res://scripts/world/prop_library.gd"

## Muted event colours (paint and a low marker light, never a neon).
const KIND_COLORS := {
	&"speed_trap": Color(0.93, 0.58, 0.3), &"speed_zone": Color(0.92, 0.76, 0.38), &"drift": Color(0.78, 0.46, 0.66),
	&"jump": Color(0.85, 0.38, 0.33), &"race": Color(0.42, 0.62, 0.9), &"time_trial": Color(0.36, 0.72, 0.7),
	&"collectible": Color(0.95, 0.78, 0.44),
}
const GATE_RANGE := 1200.0
const CURTAIN_RANGE := 260.0
const TEXT_RANGE := 220.0
const LABEL_RANGE := 130.0
const LEG_DEPTH := 2.5
## Portal members: graphite steel, POST metres square; the name tag sits TAG_DROP below the height the
## activity manager places it at (gate_height + 2.6).
const FRAME := Color(0.17, 0.18, 0.2)
const BOARD := Color(0.1, 0.105, 0.12)
const POST := 0.24
const BEAM_H := 0.3
const TAG_DROP := 1.8

static var _meshes: Dictionary = {}
static var _mats: Dictionary = {}
static var _prop_script: Script = null
static var _prop_checked: bool = false
static var _prop_has_check: bool = false


static func color(kind: StringName) -> Color:
	return KIND_COLORS.get(kind, Color(0.9, 0.9, 0.9))


static func gate_height(hw: float) -> float:
	return clampf(4.2 + hw * 0.26, 5.4, 6.8)


## style: &"arch", &"checkpoint", &"gantry", &"sign", &"ramp_warn" (ramp warning for the reverse direction),
## &"crest". Meta "curtain" -> MeshInstance3D when present, "glow" -> GeometryInstance3D carrying the
## per-instance `glow` parameter.
static func build(style: StringName, kind: StringName, hw: float, banner: String) -> Node3D:
	match style:
		&"arch":
			return _portal(kind, hw, banner, false)
		&"checkpoint":
			return _portal(kind, hw, banner, true)
		&"gantry":
			return _gantry(kind, hw, banner)
		&"sign":
			return _danger_sign(kind, hw, "DANGER SIGN")
		&"ramp_warn":
			return _danger_sign(kind, hw, "RAMP AHEAD")
		&"crest":
			return _crest_markers(kind, hw)
	return Node3D.new()


# ------------------------------------------------------------------ gates

## Slim portal over the road: two thin posts with a painted sleeve at eye level, a thin beam whose lower
## edge is the marker light (meta "glow"), a small name board under the beam and a faint veil in the gate
## plane (meta "curtain"). `small` = race / time-trial checkpoint: lighter frame, clearer veil (it is the
## thing to aim at and only exists while the event runs).
static func _portal(kind: StringName, hw: float, banner: String, small: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Gate"
	var h := gate_height(hw) * (0.92 if small else 1.0)
	var t := 0.18 if small else POST
	_add_frame(root, kind, hw, h, t)
	if banner != "":
		_add_banner(root, kind, banner, hw, h - BEAM_H, 0.52 if small else 0.62)
	_add_curtain(root, kind, hw - t * 0.5, h - BEAM_H, small)
	return root


static func _add_frame(root: Node3D, kind: StringName, hw: float, h: float, t: float) -> void:
	var col := color(kind)
	var post_len := h + LEG_DEPTH
	for side: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		post.mesh = _box_mesh(Vector3(t, post_len, t))
		post.material_override = _metal_mat(FRAME)
		post.position = Vector3(side * hw, post_len * 0.5 - LEG_DEPTH, 0.0)
		_ranged(post, GATE_RANGE)
		root.add_child(post)
		var sleeve := MeshInstance3D.new()
		sleeve.mesh = _box_mesh(Vector3(t + 0.05, 1.2, t + 0.05))
		sleeve.material_override = _plain_mat(col, 0.6)
		sleeve.position = Vector3(side * hw, 1.0, 0.0)
		_ranged(sleeve, 700.0)
		root.add_child(sleeve)
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	beam.mesh = _box_mesh(Vector3(2.0 * hw + t, BEAM_H * 0.5, t))
	beam.material_override = _metal_mat(FRAME)
	beam.position = Vector3(0.0, h - BEAM_H * 0.25, 0.0)
	_ranged(beam, GATE_RANGE)
	root.add_child(beam)
	var strip := MeshInstance3D.new()
	strip.name = "Strip"
	strip.mesh = _box_mesh(Vector3(2.0 * hw + t, BEAM_H * 0.5, t + 0.02))
	strip.material_override = _strip_mat(kind)
	strip.position = Vector3(0.0, h - BEAM_H * 0.75, 0.0)
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ranged(strip, GATE_RANGE)
	root.add_child(strip)
	root.set_meta(&"glow", strip)


## Speed trap: the same slim portal plus the camera (kit pole camera beside the road, else two small
## housings on the beam).
static func _gantry(kind: StringName, hw: float, banner: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Gantry"
	var h := gate_height(hw)
	_add_frame(root, kind, hw, h, POST)
	var kit := _prop("Speed_Trap_Camera")
	if kit != null:
		kit.position = Vector3(hw + 1.6, 0.0, 0.0)
		root.add_child(kit)
	else:
		for face: float in [1.0, -1.0]:
			_add_camera(root, Vector3(face * 0.8, h + 0.2, 0.0), face)
	if banner != "":
		_add_banner(root, kind, banner, hw, h - BEAM_H, 0.62)
	_add_curtain(root, kind, hw - POST * 0.5, h - BEAM_H, false)
	return root


static func _add_camera(root: Node3D, at: Vector3, face: float) -> void:
	var cam := Node3D.new()
	cam.position = at
	if face < 0.0:
		cam.rotation.y = PI
	root.add_child(cam)
	var body := MeshInstance3D.new()
	body.mesh = _box_mesh(Vector3(0.34, 0.28, 0.6))
	body.material_override = _plain_mat(Color(0.8, 0.81, 0.83), 0.4)
	cam.add_child(body)
	var hood := MeshInstance3D.new()
	hood.mesh = _box_mesh(Vector3(0.4, 0.05, 0.7))
	hood.material_override = _plain_mat(FRAME, 0.5)
	hood.position = Vector3(0, 0.17, 0.04)
	cam.add_child(hood)
	var lens := MeshInstance3D.new()
	lens.mesh = _cyl_mesh(0.09, 0.09, 0.08)
	lens.material_override = _plain_mat(Color(0.03, 0.05, 0.08), 0.1)
	lens.rotation.x = PI * 0.5
	lens.position = Vector3(0, 0, 0.33)
	cam.add_child(lens)
	for c in cam.get_children():
		_ranged(c as GeometryInstance3D, 400.0)


static func _danger_sign(kind: StringName, hw: float, plate_text: String) -> Node3D:
	var root := Node3D.new()
	root.name = "DangerSign"
	var at := Vector3(hw + 1.9, 0.0, 0.0)
	var kit := _prop("Sign_Danger_Jump")
	if kit != null:
		kit.position = at
		root.add_child(kit)
		return root
	# No kit asset: a plain roadside board on two thin posts with a small caption plate.
	var post_len := 3.3 + LEG_DEPTH
	for dx: float in [-0.7, 0.7]:
		var post := MeshInstance3D.new()
		post.mesh = _cyl_mesh(0.05, 0.05, post_len)
		post.material_override = _metal_mat(Color(0.6, 0.61, 0.63))
		post.position = at + Vector3(dx, post_len * 0.5 - LEG_DEPTH, -0.06)
		_ranged(post, 700.0)
		root.add_child(post)
	var back := MeshInstance3D.new()
	back.mesh = _box_mesh(Vector3(2.1, 1.47, 0.06))
	back.material_override = _plain_mat(FRAME, 0.6)
	back.position = at + Vector3(0.0, 2.5, 0.0)
	_ranged(back, 700.0)
	root.add_child(back)
	var face := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(2.04, 1.41)
	face.mesh = qm
	var mat := ShaderMaterial.new()
	mat.shader = SIGN_SHADER
	mat.set_shader_parameter("frame_color", color(kind))
	mat.set_shader_parameter("aspect", qm.size.x / qm.size.y)
	face.material_override = mat
	face.position = at + Vector3(0.0, 2.5, 0.036)
	_ranged(face, 700.0)
	root.add_child(face)
	var plate := MeshInstance3D.new()
	plate.mesh = _box_mesh(Vector3(2.1, 0.36, 0.06))
	plate.material_override = _plain_mat(BOARD, 0.7)
	plate.position = at + Vector3(0.0, 1.52, 0.0)
	_ranged(plate, 700.0)
	root.add_child(plate)
	var txt := _text(plate_text, 0.2, Color(0.94, 0.94, 0.92))
	txt.position = at + Vector3(0.0, 1.52, 0.036)
	root.add_child(txt)
	return root


## Low two-tone marker posts with a small painted pennant on both sides of a crest.
static func _crest_markers(kind: StringName, hw: float) -> Node3D:
	var root := Node3D.new()
	root.name = "CrestMarkers"
	var col := color(kind)
	for side: float in [-1.0, 1.0]:
		for k in 3:
			var seg := MeshInstance3D.new()
			seg.mesh = _cyl_mesh(0.07, 0.07, 0.42)
			seg.material_override = _plain_mat(col if k % 2 == 0 else Color(0.9, 0.9, 0.88), 0.6)
			seg.position = Vector3(side * (hw + 0.6), 0.21 + k * 0.42, 0.0)
			_ranged(seg, 500.0)
			root.add_child(seg)
		var pennant := MeshInstance3D.new()
		pennant.mesh = _box_mesh(Vector3(0.5, 0.3, 0.02))
		pennant.material_override = _plain_mat(col, 0.6)
		pennant.position = Vector3(side * (hw + 0.6 - 0.3), 1.42, 0.0)
		_ranged(pennant, 500.0)
		root.add_child(pennant)
	return root


## Small dark name board under the beam with plain light lettering on both faces.
static func _add_banner(root: Node3D, _kind: StringName, text: String, hw: float, top: float, bh: float) -> void:
	var bw := minf(2.0 * hw - 1.2, 0.9 + text.length() * bh * 0.42)
	var board := MeshInstance3D.new()
	board.name = "Banner"
	board.mesh = _box_mesh(Vector3(bw, bh, 0.06))
	board.material_override = _plain_mat(BOARD, 0.7)
	board.position = Vector3(0.0, top - bh * 0.5, 0.0)
	_ranged(board, 700.0)
	root.add_child(board)
	for face: float in [1.0, -1.0]:
		var lb := _text(text, bh * 0.5, Color(0.94, 0.94, 0.92))
		lb.position = board.position + Vector3(0.0, 0.0, 0.034 * face)
		if face < 0.0:
			lb.rotation.y = PI
		root.add_child(lb)


## Faint veil in the gate plane (flashes softly when the gate is passed). `strong` = a checkpoint to aim at.
static func _add_curtain(root: Node3D, kind: StringName, half: float, height: float, strong: bool) -> void:
	var cur := MeshInstance3D.new()
	cur.name = "Curtain"
	var qm := QuadMesh.new()
	qm.size = Vector2(2.0 * half, height)
	cur.mesh = qm
	cur.material_override = _curtain_mat(kind, 0.24 if strong else 0.06)
	cur.position = Vector3(0.0, height * 0.5, 0.0)
	cur.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ranged(cur, CURTAIN_RANGE)
	root.add_child(cur)
	root.set_meta(&"curtain", cur)


# ------------------------------------------------------------------ labels

## Flat lettering on a board (UI typeface, no outline).
static func _text(text: String, height: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Style.font(600)
	l.font_size = 96
	l.pixel_size = height / 96.0
	l.modulate = col
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.uppercase = true
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ranged(l, TEXT_RANGE)
	return l


## Camera-facing name tag above an activity: a small caption in the event colour and the title in white,
## constant on-screen size (about 12 / 17 px at 1080p), shown only near (faded in below LABEL_RANGE, out
## close up).
static func floating_label(kind: StringName, kind_text: String, title: String) -> Node3D:
	var root := Node3D.new()
	root.name = "NameTag"
	var head := _tag_label(kind_text.to_upper(), 28, color(kind).lerp(Color.WHITE, 0.35))
	head.offset = Vector2(0.0, 40.0)
	head.position.y = -TAG_DROP
	root.add_child(head)
	var name_label := _tag_label(title, 40, Color(1.0, 1.0, 1.0, 0.96))
	name_label.position.y = -TAG_DROP
	root.add_child(name_label)
	return root


static func _tag_label(text: String, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Style.font(600)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.font_size = size
	l.pixel_size = 0.00056
	l.modulate = col
	# Thin soft dark edge: enough to read against sky and snow without a heavy outline.
	l.outline_size = 7
	l.outline_modulate = Color(0.0, 0.0, 0.0, 0.5)
	l.shaded = false
	l.no_depth_test = false   # hills and buildings hide tags of events out of sight
	l.render_priority = 10
	l.outline_render_priority = 9
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.visibility_range_begin = 16.0
	l.visibility_range_begin_margin = 6.0
	l.visibility_range_end = LABEL_RANGE
	l.visibility_range_end_margin = 30.0
	l.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return l


# ------------------------------------------------------------------ ramp

## Jump ramp (kicker) with collision (StaticBody3D on the world layer, "concrete" surface). Local frame: lip at
## z = 0 rising to `h`, entry at z = +length slightly below the road surface; travel is toward -Z. Behind the
## lip a back slope runs down to the road at z = -back_len (local road height back_y there), so the track stays
## drivable against the jump direction; it is short enough that every scoring jump flies clear of it.
static func ramp_node(kind: StringName, width: float, length: float, h: float, back_len: float, back_y := 0.0) -> Node3D:
	var root := Node3D.new()
	root.name = "JumpRamp"
	var hw := width * 0.5
	var sink := -0.06
	var low := minf(-0.45, back_y - 0.45)
	var a := Vector3(-hw, sink, length)
	var b := Vector3(hw, sink, length)
	var c := Vector3(-hw, h, 0.0)
	var d := Vector3(hw, h, 0.0)
	var g := Vector3(-hw, back_y + sink, -back_len)
	var k := Vector3(hw, back_y + sink, -back_len)
	var a2 := Vector3(-hw, low, length)
	var b2 := Vector3(hw, low, length)
	var g2 := Vector3(-hw, low, -back_len)
	var k2 := Vector3(hw, low, -back_len)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var deck := Color(1, 0, 0)
	var side := Color(0, 1, 0)
	# Decks: UV.y = 0 at the lip, so both decks show chevrons pointing up at the lip and the lip band.
	var n_top := (a - c).cross(d - c).normalized()
	_tri(st, [a, c, d], [Vector2(0, 1), Vector2(0, 0), Vector2(1, 0)], n_top, deck)
	_tri(st, [a, d, b], [Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)], n_top, deck)
	var n_back := (d - c).cross(g - c).normalized()
	_tri(st, [g, k, d], [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)], n_back, deck)
	_tri(st, [g, d, c], [Vector2(0, 1), Vector2(1, 0), Vector2(0, 0)], n_back, deck)
	# Side walls (hazard stripes, UV in metres / 4).
	for sd: float in [-1.0, 1.0]:
		var n := Vector3(sd, 0.0, 0.0)
		var tris: Array = [[c, a, a2], [c, a2, g2], [c, g2, g]] if sd < 0.0 else [[d, b2, b], [d, k2, b2], [d, k, k2]]
		for t: Array in tris:
			var uvs: Array = []
			for p: Vector3 in t:
				uvs.append(Vector2(p.z, p.y) * 0.25)
			_tri(st, t, uvs, n, side)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = RAMP_SHADER
	mat.set_shader_parameter("accent", color(kind))
	mi.material_override = mat
	_ranged(mi, 900.0)
	root.add_child(mi)
	var body := StaticBody3D.new()
	body.name = "RampBody"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta(&"surface", &"concrete")
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([a, b, c, d, g, k, a2, b2, g2, k2])
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
	return root


static func _tri(st: SurfaceTool, pts: Array, uvs: Array, n: Vector3, col: Color) -> void:
	for i in 3:
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])


# ------------------------------------------------------------------ collectible

static func flag_node() -> Node3D:
	var root := Node3D.new()
	root.name = "FestivalFlag"
	var gold := color(&"collectible")
	var base := MeshInstance3D.new()
	base.mesh = _cyl_mesh(0.7, 0.85, 0.35)
	base.material_override = _metal_mat(gold)
	base.position = Vector3(0, 0.12, 0)
	root.add_child(base)
	var pole := MeshInstance3D.new()
	pole.mesh = _cyl_mesh(0.06, 0.08, 4.8)
	pole.material_override = _metal_mat(Color(0.95, 0.93, 0.88))
	pole.position = Vector3(0, 2.4, 0)
	root.add_child(pole)
	var tip := MeshInstance3D.new()
	tip.mesh = _sphere_mesh(0.14)
	tip.material_override = _glow_box_mat(gold)
	tip.position = Vector3(0, 4.9, 0)
	root.add_child(tip)
	var cloth := MeshInstance3D.new()
	cloth.name = "Cloth"
	var qm := QuadMesh.new()
	qm.size = Vector2(2.5, 1.55)
	qm.center_offset = Vector3(1.25, 0.0, 0.0)
	qm.subdivide_width = 18
	qm.subdivide_depth = 6
	cloth.mesh = qm
	var fm := ShaderMaterial.new()
	fm.shader = FLAG_SHADER
	fm.set_shader_parameter("color_a", gold)
	cloth.material_override = fm
	cloth.position = Vector3(0.05, 3.95, 0)
	root.add_child(cloth)
	# Quiet finders: a thin slow ring on the ground, a soft halo and a faint short beam (was an 80 m pillar).
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var rq := QuadMesh.new()
	rq.size = Vector2(6.0, 6.0)
	rq.orientation = PlaneMesh.FACE_Y
	ring.mesh = rq
	ring.material_override = _glow_mat(gold, 2, 0.4)
	ring.position = Vector3(0, 0.15, 0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var glow := MeshInstance3D.new()
	glow.name = "Glow"
	var gq := QuadMesh.new()
	gq.size = Vector2(3.6, 3.6)
	glow.mesh = gq
	glow.material_override = _glow_mat(gold, 0, 0.3)
	glow.position = Vector3(0, 3.8, 0)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.3
	cm.bottom_radius = 0.3
	cm.height = 30.0
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 12
	cm.rings = 1
	beam.mesh = cm
	beam.material_override = _glow_mat(gold, 1, 0.26)
	beam.position = Vector3(0, 15.0, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_begin = 30.0
	beam.visibility_range_begin_margin = 10.0
	beam.visibility_range_end = 280.0
	beam.visibility_range_end_margin = 40.0
	beam.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(beam)
	for c in root.get_children():
		if c != beam:
			_ranged(c as GeometryInstance3D, 340.0)
	return root


# ------------------------------------------------------------------ meshes

static func _box_mesh(size: Vector3) -> BoxMesh:
	var key := "box_%s" % str(size)
	if not _meshes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_meshes[key] = b
	return _meshes[key]


static func _cyl_mesh(top: float, bottom: float, height: float) -> CylinderMesh:
	var key := "cyl_%.3f_%.3f_%.3f" % [top, bottom, height]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = top
		c.bottom_radius = bottom
		c.height = height
		c.radial_segments = 12
		c.rings = 1
		_meshes[key] = c
	return _meshes[key]


static func _sphere_mesh(r: float) -> SphereMesh:
	var key := "sph_%.3f" % r
	if not _meshes.has(key):
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = 12
		s.rings = 6
		_meshes[key] = s
	return _meshes[key]


static func _ranged(gi: GeometryInstance3D, end: float) -> void:
	if gi == null:
		return
	gi.visibility_range_end = end
	gi.visibility_range_end_margin = end * 0.08
	gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


# ------------------------------------------------------------------ materials

## Marker light of a portal (carries the per-instance `glow`).
static func _strip_mat(kind: StringName) -> ShaderMaterial:
	var key := "strip_" + String(kind)
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = STRIP_SHADER
		m.set_shader_parameter("color", color(kind))
		_mats[key] = m
	return _mats[key]


## Sky light level (0 night .. 1 day) for every gate veil material (additive: dimmed at night).
static func update_light(level: float) -> void:
	for k: String in _mats:
		if k.begins_with("curtain_"):
			(_mats[k] as ShaderMaterial).set_shader_parameter("light", level)


static func _curtain_mat(kind: StringName, intensity: float) -> ShaderMaterial:
	var key := "curtain_%s_%.2f" % [String(kind), intensity]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = CURTAIN_SHADER
		m.set_shader_parameter("color", color(kind))
		m.set_shader_parameter("intensity", intensity)
		_mats[key] = m
	return _mats[key]


static func _glow_mat(col: Color, mode: int, strength: float) -> ShaderMaterial:
	var key := "glow_%s_%d_%.2f" % [col.to_html(), mode, strength]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = GLOW_SHADER
		m.set_shader_parameter("color", col)
		m.set_shader_parameter("mode", mode)
		m.set_shader_parameter("strength", strength)
		_mats[key] = m
	return _mats[key]


static func _plain_mat(col: Color, rough: float) -> StandardMaterial3D:
	var key := "plain_%s_%.2f" % [col.to_html(), rough]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		_mats[key] = m
	return _mats[key]


static func _metal_mat(col: Color) -> StandardMaterial3D:
	var key := "metal_%s" % col.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.metallic = 0.45
		m.roughness = 0.38
		_mats[key] = m
	return _mats[key]


static func _glow_box_mat(col: Color) -> StandardMaterial3D:
	var key := "glowbox_%s" % col.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = 0.4
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 0.3
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[key] = m
	return _mats[key]


# ------------------------------------------------------------------ Blender kit props

## Kit prop through PropLibrary when it exists and returns a real (non-placeholder) asset; else null.
static func _prop(prop_name: String) -> Node3D:
	if not _prop_checked:
		_prop_checked = true
		if ResourceLoader.exists(PROP_LIBRARY):
			var s := load(PROP_LIBRARY) as Script
			if s != null:
				for m: Dictionary in s.get_script_method_list():
					if m.get("name") == "scene":
						_prop_script = s
					elif m.get("name") == "is_placeholder":
						_prop_has_check = true
	if _prop_script == null:
		return null
	if _prop_has_check and bool(_prop_script.call("is_placeholder", prop_name)):
		return null
	var n: Variant = _prop_script.call("scene", prop_name)
	if not (n is Node3D):
		return null
	var node := n as Node3D
	if _is_placeholder(node):
		node.free()
		return null
	return node


static func _is_placeholder(n: Node) -> bool:
	if String(n.name).to_lower().contains("placeholder") or n.has_meta(&"placeholder"):
		return true
	for c in n.get_children():
		if String(c.name).to_lower().contains("placeholder") or c.has_meta(&"placeholder"):
			return true
	return false
