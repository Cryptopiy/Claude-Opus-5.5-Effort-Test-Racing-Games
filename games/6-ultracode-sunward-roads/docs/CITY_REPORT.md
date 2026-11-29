# Velmora: city report (task 5)

Velmora is a medium city in the middle of Verdant Vale, around (-100, -10), 990 m x 830 m. The design contract
is `docs/CITY_DESIGN.md` (street list, the node / signal design, budgets, risks). This report is what was
built, what was measured and what is still missing. All numbers below come from runs on the development PC
(logs under `qa_output/city/`, `qa_output/traffic/`, `qa_output/pedestrians/`).

## What was built

| Part | Result |
|---|---|
| Districts | 6: Old Velmora, Crown Quarter, Larkfield, Ferrow Yards, Southgate, Lakeside Park. "Now entering Velmora · <district>" popup and minimap label; the region stays Verdant Vale |
| Streets | 132 new road pieces, 11.7 km, plus about 0.9 km of `lake_road` and the expressway viaduct used as urban streets. Classes CITY_AVENUE / MAIN / STREET / LANE / RING (7..11) with kerbs, pavements, planted medians, parking bays, markings, zebras, lane arrows |
| Junctions | Real 4- and 5-way nodes in the data, the geometry, the lane graph and GPS: 19 signalised nodes, priority nodes, all-way stops (Old Market, 5 arms) and 2 roundabouts (Wend Circle, Orchard Circle) |
| Signals | `Game.city.signals` (`scripts/city/city_signals.gd`): fixed-time plans with pedestrian phases, a green wave (offsets) on Crown Avenue, flashing amber at night on 4 minor nodes, race hold for the Night Run |
| Buildings | Blender kit in collection `SUNWARD_GODOT/City` (signal heads, lamps, furniture, 14 hero buildings), baked blocks (`tools/bake_city.gd`), chunked runtime loader with LOD, window lenses lit at night, red aviation lights on the towers |
| Traffic | Node control (stop line, box rule, give-way, red / amber logic), city bus line with 8 stops, parked cars on 51 % of 772 spots, new fleet: taxi, city bus, garbage truck |
| Pedestrians | City pavements, corners, zebras by signal, plaza crowds, cafés and benches, 12 new looks; still MultiMesh people without colliders |
| Events | Street race "Velmora Night Run" (3 rivals, signals held green along the route), speed camera on Crown Avenue, 13 festival flags, 6 city teleports |

## Key decision: nodes instead of T-junctions

The old road system only knew T joins (a road ending on another road). The city needs 4- and 5-way crossings,
roundabouts and signals. The solution (section 5 of `CITY_DESIGN.md`):

- `roads.json` gets a `nodes` list. Each node has arms (road id, end, angle), a kind (signal, priority,
  all-way, roundabout) and its own surface patch built by `city_node_builder.gd`. Roads end at the node edge.
- `LaneGraph` builds turn connectors inside each node (left / straight / right per lane, banned turns and
  one-way streets respected). GPS uses the same connectors.
- `node_control.gd` (owned by the traffic manager) decides at the stop line: signal state, the box must be
  clear, give-way to the circle and to the right, conflicting turns. Pedestrians ask the same signals for
  their zebra phase.
- Roundabouts are a one-way CITY_RING loop with give-way entries.

Rejected: chains of T-junctions (no 4-way priority and no signals possible), a separate traffic system only for
the city (two systems to keep in sync, the GPS would not know it).

## Performance (1600x900, preset q2, `--qa=drive`, same window as the phase A baseline)

| Run | Before avg / p5 FPS | After avg / p5 FPS | Worst frame | Draws | Memory end |
|---|---|---|---|---|---|
| City: race route `rt_night_run`, 125 s at about 60 km/h | (no city) | **80.4 / 60.5** | 38 ms | avg 4590, max 5931 | 604 MB |
| City site: expressway s 878..2936 (now the viaduct through the city) | 122.1 / 86.8 | 107.2 / 72.9 | 21 ms | - | 566 MB (+78) |
| City site: `lake_road` s 75..690 (now the east edge of the city) | 63.1 / 42.9 | 107.0 / 82.8 | 17 ms | - | 588 MB |
| Rest of the map: ring road 192 s, q2 | 118.4 / 83.4 | 116.6 / 85.0 | 55 ms (before 52) | - | 597 MB |
| Rest of the map: ring road 192 s, q0 | 132.2 / 96.7 | 139.3 / 90.9 | 50 ms (before 64) | - | 534 MB |

Budget check:
- City: avg 80.4 >= 80, p5 60.5 >= 55, no frame over 50 ms (worst 38 ms), draws <= 7500 (max 5931), memory
  +116 MB against the city site run before. Met, but with no margin on the average.
