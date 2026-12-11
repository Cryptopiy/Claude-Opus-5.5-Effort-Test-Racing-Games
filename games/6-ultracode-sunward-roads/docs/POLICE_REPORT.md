# Police report (task 6)

Police chases for Sunward Roads: patrols, five wanted levels, pursuit tactics, escape, arrest and fines, plus the
separate task 3A (calm interface). The design contract is `docs/POLICE_DESIGN.md`; this report is what was built,
what was measured and what is still missing. All numbers come from runs on the development PC (Ryzen 7 5700X3D,
RTX 5070, other programs open; logs under `qa_output/police/`).

## What was built

| Part | Result |
|---|---|
| Force | The invented "Sunward Road Wardens": white / navy / amber livery, own emblem and lettering. No real names, crests or brands, nothing downloaded or generated |
| Vehicles and props (Blender, collection `SUNWARD_GODOT/Police`) | Patrol sedan, interceptor, heavy SUV, helicopter with searchlight; barricade, barrier, cone, spike strip, beacon, checkpoint sign. Generators in `tools/blender/police/`, exports in `assets/imported/police/` |
| Patrols and posts | Up to 2 cruising patrols and 1 roadside radar post around the player, set by "Police: Off / Rare / Normal / Often"; they obey limits and signals. Far away they are carried along their lane instead of being simulated |
| Violations | Speeding, red light, ramming a civilian car, property damage, hitting a police car, wrong way, pavement, failure to stop. Only counted when a unit is in range with a free line of sight; nothing during events, radar events never start a chase, people cannot be hit |
| Wanted levels | 5 levels in `data/police/level_N.tres`: 1 unit and a stop order ... 6 units, roadblocks with spikes and the helicopter. Heat from witnessed violations and from time in sight |
| Pursuit | Every unit is a real `CarController` car with the player's physics. Roles: lead, two flanks, box-in from the front, head-on; PIT and nudges with a cooldown per unit; at most two attackers at once |
| Driver | `police_drive.gd`: A* on the road graph, speed plan by curvature and grip (slower in the wet), line choice around traffic, walls, free pursuit off the road, recovery by reversing |
| Roadblocks, spikes, helicopter | Blocks 250-400 m ahead, out of view, with a gap a car fits through; spike strips from level 4 (tyres burst, sparks, the tyres seal again after a while); helicopter at level 5 sees everything that is not under a roof |
| Search and hideouts | States PATROL -> PURSUIT -> SEARCH -> COOLDOWN -> CLEAR; units drive to the last known position and fan out; view sectors on the minimap; hideouts (alleys, under the viaduct, tunnel, forest, yards) halve the search time |
| Arrest and money | Arrest meter (fills only below 15 km/h with a unit within 9.5 m; a hit never arrests), fines x level multiplier, debt instead of a negative balance, escape reward, records; all saved |
| Loopholes | Rewind, fast travel, teleport, car change, garage and loading a save are refused during a chase; quitting mid-chase charges the fine on the next start |
| UI | Chase HUD (wanted marks, state, distance, fine so far, arrest bar), minimap and world-map blips, edge arrows, dark edge of the screen, arrest / escape sheets, console commands |
| 3A, calm interface | Whole HUD and the menus restyled (`ui_style.gd`, `menu_style.gd`): the HUD covers 1.7-3.8 % of the frame instead of 10.5-17.1 % (ordinary driving 10.47 % -> 1.75 %); quiet region and district names; speed zones and events are thin posts with a strip instead of arches. Pairs in `docs/screenshots/ui_minimal/` |

Sound was not touched: there are no sirens.

## Key decisions

- **Honest cars.** A unit has no boost, no magnet and no teleport: its AI writes throttle, brake and steering of
  the same car model the player drives, and its top speed is lower than that of the fast garage cars. Higher
  levels answer with numbers, units from ahead, roadblocks, spikes and the helicopter. Units appear and vanish
  only out of view (`spawn_in_view` 0 in every run).
- **Units that are not chasing are nearly free.** A full raycast car costs about 0.2 ms of physics per tick. A
  lawful patrol more than 105 m away is carried along its lane line (`rails()`), a post or roadblock car is a
  frozen body until the player is near. Every unit that chases or searches is always the full car.
- **"Tail contact".** A pursuer within 140 m on the player's own road with no junction between them keeps
  contact without a clear line of sight. Without it a patrol lost a car that simply drove on along a winding
  road; turning off, hiding or a longer lead still shake it off.
