extends RefCounted
## Prop meshes by name (object names: docs/SYSTEM_CONTRACTS.md "Props"). Usage from any script:
##   const PropLibrary := preload("res://scripts/world/prop_library.gd")
##   PropLibrary.mesh("Tree_Oak_A"), PropLibrary.scene("Bus_Stop"), PropLibrary.aabb("Barn_Red")
## Meshes come from the Blender kits (res://assets/imported/props/*.glb, top-level object = prop) when
## the kit is imported; multi-part objects are merged into one ArrayMesh (materials kept) in the
## object's local space. Missing kits/objects fall back to procedural placeholders named
## "<Name>_placeholder", so the world is dressed now and upgrades automatically when the kits land.
## Everything is cached. Main thread only.

const MB := preload("res://scripts/world/dressing_mesh_builder.gd")
const Nature := preload("res://scripts/world/dressing_nature_meshes.gd")
const Built := preload("res://scripts/world/dressing_built_meshes.gd")
const Mats := preload("res://scripts/world/dressing_materials.gd")
const PbrLibrary := preload("res://scripts/world/pbr_library.gd")

const KIT_DIR := "res://assets/imported/props/"
## Pre-merged kit props written by tools/bake_props.gd (loaded instead of merging the kit scene at runtime).
const MERGED_DIR := "res://assets/imported/props/merged/"
const KITS := {
	"nature_kit.glb": ["Tree_Oak_A", "Tree_Oak_B", "Tree_Pine_A", "Tree_Pine_B", "Tree_Poplar", "Tree_Birch", "Tree_Palm",
		"Tree_Olive", "Tree_Dead", "Bush_A", "Bush_B", "Bush_Desert", "Cactus_A", "Cactus_B", "Rock_A", "Rock_B", "Rock_C",
		"Rock_Large", "Rock_Red", "Grass_Tuft", "Flowers_Tuft", "Reeds", "Hay_Bale", "Log_Pile"],
	"roadside_kit.glb": ["Sign_SpeedLimit", "Sign_Chevron", "Sign_Danger_Jump", "Sign_Direction", "Delineator_Post",
		"GuardRail_Post", "Lamp_Street", "Utility_Pole", "Fence_Wood", "Wall_Stone", "Hedge", "Bus_Stop", "Bench", "Mailbox",
		"Bin", "Barrier_Jersey", "Cone", "Bridge_Pier", "Tunnel_Portal", "Speed_Trap_Camera", "Checkpoint_Arch",
		"Festival_Banner", "Flag_Pole", "Fuel_Pump", "Billboard"],
	"buildings_kit.glb": ["House_Cottage_A", "House_Cottage_B", "House_Townhouse", "Farmhouse", "Barn_Red", "Silo",
		"Shed_Small", "House_Chalet", "House_Adobe", "Gas_Station", "Diner", "Church", "Harbour_Shed", "Boathouse",
		"Pier_Section", "Boat_Fishing", "Lighthouse", "Castle_Ruin_Wall", "Castle_Ruin_Tower", "Wind_Turbine_Tower",
		"Wind_Turbine_Rotor", "Water_Tower", "Festival_Stage", "Festival_Tent", "Viewpoint_Deck"],
	## Velmora (tools/blender/city/city_kit.py): signals, lamps, street furniture, hero buildings.
	"city_kit.glb": ["City_Signal_Pole", "City_Signal_Mast", "City_Signal_Head", "City_Signal_Arrow", "City_Signal_Ped",
		"City_Signal_Lens", "City_Lamp_Double", "City_Lamp_Single", "City_Lamp_Park", "City_Lantern_Wall", "City_Bollard",
		"City_Bench", "City_Bin", "City_Bus_Shelter", "City_Fountain", "City_Planter", "City_Kiosk", "City_Sign_Street",
		"City_Sign_GiveWay", "City_Sign_Stop", "City_Sign_OneWay", "City_Sign_NoLeft", "City_Sign_Roundabout",
		"City_Sign_Bus", "City_Roof_Unit_A", "City_Roof_Unit_B", "City_Roof_Tank", "City_Awning", "Hero_Crown_Tower",
		"Hero_Town_Hall", "Hero_Cathedral", "Hero_Station", "Hero_Theatre", "Hero_Galleria", "Hero_Hospital", "Hero_Arena",
		"Hero_Museum", "Hero_School", "Hero_Dealer", "Hero_Tower_Prism", "Hero_Tower_Twin", "Hero_Clock_Pavilion"],
	## Murkholm Fen (tools/blender/rally/rally_kit.py): fen trees and plants, timber, sawmill, rally furniture.
	"rally_kit.glb": ["Tree_Spruce_A", "Tree_Spruce_B", "Tree_Willow", "Tree_Alder", "Tree_Birch_Swamp", "Tree_Snag",
		"Stump_Roots", "Log_Fallen", "Reeds_Tall", "Sedge_Tuft", "Moss_Hummock", "Lily_Pads", "Fern_Clump",
		"Corduroy_Section", "Bridge_Timber_Deck", "Bridge_Timber_Rail", "Bridge_Timber_Trestle", "Boardwalk_Section",
		"Pier_Fishing", "Sawmill_Shed", "Sawmill_Wheel", "Sawmill_Flume", "Log_Stack", "Hut_Fen", "Ford_Gauge", "Stage_Sign",
		"Service_Arch", "Service_Tent", "Recovery_Truck", "Tape_Post", "Tyre_Stack", "Hay_Bale_Round", "Flag_Marker",
		"Spectator_Stand"],
}
## Low levels that ship inside a kit as top-level "<Tree>_Low" objects (pre-merged by tools/bake_props.gd like the
## kit props; PropLibrary.low() loads them).
const KIT_LODS := {"rally_kit.glb": ["Tree_Spruce_A_Low", "Tree_Spruce_B_Low", "Tree_Willow_Low", "Tree_Alder_Low",
	"Tree_Birch_Swamp_Low", "Tree_Snag_Low"]}
