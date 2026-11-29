class_name CityLayout
extends RefCounted
## Hand-authored plan of the city of Velmora in the middle of the Verdant Vale (metres, X = east, Z = south,
## north = -Z, Mirror Lake to the north). Single source of truth for the street graph, the ground pedestal,
## districts and landmarks: WorldGen turns STREETS / NODES into roads + intersection nodes (roads.json),
## tools/bake_city.gd builds the blocks and buildings from the same data. See docs/CITY_DESIGN.md.
##
## Street graph: every street is a road between two ends. An end is
##   - a node id (NODES): a real intersection (3..5 arms), the road stops at the node's edge,
##   - "@<road id>": a T-junction onto an existing road (lake_road, expressway), the old junction code path,
##   - "" : a dead end (cul-de-sac / forecourt) at "end" (b side) or "start" (a side).
## Roundabout nodes become a one-way loop road; their arms join it as T-junctions (give way to the circle).
## Existing roads that end on a city node say so in WorldLayout.ROADS ("to": "#<node id>").

const NAME := "Velmora"

## City ground (the pedestal): a plane y = G0 + GX * x + GZ * z, least-squares fit of the natural ground
## inside OUTLINE (it falls ~1 % to the south like the vale it replaces).
const G0 := 31.5
const GX := 0.004
const GZ := -0.011
## Outline of the levelled ground and of the city mask (vegetation, terrain "city ground", HUD zone).
const OUTLINE := [[-560, -395], [-430, -415], [-150, -425], [130, -420], [250, -400], [395, -320], [400, 70],
	[300, 160], [260, 300], [140, 405], [-110, 410], [-330, 360], [-480, 320], [-570, 220], [-600, 40], [-590, -230]]
## Width of the blend from the levelled ground to the natural terrain outside OUTLINE.
const FALLOFF := 120.0

## The Sunward Expressway crosses the south of the city on a viaduct: deck at ground + CLEAR for x in [X0, X1]
## (6.9 m headroom under the 1.6 m deck), ramps at the highway grade outside.
const VIADUCT := {"road": "expressway", "x0": -470.0, "x1": 150.0, "clear": 8.5}

enum Kind { SIGNAL, PRIORITY, ALLWAY, ROUNDABOUT }

