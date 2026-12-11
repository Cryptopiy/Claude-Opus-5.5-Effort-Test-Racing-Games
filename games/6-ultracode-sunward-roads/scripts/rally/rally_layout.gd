class_name RallyLayout
extends RefCounted
## Hand-authored layout of Murkholm Fen, the rally zone (task 7; see docs/RALLY_DESIGN.md). Metres, X = east,
## Z = south, like WorldLayout. Read by RallyGen (bake: terrain overlay, streams, pools, road features, maps), by
## WorldGen (the rally roads are processed after every other road), by the event planner (stages, races, rally
## events) and by the runtime rally subsystem (service park, sawmill, signs, teleports).
## All names are invented for the game.

const NAME := "Murkholm Fen"

## Zone outline [x, z]: the terrain overlay works only inside it (fading in over BAND metres). It keeps >= 40 m from
## the centrelines of the Sunward Ring, the Expressway and Pinewood Track, whose profiles and carving read the
## natural ground within 22 m of their centrelines, so those roads and their surroundings stay exactly as they were.
const ZONE := [[-1665, -15], [-1640, 25], [-1380, 75], [-1050, 105], [-850, 92], [-785, 85], [-765, -40], [-780, -200],
	[-748, -380], [-735, -470], [-690, -600], [-655, -800], [-690, -1085], [-1338, -1085], [-1338, -520], [-1420, -480],
	[-1560, -432], [-1580, -410], [-1625, -330], [-1668, -230], [-1668, -120]]
const BAND := 50.0

## Streams [x, z] from the source to the river Wend. Water levels come from the terrain at bake time (always below
## the banks, never rising downstream, meeting the Wend at its level). hw = water half width at the level, depth =
## water depth on the centreline, bank = channel half width at the bank top.
const STREAMS := [
	{"id": "tarnbeck", "name": "Tarnbeck", "hw": 3.4, "depth": 0.9, "bank": 8.0,
	 "pts": [[-1100, -1050], [-1098, -960], [-1100, -870], [-1092, -790], [-1060, -720], [-1010, -655], [-950, -590],
		[-890, -530], [-830, -480], [-772, -440]]},
	{"id": "mossrill", "name": "Mossrill", "hw": 2.8, "depth": 0.75, "bank": 6.5,
	 "pts": [[-1360, -292], [-1290, -288], [-1235, -286], [-1170, -290], [-1110, -260], [-1040, -165], [-930, -125],
		[-819, -110]]},
]
## Pools: bog lakes and the Wend backwater. depth = water depth in the middle; every pool has a shallow side
## (shelf_dir, radians from +X towards +Z) where the bed rises gently, so a car that slides in can drive out.
## "splash" pools are fords: a flat bed `depth` under the level across the whole pool (the rallycross water splash).
const PONDS := [
	{"id": "inkpool", "name": "Inkpool", "pos": [-955, -190], "radius": 28.0, "depth": 1.9, "shelf_dir": 2.4},
	{"id": "reedmere", "name": "Reedmere", "pos": [-1200, -125], "radius": 26.0, "depth": 1.6, "shelf_dir": 0.6},
	{"id": "slackwater", "name": "Slackwater", "pos": [-905, -305], "radius": 24.0, "depth": 1.4, "shelf_dir": 3.4},
	{"id": "frog_hollow", "name": "Frog Hollow", "pos": [-1130, -168], "radius": 12.0, "depth": 1.0, "shelf_dir": 1.0},
	{"id": "peat_splash", "name": "Peatbowl Splash", "pos": [-1532, -88], "radius": 13.0, "depth": 0.32, "splash": true},
]
## The ford of Ferryman's Ford across the Wend: the river bed is raised to RIFFLE_DEPTH under the water level within
## `radius` of this point (a stone riffle), so cars wade across instead of dropping into the 2.6 m channel.
const RIFFLES := [{"pos": [-777, -454], "radius": 16.0}]
const RIFFLE_DEPTH := 0.38