## Detail levels of the nature kit (tools/blender/props/nature_lod.py, objects "<Prop>_Cards" and "<Prop>_Low"),
## pre-merged by tools/bake_props.gd like the kit props. CARD_PROPS: prop -> leaf atlas of its cards.
const LOD_KIT := "nature_lod.glb"
const CARD_PROPS := {"Tree_Oak_A": "broad", "Tree_Oak_B": "broad", "Tree_Poplar": "broad", "Tree_Birch": "broad",
	"Tree_Olive": "broad", "Tree_Pine_A": "needle", "Tree_Pine_B": "needle", "Bush_A": "broad", "Bush_B": "broad"}
const LOW_PROPS := ["Tree_Oak_A", "Tree_Oak_B", "Tree_Poplar", "Tree_Birch", "Tree_Olive", "Tree_Pine_A", "Tree_Pine_B",
	"Tree_Palm", "Tree_Dead", "Tree_Spruce_A", "Tree_Spruce_B", "Tree_Willow", "Tree_Alder", "Tree_Birch_Swamp", "Tree_Snag"]
## How far leaf-shell normals lean towards "away from the crown centre" (foliage.gdshader crown.w).
const CROWN_PUFF := 0.72
## Kit materials whose name contains one of these are treated as foliage (wind + tint).
const LEAF_WORDS := ["leaf", "leaves", "foliage", "needle", "frond", "canopy", "crown", "hedge", "bush", "grass", "reed", "flower", "petal"]

static var _meshes: Dictionary = {}
static var _placeholder: Dictionary = {}
static var _aabbs: Dictionary = {}
static var _far: Dictionary = {}
static var _leaf: Dictionary = {}
static var _kit_scenes: Dictionary = {}
static var _kit_meshes: Dictionary = {}
static var _shapes: Dictionary = {}     # kit path -> {prop name: merged Mesh}
static var _lod: Dictionary = {}
static var _warned: Dictionary = {}


## Mesh for a prop name (kit object or placeholder). Never null.
static func mesh(name: String) -> Mesh:
	var m: Mesh = _meshes.get(name)
	if m != null:
		return m
	m = _from_kit(name)
	_placeholder[name] = m == null
	if m == null:
		m = _make_placeholder(name)
	_meshes[name] = m
	_aabbs[name] = m.get_aabb()
	return m


