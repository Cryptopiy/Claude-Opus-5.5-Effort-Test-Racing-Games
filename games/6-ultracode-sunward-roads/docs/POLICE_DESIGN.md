# Police design (task 6)

Design of the police subsystem of Sunward Roads: patrols, wanted levels, pursuit tactics, escape, arrest and
fines. Written at the end of the reconnaissance phase; the numbers that changed during tuning are kept up to date
here, the final measurements are in `docs/POLICE_REPORT.md`.

## 1. Fiction and look

- The force is the **Sunward Road Wardens** (`ROAD WARDENS`, short `SRW`): an invented regional road patrol. No
  real force, crest, brand or slogan is used; nothing is downloaded or AI-generated.
- Livery: white body, deep navy lower band, sun-amber stripe, `ROAD WARDENS` lettering and a unit number.
- Light bars are red + blue. There are no sirens: sound is outside the scope of this task.

| Asset (`assets/imported/police/`) | Use |
|---|---|
| `police_patrol.glb` ("Warden Patrol") | patrol sedan: levels 1-5, ambient patrols, posts |
| `police_interceptor.glb` ("Warden Interceptor") | fast pursuit car: levels 3-5 |
| `police_suv.glb` ("Warden Bulwark") | heavy SUV: levels 4-5, off-road, roadblocks |
| `police_heli.glb` ("Warden Skyeye") | helicopter with searchlight: level 5 |
| `police_kit.glb` | `Barricade_Police`, `Barrier_Police`, `Cone_Police`, `Spike_Strip`, `Beacon_Police`, `Sign_Checkpoint` |

Models are built in the master `.blend` (collection `SUNWARD_GODOT/Police`) by the generator scripts in
`tools/blender/police/`. Asset contract: `docs/ASSET_CONVENTIONS.md`, section "Police".

## 2. Architecture

Everything lives in `scripts/police/`; `main.gd` attaches `police_manager.gd` as an optional subsystem
(`Game.police`). Without the folder the game runs as before.

| Script | Role |
|---|---|
| `police_manager.gd` | `Game.police`: wanted state machine, levels, arrest meter, unit ticking, public API |
| `police_ctx.gd` | shared state: world, road graph, units, what is known about the player this tick |
| `police_router.gd` | road graph of the police: A* routes (may break traffic rules), `ahead()` (predicted way of the player), `fan()` (road positions N metres of driving away: spawn and search points) |
| `police_path.gd` | drivable polyline of one unit: road samples and free points, lateral room, speed plan |
| `police_drive.gd` | driver: path planning, pure-pursuit steering, speed plan, line choice round traffic, wall whiskers, stuck recovery |
| `police_unit.gd` | one police car: a real `CarController` + driver / tactics / manager state |
| `police_lights.gd` | red-blue light bar: emission on every car, one real light on the nearest few |
| `police_spawner.gd` | brings units in and takes them out, only where the camera cannot see it |
| `police_tactics.gd` | roles (lead, flanks, box, head-on), PIT / nudge with cooldowns, search points |
| `police_witness.gd` | violations: speeding, red light, ramming, property, wrong way, pavement, hitting the police |
| `police_patrols.gd` | ambient patrol cars in traffic and ambush posts |
| `police_roadblocks.gd`, `police_spikes.gd` | roadblocks ahead of the player, spike strips and punctured tyres |
| `police_heli.gd` | helicopter: flight, searchlight, sight from above |
| `police_economy.gd` | fines, debt, escape rewards, statistics (saved) |
| `police_hud.gd` | chase HUD, edge arrows, tension vignette, arrest and escape screens |
| `police_level.gd`, `police_fines.gd` | resource scripts of `data/police/level_N.tres` and `data/police/fines.tres` |

Rules of the house that the subsystem follows: no new `class_name` (scripts are preloaded by path), typed
GDScript, core files are changed with small hooks only:

- `game.gd`: `Game.police`, `Game.ai_cars()` (race rivals + police cars), `Game.police_refuses(action)`; guards in
  `spawn_car`, `respawn`, `flip_reset`, `teleport`.