- **Polygons redrawn every frame are expensive in this renderer.** One patrol dot on the minimap (two
  `draw_circle` calls) cost 0.24 ms per frame, about 5 % on the open road. All chase marks are now tinted
  textures (`police_hud_shapes.gd`); measured cost of a dot after the change: -0.02 +- 0.06 ms.

## Performance

Before / after, same PC, runs interleaved (single runs scatter by 3-5 %; with other programs working on the PC by
far more, see below). The chase rows are the final code on a calm PC (CPU load of other programs 21-26 %).
`python tools/gfx/perf_batch.py`, FPS average / p5.

| Run | Before | After | Budget |
|---|---|---|---|
| Police code present, police off, against the task-5 branch: ring 1600x900 q2 | task 5 | +1.3 % | no cost |
| Police code present, police off, against the task-5 branch: city route `rt_night_run` 1600x900 q2 | task 5 | -1.6 % | no cost |
| Patrols without a chase, city route 1600x900 q2 (3 interleaved pairs, 2 valid "off" runs) | 103.2 / 78.0 | 101.8 / 79.2 (**-1.3 %**) | <= 3 % |
| Patrols without a chase, ring 1600x900 q2 (earlier series) | - | -0.9 .. -1.5 % | <= 3 % |
| Patrols without a chase, final code, 2 interleaved pairs: city route 1600x900 q2 | 95.0 and 95.4 | 102.0 and 90.9 (mean **+1.3 %**) | <= 3 % |
| Patrols without a chase, final code, 2 interleaved pairs: ring 1600x900 q2 | 134.9 and 127.4 | 129.4 and 127.6 (mean **-2.0 %**) | <= 3 % |
| Level-5 chase outside the city, 1600x900 q2 | 79.2 / 59.7 | **112.7 / 78.7** (without police in the same run 142.9 / 104.9) | >= 90 / 60 |
| Level-5 chase outside the city, 1920x1080 | - | **119.0 / 89.7** (without police 134.0 / 104.9) | >= 90 / 60 |
| Level-5 chase in the city, 1600x900 q2 | 63.0 / 45.3 | **85.3 / 64.3** (without police 99.0 / 74.6) | >= 70 / 50 |
| Frames over 50 ms in a level-5 chase | 0 | 0 | none |
| Police logic per physics tick | - | 0.05-0.15 ms without a chase, 0.35-0.36 ms in a level-5 chase | <= 2 ms |

"Before" of the chase rows is the first complete implementation, before the optimisation round. An earlier build
of the optimised code measured 117.6 / 89.1, 108.1 / 79.6 and 80.9 / 64.0 in the same three rows.

**The numbers depend on what else the PC is doing.** With video encoding jobs of other programs at 70-80 % CPU
the same final code measured 72.4 / 51.4 and 92.0 / 61.8 in the level-5 chase outside the city and 58.8-68.2 /
40.1-55.2 in the city, with the leg without police of those very runs 20-27 % below its calm value (80-86 FPS in
the city instead of 99-111). Every run prints its leg without police: compare against that, not against the table.

How the patrol cost went down (city route, patrols without a chase): about -7 % at first (full cars at any
distance, a chase started by the QA autopilot polluted the runs), -3.1 % with rails and frozen posts, -1.3 %
after the minimap dots became textures. The render cost is the same with and without patrols.

A last series of two more pairs per run on a busy PC scattered far more than the effect (ring 1600x900 without
police 134.2 and 107.6 FPS in two runs of the same code); patrols were faster in three runs of four (ring
1920x1080 129.0 against 122.9, city 1920x1080 106.5 against 102.1, city 1600x900 102.6 against 95.5, ring
1600x900 117.3 against 120.9). It confirms no measurable cost and nothing more.

What the level-5 budget cost: at levels 4 and 5 civilian traffic thins out to 75 % and 50 % of the player's
setting (`traffic_cap`, cars are never removed in view); police cars cast no shadow beyond 130 m and draw their
interior only within 45 m; roadblock cars are frozen until the player is within 120 m. No existing graphics
setting was lowered.

## Tests

`tools/tests/police_verify.tscn -- --part=<name>` (runs on the final code):