## Local-space bounds of the prop (origin at the base centre).
## Concave collision shape of the prop: pre-baked by tools/bake_props.gd when available (building it from the
## mesh needs a GPU readback), otherwise created once and cached.
static func trimesh(name: String) -> Shape3D:
	var s: Shape3D = _shapes.get(name)
	if s != null:
		return s
	var sp := MERGED_DIR + name + "_col.res"
	var mp := MERGED_DIR + name + ".res"
	if not is_placeholder(name) and ResourceLoader.exists(sp) and FileAccess.get_modified_time(sp) >= FileAccess.get_modified_time(mp):
		s = load(sp) as Shape3D
	if s == null:
		s = mesh(name).create_trimesh_shape()
	_shapes[name] = s
	return s


static func aabb(name: String) -> AABB:
	if not _aabbs.has(name):
		mesh(name)
	return _aabbs[name]


static func is_placeholder(name: String) -> bool:
	if not _placeholder.has(name):
		mesh(name)
	return _placeholder[name]


## A new Node3D for the prop: the kit object (with its full hierarchy) or a placeholder MeshInstance3D.
static func scene(name: String) -> Node3D:
	var ps := _kit_scene(_kit_of(name))
	if ps != null:
		var root := ps.instantiate()
		var obj := root.find_child(name, false, false) as Node3D
		if obj != null:
			root.remove_child(obj)
			_clear_owner(obj)
			root.free()
			obj.transform = Transform3D.IDENTITY
			return obj
		root.free()
	var n := Node3D.new()
	n.name = name
	var mi := MeshInstance3D.new()
	mi.name = name + "_placeholder"
	mi.mesh = mesh(name)
	n.add_child(mi)
	return n


## Low-poly far-distance tree family mesh (see dressing_nature_meshes.gd Far enum), unit sized.
static func far_mesh(family: int) -> Mesh:
	var m: Mesh = _far.get(family)
	if m == null:
		var b: MB = Nature.make_far(family)
		m = b.to_mesh(Mats.foliage(), "Far_%d_placeholder" % family) if b != null else ArrayMesh.new()
		_far[family] = m
	return m


## Linear foliage colour of a vegetation prop (for far tints).
static func leaf_color(name: String) -> Color:
	if _leaf.has(name):
		return _leaf[name]
	mesh(name)
	if not _leaf.has(name):
		var sp: Dictionary = Nature.SPECIES.get(name, {})
		_leaf[name] = MB.lin(sp.get("leaf", Color(0.3, 0.45, 0.18)))
	return _leaf[name]


## Leaf cards drawn over a vegetation prop close to the camera (same origin as the prop); null when it has none.
static func cards(name: String) -> Mesh:
	if not CARD_PROPS.has(name):
		return null
	var key := name + "_Cards"
	if not _lod.has(key):
		var m := _lod_mesh(key)
		if m != null and not is_placeholder(name):
			var mat := Mats.cards(CARD_PROPS[name], leaf_color(name))
			for i in m.get_surface_count():
				m.surface_set_material(i, mat)
		else:
			m = null
		_lod[key] = m
	return _lod[key]


## The prop reduced to a fraction of its triangles for the middle distance; null when it has none.
static func low(name: String) -> Mesh:
	if not (name in LOW_PROPS):
		return null
	var key := name + "_Low"
	if not _lod.has(key):
		var m := _lod_mesh(key)
		if m != null and not is_placeholder(name):
			_adapt_foliage(name, m)
		else:
			m = null
		_lod[key] = m
	return _lod[key]


## Shadow caster of the near level of a tree: a copy of `<name>_Low` with its own materials, so it can carry the
## near level's `lod_range` while the low level keeps its own. Null when the prop has no low level.
static func shadow_proxy(name: String) -> Mesh:
	var key := name + "_Shadow"
	if not _lod.has(key):
		var src := low(name) as ArrayMesh
		var m: ArrayMesh = null
		if src != null:
			m = src.duplicate() as ArrayMesh
			for i in m.get_surface_count():
				var mat := m.surface_get_material(i) as ShaderMaterial
				if mat != null:
					m.surface_set_material(i, Mats.own_copy(mat))
		_lod[key] = m
	return _lod[key]


## Object names of the detail-level kit.
static func lod_names() -> PackedStringArray:
	var out := PackedStringArray()
	for n: String in CARD_PROPS:
		out.append(n + "_Cards")
	var kit_lods: Array = []
	for k: String in KIT_LODS:
		kit_lods.append_array(KIT_LODS[k])
	for n: String in LOW_PROPS:
		if not (n + "_Low") in kit_lods:
			out.append(n + "_Low")
	return out