- `main.gd`: attaches the subsystem; guard in `teleport_to`.
- `traffic_manager.gd`, `pedestrian_manager.gd`, `car_rewind.gd`: read `Game.ai_cars()` instead of the activity
  list, so police cars are obstacles for traffic, people step away from them and a rewind does not end inside one.
- `activity_manager.gd`: `award()` passes rewards through `Game.police.withhold()` (debt), `_on_trigger()` starts no
  event during a chase.
- `save_game.gd`: `collect()` stores `Game.police.save_data()` under `police`.
- `settings.gd`: `police_frequency` (0 off, 1 rare, 2 normal, 3 often).

## 3. Police cars are real cars

Every unit is a `CarController` built by `CarFactory.build()` from a `CarData` in `data/police/cars/`, with the
same physics, tyres, damage and effects as the player's car. The AI only writes `in_throttle`, `in_brake`,
`in_steer`, `in_handbrake` (as the race rivals do), so there is no hidden boost, no magnet and no teleport:

| Car | Mass | Drive | Top speed | Notes |
|---|---|---|---|---|
| Warden Patrol | 1580 kg | AWD | 235 km/h | everyday pursuit car, weak off the road |
| Warden Interceptor | 1690 kg | AWD | 285 km/h | fastest unit, low and wide |
| Warden Bulwark | 2380 kg | AWD, off-road tyres | 225 km/h | heavy: roadblocks, boxing in, dirt and grass |
| Warden Skyeye | - | helicopter | 270 km/h | kinematic flight, never touches cars |

A fast player car (up to 352 km/h in the garage) outruns every ground unit on an open road. Higher levels answer
with units that arrive from ahead, roadblocks, spikes and the helicopter, not with speed that the cars do not have.

Driver (`police_drive.gd`), per unit:

1. **Plan** (every 0.3 s near the goal, 0.8 s far away, at most two units per physics tick): locate the unit on
   the road graph, A* to the goal's road position, turn the first ~460 m of the route into a path. The goal itself
   is the last point. When unit or goal are off the roads and the straight line is passable (no water, no cliff),
   the path is that line. A lost unit first drives back to the nearest road.
2. **Speed plan**: curvature limit per point (`v = sqrt(a_lat / kappa)`, `a_lat` = 7 m/s2 x tyre grip, less in
   rain), then a backward braking pass (7 m/s2). Patrols that obey the rules use 3.2 / 2.8 m/s2 and the road limit.
3. **Line** (8 Hz): traffic (`Game.traffic.obstacles_near`) and other units are projected into path coordinates;
   the driver picks the lateral line (own lane, the next lanes, both edges) with the highest allowed speed.
   Oncoming cars block a line for the seconds until they pass.
   Speed counts up to what the unit would drive on an empty road (plan, job cap, station), not up to the speed
   it holds behind the car in front: otherwise an overtake over the oncoming half never pays.
   The faster the unit, the more its own lane is worth and the further the outermost lines keep from the road
   edge (up to 1.5 m from 200 km/h), so nobody stays on the shoulder past the sign posts because of a car it
   overtook long ago.
   A unit that has stood for more than a second behind a standing car values every line that moves: it swings
   out at walking pace (also over the oncoming half when that is free), and when it stands too close to turn
   out it first takes a step back, as far as there is room behind.
   **Turning round**: pointing more than 57 degrees away from its target a unit turns on full lock at 25 km/h;
   when the turn lasts longer than 1.2 s it is a turn round on the spot and is taken at 14 km/h (at 25 km/h the
   front tyres slide and the circle is 25 m across: off the road, and round its own target without end when
   that lies inside the circle). A unit that is brought in on another road than the player's starts no faster
   than it can brake for the junction it has to turn at (`police_spawner.gd`).
   A pursuing unit that has to turn round on the road first lets colleagues pass that come at it and are at
   most 5 s away (it brakes in its own lane and waits, 6 s at most): across a two-lane road it would stop the
   pack that follows the player, or be hit by it.
4. **Walls**: on a road one ray along the chord to the steering target (barriers, parked cars, building corners);
   on open ground three whiskers along the velocity (trees, rocks, walls).
