# Sunward Roads — system contracts (for parallel implementers)

Godot 4.7.2, GDScript with static typing, Jolt physics @120 Hz with physics interpolation, Forward+.
Project root = the folder containing `project.godot`. Read `docs/ASSET_CONVENTIONS.md` too.

## Input: keyboard + mouse only
The user decided against gamepad support: do not add gamepad bindings, gamepad prompts or stick/trigger handling.
Menus must be fully usable with keyboard (arrows/Enter/Esc/Tab, `ui_*` actions) and mouse.

## Golden rules for every implementer
1. **Own only your files** (listed per system below). Never edit files owned by others or the core files
   (`scripts/core/*`, `scripts/main/*`, `scripts/vehicle/car_controller.gd|car_data.gd|car_factory.gd|car_visuals.gd|car_input.gd|tuning.gd`,
   `scripts/world/*` except those assigned to you, `scripts/camera/*`, `project.godot`, `tools/setup_project.gd`).
   If you need a core change, describe it precisely in your final report ("CORE CHANGE REQUEST") and work around it.
2. **No new `class_name`** declarations (the global class cache is only refreshed by the integrator). Reference your own
   scripts with `const Foo := preload("res://scripts/.../foo.gd")`. Existing global classes you may use:
   `CarController, CarData, CarFactory, CarVisuals, CarInput, CameraRig, SurfaceData, Surfaces, Tuning, UpgradeData,
   World, WorldData, WorldGen, WorldLayout, RoadNetwork, RoadBuilder, TerrainStreamer, MapRenderer, RoadFollower, QaDirector, TestTrack`.
3. **Never run the Godot editor or `--import`.** You may run:
   - compile check: `"W:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path . res://tools/check_scripts.tscn`
     (prints `CHECK_OK n`; any `SCRIPT ERROR` lines are real errors),
   - the game with QA automation (see `scripts/main/qa_director.gd`), e.g.
     `... --path . -- --qa=shots --targets="Sunward Festival" --views=0 --shot-dir=res://qa_output/<yourname>`
     `... --path . -- --qa=drive --road=ring --speed=100 --minutes=1`
     Always wrap runs in `timeout <seconds>`; a script error in a `--script` tool hangs Godot forever.
   - your own test scenes under `tools/tests/<yourname>_*.tscn|gd`.
   Write screenshots/logs only under `qa_output/<yourname>/` (git-ignored). Look at your screenshots (Read the PNG).
4. Other agents run Godot at the same time: keep test runs short (≤ 3 min), close what you start, never kill processes you did not start.
5. Do not use the Blender MCP or any external asset; everything is procedural / project-owned. Placeholder meshes are allowed
   only behind an asset lookup that switches to the Blender `.glb` automatically when it exists (see Props below), and must be
   clearly named `*_placeholder`.
6. Performance: no per-node `_process` spam for many objects (use managers), pool nodes, cap particle counts and lights.
7. Typed GDScript; small focused scripts; comments sparse and useful. Untyped `for x in [..]` over literal arrays breaks
   type inference — type the loop variable (`for x: float in [...]`).

## Scene structure (built by `scripts/main/main.gd`)
```
Main (Node3D, main.gd)            Game.main
├─ CameraRig (CameraRig)          Game.camera_rig     .camera: Camera3D, .mode, .active, .set_mode(), .add_trauma()
├─ CarInput (CarInput)            player input -> car; .enabled
├─ World (World)                  Game.world          see below
├─ Environment                    Game.env            res://scripts/env/environment_controller.gd (optional, loaded by path)
├─ Dressing / Settlements         res://scripts/world/dressing.gd, settlements.gd (optional)
├─ Traffic                        Game.traffic        res://scripts/traffic/traffic_manager.gd (optional)
├─ Activities                     Game.activities     res://scripts/activities/activity_manager.gd (optional)
├─ UI (CanvasLayer)               Game.hud            res://scripts/ui/ui_root.gd (optional)
├─ AmbientAudio                   res://scripts/audio/ambient_audio.gd (optional)
└─ PlayerCar (CarController)      Game.player_car; children added by main: Visual (CarVisuals),
                                  CarAudio (res://scripts/audio/car_audio.gd), CarEffects (res://scripts/vehicle/car_effects.gd)
```
Optional systems are instantiated with `load(path).new()`; they must work when added with `add_child` and no exported setup.
`Game.player_car` changes when the player switches car: listen to `Game.car_spawned(car)`.

