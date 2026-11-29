# Velmora: city design (task 5)

Phase A deliverable: site survey, street plan, the intersection / signal architecture, the build and bake
pipeline, budgets and risks. The plan data lives in `scripts/city/city_layout.gd` (single source of truth);
`tools/city/plan_preview.gd` renders it over the current terrain and prints the statistics quoted below.

![Velmora street plan](city_plan.png)

*Plan, 1 px = 1 m, x -680..380, z -480..400 (north up, Mirror Lake at the top).*

- Line colours: yellow is MAIN (2+2), white is Crown Avenue, light grey is STREET, brown is old-town LANE.
- Node colours: red is signalised, blue is priority (give way / stop), orange is all-way, cyan circles are roundabouts.
- Magenta dots are one-way streets.
- Yellow discs are hero buildings. The dark segment is the expressway viaduct.
- The tints are the districts. The white polygon is the levelled city ground.

## 1. Site survey (before)

**Where.** The centre of the Verdant Vale between Mirror Lake (centre (-40, -600), R 150, level 28.84) and the
Sunward Expressway, crossed by Mirror Lake Road (`lake_road`) on the east and Orchard Backroad (`backroad`) on
the south.

**Height survey.** `tools/city/scout_site.gd` produced a height table with 50 m steps and the site map
`qa_output/city/site/site_map.png`.

- The pocket x -600..380, z -420..400 is a gentle slope: y about 26..38, falling about 1 % to the south.
- **East edge:** east of x 380 the Ochre Mesa foothills rise steeply (x 400: +3..+9 m, x 450: +12..+40 m above
  the plane). The city stops at x about 395.
- **Lakeside basin:** x -250..-100, z -350..-150 lies 4..9 m below the plane. It is filled by the pedestal.
- **South-west:** x -550..-250, z 200..450 is a hill 5..11 m above the plane. It is cut down to the pedestal and
  blended back over 120 m outside the outline.

**Roads in the box today:**
- the expressway (HIGHWAY, at grade, west to east at z about 140..200);
- `lake_road` (REGIONAL, T on the expressway at (300, 112), north along x about 285..300 to the lake);
- `backroad` (STREET, from the ring, ends on the expressway at (-60, 195));
- `vale_loop` (REGIONAL, branches off `backroad` at (-140, 420)).

**Events in the box:**
- the start of `st_valley_express` at (-426, 169);
- the speed zone `sz_expressway` at (-276, 184);
- `st_mirror_lake` and the `dj_lakeshore` danger jump on `lake_road`;
- several collectible flags.

**Screenshots before.** They are in `qa_output/city/before/`:
- expressway at s = 1250 / 1600 / 1900 m and `lake_road` at s = 250 / 500 m;
- each spot has an aerial view and chase views;
- a contact sheet is in `sheet1.jpg`.

**Baseline benchmarks** (exe-equivalent `--qa=drive`, 1600x900 window, preset q2 unless noted, logs in
`qa_output/city/before/`):

| Run | avg FPS | p5 FPS | worst frame | draws | memory |
|---|---|---|---|---|---|
| Ring road, 192 s, q2 | 118.4 | 83.4 | 52 ms | ~3000..4300 | 444 -> 524 MB |
| Ring road, 192 s, q0 | 132.2 | 96.7 | 64 ms | - | 425 -> 453 MB |
| City site, expressway s 878..2936, q2 | 122.1 | 86.8 | 25 ms | 2900..4270 | 453 -> 488 MB |
| City site, `lake_road` s 75..690, q2 | 63.1 | 42.9 | 34 ms | ~3900 | 452 -> 520 MB |

The `lake_road` run is CPU bound already: proc 20..24 ms with rendering CPU 8 ms, looking over the lake and the
dense lakeside dressing. That stretch becomes the east edge of the city, so this is risk R1 (section 12).

## 2. Concept and names

The city is **Velmora**, a medium river-plain town with an old core and a newer grid. All names are original.