static func _lod_mesh(key: String) -> Mesh:
	var mp := MERGED_DIR + key + ".res"
	return load(mp) as Mesh if ResourceLoader.exists(mp) else null


static func names() -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in KITS:
		out.append_array(PackedStringArray(KITS[k]))
	return out


# ------------------------------------------------------------------ kits

static func _kit_of(name: String) -> String:
	for k: String in KITS:
		if name in KITS[k]:
			return KIT_DIR + k
	return ""


static func _kit_scene(path: String) -> PackedScene:
	if path == "":
		return null
	if _kit_scenes.has(path):
		return _kit_scenes[path]
	var ps: PackedScene = null
	if ResourceLoader.exists(path):
		ps = load(path) as PackedScene
	_kit_scenes[path] = ps
	return ps


static func _from_kit(name: String) -> Mesh:
	var path := _kit_of(name)
	if path == "":
		return null
	if not _kit_meshes.has(path):
		_kit_meshes[path] = _extract_kit(path)
	var m: Mesh = (_kit_meshes[path] as Dictionary).get(name)
	if m == null:
		if not _warned.has(name):
			_warned[name] = true
			push_warning("PropLibrary: '%s' missing from its kit, using placeholder" % name)
		return null
	if Nature.material_kind(name) == "foliage" and Nature.handles(name):
		_adapt_foliage(name, m)
	elif name == "Grass_Tuft":
		for i in m.get_surface_count():
			m.surface_set_material(i, Mats.grass())
	_adapt_surfaces(m)
	return m


## Kit surfaces that get a shader material: stone (NK_Rock, NK_Sandstone_*: rock.gdshader), retroreflective
## sign faces and reflectors (retro_sign.gdshader), building walls / roofs (building_facade.gdshader, see
## dressing_materials.FACADE_SETS) and window glass (window_glass.gdshader). Names and anchors are unchanged.
static func _adapt_surfaces(m: Mesh) -> void:
	var am := m as ArrayMesh
	if am == null:
		return
	for i in am.get_surface_count():
		var src := am.surface_get_material(i)
		var mn := src.resource_name if src != null else ""
		if mn.begins_with("NK_Rock"):
			am.surface_set_material(i, Mats.rock_from(src, "rock"))
		elif mn.begins_with("NK_Sandstone"):
			am.surface_set_material(i, Mats.rock_from(src, "sandstone"))
		elif mn.begins_with("RK_Reflector"):
			am.surface_set_material(i, Mats.retro_from(src, 3.0))
		elif mn.begins_with("RK_Sign") and not mn.begins_with("RK_SignBack"):
			am.surface_set_material(i, Mats.retro_from(src, 0.8))
		elif mn == "Window" or mn.begins_with("Window."):
			am.surface_set_material(i, Mats.glass_from(src))
		elif mn.begins_with("BK_"):
			var set_name := Mats.facade_set(mn)
			if set_name != "":
				am.surface_set_material(i, Mats.facade_from(src, set_name))


## Instantiates a kit once and merges every contract prop in it (instantiating a whole kit per prop made a
## large kit cost seconds at startup).
static func _extract_kit(path: String) -> Dictionary:
	var out := {}
	# Fast path: pre-merged meshes, if they are at least as new as the kit export.
	var kit_time := FileAccess.get_modified_time(path)
	var all_merged := true
	for k: String in KITS:
		if KIT_DIR + k != path:
			continue
		for n: String in KITS[k]:
			var mp := MERGED_DIR + n + ".res"
			if ResourceLoader.exists(mp) and FileAccess.get_modified_time(mp) >= kit_time:
				out[n] = load(mp) as Mesh
			else:
				all_merged = false
	if all_merged and not out.is_empty():
		return out
	out.clear()
	var ps := _kit_scene(path)
	if ps == null:
		return out
	var root := ps.instantiate()
	for k: String in KITS:
		if KIT_DIR + k != path:
			continue
		for n: String in KITS[k]:
			var obj := root.find_child(n, false, false) as Node3D
			if obj != null:
				out[n] = _merge(obj)
	root.free()
	return out


