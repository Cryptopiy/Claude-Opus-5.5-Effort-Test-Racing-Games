# Rally report (task 7)

Murkholm Fen: a swampy forest rally zone in the west of Verdant Vale, with streams, fords, timber bridges, mud
trails, three special stages and a rallycross track. The design contract is `docs/RALLY_DESIGN.md`; this report is
what was built, what was measured and what is still missing. All numbers come from runs on the development PC
(Ryzen 7 5700X3D, RTX 5070, other programs open; logs under `qa_output/rally/`).

## What was built

| Part | Result |
|---|---|
| Zone | **Murkholm Fen**, 1.26 km² inside the outline (x about -1665..-700, z -1060..+105) plus a 50 m blend band. An overlay like the city: `region_at()` stays Verdant Vale, the HUD names the zone |
| Terrain | Hummocks and tussocks, bog hollows, the raised Crowtop ridge, stream ravines, pool basins (`rally_gen.gd`, part of the normal world bake). Outside the zone the height map is byte-identical to the pre-rally bake |
| Water | Streams **Tarnbeck** and **Mossrill** (flowing ribbons, levels never rising downstream, joining the Wend at its level); pools **Inkpool**, **Reedmere**, **Slackwater**, **Frog Hollow** and the **Peatbowl Splash**; murky peat-brown water with foam over shallow beds. One water query for everything (`World.water_level_at`) |
| Roads | 8.06 km of rally roads: the stage loop, the rallycross loop and five trails; entries from the Ring (Westmoor Lane), the Expressway (Fen Gate Road) and Pinewood Track (Ferryman's Ford across the Wend). No traffic on them |
| Crossings | **5 fords** where a rally road crosses water (Ferryman's Ford across the Wend, two through the Tarnbeck, one through the Mossrill, the Peatbowl Splash; 0.25-0.31 m deep, checked by `check_crossings.py`), **2 timber bridges** (plank deck, log rails, trestles), one at-grade stage crossroads by Sedgewallow |
| Features | **4 jumps** (Crowtop Crest, Rook's Leap, Ditch Hop, Peatbowl Table), **5 mud baths**, **3 log corduroy sections**, **2 rough sections**; lasting ruts |
| Surfaces | `mud`, `mud_deep`, `gravel_wet`, `planks`, `water_shallow`; grip by tyre type (off-road tyres win in mud) and softened by rain; water drag per wheel by depth |
| Events | **SS1 Alderwatch** 2010 m (fast forest), **SS2 Crowtop Ridge** 2058 m (crests and jumps), **SS3 Sedgewallow** 2184 m (technical swamp, 3 rival crews), **Peatbowl Rallycross** 729 m per lap (3 laps, 3 rivals); 3 jump events, a mud drift zone, 12 flags |
| Co-driver | Pace notes on screen (`pace_notes.gd`, `pace_hud.gd`): corner grades 0..6 with long / tightens / opens, crests and ford / bridge / jump / mud / logs cautions, called by distance and speed; no voice (sound is not touched) |
| Stage timing | Hidden split gates, live delta to the best run, medals, best runs and traces saved (`SaveGame.rally`) |
| Places | **Murkholm Service Park** (arch, tents, recovery truck, banners, lamps), **Old Hollin Sawmill** landmark, ford gauges, stage signs, 144 spectator spots (no colliders on people) |
| Forest | Fen biome: 16 056 trees of 6 species (spruce A/B, willow, alder, swamp birch, snags) and 19 642 plants (reeds, sedge, moss, lilies, ferns, logs); 6 m clear of every rally road |
| Blender kit | 34 props + 6 LOD models, 42 497 triangles (`assets/imported/props/rally_kit.glb`, generators in `tools/blender/rally/`, collection `SUNWARD_GODOT/Rally`). Nothing downloaded |
| Atmosphere | Mist sheets over water, a thin low fen fog eased in when the camera is inside the zone, fireflies at night, moss and wet ground tinted from the zone mask, all 5 weathers (rain softens the surfaces) |
| Car effects | Splash sheets in fords, mud clods, mud on the paint that water washes off, lasting ruts, thinner dust on wet and muddy ground |

Sound was not touched: the new surfaces use the existing tyre sound kinds, the co-driver has no voice.

## Key decisions

- **The zone is part of the world bake, not a streamed level.** Height, surfaces, mask, roads and water come out of
  the same bake as the rest of the map; outside the zone outline nothing changes. `rally_verify --part=world`
  compares heights, maps, roads and dressing outside the zone against a copy of the pre-rally bake.
- **Fords are road features, not holes in the road.** Where a rally road crosses water the profile is forced to the
  water level minus 0.25..0.35 m and the stream bed is raised to it (a riffle), so the car drives through water it
  can see, the splash, drag and wet paint follow from the wheel depth.
- **Fen fog and mist only where they belong.** The fen fog, haze and mist are gated by `fen_factor()` (the camera
  inside the zone, eased): the look of the rest of the map does not change.
- **Fen forest density with honest LOD.** The fen trees use the existing near / far stand-in path and shadow
  proxies; the fen trees and plants follow the vegetation density of the preset and the mist and fireflies the
  quality setting (low is clearly lighter, see below).
- **The one long frame was an engine allocation, not the zone.** Every zone drive had exactly one 55-78 ms frame.
  The slow-frame log (`perf slow frame:`) showed about 0.5 GB of texture memory added in that frame: the main world's
  reflection atlas, allocated the first time a tunnel reflection probe came into view beside the Ring. This was in the
  game before the rally work. `main.gd` now allocates it behind the loading screen with a tiny probe
  (`AtlasWarmup`), after which no frame over 50 ms is left in a normal run.
- **Night spray.** A constant self-light made the ford spray glow grey at night; it is now lit only by the sun, sky
  and car lamps, a ford throws a lighter spray cloud than a lake, and the splash thins by the clock at night.

## Performance

FPS average / p5, same PC. The PC was never idle (other programs used the CPU and at times the GPU), so single
runs of the drive tests scatter by up to +-25 %; the "rest of the map" numbers are therefore pooled over interleaved
runs (base, new, new, base, ...) of the commit before the rally work (`71a9487`) and the final branch.

| Run | Before | After | Budget |
|---|---|---|---|
| Zone, SS stage road drive, 1920x1080 high | - | **97.6 / 65.1**, worst frame 43.3 ms, 0 frames over 50 ms | >= 80 / 55, no frame > 50 ms |
| Zone, same, final series on a free GPU (3 runs, 180 s each) | - | **93.1 / 62.0**, **83.7 / 55.3**, **86.0 / 59.3**; worst frames 35.0 / 36.1 / 42.4 ms, 0 frames over 50 ms; memory 651 MB | >= 80 / 55, no frame > 50 ms |
| Zone, same, earlier runs (before the atlas warm-up; only the atlas frame failed) | - | 103.1 / 70.1 and 102.6 / 69.5 | |
| Zone, 1920x1080 low | - | **131.3 / 78.8**, worst 40.3 ms, memory 571 MB (high: 651 MB) | clearly lighter |
| Ring `--qa=drive --road=ring`, 1920x1080 high, 6 interleaved runs per side | 93.8 (median 90.5) | 93.1 (median 100.2), **-0.7 %** | <= 5 % |
| City route `rt_night_run`, 1920x1080 high, 6 interleaved runs per side | 89.3 (median 91.1) | 89.6 (median 88.9), **+0.3 %** | <= 5 % |
| Fixed camera spots on the Ring and in the city, frame time, 3rd round | - | **+1.4 %** overall (worst spot: the Ring beside the zone at s 3300, +4.8 %) | <= 5 % |
| Draw calls on the rest of the map | - | +4..7 % (the zone is visible from the Ring), GPU +0.5..1 ms near the zone | |
| Memory, Ring and city | about 590 MB | about 636 MB (**+45 MB**) | <= +350 MB |
| Memory, in the zone | 602 MB (`--qa-no-rally`) | 651 MB | |
| Load time to driving, median of 3 | 27.2 s | 27.3 s (**+0.1 s**); a second series 20.6 -> 21.6 s (+1.0 s) | <= +5 s |

A second high-preset zone run in the final series gave 79.6 / 49.9 with three frames over 50 ms; its samples show
32-39 ms of GPU time per frame against the normal 8-10 ms in the same places, i.e. another program was using the
GPU. Two more runs (77.5 / 40.6 and 62.1 / 38.2, worst 55 / 58 ms) were taken while a Blender Cycles render from
another project kept the GPU at 96 %; the three runs right after that render finished are the "final series" row.
All of these are listed here, not hidden; every run on a free GPU passes.

Existing graphics were not cut to win frames: the same quality presets, shadows, vegetation and effects as before.

## Tests

- `rally_verify --part=world|water|surfaces|stages|rivals|drive` (new): world outside the zone unchanged, water
  levels and fords, surface grip and rain, every stage and the rallycross drivable on three cars (rally car, sports
  car, pickup) with no resets and nobody stuck, rivals finishing.
- `python tools/check_crossings.py`: no unintended crossings, fords at most 0.4 m deep, no unflagged water sample.
- The existing regression set: drive test, scripts check, environment, final validation, road checks, teleports,
  settlements and dressing, traffic scenarios, city, police parts and chases, activities.

### Final test run

Every failure of the final run was run again on the commit before the rally work (`71a9487`, a separate worktree)
or repeated; "base" is that commit.

| Test | Final branch | Base / repeat |
|---|---|---|
| `rally_verify --part=world` (after the last dressing change), `water`, `surfaces`, `stages`, `rivals`, `drive` | 0 failures; stage drives 12 of 12, 0 resets, 0 stuck | new test |
| `rally_verify --part=perf`, 1920x1080 high, free GPU | pass (3 of 3, see above) | new test |
| `python tools/check_crossings.py` | 5 fords, 0 too deep, 0 unflagged water samples; 3 crossings expressway x city streets | base: the same 3 crossings |
| `dressing_rules_test` | RULES_OK | |
| `dressing_proplib_test` | PROPLIB_OK | base: fails on `City_Awning` (see below) |
| drive test, `check_scripts`, `final_validation`, `roadcheck`, `far_lod`, `rock_drive`, `lodswap`, `lights`, fix4 | pass | |
| teleports (editor and the exported exe) | 0 bad of all targets, the 8 rally targets included | |
| `fix2_world_verify` | p8 fails | base: the same p8 failure |
| `env_regression` | p41 fails | the same failure recorded on task 5 |
| pedestrians | 1 of 9862 "feet on the surface" | flaky, listed in the police report |
| traffic: the other 12 scenarios | pass (expressway 17 wrong-side samples, the same as in the police report) | |
| traffic `city_bus`, `city_roundabout`, `crash` | `city_bus` and `crash` fail, `city_roundabout` passes | base: all three fail (`crash` depends on the random victim) |
| traffic `city_lights` | 1 box stop | repeat: pass; base: pass |
| `police_verify` 12 parts and the chases | 0 failures except `peds` 1 (the chase ended in a bust after 22 s, nobody had to step aside) and `roadblock` 2 (the mountain chase ended before the block) | repeat: 0 and 0 |
| `city_verify --part=all` | 1 failure: the Sunward Square zone popup | base: the same failure |
| activities | every rally event starts and scores; drift zones give no result | base: drift zones give no result either (the test autopilot does not drift) |

Tests changed for the zone (the rules did not get weaker outside it):

- `dressing_rules_test`: inside the fen the clearances follow `fen_dressing.gd` (trees 6 m, plants closer), lily pads
  must lie on the water, snags may stand in it.
- `dressing_proplib_test`: the timber bridge deck and trestle hang below their origin like `City_Awning` (`HANGING`);
  `City_Awning` already failed this check on the base.
- `fix2_world_verify` p10: river bank samples covered by fen water (where the Tarnbeck and Mossrill join the Wend at
  its level) are logged, not counted.
- `qa_director` teleports accept `gravel_wet` and `planks` as road surfaces (the rallycross start stands on wet gravel).

Found by the final run and fixed in the game: the fen dressing ignored the Wend, so sedge, ferns and a few trees grew
in the river where it runs through the zone; `fen_dressing.gd` now treats the Wend as water.

## QA rounds

- Look: six rounds (`rally_verify --part=look`, 11 views x 6 conditions: dawn, day, rain, evening, night, fog;
  about 300 frames). Fixed on the way: a brown fog wall at dawn (the fen height fog is now a thin low layer that
  fades out at night and in tunnels), dust clouds in the rain (wheel dust scales with surface wetness), fireflies
  right in front of the camera, grey panes in the event arches at night and in fog (gate curtains dimmed by the
  world light, no fog on them), the grey glow of the ford spray at night.
- Driving: fords graded to the highest water across the road (every ford 0.25-0.31 m deep), timber bridge rail
  ends flared so a car off line glances onto the deck, rivals planning corners with the grip under them and
  picking cars with off-road tyres, the kit import (a sawmill wheel imported as a vehicle wheel).
- Perf: zone cost breakdown (`--part=cost`), A/B runs with `--qa-no-fen` / `--qa-no-rally`, interleaved
  base / new series, the slow-frame log that found the reflection atlas allocation.

## Screenshots

`docs/screenshots/rally/`: the 12 best frames (`01_aerial_morning` .. `12_corduroy_rain`), `zone_map.jpg`,
`compare_zone_before_after.jpg` (the same cameras before and after the zone) and `compare_outside_base_new.jpg`
(views outside the zone on the base commit and the final branch: identical).

## Known issues and limits

- Measurements on this PC are noisy (other programs); the zone budget passes on a quiet GPU, one run under external
  GPU load did not.
- No rally sounds (splashes, mud, co-driver voice): sound work stays stopped.
- Spectators are visual only (by the rules: no colliders on people).
- Midges by day (planned in the design) were not built; the fireflies at night are.
- The activities test autopilot cannot prove every event: the mud drift zone starts and scores (343 points) before
  the autopilot leaves the road, and Rook's Leap is reached at only 39 km/h (2.6 m, no medal). Crowtop Crest
  (25-27 m) and Ditch Hop (11 m) reach Gold. A player drives these normally.