| District | id | Character |
|---|---|---|
| Old Velmora | old | Irregular lanes (5.6 m), cobbled Old Market square (all-way node, 5 arms), Velmora Town Hall with a clock tower, St Aldric Cathedral, cafés, 2..4 floors |
| Crown Quarter | downtown | Grid around Crown Avenue (2+2, planted median), Sunward Square plaza with a fountain, 8..14 towers 30..110 m (Crown Tower 110 m), Lantern Theatre, Museum of the Vale |
| Larkfield | residential | North and east belt: blocks of 4..9 floors, Larkfield School, Larkfield General Hospital, corner shops; Larkfield East across `lake_road` |
| Ferrow Yards | yards | Industrial and commercial edge at the expressway entry: warehouses, Ferrow Galleria mall, gas station, car dealer, depot |
| Southgate | southgate | South of the viaduct: low-rise outskirts (cottages, fences, garages), Southgate Arena (stadium), Orchard Circle roundabout |
| Lakeside Park | park | Big park on the lake shore with a pond; Elm Green is the small square; Sunward Square is the plaza |

Hero buildings (10, more can be added in phase D):
- Crown Tower, Velmora Town Hall, St Aldric Cathedral;
- Velmora Central Station, Lantern Theatre, Ferrow Galleria;
- Larkfield General Hospital, Southgate Arena, Museum of the Vale, Larkfield School.

The skyline seen from 2..4 km is Crown Tower, 3..5 more towers of 60+ m, the cathedral spire and the town
hall clock tower.

"Now entering" works by zone. `district_at()` picks a district polygon. The HUD shows "Velmora · Crown
Quarter" and so on. The world keeps its 4 regions and the city is not a 5th region: the region of the point is
still Verdant Vale for weather, music and the region discovery.

## 3. Street network

**Plan statistics** (from `plan_preview.gd` over the v2 layout):

| | Value |
|---|---|
| New city streets | 132 road pieces, **11.71 km** |
| Roundabout loops | 0.28 km (Wend Circle R 21 m, Orchard Circle R 24 m) |
| Existing roads re-used as urban streets | about 0.9 km: `lake_road` x 285..300 z -300..112 and the expressway viaduct 0.62 km |
| Total street length inside the city | about **12.9 km** |
| Blocks (closed areas between streets inside the outline) | **67**, 0.52 km² of blocks |
| City ground (outline) | 0.73 km², 990 m x 830 m, centre about (-100, -10) |
| Nodes | 4-way 34 (16 signal, 15 priority, 3 all-way); 5-way 3 (Sunward Square and Lantern Cross signalised, Old Market all-way); 3-way 30 (+ about 12 T junctions onto `lake_road` and the expressway); 2 roundabouts with 4 arms |

**Classes.** These RoadClass values are appended. Existing values and their meaning do not change.

| Class | Width (kerb to kerb) | Lanes | Limit | Use |
|---|---|---|---|---|
| CITY_AVENUE (7) | 16.6 m (2 x 6.6 + 3.4 median) | 2+2 | 60 | Crown Avenue |
| CITY_MAIN (8) | 13.0 m | 2+2 | 60 | Ring (West Ring Road, Lakeside Ring, East Ring Road, Arches Street), Regent Street, Mirror Boulevard, Orchard Street, South Boulevard, Wend Link Road |
| CITY_STREET (9) | 10.4 m (6.0 carriageway + 2 x 2.2 parking) | 1+1 | 50 | Grid streets |
| CITY_LANE (10) | 5.6 m | 1+1 or one-way | 30 | Old town |
| CITY_RING (11) | 7.0 m | 1, one-way | 35 | Roundabout circulatory roadway (loop) |

All are surface `asphalt` for physics. Cobbles in the old town and on the squares are only a material on top.
The sidewalk is a separate mesh along the kerb: 3.0 m on AVENUE and MAIN, 2.5 m on STREET, 1.2 m on LANE.

**Grid without boredom.**
- The grid is about 90 x 95 m, but Mirror Boulevard cuts it diagonally from Sunward Square to the north-east
  ring corner. It makes the two 5-way nodes.
- The old town is irregular, with lanes bent through the via points.
- The ring bends round the lake corner.
- The south is skewed against the viaduct.
- East of `lake_road` the streets are irregular T streets on the mesa foothills.
- One-way streets: Market Street between Guild and Crown Avenue (southbound), Guild Street from Bastion to
  Sunward Square (eastbound), Tallow / Weaver / Bell Lane (a one-way loop through the old town).
- Banned turns: no left turns across the Crown Avenue median except at the signalised nodes. There are no
  U-turns at nodes.

**Entries** (at least 3, the prompt asks for 3):
1. **Wend Link Road** (2+2) leaves the expressway with a T at (-640, 142), where the expressway is still at grade.
   It runs past Ferrow Yards to Wend Circle.
