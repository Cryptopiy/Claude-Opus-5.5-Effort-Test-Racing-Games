# Murkholm Fen: rally zone design (task 7)

Phase A deliverable: site survey, layout, the world-generation changes (water, fords, surfaces), the runtime
pieces, budgets, risks and the test plan. All names are invented for this game. The plan data will live in
`scripts/rally/rally_layout.gd`, the single source of truth. After the bake, `tools/rally/plan_png.gd` renders
the plan from the baked world and replaces the image below.

![Murkholm Fen plan](rally_plan.png)

*Planning render: 1 px = 2 m, x -1800..-600, z -1080..+220, north up, 100 m grid, 5 m contours. It was drawn
from the 10 m survey grid of the current world.*

- Yellow: existing roads.
- Red: the stage loop (SS1 / SS2 / SS3).
- Orange: the rallycross.
- White: the entries and links.
- Pink: trails.
- Blue: the Wend, the two new streams and the bog pools.
- White disc: the service park. Brown dot: the sawmill.

## 1. Site survey (before)

`tools/rally/scout_site.gd` writes `qa_output/rally/site/`: `site_map.png`, a hillshade with roads, river and
2 m contours; `grid10.txt`, a 10 m height grid; `river.txt`; `roads.txt`.

| Area | Height | Character |
|---|---|---|
| South, x -1600..-850, z -350..+60 | 21..37 m | flat farmland, falling east to the Wend (21..24 m at x -820) |
| Middle ridge, x -1400..-1300, z -550..-300 | 40..69 m | a low north-south ridge with crests |
| North, x -1300..-800, z -1000..-650 | 60..140 m | hills with a valley at x about -1080, which Tarnbeck will follow |
| River Wend (east edge) | level 27.4 at z -440, 26.3 at z -280, 21.1 at z -85, 19.6 at z 0 | channel 32 m at the bank top, 2.6 m deep |

**Neighbours that must not change:**
- The **Sunward Ring** runs along the west edge: x about -1712 at z -200..0, -1670 at z -400. Its Highmoor
  switchbacks reach x -1382 at z -560 / -826 / -1085.
- The **Sunward Expressway** runs along the south: z 60 at x -1660, 120 at x -1380, 150 at x -1050.
- **Pinewood Track** (`forest_track`) is beyond the river, about 40..80 m east of the water.
- The `dz_highmoor` drift zone sits on the switchbacks.
- `dj_pinewood` (ramp at (-760, -200)) and `flag_pinewood` are on `forest_track`.

**Before frames:** `qa_output/rally/before/`. Three aerial views (from the south-east, north and west), ground
views (meadow, river lowland, northern forest) and the view from the expressway. The site today is farmland
patchwork with hedges, a few oak copses and a pine forest on the northern slopes.

**Baseline benchmarks** (`python tools/gfx/perf_batch.py rally_base`, PC load 32..39 %):

| Run | avg | p5 | mem |
|---|---|---|---|
| ring 1920x1080 high | 104.9 | 56.5 | 590 MB |
| ring 1600x900 q2 | 98.0 | 52.6 | 592 MB |
| city 1600x900 q2 | 82.3 | 60.4 | 594 MB |
| city 1920x1080 high | 88.4 | 65.2 | 592 MB |

These are noisy: the PC had other heavy programs open. Before/after numbers will come from back-to-back
batches in the same session. A copy of `data/world/`, `events.json` and `city.json` is in `qa_output/rally/`
for the diffs.

## 2. Names

- Zone: **Murkholm Fen**.
- Streams: **Tarnbeck**, from the northern valley; **Mossrill**, from the western ridge.
- Pools: **Inkpool**, **Reedmere**, the **Slackwater** backwater by the Wend and **Frog Hollow**.
- Special stages:
  - **SS1 Alderwatch**: fast forest.
  - **SS2 Crowtop Ridge**: hills, crests and jumps.
  - **SS3 Sedgewallow**: technical swamp.
- **Peatbowl Rallycross.**
- **Murkholm Service Park.**
- **Old Hollin Sawmill**, the landmark.
- Roads and trails: **Fen Gate Road** (entry from the expressway), **Westmoor Lane** (entry from the ring),
  **Ferryman's Ford** (across the Wend to Pinewood Track), **Hollin Mill Track**, **Sedge Cut**, **Peatbowl Link**.

## 3. Layout

The zone is an overlay like the city, not a fifth region: `region_at()` stays Verdant Vale, `zone_at()` says
"Murkholm Fen". The zone outline is a polygon from about x -1640..-700 and z -1060..+60 with a 60 m blend band.
It keeps at least 90 m from the ring, the expressway and Pinewood Track, so their carving reach never sees a
changed natural height. The only planned exceptions are the three entry junctions.

