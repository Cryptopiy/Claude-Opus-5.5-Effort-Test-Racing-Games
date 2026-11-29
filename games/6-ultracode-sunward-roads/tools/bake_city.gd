extends SceneTree
## Bakes Velmora's buildings (run after tools/bake_world.gd and tools/bake_props.tscn):
##   Godot_console.exe --headless --path <project> --script res://tools/bake_city.gd [-- plan_only]
## Writes data/city/city.json (the plan, scripts/city/city_plan.gd), data/city/city_plan.png (occupancy debug
## image) and the merged chunk meshes assets/imported/city/merged/*.res (scripts/city/city_mesher.gd).

const Plan := preload("res://scripts/city/city_plan.gd")
const Mesher := preload("res://scripts/city/city_mesher.gd")
const OUT := "res://data/city/city.json"
const PNG := "res://data/city/city_plan.png"
const MERGED := "res://assets/imported/city/merged/"


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var wd := WorldData.new()
	if not wd.load_all():
		push_error("bake_city: world data missing - run tools/bake_world.gd first")
		quit(1)
		return
	var plan := Plan.new()
	plan.build(wd)
	for line in plan.log_lines:
		print("[city] ", line)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	var data := plan.to_dict()
	var img := plan.debug_image()
	if not OS.get_cmdline_user_args().has("plan_only"):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MERGED))
		var mesher := Mesher.new()
		data["chunks"] = mesher.bake(plan, MERGED)
		for line in mesher.log_lines:
			print("[city] ", line)
	_draw_buildings(plan, img)
	img.save_png(PNG)
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	if f == null:
		push_error("bake_city: cannot write " + OUT)
		quit(1)
		return
	f.store_string(JSON.stringify(data, "", false))
	f.close()
	print("[city] wrote %s in %.1f s" % [ProjectSettings.globalize_path(OUT), (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)


## Outlines buildings (white), heroes (red) and houses (yellow) on the occupancy image.
func _draw_buildings(plan: Plan, img: Image) -> void:
	var sets := [[plan.buildings, Color(1, 1, 1)], [plan.houses, Color(1, 0.9, 0.2)], [plan.heroes, Color(1, 0.1, 0.1)]]
	for st: Array in sets:
		for b: Dictionary in st[0]:
			var c := Vector2(float(b["p"][0]), float(b["p"][2]))
			var yaw := float(b["yaw"])
			var t := Vector2(cos(yaw), -sin(yaw))
			var n := Vector2(-t.y, t.x)
			var w := float(b["w"])
			var d := float(b["d"])
			var col: Color = st[1]
			if b.get("tower", false):
				col = Color(0.2, 0.9, 1.0)
			var steps := int((w + d) * 2.0)
			for k in steps:
				var u := float(k) / steps
				var pts := [c + t * (u - 0.5) * w + n * d * 0.5, c + t * (u - 0.5) * w - n * d * 0.5,
					c + n * (u - 0.5) * d + t * w * 0.5, c + n * (u - 0.5) * d - t * w * 0.5]
				for q: Vector2 in pts:
					var px := int((q.x - plan.ox) / plan.CELL)
					var py := int((q.y - plan.oz) / plan.CELL)
					if px >= 0 and py >= 0 and px < plan.gw and py < plan.gh:
						img.set_pixel(px, py, col)