2. **Mirror Lake Road** (`lake_road`) runs through the east edge. The city streets join it as T junctions:
   Northgate, Library, Guild, Crown Avenue, and Fenwick / Rook / Quarry to the east. Its T on the expressway at
   (300, 112) stays.
3. **Orchard Backroad** (`backroad`) now ends on the city node g3 on Southgate Lane instead of the expressway.
   `vale_loop` still branches off it at (-140, 420), outside the city. The id, class and connectivity
   ring <-> city <-> vale_loop are kept.

**Existing roads that change.**

| Road | Change |
|---|---|
| expressway | Keeps id, class and xz alignment, so the events on it keep their positions. x -470..150 becomes a viaduct over the city (section 4). |
| lake_road | Keeps id, class and alignment. Meander is clamped to 0 inside the outline. Profile = city ground inside the outline. 12 new T junctions on it. |
| backroad | The "to" end goes from expressway to node g3. The last control point (-60, 195) is replaced by (-50, 338). |
| vale_loop | Unchanged, it branches off backroad outside the city. |
| ring | Untouched (20.26 km stays, it does not pass the site). |

**Multi-level element.** The prompt asks for one, and this plan has the **Sunward Expressway viaduct**.
- The deck is at ground + 8.5 m from x -470 to 150.
- It has highway-grade ramps of about 130 m outside that range.
- Bridge flags are forced in the zone, so it uses the existing bridge build: deck, rails and piers.
- Piers skip any position closer than (half width of the crossing road + 2 m) to a city street.
- City streets pass under it at three places: Foundry Road (x -420), Orchard Street (x -20)
  and Arena Way (x about 80).
- The race and speed-zone events on the expressway keep their xz. Their y follows the new profile
  (make_events re-bake).

## 4. Ground: the pedestal

- City ground: `y = 31.5 + 0.004 x - 0.011 z` inside OUTLINE.
- WorldGen blends the natural height to it with a smoothstep over FALLOFF = 120 m outside the outline. This is
  applied before the lake basin and the river carve, so Mirror Lake and its shore stay as they are.
- A plane survives the road profile smoothing unchanged. So every city road profile equals the ground. The city
  roads get bank 0 and no meander.
- The node surfaces sit at ground(x, z) and match the arm ends exactly.
- Carving under city roads uses the existing -0.14 m pass. The ground under the street plus sidewalk width is
  set to road y - 0.05 so the sidewalk mesh never floats.
- **Terrain shader:** a new "city ground" mask channel. It is a low-res R8 texture over the city box made from
  OUTLINE and the street polygons. Inside the city it swaps grass for paving / lawn and kills the procedural
  grass.
- **Dressing:** forest, rocks and grass are masked out by the same mask (`dressing_rules`). Park trees come from
  the city bake.
- **Full re-bake:**
  - `bake_world.gd` writes roads.json, terrain tiles, surface map and world_meta;
  - `make_events.gd` re-places events on the new profiles;
  - the minimap / world map are re-rendered;
  - `world_meta` gets the city bounds.

## 5. Intersections: the core problem

Today the road system has exactly one junction type: the **T junction** (parent road sample <-> child road
end). It drives roads.json `junctions`, RoadBuilder fillets, LaneGraph `Junction` / `Connector`, TrafficManager
right of way and the GPS links. Real 4- and 5-way crossings, roundabouts and signals are missing.

**Solution: a second junction kind, the node.** T junctions remain for joining a street onto a through road
(`lake_road`, the expressway, the roundabout loops). Everything with 3..5 arms that meet as peers is a
**node**.

### 5.1 Data (roads.json)

- `nodes: [{id, pos [x,y,z], kind, name, radius, arms: [{road, end, angle, width, lanes_in, lanes_out, stop_s, crossing}]}]`
- A road that ends at a node has `j_start` / `j_end` = `{"node": id}` instead of `{road, index}`.
- Arm trimming: a street between two nodes is laid from node centre to node centre and then trimmed at both ends.
  The trim distance for arm i is the corner-clearance formula over its neighbours j (left and right):
  `d_i = max_j (w_j / 2 + w_i / 2 * cos θ_ij) / sin θ_ij + R_kerb` with `R_kerb` = 6 m (LANE 3 m) and θ clamped
  to at least 35°.
- The arm end is where the zebra starts. The stop line is 1.5 m behind the zebra, which is 3 m wide.