## Game autoload (`scripts/core/game.gd`) — the API for menus/console/activities
Signals: `car_spawned(car)`, `notification(title, body, kind)`, `region_changed(name)`, `weather_changed(id)`,
`paint_changed()`, `stats_changed()`, `activity_update(info: Dictionary)`, `activity_finished(id, result)`,
`ui_overlay_changed(open)`, `waypoint_changed(pos)`.
Car: `get_car_catalog() -> Array[CarData]`, `find_car_index(key)`, `spawn_car(index, keep_transform)`, `respawn()`,
`flip_reset()`, `repair()`, `current_car_data()`, `effective_car_data(index)`.
World: `teleport(name) -> bool`, `get_teleport_targets() -> Array[{name, kind, position, forward, region}]`,
`set_time_of_day(h)`, `get_time_of_day()`, `set_time_scale(s)`, `set_weather(id, instant) -> bool`, `get_weather()`,
`get_weather_ids()`, `set_traffic_density(v)`, `get_traffic_density()`, `set_waypoint(pos)`, `clear_waypoint()`, `waypoint`.
Assists: `set_assist(name, on)`, `get_assists()`, `apply_assists_to(car)` — names: tcs, stm, abs, steering, auto, line.
Customisation: `get_paint(car_id) -> {color, finish(0 gloss,1 matte,2 metallic), stripes(0..5), stripe_color, rim_color}`,
`set_paint(color, finish, stripes, stripe_color)`, `set_rim_color(color)`, `PAINT_COLORS`, `get_upgrades(car_id)` (slot -> level 0..3),
`get_tuning(car_id)` (key -> value, see `Tuning.TUNE_SPEC`). After changing upgrades/tuning call `Game.spawn_car(Game.current_car_index, true)`
to rebuild the car with the new effective data.
Misc: `notify(title, body, kind)`, `record_personal_best(key, value, higher_is_better) -> bool`, `personal_bests`, `credits`,
`push_overlay(open)` (call with true when a menu opens, false when it closes; player input is disabled while >0), `is_overlay_open()`,
`photo_mode`. Settings autoload: `Settings.get_value(key)`, `Settings.set_value(key, v)`, keys in `scripts/core/settings.gd`.
SaveGame autoload: `save_now()`, `load_now()`, `has_save()`.

## Activity HUD contract
Activities call `Game.activity_update.emit(info)` every frame while active, with
`info = {"id": String, "title": String, "kind": StringName (&"speed_trap", &"speed_zone", &"drift", &"jump", &"race", &"time_trial", &"collectible"),
"primary": String (big text, e.g. "187 km/h" / "01:23.45" / "12,340 pts"), "secondary": String, "progress": float 0..1 (or -1)}`.
When finished: `Game.activity_finished.emit(id, {"title", "score_text", "personal_best": bool, "medal": String})` plus `Game.notify(...)`.
The HUD shows an activity panel while updates arrive (hide 1.5 s after the last update) and a result banner on finish.
Map markers: the activity manager implements `get_map_markers() -> Array[{name, kind, position: Vector3}]`.

## CarController (read-only for most systems)
Inputs: `in_throttle, in_brake, in_steer (-1..1, + = right), in_handbrake, in_shift_up, in_shift_down`.
State: `data: CarData`, `speed_ms`, `forward_speed`, `get_speed_kmh()`, `rpm`, `gear` (-1 reverse, 1..n), `shifting`, `engine_load`,
`throttle_applied`, `limiter_hit`, `tcs_active, abs_active, stm_active`, `body_slip_deg`, `lateral_g`, `longitudinal_g`,
`wheels_on_ground`, `air_time`, `damage`, `headlights_on`, `is_player`, `max_skid()`, `dominant_surface()`.
`wheels: Array[CarController.Wheel]` each with `id ("FL"..), front, left, contact, point (world), normal, load, surface (SurfaceData),
skid (0..1), slip_long, slip_angle, omega, length, prev_length, radius, width, node (visual pivot Node3D)`.
Signals: `gear_changed(gear)`, `impact(strength, world_position)`.
Statics: `CarController.wetness` (0..1, set by weather), `CarController.terrain_surface_lookup`.
Visual: `car.get_node("Visual") as CarVisuals` → `paint_mats`, `sockets` (Dictionary name -> Transform3D car space:
Socket_Exhaust, Socket_HeadlightL/R, Socket_CamHood/Cockpit/Bumper), `set_wetness(w)`, `set_dirt(d)`.
`car.data.cylinders, exhaust_rasp, engine_pitch, turbo, idle_rpm, redline_rpm, max_rpm` drive the engine sound.

## World (`Game.world`, `scripts/world/world.gd`)
`data: WorldData` (`height_at(x,z)`, `normal_at`, `surface_index_at`, `road_distance_at(x,z)` metres to nearest road edge,
`region_at(x,z) -> 0 vale,1 highlands,2 mesa,3 coast`, `region_weights_at(x,z) -> Color(rgba)`, `pois()`, `lake_list()`,
`network: RoadNetwork`, `half` = 2048).
`height_at(x,z)`, `ground_at(x,z)` (raycast incl. roads/bridges), `surface_at(pos)`, `region_at(pos) -> name`, `region_id_at(pos)`,
`water_level_at(x,z)` (-INF if dry), `nearest_road_point(pos, paved_only)`, `get_teleport_targets()`, `spawn_point()`,
`terrain_mat`, `water_mat`, `roads.road_mat`, `roads.tunnel_mat`, `roads.lamp_positions: PackedVector3Array` (street + tunnel lamps),
`extra_physics_points: Array[Vector3]` (append positions that need terrain colliders, e.g. physics-mode traffic; rewritten each frame by owners),
`terrain: TerrainStreamer`, `noise_detail`, `noise_large` (NoiseTexture2D).
Region names: `WorldLayout.REGIONS[i]["name"]`. Map image (1024², covers x,z in [-2048, 2048]): `res://data/world/minimap.png` — the PNGs in `data/world/` use the `keep` importer (exported as raw files, never imported as textures), so load it with `Image.load_png_from_buffer(FileAccess.get_file_as_bytes(path))` + `ImageTexture.create_from_image`, never `load()`.