## Rally road classes are appended to WorldLayout.RoadClass (RALLY_STAGE, RALLY_CROSS, RALLY_TRAIL). Same format as
## WorldLayout.ROADS; processed after all other roads, in this order (junction parents first).
const ROADS := [
	{"id": "mire_loop", "name": "Murkholm Stage Road", "class": WorldLayout.RoadClass.RALLY_STAGE, "loop": true, "meander": [9.0, 110.0],
	 "pts": [
		# SS1 Alderwatch: fast forest legs between the park and the ridge
		[-1220, -35], [-1265, -105], [-1330, -150], [-1400, -185], [-1470, -150], [-1540, -185], [-1600, -195], [-1605, -240],
		[-1550, -262], [-1480, -226], [-1400, -264], [-1320, -228], [-1250, -258], [-1215, -290], [-1255, -325], [-1330, -305],
		[-1410, -345], [-1490, -305], [-1545, -350], [-1550, -398], [-1510, -420], [-1440, -385], [-1370, -425], [-1315, -430],
		[-1290, -480], [-1305, -540], [-1265, -595], [-1270, -680],
		# SS2 Crowtop Ridge: three lobes over the northern hills
		[-1280, -760], [-1270, -850], [-1285, -930], [-1260, -1010], [-1180, -1040], [-1130, -990], [-1160, -920], [-1180, -830],
		[-1120, -750], [-1050, -800], [-1060, -890], [-1020, -990], [-930, -1010], [-880, -940], [-920, -870], [-960, -820],
		[-930, -740], [-850, -760], [-760, -850], [-730, -760], [-800, -680], [-870, -650], [-950, -640], [-1005, -590],
		# SS3 Sedgewallow: swamp serpentines back to the park
		[-1080, -545], [-1170, -505], [-1190, -445], [-1120, -420], [-1030, -460], [-950, -500], [-880, -480], [-850, -420],
		[-900, -380], [-1000, -385], [-1100, -355], [-1160, -310], [-1150, -250], [-1080, -220], [-990, -250], [-910, -250],
		[-860, -190], [-880, -130], [-960, -110], [-1050, -90], [-1110, -60], [-1080, -10], [-990, -20], [-910, -40], [-860, 0],
		[-900, 40], [-1000, 50], [-1100, 45], [-1170, 25],
	 ]},
	{"id": "mire_cross", "name": "Peatbowl Rallycross", "class": WorldLayout.RoadClass.RALLY_CROSS, "loop": true, "meander": [0.0, 0.0],
	 "pts": [[-1340, -40], [-1380, 0], [-1470, 10], [-1560, 0], [-1625, -25], [-1630, -75], [-1570, -95], [-1500, -80],
		[-1450, -50], [-1400, -90], [-1350, -90]]},
	{"id": "mire_entry_s", "name": "Fen Gate Road", "class": WorldLayout.RoadClass.RALLY_STAGE, "meander": [0.0, 0.0],
	 "from": "expressway", "to": "mire_loop", "pts": [[-1250, 140], [-1240, 60], [-1205, 5]]},
	{"id": "mire_entry_w", "name": "Westmoor Lane", "class": WorldLayout.RoadClass.RALLY_TRAIL, "meander": [0.0, 0.0],
	 "from": "ring", "to": "mire_cross", "pts": [[-1714, -60], [-1675, -50], [-1630, -50]]},
	{"id": "mire_cross_link", "name": "Peatbowl Link", "class": WorldLayout.RoadClass.RALLY_TRAIL, "meander": [0.0, 0.0],
	 "from": "mire_cross", "to": "mire_loop", "pts": [[-1345, -65], [-1290, -60], [-1240, -55]]},
	{"id": "mire_ford", "name": "Ferryman's Ford", "class": WorldLayout.RoadClass.RALLY_TRAIL, "meander": [0.0, 0.0],
	 "from": "mire_loop", "to": "forest_track", "pts": [[-850, -420], [-800, -448], [-755, -461], [-692, -466]]},
	{"id": "mire_mill", "name": "Hollin Mill Track", "class": WorldLayout.RoadClass.RALLY_TRAIL, "meander": [4.0, 90.0],
	 "from": "mire_loop", "to": "mire_loop", "pts": [[-1030, -460], [-1060, -560], [-1090, -650], [-1120, -750]]},
]

## How a rally road crosses water: "ford" (the road dips FORD_DEPTH under the level, the bed is raised to the road)
## or "bridge" (a timber bridge, deck BRIDGE_CLEAR above the level). A crossing not listed here is a ford.
const CROSSINGS := [
	{"pos": [-1092, -782], "kind": "bridge"},     # SS2: Tarnbeck ravine
	{"pos": [-878, -510], "kind": "bridge"},      # SS3: Tarnbeck lower
	{"pos": [-1158, -282], "kind": "bridge"},     # SS3: Mossrill footbridge corner
]
const FORD_DEPTH := 0.3
const BRIDGE_CLEAR := 1.7
## Fords ramp in and out at this grade (gentler than the class grade).
const FORD_GRADE := 0.1