### 5.2 Geometry (RoadBuilder, new `city_node_builder.gd`)

- **Node surface:** the convex hull of the arm end edges, joined by kerb fillets (circular arcs of `R_kerb`
  between neighbour arms). It is triangulated as a fan at ground y with the same asphalt material and a "node"
  UV for markings.
- **Sidewalk corners** follow the fillets. Kerb ramps sit at each zebra.
- **Markings** are decals baked into the node and road meshes:
  - stop lines, zebras on every arm with a pedestrian crossing;
  - lane arrows 12 m and 24 m before the stop line;
  - lane lines (dashed between same-direction lanes, double solid on MAIN, median on the avenue);
  - parking bay ticks on STREET, give-way triangles on priority minor arms, a box junction hatch on the two
    5-way nodes.
- **Colliders:** the node surface is one collision mesh (layer 1, like roads). Sidewalks and kerbs are discussed
  in section 7.4.

### 5.3 Lane graph (LaneGraph)

- A node creates a `Junction` with `node != null`. Its fields stay compatible: `center`, `radius` (the trim
  radius plus 2 m), `connectors`.
- `parent` is null, and `parent_lanes` is the list of all lanes that end in or start at the node, so the
  existing `_junction_clear` / `_junction_limit` scans keep working.
- Each incoming lane gets a **mandatory decision** at its stop line, and each outgoing lane starts at its arm end.
- **Movements:**
  - right turn from the outer lane to the outer lane;
  - left turn from the inner lane (k = 1) to the inner lane;
  - straight from lane k to lane k (or to the closest lane when the counts differ);
  - on 1-lane arms all movements use the one lane;
  - turns over `MAX_TURN_DEG` (112°) are dropped, unless they are the only way out;
  - U-turns are never generated.
- **Banned turns:** median arms on the avenue drop left turns at priority nodes. One-way streets have no lanes
  against their direction, so no connectors go there.
- **Conflicts:** each pair of connectors in a node is tested once for a crossing or merging polyline (2D segment
  intersection, or end points closer than 2.5 m on the same target lane). The result goes into
  `Connector.conflicts: PackedInt32Array`.
- **Yield.NODE** is a new yield mode. Vehicles on it ask the node controller for permission.

### 5.4 Node control (new `scripts/city/node_control.gd`, owned by TrafficManager)

Each node keeps a small **reservation table**: connector -> vehicle id and the expected clear time. A vehicle at
the stop line (or 15 m before it when moving) asks `can_enter(cn)`. It enters only if all of these hold:

1. **Rule of the node allows it.**
   - SIGNAL: the movement's signal group shows green, or amber while the vehicle is beyond its stopping
     distance. A left turn on a permissive green also yields to oncoming straight connectors that are reserved
     or approaching within 4 s.
   - PRIORITY: arms are ranked by class (then by straightness). A minor arm yields to every conflicting
     connector of a higher arm that is reserved or has a vehicle approaching within 5 s.
   - ALLWAY: first come, first served by arrival time at the stop line, with a full stop.
2. **No conflicting connector is reserved.**
3. **Don't block the box:** the target lane has free space of at least the vehicle length + 4 m beyond the arm
   start. Otherwise the vehicle waits at the stop line even on green.

A vehicle releases the reservation when its rear leaves the node radius.

Gridlock rules out by construction:
- Vehicles never stop inside a node, because of rule 3.
- Conflicting movements never occupy a node together, because of rule 2.
- A blocked block face only holds vehicles outside nodes.

As a last resort, a **watchdog** checks for queues: if one has not moved for 40 s and is farther than 150 m from
the player, its first vehicle is quietly despawned. This is logged and counted by the soak test, and the target
is 0 per 20 min.

### 5.5 Signals (new `scripts/city/city_signals.gd`, `Game.city.signals`)

- **Deterministic and stateless:** phase = f(world clock, node offset). This makes rewind, save/load, photo
  mode and teleport free: nothing to store, and every system asks the same function.
- `Game.city.signals` is the single source of truth. Vehicles, the 3D heads, the pedestrian signals, the
  minimap and the street race all read `state(node_id, group) -> RED / AMBER / GREEN / FLASHING`.