## RoadNetwork (`Game.world.data.network`)
`roads: Array[RoadNetwork.Road]`, `junctions: Array[{parent, parent_index, child, child_end(0 start,1 end)}]`, `get_road(id)`,
`nearest(pos, max_dist, filter) -> {road, index, s, position, forward, distance, lateral}`.
Road: `id, name, cls (WorldLayout.RoadClass), loop, width, lanes (per direction), shoulder, limit (km/h), surface, traffic (bool),
pos: PackedVector3Array (samples every ds=3 m), bank, flags (bit1 bridge, bit2 tunnel), length, ds, j_start/j_end {road, index, y}`.
`point_at(s)`, `tangent_at(s)`, `flat_tangent_at(s)`, `right_at(s)`, `surface_point(s, lateral_offset)` (+ = right of travel dir),
`lane_offset(lane)` (lane ≥1 right side forward, ≤-1 left side), `bank_at(s)`, `flag_at(s)`.
Traffic drives on the right. `RoadFollower` (scripts/traffic/road_follower.gd) drives a CarController along a lane.
`World.refocus(pos)` re-evaluates terrain streaming immediately (called by `main._place_on` for every teleport/respawn/load).

## Traffic (`Game.traffic`) and activities (`Game.activities`) — added during integration
Traffic: `set_density(v)` / `get_density()` (the user's setting), `set_density_cap(v)` (temporary limit, used by races;
pass >= 1 to lift it), `effective_density()` (setting limited by the cap — what spawning uses), `active_count()`,
`get_stats()`, `obstacles_near(pos, radius) -> Array[{position, speed, heading, length}]`. `Game.get_traffic_density()`
returns the user's setting, also during races.
Activities: `get_map_markers()`, `get_collectibles()`, `collectible_count()`, `get_activity_list()`, `get_session_id()`,
`cancel_session(reason)`, `teleport_to_activity(id, before)`, `respawn_override(pos) -> {position, forward}` (empty when no
event owns the car), `get_ai_cars() -> Array[CarController]` (race rivals; traffic probes them like the player).

## Props (Blender kits, produced later by the Blender props pass)
Kits are `.glb` files whose top-level children are named objects (origin at base centre on the ground, Godot +Y up, -Z forward):
- `res://assets/imported/props/nature_kit.glb`: Tree_Oak_A, Tree_Oak_B, Tree_Pine_A, Tree_Pine_B, Tree_Poplar, Tree_Birch, Tree_Palm,
  Tree_Olive, Tree_Dead, Bush_A, Bush_B, Bush_Desert, Cactus_A, Cactus_B, Rock_A, Rock_B, Rock_C, Rock_Large, Rock_Red,
  Grass_Tuft, Flowers_Tuft, Reeds, Hay_Bale, Log_Pile
- `res://assets/imported/props/roadside_kit.glb`: Sign_SpeedLimit, Sign_Chevron, Sign_Danger_Jump, Sign_Direction, Delineator_Post,
  GuardRail_Post, Lamp_Street, Utility_Pole, Fence_Wood, Wall_Stone, Hedge, Bus_Stop, Bench, Mailbox, Bin, Barrier_Jersey, Cone,
  Bridge_Pier, Tunnel_Portal, Speed_Trap_Camera, Checkpoint_Arch, Festival_Banner, Flag_Pole, Fuel_Pump, Billboard
- `res://assets/imported/props/buildings_kit.glb`: House_Cottage_A, House_Cottage_B, House_Townhouse, Farmhouse, Barn_Red, Silo,
  Shed_Small, House_Chalet, House_Adobe, Gas_Station, Diner, Church, Harbour_Shed, Boathouse, Pier_Section, Boat_Fishing,
  Lighthouse, Castle_Ruin_Wall, Castle_Ruin_Tower, Wind_Turbine_Tower, Wind_Turbine_Rotor, Water_Tower, Festival_Stage,
  Festival_Tent, Viewpoint_Deck
- Traffic vehicles `res://assets/imported/traffic/<id>.glb` (same object names as cars): hatch_small, van_delivery, lorry_box,
  bus_coach, tractor_farm, pickup_work.
Use `scripts/world/prop_library.gd` (owned by the dressing implementer) to fetch meshes by name:
`PropLibrary.mesh(name) -> Mesh` (placeholder if the kit is missing), `PropLibrary.scene(name) -> Node3D`, `PropLibrary.aabb(name)`.

## Additions after the playtest fixes
- CarController: `in_hold` (gear-independent hold while a menu is open), `Wheel.covered` / `Wheel.wetness` (per-wheel;
  a ground collider with meta `covered = true` — tunnel road pieces — counts as dry), `place_at(t, vel, ang_vel, with_gear := 0)`
  (restores velocities, spins the wheels at road speed and picks a fitting gear), `in_shift_up` / `in_shift_down` are
  one-frame requests that the controller queues.
- Road pieces inside the tunnel tube: instance shader parameter `covered = 1.0` (no wetness/puddles/sky reflection) and
  collider meta `covered = true`. Barriers (rails, parapets, tunnel tube) are on physics layer 6 (value 32): car bodies
  collide with them, wheel rays (mask 1|16) do not.
- Game: `waypoint_owner: StringName` (`&""` = the player's, `&"activity"` = set by an event; the GPS does not announce
  arrival for activity waypoints), `set_waypoint(pos, owner := &"")`, `clear_waypoint()`, `benchmark_mode`.
- Environment: `lights_needed(at := Vector3.INF) -> bool` (dusk/night, low light in fog/rain/storm, or inside a tunnel;
  with `at` it tests that position for the tunnel), `get_precipitation()`, `get_rain()`, `get_wind_strength()`.