| Road | Class | Planned length | What |
|---|---|---|---|
| `mire_loop` | RALLY_STAGE (6 m, loop) | ~6.6 km | SS1 + SS2 + SS3 and the park section |
| `mire_cross` | RALLY_CROSS (10 m, loop) | ~0.8..1.0 km | Peatbowl Rallycross: mixed gravel, mud, a water splash and a jump |
| `mire_entry_s` | RALLY_STAGE | ~0.15 km | Fen Gate Road, from the expressway to the park |
| `mire_entry_w` | RALLY_TRAIL | ~0.1 km | Westmoor Lane, from the ring to the rallycross |
| `mire_cross_link` | RALLY_TRAIL | ~0.1 km | Peatbowl Link, rallycross to park |
| `mire_ford` | RALLY_TRAIL | ~0.16 km | Ferryman's Ford, across the Wend (stone riffle ford) to Pinewood Track |
| `mire_mill` | RALLY_TRAIL | ~0.3 km | Hollin Mill Track, past the sawmill, over Tarnbeck |
| `mire_cut` | RALLY_TRAIL | ~0.07 km | Sedge Cut between SS1 and SS3 |

The total planned length is about 8.3..8.8 km. The meander adds 5..8 %, and the stage lengths are trimmed
after the first bake so every stage measures 2.0..3.5 km.

**Stages.** Each stage is an s-range of `mire_loop`. Liaison gaps of about 40 m sit between them.

- **SS1 Alderwatch** (~2.1 km), park to (-1265, -595). Four long wavy legs between the ring and the park: fast
  sweepers, two hairpins, crests over the middle ridge, a wooden bridge over Mossrill.
- **SS2 Crowtop Ridge** (~2.3 km), to (-1005, -590). It climbs to about 110..135 m in three lobes over the
  northern hills. Crests and two jumps, a ravine bridge, Tarnbeck fords, and a view down to the fen.
- **SS3 Sedgewallow** (~2.4 km), back to the park. A tight swamp section: Tarnbeck and Mossrill fords,
  corduroy (log) causeways over the bog, mud baths, ruts, a jump over a drainage ditch, Inkpool and the
  Slackwater beside the road.

**Rallycross.** A compact loop west of the park, with a joker-style chicane, a water splash and a tabletop
jump.

**Free driving.** Meadows and clearings stay drivable between the roads. Every bog pool has a shallow side
(at most 0.4 m) so a car that slides in can always drive out. Deep water (Wend channel, pool centres) resets
the car as before.

## 4. World generation changes

**Road classes.** Add `RALLY_STAGE`, `RALLY_CROSS` and `RALLY_TRAIL` at the end of the `RoadClass` enum.
`is_paved()` and `is_city()` change from "class >= CITY_AVENUE" to an explicit range, so the new classes are
neither paved nor city. None of them carries traffic. Their profile smoothing is short (30..40 m) so the
roads follow the ground (crests), and the grade limit is 16..18 %.

**Terrain.** `scripts/rally/rally_gen.gd` (owned by `WorldGen`, like `CityGen`) is applied in
`natural_height()` after the river shaping and is masked by the zone blend:
- hummocks and tussocks (0.3..1.2 m noise), bog hollows, a raised northern ridge line;
- stream ravines with undercut banks;
- pool basins.

Outside the zone blend it returns the height unchanged. The Wend's water levels are computed with the rally
overlay switched off (`_skip_rally`, like `_skip_lakes`), so the river and everything downstream of it keep
their levels.

**Water: one system for all water.** `WorldGen` gets a list of streams (polyline, half width, depth; levels
from the terrain like the Wend: always below the bank ground and never rising downstream; each joins the Wend
at its level) and pools (centre, radius, level from the rim).
- `World.water_level_at()` asks sea, lakes, Wend, streams and pools.
- `World._build_water()` builds stream ribbons with flow along the ribbon UV and pool discs. Both use murky
  water (low `clarity`, peat brown).
- The water shader gains the UV flow and a foam boost over shallow beds, which puts foam on fords.

**Fords and bridges.** For rally roads, `_process_road` gets an explicit exception: where a sample is over a
stream, the Wend or a pool, the crossing is either:
- a **ford**: the profile is forced to `level - depth` (0.25..0.35 m) with ramps at the class grade, the stream
  bed is raised to the road across the crossing (a riffle), no bridge flag and no 6.5 m clearance; or
- a **wooden bridge**: the deck is 1.2..2 m above the water, bridge flag plus a "timber" bit, and the deck,
  rails and trestles are built by the rally builder instead of the concrete bridge.

Which crossing is which is listed in `RallyLayout.CROSSINGS` by position.

**Surfaces.** New `SurfaceData` resources are appended to `Surfaces.IDS` and `MAP_IDS` (map bytes 8..12):
`mud`, `mud_deep`, `water_shallow`, `gravel_wet`, `planks`. A 1 m surface map `data/world/rally_surface.png`
covers the zone and is written by the bake from the road features and the terrain:
- mud baths and ruts;
- ford beds;
- planks on bridges and corduroy;
- wet gravel on the rallycross and the park;
- mud and deep mud on the bog ground off the roads.

`World.surface_at()` reads it first inside the zone. Rally road colliders carry `terrain` metadata, so wheels
on them use the same lookup. A 2 m RGBA mask `data/world/rally_mask.png` holds:
- R: zone weight (fen ground, no fields or hedges);
- G: mud;
- B: wet / waterlogged ground;
- A: moss and peat.