## Road features by world position (snapped to the nearest sample of `road`):
##   jump: a crest kicker `h` metres high, `up` metres of ramp, falling away over `down` metres;
##   mud: a mud bath, the road dips `depth` over `len` metres (deep mud surface, mud on the road);
##   corduroy: a log causeway over the bog for `len` metres (planks surface, log meshes);
##   rough: ruts / broken surface for `len` metres (rough mud surface).
const FEATURES := [
	{"road": "mire_loop", "kind": "jump", "at": [-1268, -872], "h": 1.25, "up": 16.0, "down": 6.0, "name": "Crowtop Crest"},
	{"road": "mire_loop", "kind": "jump", "at": [-934, -1004], "h": 1.1, "up": 15.0, "down": 6.0, "name": "Rook's Leap"},
	{"road": "mire_loop", "kind": "jump", "at": [-1030, -88], "h": 0.9, "up": 12.0, "down": 5.0, "name": "Ditch Hop"},
	{"road": "mire_cross", "kind": "jump", "at": [-1430, 4], "h": 1.0, "up": 13.0, "down": 7.0, "name": "Peatbowl Table"},
	{"road": "mire_loop", "kind": "mud", "at": [-1135, -515], "len": 30.0, "depth": 0.28},
	{"road": "mire_loop", "kind": "mud", "at": [-955, -386], "len": 26.0, "depth": 0.25},
	{"road": "mire_loop", "kind": "mud", "at": [-905, -150], "len": 34.0, "depth": 0.3},
	{"road": "mire_loop", "kind": "mud", "at": [-1095, -32], "len": 24.0, "depth": 0.22},
	{"road": "mire_cross", "kind": "mud", "at": [-1600, -88], "len": 30.0, "depth": 0.25},
	{"road": "mire_loop", "kind": "corduroy", "at": [-1050, -352], "len": 70.0},
	{"road": "mire_loop", "kind": "corduroy", "at": [-1000, -24], "len": 60.0},
	{"road": "mire_mill", "kind": "corduroy", "at": [-1046, -515], "len": 40.0},
	{"road": "mire_loop", "kind": "rough", "at": [-1180, -480], "len": 60.0},
	{"road": "mire_loop", "kind": "rough", "at": [-960, -250], "len": 60.0},
]

## Special stages: s-ranges of mire_loop between the samples nearest to `from` and `to` (in the road's direction).
const STAGES := [
	{"id": "ss1_alderwatch", "name": "SS1 Alderwatch", "kind": "forest", "road": "mire_loop", "from": [-1223, -40], "to": [-1280, -760],
	 "desc": "Fast forest stage: long sweepers, crests over the ridge and a splash hairpin"},
	{"id": "ss2_crowtop", "name": "SS2 Crowtop Ridge", "kind": "hills", "road": "mire_loop", "from": [-1280, -760], "to": [-1005, -590],
	 "desc": "Hill stage: three lobes, blind crests, two jumps and the Tarnbeck ravine bridge"},
	{"id": "ss3_sedgewallow", "name": "SS3 Sedgewallow", "kind": "swamp", "road": "mire_loop", "from": [-1005, -590], "to": [-1000, 50],
	 "desc": "Technical swamp stage: fords, log causeways, mud baths and ruts"},
]
## Rallycross (laps of mire_cross) and the mud drift zone on it.
const RALLYCROSS := {"id": "rx_peatbowl", "name": "Peatbowl Rallycross", "road": "mire_cross", "laps": 3, "start": [-1380, 0]}

## Places. The park is a cleared gravel pad beside the stage road at the end of Fen Gate Road.
const SERVICE_PARK := {"name": "Murkholm Service Park", "pos": [-1262, 2], "radius": 34.0}
const SAWMILL := {"name": "Old Hollin Sawmill", "pos": [-1048, -668], "radius": 26.0, "yaw": 0.6}

## Teleports (map) [name, x, z, map kind].
const TELEPORTS := [["Murkholm Service Park", -1240, -30, "service"], ["Peatbowl Rallycross", -1380, 0, "rallycross"],
	["Old Hollin Sawmill", -1075, -640, "landmark"], ["Ferryman's Ford", -820, -432, "viewpoint"], ["Crowtop Ridge", -1180, -1040, "viewpoint"]]


static func zone_outline() -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Array in ZONE:
		out.append(Vector2(p[0], p[1]))
	return out


static func v2(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))