- RoadBuilder: `street_lamp_spots()` (shared by lamp posts and lamp lights; never on a road, junction mouth or fillet),
  RoadNetwork `edge_clearance(pos)`. WorldGen `river_query(p)` (smoothed river line with a cheap area test).
- Traffic: the nearest 12 cars within 150 m run physics (slot hand-over); kinematic cars within 175 m carry colliders,
  so nothing near the player is a ghost. `main._place_on` steps the player forward if a vehicle occupies the spot.

## Additions after playtest round 2
- Surfaces: `SurfaceData.paved`, `wet_id`, `wet_slide`, `slide_for(wetness)`; wet variants (`asphalt_wet`, new
  `concrete_wet`) carry the dry grip numbers and the slide factor scales continuously with wetness (no grip step at
  `CarController.WET_LOOK = 0.35`, which only switches the look/HUD name).
- CarController: `rewinding` (true while the rewind scrubs; telemetry shows the recorded state, tyres are quiet);
  automatic gearbox uses a smoothed pedal demand (keyboard taps read as part throttle) and a direct kick-down to the
  target gear. CarRewind: `is_rewinding()`; the buffer records damage; release picks a spot clear of traffic/rivals.
- Rewind vs activities: CarRewind asks `Game.activities.rewind_blocked()` (true during a race / time-trial countdown or
  run -> "Rewind is off during races") and calls `on_player_rewind()` (cancels a zone / drift / jump attempt).
- Overlays during events: the race / time-trial clock, rivals and zone timers freeze while `Game.is_overlay_open()`.
- Menus: menu hotkeys are inert while any menu is open; a scripted open takes over the closing menu's pause.
- Time-reactive group `Game.TIME_REACTIVE_GROUP` (`&"sunward_time_reactive"`): photo mode processes these nodes for a
  short pulse while paused after a time/weather change. Members: lamp pool, settlements (night windows), traffic manager
  (traffic lights), CarVisuals (head/tail lights), dressing (wind/wetness/snow).
- Traffic: `spot_margin(pos, forward, approach := true)` (free distance to approaching traffic at a spot) and
  `make_way(pos, forward)` (holds/clears approaching traffic for a placed player car); restricted vehicle types only
  use lanes from which an allowed exit exists.
- Headlights: the player's are a projected low beam; traffic headlights are dimmer cones.
- Props: `PropLibrary.trimesh(name)`; kit props load from `assets/imported/props/merged/*.res` written by
  `tools/bake_props.tscn` (re-run after re-exporting a kit).

## Additions after playtest round 3
- Settlement colliders: buildings and landmarks use their baked trimesh (`<Name>_col.res`), rocks/cacti a convex hull,
  thin props (fences, walls, poles, banners, lamps, benches, mailboxes, bins, rocks, cacti) sit on layer 6 (value 32)
  like barriers: bodies hit them, wheel rays never stand on them. Generated `Apron_*` / `Pad_*` nodes are the fuel
  station ramps and foundation pads. `Settlements.lamp_heads` (fuel-station / diner lamps) feeds the lamp pool.
- Dressing rock and cactus colliders are fitted hulls on layer 6; queries with mask 1 (`World.ground_at`, respawn snap)
  do not see them, the camera (mask 1|32) does.
- CarController: signal `shift_refused(requested)` (manual downshifts that would over-rev are refused);
  `CarData.reverse_max_kmh` (reverse limiter, 25-35 km/h). The braking line sticks to the road the car is on.
- Race rivals: lights from `lights_needed(position)`; after a race they cruise on and leave only out of view (still
  listed by `get_ai_cars()`). Traffic edges to the verge to squeeze past an oncoming race car. Traffic headlights fade
  in over 95-140 m. Festival flags register dressing exclusions (pocket + approach lane) before Dressing starts.
- Activities ignore triggers and discoveries while `Game.benchmark_mode` is on.
- Loading screen warms up render pipelines for the kit props and first-seen materials; F12 encodes/saves on a thread.

## Graphics settings and QA (task 4)

- New `Settings` keys (saved like the others; test runs never save): `aa_mode` 0..4 = Off / FXAA / SMAA / TAA /
  TAA + SMAA (default 3 = TAA), `upscaler` 0..2 = Bilinear / FSR 1 / FSR 2 (default 1), `sharpness` 0..1 (FSR
  sharpening, default 0.5). Together with `render_scale` and `quality` they are applied by
  `Settings.apply_viewport(viewport)`; anything that creates its own full-screen viewport should call it too.
  FSR 2 brings its own temporal AA, so `use_taa` is off with it (set before the scaling mode).
- Front ends for these keys: pause menu (settings page), F2 debug menu ("Graphics" rows), environment panel (N, quality
  row) and the console command `gfx [quality|aa|upscaler|scale|sharpness] [value]`. All of them only call
  `Settings.set_value`, so they stay in sync.
- `GraphicsQuality` (`scripts/env/graphics_quality.gd`) owns every expensive renderer feature per preset (shadows,
  SSAO, SSIL from high, volumetric fog grid, SSR caps); SDFGI is off on every preset. Shaders read quality only
  through the material parameters set by dressing / environment code, never from `Settings` directly.
- `PbrLibrary` (`scripts/world/pbr_library.gd`): `albedo(set)`, `normal(set)`, `mean(set)`, `tile_m(set)` for the
  procedural texture sets (docs/ASSET_CONVENTIONS.md).