5. **Steering**: geometric pure pursuit on the lane line; near the end of the path the live goal is the target.
6. **Recovery**: no movement for 1.6 s while it wants to drive -> reverse with opposite lock; five failures, on its
   roof for 2.5 s or in water -> the unit is out. It is removed and replaced only where the camera does not look.

**Units that are not chasing cost little.** A police car is a full raycast car: about 0.2 ms of physics per
tick each, whether it drives or stands. Two cruising patrols and a post cost about 7 % of the frame rate with
nothing happening, so:

- A lawful unit (job `CRUISE`, or `LEAVE` after a chase) on a road and more than 105 m from the player is not
  simulated: the frozen car is carried along its lane line by `police_drive.gd: rails()` at the speed its driver
  would hold (speed plan, road limit, traffic ahead, signals), every tick up to 340 m and every fourth tick
  beyond. Nearer than 90 m it is put back on its wheels at that speed (`CarController.place_at`). Civilian
  traffic does the same at 150 / 175 m. Its place along the path is counted, not measured, so it cannot creep
  at a corner.
- A parked post is a frozen body while the player is more than 80 m away, a roadblock car while the player is
  more than 120 m away.
- Police cars cast no shadow more than 130 m from the camera, and only the body and the wheels cast one; the
  interior, the steering wheel and the brake calipers are drawn up to 45 m. The minimap layer is redrawn only
  while a unit is near enough to be drawn; its dots, the wanted marks, the edge arrows and the search
  sectors are tinted textures (`police_hud_shapes.gd`): a polygon drawn anew every frame costs about 0.1 ms in
  this renderer, a textured rectangle nothing measurable; people are checked only against AI cars within 350 m of the player.

Every unit that chases or searches is always the full `CarController`, at any distance.

## 4. Wanted state

```
PATROL --violation seen--> PURSUIT --no unit sees the player for lose_time--> SEARCH
   ^                          ^  |                                              |
   |                          |  +--arrest meter full--> BUSTED (fine)          | search_time over
   |                          +------------- seen again ------------------------+
   |                                                                            v
   +------- CLEAR (escape screen, reward) <------ cooldown_time over -------- COOLDOWN
```

- **Seeing**: a unit sees the player within 250 m in a pursuit (115 m while searching, and only ahead of the
  unit) with a free line of sight (ray against terrain and buildings). A hideout shortens that to 40 % when the
  player is slow. The helicopter sees everything that is not under a roof (tunnel, viaduct, dense forest).
- **Dispatcher tip**: a chase that begins without a witness on the spot (a report, the console) gives the units
  the player's position for 30 s, so they can drive up. The tip ends when a unit has the player in sight within
  120 m; a glimpse from further away by a unit that still has a junction to take does not end it.
- **Last known position**: units that lose sight drive to it, then search every way the player could have taken
  (`router.fan()`), the way they were heading first. Search zones are drawn on the minimap.
- **Sweep**: the unit closest to the last known position does not stop there. It drives on along the road the
  player took, at its own pursuit pace, for 1200 m past that position (or to the end of that road), and only then
  joins the static search. Driving straight on at a steady pace is therefore no way out of a search; turning
  off, hiding or being faster is.
- **Sight**: a unit sees the player along a line from its windscreen to the player's body; when a crest of the
  road, a kerb or a parapet cuts that line, a second line from above the light bar to the roof decides. Terrain
  and buildings cut both.
- **Tail contact**: a pursuer within 140 m on the player's own road, with no junction between the two, keeps
  contact without a clear line (a bend round a hill hides the car but leaves it no other way to go). Turning
  off at a junction, leaving the road, a hideout or a lead of more than 140 m ends it. Without this rule a
  patrol lost a car that simply drove on along a winding road.
- **Hideouts**: city alleys, under the viaduct, the tunnel, dense forest, village garages. Hidden and slow, the
  search clock runs twice as fast.
