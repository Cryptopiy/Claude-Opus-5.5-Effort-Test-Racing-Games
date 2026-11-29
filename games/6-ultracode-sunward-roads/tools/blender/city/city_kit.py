"""Sunward Roads - VELMORA CITY kit (Blender side, fully procedural bpy/bmesh).

Builds the collection SUNWARD_GODOT/City with one joined mesh object per prop and exports it to
assets/imported/props/city_kit.glb (read by scripts/world/prop_library.gd like the other kits; pre-merged by
tools/bake_props.gd). The mesh builder, materials and QA tools are those of the buildings kit
(tools/blender/props/buildings_kit.py, exec'd into this namespace): the same BK_* materials get the same PBR facade
sets in Godot, glass is the shared "Window" material (night windows), so the city matches the villages.

Props are modelled in two sub-scripts exec'd into this namespace:
  city_kit_street.py   traffic signal set, street lamps, signs, bollards, benches, bins, shelters, fountain, roof units
  city_kit_heroes.py   the hero buildings of Velmora (scripts/city/city_layout.gd LANDMARKS) and the car dealer

Axes / placement contract (Blender -> Godot: +Y -> -Z, +Z -> +Y):
  * Origin at the base centre on the ground (Blender Z = 0); buildings face Blender +Y (= Godot -Z) and carry a
    foundation down to -2.5 m.
  * Signal heads: origin at the back of the housing, mid height; the housing faces +Y (towards the traffic it
    controls). Lens centres (Blender): SIGNAL_LENS below (x, y, z) - the game draws the lit lenses itself as
    MultiMesh discs (City_Signal_Lens) so one mesh serves every head and state.
  * Lamps: lamp head centres in LAMP_HEADS (Blender) - the lamp pool puts its real lights there.
Run inside Blender through tools/gfx/bl.py:  STEP = build (ONLY=[names] / GROUP=name) | report | sheet | export | save | all
"""
import os

_CORE = os.path.join(r"<local-path>"
                     r"\6.-opus-5.5-forza-ultracode-effort", 'tools', 'blender', 'props', 'buildings_kit.py')
_STEP = globals().get('STEP', 'build')
_ONLY = globals().get('ONLY')
_GROUP = globals().get('GROUP')
_ns_name = globals().get('__name__')
__name__ = 'buildings_kit_core'          # the core's own main block must not run
exec(compile(open(_CORE, encoding='utf-8').read(), _CORE, 'exec'), globals())
__name__ = _ns_name
STEP, ONLY, GROUP = _STEP, _ONLY, _GROUP

HERE = os.path.join(PROJECT, 'tools', 'blender', 'city')
GLB_PATH = os.path.join(PROJECT, 'assets', 'imported', 'props', 'city_kit.glb')
SHEET_PATH = os.path.join(PROJECT, 'docs', 'blender_props', 'city_kit.png')
TILE_DIR = os.path.join(PROJECT, 'qa_output', 'blender_look', 'city_tiles')
KIT = 'City'
EXPORT_RENAME = {}