- QA: `--qa=matrix`, `--qa=gpuprof`, `--qa=gfxmenus` (`scripts/main/qa_gfx.gd`) and `--set=key=value` test-only
  overrides; see DEVELOPMENT.md "Graphics (task 4)". `--qa=drive` takes `--start=<s>` and `--time=<hour>` and logs
  every frame over 33 ms as `[qa] hitch ...` with its pipeline compilations and GPU / CPU time.
- Vegetation shadows: a tree's full model never casts; `PropLibrary.shadow_proxy(name)` (a copy of `<name>_Low`
  with private, registered materials) is instanced shadow-only over the same chunk range and `lod_range` band.
  `Mats.own_copy(mat)` makes such a copy that still follows the global wind / wetness / snow parameters.

## Pedestrians (`Game.pedestrians`, `scripts/pedestrians/pedestrian_manager.gd`) — task 3

- People have NO colliders or areas on any layer; cars can never hit them and nothing may add one. Danger is computed from
  car position/velocity (time to reach + lateral distance): walkers/joggers run perpendicular to the car's path, seated
  people jump up and run, cyclists swerve off the lane and brake. If a car is already on top of someone (teleport/spawn) the
  person is moved instantly to a safe spot (no signals, damage, fines, shake, no effect on the car).
- API: `Game.set_pedestrian_density(0..1)`, `Game.get_pedestrian_density()`; manager: `set_density/get_density/
  set_density_cap/effective_density/active_count/get_stats/set_auto_spawn/clear_all/get_peds`. Console: `pedestrians <0..1|on|off>`;
  F2 menu slider; setting `pedestrian_density` (default 0.6). Density is scaled by quality, night (x0.35) and precipitation;
  zero in benchmark mode.
- Pavements (`scripts/pedestrians/pedestrian_paths.gd`) are visual-only strips (2.3 m, 5 cm above ground) beside the STREET
  roads; road colliders, surfaces and grip are untouched. Bicycles ride on STREET roads and short calm regional roads.
- Rendering: one MultiMesh per look + one for bicycles, animation in the vertex shader; at most 44 animated people (<=70 m).
- Test: `tools/tests/pedestrians_verify.tscn -- --part=walk|sit|bike|insure|all|places|shots|lineup [--speeds=30,80,160,350]`.

## City (`Game.city`, `scripts/city/city.gd`) — task 5

- `Game.city` is null without the open world. Fields: `signals: CitySignals`, `buildings: Node3D`, `nodes: Array`
  (node dictionaries from `roads.json`: id, kind, centre, arms with road id / end / angle), `zebra_peds: Dictionary`.
  `node(id) -> Dictionary`; `zebra_busy(node_id, arm) -> bool` (a pedestrian is on that zebra; traffic must not turn
  into it).
- Signals (`scripts/city/city_signals.gd`): `has(node)`, `flashing(node)` (night 23:30..05:30 on minor nodes),
  `state(node, arm, movement)`, `time_left(node, arm, movement)`, `head_state(node, arm)`, `arrow_state(node, arm)`,
  `ped_state(node, arm)`, `ped_time_left(node, arm)`. States RED / AMBER / GREEN / FLASH / OFF. Amber 3 s, all-red 1.5 s,
  green wave on Crown Avenue (`c_ave*`, 50 km/h, 80 s cycle). `hold = {node_id: [arms]}` forces those arms green
  and the others red (used by the Night Run race); `{}` restores the plans.
- Traffic in the city: the lane graph has connectors inside every node; `node_control.gd` (owned by
  `Game.traffic`) admits a vehicle at the stop line only on green / free priority, with the exit box clear, giving
  way on roundabouts and to zebras. Stats gain `give_way_entries`, `bus_stops`, `bus_stops_missed`,
  `bus_off_route`, `line_buses`, `city_parked`, `city_parked_near`. Long vehicles stay kinematic in the city;
  kinematic cars within 190 m of the player always own a solid body.
- Pedestrians in the city use the same signals (`ped_state`) at zebras, never get a collider and keep the task 3
  contract. Night density x0.35.
- City zones: `Game.world.current_zone` is "Velmora · <district>" inside the outline; `Game.world.region_at()` stays
  "Verdant Vale". Teleport targets of kind "city".

## Police (`Game.police`, `scripts/police/police_manager.gd`) — task 6

- Optional subsystem: `main.gd` attaches it after the world, traffic and city; `Game.police` is null without the open
  world. Everything outside `scripts/police/` talks to it through `Game.police` (null-checked) or the two helpers
  `Game.police_refuses(action, quiet := false) -> bool` (true = the action is forbidden right now, the message is
  shown unless `quiet`) and `Game.ai_cars()` (race rivals + police cars; traffic, pedestrians and rewind use it).
- States `PATROL → PURSUIT → SEARCH → COOLDOWN → CLEAR` (`police_ctx.gd: State`), wanted levels 1..5 from
  `data/police/level_<n>.tres` (`police_level.gd`: units, kinds, roadblocks, spikes, helicopter, search and
  cooldown times, fine multiplier). Fines and heat per violation: `data/police/fines.tres` (`police_fines.gd`).