- **Arrest**: the meter fills only while the player is slower than ~15 km/h with a unit within 9.5 m
  (`arrest_rate` per second, +35 % per extra unit) and drains at 0.35 /s otherwise. One hit can never fill it.
- **Level 1** is a stop order: pulling over costs the fine of the violation (a ticket); ignoring it for 12 s is
  "failure to stop" and makes it a real pursuit.
- **Loopholes closed during a chase**: rewind, fast travel, teleport, car change, garage and tuning are refused
  with a message; `R` works only when the car is stuck, flipped or in water; pause and photo mode pause the tree,
  other overlays (map, console) freeze the player and every unit with their velocities; loading a save is refused;
  quitting mid-chase stores the fine so far and charges it on the next start.

### Levels (`data/police/level_N.tres`)

| Level | Units | Mix | Tactics | Fine x | Escape reward |
|---|---|---|---|---|---|
| 1 Stop order | 1 | patrol | follows, demands a stop | 1.0 | 150 |
| 2 Pursuit | 2 | patrol | side pressure, careful nudges | 1.25 | 400 |
| 3 Hot pursuit | 4 | patrol + interceptor | PIT, units from ahead, first roadblocks | 1.5 | 900 |
| 4 Lockdown | 5 | + SUV | spike roadblocks, boxing in, head-on blocks | 2.0 | 1600 |
| 5 Manhunt | 6 + helicopter | interceptor / SUV heavy | everything, helicopter with searchlight | 2.5 | 2500 |

Lockdown and manhunt thin the civilian traffic out to 75 % and 50 % of the player's density setting
(`traffic_cap` in the level file, applied through `TrafficManager.set_density_cap`): cars are not removed in
view, fewer come in as the chase moves on. It keeps the frame rate of a level-5 chase and gives the police room.

Heat decides the level (thresholds 0 / 100 / 250 / 450 / 700): every witnessed violation adds heat, and so does
every second the police see the player (levels 2-4). At most two units attack at once; every attack is followed by
that unit's cooldown (8-14 s).

### Violations and fines (`data/police/fines.tres`)

| Violation | Fine | Heat | Seen when |
|---|---|---|---|
| Speeding | 100 | 30 | more than 25 % (+10 km/h) over the road's `limit` for 1.5 s |
| Running a red light | 150 | 30 | entering a signal node on red (city) |
| Ramming a civilian vehicle | 250 | 60 | hard contact with a traffic car |
| Damage to property | 150 | 30 | hard contact with street furniture |
| Hitting a police vehicle | 400 | 110 | driving into a police car at more than 18 km/h: instant wanted level |
| Driving against traffic | 120 | 30 | 2.5 s against the flow above 40 km/h |
| Driving on the pavement | 120 | 30 | on a city pavement above 30 km/h |
| Failure to stop | 300 | 100 | ignoring the stop order |

Each violation is fined at most three times per chase. A violation only counts when a unit on duty is within
120 m (radar posts 160 m) with a free line of sight; hitting a police car needs no witness. Nothing is reported
during races, time trials and other events, and speed traps / zones never start a chase: speeding is not reported
on the stretch of a radar event with a 220 m run-up before and after it (`police_witness.gd: in_radar_zone`), and
no radar post is set up there.

Who is at fault in a collision is decided by the speeds before the contact: the player must have driven into the
other vehicle faster than it came towards the player. A car that stands or drives away is never at fault, a bump
at walking pace against a police car (pulling over, being boxed in) is not ramming, and a hit by a unit that is
attacking (PIT, nudge) is the police's own doing. Pedestrians have no
colliders and cannot be hit: there is no fine, no wanted level and no damage for people.

Balance against `ActivityBase.BASE_REWARD` (speed trap 300, race 1500, time trial 2500): a ticket is about a
third of a speed trap, a typical level-3 arrest about one race, a level-5 arrest three to four races. Credits
never go below zero: the unpaid rest is a debt, and half of every later reward is withheld until it is paid.

An escape pays only after a real chase: a moving pursuer within 130 m with the player in sight for at least 4 s
in all (`PRESSURE_MIN`). Flying past a radar post that never gets going ends the wanted level but pays nothing,
so rewards cannot be farmed off roadside posts.