It drives the terrain and road shaders.

**Exactness outside.** `tools/city/diff_heights.gd` and `diff_roads.gd` compare the new bake with the copy in
`qa_output/rally/world_before/`. Expected differences are only inside the zone outline and at the three entry
junctions. `events.json` is compared event by event; every event outside the zone must be identical.

## 5. Runtime pieces (`scripts/rally/`, optional subsystem `Game.rally`)

- `rally.gd`: zone state ("Now entering"), stage registry, teleports, map markers, police and traffic rules
  in the zone, weather coupling (rain makes mud deeper and slipperier).
- `rally_builder.gd`: wooden bridges, corduroy logs, ford stones, boardwalks, piers, the sawmill, the service
  park, tapes, signs, hay bales, tyre stacks. It uses the Blender kit `rally_kit.glb`.
- `rally_water_fx.gd` (extends `scripts/fx/`, called from `car_effects.gd`): water splashes and bow waves,
  mud spray and clods, persistent ruts in soft mud.
  - Mud build-up and wash-off use the existing dirt channel.
  - Water drag is added in `CarController` through a water lookup callable: zero where there is no water, so
    `drive_test` stays identical. It grows with depth and speed.
- `rally_stage.gd` (activity): a timed stage with splits, delta to best, medals and rewards. Rewind is off.
- Rally races use the road race activity with rivals on the rallycross and on SS3.
- `pace_notes.gd` + `pace_hud.gd`: on-screen co-driver. Compact arrows with severity 1..6 from the road
  curvature, plus ford / jump / bridge / crest warnings, timed by speed. The look follows `ui_style.gd`.
- Events in the zone come from `EventPlanner` with a separate rally list:
  - 3 stages, 2 races, the rallycross;
  - a mud drift zone and 3 jumps;
  - 12 flags.
  - Existing events are untouched.
- Spectators at the starts and jumps use the pedestrian system (no colliders).
- Police: ambient patrols never route into the zone. A chase can continue in; sedans lose grip and fall back,
  SUVs keep up. During rally events the police is off.

## 6. Vegetation and models (Blender, collection `SUNWARD_GODOT/Rally`)

`assets/imported/props/rally_kit.glb` (scripts in `tools/blender/rally/*.py`):
- trees: Spruce A/B, Willow, Alder, Swamp Birch, dead Snag, Stump with roots, fallen Log;
- plants: Reeds clump, Sedge tuft, Moss hummock, Lily pads, Fern;
- structures: Corduroy log section, Timber bridge pieces (deck, rail, trestle), Boardwalk, Fishing pier,
  Sawmill (shed, saw bench, log stacks), Hut;
- the service park: Service arch, Tent, Recovery truck, Banner, Tape post, Tyre stack, Stage sign, Ford gauge.

The dressing gets a "fen" biome driven by the rally mask:
- dense spruce and birch on dry ground, willow and alder along water;
- snags in the pools, reeds and lilies in the shallows, sedge and moss on the hummocks, fallen logs and ferns;
- 6 m clear of every rally road, thinned at hairpins so stages stay readable.

Trees use the existing LOD and shadow proxy path.

## 7. Atmosphere

- Low ground fog over water and bog: local fog volumes on the water, stronger in the morning and at night.
- A wet sheen on the fen ground and mud.
- Midges by day and fireflies at night near water: one small pooled particle system near the camera.
- Light shafts only if a measurement shows they are cheap.
- All 5 weathers. Rain and storm raise the mud depth: drag and a `wet_slide` factor go up through
  `CarController.wetness`.

## 8. Budgets and checks

- In the zone, 1920x1080 high: average at least 80 FPS, p5 at least 55, no frame over 50 ms.
- Rest of the map: at most 5 % worse than the baseline. Memory at most +350 MB. Load time at most +5 s.
- The low preset must be clearly lighter: fog volumes, midges and dense undergrowth scale with quality.

Tests:
- `tools/tests/rally_verify.tscn -- --part=world|water|surfaces|stages|rivals|perf|shots`.
- The existing regression set stays green.
- `tools/check_crossings.py` learns that fords and rally junctions are intended.

## 9. Risks

| Risk | Mitigation |
|---|---|
| Road profile smoothing raises fords | fords are forced after the grade limit, with ramps re-limited around them |
| Zone changes leak into the ring or expressway carve | 90 m clearance, `_skip_rally` for the river setup, height diff after every bake |
| Dense forest costs FPS | per-chunk MultiMesh like the existing forest, far LOD, instance budget measured in the phase B prototype |
| Water drag changes `drive_test` | the lookup is empty unless water exists at the car; `drive_test` is re-run |
| Event planner moves existing events | the rally list is planned after the existing ones; new roads avoid existing gates by more than 150 m; `events.json` diff |
| AI stuck in fords or mud | the rivals' recovery already handles "stuck"; per-surface speed caps in their corner planner; `rally_verify --part=stages` drives three car types |
