# Graphics audit (task 4, phase A)

Baseline of the look and the cost of Sunward Roads before the graphics pass, the defects found on the captured
frames, the art direction and the work plan. Everything below was measured or seen on screenshots; nothing is
assumed. Frames live in `qa_output/gfx/before/` (not committed), the best before/after pairs will be committed to
`docs/screenshots/graphics_after/` at the end of the task.

## 1. How the baseline was captured

| What | Command (after `--`) | Output |
|---|---|---|
| Location matrix | `--qa=matrix` (14 locations x 8 time/weather combos x chase/side/wide) | `qa_output/gfx/before/<loc>_<view>_t<hh>_<weather>.png`, 224 frames |
| Other cameras | `--qa=matrix --locs=vale,coast,tunnel --mviews=hood,cockpit,bumper` | same folder |
| Garage | existing garage capture, 10 cars, exterior + cockpit | `qa_output/gfx/before/garage/` |
| Drive benchmark | `--qa=drive --road=ring --speed=110 --minutes=3.2 --report=...` | `qa_output/gfx/bench/before*_q<N>.json` |
| F2 benchmark | `--qa=bench` | `qa_output/gfx/bench/before_f2_q2.log` |
| Cost by feature | `--qa=gpuprof` (one feature off at a time, GPU time of the 3D viewport) | `qa_output/gfx/bench/before_gpuprof.log` |

All runs: `--resolution 1920x1080`, `--set=fullscreen=false --set=vsync=false --set=render_scale=1.0 --set=quality=N`,
`--audio-driver Dummy`. `--set=key=value` is a new test-only override of `Settings` (never saved), needed because
`--quality=N` alone changes the environment but not the dressing density, which reads the saved player setting.

Machine: RTX 5070, 2560x1440 display. A screen recorder (OBS) was running during all measurements and takes part
of the GPU, so absolute numbers are lower than on an idle machine; before and after are measured the same way.

## 2. Performance baseline

Drive along the ring road, 1080p, windowed:

| Preset | avg FPS | p5 FPS | p1 FPS | frames > 33 ms | worst frame | draw calls | primitives | static memory |
|---|---|---|---|---|---|---|---|---|
| 0 low | 186.9 | n/m | n/m | 1 | 58.8 ms | 1500-2700 | 1.0-2.6 M | 400 MB |
| 1 medium | 132.7 | n/m | n/m | 1 | 62.0 ms | 2400-4100 | 1.8-4.6 M | 430 MB |
| **2 high** | **103.5 / 109.0** (two runs) | **79.4** | 73.1 | 1 | 52-66 ms | 3000-4950 | 2.2-5.6 M | 455 MB |
| 3 ultra | 88.8 | n/m | n/m | 1 | 65.2 ms | 3900-6100 | 3.0-7.0 M | 470 MB |

(n/m = the percentile counters were added after those runs.) The single frame above 33 ms in every run is the first
second after the loading screen. F2 benchmark on "high": avg 126.5 FPS, 1 % low 79.5, p99 12.6 ms.

**The baseline misses the task budget on "high"** (avg >= 120 FPS in the ring drive): 103-109 FPS. p5 (79) is above
the 75 FPS floor with little margin. The pass therefore has to win time back before it spends any.

### Where the GPU time goes ("high", 13:00 clear, chase camera, ms of GPU time of the 3D viewport)

| Location | frame GPU | dressing total | of it: dressing shadows | of it: dressing shaders | terrain shader | SSAO | TAA | glow | half resolution saves |
|---|---|---|---|---|---|---|---|---|---|
| vale (Festival start) | 7.3 | 5.2 | 2.4 | 1.8 | 0.7 | 0.7 | 0.4 | 0.1 | 1.9 |
| farm | 8.7 | 6.5 | 3.4 | 2.2 | 0.6 | 0.8 | 0.7 | 0.3 | 1.4 |
| highlands | 5.6 | 2.7 | 1.7 | 0.9 | 0.8 | 0.8 | 0.4 | 0.2 | 1.6 |
| millbrook | 5.7 | 3.7 | 1.3 | 1.5 | 0.3 | 0.8 | 0.6 | 0.2 | 1.7 |

Findings:

- The frame is GPU-bound (render CPU 2-4.5 ms) and **dominated by the dressing layer** (trees, bushes, hedges, rocks,
  houses): 50-75 % of the GPU frame. Shadow passes alone draw 2-3x the triangles of the visible pass
  (vale: 1.8 M visible, 3.5 M in shadows; farm: 1.3 M visible, 4.2 M in shadows).
- `foliage.gdshader` has a `discard` (per-tree LOD dither). That forces the fragment shader into the depth
  pre-pass and into all four shadow cascades for every tree: replacing the dressing materials by a flat opaque
  one saves 0.9-2.2 ms with the same geometry.
- Only 1.4-1.9 ms depends on resolution. The terrain shader (about 44 texture fetches per pixel) costs
  0.3-0.8 ms: worth trimming, but it is not the bottleneck.
- Sky (real-time radiance), volumetric fog (off in clear weather) and road shader are below 0.15 ms each.

Consequence for the plan: new texture detail is paid for by (a) cheap shadow casters for vegetation (opaque
low-poly shadow proxies, no `discard` in shadow passes), (b) a real LOD chain for trees, (c) fewer terrain fetches.

## 3. Visual baseline: top defects

Frame names are in `qa_output/gfx/before/`.