- Signals: `state_changed(state)`, `level_changed(level)`, `violation(id, title, fine_total)`, `busted(report)`,
  `escaped(report)`. A report is `{level, time, lines: [{id, title, count, amount}], multiplier, fine, paid, owed,
  debt, ticket}` for an arrest and `{level, time, reward, kept, record, debt, earned}` for an escape (`earned` is false and the reward 0 when no moving
  pursuer was ever on the player's tail: within 130 m with the player in sight for 4 s in all).
- Queries: `in_chase()`, `get_state()`, `get_state_name()`, `get_level()`, `get_cars() -> Array[CarController]`,
  `current_fine()`, `get_debt()`, `get_stats()` (`chases, busts, tickets, escapes, longest_chase, best_escape_level, fines_paid, rewards, debt`),
  `snapshot()` (everything the HUD and the maps draw), `traffic_info()` (`closures` of roadblocks and `emergencies`
  with light bars on; `TrafficManager` pulls it every frame), `blocks(action) -> String` (the message, "" when
  allowed; actions `rewind, teleport, car, garage, event, load, respawn`), `player_stuck()`.
- Commands: `report(id, by := null)` (a witnessed violation: `speeding, red_light, ram_civilian, property, hit_police,
  wrong_way, pavement, fleeing`), `force_level(1..5)`, `clear(hard := false)` (ends the chase with no fine and no
  reward; `hard` removes every unit at once), `set_frequency(0..3)` / `get_frequency()` (setting `police_frequency`:
  Off / Rare / Normal / Often), `set_ambient(on)` (patrols, posts and witnesses; off in test and benchmark runs,
  `--police=on` on the command line forces it on), `withhold(credits) -> int` (reward hook of
  `ActivityManager.award`: half of every reward goes to the debt), `save_data()`.
- Fairness contract: a police car is a normal `CarController` built by `CarFactory` from `data/police/cars/police_*.tres`
  and driven through `in_throttle / in_brake / in_steer / in_handbrake` only (`police_drive.gd`). No forces, no
  velocity writes, no teleports of a unit the player can see; units spawn and retire out of view (`police_spawner.gd`
  counts `spawn_in_view` / `removed_in_view`, both must stay 0). The helicopter is not a physics body.
  One exception, for units that are not chasing: a lawful unit (`Unit.Job.CRUISE` or `LEAVE`) on a road more than
  105 m from the player is carried along its lane as a frozen body (`Unit.rails`, `police_drive.gd: rails()`) and
  becomes the full car again inside 90 m, as kinematic traffic does; a parked post is frozen while the player is
  more than 80 m away, a roadblock car more than 120 m. Call `Unit.wake()` before giving such a unit another job.
  Pursuers and searchers are never carried or frozen.
- Traffic during a chase: levels 4 and 5 call `TrafficManager.set_density_cap(traffic_cap x density setting)`
  (`police_level.gd: traffic_cap`, 0.75 and 0.5) and lift it (1.0) when the chase ends.
- No witness, no violation: `police_witness.gd` reports only what a unit can see (range + line of sight on layer 1).
  Nothing is reported during an event (race, time trial, radar or drift zone, jump) and speeding is not reported on
  the stretch of a radar event with a 220 m run-up (`in_radar_zone(road, s, pos)`).
- Sight during a chase (`police_manager.gd: _unit_sees`): range 250 m in a pursuit, 115 m and forward only in a
  search; one ray on layer 1 from the unit's windscreen to the player's body, a second one roof to roof when the
  first is cut; a pursuer within 140 m on the player's own road with no junction between them keeps contact without
  a clear line (`_tails`, `police_router.gd: node_between`). A search starts with one unit sweeping 1200 m on along
  the road the player took (`police_tactics.gd: _sweep`).
- Hideouts (`police_hideouts.gd: kind_at(pos)`): `tunnel` (road flag 2), `viaduct` (3.2..45 m under a bridge deck,
  road flag 1), `forest` (the dressing rules say >= 0.6 wooded, off the road; the dressing node is the `dressing`
  meta of `Game`), `alley` / `yard` (walls of `CityCol*` / `SettlementCol*` colliders on two opposite sides within
  6.5 m). In one the units see 0.4x .. 0.75x as far and the search clock runs up to twice as fast; the roofed ones
  hide the car from the helicopter.
- Pedestrians keep the task 3 contract: no colliders, no fines, no wanted level and no damage for people. Police cars
  are in `Game.ai_cars()`, so people run from them as from any car.
- Player physics: untouched in normal driving. The only effect on the player's car is the spike strip
  (`police_spikes.gd`): `grip_multiplier`, `power_multiplier` and the radius of the punctured wheels are lowered for a
  limited time and put back exactly afterwards
  (and at once by `clear(true)`, a car change or a load).
- Collision layers: police cars are on layer 4 like every AI car; barriers, cones, spike strips and signs of a
  roadblock are on layer 32 (`police_props.gd`).
- Lights: every unit has emissive light bars (`police_lights.gd`); real `OmniLight3D` pairs only on the
  `REAL_LIGHTS` (3) nearest units within 110 m, plus one spot for the helicopter searchlight.
- UI: `police_hud.gd` adds its own controls to `Game.hud` (read-out under the top edge, edge arrows, vignette
  `assets/shaders/police_vignette.gdshader`, marks on the minimap and the world map, the end-of-chase sheet
  `police_report.gd`); it hides with the HUD (F3, photo mode) and draws nothing without a chase. Pause and photo mode
  freeze the chase through the scene tree pause.
- Console: `police on|off`, `police <1..5>`, `police clear`, `police bust`, `police roadblock`, `police heli`
  (`police_console.gd`).
- Save: the `police` block of the save file holds the debt, the chase statistics and `pending_fine` (the fine so far
  when the game is quit during a chase; charged on the next load). Loading is refused during a chase.
- Budget: `logic_ms`, `logic_ms_avg`, `logic_ms_max` on the manager (police logic per frame, under 2 ms).
- Assets: `assets/imported/police/*.glb` (three cars, the helicopter, `police_kit.glb`), made by
  `tools/blender/police/*.py` in the collection `SUNWARD_GODOT/Police` of the master file; loaded as resources, so the
  export preset needs no extra include filter.
- Test: `tools/tests/police_verify.tscn -- --part=detect|levels|chase|bust|escape|search|hideouts|roadblock|spikes|
  heli|rules|peds|traffic|soak|perf|hud|console|rails|cost` (`--where=...`, `--secs=...`); see DEVELOPMENT.md "Police (task 6)".

## HUD hooks after the calm interface pass (task 6, section 3A)

A HUD widget is one `_add(Script, "Name")` line in `hud.gd::_ready()`. Stable hooks: `ui_root.hud_root`,
`set_hud_visible`, `open_map`, `close_map`; `minimap.map_center()`, `world_to_map()`, `in_circle()`,
`_markers_root` (`MAP 180`, `PAD 8`); `world_map._to_screen()`, `_markers_root`, `is_open`. Credits line:
`hud.credits.shown_amount()`. Settings rows of the pause menu: `_toggle`, `_slider`, `_choice(v, key, text,
options)` in `_build_settings()`. `Game.police` may be null; the UI null-checks it. Colours and sizes come from
`UiStyle` / `MenuStyle` only.

## Rally zone (`Game.world.rally`, `scripts/rally/`) — task 7

- Murkholm Fen is part of the world, not a separate subsystem: `World` builds `RallyWorld` (`rally_world.gd`, node
  "Rally") after its water, and `Game.world.rally` is null without the open world. Design: `docs/RALLY_DESIGN.md`
  (its runtime section still names a `Game.rally` / `rally.gd` that was not built; the API below is the real one).
- `RallyWorld` fields used by others: `inside(x, z) -> bool` (inside the zone outline, the blend band not included;
  used by `World.zone_at`, the environment fen fog, the ambience and `police_patrols.gd: in_fen`), `box: Rect2`,
  `outline`, `gen` (the `RallyGen` of `data.gen.rally`: `streams`, `ponds`, `water_at(x, z)`, `water_level(x, z)`,
  `features`, `stage_ranges`), `builder` (`rally_builder.gd`, node "Places": `spectators`, `placed`, `lamp_heads`,
  `built`), `ambience` (`fen_ambience.gd`, node "Ambience"), `water_meshes`. Static `RallyWorld.soften(id, x, z,
  wet)`: rain turns gravel wet, mud deep and dirt to mud patch by patch (4 m cells).
- Bake data: `world_meta.json` key `"rally"` (`RallyGen.meta()`, read back by `RallyGen.load_meta()` through
  `WorldData`): `name`, `box` [x, z, w, h], `surface_rect` / `mask_rect` [x0, z0, cell] (1 m / 2 m),
  `stages` [{id, name, road, s0, s1, length}], `features` [{road, kind, s0, s1, pos, ...}] with kind `ford` /
  `bridge` (from the road flags, plus `level` and `water`: stream / pool / river) or `jump` (`s`, `h`, `name`) /
  `mud` / `corduroy` / `rough` (`s`, optional `name`) from `RallyLayout.FEATURES`; `streams` [{id, name, hw, depth,
  bank, water_hw, pts: flat x, z, level}], `ponds` [{id, name, pos, radius, depth, level, splash}], `pads`
  [[x, z, radius, y]]. Streams and ponds are matched by index with `RallyLayout`, so changing either list needs a
  re-bake. Maps: `data/world/rally_surface.png` (L8, `Surfaces.MAP_IDS` index, 255 = use the world map) and
  `rally_mask.png` (RGBA: zone, mud, wet ground, moss); queries `WorldData.rally_surface_at(x, z)` (-1 outside) and
  `rally_mask_at(x, z)`. The mask also feeds `terrain.gdshader` and `road.gdshader` (`rally_mask_tex`, `rally_rect`).
- Road classes `WorldLayout.RoadClass.RALLY_STAGE / RALLY_CROSS / RALLY_TRAIL` (`WorldLayout.is_rally(cls)`): unpaved,
  no traffic. Road flags: bridge 1, tunnel 2, `RallyGen.FLAG_FORD` 16 (a sample under water), `RallyGen.FLAG_TIMBER`
  32 (with bit 1 on a timber deck). Rally road colliders carry the `terrain` meta instead of a fixed `surface`, so the
  wheels read the zone surface map (`World.surface_at`: rally map, softened by `CarController.wetness`).
- Surfaces (`data/surfaces/*.tres`, `Surfaces.MAP_IDS` 8..12): `mud`, `mud_deep`, `water_shallow`, `gravel_wet`,
  `planks`. Grip of a wheel: `SurfaceData.grip_for(offroad_tires, wetness)` (road .. off-road tyre grip, times the
  wet factor); `slide_for(wetness)`; new field `rut` (0..1 strength of lasting ruts, 0 = none).
- Water: `World.water_level_at(x, z)` includes the fen streams and pools; `CarController.water_lookup` (set by the
  world) drives the water drag per wheel (`Wheel.water`, `CarController.water_depth`, depth capped at 0.7 m). Fords
  are at most 0.4 m deep over the road (`tools/check_crossings.py`); `main.gd` returns the player's car to the road
  when it is more than 1 m under the water level for 0.8 s.
- Activities (`scripts/rally/rally_stage.gd` kind `rally_stage`, `rally_cross.gd` kind `rallycross`, registered in
  `activity_manager.gd`, planned by `EventPlanner._plan_rally` into `data/events/events.json`): both extend
  `scripts/activities/road_race.gd` and override the hook `_configure_opponents()` (called on the new `Opponents`
  before `spawn`), which sets `race_opponents.gd: surface_plan = true`. RallyStage: hidden split gates, `delta` /
  `split_delta` / `split_delta_t` for the HUD, `best_run()`, `progress()`, best runs in `SaveGame.rally[id] = {time,
  trace (time every TRACE_DS = 20 m), splits}`, static `delta_text(d)`. RallyCross: `laps()`, `per_lap()`, `lap()`;
  `data.gates` holds every gate of every lap, the gate nodes are one lap (`_node(i)`).
- Rival surface plan (`race_opponents.gd`, only with `surface_plan`): `_pick_cars` takes catalogue cars with
  `offroad_tires >= 0.5` (most off-road first); per rival `_surf[k]` follows `_surface_grip(car)` (mean `grip_for` of
  the wheels in contact, 1 in the air), drops at once and recovers at `SURF_RECOVER` (0.2) per second; it scales the
  lateral acceleration of the corner plan and the braking decel. Every other race keeps its plan. Rivals in water
  deeper than `WATER_DEPTH` (0.5 m) are recovered.
- Pace notes: `pace_notes.gd` is pure data (no nodes): `PaceNotes.build(road, sa, sb, dir, features) -> Array` of
  `{s, end, kind (&"corner", &"ford", &"bridge", &"jump", &"mud", &"logs", &"crest", &"finish"), dir, grade (0
  hairpin .. 6), mods, name, text}` on cumulative arclengths, `next_index(notes, s, dir, from)`. `pace_hud.gd` (added
  by `hud.gd` as `pace`, node "PaceNotes") shows the next note large and two after it, the live and split delta; it
  finds the session with static `rally_session()` and has `debug_state()` for tests.
- Ambience: `fen_ambience.gd` builds mist sheets over the streams and pools (1 layer on Low, 3 above) and a
  `GPUParticles3D` of fireflies around the camera (inside the zone, dark, no rain). Static
  `mist_amount(hour, weather, wind, rain) -> 0..1`, `debug_state() -> {mist, mist_nodes, layers, fireflies, emitting,
  amount}`. Shaders `assets/shaders/fen_mist.gdshader`, `fen_firefly.gdshader`.
- Environment: `EnvironmentController.fen_factor()` (0..1, eased at 0.25 per second, target from `rally.inside` at
  the camera every 0.5 s) adds the fen fog: a low damp height-fog layer 8..12 m over the ground (off when low fog
  weather rules), distance fog x(1 + 0.35 fen) and a green haze tint (`FEN_TINT`). Nothing changes outside the fen.
- Lamps: `lamp_pool.gd` adds `Game.world.rally.builder.lamp_heads` (service park posts) to the pool like the
  settlement lamps.
- Car effects (`car_effects.gd`): mud, deep mud, wet gravel and planks throw little dust (`_dust_factor`); rain
  settles dust on every unpaved surface (x(1 - 0.85 smoothstep(0.15, 0.7, wetness))); clods only on `mud_deep`,
  `mud`, `gravel_wet` (`_clod_factor`); splash sheets in water deeper than 3 cm by depth and speed. In a ford (only
  the wheels in water) the spray cloud is 0.45 of its lake / river strength, and the shared splash material thins
  by the clock (`density` 1.35 x (1 - 0.75 night), the settlements night curve), so a ford at night is not a
  sky-lit grey cloud. The splash and
  clod emitters are created on first contact (`_ensure_soft_fx`). Mud on the paint tints the dirt colour
  (`mud_share`, `DIRT_MUD`); water washes it off by depth and speed. Lasting ruts on surfaces with `rut > 0` go into
  one `RallyRuts` MultiMesh (`rally_ruts.gd`, `RallyRuts.ensure(node)`, ring buffer of `CAPACITY` 12000 segments,
  no fading, `segment_count()`, `clear()`).
- Timber bridges (`rally_bridges.gd`, `RallyBridges.build(rb, data, road, a, b)` from `RoadBuilder` over runs with
  flag 32; the road mesh skips those samples): a plank deck whose collision is one smooth slab on layer 1 with
  surface `planks`, and log rails as barriers (layer 6, `BARRIER_LAYER` 32: car bodies only, not wheel rays) whose end
  posts flare out and down so a car arriving off line glances onto the deck.
- Vegetation: `fen_dressing.gd` plants the zone per chunk inside `dressing_rules.gd`; `Fen.replaces()` keeps it
  and the generic rules apart, so nothing outside the zone changes. Police: no patrols in the fen (a chase may
  follow the player in). Pedestrians: spectators stand at `builder.spectators` (no colliders, task 3 contract).
- Test: `tools/tests/rally_verify.tscn -- --part=world|water|surfaces|stages|drive|rivals|perf|look|shots`; see
  DEVELOPMENT.md "Murkholm Fen rally zone (task 7)".