## Intersection nodes. kind: SIGNAL (phased lights), PRIORITY (major road by class, give way signs on the minor
## arms), ALLWAY (old town: everyone gives way, first come first served), ROUNDABOUT (r = centreline radius).
const NODES := {
	# --- City ring: West Ring Road, Lakeside Ring, East Ring Road, Arches Street ---
	"w_rb": {"pos": [-470, -30], "kind": Kind.ROUNDABOUT, "r": 21.0, "name": "Wend Circle"},
	"wr": {"pos": [-472, -115], "kind": Kind.PRIORITY},
	"nw1": {"pos": [-463, -198], "kind": Kind.PRIORITY},
	"nw2": {"pos": [-458, -282], "kind": Kind.PRIORITY},
	"n1": {"pos": [-300, -362], "kind": Kind.PRIORITY},
	"n2": {"pos": [-200, -365], "kind": Kind.SIGNAL},
	"n2a": {"pos": [-155, -366], "kind": Kind.PRIORITY},
	"n3": {"pos": [-110, -368], "kind": Kind.PRIORITY},
	"n4": {"pos": [-20, -370], "kind": Kind.SIGNAL},
	"n4a": {"pos": [25, -370], "kind": Kind.PRIORITY},
	"ne_c": {"pos": [170, -345], "kind": Kind.SIGNAL},
	"e1": {"pos": [170, -230], "kind": Kind.SIGNAL},
	"e2": {"pos": [170, -135], "kind": Kind.PRIORITY},
	"e3": {"pos": [170, -40], "kind": Kind.SIGNAL},
	"s5": {"pos": [75, 68], "kind": Kind.SIGNAL},
	"s4": {"pos": [-20, 70], "kind": Kind.SIGNAL},
	"s3": {"pos": [-110, 72], "kind": Kind.PRIORITY},
	"s2": {"pos": [-200, 74], "kind": Kind.SIGNAL},
	"s1": {"pos": [-310, 72], "kind": Kind.PRIORITY},
	"s0": {"pos": [-420, 70], "kind": Kind.SIGNAL},
	# --- Crown Avenue ---
	"a0": {"pos": [-400, -38], "kind": Kind.SIGNAL},
	"a1": {"pos": [-310, -40], "kind": Kind.SIGNAL},
	"a2": {"pos": [-200, -40], "kind": Kind.SIGNAL},
	"a3": {"pos": [-110, -40], "kind": Kind.SIGNAL},
	"a4": {"pos": [-20, -40], "kind": Kind.SIGNAL},
	"a5": {"pos": [75, -40], "kind": Kind.SIGNAL},
	# --- Crown Quarter grid, Sunward Square (5-way), Lantern Cross (5-way) ---
	"r1": {"pos": [-200, -135], "kind": Kind.PRIORITY},
	"bl": {"pos": [-200, -88], "kind": Kind.PRIORITY},
	"r2": {"pos": [-110, -135], "kind": Kind.PRIORITY},
	"P": {"pos": [-20, -135], "kind": Kind.SIGNAL, "name": "Sunward Square"},
	"r4": {"pos": [75, -135], "kind": Kind.PRIORITY},
	"q1": {"pos": [-200, -230], "kind": Kind.SIGNAL},
	"la": {"pos": [-155, -230], "kind": Kind.PRIORITY},
	"q2": {"pos": [-110, -230], "kind": Kind.PRIORITY},
	"q3": {"pos": [-20, -230], "kind": Kind.SIGNAL},
	"X": {"pos": [68, -238], "kind": Kind.SIGNAL, "name": "Lantern Cross"},
	"tb": {"pos": [-200, 15], "kind": Kind.PRIORITY},
	"tm": {"pos": [-110, 15], "kind": Kind.PRIORITY},
	"tr": {"pos": [-20, 15], "kind": Kind.PRIORITY},
	"te": {"pos": [75, 15], "kind": Kind.PRIORITY},
	# --- Larkfield (north and east residential belt) ---
	"b1": {"pos": [-200, -300], "kind": Kind.PRIORITY},
	"wa": {"pos": [-155, -300], "kind": Kind.PRIORITY},
	"w2": {"pos": [-110, -300], "kind": Kind.PRIORITY},
	"w3": {"pos": [-20, -300], "kind": Kind.PRIORITY},
	"wc": {"pos": [25, -300], "kind": Kind.PRIORITY},
	"w4": {"pos": [127, -300], "kind": Kind.PRIORITY},
	"h1": {"pos": [226, -232], "kind": Kind.PRIORITY},
	"h2": {"pos": [229, -135], "kind": Kind.PRIORITY},
	"h3": {"pos": [231, -41], "kind": Kind.PRIORITY},
	"f1": {"pos": [352, -185], "kind": Kind.PRIORITY},
	"f2": {"pos": [354, -87], "kind": Kind.PRIORITY},
	"f3": {"pos": [352, 15], "kind": Kind.PRIORITY},
	# --- Old Velmora (lanes) ---
	"M": {"pos": [-330, -190], "kind": Kind.ALLWAY, "name": "Old Market"},
	"c1": {"pos": [-395, -195], "kind": Kind.ALLWAY},
	"c2": {"pos": [-322, -112], "kind": Kind.ALLWAY},
	"c3": {"pos": [-318, -278], "kind": Kind.ALLWAY},
	"o1": {"pos": [-400, -120], "kind": Kind.ALLWAY},
	# --- Ferrow Yards ---
	"y1": {"pos": [-548, 35], "kind": Kind.PRIORITY},
	"fy": {"pos": [-412, 20], "kind": Kind.PRIORITY},
	# Arches Street crosses Yard Street here (it used to pass over it without a node: kerbs across the road);
	# set west of the old crossing point so the Yard Street link to fy keeps a usable length
	"yx": {"pos": [-458, 26], "kind": Kind.PRIORITY},
	"fg": {"pos": [-420, 130], "kind": Kind.PRIORITY},
	# --- Southgate (south of the viaduct) ---
	"sw": {"pos": [-420, 250], "kind": Kind.PRIORITY},
	"sb1": {"pos": [-262, 258], "kind": Kind.PRIORITY},
	"sb2": {"pos": [-140, 262], "kind": Kind.PRIORITY},
	"s_rb": {"pos": [-20, 265], "kind": Kind.ROUNDABOUT, "r": 24.0, "name": "Orchard Circle"},
	"sb3": {"pos": [95, 255], "kind": Kind.PRIORITY},
	"d1": {"pos": [-262, 330], "kind": Kind.PRIORITY},
	"g2": {"pos": [-140, 335], "kind": Kind.PRIORITY},
	"g3": {"pos": [-50, 338], "kind": Kind.PRIORITY},
	"g4": {"pos": [95, 330], "kind": Kind.PRIORITY},
}