MATS.update({
    'BK_Concrete_Light': dict(c=(196, 194, 188), r=0.88),
    'BK_Concrete_Dark': dict(c=(118, 118, 116), r=0.9),
    'BK_Stone_Sand': dict(c=(208, 190, 156), r=0.9),
    'BK_Stone_Cathedral': dict(c=(184, 176, 160), r=0.93),
    'BK_Brick_Dark': dict(c=(112, 62, 50), r=0.9),
    'BK_Brick_Yellow': dict(c=(196, 164, 112), r=0.9),
    'BK_Plaster_Grey': dict(c=(190, 188, 180), r=0.9),
    'BK_Roof_Copper': dict(c=(98, 150, 128), r=0.6, m=0.35),
    'BK_Roof_Slate_Dark': dict(c=(56, 60, 68), r=0.7),
    'CK_Glass_Blue': dict(c=(70, 96, 120), r=0.08, m=0.3),
    'CK_Alu_Dark': dict(c=(70, 74, 80), r=0.35, m=0.85),
    'CK_Alu_Bronze': dict(c=(120, 96, 70), r=0.35, m=0.85),
    'CK_Signal_Yellow': dict(c=(226, 178, 34), r=0.5),
    'CK_Signal_Black': dict(c=(30, 32, 34), r=0.55),
    'CK_Signal_Lens': dict(c=(60, 60, 58), r=0.15),
    'CK_Signal_Disc': dict(c=(255, 255, 255), r=0.2, e=(255, 255, 255), es=1.0),
    'CK_Pole_Grey': dict(c=(96, 102, 106), r=0.45, m=0.6),
    'CK_Pole_Green': dict(c=(44, 70, 58), r=0.5, m=0.4),
    'CK_LampHead': dict(c=(255, 238, 206), r=0.3, e=(255, 214, 160), es=1.0),
    'CK_Sign_White': dict(c=(240, 240, 236), r=0.5),
    'CK_Sign_Red': dict(c=(196, 30, 36), r=0.5),
    'CK_Sign_Blue': dict(c=(28, 78, 160), r=0.5),
    'CK_Sign_Street': dict(c=(30, 56, 96), r=0.5),
    'CK_Clock_Face': dict(c=(244, 238, 220), r=0.5, e=(255, 236, 196), es=0.25),
    'CK_Pitch': dict(c=(70, 128, 58), r=0.9),
    'CK_Pitch_Line': dict(c=(236, 238, 232), r=0.8),
    'CK_Track': dict(c=(168, 72, 54), r=0.85),
    'CK_Seat_Blue': dict(c=(36, 84, 150), r=0.6),
    'CK_Seat_Red': dict(c=(170, 40, 40), r=0.6),
    'CK_Water': dict(c=(56, 96, 112), r=0.05, m=0.1),
    'CK_Hedge': dict(c=(58, 92, 46), r=0.9),
    'CK_Rubber_Black': dict(c=(28, 28, 30), r=0.8),
    'CK_Beacon': dict(c=(230, 30, 24), r=0.3, e=(255, 30, 20), es=1.0),
    'CK_Cross_Green': dict(c=(30, 150, 90), r=0.4, e=(30, 220, 110), es=0.8),
    'CK_Sign_Glow': dict(c=(240, 236, 220), r=0.4, e=(255, 240, 210), es=0.7),
    'CK_Neon_Amber': dict(c=(255, 170, 60), r=0.4, e=(255, 150, 40), es=0.9),
})

# lens centres of the signal heads (Blender, relative to the head origin) and their colours (game order)
SIGNAL_LENS = {'City_Signal_Head': [(0.0, 0.2, 0.36), (0.0, 0.2, 0.0), (0.0, 0.2, -0.36)],      # red, amber, green
               'City_Signal_Arrow': [(0.0, 0.2, 0.0)],                                           # left arrow
               'City_Signal_Ped': [(0.0, 0.17, 0.2), (0.0, 0.17, -0.2)]}                         # don't walk, walk

GROUPS = {
    'signals': ['City_Signal_Pole', 'City_Signal_Mast', 'City_Signal_Head', 'City_Signal_Arrow', 'City_Signal_Ped',
                'City_Signal_Lens'],
    'lamps': ['City_Lamp_Double', 'City_Lamp_Single', 'City_Lamp_Park', 'City_Lantern_Wall'],
    'furniture': ['City_Bollard', 'City_Bench', 'City_Bin', 'City_Bus_Shelter', 'City_Fountain', 'City_Planter',
                  'City_Kiosk', 'City_Sign_Street', 'City_Sign_GiveWay', 'City_Sign_Stop', 'City_Sign_OneWay',
                  'City_Sign_NoLeft', 'City_Sign_Roundabout', 'City_Sign_Bus', 'City_Roof_Unit_A', 'City_Roof_Unit_B',
                  'City_Roof_Tank', 'City_Awning'],
    'heroes': ['Hero_Crown_Tower', 'Hero_Town_Hall', 'Hero_Cathedral', 'Hero_Station', 'Hero_Theatre', 'Hero_Galleria',
               'Hero_Hospital', 'Hero_Arena', 'Hero_Museum', 'Hero_School', 'Hero_Dealer', 'Hero_Tower_Prism',
               'Hero_Tower_Twin', 'Hero_Clock_Pavilion'],
}
NAMES = [n for g in ('signals', 'lamps', 'furniture', 'heroes') for n in GROUPS[g]]