- **Phase plans** are generated from the arm geometry:

  | Node type | Phases |
  |---|---|
  | 4-way | 2 phases: N-S, then E-W with permissive lefts. A 3rd protected left phase is added when an arm has 2 lanes in (avenue, MAIN). |
  | 5-way | 3 phases: the boulevard is a phase of its own. |
  | 3-way | 2 phases. |
  | Crown Avenue / avenue x MAIN | 4 phases: 2 through + 2 protected lefts. |

- **Timing:**
  - amber 3 s, all-red 1.5 s;
  - green 22..34 s downtown with a cycle of 70..90 s, and 16..22 s on the outskirts;
  - pedestrian green = the parallel through phase minus 6 s, then a flashing red.
- **Green wave** along Crown Avenue: the node offsets are distance / (50 km/h) inside one 80 s cycle.
- **Night mode:** from 23:30 to 05:30 the outskirt signals (ring nodes, Southgate, Larkfield East) flash amber.
  Their node then works as a PRIORITY node. Downtown keeps running.
- **3D heads:**
  - built from the Blender kit: pole, mast arm and 3-aspect head, pedestrian head, push button;
  - one MultiMesh per part over the whole city;
  - the lit aspect is a per-instance custom colour. One shader draws red / amber / green emission and the
    others dark, so a signal change costs one `set_instance_custom_data` per head and no node churn.

### 5.6 Roundabouts

- The circulatory roadway is a one-way CITY_RING **loop road**: `loop` and one-way flags already exist in the
  road model, and `oneway` builds only dir +1 lanes. The arms join it as ordinary **T junctions**, with the ring
  as the parent.
- The existing T logic gives exactly roundabout behaviour: entering vehicles give way to the circle, and leaving
  is a right turn off the parent. One-way removes the wrong-way options.
- The central island is a raised kerb disc with a lawn and a sculpture. It has a layer-1 collider, cylindrical,
  inset 1.2 m from the inner edge.
- There are splitter islands on each arm. They are visual plus a low collider on layer 6.
- The direction is counter-clockwise (right-hand traffic).
- **Wend Circle** (R 21 m) joins Wend Link Road, Crown Avenue, West Ring Road and Arches Street.
- **Orchard Circle** (R 24 m) joins Orchard Street, South Boulevard (2 arms) and Orchard Street South.

### 5.7 GPS and the other systems that read junctions

- **GPS** (`gps_route.gd`) builds a directed graph.
  - One-way roads add edges only along their direction.
  - Node junctions link each incoming arm end to the outgoing arm ends of its connectors. Banned turns and
    U-turns therefore never appear in routes.
  - T junctions keep their links. Roundabouts route over the loop road.
- **Respawn R** uses the nearest lane. Lanes of one-way streets only face their direction. Node surfaces are
  "road", so respawn on a node moves to the nearest arm.
- **Teleport targets:** Sunward Square, Old Market, Wend Circle and Southgate Arena.
- **Rewind, photo mode, save/load:** signals are stateless (5.5). Traffic snapshots already restore lanes and s.
  A vehicle that restores inside a node gets its reservation back on the next tick.

## 6. Street furniture and markings

- **Per street class:**
  - lamps: double-arm on AVENUE / MAIN at 32 m, single on STREET at 28 m, wall lanterns in LANE;
  - street trees on AVENUE (median and kerbs) and MAIN;
  - bollards at the squares; benches, bins and bus shelters.
- **Signs:** street-name blades at the nodes, give-way and stop signs on minor arms, one-way signs, a no-left-turn
  sign at median nodes, roundabout signs.
- **Parking:** bays on STREET (2.2 m strips both sides, 6 m spots). Parked cars use 40..60 % of the spots,
  chosen by a deterministic hash per spot. None are placed within 12 m of a node, zebra or bus stop.
- **Bus line 1 "Station Loop"** runs Velmora Central Station -> Bastion -> Crown Avenue -> Regent -> Lakeside
  Ring -> Mirror Boulevard -> Arches Street -> Station, with 8 stops and shelters.

## 7. Buildings

### 7.1 Generation (`tools/bake_city.gd`)

- **Blocks** are the polygons between the street edges and sidewalks (the 67 blocks above), offset inwards by the
  sidewalk width.
- **Parcels:** each block is split along its street fronts into plots 12..40 m wide, with a depth by district.
  Corner plots get both fronts.