## Street classes (WorldLayout.RoadClass values appended for the city; see CLASS_INFO there).
const AVE := 7
const MAIN := 8
const STREET := 9
const LANE := 10
const RING := 11

## Streets: id, display name, class, a/b ends, optional via points [[x, z], ...], optional "oneway" (traffic
## runs from a to b only). "ref": approximate point of a T-junction on an existing road.
const STREETS := [
	# City ring (2+2)
	{"id": "c_ring_w1", "name": "West Ring Road", "class": MAIN, "a": "w_rb", "b": "wr"},
	{"id": "c_ring_w2", "name": "West Ring Road", "class": MAIN, "a": "wr", "b": "nw1"},
	{"id": "c_ring_w3", "name": "West Ring Road", "class": MAIN, "a": "nw1", "b": "nw2"},
	{"id": "c_ring_w4", "name": "West Ring Road", "class": MAIN, "a": "nw2", "b": "n1", "via": [[-440, -325], [-400, -350], [-350, -360]]},
	{"id": "c_ring_n1", "name": "Lakeside Ring", "class": MAIN, "a": "n1", "b": "n2"},
	{"id": "c_ring_n2", "name": "Lakeside Ring", "class": MAIN, "a": "n2", "b": "n2a"},
	{"id": "c_ring_n3", "name": "Lakeside Ring", "class": MAIN, "a": "n2a", "b": "n3"},
	{"id": "c_ring_n4", "name": "Lakeside Ring", "class": MAIN, "a": "n3", "b": "n4"},
	{"id": "c_ring_n5", "name": "Lakeside Ring", "class": MAIN, "a": "n4", "b": "n4a"},
	{"id": "c_ring_n6", "name": "Lakeside Ring", "class": MAIN, "a": "n4a", "b": "ne_c", "via": [[80, -370], [135, -362]]},
	{"id": "c_ring_e1", "name": "East Ring Road", "class": MAIN, "a": "ne_c", "b": "e1"},
	{"id": "c_ring_e2", "name": "East Ring Road", "class": MAIN, "a": "e1", "b": "e2"},
	{"id": "c_ring_e3", "name": "East Ring Road", "class": MAIN, "a": "e2", "b": "e3"},
	{"id": "c_ring_e4", "name": "East Ring Road", "class": MAIN, "a": "e3", "b": "s5", "via": [[172, 22], [150, 58], [112, 68]]},
	{"id": "c_ring_s1", "name": "Arches Street", "class": MAIN, "a": "s5", "b": "s4"},
	{"id": "c_ring_s2", "name": "Arches Street", "class": MAIN, "a": "s4", "b": "s3"},
	{"id": "c_ring_s3", "name": "Arches Street", "class": MAIN, "a": "s3", "b": "s2"},
	{"id": "c_ring_s4", "name": "Arches Street", "class": MAIN, "a": "s2", "b": "s1"},
	{"id": "c_ring_s5", "name": "Arches Street", "class": MAIN, "a": "s1", "b": "s0"},
	{"id": "c_ring_s6", "name": "Arches Street", "class": MAIN, "a": "s0", "b": "yx"},
	{"id": "c_ring_s7", "name": "Arches Street", "class": MAIN, "a": "yx", "b": "w_rb"},
	# Crown Avenue (2+2 with a planted median)
	{"id": "c_ave1", "name": "Crown Avenue", "class": AVE, "a": "w_rb", "b": "a0"},
	{"id": "c_ave2", "name": "Crown Avenue", "class": AVE, "a": "a0", "b": "a1"},
	{"id": "c_ave3", "name": "Crown Avenue", "class": AVE, "a": "a1", "b": "a2"},
	{"id": "c_ave4", "name": "Crown Avenue", "class": AVE, "a": "a2", "b": "a3"},
	{"id": "c_ave5", "name": "Crown Avenue", "class": AVE, "a": "a3", "b": "a4"},
	{"id": "c_ave6", "name": "Crown Avenue", "class": AVE, "a": "a4", "b": "a5"},
	{"id": "c_ave7", "name": "Crown Avenue", "class": AVE, "a": "a5", "b": "e3"},
	{"id": "c_ave8", "name": "Crown Avenue", "class": MAIN, "a": "e3", "b": "h3"},
	{"id": "c_ave9", "name": "Crown Avenue", "class": MAIN, "a": "h3", "b": "@lake_road"},
	# Entries: Wend Link (expressway), Northgate / Library / Guild / Crown (lake_road), Orchard Backroad (south)
	{"id": "c_wend1", "name": "Wend Link Road", "class": MAIN, "a": "@expressway", "b": "y1", "via": [[-605, 92]], "ref": [-640, 142]},
	{"id": "c_wend2", "name": "Wend Link Road", "class": MAIN, "a": "y1", "b": "w_rb", "via": [[-512, 4]]},
	{"id": "c_northgate", "name": "Northgate Street", "class": STREET, "a": "ne_c", "b": "@lake_road"},
	# North-south streets of the grid
	{"id": "c_bastion1", "name": "Bastion Street", "class": STREET, "a": "n2", "b": "b1"},
	{"id": "c_bastion2", "name": "Bastion Street", "class": STREET, "a": "b1", "b": "q1"},
	{"id": "c_bastion3", "name": "Bastion Street", "class": STREET, "a": "q1", "b": "r1"},
	{"id": "c_bastion4", "name": "Bastion Street", "class": STREET, "a": "r1", "b": "bl"},
	{"id": "c_bastion5", "name": "Bastion Street", "class": STREET, "a": "bl", "b": "a2"},
	{"id": "c_bastion6", "name": "Bastion Street", "class": STREET, "a": "a2", "b": "tb"},
	{"id": "c_bastion7", "name": "Bastion Street", "class": STREET, "a": "tb", "b": "s2"},
	{"id": "c_ash1", "name": "Ash Street", "class": STREET, "a": "n2a", "b": "wa"},
	{"id": "c_ash2", "name": "Ash Street", "class": STREET, "a": "wa", "b": "la"},
	{"id": "c_market1", "name": "Market Street", "class": STREET, "a": "n3", "b": "w2"},
	{"id": "c_market2", "name": "Market Street", "class": STREET, "a": "w2", "b": "q2"},
	{"id": "c_market3", "name": "Market Street", "class": STREET, "a": "q2", "b": "r2"},
	{"id": "c_market4", "name": "Market Street", "class": STREET, "a": "r2", "b": "a3", "oneway": true},
	{"id": "c_market5", "name": "Market Street", "class": STREET, "a": "a3", "b": "tm"},
	{"id": "c_market6", "name": "Market Street", "class": STREET, "a": "tm", "b": "s3"},
	{"id": "c_regent1", "name": "Regent Street", "class": MAIN, "a": "n4", "b": "w3"},
	{"id": "c_regent2", "name": "Regent Street", "class": MAIN, "a": "w3", "b": "q3"},
	{"id": "c_regent3", "name": "Regent Street", "class": MAIN, "a": "q3", "b": "P"},
	{"id": "c_regent4", "name": "Regent Street", "class": MAIN, "a": "P", "b": "a4"},
	{"id": "c_regent5", "name": "Regent Street", "class": MAIN, "a": "a4", "b": "tr"},
	{"id": "c_regent6", "name": "Regent Street", "class": MAIN, "a": "tr", "b": "s4"},
	{"id": "c_lakeview", "name": "Lakeview Drive", "class": STREET, "a": "n4", "b": "", "via": [[-22, -402]], "end": [-26, -424]},
	{"id": "c_cedar", "name": "Cedar Street", "class": STREET, "a": "n4a", "b": "wc"},
	{"id": "c_elm1", "name": "Elm Street", "class": STREET, "a": "X", "b": "r4"},
	{"id": "c_elm2", "name": "Elm Street", "class": STREET, "a": "r4", "b": "a5"},
	{"id": "c_elm3", "name": "Elm Street", "class": STREET, "a": "a5", "b": "te"},
	{"id": "c_elm4", "name": "Elm Street", "class": STREET, "a": "te", "b": "s5"},
	{"id": "c_hollin1", "name": "Hollin Street", "class": STREET, "a": "h1", "b": "h2"},
	{"id": "c_hollin2", "name": "Hollin Street", "class": STREET, "a": "h2", "b": "h3"},
	# East-west streets of the grid
	{"id": "c_willow1", "name": "Willow Street", "class": STREET, "a": "b1", "b": "wa"},
	{"id": "c_willow2", "name": "Willow Street", "class": STREET, "a": "wa", "b": "w2"},
	{"id": "c_willow3", "name": "Willow Street", "class": STREET, "a": "w2", "b": "w3"},
	{"id": "c_willow4", "name": "Willow Street", "class": STREET, "a": "w3", "b": "wc"},
	{"id": "c_willow5", "name": "Willow Street", "class": STREET, "a": "wc", "b": "w4", "via": [[75, -296]]},
	{"id": "c_library1", "name": "Library Street", "class": STREET, "a": "q1", "b": "la"},
	{"id": "c_library2", "name": "Library Street", "class": STREET, "a": "la", "b": "q2"},
	{"id": "c_library3", "name": "Library Street", "class": STREET, "a": "q2", "b": "q3"},
	{"id": "c_library4", "name": "Library Street", "class": STREET, "a": "q3", "b": "X"},
	{"id": "c_library5", "name": "Library Street", "class": STREET, "a": "X", "b": "e1"},
	{"id": "c_library6", "name": "Library Street", "class": STREET, "a": "e1", "b": "h1"},
	{"id": "c_library7", "name": "Library Street", "class": STREET, "a": "h1", "b": "@lake_road"},
	{"id": "c_guild1", "name": "Guild Street", "class": STREET, "a": "r1", "b": "r2"},
	{"id": "c_guild2", "name": "Guild Street", "class": STREET, "a": "r2", "b": "P", "oneway": true},
	{"id": "c_guild3", "name": "Guild Street", "class": STREET, "a": "P", "b": "r4"},
	{"id": "c_guild4", "name": "Guild Street", "class": STREET, "a": "r4", "b": "e2"},
	{"id": "c_guild5", "name": "Guild Street", "class": STREET, "a": "e2", "b": "h2"},
	{"id": "c_guild6", "name": "Guild Street", "class": STREET, "a": "h2", "b": "@lake_road"},
	{"id": "c_tannery1", "name": "Tannery Row", "class": STREET, "a": "tb", "b": "tm"},
	{"id": "c_tannery2", "name": "Tannery Row", "class": STREET, "a": "tm", "b": "tr"},
	{"id": "c_tannery3", "name": "Tannery Row", "class": STREET, "a": "tr", "b": "te"},
	# Mirror Boulevard (diagonal, 2+2)
	{"id": "c_mirror1", "name": "Mirror Boulevard", "class": MAIN, "a": "P", "b": "X"},
	{"id": "c_mirror2", "name": "Mirror Boulevard", "class": MAIN, "a": "X", "b": "w4"},
	{"id": "c_mirror3", "name": "Mirror Boulevard", "class": MAIN, "a": "w4", "b": "ne_c"},
	# Larkfield East, across Mirror Lake Road
	{"id": "c_fenwick", "name": "Fenwick Road", "class": STREET, "a": "@lake_road", "b": "f1", "ref": [283, -185]},
	{"id": "c_rook", "name": "Rook Lane", "class": STREET, "a": "@lake_road", "b": "f2", "ref": [288, -87]},
	{"id": "c_quarry", "name": "Quarry Lane", "class": STREET, "a": "@lake_road", "b": "f3", "ref": [296, 15]},
	{"id": "c_hale1", "name": "Hale Street", "class": STREET, "a": "f1", "b": "", "via": [[350, -250]], "end": [342, -305]},
	{"id": "c_hale2", "name": "Hale Street", "class": STREET, "a": "f1", "b": "f2"},
	{"id": "c_hale3", "name": "Hale Street", "class": STREET, "a": "f2", "b": "f3"},
	{"id": "c_hale4", "name": "Hale Street", "class": STREET, "a": "f3", "b": "", "end": [345, 75]},
	# Old Velmora: narrow lanes, some one-way
	{"id": "c_cooper1", "name": "Cooper Lane", "class": LANE, "a": "nw1", "b": "c1"},
	{"id": "c_cooper2", "name": "Cooper Lane", "class": LANE, "a": "c1", "b": "M", "via": [[-362, -197]]},
	{"id": "c_chapel1", "name": "Chapel Lane", "class": LANE, "a": "M", "b": "c3"},
	{"id": "c_chapel2", "name": "Chapel Lane", "class": LANE, "a": "c3", "b": "n1", "via": [[-306, -325]]},
	{"id": "c_chapel3", "name": "Chapel Lane", "class": LANE, "a": "M", "b": "c2", "via": [[-328, -150]]},
	{"id": "c_chapel4", "name": "Chapel Lane", "class": LANE, "a": "c2", "b": "a1", "via": [[-314, -78]]},
	{"id": "c_tallow", "name": "Tallow Lane", "class": LANE, "a": "M", "b": "q1", "via": [[-262, -214]], "oneway": true},
	{"id": "c_weaver", "name": "Weaver Lane", "class": LANE, "a": "r1", "b": "M", "via": [[-262, -152]], "oneway": true},
	{"id": "c_lantern", "name": "Lantern Lane", "class": LANE, "a": "c2", "b": "bl", "via": [[-262, -96]]},
	{"id": "c_tanner1", "name": "Tanner Lane", "class": LANE, "a": "a0", "b": "o1"},
	{"id": "c_tanner2", "name": "Tanner Lane", "class": LANE, "a": "o1", "b": "c1", "via": [[-402, -160]]},
	{"id": "c_bell", "name": "Bell Lane", "class": LANE, "a": "o1", "b": "c2", "via": [[-360, -118]], "oneway": true},
	{"id": "c_saddler", "name": "Saddler Row", "class": LANE, "a": "wr", "b": "o1", "via": [[-436, -116]]},
	{"id": "c_abbey", "name": "Abbey Lane", "class": LANE, "a": "nw2", "b": "c3", "via": [[-400, -284], [-352, -270]]},
	{"id": "c_friar", "name": "Friar Lane", "class": LANE, "a": "c3", "b": "b1", "via": [[-260, -292]]},
	{"id": "c_cutler", "name": "Cutler Street", "class": STREET, "a": "a1", "b": "s1"},
	# Ferrow Yards (west, by the expressway entry)
	{"id": "c_yard", "name": "Yard Street", "class": STREET, "a": "y1", "b": "yx", "via": [[-480, 28]]},
	{"id": "c_yard2", "name": "Yard Street", "class": STREET, "a": "yx", "b": "fy"},
	{"id": "c_galleria", "name": "Galleria Way", "class": STREET, "a": "y1", "b": "fg", "via": [[-545, 100], [-500, 128]]},
	{"id": "c_foundry1", "name": "Foundry Road", "class": STREET, "a": "a0", "b": "fy"},
	{"id": "c_foundry2", "name": "Foundry Road", "class": STREET, "a": "fy", "b": "s0"},
	{"id": "c_foundry3", "name": "Foundry Road", "class": STREET, "a": "s0", "b": "fg"},
	{"id": "c_foundry4", "name": "Foundry Road", "class": STREET, "a": "fg", "b": "sw"},
	{"id": "c_station", "name": "Station Approach", "class": STREET, "a": "s2", "b": "", "end": [-200, 128]},
	# Southgate (south of the viaduct)
	{"id": "c_orchard1", "name": "Orchard Street", "class": MAIN, "a": "s4", "b": "s_rb"},
	{"id": "c_orchard2", "name": "Orchard Street", "class": MAIN, "a": "s_rb", "b": "g3"},
	{"id": "c_arena", "name": "Arena Way", "class": STREET, "a": "s5", "b": "sb3", "via": [[84, 160]]},
	{"id": "c_south1", "name": "South Boulevard", "class": MAIN, "a": "sw", "b": "sb1"},
	{"id": "c_south2", "name": "South Boulevard", "class": MAIN, "a": "sb1", "b": "sb2"},
	{"id": "c_south3", "name": "South Boulevard", "class": MAIN, "a": "sb2", "b": "s_rb"},
	{"id": "c_south4", "name": "South Boulevard", "class": MAIN, "a": "s_rb", "b": "sb3"},
	{"id": "c_stadium", "name": "Stadium Drive", "class": STREET, "a": "sb3", "b": "", "via": [[160, 250]], "end": [215, 236]},
	{"id": "c_kiln", "name": "Kiln Street", "class": STREET, "a": "sw", "b": "", "via": [[-470, 262]], "end": [-505, 292]},
	{"id": "c_depot", "name": "Depot Lane", "class": STREET, "a": "sb1", "b": "d1"},
	{"id": "c_plough", "name": "Plough Street", "class": STREET, "a": "sb2", "b": "g2"},
	{"id": "c_hop1", "name": "Hop Lane", "class": STREET, "a": "sb3", "b": "g4"},
	{"id": "c_hop2", "name": "Hop Lane", "class": STREET, "a": "g4", "b": "", "end": [98, 385]},
	{"id": "c_southgate0", "name": "Southgate Lane", "class": STREET, "a": "d1", "b": "", "end": [-335, 322]},
	{"id": "c_southgate1", "name": "Southgate Lane", "class": STREET, "a": "d1", "b": "g2"},
	{"id": "c_southgate2", "name": "Southgate Lane", "class": STREET, "a": "g2", "b": "g3"},
	{"id": "c_southgate3", "name": "Southgate Lane", "class": STREET, "a": "g3", "b": "g4", "via": [[20, 340]]},
]