| Part | Result |
|---|---|
| `detect` | PASS, 3 runs of 3: every violation with a witness, none without. The ram check is a fixed scenario (the car is put 30 m behind a civilian vehicle, 22 m/s faster, a post at the roadside: reported after 1.2 s) |
| `rules` | PASS: nothing during events, radar zones, the loopholes a chase closes |
| `levels` | PASS: all five levels reached, unit counts and kinds per level |
| `chase --where=all` | Two full runs in a row with 0 failures (highway: median 27 m to the nearest pursuer, within 45 m all the time; ring, city, dirt and mountain ended in an arrest after 19-46 s). Third run, on a busy PC: highway 42 m, city 19 m, dirt 49 m, mountain 32 m PASS, ring 63 m FAIL (within 45 m only 42 % of the time; alone afterwards: arrest after 29 s). No unit appeared or vanished in view in any run |
| `bust` | PASS: ticket at level 1, arrest, debt, save; the meter never rose while the car was moving (checked tick by tick) |
| `escape` | PASS at level 2, 4 runs of 4 (escape after 49-52 s on the expressway, reward paid). Started at level 3 in the fastest car already at speed: escape after 56 s (1 run). Levels 4 and 5: no escape in 16 runs, see the known issues |
| `search`, `hideouts` | PASS in 2 runs of 3 (in one the test car never got out of sight in 120 s) |
| `roadblock` (highway, ring, mountain, city) | PASS: 4 of 4 blocks placed out of view, gap open, driven through |
| `spikes`, `heli` | PASS |
| `peds`, `traffic` | PASS: no colliders for people, traffic yields and is never promoted into a unit |
| `console`, `hud`, `rails` | PASS |
| `perf --where=open` (1600x900 and 1920x1080) | PASS |
| `perf --where=city` | level-5 chase PASS on a calm PC; the 60 s "patrols" leg is too short for a verdict (see the known issues) |
| `soak --secs=900` | PASS, 0 failures: 12 chases, every level 1-5 driven, up to 7 units, 71 units brought in and 65 taken out with none in view, nodes 10567 -> 10517, memory 559 -> 617 MB, police logic 0.15 ms on average (longest tick 14.75 ms), 93.4 FPS on average, p5 54.5, 5 frames over 50 ms (worst 66 ms) with other programs working; the same test on an earlier build and a calm PC: 113.6 FPS, p5 78.7, worst frame 27 ms. The test put its driver back on the road once (37.6 s inside a knot of four standing units left over from the chase before) |

Night, rain, storm and fog rounds (`--hour`, `--weather`): chase, roadblock, heli, levels and hud at 22:00, chase
(mountain, city, dirt) and hud in rain, chase on the expressway in a storm at 21:00, roadblock, spikes and chase
in fog: all passed. Repeated on the final code: city chase at night 17 m PASS, expressway in a storm 53 m PASS,
canyon road in rain 86 m FAIL (the chase was never lost, but the pack was within 45 m only 39 % of the time).

Old checks (police is off in all of them; run on the code before the last driver fixes, which touch only
`scripts/police/` and the police tests; `check_scripts` and `drive_test` were run again on the final code: 212
scripts compile, and all 41 result lines of `drive_test` are identical to the run before those fixes). Every failure was compared with
a run of the task-5 branch on the same day:

| Test | Result |
|---|---|
| `check_scripts` | CHECK_OK, 212 scripts |
| `drive_test` | 0 failures; every number equals the task-5 run of the same day, except the jump and gravel legs, which differ between two runs of the task-5 branch as well |
| `traffic_test`: junction, block, sweep, merge, solid, lodswap, lights, parked, overtake, climb, city_lights, city_roundabout, city_bus, city_parked | PASS, no conflicts, overlaps or wrong-side cars |
| `traffic_test` ring | clean on the second run (first run: 1 junction conflict, 1 overlap); task 5: clean |
| `traffic_test` expressway | 17 wrong-side samples (one van 0.7 m off its line on a roundabout connector); task 5 the same day: 7 wrong-side samples, 1 conflict, 1 overlap |
| `traffic_test` crash | PASS when the random victim is the small hatchback, FAIL (no hazard lights, the hit is only a shunt) with a van and with a pickup; task 5: PASS, with the hatchback (a heavy victim was not drawn there) |
| `traffic_test` city_gridlock | FAIL (1 car stuck), PASS on the second run; task 5 the same day: FAIL |
| `traffic_test` city_soak, 20 min | FAIL: 1 car over the stop line, 1 overlap, worst frame 42 ms; task 5 the same day: FAIL, 1 car over the line, worst frame 92 ms |
| `pedestrians_verify --part=all` | 2 failures: "sit @ 80 km/h: calmed down" (fails on task 5 too) and "feet on the surface" in 1 of 7891 checks (0 failures when `--part=crossing` is run again) |
| `city_verify --part=all` | PASS |
| `--qa=roadcheck`, `--qa=teleports` | no bad lines; every teleport OK |
| `activities_test` | every event has a result; the script error at `activities_test.gd:361` is the same on task 5 |
| `fix2_activities_*`, `fix3_activities_rivals` | grid, discovery, ramps, jumproll: no failures; rivals: FAIL on both branches ("player finished", flaky) |
| `ui_hud_test`, `ui_menus_test` | OK |
| `fix2_ui_verify` | 4 failures, all in the benchmark opened with F2, as before this task |
| `fix4_settlements_verify`, `final_validation` | 0 failures |
| `fix2_world_verify` | 1 failure (p8: three settlement colliders over city avenues), the same on task 5 |
| `env_regression` | 1 failure (p41: rain autopilot in the tunnel bend), the same on task 5 |