- Rest of the map, ring q2: -1.5 % avg, +2 % p5. Met. Ring q0: +5 % avg, p5 -6.0 % (one run; the q0 p5 is
  noisy, see the known issues).
- `lake_road` got much faster because the dense lakeside dressing there is now city ground.
- The expressway run is slower (-12 % avg) because it now crosses the city on the viaduct with the skyline in view.
- Traffic in the city: `update_ms` 1.0..2.0 ms in the city scenarios. Pedestrians: 0.88 ms update with 177..187
  people within 120 m at the day rush (budget 1.2 ms).

## Tests

| Test | Result |
|---|---|
| `traffic_test` city_lights | PASS: 484 node entries by day, 0 on red, 0 over the line, 0 box stops; at night 4 of 19 signals flash |
| `traffic_test` city_gridlock | PASS: 240 s with 46..59 cars within 400 m, watchdog 0, stuck 0, max queue 3 |
| `traffic_test` city_roundabout | PASS: 19 + 39 give-way entries, 0 conflicts, 0 stuck |
| `traffic_test` city_bus | PASS: 2 buses, 8 stops served, worst stop offset 0.25 m, 0 missed |
| `traffic_test` city_parked | PASS: 390 of 772 spots (51 %), 0 at bus stops, 0 too close to a lane |
| `traffic_test` city_soak (20 min, night, 8 districts) | FAIL on one check: 3239 node entries, 0 red, 0 over the line, 0 stuck, 0 ghosts, 0 AI hazards, watchdog 0, 0 overlaps, max queue 4, worst frame 29.9 ms, but **1 box stop** (a garbage truck stopped inside node `tr` behind a leader that stopped just past the node). See the known issues |
| `traffic_test` solid / overtake / expressway / ring / block | solid PASS (after the collider fix), overtake PASS; expressway, ring, block run clean (0 overlaps, 0 wrong side) |
| `pedestrians_verify --part=all` | PASS, 0 failed checks (crowd, plaza, crossing, signals and all task 3 parts); 0 people against the signal, 0 placement errors |
| `city_verify --part=all` | PASS, 0 failed checks: 43 chunk meshes, 349 boxes, 1517 kit props, 879 lenses, 13 beacons; zones, signal lenses, race hold, no pedestrian colliders |
| `regress.py roadcheck teleports fix4_settlements_verify` | REGRESS_OK: 0 missing collider samples, 30/30 teleports, 0 failed settlement checks |
| Windows export | Built, `SunwardRoads.exe` 262 MB (was 243 MB); `--qa=teleports` on the exe: 36 of 36 OK, the 6 Velmora targets included |

## QA frames and fix loops (phase G)

44 frames in `qa_output/city/after/day/` and `after/night/` (22 views, 10:30 and 22:30), plus contact sheets.
The best 12 are in `docs/screenshots/city/`.

Fix loops (shot, looked, fixed, shot again):
1. Crowd: 237 people within 120 m and a 2.17 ms update on the square. City spawn budget 230 -> 175 plus a step
   LOD (far and slow people update less often). Now 177..187 people and 0.88 ms.
2. Heights: standing people and plaza walkers were 0.2..0.3 m inside the road colliders. Spot snapping with a
   ray at the first spawn, shop doors on the kerb, square walks kept 1 m off the pavement band. Now 0 bad.
3. Physics: a kinematic car near the player had no collider for one LOD tick (test `solid`). Bodies are now taken
   at spawn and with hysteresis (take at 190 m, release beyond 205 m). `solid` PASS.
4. Night skyline: the towers were dark shapes from the expressway. Red aviation beacons on the tall heroes and
   the 4 tallest blocks, blinking 1 s on / 1 s off.
5. Views: 12 of 22 views were inside walls, behind a pole or under a roof. Re-aimed in two rounds; all 44 frames
   now show the street or the skyline.

## Known issues and what is missing

- Box stop in the soak: once in 20 min a long vehicle entered a node while its leader was still moving and then
  stopped inside the box when the leader queued just past the node. A fix that counted the leader's braking
  distance made the soak pass (0 box stops in a second 20 min run) but caused stop-line overshoots (1.2..1.7 m)
  in `city_roundabout` and a watchdog event in `city_gridlock`, so it was rejected and the tested rule stays.

- The city average is exactly at the 80 FPS budget; there is no headroom for heavier settings.
- Ring q0 p5 was 6 % lower than the baseline in one run (q2 is within budget).
- Weather matrix: frames were taken by day and at night in the default weather; rain, fog, storm and snow in
  the city were not shot separately for this report.
- At night the glass towers with every window lit look like flat bright slabs from close by.
- The QA views show the HUD (district banner, minimap); the clean photo mode was not used for them.
- City streets take part in `roadcheck` (0 missing samples) but there is no separate `city_verify --part=roads`
  step check yet.