## Street race routes: chained streets (RoadNetwork.routes builds one virtual road per route; the race holds the
## signals of its nodes green on the route and red on the cross streets while it runs).
const RACE_ROUTES := {
	"rt_night_run": {"name": "Velmora Night Run", "streets": ["c_regent6", "c_regent5", "c_regent4", "c_regent3",
		"c_regent2", "c_willow3", "c_willow2", "c_willow1", "c_bastion2", "c_bastion3", "c_bastion4", "c_bastion5",
		"c_bastion6", "c_tannery1", "c_tannery2", "c_tannery3", "c_elm3", "c_elm2", "c_elm1", "c_mirror2", "c_mirror3"]},
}

## City bus line 1 (scripts/city/city_transit.gd): a clockwise loop of streets in travel order (every corner is a
## right turn, so the bus keeps to the kerb lane), and its stops [name, street, fraction of the street length in
## travel order]. The shelters stand on the kerb side; parking keeps clear of them.
const BUS_LINE := {"id": "line1", "name": "1 Station Loop",
	"streets": ["c_bastion7", "c_bastion6", "c_bastion5", "c_bastion4", "c_guild1", "c_guild2", "c_regent4",
		"c_regent5", "c_regent6", "c_ring_s2", "c_ring_s3"],
	"stops": [["Velmora Central", "c_ring_s3", 0.55], ["Bastion Street", "c_bastion6", 0.5],
		["Guild Street", "c_guild1", 0.5], ["Sunward Square", "c_regent4", 0.5], ["Arches Street", "c_ring_s2", 0.5]]}