static func _merge(obj: Node3D) -> Mesh:
	var parts: Array[ImporterMesh] = []
	var xforms: Array[Transform3D] = []
	_collect(obj, Transform3D.IDENTITY, parts, xforms)
	if parts.is_empty():
		return null
	var merged: ImporterMesh = parts[0]
	if parts.size() > 1 or not xforms[0].is_equal_approx(Transform3D.IDENTITY):
		merged = ImporterMesh.merge_importer_meshes(parts, xforms, true)
	if merged == null:
		return null
	var am := merged.get_mesh()
	am.resource_name = obj.name
	return am


static func _collect(n: Node, xf: Transform3D, parts: Array[ImporterMesh], xforms: Array[Transform3D]) -> void:
	var mi := n as MeshInstance3D
	if mi != null and mi.mesh != null:
		var im := ImporterMesh.from_mesh(mi.mesh)
		if im != null:
			for i in im.get_surface_count():
				var ov: Material = mi.get_surface_override_material(i) if i < mi.get_surface_override_material_count() else null
				if mi.material_override != null:
					ov = mi.material_override
				if ov != null:
					im.set_surface_material(i, ov)
			parts.append(im)
			xforms.append(xf)
	for c in n.get_children():
		var c3 := c as Node3D
		_collect(c, xf * c3.transform if c3 != null else xf, parts, xforms)


## Whether a kit material of a vegetation prop is foliage (wind flutter, tint, soft crown shading) or wood.
static func is_leaf_material(name: String, mat_name: String) -> bool:
	for w: String in LEAF_WORDS:
		if mat_name.contains(w):
			return true
	return not name.begins_with("Tree_") and not mat_name.contains("bark") and not mat_name.contains("trunk") and not mat_name.contains("wood")


static func _adapt_foliage(name: String, m: Mesh) -> void:
	var am := m as ArrayMesh
	if am == null:
		return
	var sum := Color(0, 0, 0, 0)
	for i in am.get_surface_count():
		var src := am.surface_get_material(i)
		var mat_name := (src.resource_name if src != null else "").to_lower()
		var leaf := is_leaf_material(name, mat_name)
		var fm := Mats.foliage_from(src, leaf)
		am.surface_set_material(i, fm)
		if leaf and am.has_meta(&"crown"):
			fm.set_shader_parameter("crown", am.get_meta(&"crown"))
			fm.set_shader_parameter("crown_ky", am.get_meta(&"crown_ky", 1.0))
		elif not leaf and mat_name.contains("bark"):
			var bark := "bark_birch" if mat_name.contains("birch") else ("bark_pine" if mat_name.contains("pine") or mat_name.contains("palm") or mat_name.contains("spruce") else "bark_oak")
			var mean := PbrLibrary.mean(bark)
			fm.set_shader_parameter("detail_tex", PbrLibrary.albedo(bark))
			# kit UVs are box-projected at 2 m per unit (tools/blender/props/nature_kit.py finish())
			fm.set_shader_parameter("detail_set", Vector4(mean.x, mean.y, mean.z, 2.0 / PbrLibrary.tile_m(bark)))
		var bm := src as BaseMaterial3D
		if leaf and bm != null:
			var c := bm.albedo_color.srgb_to_linear()
			sum += Color(c.r, c.g, c.b, 1.0)
	if sum.a > 0.0:
		_leaf[name] = Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a)


static func _clear_owner(n: Node) -> void:
	n.owner = null
	for c in n.get_children():
		_clear_owner(c)


# ------------------------------------------------------------------ placeholders

static func _make_placeholder(name: String) -> Mesh:
	var b: MB = null
	var mat: Material = Mats.solid()
	if Nature.handles(name):
		b = Nature.make(name)
		match Nature.material_kind(name):
			"foliage":
				mat = Mats.foliage()
			"grass":
				mat = Mats.grass()
	elif Built.handles(name):
		b = Built.make(name)
	if b == null:
		if not _warned.has(name):
			_warned[name] = true
			push_warning("PropLibrary: unknown prop '%s', using a crate placeholder" % name)
		b = MB.new()
		b.block(Vector3.ZERO, Vector3(1, 1, 1), Color(0.6, 0.5, 0.35, MB.MATTE))
	return b.to_mesh(mat, name + "_placeholder")
