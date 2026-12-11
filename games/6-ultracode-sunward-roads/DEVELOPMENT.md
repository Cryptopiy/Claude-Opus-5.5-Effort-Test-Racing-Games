# Sunward Roads — Development notes

Original open-world arcade-sim racing game on long countryside roads, built in Godot 4.7.2 with
project-owned procedural world generation and Blender-authored (via MCP) vehicles and props.
No Forza names, assets, maps or UI artwork are used; Forza Horizon 5 was only a feature-scope reference
(see `RESEARCH_NOTES.md`).

## Toolchain (verified)
| Item | Value |
|---|---|
| Engine | Godot `4.7.2.stable.official.ed1daf0bf`, Forward+, D3D12, Jolt Physics |
| Godot console | `W:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe` |
| Blender | 5.2.2 LTS, driven only through the MCP server `blender-opus55-ultracode` (`.mcp.json`: `uvx mcp-for-blender --port 9882`), tools `mcp__blender-opus55-ultracode__*` |
| Master .blend | `<project>\Opus55ForzaUltracodeEffort.blend` — path verified through a read-only MCP call (`bpy.data.filepath`) before any change; byte-identical backup in `backups/blender/` (SHA-256 `269f49a0…1922`) |
| Git | 2.51.1; repository initialised in the project folder |
| Machine | RTX 5070, Ryzen 7 5700X3D, 64 GB RAM, Windows 11 |

Godot's own `.blend` importer is disabled in project settings (`filesystem/import/blender/enabled=false`): it had
spawned a Blender process to read the master file once during the first `--import`. That was read-only (no change to
the file), but the runtime must never depend on the master `.blend`, so everything goes through exported `.glb`.

## How to run
```
# game
Godot_v4.7.2-stable_win64_console.exe --path "<project>"
# re-import after asset changes (registers new class_name scripts too)
Godot_v4.7.2-stable_win64_console.exe --headless --path "<project>" --import
# after re-exporting a Blender prop kit: re-import, then pre-merge the kit props (runtime merging needs GPU readbacks)
Godot_v4.7.2-stable_win64_console.exe --headless --path "<project>" res://tools/bake_props.tscn
# compile check of every script (prints CHECK_OK n)
Godot_v4.7.2-stable_win64_console.exe --headless --path "<project>" res://tools/check_scripts.tscn
# regenerate data
... --headless --path "<project>" --script res://tools/setup_project.gd     # project settings + input map
... --headless --path "<project>" --script res://tools/make_game_data.gd    # cars/surfaces/upgrades .tres
... --headless --path "<project>" --script res://tools/bake_world.gd        # terrain + roads (~95 s)
# automated tests / QA
... --headless --path "<project>" res://tools/tests/drive_test.tscn --fixed-fps 120 -- --car=all
... --headless --path "<project>" res://tools/tests/vehiclebody_compare.tscn --fixed-fps 120
... --path "<project>" -- --qa=shots --targets="Sunward Festival;Ironcrest Pass" --views=0,1
... --path "<project>" -- --qa=drive --road=ring --speed=110 --minutes=12 --drive-shots=8
... --path "<project>" -- --qa=garage
```
Always wrap tool runs in `timeout`: a script error inside a `--script` SceneTree tool leaves Godot running forever.

## Windows build (exe)
```
Godot_v4.7.2-stable_win64_console.exe --headless --path "<project>" --export-release "Windows Desktop" build/windows/SunwardRoads.exe
```
Needs the 4.7.2 export templates (`%APPDATA%/Godot/export_templates/4.7.2.stable`). The preset (`export_presets.cfg`)
embeds the pack, so `build/windows/SunwardRoads.exe` (~145 MB) runs on its own (no console window; the log is in
`logs/godot.log` under the user-data folder below). `build/` is gitignored.
The world data is read as raw files, so the preset adds `data/world/*` and `data/events/*.json` through its include
filter, and the PNGs in `data/world/` carry `importer="keep"` `.import` files (a `.gdignore` there would leave the
folder out of the export). Player data (settings, saves, logs) lives in `%APPDATA%/Godot/app_userdata/Sunward Roads/`;
test runs (`Settings.test_run`) never write the settings file. QA modes work on the exe too:
`SunwardRoads.exe --audio-driver Dummy -- --qa=teleports` (verified on the exported exe: 30/30 OK). In the exe,
`res://qa_output` resolves next to the exe, so run screenshot/report modes from the editor build instead.

## Controls (Input Map, set by tools/setup_project.gd) — keyboard + mouse only
Gamepad support is intentionally not provided (user decision during development).

