# Blender -> Godot asset conventions (Sunward Roads)

Single source of truth shared by the Blender authoring scripts (`tools/blender/`) and the Godot code
(`scripts/vehicle/car_factory.gd`, `scripts/world/*`). Change both sides together.

## General
- 1 Blender unit = 1 m. Master file: `Opus55ForzaUltracodeEffort.blend` (never loaded at runtime).
- Root collection `SUNWARD_GODOT` with children `Cars`, `Traffic`, `Props`, `Nature`, `Roadside`,
  `Settlements`, `Landmarks`, `Collision`. Each exported asset lives in its own child collection
  (e.g. `Cars/Car_kestrel_r4`). The default Cube/Light/Camera are moved to `_Default_Unused` (hidden,
  never exported).
- Export: glTF 2.0 binary (`.glb`), +Y up, modifiers applied, selection only, no cameras/lights/animations.
  Output under `assets/imported/<category>/`. Godot imports with `godot --headless --import`.
- No external assets, no AI generation, no downloaded textures. Materials are plain PBR values
  (base colour / metallic / roughness / emission); textures, if any, are generated procedurally in Blender
  and packed into the .glb.
- Ground textures for `assets/shaders/terrain.gdshader` (albedo with roughness in alpha + tangent
  normal, `assets/textures/terrain/<name>_albedo/_normal.png`) are generated in place by
  `tools/make_terrain_textures.gd` (Godot headless script; periodic noise -> exactly tileable).
  Regenerate with: `Godot_console.exe --headless --path <project> -s tools/make_terrain_textures.gd`
  (wrapped in timeout, ~2.5 min). Import settings for these PNGs: VRAM compressed + mipmaps
  (`compress/mode=2`, `mipmaps/generate=true`).
- No unnamed objects (`Cube.001` etc.) in exported assets.

## Axes
- Blender is Z-up. Vehicles face **Blender +Y**. After export Godot sees the vehicle facing **-Z**
  (Godot forward), with **+X = right side**, +Y = up.
- Vehicle root origin: on the ground plane (Z=0 = bottom of tyres at rest), centred laterally,
  longitudinally at the midpoint between front and rear axles.

## Vehicle object names (player cars and traffic vehicles)
| Object | Notes |
|---|---|
| `<car_id>` (Empty) | root of the car, everything parented to it, identity transform at origin |
| `Body` | painted shell + trim/grille/chrome details. Material slots: `Paint`, `Trim`, `Chrome`, `Grille`, optional `Carbon`, `Underbody` |
| `Glass` | all windows, single material `Glass` (transparent) |
| `Interior` | seats, dash, gauges, console, door cards, floor (materials `Interior`, `InteriorDark`, optional `Gauge`) |
| `SteeringWheel` | origin at hub. Object-local +Y = steering column axis pointing toward the dashboard; rim in local XZ plane. Code spins it about its local column axis |
| `Wheel_FL`, `Wheel_FR`, `Wheel_RL`, `Wheel_RR` | tyre + rim + brake disc, **origin at axle centre, identity rotation/scale applied**, spin axis = X. Left wheels are geometry-mirrored so the rim faces outward. Materials `Rubber`, `Rim`, `BrakeDisc` |
| `Caliper_FL` ... `Caliper_RR` | origin at the same axle centre; steers with the wheel but does not spin. Material `Caliper` |
| `Lights_Head` | front lamp lenses, material `HeadlightLens` (emissive white) |
| `Lights_Tail` | rear lamp lenses, material `TaillightLens` (dim red emissive) |
| `Lights_Brake` | brake lamp lenses, material `BrakeLens` (red; code boosts emission when braking) |
| `Lights_Reverse` | reverse lamps, material `ReverseLens` (white; code enables when reversing) |
| `Socket_HeadlightL/R` | Empties at the headlamp centres (code adds SpotLight3D) |
| `Socket_Exhaust` (+ optional `Socket_Exhaust2`) | Empties at exhaust tips (code adds particles/backfire) |
| `Socket_CamHood`, `Socket_CamCockpit`, `Socket_CamBumper` | Empties for camera positions (cockpit = driver eye point) |

Material names may carry a suffix (e.g. `Paint_kestrel_r4`); Godot matches by the prefix token.

## Car roster (ids are used in file names and data)
| # | id | Name | Class / layout |
|---|---|---|---|
| 1 | `kestrel_r4` | Kestrel R4 | compact hot hatch, FWD |
| 2 | `aurelia_sedan` | Aurelia Saloon | everyday 4-door sedan, FWD |
| 3 | `brute_68` | Brute 68 | classic muscle car, RWD V8 |
| 4 | `sora_s2` | Sora S2 | sports coupe, RWD |
| 5 | `castellan_gt` | Castellan GT | front-engine grand tourer, RWD V12 |
| 6 | `vortex_x` | Vortex X | mid-engine supercar, AWD |
| 7 | `granite_rally` | Granite RS | rally car, AWD |
| 8 | `ridgeback_sx` | Ridgeback SX | off-road SUV, AWD |
| 9 | `hauler_2500` | Hauler 2500 | pickup truck, RWD-biased 4x4 |
| 10 | `lark_roadster` | Lark Roadster | vintage open roadster, RWD |