## 5. Integration

- **Traffic**: police cars are in `Game.ai_cars()`, so civilian cars brake for them, wait at junctions and are
  never promoted into them. Cars ahead of a unit with its lights on pull to the kerb and slow down
  (`TrafficManager.yield_to()`), the density can be capped during a level-5 chase (`set_density_cap`).
- **Pedestrians**: unchanged rules (no colliders, people run from every car in `Game.ai_cars()`).
- **Activities**: an event start is refused during a chase; a chase cannot start during an event.
- **Rewind / respawn / teleport / garage**: `Game.police_refuses(action)`.
- **Physics streaming**: units more than 185 m from the player register their position in
  `World.extra_physics_points` (as race rivals do); road colliders exist everywhere.
- **UI**: chase HUD, minimap and map blips, edge arrows, vignette in the minimal style of task 3A
  (`ui_style.gd`); the setting "Police: Off / Rare / Normal / Often" in the pause menu and F2.
- **Console**: `police on|off`, `police <1..5>`, `police clear`, `police bust`, `police roadblock`, `police heli`.
- **Test and benchmark runs** (`Settings.test_run`, `Game.benchmark_mode`): ambient police is off; a test switches
  it on or starts a chase itself.

## 6. Budgets

| Budget | Target |
|---|---|
| Police logic | <= 2 ms per physics tick (measured by the manager: `logic_ms_avg`, `logic_ms_max`) |
| No chase | <= 3 % slower than the baseline |
| Level-5 chase outside the city | >= 90 FPS average, p5 >= 60 |
| Level-5 chase in the city (1600x900, quality 2) | >= 70 FPS average, p5 >= 50, no frame over 50 ms |
| Real lights of light bars | 3 nearest units, one unshadowed OmniLight3D each |
| Units | 6 pursuit cars + helicopter, up to 3 roadblock cars, 2 ambient patrols, 1 post |

Baseline before the first police commit (RTX 5070, Ryzen 7 5700X3D, other programs running on the PC, so single
runs scatter by 10-20 %; final numbers are taken as back-to-back runs with the police off and on):

| Run | Average | Median | p5 | p1 | Worst frame |
|---|---|---|---|---|---|
| ring, 1920x1080 high | 70.6 (disturbed run) | 96.0 | 32.1 | 21.6 | 63.1 ms |
| ring, 1600x900 q2 | 94.8 | 103.2 | 59.2 | 42.5 | 37.5 ms |
| city route `rt_night_run`, 1600x900 q2 | 82.9 | 86.5 | 57.0 | 46.6 | 32.9 ms |
| city route `rt_night_run`, 1920x1080 high | 89.5 | 93.1 | 67.8 | 58.8 | 28.7 ms |

That first baseline was taken on a busy PC and is kept only as a record. The verdicts come from later runs that
interleave the police off and on (`docs/POLICE_REPORT.md`, "Performance"):

| Budget | Measured |
|---|---|
| Police logic | 0.05-0.14 ms per tick without a chase, 0.22-0.40 ms in a level-5 chase |
| No chase (patrols on, city route 1600x900 q2) | -1.3 % (103.2 -> 101.8 FPS); police code present but off: within noise of the task-5 branch |
| Level-5 chase outside the city | 117.6 FPS average, p5 89.1 at 1600x900 q2; 108.1 / 79.6 at 1920x1080 |
| Level-5 chase in the city (1600x900, quality 2) | 80.9 FPS average, p5 64.0, worst frame 22 ms |

## 7. Risks

- **Driving quality in the city** (nodes, roundabouts, viaduct above streets): the router works on the road graph
  with node crossings; `router.nearest()` keeps a car on its own level under the viaduct.
- **Spawn hitches**: building a car costs ~25 ms; units are prepared ahead of time (pool) so a chase does not
  stutter.
- **Fairness**: the temptation to let units cheat is designed out: honest cars, attacks with cooldowns, the arrest
  meter, spawns only out of view.
- **Noisy measurements**: OBS and other programs run on the PC; perf is compared as A/B runs.