- **Building per plot:** type and height come from the district, a deterministic hash and distance to Sunward
  Square. Examples:
  - towers 30..110 m only in Crown Quarter (8..14 of them);
  - 4..9 floors in Larkfield;
  - 2..4 floors in Old Velmora;
  - 1..2 floors plus gardens, fences and garages in Southgate;
  - sheds 8..14 m, the mall and the dealer in Ferrow Yards.
- **Building shapes:** procedural extrusions built from the Blender kit modules.
  - facade bay modules (window, shop front, door, balcony) are tiled on a 3.2 m floor grid;
  - roofs: flat with parapet and rooftop units, hipped or gabled tiles, mansard in the old town;
  - towers get setbacks and a crown.
- **Hero buildings** (10..14) are hand-made in Blender and placed from `LANDMARKS`.
- **Output:**
  - `data/city/city.json`: blocks, parcels, buildings, lamps, parking, signals, bus stops, ped paths;
  - `assets/imported/city/merged/*.res`: a merged mesh per 100 m chunk and per material, LOD0 + LOD1;
  - `assets/imported/city/skyline.res`: the skyline mesh.

### 7.2 Look

- **Shader `city_building.gdshader`** is one material for all generic buildings, with a texture atlas from the
  Blender kit for facade albedo and normal.
- Per-building tint and the floor / bay grid come from UV2.
- **Night windows:** a hash per window lights a share that depends on the hour (from `Game.time`, like the
  existing settlement windows) and on the district (offices go dark after 20:00, homes later).
- The style follows GRAPHICS_REPORT: the same ACES grade, the same warm sun, the same PBR library materials
  (plaster, brick, stone, metal, glass). This adds no new post effect.

### 7.3 LOD and streaming

- **LOD0** within 250 m: the merged chunk with full facades, about 2 materials per chunk.
- **LOD1** from 250 to 900 m: boxes with an atlas facade and flat roofs.
- **Skyline** beyond 900 m and out to 4 km: a single mesh of the 60 tallest buildings plus the hero silhouettes.
  It is visible from the ring, the mesa and the lake.
- **Occluders:** an `OccluderInstance3D` per block, a box under the cornice height, for blocks with buildings
  over 10 m.
- **MultiMesh** for lamps, trees, benches, bins, bollards, signal heads, parked cars and fences.
- **Draw call target:** at most 7500 total in the city, measured.

### 7.4 Colliders and the kerb decision

- **Layer 1:** buildings (box per building, convex hull for heroes), the roundabout islands, the stadium,
  viaduct piers, and park walls over 0.6 m.
- **Layer 6 (thin props):** lamp posts, signal poles, bollards, sign posts, trees on the street, bus shelters,
  benches. Fences in Southgate are hit-and-pass props.
- **Kerb decision:**
  - The kerb is a visual step of 12 cm.
  - The sidewalk collision is part of the street collision mesh: a 0.12 m rise over a 0.5 m chamfer.
  - So cars can mount the sidewalk with a jolt but no snag, and the CarController is untouched.
  - Shop fronts are protected by layer-6 bollards and lamp posts, not by the kerb.
- **No colliders on pedestrians** (section 9).

## 8. Traffic