## PBR texture library and graphics assets (task 4)

- All surface textures come from `tools/make_pbr_library.py` (numpy + scipy + Pillow, periodic noise only, nothing
  downloaded or AI-generated). It writes into `assets/textures/pbr/`:
  - `<set>_a.png`: sRGB albedo in RGB, height in A.
  - `<set>_n.png`: linear; RG = normal x/y (x along +u, y down the image), B = roughness, A = AO.
  - `<name>_leaf.png`: leaf atlases (2 x 2 cells, sRGB colour + alpha).
  - `library.json`: tile size in metres, mean linear albedo and mean roughness per set.
  - `.import` files: VRAM BC7 + mipmaps.
  Regenerate with `python tools/make_pbr_library.py [set ...]` (about 2 min), then `Godot --headless --import`.
- Authored colours stay authoritative: shaders tint a set by `wanted colour / PbrLibrary.mean(set)` so a region,
  building or prop keeps its palette while gaining texture detail. If a set is regenerated, `library.json` is updated
  with it; do not hand-edit the means.
- Shared shader includes: `triplanar.gdshaderinc` (object/world triplanar sampling of a set), `ground_layer.gdshaderinc`
  (height-blended ground layers), `ground_palette.gdshaderinc` (region colours shared by terrain and grass),
  `road_verge.gdshaderinc` (verge colours shared by road and terrain).
- Kit props are textured by material name (`PropLibrary` applies the shaders, the maps live in
  `scripts/world/dressing_materials.gd`): building kit materials `BK_*` -> `building_facade.gdshader` through
  `FACADE_SETS` (e.g. `BK_Brick` -> brick, `BK_Plaster` -> plaster, `BK_Roof_Tile` -> roof_tile, `BK_Barn_Red` ->
  wood_planks), window glass -> `window_glass.gdshader`, `NK_Rock` / `NK_Sandstone_*` -> `rock.gdshader`, sign faces
  and reflectors -> `retro_sign.gdshader`. A new kit material needs an entry there, otherwise it keeps its flat
  Blender colour. Material and object names in Blender are unchanged by this pass.
- Vegetation LOD (Blender, `tools/blender/props/nature_lod.py`): `SUNWARD_GODOT/Nature/NatureLod` holds
  `<Prop>_Cards` (leaf cards over the crown shells, puffed normals, colour attribute `Col` = tint/AO, alpha = per-card
  phase) and `<Prop>_Low` (decimated) for every vegetation prop of the nature kit, which itself stays untouched.
  Exported to `assets/imported/props/nature_lod.glb`, then re-imported and pre-merged by `tools/bake_props.tscn`.
  `<Prop>_Low` of a tree is also its shadow caster near the camera (`PropLibrary.shadow_proxy()`): keep its
  silhouette close to the full model when changing the decimation.
- Car glass is `assets/shaders/car_glass.gdshader` (Fresnel alpha, shared by player and traffic cars); car paint flakes
  fade out when they are smaller than a pixel.

## Pedestrians and bicycles (task 3)

- All people and bicycles are procedural (`scripts/pedestrians/pedestrian_meshes.gd`): 19 looks (height, build, skin, hair,
  clothes, hats, bags, backpacks) and one bicycle. No external models or textures are used, so there are no third-party
  sources or CC0 licences to record. Vertex colours only; limb id in UV.x drives the vertex-shader animation
  (`assets/shaders/pedestrian.gdshader`). Pavements use `assets/shaders/sidewalk.gdshader` (procedural tiles).
- No physics bodies or areas for people (see docs/SYSTEM_CONTRACTS.md "Pedestrians").

## City kit (task 5)

- Blender collection `SUNWARD_GODOT/City` in the master `.blend`, built by `tools/blender/city/city_kit.py`,
  `city_kit_street.py` (signal pole / mast arm / heads, city lamps, bus shelter, benches, bins, bollards, signs) and
  `city_kit_heroes.py` (hero buildings). Exported to `assets/imported/props/city_kit.glb` with
  `city_kit_meta.json`; nothing existing in the file was removed or renamed.
- Signal lenses are not meshes in the kit: `city_buildings.gd` draws them as MultiMesh spheres from
  `data/city/city.json` so their colour follows `Game.city.signals`.
- Blocks are generated by `tools/bake_city.gd` and merged per grid chunk (`assets/imported/city/merged/city_X_Z.res`,
  `_t` = transparent / glass part). Procedural PBR facades from the task 4 library, no external textures.
- New traffic vehicles: `taxi_city`, `bus_city`, `garbage_truck` (`tools/blender/traffic/*.py` ->
  `assets/imported/traffic/*.glb` + `.json`, data in `data/traffic/*.tres`), same object naming as the other
  traffic vehicles.