# QA layout in Blender: far from the cars and the other kits (x -1300..-300, y 600..1500)
LAYOUT = {}
for _gi, _g in enumerate(('signals', 'lamps', 'furniture')):
    for _i, _n in enumerate(GROUPS[_g]):
        LAYOUT[_n] = (-1300.0 + 9.0 * (_i % 10), 600.0 + 30.0 * _gi + 12.0 * (_i // 10), 0.0)
for _i, _n in enumerate(GROUPS['heroes']):
    LAYOUT[_n] = (-1250.0 + 180.0 * (_i % 5), 800.0 + 200.0 * (_i // 5), 0.0)

NO_RECENTRE = {'City_Signal_Pole', 'City_Signal_Head', 'City_Signal_Arrow', 'City_Signal_Ped', 'City_Signal_Lens', 'City_Signal_Mast',
               'City_Lamp_Double', 'City_Lamp_Single', 'City_Lamp_Park', 'City_Lantern_Wall', 'City_Sign_Street',
               'City_Awning'}
BUDGET = {'': 6000, 'Hero_Crown_Tower': 40000, 'Hero_Cathedral': 40000, 'Hero_Arena': 45000, 'Hero_Station': 30000,
          'Hero_Galleria': 30000, 'Hero_Hospital': 30000, 'Hero_Town_Hall': 30000, 'Hero_Theatre': 25000,
          'Hero_Museum': 25000, 'Hero_School': 25000, 'Hero_Dealer': 15000, 'Hero_Tower_Prism': 30000,
          'Hero_Tower_Twin': 40000, 'Hero_Clock_Pavilion': 12000, 'City_Fountain': 9000, 'City_Bus_Shelter': 8000,
          'City_Kiosk': 8000}
# lamp head centres (Blender, relative to the origin) for the lamp pool
LAMP_HEADS = {}


def kit_collection():
    root = bpy.data.collections.get('SUNWARD_GODOT')
    if root is None:
        raise RuntimeError('SUNWARD_GODOT collection missing')
    return ensure_child(KIT, root)


def place_object(ob):
    ob.location = LAYOUT[ob.name]


def load_builders():
    for fn in ('city_kit_street.py', 'city_kit_heroes.py'):
        p = os.path.join(HERE, fn)
        exec(compile(open(p, encoding='utf-8').read(), p, 'exec'), globals())


def build(only=None):
    load_builders()
    coll = kit_collection()
    out = []
    for name in NAMES:
        if only and name not in only:
            continue
        if name not in BUILDERS:
            continue
        pb = BUILDERS[name]()
        ob = finish(pb, coll)
        out.append((ob.name, pb.info))
    return out


def contract_checks():
    out = {}
    for n in NAMES:
        ob = bpy.data.objects.get(n)
        if ob is None:
            out[n] = 'missing'
            continue
        vs = [v.co for v in ob.data.vertices]
        out[n] = 'bbox x %.1f..%.1f y %.1f..%.1f z %.1f..%.1f' % (min(v.x for v in vs), max(v.x for v in vs),
                                                                   min(v.y for v in vs), max(v.y for v in vs),
                                                                   min(v.z for v in vs), max(v.z for v in vs))
    return out


def export_meta():
    """Small JSON next to the glb: lens and lamp head positions in Godot axes (x, z_up -> y, -y -> z)."""
    def g(p):
        return [round(p[0], 3), round(p[2], 3), round(-p[1], 3)]
    meta = {'signal_lens': {k: [g(p) for p in v] for k, v in SIGNAL_LENS.items()},
            'lamp_heads': {k: [g(p) for p in v] for k, v in LAMP_HEADS.items()}}
    path = os.path.join(os.path.dirname(GLB_PATH), 'city_kit_meta.json')
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump(meta, fh, indent=1)
    return path


def _main():
    check_file()
    only = ONLY
    if GROUP:
        only = list(GROUPS[GROUP]) if isinstance(GROUP, str) else [n for g in GROUP for n in GROUPS[g]]
    if STEP == 'build':
        for nm, inf in build(only):
            print('built', nm, inf)
        for d in report(only):
            print(d)
    elif STEP == 'report':
        for d in report(only):
            print(d)
        print('contract', contract_checks())
    elif STEP == 'sheet':
        print('sheet', contact_sheet(names=only))
    elif STEP == 'export':
        load_builders()
        res, dropped, after, info = export()
        print('export', res, 'dropped', dropped)
        nodes = info.pop('nodes')
        print(info)
        for nd in nodes:
            print(nd['name'], nd['tris'], nd['bbox_godot'])
        print('meta', export_meta())
    elif STEP == 'save':
        print('saved', save())
    elif STEP == 'all':
        for nm, inf in build():
            print('built', nm)
        bad = [d for d in report() if not d['ok_budget'] or d['inverted'] or d['degenerate']]
        print('qa problems', [(d['name'], d['tris'], d['floating'], d['inverted'], d['degenerate']) for d in bad])
        res, dropped, after, info = export()
        print('export', res, {k: v for k, v in info.items() if k != 'nodes'})
        print('meta', export_meta())
        print('saved', save())


_main()