| Action | Key |
|---|---|
| Throttle / brake-reverse / steer | W / S / A D (or arrow keys) |
| Handbrake | Space |
| Gear up / down (manual gearbox) | E / Q |
| Horn / headlights | H / L |
| Reset to road | R |
| Rewind (hold) | Backspace |
| Camera cycle / look back / free look | C / B / hold right mouse button + drag |
| Console | ` (backtick) or F10 |
| Garage menu | F1 or Tab |
| Debug / benchmark menu | F2 |
| Map | M |
| HUD / telemetry | F3 / F4 |
| Photo mode / screenshot | P / F12 |
| Pause | Esc |

## Architecture
```
scripts/core      Game (service registry + gameplay API), Settings (user://settings.cfg), SaveGame (user://save.json)
scripts/main      main.gd (builds everything, spawn/respawn/teleport), qa_director.gd (CLI automation)
scripts/vehicle   CarData / SurfaceData / UpgradeData resources, CarController (physics), CarFactory (glb -> car),
                  CarVisuals (paint/lights/steering wheel), CarInput, Tuning (upgrades + tuning -> effective data)
scripts/camera    CameraRig (chase near/far, hood, bumper, cockpit, free look, shake)
scripts/world     WorldLayout (hand-authored layout data), WorldGen (seeded generator), WorldData (baked data runtime),
                  RoadNetwork (roads, junctions, spatial hash), TerrainStreamer, RoadBuilder, World, MapRenderer
scripts/traffic   RoadFollower (lane following driver) + traffic system
scripts/env|ui|audio|fx|activities   see docs/SYSTEM_CONTRACTS.md
data/             cars/*.tres, surfaces/*.tres, upgrades/*.tres, world/* (baked), events, traffic, weather
assets/           shaders (car paint, terrain, road, water, tunnel, ...), imported/*.glb (Blender exports)
tools/            setup/data/bake tools, Blender scripts (tools/blender), tests, workflows
```
Optional subsystems are created by `main.gd` from script paths, so the game runs (degraded) while one is missing.
All cross-system calls go through the `Game` autoload; the binding contract for every subsystem is
`docs/SYSTEM_CONTRACTS.md`, the Blender/Godot asset contract is `docs/ASSET_CONVENTIONS.md`.

## Vehicle physics decision: raycast controller on Jolt RigidBody3D
Prototype comparison (`tools/tests/vehiclebody_compare.gd`, same Kestrel R4 mass/geometry/power, same manoeuvres):

| Metric | VehicleBody3D (typical params) | Project raycast controller |
|---|---|---|
| 0-100 km/h | 2.53 s (no traction/drivetrain model, unrealistic) | 6.02 s |
| Double lane change at 200 km/h, max body roll | 61.4° (nearly rolled over) | 1.2° |
| Lane change max body slip | 0.0° (friction-slip clamp, no slip dynamics) | 4.5° |
| Aero drag / downforce, surfaces, assists, diff | none built in | data-driven |

VehicleBody3D could be tuned further, but it has no gearbox, differential, aero, tyre slip curves or per-surface grip,
and its lateral friction cap makes drifts and high-speed stability hard to control. The project controller
(`scripts/vehicle/car_controller.gd`) runs at 120 Hz in `_integrate_forces`:
- one ray per wheel (start at tyre top at full bump), spring + bump/rebound dampers + progressive bump stop, anti-roll bars
  as load transfer;
- tyres: slip-angle lateral curve (rise to peak, fall to `slide_grip`) and force-request longitudinal model inside a softened
  friction ellipse; wheel spin / lock reduce lateral capacity (power oversteer, handbrake turns); load sensitivity;
  per-surface grip for road vs off-road tyres and wetness (`SurfaceData`);
- engine torque curve (Curve resource), rev limiter, engine braking, auto/manual gearbox with shift cut, smoothed pedal
  demand (keyboard taps read as part throttle) and direct kick-down to the target gear,
  FWD/RWD/AWD with limited-slip split and AWD centre coupling, reverse engagement;
- drag + front/rear downforce, rolling resistance, top-speed governor;
- assists: TCS (torque cap at traction limit), ABS, STM (yaw-rate excess damping), steering assist (speed-sensitive lock +
  counter-steer help), always-on slide catcher above 12° body slip; air control self-righting; CCD; impact detection + damage.

## Drive-test numbers (automated, `tools/tests/drive_test.gd`, flat asphalt, assists on, 120 Hz)
Run 2026-10-24 ~07:30 with every car's final Blender model (wheel positions from the exported JSON) and the final
gearbox logic:

| Car | 0-100 s | 0-200 s | Top km/h | 100-0 m | Skidpad g | 200 km/h* lane change | Jump landing (2.6 m ramp @110) | Gravel 0-100 s | Drift hold s (of 6) |
|---|---|---|---|---|---|---|---|---|---|
| Kestrel R4 | 6.03 | 21.25 | 242.4 | 43.3 | 0.97 | stable, 4.5° @200 | upright, 9.5° max tilt | 9.24 | 0.00 (grip) |
| Aurelia Saloon | 8.00 | 42.14 | 215.3 | 47.9 | 0.85 | stable, 5.3° @185 | upright, 6.9° max tilt | 10.63 | 0.00 (grip) |
| Brute 68 | 6.43 | 20.37 | 228.5 | 45.6 | 0.85 | stable, 5.6° @197 | upright, 9.0° max tilt | 11.88 | 5.24 |
| Sora S2 | 5.29 | 17.53 | 255.2 | 39.7 | 1.00 | stable, 5.0° @200 | upright, 8.6° max tilt | 9.44 | 5.40 |
| Castellan GT | 4.85 | 12.17 | 318.7 | 38.2 | 1.03 | stable, 3.8° @200 | upright, 10.1° max tilt | 9.26 | 5.22 |
| Vortex X | 2.55 | 6.89 | 346.4 | 39.1 | 1.13 | stable, 2.7° @200 | upright, 8.4° max tilt | 4.06 | 0.00 (grip) |
| Granite RS | 3.97 | 18.57 | 219.9 | 51.6 | 0.84 | stable, 6.1° @189 | upright, 10.9° max tilt | 4.63 | 0.81 |
| Ridgeback SX | 5.61 | 42.16 | 205.2 | 56.0 | 0.73 | stable, 6.5° @177 | upright, 5.4° max tilt | 6.02 | 0.00 (grip) |
| Hauler 2500 | 5.45 | - | 198.1 | 50.6 | 0.75 | stable, 6.3° @170 | upright, 2.6° max tilt | 6.13 | 2.19 |
| Lark Roadster | 9.27 | - | 164.0 | 50.5 | 0.76 | stable, 8.3° @141 | upright, 9.3° max tilt | 13.32 | 4.50 |
*or 85 % of top speed for slower cars. Drift hold = seconds within 15-55° body slip during a 6 s scripted drift (assists off);
FWD/AWD-grip cars do not hold power slides by design. Top speeds are the asymptote of a 150 s full-throttle run.
Extra checks in the same run: no gear changes while airborne (all cars); an 80 km/h cruise settles in a high gear
(3rd-6th depending on the gearbox) at 38-48 % of the redline with no gear hunting; queued manual double-taps all
register; releasing rewind at speed resumes in 4th/5th at road-speed rpm (no drop to 1st). After playtest round 2 a
`keyboard` test emulates binary W taps: holding ~100 km/h by tapping causes 0 hold shifts on all 10 cars at 40-58 % of
the redline (it used to hunt 10-26 shifts in 20 s), and flooring from a cruise kicks down straight to the target gear
(one 0.17 s shift cut). Launch, top speed, skidpad and drift numbers above were unchanged by that fix; braking moved by
up to 0.7 m.

## World generation
`WorldGen` (seed 20261023) bakes `data/world/` in ~95 s:
- natural terrain: domain-warped region masks (Verdant Vale farmland, Ironcrest Highlands ridged peaks rising north, Ochre
  Mesa plateau with terraced mesas, Saltwind Coast beaches/cliffs/cove/headland/estuary), river channel with floodplain,
  Mirror Lake basin (level from rim heights), two carved canyons, the Ember Spur ridge (tunnel), natural edge walls;
- roads: hand-authored control points (`WorldLayout.ROADS`) -> centripetal Catmull-Rom -> single-octave meander masked on
  tight curves and switched off inside `NO_MEANDER_ZONES` (hairpins, tunnel) -> 3 m resampling -> terrain profile
  (smoothed, water clearance, junction aprons, grade limit per class, vertical-curve smoothing) -> bridge flags (>12 m above
  ground or over water) and tunnel flags (only inside `TUNNEL_ZONES`) -> banking from curvature (zeroed around junctions);
  child roads snap their ends onto parent roads; while a child overlaps its parent (acute junctions run alongside for
  15-25 m) its heights follow the parent's surface at the nearest point, so no lip forms on either road;
- carving: per road segment, weighted blend of the road height into the terrain with a flat apron and slope-dependent
  falloff (cuttings and embankments), bridge spans only lower terrain under the deck, tunnel portals become holes;
- maps: surface ids (4 m), road distance (4 m), region weights (8 m), minimap image, debug image `qa_output/world_debug.png`.

Current network: **26 roads, 41.75 km**, the **Sunward Ring loop 20.26 km** (12 bridges, the Ember Spur tunnel, no curve
tighter than 20 m radius, max grade 10.3 %), Sunward Expressway (4-lane, 3.6 km), regional/mountain/street roads and
gravel/dirt/sand tracks. `tools/check_crossings.py` reports 0 unintended crossings; `--qa=roadcheck` finds a road
collider within 0.45 m under every 3 m sample of every road (the only exceptions are the three jump ramps placed on
roads on purpose).

Runtime: `TerrainStreamer` splits 4096 m into 32x32 chunks of 128 m with 4 LODs (2/4/8/16 m) built on the
WorkerThreadPool and committed under a 4 ms per-frame budget (work list sorted once per focus update, not per frame),
skirts hide LOD seams, coarse LODs use the minimum height near roads so terrain never covers the asphalt; colliders are
streamed within 230 m of physics focus points (player and physics traffic) as `HeightMapShape3D` (0.5 ms to create)
except the two tunnel-portal chunks, which need a trimesh with holes. Teleports call `World.refocus()` so readiness
checks immediately describe the new location. `RoadBuilder` generates road meshes with procedural markings (`road.gdshader`: rural, highway,
street, dirt/gravel/sand styles; wetness puddles), trimesh colliders tagged with surface metadata, guard rails where
embankments drop, delineator posts, curve chevrons, drainage culverts (pipe + headwalls where an embankment crosses a
dip), junction corner fillets and direction signs, bridge parapets/decks/piers, the tunnel tube with lamps and portals.
Road furniture is built in ~360 m pieces so each piece's visibility range is measured from its own bounds.
Barriers (guard rails, bridge parapets, the tunnel tube) live on physics layer 6: car bodies collide with them, but the
wheel rays only see drivable surfaces, so a wheel that ends up above a barrier after an impact cannot lift the car over it.

**Float precision:** the playable map spans +-2048 m around the origin. At 2048 m a 32-bit float resolves 0.24 mm, three
orders of magnitude below anything visible or relevant to the 120 Hz physics, so no origin shifting is used. Roads reach
up to 1.86 km from the origin; QA laps and screenshots out there showed no visible jitter in the car, camera or terrain.
A far horizon terrain ring (64 m grid out to 8 km) and a sea plane/river/lake water shader complete the view.

## Subsystems (implemented in parallel against docs/SYSTEM_CONTRACTS.md, integrated by the lead)
- **UI** (`scripts/ui/`): `ui_root.gd` builds the HUD (speedo/tach cluster with redline, gear, TCS/STM/ABS lamps,
  surface + damage, region popups, toasts, activity panel + result banner, FPS/coords readout, controls hint),
  rotating circular minimap with vector roads/POIs/activities/GPS route, full world map (pan/zoom, waypoint by click,
  fast travel with fade), A* GPS over the road graph plus a 3D chevron route ribbon, F4 telemetry (g-g plot, per-wheel
  load/slip/surface). Menus: console (` / F10, history, tab completion, all spec commands), garage (cars / paint /
  upgrades / tuning with before/after stats and live preview), debug/benchmark (teleports, time/weather/traffic/assists,
  60 s auto-drive benchmark), pause/settings (graphics, audio, units, save/load, controls), photo mode (free camera,
  FOV/DOF/exposure/roll, time/weather, PNG capture). Keyboard + mouse only.
- **Environment** (`scripts/env/`): custom sky shader (gradient, sun/moon/stars, animated clouds), sun arc + moon light,
  AgX tonemapping, bloom, SSAO, fog with aerial perspective, volumetric fog in fog/storm, 5 weather presets
  (`data/weather/*.tres`) with 25 s blends, rain/snow/dust particles, lightning, wetness (grip via `CarController.wetness`,
  road/terrain puddles, water storminess, wet paint), regional tints, tunnel detection, pooled street/tunnel lamps,
  automatic headlights, quality presets 0-3 (SDFGI measured and left off).
- **Audio** (`scripts/audio/`): threaded engine synthesiser per car profile (firing frequency from rpm x cylinders,
  load-dependent timbre, V8 burble / V12 / flat-4 / diesel-style), turbo spool + blow-off, overrun pops, limiter, shift
  clunks, reverse whine, per-surface tyre squeal/crunch/rumble, wind, suspension thumps, impacts, two-tone horn, rain on
  roof, region ambience beds (birds, wind, cicadas, surf, gulls, crickets), thunder, tunnel reverb. All generated in code.
- **Vehicle effects** (`scripts/vehicle/car_effects.gd`, `scripts/fx/`): tyre smoke, surface-coloured dust, rain spray,
  snow powder, ring-buffer skid marks, exhaust puffs and backfire flames synced to audio pops, impact/scrape sparks,
  dirt build-up and wash-off on the paint, brake-disc glow.
- **Dressing & settlements** (`scripts/world/dressing*.gd`, `settlements.gd`, `prop_library.gd`): per-chunk threaded
  MultiMesh vegetation with visibility ranges and far meshes, biome rules per region, grass ring around the camera,
  pooled trunk/rock colliders, settlements at every POI (437 props, turbines, lighthouse beam, festival lights).
  `PropLibrary` loads the Blender kits and falls back to procedural placeholders until they exist.
- **Traffic** (`scripts/traffic/`): `LaneGraph` built from the baked roads at startup (right-hand lanes, per-road speed
  limits with +-10 % driver variation, curve/crest speed profiles, junction connectors with stop lines and priorities:
  side roads give way, left turns yield to oncoming traffic). `TrafficManager` runs a pool of six vehicle types
  (hatch, van, lorry, coach, tractor on farm roads, pickup) as **full physics** `CarController`s within 150 m of the
  player (max 12, driven by `RoadFollower` pure pursuit with following distance, obstacle/player/rival braking and
  give-way logic) and as **kinematic** merged-mesh visuals out to ~700 m (half-rate updates beyond 350 m); nothing
  beyond 750 m. Promotion/demotion keeps position, heading, speed and gear. Spawns happen 250-650 m away, outside the
  view (or hidden by terrain / > 520 m), density = 30 x setting x region factor x night factor, capped at 9 vehicles/km.
  Crashes put a car into hazard mode (brake lights blinking), then it crawls back to its lane or becomes a wreck that
  despawns out of view; blocked cars honk and flash; light taps only cause a shunt (straight-line braking), not a spin.
  Parked cars line the village streets and follow their slope. Lane changes overtake on the 4-lane expressway, also
  around a stopped player. Spawns are weighted by lane-km with a forward bias and recycle far cars; restricted types
  (tractor, lorry, coach) only use lanes from which an allowed exit exists. Kinematic cars within 175 m carry colliders;
  the nearest 12 within 150 m run physics. Lights follow `lights_needed()` and tunnels. A respawned player is placed in
  a gap and approaching traffic makes way. Update cost 0.3-0.8 ms per frame.
- **Activities** (`scripts/activities/`): 40 events placed on the network by `EventPlanner` (`tools/make_events.gd` ->
  `data/events/events.json`): 6 speed traps, 4 speed zones, 4 drift zones (chains, combo, banking), 3 jump ramps with
  long-jump scoring, 2 checkpoint road races with 3 AI rivals (grid countdown, ordered checkpoints, wrong-way / missed
  checkpoint handling), the 20.26 km Sunward Ring time trial (13 checkpoints) and 20 festival-flag collectibles.
  Started by driving through the start gate; HUD panel, result banner with medals/stars, personal bests and credits
  (saved). Respawning during an event returns the car to that event's road. Race rivals plan corners, pass in the travel
  half, recover out of view when they leave the route and get terrain colliders far from the player; races and zones
  freeze while a menu is open; rewind is off during races and cancels a zone/jump attempt.

## QA tooling
All test launches are silent: `Settings.test_run` is set when Godot is started with a test scene, a `--script` tool or a
`--qa` mode, and the master bus is then muted (a normal launch of the game keeps its sound). `--audio-driver Dummy`
can be added to any command as well.

| Tool | Purpose |
|---|---|
| `tools/check_scripts.tscn` | compile check of every script (`CHECK_OK n`) |
| `tools/tests/drive_test.tscn` | automated drive tests (table above) |
| `tools/tests/vehiclebody_compare.tscn` | VehicleBody3D vs raycast controller |
| `tools/check_crossings.py` | finds unintended at-grade road crossings in the baked network |
| `-- --qa=roadcheck` | raycasts every road sample against the road colliders; grade/radius stats |
| `-- --qa=teleports` | teleports to every target and checks the car settles upright on a road |
| `-- --qa=drive --road=ring ...` | QA autopilot lap with FPS / frame-time / memory / node logging |
| `-- --qa=spot --road=<id> --s=a,b` | screenshots at arbitrary road positions |
| `-- --qa=edges --list=ring@300;J@2;E@lighthouse;B@ring --tag=x` | low close-ups of road edges: `R@road:s`, `J@n` junction mouth, `E@id` dead end, `B@id` bridge start (use with `--time=` / `--weather=`) |
| `-- --qa=shots / garage` | screenshots at targets / of every car (chase + cockpit) |
| `tools/tests/core_fix_test.tscn` | in-game regression checks for the review fixes (menu hold, tunnel rebuild, headlights, rewind, g spike, dirt, look-back, streamer readiness, braking line) |
| `tools/tests/final_validation.tscn` | Section 15.3 checklist: spawn on road, console, traffic, weather/time, all 10 cars drivable with their Blender model, save/load (`-- --shots=<dir>` for screenshots) |
| `tools/tests/stuck_probe.tscn` | vehicle diagnostics: standing starts with per-wheel logs, barrier impacts, race start sequence |
| `-- --qa=culverts` | lists and photographs the procedural culverts |
| `tools/tests/fix2_world_verify.tscn -- --only=forest,river,verge,sky,tunnel,kerb,mirror,lamps` | world regression checks from the playtest fixes |
| `tools/tests/fix2_ui_verify.tscn -- --part=<part>` | UI regression checks (benchmark, tach, maps, units, paint, console, GPS, banners) |
| `tools/tests/env_regression_test.tscn -- --env-test=all` | tunnel lighting / dry tunnel / dust / lightning checks |
| `tools/tests/fix2_activities_{ramps,grid,jumproll,discovery}.tscn` | jump ramps both directions, race grid on the road, roll-off jumps, discovery |
| `tools/tests/traffic_test.tscn -- --scenario=merge|solid|lodswap|lights|parked|overtake|climb` | traffic regression scenarios (in addition to junction/ring/expressway/block/crash/sweep) |
| `tools/tests/fix3_activities_rivals.tscn -- --scenario=race|tunnel|overlay|rewind|units|jump` | race rivals (corner planning, passing, recovery, tunnel), overlay freeze, rewind rules, imperial units, jump result |
| `tools/tests/drive_test.tscn -- --car=all` (incl. `keyboard`) | handling numbers plus a keyboard-throttle gearbox check (binary W taps: no gear hunting) |
| `tools/bake_props.tscn` | pre-merges the Blender kit props and their trimesh collision shapes |
| `tools/tests/fix4_settlements_verify.tscn -- --only=data,staticgap,colgap,ruin,props,fuel,signs,lamps,shots` | settlement colliders match the visible meshes, fuel ramps, signs off the road, lamps |
| `tools/tests/dressing_far_lod_test.tscn` / `dressing_rock_drive_test.tscn` | forest far-LOD transition (FAR_LOD_OK), rock/cactus colliders when driven into (ROCKS_OK) |
| `tools/tests/fix4_vehicle_verify.tscn -- --part=brakeline|downshift|reverse` | braking line at junctions, over-rev downshift refusal, reverse limiter |
| `tools/tests/fix4_ui_shots.tscn -- --part=f12|hidden|photo`, `fix4_ui_pipewarm.tscn -- --start=festival|seabreak|coastfuel [--nowarm]` | async screenshots, pipeline warm-up (first-sight stalls) |
| subsystem tests | `tools/tests/ui_*`, `fx_*`, `audio_*`, `env_*`, `dressing_*`, `traffic_*`, `activities_*` |

## Blender workflow
See `docs/ASSET_CONVENTIONS.md`. Cars are generated by `tools/blender/car_kit.py` (parametric loft body builder +
wheels/interior/lights/sockets helpers) driven by one script per car in `tools/blender/cars/`, executed inside the
verified Blender instance through `execute_blender_code`, visually checked with the MCP `look` tool and hero renders
(`docs/blender_cars/*.png`), saved into the master file and exported as `.glb` to `assets/imported/cars/` with a JSON
of measured dimensions in Godot coordinates. Godot builds the drivable car at runtime from the glb (`CarFactory`).
`tools/blender/mcp_call.py` is a stdio client for the same MCP server (it launches the `.mcp.json` entry,
`uvx mcp-for-blender --port 9882`, and calls `execute_blender_code` / `look` / `get_scene_info`); it was used for the
prop kits after the host session lost its attached connection to that server.

## Performance (final clean run, 1920x1080, traffic 0.6, nothing else running)
QA autopilot over 28.3 km (1.4 Sunward Ring laps, 26 min): 139 FPS average, 5 s samples median 142 / p5 88 / min 79,
10 of 217,225 frames over 33 ms, memory 395 MB at start and 428-466 MB after warm-up without growth, 6,800-7,070
nodes, up to ~5,900 draw calls. Cold start to a streamed spawn area ~12.4 s. Log: `qa_output/final_perf_lap.log`
(qa_output is not committed).

After the graphics pass (task 4; "high", 1920x1080 windowed, vsync off, default traffic, ring autopilot at
110 km/h): 3.2-minute runs 121.8-127.4 FPS avg, p5 88.7-99.2 (before: 103.5-109.0 / 79.4); a 15-minute lap
(16 km) 124.7 FPS avg, p5 81.7, 1 frame over 33 ms (50 ms shader specialisation at the start, present before),
up to ~5,300 draw calls, 450-490 MB. Presets low / medium / high / ultra: 225 / 150 / 122-127 / 97 FPS. Details,
per-segment numbers and the run-to-run spread: `docs/GRAPHICS_REPORT.md`. Every drive now logs each frame over
33 ms with its pipeline compilations and GPU / CPU time (`[qa] hitch ...`).

## Known limitations (living list)
- Sea level water is a flat plane (no shoreline wave geometry).
- Race rivals are good but not flawless: in rare runs a rival still touches the player once (1 contact in 1 of 3
  `fix3_activities_rivals --scenario=race` runs in the final regression).
- Buildings on slopes keep their ground floor level with the uphill side, so on the downhill side up to ~2.3 m of
  foundation shows (e.g. a Highmoor chalet door about 1.2 m above the grass, without steps).
- 8 of 92 junction direction signs are omitted because every candidate spot is on or beside a bridge.
- Seabreak Diner has no lamp posts (both candidate spots are too close to the water).
- The QA autopilot (not the player) occasionally needs its stuck-recovery in dense traffic.
- The QA tools' frame-time numbers use the process delta, which saturates at about 85 ms; longer stalls need
  wall-clock measurement (see `fix4_ui_pipewarm.tscn`).
- Gamepad input and any further audio work were dropped at the user's request.

## Forest undergrowth and road edges (task 2)

- `Rules.forest_amount()` (dressing_rules.gd) mirrors the per-region tree masks; `build_grass` uses it for denser, taller,
  darker tufts between trees (fading out at forest edges and within 6 m of roads). Level 0..7 + seed live in the grass
  instance custom `.a`. `grass.gdshader` takes the ground colour from the average terrain textures and thins far tufts.
- Road edge: `assets/shaders/road_verge.gdshaderinc` holds the verge colours shared by `road.gdshader` (dust, grit, soil,
  skirt) and `terrain.gdshader` (verge ground); re-measure `VERGE_TEX_MEAN` when the dirt/gravel textures are regenerated.
  Road meshes carry vertex colour r = edge strength (0 near junctions), g = bridge-deck end fade, b = dead-end apron.


## Graphics (task 4)

Report: `docs/GRAPHICS_REPORT.md` (what changed, costs, checks, open points); baseline and plan:
`docs/GRAPHICS_AUDIT.md`; before/after pairs: `docs/screenshots/graphics_after/`.

- Textures: `python tools/make_pbr_library.py [set ...]` regenerates the procedural PBR library
  (`assets/textures/pbr/`, docs/ASSET_CONVENTIONS.md), then `--headless --import`.
- Tree LODs: `python tools/gfx/bl.py tools/blender/props/nature_lod.py "'STEP': 'all'"` (runs inside the open
  Blender master file through the MCP client), then `--import` and `res://tools/bake_props.tscn`.
- Settings: `aa_mode`, `upscaler`, `sharpness` next to `quality` / `render_scale` (pause menu, F2, N panel, console
  `gfx`). Expensive features per preset live in `scripts/env/graphics_quality.gd`.
- QA (all after `--`, add `--set=quality=N --set=fullscreen=false --set=vsync=false --set=render_scale=1.0` and
  `--resolution 1920x1080` before `--` for comparable runs; `--set=` overrides are never saved):

| Mode | Purpose |
|---|---|
| `--qa=matrix [--locs=vale,mesa] [--combos=13:clear,19:clear] [--mviews=chase,side,wide,hood,cockpit,bumper] --shot-dir=res://...` | fixed screenshot matrix, `<loc>_<view>_t<hh>_<weather>.png` |
| `--qa=gpuprof [--locs=] [--frames=] [--cases=]` | GPU time of the 3D viewport with one feature changed at a time (incl. AA / FSR cases) |
| `--qa=drive --road=ring --speed=110 --minutes=3.2 --report=res://....json` | benchmark lap: avg / median / p5 / p1 FPS, frames > 33 ms, GPU / CPU render time, memory |
| `--qa=gfxmenus --shot-dir=` | screenshots of the graphics rows in the pause menu, F2 menu and N panel |
| `--qa=garage --time=13 --weather=clear` | every car, exterior + cockpit |

- `tools/gfx/gd.py <timeout s> <log> <godot args>` runs Godot with a timeout and `--audio-driver Dummy`;
  `tools/gfx/sheet.py sheet|pair|crop` builds comparison sheets; `tools/gfx/regress.py [names]` runs the regression
  set used for this task (check_scripts, env_regression, final_validation, roadcheck, teleports, fix2_world_verify,
  fix4_settlements_verify, dressing_*, traffic lodswap / lights, pedestrians).

### Pedestrians (task 3)

`Godot_console.exe --path . --audio-driver Dummy res://tools/tests/pedestrians_verify.tscn -- --part=all` drives the car at 30/80/160/350 km/h at a
walker, jogger, seated person and cyclist (plus a control run without a person, because forced 350 km/h produces background
impact signals) and spawns the car on a person; prints `[ped] PASS|FAIL` and `failures: N`. Console command: `pedestrians <0..1|on|off>`.

## Velmora city (task 5)

Design contract: `docs/CITY_DESIGN.md`; result, numbers and known issues: `docs/CITY_REPORT.md`.

- Code: `scripts/city/` (`city.gd` = `Game.city`, `city_layout.gd` districts / nodes / teleports, `city_plan.gd` and
  `city_gen.gd` the street plan in world generation, `city_road_builder.gd` node surfaces, kerbs and markings,
  `city_signals.gd` signal plans, `node_control.gd` stop-line decisions for traffic, `city_transit.gd` bus line,
  `city_buildings.gd` + `city_mesher.gd` + `city_items.gd` runtime buildings, furniture, lenses and beacons).
  Pedestrian city paths: `scripts/pedestrians/city_walks.gd`.
- Data: `data/city/city.json` (baked blocks, items, lenses), merged chunks `assets/imported/city/merged/`, kit
  `assets/imported/props/city_kit.glb`. `export_presets.cfg` includes `data/city/*.json`.
- Re-bake: `tools/bake_world.gd` (roads, terrain with the city pedestal), then `tools/bake_city.gd` (blocks and
  chunks). Blender sources: `tools/blender/city/*.py` and `tools/blender/traffic/{taxi_city,bus_city,garbage_truck}.py`.
- Tests (all with `--audio-driver Dummy`, wrapped in a timeout):
  - `res://tools/tests/city_verify.tscn -- --part=world|zones|signals|colliders|all`;
  - `res://tools/tests/traffic_test.tscn -- --scenario=city_lights|city_gridlock|city_roundabout|city_bus|city_parked|city_soak [--minutes=20]`;
  - `res://tools/tests/pedestrians_verify.tscn -- --part=crossing|crowd|plaza|signals|all`;
  - city benchmark: `-- --qa=drive --road=rt_night_run --speed=60 --minutes=3` (any road or route id works).
- QA views: `-- --qa=cam --cams="name@x,z,h>tx,tz,th;..." --time=22.5` (height relative to the ground).
- Numbers (1600x900, q2): city route 80.4 FPS avg / p5 60.5, ring q2 116.6 / 85.0 (before 118.4 / 83.4).
- Known limitations: see `docs/CITY_REPORT.md` (city average at the budget edge, weather matrix not shot,
  bright glass towers at night).

## Police (task 6)

Design contract: `docs/POLICE_DESIGN.md`; result, numbers and known issues: `docs/POLICE_REPORT.md`; API:
`docs/SYSTEM_CONTRACTS.md` "Police".

- Code: `scripts/police/` (`police_manager.gd` = `Game.police`: states, wanted level, arrest and escape;
  `police_ctx.gd` shared state; `police_unit.gd` one police car; `police_drive.gd` + `police_path.gd` +
  `police_router.gd` the driver (road graph far away, free pursuit near, off-road); `police_tactics.gd` roles, PIT
  and nudges; `police_spawner.gd` spawn and retire out of view; `police_witness.gd` violations with range and line
  of sight; `police_patrols.gd` patrols and radar posts; `police_hideouts.gd`; `police_roadblocks.gd` +
  `police_props.gd` + `police_spikes.gd`; `police_heli.gd`; `police_lights.gd`; `police_economy.gd` +
  `police_fines.gd` + `police_level.gd`; UI: `police_hud.gd`, `police_hud_view.gd`, `police_hud_blips.gd`,
  `police_report.gd`; `police_console.gd`; `police_qa.gd` a chase for QA runs of the game itself).
- Data: `data/police/level_1..5.tres`, `data/police/fines.tres`, `data/police/cars/police_*.tres` (CarData of the
  three cars). Assets: `assets/imported/police/*.glb`, shaders `assets/shaders/police_*.gdshader`. All of it is
  loaded as resources, so `export_presets.cfg` needs no extra include filter.
- Blender sources: `tools/blender/police/*.py` (collection `SUNWARD_GODOT/Police` of the master file; back-up in
  `backups/blender/` before the first write).
- In the game: setting "Police: Off / Rare / Normal / Often" (pause menu and F2), console `police on|off`,
  `police <1..5>`, `police clear`, `police bust`, `police roadblock`, `police heli`. No sirens: sound is untouched.
- Police is off in test and benchmark runs (`Settings.test_run`, `Game.benchmark_mode`, every `--qa=...`); a test
  switches it on with `Game.police.set_ambient(true)` and `--police=on` does the same from the command line (used
  for the A/B benchmark of the patrols).
- Tests (all with `--audio-driver Dummy`, wrapped in a timeout, one at a time):
  `res://tools/tests/police_verify.tscn -- --part=<name>` with
  `detect` (every violation, with and without a witness), `rules` (events, radar zones, the loopholes a chase
  closes), `levels` (`--only=<n>` one level, `--trace=1` a line per unit every two seconds with what cuts its
  line of sight), `chase` (`--where=highway|city|ring|dirt|mountain|all`), `bust`, `escape` (level 2 on the expressway; `--level=`,
  `--car=`, `--speed=`, `--road=`, `--lead=<m>`, `--gap=<km/h>` and `--rb=<s>` try other levels, cars and roadblock
  intervals), `search`, `hideouts`
  (tunnel, viaduct, forest, alley, yard), `roadblock` (`--where=highway|ring|mountain|city`), `spikes`, `heli`,
  `peds`, `traffic`, `soak` (`--secs=900`), `perf` (`--where=open|city --secs=60`; every leg prints where the frame goes, `--legs=off,chase` runs a part of
  it), `hud`, `console`, `rails` (a far
  patrol carried along its lane, a frozen post; a driver that stands behind a standing car with the oncoming
  lane blocked further on must get round both, and a driver that faces the wrong way on the two-lane ring road must turn round within
  the road and its verges; `--trace=1` logs both twice a second), `cost` (what ambient units cost with the player parked:
  `--legs=none,post,post_far,cruise2,cruise2_far`, `--trace=1`; `--rounds=<n>` repeats the legs interleaved and
  prints mean and spread of the difference to `none`; more legs isolate one cost each: `post_far_noblips`,
  `post_far_nomgr`, `post_far_bare`, `none_redraw`, `none_dot`, `none_dot_rect`, `none_dot_tex`).
  `chase --trace=1 --tag=<name>` also writes `<place>_trace.csv` (a row per unit every 0.25 s: speed, wanted
  speed and why it is limited, lateral position with the chosen line in the column `across`; rows with uid -2
  are the traffic near a unit) and the log has a `[police] hit unit=...` line for every contact.
  `roadblock --trace=1` logs the fugitive twice a second on its way to the block (speed, state, lane, steer,
  stuck, wall), `bust --trace=1` logs the drive-off phase with the units near. The chase scenarios run real
  physics with traffic and scatter from run to run: run a failed scenario again before reading it as a bug.
  Options: `--hour=`, `--weather=`, `--traffic=`, `--car=`, `--tag=<name>` (frames go to
  `qa_output/police/<name>/<part>/`, for the rounds by night or in the rain). Prints `[police] PASS|FAIL ...` and
  `failures: N`; screenshots go to `qa_output/police/<part>/`.
- A chase without a test scene (also in the exported game): `-- --qa=drive --road=ring --police-qa=<level>[,<delay>]
  [--police-qa-out=<folder>]` forces that wanted level while the QA autopilot drives, prints `[police-qa] ...`
  every two seconds and saves three frames `police_qa_<n>.png`.
- `--police-prof` (any run): microseconds per tick of every part of the police logic, one line every ten seconds.
  It also prints how many units were full rigid bodies, carried on rails or parked frozen, and the physics tick.
- `--police-lawful` (with `--police=on`): violations are watched for as always but start no chase. The QA
  autopilot runs red lights in sight of a patrol; without this switch a "patrols, no chase" benchmark turns into
  a chase half-way.
- Before / after frame rates: `python tools/gfx/perf_batch.py <tag> [ring_900_q2 city_900_q2 ring_1080_high
  city_1080_high]` (reports in `qa_output/police/perf/<tag>/`, extra arguments through the environment variable
  `PERF_EXTRA`, e.g. `--police=on --police-lawful`). Single runs scatter by about 5 % on a PC with other programs open: compare
  back-to-back runs and average several.

## Calm interface (task 6, section 3A)

UI look: every HUD colour, size and text helper lives in `scripts/ui/ui_style.gd`, every menu one in
`scripts/ui/menu_style.gd`. One typeface, one accent (`ACCENT`, amber); `WARN` and `GOOD` only for state. Do not
hard-code colours or font sizes in widgets.

`--qa=uishots` (`scripts/main/qa_ui.gd`) renders the fixed HUD scenes and writes `coverage.txt/json` (per-widget
screen share) next to the shots; `--gps-road=<id>` forces a route. Before / after pairs are in
`docs/screenshots/ui_minimal/`. HUD screen share in ordinary driving: 10.47 % before, 1.75 % after (all measured
scenes 1.7-4.1 % after, 10.5-23.5 % before). Event markings in the world are thin posts with a strip
(`scripts/activities/gate_builder.gd`, `assets/shaders/activity_strip.gdshader`) instead of inflatable arches.

## Murkholm Fen rally zone (task 7)

Design contract: `docs/RALLY_DESIGN.md`; API: `docs/SYSTEM_CONTRACTS.md` "Rally zone".

- Code: `scripts/rally/` (`rally_layout.gd` the hand-authored layout, `rally_gen.gd` the bake side owned by
  `WorldGen` as `rally`, `rally_world.gd` = `Game.world.rally` water and zone queries, `rally_builder.gd` service
  park, sawmill, signs, ford gauges, corduroy logs, spectator areas, `rally_bridges.gd` timber bridges (called by
  `RoadBuilder`), `rally_ruts.gd` lasting ruts, `fen_dressing.gd` vegetation (called by `dressing_rules.gd`),
  `fen_ambience.gd` mist and fireflies, `rally_stage.gd` / `rally_cross.gd` the events, `pace_notes.gd` +
  `pace_hud.gd` the co-driver). Events: `EventPlanner._plan_rally` (`RALLY_STAGES`, `RALLY_JUMPS`, `RALLY_DRIFT`,
  `RALLY_FLAGS`). Surfaces: `data/surfaces/{mud,mud_deep,gravel_wet,planks,water_shallow}.tres`. Kit:
  `assets/imported/props/rally_kit.glb` from `tools/blender/rally/*.py` (collection `SUNWARD_GODOT/Rally`).
- Bake: the zone is part of the normal world bake (`tools/bake_world.gd`, then `tools/make_events.gd`). Inside
  `WorldGen`: `RallyGen.new()` in `_init`, `compute_levels()` in `generate()` (stream and pool levels from the
  overlaid ground) before the natural terrain, `apply()` in `natural_height()` (micro relief, bogs, stream channels, pools, the
  Wend riffle, levelled pads; returns its input outside `RallyLayout.ZONE`), the rally roads after every other road
  with `shape_profile()` per road (fords, timber bridges, jumps, mud dips, flags 16 / 32), then `record_roads()`
  (stage s-ranges and the feature list) and, from `bake_world.gd`, `bake_maps()` (`rally_surface.png`,
  `rally_mask.png`) and `meta()` (`world_meta.json` "rally"). The log prints `[rally] stage ...`, `[rally] N
  features`, `rally road <id> ... timber bridges n fords n` and `[rally] maps ...`. The zone outline keeps 40 m from
  the Ring, the Expressway and Pinewood Track, so the world outside it bakes identically.
- Editing `rally_layout.gd` (metres, X east, Z south; re-bake, then `make_events.gd`, `check_crossings.py` and
  `rally_verify --part=world` after every change):
  - stage: an entry in `STAGES` (`id`, `name`, `kind`, `road`, `from` / `to` points snapped to the nearest road
    samples, in the road's direction, `desc`) plus an entry with the same id in `EventPlanner.RALLY_STAGES` (title,
    start / finish trim, rivals); without the planner entry the stage is recorded but no event is made. The world
    test expects 3 stages of 2..3.5 km;
  - feature: an entry in `FEATURES` (`road`, `kind`, `at`): `jump` (`h`, `up`, `down`, `name`; add it to
    `RALLY_JUMPS` for a jump event), `mud` (`len`, `depth`, deep mud surface), `corduroy` (`len`, planks and log
    meshes), `rough` (`len`, ruts / mud surface). Names show in the pace notes;
  - stream: an entry in `STREAMS` (`id`, `name`, `hw`, `depth`, `bank`, `pts` from the source to the Wend) or a pool
    in `PONDS` (`splash: true` for a flat ford pool). Levels come from the terrain at bake time. Where a rally road
    crosses it the default is a ford (road `FORD_DEPTH` 0.3 m under the level, ramps at `FORD_GRADE`); list the
    point in `CROSSINGS` with `"kind": "bridge"` for a timber bridge (deck `BRIDGE_CLEAR` 1.7 m over the water).
    Streams and pools are matched by index with the baked meta: append, do not reorder.
- Tests (with `--audio-driver Dummy`, wrapped in a timeout, one at a time):
  `res://tools/tests/rally_verify.tscn -- --part=<name>`, prints `[rally] PASS|FAIL ...` and `failures: N` (exit
  code 1 on failure); frames go to `qa_output/rally/verify/<part>/`.
  - `world` (headless, data only): road lengths (>= 8 km), stages, feature counts (fords >= 4, timber bridges >= 2,
    jumps >= 3, mud baths >= 3, corduroy >= 2), streams and pools, the three entries, and the world outside the
    zone unchanged against a copy of the pre-rally bake in `qa_output/rally/world_before/` (`heights.bin`,
    `surface.png`, `road_dist.png`, `roads.json`): heights, maps, old roads and junctions, dressing outside the
    zone; plus fen forest and undergrowth counts;
  - `water`: ford depths, decks above the water, a drive through a ford (drag, splash, washed and wet paint, no
    water reset); `surfaces`: the new surfaces on the rally roads, tyre differences, rain softening, a mud bath
    drive (mud on the paint, clods, lasting ruts), a road car pulling out of deep mud from standstill;
  - `stages`: planned events, map markers and stage teleports, pace notes of every stage, a full SS2 run (countdown,
    rewind off, co-driver HUD, splits, medal, best run saved) and a second run with deltas, police in the fen;
  - `drive`: every stage and one rallycross lap on three cars (rally car, sports car, pickup) with a careful driver,
    nobody stuck; table in `qa_output/rally/drive_times.txt`; `--only=<stage name prefix>` (e.g. `--only=SS2`),
    `--cars=granite_rally,castellan_gt,hauler_2500`; fast with `--fixed-fps 60`;
  - `rivals`: Peatbowl Rallycross (3 laps, 3 rivals) and SS3 Sedgewallow with 3 rival crews;
  - `perf` (in a window, 1920x1080 high): drives the stage road for `--secs=` seconds (default 180), average, p5,
    p1, worst frame, memory; `qa_output/rally/perf_<tag>.json` (`--tag=`, default `fen`); passes at >= 80 FPS
    average, p5 >= 55, no frame over 50 ms. Every frame over 40 ms is listed as `perf slow frame: ...` (car position,
    process / physics ms, new nodes, draws, texture and buffer memory added that frame); `--wait=` seconds of standing
    before the drive (default 2) tells a place-bound spike from a time-bound one (this is how the one 55-78 ms frame of every
    run was found: the main world's reflection atlas, about 0.5 GB, allocated when the first tunnel probe entered the
    view beside the Ring; `main.gd` now allocates it behind the loading screen with a tiny probe, `AtlasWarmup`);
  - `look`: polish rounds of views x conditions, `--round=N --views=ford,bridge,mud,corduroy,jump,park,sawmill,rx,
    forest,crossroads,aerial --conds=7@clear,21.5@clear,...` (hour@weather), frames in `look_r<N>/`;
  - `shots`: the showcase stills and driving frames (ford splash, jump, mud, the muddy car); the best of them go
    to `docs/screenshots/rally/`. `--still=0` retakes only the driving frames (numbered from 01 then).
  - `cost` (in a window): where the zone's frame time goes, seen from a road beside it (`--road=ring --s=2300`):
    hides one part of the zone at a time (`--setups=all,rally_off,tree_full,tree_proxy,tree_low,tree_far,plant,rest,
    no_shadow,zone_off`) and prints frame ms, draw calls and render CPU per setup, then the costliest remaining meshes.
- Diagnostic switches (user args after `--`, any scene): `--qa-no-fen` leaves the fen vegetation out of the dressing
  (the zone keeps the generic one), `--qa-no-rally` skips the rally water, builder and events too. They only exist to
  compare frame times (`PERF_EXTRA="--qa-no-fen" python tools/gfx/perf_batch.py ...`); the game never passes them.
- `python tools/check_crossings.py` now also checks water: every road sample in the Wend, a fen stream, a pool or a
  lake must be a bridge (flag 1 / 32), a tunnel (2) or a ford (16), and a ford may have at most 0.4 m of water over
  the road. It prints `FORD <road> through <water>: deepest d m`, `WATER ...` for every unflagged wet sample and a
  summary line `fords: n (too deep n), bridged water crossings: n, unflagged water samples: n` (all problems 0).
  At-grade crossings of two rally roads (the stage crossroads by Sedgewallow) are intended and print as
  `RALLY CROSSROADS ...`; they are not counted as unintended crossings.
- Existing tests that learned about the zone (the rules outside it are unchanged): `dressing_rules_test` checks the
  fen instances against the `fen_dressing.gd` clearances (lily pads must lie on the water, snags may stand in it);
  `dressing_proplib_test` lets the props in `HANGING` (city awning, timber bridge deck and trestle) hang below their
  origin; `fix2_world_verify` p10 logs, but does not count, river bank samples covered by fen water (stream mouths at
  the Wend's level); `--qa=teleports` accepts `gravel_wet` and `planks` as road surfaces.
- Perf runs need a free GPU: a render or a video export in the background halves the zone FPS (see
  `docs/RALLY_REPORT.md`). Check the GPU load first (Task Manager, or `Get-Counter "\GPU Engine(*engtype_3D)\Utilization Percentage"`).