Exported game: `build/windows/SunwardRoads.exe` (268 MB) was built from the final code and run with
`-- --qa=drive --road=ring --police-qa=5`: wanted level 5, six units of three kinds within 28 s, nearest unit
5-59 m, police logic 0.15-0.85 ms; the three frames it saved show the chase HUD and the units
(`qa_output/police/sheets/exe_final.jpg`).

## QA frames and fix loops (phase G)

Nine rounds of drive, shoot, look, fix (frames in `qa_output/police/<tag>/<part>/`, contact sheets in
`qa_output/police/sheets/`); the best 12 frames are in `docs/screenshots/police/`.

1. **Day, all places.** Patrols lost a car on the winding ring road because a hill cut the line of sight: the
   tail-contact rule and the sweep along the road. Roadblocks came too often for an escape at levels 3-5: one
   full interval after a block is passed. The escape reward was paid for merely passing a post: now only after a
   real pursuit.
2. **Night and rain.** The red HUD words were weak on a grey rainy sky: thin dark edge. The helicopter
   searchlight burnt the road white from close by: softer. In the rain units ran off the road when turning
   round: slower turn on a wet road. Test camera shot from inside walls: fixed, frames taken again.
3. **Storm and fog.** On the expressway in a storm a flanking unit stayed on the shoulder at 190 km/h and hit a
   sign post, and units that spawned behind a fast player on another road never caught up: the driver now values
   its own lane more the faster it goes and keeps the outermost lines off the road edge; no spawn behind a fast
   player on another road. Median distance to the nearest pursuer in the storm run 20-28 m afterwards.
4. **City by day and night.** The driver powered out of a junction turn too early and ran 4 m wide into parked
   cars: it now holds its speed until the car is lined up with the road it turned into (1 m wide afterwards).
5. **15 minutes of driving.** The soak test put its driver back on the road 10 times, 8 of them at the same
   spot: a car that stopped 3 m behind a standing car never pulled out, and a unit further back in the same
   queue stood as well. The driver now waits a second, then swings out at walking pace (over the oncoming half
   when it is free) and steps back first when it stands too close; `--part=rails` has a check for it (a car
   12 m behind a standing car, the oncoming lane blocked 30 m on: past both in 11 s).
6. **Ring road after that fix.** With a fugitive that no longer stops behind a standing car, pursuers on the
   two-lane ring road stayed 70-190 m back and one chase was lost: a unit that had slowed behind a slow car
   valued an overtake by the speed it held at that moment, so it never overtook. The line choice now counts
   speed up to what the unit would drive on an empty road: three ring chases in a row then ended in an arrest with
   the nearest unit 26-52 m back.
7. **Expressway after that.** One chase was lost in 25 s: both first units had been brought in on the ring
   road 10 m past the junction with the expressway at 70 km/h, overshot the turn and then circled at 22 km/h
   round their own target for 9 s (full lock at that pace slides the front tyres, the circle is 25 m across). A
   turn that lasts is now taken at 14 km/h (7.3 m from the centre line instead of 9.4 m in the new `rails`
   check, which failed before the fix), and a unit that is brought in just past a junction it has to turn at
   starts slowly. Three of four expressway chases afterwards: 27-41 m; in the fourth the fugitive hit a sign
   post at a junction and the units did not close in before it drove off.
8. **Canyon road.** One chase was lost in 36 s: the first units had come in on the expressway, saw the car from
   200-240 m for a moment, which ended the dispatcher's 30 s tip, then took the junction at walking pace and had
   nothing to go by. In a chase that began without a witness the tip now ends only when a unit sees the car
   within 120 m.