| # | Defect | Frames |
|---|---|---|
| 1 | Flat, uniform lighting: no contact shadows, weak ambient occlusion, no bounce; objects float on the ground | `farm_side_t13_clear`, `millbrook_side_t13_clear` |
| 2 | Night and dawn (06:00, sun at -6 deg) are almost black outside the headlight cone; nothing is readable | `vale_wide_t23_clear`, `coast_chase_t06_clear`, `highlands_chase_t23_clear` |
| 3 | Terrain is neon-saturated uniform green with visible tiling and no detail hierarchy (no macro / meso / micro) | `coast_side_t13_clear`, `lighthouse_wide_t13_clear`, `festival_side_t13_clear` |
| 4 | Trees are faceted single-colour blobs and cones: no leaves, no translucency, no depth in the crown | `lake_side_t13_clear`, `highlands_side_t13_clear`, `millbrook_chase_t13_clear` |
| 5 | Buildings are single flat colours: no brick / plaster / roof texture, windows are flat dark quads | `farm_side_t13_clear`, `millbrook_side_t13_clear`, `gullhaven_wide_t13_clear` |
| 6 | Asphalt is a blurry noise: no aggregate, cracks, patches or seams, smears at grazing angles | `festival_chase_t13_clear`, `vale_bumper_t13_clear` |
| 7 | Gullhaven seafront and the bridge deck: blotchy white-grey pattern, huge untextured grey walls | `gullhaven_chase_t13_clear`, `bridge_chase_t13_clear` |
| 8 | Mesa cliffs are nearly black-brown in daylight, strata read as striped boxes | `mesa_side_t13_clear`, `mesa_wide_t13_clear`, `gorge_side_t13_clear` |
| 9 | Clouds are blocky and flat-lit, the overcast sky is a uniform grey | `gullhaven_side_t13_clear`, `vale_chase_t13_cloudy` |
| 10 | Rain and fog flatten the picture; long white rain streaks; the wet road shows no reflections | `vale_chase_t13_rain`, `highlands_side_t13_rain` |
| 11 | Water: the same ripple up to the horizon, no shore foam, no depth colour | `bridge_side_t13_clear`, `gullhaven_side_t13_clear`, `lake_wide_t13_clear` |
| 12 | Tunnel: untextured walls, blown-out lamp blobs | `tunnel_side_t13_clear`, `tunnel_chase_t13_clear` |
| 13 | Cars: coarse sparkling paint flakes, dark flat interiors, glass without reflections | `vale_hood_t13_clear`, `garage/car_06_vortex_x_cockpit`, `coast_cockpit_t13_clear` |
| 14 | Sunset turns the whole scene into an orange monochrome with crushed shadows | `farm_wide_t19_clear`, `gorge_wide_t19_clear`, `highlands_chase_t19_clear` |
| 15 | Road verge is a noisy dark gravel band; crop rows alias in wide shots | `coast_side_t13_clear`, `vale_wide_t13_clear` |

Not a game defect: `tunnel_wide_*` frames put the test camera above the tunnel inside the hill.

## 4. Art direction

Clean semi-realistic PBR with light stylisation, readable at speed, one style for the whole island.

- **Materials**: every surface gets real texture detail at three scales (macro colour variation over tens of
  metres, meso pattern at 1-3 m, micro normal detail), physically plausible albedo (nothing darker than about 0.03
  or brighter than about 0.85 linear), roughness variation instead of a constant.
- **Palette**: the authored colours of the regions and of every building stay; textures modulate them (tint =
  authored colour / texture mean), so the world keeps its identity and nothing has to be re-painted.
- **Light**: a warm sun and a cool sky fill with visible ambient occlusion and contact shadows; nights are dark blue,
  not black; sunsets keep colour separation; overcast keeps local contrast.
- **Vegetation**: leaf-card crowns with alpha, soft shading normals and translucency, wind with gusts.
- **Readability**: the road, its markings and the traffic stay the highest-contrast elements at any hour.

## 5. Work plan

| Phase | Work | Expected visual gain | Cost / risk |
|---|---|---|---|
| B | Procedural PBR library (`tools/make_pbr_library.py`, 2K/1K, BC7 + mips): asphalt, concrete, pavement, brick, stone, plaster, stucco, roof tile / slate, wood, metals, bark x3, rock, sandstone, sand, pebbles, grass, field, dirt, gravel, snow, leaf atlases | Base for everything else | about 60 MB VRAM; generator must stay reproducible |
| B | Terrain shader: new sets, height blending, macro variation, anti-tiling, calmer palette, verge blend, wet look; fewer fetches (branching by region weights) | Defects 3, 8, 15 | neutral or faster |
| B | Road shader: aggregate asphalt, cracks, patches, seams, worn markings, concrete decks, tunnel walls, pavements | Defects 6, 7, 12 | about +0.1 ms |
| C | Lighting: night / twilight readability, sky and cloud shading, sunset grading, AO and contact shadows, SSR / probes for wet roads and water, measured SDFGI decision | Defects 1, 2, 9, 10, 14 | SDFGI and SSR only if they fit |
| D | Vegetation: leaf-card trees from the Blender nature kit, LOD chain + far stand-in, opaque shadow proxies, foliage shader without `discard` in shadows, rocks with triplanar detail, water shader | Defects 4, 11 and the main FPS win | Blender work, re-bake of merged props |
| E | Buildings and props: PBR material remap by Blender material name, triplanar texturing, vertex AO, windows; cars: paint, glass, interior, lights | Defects 5, 13 | shader per kit material, draw calls unchanged |
| F | Post / AA / scaling options, settings and menus, pipeline warm-up | Options for weaker machines | none on "high" |
| G | At least four review rounds over the full matrix, dynamics shots, regressions, export check, docs | | |

Performance target after the pass ("high", 1080p, ring drive): avg >= 120 FPS, p5 >= 75 FPS, no new hitches.