## Existing roads re-routed onto the city: id -> {end: "a"/"b", node}. (WorldLayout.ROADS carries "#node".)
const EXTERNAL_ARMS := {"backroad": "g3"}

## Districts (polygons [x, z]); first match wins, so smaller districts come first.
const DISTRICTS := [
	{"id": "park", "name": "Lakeside Park", "desc": "Lawns, a pond and the promenade above Mirror Lake", "poly": [[-260, -372], [150, -374], [135, -440], [-250, -440]]},
	{"id": "old", "name": "Old Velmora", "desc": "Cobbled lanes, the Old Market and St Aldric Cathedral", "poly": [[-480, -350], [-205, -368], [-205, -40], [-480, -35]]},
	{"id": "downtown", "name": "Crown Quarter", "desc": "Towers, Crown Avenue and Sunward Square", "poly": [[-205, -236], [175, -244], [175, 75], [-205, 75]]},
	{"id": "residential", "name": "Larkfield", "desc": "Apartment blocks, the hospital and the arena", "poly": [[-205, -372], [255, -410], [410, -330], [410, 80], [175, 75], [175, -244], [-205, -236]]},
	{"id": "yards", "name": "Ferrow Yards", "desc": "Sheds, the Galleria mall and the west gate", "poly": [[-610, -40], [-480, -35], [-205, 75], [-205, 200], [-610, 300]]},
	{"id": "southgate", "name": "Southgate", "desc": "Terraced houses under the arches of the expressway", "poly": [[-610, 300], [-205, 200], [-205, 75], [410, 80], [300, 420], [-610, 420]]},
]

