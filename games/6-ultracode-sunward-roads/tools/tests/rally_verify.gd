extends Node
## Murkholm Fen (rally zone) checks:
##   Godot_console.exe --path . res://tools/tests/rally_verify.tscn -- --part=<part>
## Parts: world (zone layout, lengths, the world outside the zone unchanged against qa_output/rally/world_before),
## water, surfaces, stages, rivals, perf, shots. See docs/RALLY_REPORT.md.
## Prints "[rally] PASS|FAIL ..." and "failures: N" (exit code 1 on failure).

const RL := preload("res://scripts/rally/rally_layout.gd")
const RG := preload("res://scripts/rally/rally_gen.gd")
const BEFORE := "res://qa_output/rally/world_before/"

var fails := 0
var part := "world"
var main: Node


func _arg(key: String, default: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
	return default


func log_line(s: String) -> void:
	print("[rally] ", s)


func check(ok: bool, what: String) -> void:
	log_line(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	part = _arg("part", "world")
	_run.call_deferred()


func _run() -> void:
	match part:
		"world":
			_part_world()
			_part_dressing()
		_:
			var script: GDScript = load("res://tools/tests/rally_verify_game.gd")
			var t: Node = script.new()
			add_child(t)
			fails += await t.run(self, part)
	log_line("failures: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------ world

func _heights(path: String) -> PackedFloat32Array:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var n := f.get_32()
	var buf := f.get_buffer(n * n * 2)
	f.close()
	var out := PackedFloat32Array()
	out.resize(n * n)
	for i in n * n:
		out[i] = buf.decode_u16(i * 2) * 0.01 - 100.0
	return out


func _png_bytes(path: String) -> PackedByteArray:
	var img := Image.new()
	img.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
	img.convert(Image.FORMAT_L8)
	return img.get_data()


func _roads(path: String) -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var out := {}
	for r: Dictionary in d["roads"]:
		out[r["id"]] = r
	out["#junctions"] = d.get("junctions", [])
	return out


func _part_world() -> void:
	var wd := WorldData.new()
	if not wd.load_all():
		check(false, "world data loads")
		return
	var rg: RG = wd.gen.rally
	var poly := RL.zone_outline()
	# --- layout and lengths
	var total := 0.0
	var rally_pts: Array = []    # [Vector2] samples of the rally roads (to tell their carve apart)
	for r: RoadNetwork.Road in wd.network.roads:
		if WorldLayout.is_rally(r.cls):
			total += r.length
			for k in r.count():
				rally_pts.append(Vector2(r.pos[k].x, r.pos[k].z))
	check(total >= 8000.0, "rally roads %.2f km (>= 8 km)" % (total / 1000.0))
	var stages: Array = wd.meta["rally"]["stages"]
	check(stages.size() == 3, "%d stages" % stages.size())
	for st: Dictionary in stages:
		var l: float = st["length"]
		check(l >= 2000.0 and l <= 3500.0, "stage %s %.0f m (2..3.5 km)" % [st["name"], l])
	var kinds := {}
	for f: Dictionary in wd.meta["rally"]["features"]:
		kinds[f["kind"]] = int(kinds.get(f["kind"], 0)) + 1
	log_line("features %s" % str(kinds))
	check(int(kinds.get("ford", 0)) >= 4, "fords >= 4")
	check(int(kinds.get("bridge", 0)) >= 2, "timber bridges >= 2")
	check(int(kinds.get("jump", 0)) >= 3, "jumps >= 3")
	check(int(kinds.get("mud", 0)) >= 3, "mud baths >= 3")
	check(int(kinds.get("corduroy", 0)) >= 2, "corduroy runs >= 2")
	check(rg.streams.size() >= 2, "%d streams" % rg.streams.size())
	check(rg.ponds.size() >= 3, "%d pools" % rg.ponds.size())
	# Entries: the expressway, the ring and forest_track each meet a rally road.
	var parents := {}
	var after_roads := _roads("res://data/world/roads.json")
	for jn2: Dictionary in after_roads["#junctions"]:
		if str(jn2["child"]).begins_with("mire_"):
			parents[jn2["parent"]] = true
	for need: String in ["expressway", "ring", "forest_track"]:
		check(parents.has(need), "an entry from %s" % need)
	# --- the world outside the zone is unchanged
	if not FileAccess.file_exists(BEFORE + "heights.bin"):
		check(false, "baseline %s present" % BEFORE)
		return
	var hb := _heights(BEFORE + "heights.bin")
	var ha := wd.heights
	var n := wd.n
	var changed_out := 0
	var max_out := 0.0
	var worst := Vector2.ZERO
	var changed_in := 0
	var near_entry := 0
	var grid := {}
	for p: Vector2 in rally_pts:
		grid[Vector2i(floori(p.x / 32.0), floori(p.y / 32.0))] = true
	for j in n:
		for i in n:
			var k := j * n + i
			var d := absf(ha[k] - hb[k])
			if d < 0.011:
				continue
			var x := -wd.half + i * wd.cell
			var z := -wd.half + j * wd.cell
			var p2 := Vector2(x, z)
			if Geometry2D.is_point_in_polygon(p2, poly) or RG.polygon_distance(p2, poly) < RL.BAND:
				changed_in += 1
				continue
			# The entry roads carve their own corridor where they leave the zone to meet the main roads.
			var gi := Vector2i(floori(x / 32.0), floori(z / 32.0))
			var near := false
			for dj in range(-1, 2):
				for di in range(-1, 2):
					if grid.has(gi + Vector2i(di, dj)):
						near = true
			if near:
				var md := INF
				for q: Vector2 in rally_pts:
					if absf(q.x - x) < 40.0 and absf(q.y - z) < 40.0:
						md = minf(md, q.distance_to(p2))
				if md < 30.0:
					near_entry += 1
					continue
			changed_out += 1
			if d > max_out:
				max_out = d
				worst = p2
	log_line("height cells changed: %d in the zone, %d at the entry corridors, %d elsewhere (max %.3f m at %.0f, %.0f)" %
		[changed_in, near_entry, changed_out, max_out, worst.x, worst.y])
	check(changed_out == 0, "heights outside the zone and its entries identical")
	check(near_entry < 1500, "entry corridor carve small (%d cells)" % near_entry)
	# Surface and road distance maps: identical outside the zone box (4 m maps).
	for mp: String in ["surface.png", "road_dist.png"]:
		var a := _png_bytes("res://data/world/" + mp)
		var b := _png_bytes(BEFORE + mp)
		var mn := int(sqrt(float(a.size())))
		var diff := 0
		var diff_in := 0
		for j2 in mn:
			for i2 in mn:
				var k2 := j2 * mn + i2
				if a[k2] == b[k2]:
					continue
				var p3 := Vector2(-wd.half + i2 * 4.0, -wd.half + j2 * 4.0)
				if RG.polygon_distance(p3, poly) < RL.BAND + 12.0 or Geometry2D.is_point_in_polygon(p3, poly):
					diff_in += 1
					continue
				var md2 := INF
				for q2: Vector2 in rally_pts:
					if absf(q2.x - p3.x) < 60.0 and absf(q2.y - p3.y) < 60.0:
						md2 = minf(md2, q2.distance_to(p3))
				if md2 < 50.0:
					diff_in += 1
					continue
				diff += 1
		log_line("%s: %d px changed in the zone / at its entries, %d elsewhere" % [mp, diff_in, diff])
		check(diff == 0, "%s outside the zone identical" % mp)
	# Roads: every non-rally road keeps its samples and flags; banks may only change at the new junctions.
	var before_roads := _roads(BEFORE + "roads.json")
	var road_diff := 0
	var bank_diff := 0
	for id: String in before_roads:
		if id == "#junctions":
			continue
		var rb: Dictionary = before_roads[id]
		var ra: Dictionary = after_roads.get(id, {})
		if ra.is_empty():
			check(false, "road %s still there" % id)
			continue
		if ra["pos"] != rb["pos"] or ra["flags"] != rb["flags"]:
			road_diff += 1
			log_line("road %s samples or flags changed" % id)
		if ra["bank"] != rb["bank"]:
			var cnt := 0
			var ba: Array = ra["bank"]
			var bb: Array = rb["bank"]
			for k3 in mini(ba.size(), bb.size()):
				if absf(float(ba[k3]) - float(bb[k3])) > 0.0001:
					cnt += 1
			bank_diff += cnt
			log_line("road %s: %d bank samples changed (junction zeroing)" % [id, cnt])
	check(road_diff == 0, "existing roads unchanged (samples, flags)")
	check(bank_diff <= 120, "bank changes only at the rally junctions (%d samples)" % bank_diff)
	var jb: Array = before_roads["#junctions"]
	var ja: Array = after_roads["#junctions"]
	var same := 0
	for jn3: Dictionary in jb:
		if ja.has(jn3):
			same += 1
	check(same == jb.size(), "old junctions kept (%d/%d)" % [same, jb.size()])
	# Events outside the zone: compared by tools in the "stages" part (events are rebuilt by make_events).


# ------------------------------------------------------------------ dressing

## Every dressing chunk that touches the zone box is built with and without the fen planting: outside the zone
## outline the props, trunk colliders and hulls must be identical; inside, the fen species must be there.
func _part_dressing() -> void:
	var Rules: GDScript = load("res://scripts/world/dressing_rules.gd")
	var Fen: GDScript = load("res://scripts/rally/fen_dressing.gd")
	var wd := WorldData.new()
	wd.load_all()
	var ctx: Object = Rules.make_ctx(wd, null, 1.0)
	var fen: Object = ctx.get("fen")
	var off: Object = Fen.FenCtx.new()
	var poly := RL.zone_outline()
	var box: Rect2 = wd.rally_box
	var k0 := Vector2i(floori((box.position.x + 2048.0) / 128.0), floori((box.position.y + 2048.0) / 128.0))
	var k1 := Vector2i(floori((box.end.x + 2048.0) / 128.0), floori((box.end.y + 2048.0) / 128.0))
	var diff := 0
	var fen_trees := {}
	var plants := 0
	var chunks := 0
	var t0 := Time.get_ticks_msec()
	for kj in range(k0.y, k1.y + 1):
		for ki in range(k0.x, k1.x + 1):
			var key := Vector2i(ki, kj)
			var org := Vector3(-2048.0 + ki * 128.0, 0.0, -2048.0 + kj * 128.0)
			ctx.set("fen", fen)
			var a: Dictionary = Rules.build_chunk(ctx, key)
			ctx.set("fen", off)
			var b: Dictionary = Rules.build_chunk(ctx, key)
			chunks += 1
			var outside := func(buf: PackedFloat32Array, st: int, xo: int, zo: int, rel: bool) -> Array:
				var res: Array = []
				for i in range(0, buf.size(), st):
					var p := Vector2(buf[i + xo] + (org.x if rel else 0.0), buf[i + zo] + (org.z if rel else 0.0))
					if not Geometry2D.is_point_in_polygon(p, poly):
						res.append(buf.slice(i, i + st))
				return res
			var ga: Dictionary = a["groups"]
			var gb: Dictionary = b["groups"]
			for gk: String in ga:
				if gk.contains("Spruce") or gk.contains("Willow") or gk.contains("Alder") or gk.contains("Birch_Swamp") or gk.contains("Snag"):
					if gk.begins_with("tree|"):
						fen_trees[gk] = int(fen_trees.get(gk, 0)) + (ga[gk] as PackedFloat32Array).size() / 16
				elif gk.begins_with("fen") or gk.ends_with("Reeds_Tall"):
					plants += (ga[gk] as PackedFloat32Array).size() / 16
			for gk2: String in gb:
				var oa: Array = outside.call(ga.get(gk2, PackedFloat32Array()), 16, 3, 11, true)
				var ob: Array = outside.call(gb[gk2], 16, 3, 11, true)
				if oa != ob:
					diff += 1
					log_line("  chunk %s group %s differs outside the zone (%d vs %d)" % [str(key), gk2, oa.size(), ob.size()])
			if outside.call(a["colliders"], 6, 0, 2, false) != outside.call(b["colliders"], 6, 0, 2, false):
				diff += 1
				log_line("  chunk %s trunk colliders differ outside the zone" % str(key))
			if outside.call(a["hulls"], 13, 0, 2, false) != outside.call(b["hulls"], 13, 0, 2, false):
				diff += 1
				log_line("  chunk %s rock hulls differ outside the zone" % str(key))
	var total := 0
	for k: String in fen_trees:
		total += int(fen_trees[k])
	log_line("dressing: %d chunks in %d ms, fen trees %s, fen plants %d" % [chunks, Time.get_ticks_msec() - t0, str(fen_trees), plants])
	check(diff == 0, "dressing outside the zone identical (%d chunks)" % chunks)
	check(fen_trees.size() >= 6 and total >= 8000, "dense fen forest: %d trees of %d species" % [total, fen_trees.size()])
	check(plants >= 10000, "fen undergrowth: %d plants" % plants)