- **Spawning:** the city lanes enter the lane graph like any other lane. The density target per km rises inside
  the city:
  - 25..50 moving cars within 400 m (the prompt's band);
  - at most 12 with full physics bodies (the existing near-player budget), the rest kinematic.
- **Routes between districts:** each spawned city vehicle picks a destination district and turns at nodes
  toward it with a cheap per-node "next arm toward district" table baked into `city.json`. Otherwise the choice
  is random, as today.
- **New vehicle models** from the Blender kit, all original:
  - **taxi:** a sedan body with roof sign and checker band;
  - **city bus**, 12 m, single deck, route display "1 Station Loop";
  - **compact hatch**;
  - **delivery van**;
  - **small box truck**.

  They are added to `traffic_vehicle_data.gd` with weights per district (taxis downtown, vans and trucks in
  Ferrow Yards).
- **Bus:** a scripted TrafficVehicle on the fixed line. It stops 20 s at each stop and indicates when pulling
  out. Cars behind it queue or overtake on 2-lane roads.
- **Parked cars:** MultiMesh instances of the traffic models, with no physics. A layer-1 box collider is added
  only within 60 m of the player, from a small pool.

## 9. Pedestrians

- The existing PedestrianManager (MultiMesh crowds with animated vertex shader, no colliders) gets **city paths**
  built at load by `scripts/pedestrians/city_walks.gd` from the city road network and `city.json`:
  - pavements in the middle of the walk strip on both sides of every street, split at T mouths;
  - corners round every node (the kerb polyline offset by half the walk width);
  - a crossing path per zebra (pavement, kerb step down, zebra, kerb step up, pavement);
  - loops, diagonals and middle lines on the squares and in the park, sampled clear of buildings, props and water;
  - hubs join path ends (snapping and Bezier stitches), so walkers turn corners, cross and go on.
- **Places:** benches, the fountain rim, bus shelters, the kiosk queue, shop doors, crowds in front of the station
  and on the squares (sitting, standing, talking groups).
- **Density:**
  - 80..200 within 120 m at the day peak (07:30..10 and 16:30..19:30), 0.85 at midday, 0.7 in the evening;
  - ×0.35 at night;
  - pool 300, city target 175 at density 1.0 (x1.25 at quality Ultra: 177..187 within 120 m measured; outside
    the city 110 as before), spawn ring 24..140 m (beyond 80 m also in view), several spawns per pass and an
    instant fill after a teleport. A first try with 230 gave 237 within 120 m and 2.2 ms per frame;
  - frame cost (measured 0.88 ms at 219 people, budget 1.2): people more than 35 m from the player and more than
    15 m + 2.5 s of travel from every car are stepped at 20 Hz (past 110 m: 10 Hz), standing / sitting people at
    5 Hz, and nobody more than 8 m behind the camera is written to the MultiMesh buffers;
  - standing places take the height of the collider under them (raised pavement, paving) the first time they
    are used; square walks keep 1 m clear of the pavement band, so they never run along a kerb.
- **Zebras:**
  - at signal nodes, pedestrians step onto the zebra only on WALK and only with enough WALK + CLEARING time left
    to get across (`Game.city.signals.ped_time_left`);
  - elsewhere they wait for a gap (no car on the zebra, none in the node heading for it, none close on the
    approach); a stream of people lets the cars through after 6 s;
  - people on a zebra are counted in `Game.city.zebra_peds`; the node controller holds every car whose path
    enters or leaves over a used zebra (`Game.city.zebra_busy`), so turning traffic yields on a green.
- **New looks (12):** suit with tie, business woman, courier with box backpack, tourist with camera and sun hat,
  two students with headphones, elderly man with cane, mum with pram, two workers in hi-vis vests and hard hats,
  waiter with apron, school kid with satchel. They are **procedural** like the 18 existing looks
  (`pedestrian_meshes.gd`, accessories on the same body), not Blender assets: one MultiMesh per look keeps the draw
  calls flat. Pram and cane are walk-only looks.
- **No colliders**, as now. A car driving onto the sidewalk makes the pedestrians step aside with a short sprint
  (existing flee logic).

## 10. Light

- **City lamp pool:** 8..16 real `OmniLight3D` / `SpotLight3D` lights are moved to the nearest lamp heads around
  the camera. This extends the existing `lamp_pool.gd` with a city budget.
- All other lamps use emission plus fake halos (billboard sprites).
- Window emission at night.
- Blinking red aircraft lights on Crown Tower and the 3 tallest towers, and on the cathedral spire.
- **Wetness:** the street material uses the existing global wetness parameter for puddles and reflections on
  asphalt and cobbles.

## 11. Events

- **Re-linked:**
  - `st_valley_express` and `sz_expressway` keep their xz on the expressway and get the new viaduct y;
  - `st_mirror_lake` and `dj_lakeshore` stay on `lake_road`; the danger jump is re-checked against the city
    ground at the lake shore;
  - flags inside the outline are re-placed on city spots.
- **New:**
  - **"Velmora Night Run":** a street race through the old town and downtown with 3 rivals.
    - Signals during a race: the race route's nodes are put on a "race hold" plan. They show red on the cross
      streets and green on the route for the duration, as if police closed the route.
    - Traffic is not spawned on the route lanes, and cross traffic waits at its red.
    - Rivals ignore signals, like the player.
    - This is documented in the event and in CITY_REPORT.
  - **Radar trap** "Crown Avenue camera" on Crown Avenue between a2 and a3, limit 60.
  - **12 flags** on rooftops, plazas, under the viaduct and in the park.

## 12. Budgets, tests and risks

| Metric | Budget |
|---|---|
| City drive | avg ≥ 80 FPS, p5 ≥ 55, no hitch > 50 ms, ≤ 7500 draws, memory ≤ +300 MB vs the baseline run |
| Rest of the map (ring q2 / q0) | Not worse than -5 % avg and p5 (q2 ≥ 112.5 avg / ≥ 79.2 p5) |
| Traffic | ≤ +1.5 ms CPU in the city vs the baseline at the same place |
| Pedestrians | ≤ +1.2 ms |

**Tests** (in `tools/tests/`):

| Test | Checks |
|---|---|
| `city_verify.tscn` | Data and geometry: nodes have 3..5 arms, no road overlap, every lane reachable, GPS honours one-ways, no pedestrian colliders, colliders on the right layers |
| `city_lights` | Signal timing, amber, all-red, no conflicting greens |
| `city_gridlock` | Saturated downtown for 10 min, throughput > 0 at every node, no watchdog despawns |
| `city_roundabout` | Entry yield, no stuck vehicles |
| `city_bus` | Bus completes 2 laps, all stops |
| `city_parked` | Share of occupied spots 40..60 %, none in nodes |
| `city_soak` | At least 20 min, memory and FPS drift |

On top of that, the old regressions and the exe `--qa=teleports` must pass.

**Risks:**

| # | Risk | Mitigation |
|---|---|---|
| R1 | `lake_road` is already at 63 FPS (CPU bound, lakeside dressing). The city adds buildings and traffic there. | Mask forest / rock dressing out of the city (frees CPU). Occluders. Measure the `lake_road` run separately and report it honestly. |
| R2 | The TrafficManager (2200 lines) is tuned for T junctions. Node control may cause stalls. | Separate `node_control.gd` with its own tests first (city_gridlock), and a watchdog. |
| R3 | A full re-bake changes the terrain under the existing world. | The re-bake diff check only allows height changes inside OUTLINE + FALLOFF. A test compares old and new heights on a 50 m grid outside. |
| R4 | The viaduct ramps steepen the expressway. | Highway grade 6.5 % at most, ramps of 130 m. The drive test passes the expressway at 110 km/h. |
| R5 | Draw calls: 400..600 buildings. | Merged chunks per material, MultiMesh props, LOD1 boxes, occluders. |
| R6 | Blender MCP availability. | Only the kit pieces need Blender. Everything else is procedural. A Python script in `tools/blender/city/` makes the kit reproducible. |

## 13. Blender asset list (collection `SUNWARD_GODOT/City`)

Made by `tools/blender/city/*.py`, exported to `assets/imported/city/kit/*.glb` per ASSET_CONVENTIONS:

- **Facade kit:** wall bays (plaster, brick, stone, glass curtain), window types (3), shop front, door, balcony,
  cornice, parapet, roof units, hipped / gable / mansard roof pieces.
- **Hero buildings:** Crown Tower, Town Hall with clock tower, St Aldric Cathedral, Central Station, Lantern
  Theatre, Ferrow Galleria, Larkfield General Hospital, Southgate Arena (stadium bowl), Museum of the Vale,
  Larkfield School, gas station canopy, car dealer.
- **Traffic signal set:** pole, mast arm, 3-aspect head, pedestrian head, push button.
- **Furniture:** double-arm city lamp, wall lantern, bus shelter, bench, bin, bollard, street-name sign,
  give-way / stop / one-way / no-left / roundabout signs, fountain, park lamp, fence types, garage.
- **Vehicles:** taxi, city bus, compact hatch, delivery van, box truck.
- **Pedestrian looks:** 8 clothing and accessory variants.

## 14. Phases

| Phase | Work |
|---|---|
| B | Prototype: city road classes, nodes in roads.json, ground pedestal, viaduct, re-routed roads, node meshes. First aerial screenshots. |
| C | World: markings, sidewalks, signals and heads, roundabouts, GPS, terrain mask / dressing mask, full re-bake, events. |
| D | Buildings: Blender kit, bake_city, LOD, skyline, occluders, night windows, lamps. |
| E | Traffic: node control, new vehicles, bus, parked cars, tests. |
| F | Pedestrians: city paths, zebras, signals, looks, tests. |
| G | QA: at least 40 frames in `qa_output/city/after/`, at least 4 shoot -> look -> fix loops, benchmarks. |
| H | Export filter, exe test, `docs/CITY_REPORT.md`, 12 shots in `docs/screenshots/city/`. |