## Fast-travel targets in the city (World._build_teleports puts each on the nearest city street).
const TELEPORTS := [
	{"name": "Velmora - Sunward Square", "pos": [-20, -95]},
	{"name": "Velmora - Crown Avenue", "pos": [-155, -40]},
	{"name": "Velmora - Old Market", "pos": [-330, -160]},
	{"name": "Velmora - Wend Circle", "pos": [-470, -72]},
	{"name": "Velmora - Orchard Circle", "pos": [-20, 228]},
	{"name": "Velmora - Lakeside Park", "pos": [-20, -372]},
]

## Hero buildings (pos [x, z], yaw deg). Built by tools/bake_city.gd from the Blender city kit.
const LANDMARKS := [
	{"id": "crown_tower", "name": "Crown Tower", "pos": [28, -88], "yaw": 0.0},
	{"id": "town_hall", "name": "Velmora Town Hall", "pos": [-345, -232], "yaw": 0.0},
	{"id": "cathedral", "name": "St Aldric Cathedral", "pos": [-272, -178], "yaw": 90.0},
	{"id": "station", "name": "Velmora Central Station", "pos": [-200, 112], "yaw": 0.0},
	{"id": "theatre", "name": "Lantern Theatre", "pos": [-155, -183], "yaw": 0.0},
	{"id": "mall", "name": "Ferrow Galleria", "pos": [-480, 80], "yaw": 0.0},
	{"id": "hospital", "name": "Larkfield General Hospital", "pos": [205, -290], "yaw": 90.0},
	{"id": "arena", "name": "Southgate Arena", "pos": [190, 300], "yaw": 0.0},
	{"id": "museum", "name": "Museum of the Vale", "pos": [-65, -265], "yaw": 0.0},
	{"id": "school", "name": "Larkfield School", "pos": [-65, -335], "yaw": 0.0},
]