9. **Units in each other's way.** Traces of the canyon and expressway chases showed the same picture twice: a
   unit that had come towards the player was passed, turned round across the road at once, and the pack that
   followed the player at 150-170 km/h braked for it (canyon, 12 s lost) or hit it (expressway, chase lost). A
   pursuing unit that has to turn round now first lets colleagues pass that are at most 5 s away, standing in its
   own lane, and turns after them (6 s at most). All five places passed twice in a row afterwards.

What the frames show: light bars, roadblocks with cones, the helicopter beam, spike sparks and the arrest and
escape sheets read well by day, at night and in rain. In fog by day the light bars are weak but visible. A storm
at 21:00 is very dark: only headlights and light bars are visible, which is how the weather looks without police
too.

## Known issues and what is missing

- **No sirens or radio**: sound was outside this task.
- **Escaping at levels 4 and 5 was not shown, and by these measurements it is too hard.** The task asks that a
  good player in a good car can get away at any level. The automatic driver gets away at level 2 every time and
  once from level 3 in the fastest car, but on the final code not at levels 4 and 5: 16 runs (expressway and
  city, 285 and 345 km/h, starting slow and already at speed, through roadblock gaps at 85 and 130 km/h, and
  parking in the tunnel, under the viaduct and in the forest) ended in an arrest or were still a pursuit after
  150 s. An earlier build let it escape at levels 3 and 4; the later driver fixes made the units keep up. What
  the logs show: a roadblock every 28-35 s costs the fugitive its lead each time (best lead 137-215 m, 250 m
  of sight have to be broken for 6 s); a hideout does not help while a unit sees the car drive in; at level 5
  the helicopter (259 km/h, sees 380 m) holds the pursuit even with every car 386 m behind (seen once, with
  the roadblock interval raised to 60 s in the test). The automatic driver is the police driver itself, so it
  gains nothing in bends where a person might; no person has driven this. The knobs are data only:
  `roadblock_interval`, `max_units`, `lose_time` and `search_time` in `data/police/level_4.tres` and
  `level_5.tres`; `--part=escape --level=<n> --car= --speed= --lead= --gap= --rb=` repeats the runs.
- **Chase scenarios scatter.** The tests drive real physics with traffic, so the same scenario ends differently
  from run to run. On the final code the chase is no longer lost anywhere, but on the ring road and on the
  canyon road in rain the pack sometimes stays 60-90 m back instead of within 45 m, which fails the test's
  closeness share (1 run of 4 on the ring, the rainy canyon run). The search scenario failed in 1 run of 3
  (the test car did not get out of sight).
- **Patrol cost is at the edge of what can be measured here.** The 3 % budget is judged by the interleaved
  3 minute pairs in the table (-1.3 %, -0.9 .. -1.5 %, and on the final code +1.3 % in the city and -2.0 % on
  the ring as means of two pairs whose single runs differ by 5-12 %). The 60 s "patrols" leg of `perf` scatters
  more than that (1.3 to 8.4 % on a calm PC) and is no verdict.
- **Police logic peaks**: the average is far below 2 ms, but single ticks reach 4-15 ms when a route is planned
  for a fresh unit. No frame went over 50 ms in the level-5 measurements on a calm PC; the 15 minute soak had 5
  frames over 50 ms (worst 66 ms) while other programs were working, and none on a calm PC with an earlier build.
- **Units that stand round a car that left the road** sometimes stay 12-30 m away instead of closing in, so the
  arrest does not come (seen in one escape run: 30 s at a standstill without an arrest).
- **Traffic thins out at levels 4 and 5** (75 % and 50 %): a deliberate trade for the frame rate.
- **Far lawful patrols are carried on rails**, not simulated; they become full cars again 90 m from the player.
- **Speed zone `sz_saltwind`** gives no result in some runs because of random traffic; the task-5 branch does
  the same (3 runs: no result, 68, 73 km/h).
- **3A trade-offs**: the amber GPS ribbon is close to yellow road paint; speedometer and credits are weak on a
  pure white background. Old UI tests that already failed before this task still fail in the same places
  (`f2_bench` 4, `f2_garage` 3, `f2_console` 1, `f2_debugtime` 1, `f4_f12` 3, `f4_photo` 1, `ui_menus` 1).
- **Test camera in rain**: top-down test frames show radial rain streaks; it is the test camera, not the game.
