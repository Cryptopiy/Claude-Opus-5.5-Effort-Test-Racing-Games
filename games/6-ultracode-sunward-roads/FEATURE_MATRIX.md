# Feature matrix — Sunward Roads

Status values: `WORKING` (exercised in a real run), `PARTIAL`, `NOT IMPLEMENTED`. Updated continuously; the final
state is summarised in `OPUS_5.5_FINAL_REPORT.md`.

| Feature | Status | Notes |
|---|---|---|
| Project runs headless-clean, main scene loads | WORKING | `check_scripts.tscn` CHECK_OK; QA runs without script errors |
| Blender MCP pipeline (verified port 9882 / master file) | WORKING | path verified via read-only `bpy.data.filepath`; backup made; car kit + glb export |
| Keyboard + mouse controls (Input Map) | WORKING | gamepad support intentionally not implemented (user request) |
| Raycast vehicle physics (Jolt, 120 Hz) | WORKING | drive tests for 10 handling profiles (DEVELOPMENT.md) |
| VehicleBody3D comparison | WORKING | `tools/tests/vehiclebody_compare.gd`, documented decision |
| Gearbox auto/manual, FWD/RWD/AWD, LSD | WORKING | drive tests; manual shifting via E/Q |
| Assists TCS / ABS / STM / steering assist | WORKING | toggles in console, debug menu, settings |
| Braking line assist | WORKING | ribbon on the road ahead, green/yellow/red from current speed vs brake-to-corner speed (`scripts/vehicle/braking_line.gd`) |
| Hill hold, rewind (hold Backspace) | WORKING | rewind scrubs the last 15 s |
| Damage (power loss) + repair / flip reset / respawn to road | WORKING | HUD damage meter; R resets to the nearest road lane |
| Chase near/far, hood, bumper, cockpit cameras, free look, shake | WORKING | cockpit verified on Blender cars |
| Procedural world 4x4 km, 4 regions | WORKING | Verdant Vale, Ironcrest Highlands, Ochre Mesa, Saltwind Coast |
| Road network 40-60 km | WORKING | 26 roads, 41.75 km, 0 unintended crossings, road collider under every 3 m sample (`--qa=roadcheck`) |
| Scenic loop >= 20 km | WORKING | Sunward Ring 20.26 km, min radius 21.6 m; driven end to end (QA autopilot laps + time-trial test) |
| Several 5 km+ uninterrupted stretches | WORKING | ring segments between junctions |
| Bridges, tunnel, guard rails, chevrons, delineators, direction signs, culverts, junction fillets | WORKING | procedural geometry; 12 ring bridges incl. Estuary Bridge, Ember Spur tunnel, 19 drainage culverts |
| Surfaces with distinct grip/audio (asphalt, wet asphalt, concrete, dirt, gravel, grass, sand, snow) | WORKING | collider metadata + terrain surface map |
| Chunked terrain streaming (threaded, LOD, colliders) | WORKING | 1024 chunks, 4 LODs, streamed height-field colliders (trimesh only at the tunnel portals), refocus on teleport |
| Garage of 10 Blender cars | WORKING | all 10 Blender models (body, glass, interior, wheels, lights, sockets) exported, reviewed, imported and driven in game (`final_validation`: 10/10 drivable with their glb) |
| HUD (speedo, tach, gear, assists, surface, region popups, notifications) | WORKING | ui_hud implementer + integration runs |
| Minimap, world map, waypoint, GPS route + 3D route line | WORKING | |
| Console (all spec commands) | WORKING | |
| Garage menu (cars, paint, upgrades, tuning) | WORKING | |
| Debug / benchmark menu | WORKING | teleports, time/weather/traffic/assists, 60 s benchmark |
| Pause / settings / save / load | WORKING | save/load round trip in `tools/tests/final_validation.tscn` (car back within 0.01 m) |
| Screenshot key (F12) | WORKING | saves `user://screenshots/*.png` while driving or in menus; photo mode has its own capture |
| Photo mode | WORKING | free camera, FOV, DOF, exposure, roll, time/weather, PNG capture |
| Day/night cycle + 5 weathers with grip effect | WORKING | wetness drives `CarController.wetness` |
| Civilian traffic (lane graph, junction priority, LOD, pooling, crash reactions) | WORKING | 6 Blender vehicle types (hatch, van, lorry, coach, tractor, pickup); physics near the player, kinematic with colliders further out, shunts/hazards, overtaking, respawn gaps |
| Activities: speed traps, speed zones, drift zones, jumps, races (+AI), time trial, collectibles | WORKING | 42 events (6 traps, 4 zones, 4 drift zones, 5 jumps, 2 races with 3 AI rivals each, ring time trial, 20 flags); rivals use the Blender cars |
| Procedural audio (engine synth, tyres, wind, impacts, horn, ambience, thunder, tunnel reverb) | WORKING | as implemented before the user stopped audio work (2026-10-24); test runs are muted, no later audio QA |
| Vehicle effects (smoke, dust, spray, skid marks, backfire, sparks, dirt) | WORKING | |
| Vegetation + settlements | WORKING | all four regions dressed with the Blender nature kit; 431 settlement props from the Blender buildings/roadside kits |
| Blender prop kits (buildings, roadside, nature) + traffic vehicle models | WORKING | 74 kit props (24 nature, 25 roadside, 25 buildings/landmarks) + 6 traffic vehicles, reviewed in Blender, all 74 contract names load from the kits (`PROPLIB_OK`), pre-merged by `tools/bake_props.tscn` |
| Windows build (standalone exe) | WORKING | `export_presets.cfg` "Windows Desktop" exports `build/windows/SunwardRoads.exe` (single exe, pack embedded, world data included; 243 MB since the PBR texture library of task 4); the exported exe loads the world and passes `--qa=teleports` 30/30 (re-checked after task 4) |
| Traffic overtaking through the oncoming lane on two-lane roads (stretch) | NOT IMPLEMENTED | traffic changes lanes and overtakes only on the 4-lane expressway; race rivals do pass through the oncoming half when it is clear |
| Parked cars at rest areas / fuel stations (stretch) | PARTIAL | parked cars line the Millbrook and Gullhaven streets; none at the fuel stations |
| Photo spots / hidden cars (activities stretch) | NOT IMPLEMENTED | collectibles are the 20 festival flags |
| Occlusion culling | NOT IMPLEMENTED | not needed for the frame budget: visibility ranges, LODs, far meshes and chunk streaming instead |
| Gamepad support | NOT IMPLEMENTED | intentionally left out at the user's request (keyboard + mouse only) |
| Further audio work / audio QA | NOT IMPLEMENTED | stopped at the user's request on 2026-10-24; the procedural audio above stays as implemented, test runs are muted |
| Pedestrians and cyclists (pavements, 19 looks, sitting/standing/talking/jogging, flee from cars, no colliders, insurance relocation) | WORKING | procedural MultiMesh people with vertex-shader animation, `pedestrians` console command and F2 slider; verified by `pedestrians_verify` |
| Graphics pass (task 4): PBR materials, terrain, roads, light, clouds, wet roads, vegetation LOD + leaf cards, rocks, water, building facades, windows, car glass / paint | WORKING | before / after pairs in `docs/screenshots/graphics_after/`, report `docs/GRAPHICS_REPORT.md`; 27 generated PBR sets (`tools/make_pbr_library.py`), leaf cards and low LODs built in Blender (`tools/blender/props/nature_lod.py`) |
| Graphics options: anti-aliasing (Off / FXAA / SMAA / TAA / TAA + SMAA), upscaler (Bilinear / FSR 1 / FSR 2), FSR sharpness | WORKING | pause menu settings, F2 debug menu, environment panel (N), console `gfx`; saved settings with safe defaults (TAA, FSR 1 below 100 % scale) |
| Performance budget "high" 1080p (avg >= 120, p5 >= 75 FPS) | WORKING | 121.8-127.4 FPS avg / p5 88.7-99.2 in 3.2 min ring drives, 124.7 / 81.7 in a 15 min lap (one earlier lap 117.7 with two sporadic 81-83 ms frames); tree shadow proxies, cheaper terrain; numbers in `docs/GRAPHICS_REPORT.md` |
| SDFGI | NOT IMPLEMENTED | measured +0.7-0.8 ms GPU and a 10 ms spike when enabled, hardly visible in this sun-lit world; SSIL from "high" instead |
| Car interiors on PBR materials | PARTIAL | glass and paint redone; dashboards and seats keep their flat kit materials |
| City Velmora (task 5): 6 districts, 11.7 km of new streets, 4/5-way nodes, 19 signalised junctions, 2 roundabouts, kerbs, pavements, markings | WORKING | `docs/CITY_DESIGN.md`, `docs/CITY_REPORT.md`, screenshots `docs/screenshots/city/`; `city_verify`, `traffic_test city_*` |
| City traffic: signals, give-way, roundabouts, bus line, parking, taxi / city bus / garbage truck | WORKING | `traffic_test` city_lights / gridlock / roundabout / bus / parked / soak |
| City pedestrians: zebras by signal, crowds, plazas, 12 new looks, no colliders | WORKING | `pedestrians_verify --part=all` |
| City events: Velmora Night Run street race, speed camera, 13 flags | WORKING | race route `rt_night_run`, signals held green for the race |
| City weather matrix (rain / fog / storm / snow shots) | PARTIAL | only day and night frames were reviewed for task 5 |
| Police (task 6): patrols, ambush posts, 5 wanted levels, pursuit roles, roadblocks, spike strips, helicopter, search, hideouts, arrest, fines, debt, escape reward | WORKING | `scripts/police/` (`Game.police`), `data/police/*.tres`, design `docs/POLICE_DESIGN.md`, report `docs/POLICE_REPORT.md`, screenshots `docs/screenshots/police/`; `tools/tests/police_verify.tscn -- --part=...`; setting "Police: Off / Rare / Normal / Often", console `police ...` |
| Police vehicles and props from Blender (patrol sedan, interceptor, SUV, helicopter, barricade, barrier, cone, spike strip, beacon, checkpoint sign) | WORKING | invented force "Sunward Road Wardens"; collection `SUNWARD_GODOT/Police`, generators `tools/blender/police/`, exports `assets/imported/police/*.glb` |
| Police sirens / radio chatter | NOT IMPLEMENTED | sound was out of scope for task 6 at the user's request; light bars only |
| Escape at wanted levels 4 and 5 | PARTIAL | the automatic test driver escapes at level 2 every time and once from level 3 in the fastest car; at levels 4 and 5 it did not in 16 runs (roadblocks every 28-35 s, at level 5 the helicopter), and no person has driven it: see `docs/POLICE_REPORT.md`, known issues. Tuning is data only (`data/police/level_4.tres`, `level_5.tres`) |
| Calm interface (task 6, part 3A): smaller HUD, quiet region / district names, speed-zone and event markings, menus | WORKING | HUD covers 1.7-3.8 % of the frame instead of 10.5-17.1 %; before / after pairs in `docs/screenshots/ui_minimal/`; style in `scripts/ui/ui_style.gd`, `menu_style.gd` |
| Murkholm Fen rally zone (task 7): swamp terrain, 2 streams, 5 pools, the Wend ford, stage roads, rallycross track, trails, 3 entries from the Ring, the Expressway and Pinewood Track | WORKING | `scripts/rally/rally_layout.gd` + `rally_gen.gd` in the normal world bake (`world_meta.json` "rally", `rally_surface.png`, `rally_mask.png`); world outside the zone unchanged (`rally_verify --part=world`); design `docs/RALLY_DESIGN.md` |
| Fen road features: fords, timber bridges (plank deck, flared log rails), jumps, mud baths, log corduroy, ruts | WORKING | road flags `FLAG_FORD` 16 / `FLAG_TIMBER` 32, `rally_bridges.gd`, `rally_builder.gd`; fords at most 0.4 m deep and no unflagged water sample (`python tools/check_crossings.py`); `rally_verify --part=water` |
| Fen surfaces with grip by tyre type and rain: mud, deep mud, wet gravel, planks, shallow water; water drag; lasting ruts; mud on the paint, clods, splashes | WORKING | `data/surfaces/*.tres`, `SurfaceData.grip_for(offroad_tires, wetness)`, `RallyWorld.soften`, `car_effects.gd`, `rally_ruts.gd`; `rally_verify --part=surfaces` |
| Rally events: 3 special stages (SS1 Alderwatch, SS2 Crowtop Ridge, SS3 Sedgewallow with 3 rival crews), Peatbowl Rallycross (3 laps, 3 rivals), 3 jumps, mud drift zone, 12 flags | WORKING | `rally_stage.gd` / `rally_cross.gd` on `road_race.gd`, `EventPlanner._plan_rally`; splits, live delta to the best run (`SaveGame.rally`), medals; rivals in off-road cars plan corners with the grip under them (`race_opponents.gd` `surface_plan`); `rally_verify --part=stages|drive|rivals` |
| Co-driver pace notes HUD (corner grades, cautions for fords, bridges, jumps, mud, logs, crests; live and split delta) | WORKING | `pace_notes.gd` (pure data), `pace_hud.gd` in `hud.gd`; visual only, no co-driver voice |
| Fen atmosphere and places: mist sheets, fireflies at night, fen fog and haze, fen forest and undergrowth, service park with lamps, Old Hollin Sawmill, spectator areas | WORKING | `fen_ambience.gd`, `EnvironmentController.fen_factor()`, `fen_dressing.gd`, `rally_builder.gd`, Blender kit `rally_kit.glb` (`tools/blender/rally/`); `rally_verify --part=look|shots|perf` |
| Rally sounds (splashes, mud, co-driver voice) | NOT IMPLEMENTED | audio work stays stopped at the user's request; the new surfaces use the existing tyre sound kinds |
| Midges by day in the fen | NOT IMPLEMENTED | planned in `docs/RALLY_DESIGN.md`, not built; fireflies at night are |
| Rally zone performance and report | WORKING | 1920x1080 high in the zone 84-98 FPS average, p5 55-65, no frame over 50 ms on a free GPU; rest of the map -0.7 % / +0.3 %; +45 MB; load +0.1..1.0 s; numbers, tests and frames in `docs/RALLY_REPORT.md` and `docs/screenshots/rally/` |