## Pedestrian squares and parks (polygons).
const SQUARES := [
	{"id": "sunward_square", "name": "Sunward Square", "kind": "plaza", "poly": [[-110, -135], [-20, -135], [-20, -40], [-110, -40]]},
	{"id": "old_market", "name": "Old Market", "kind": "cobbled", "poly": [[-362, -218], [-300, -218], [-300, -165], [-362, -165]]},
	{"id": "lakeside_park", "name": "Lakeside Park", "kind": "park", "poly": [[-250, -380], [140, -382], [125, -435], [-235, -437]]},
	{"id": "elm_green", "name": "Elm Green", "kind": "square", "poly": [[75, -135], [170, -135], [170, -40], [75, -40]]},
]


static func ground_y(x: float, z: float) -> float:
	return G0 + GX * x + GZ * z


static func outline() -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Array in OUTLINE:
		out.append(Vector2(p[0], p[1]))
	return out


static func node_pos(id: String) -> Vector2:
	var p: Array = NODES[id]["pos"]
	return Vector2(p[0], p[1])


## Signed distance (m) from p to a polygon: negative inside.
static func polygon_distance(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return -best if Geometry2D.is_point_in_polygon(p, poly) else best


static func district_at(p: Vector2) -> Dictionary:
	for d: Dictionary in DISTRICTS:
		var poly := PackedVector2Array()
		for q: Array in d["poly"]:
			poly.append(Vector2(q[0], q[1]))
		if Geometry2D.is_point_in_polygon(p, poly):
			return d
	return {}
