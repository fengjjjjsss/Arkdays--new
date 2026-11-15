"""Floor 5 fixed battle maps: authoring inputs, geometry validation and bake export.

python _tools/data/chapter5_map_designs.py              # validate every design, print the report
python _tools/data/chapter5_map_designs.py --preview    # also draw layout previews outside the tree
python _tools/data/chapter5_map_designs.py --export     # write the bake input JSON for bake_chapter5_maps.gd

Cells are 16px. Saved scenes are the geometry source of truth: the baker only
creates a scene that does not exist yet (or is explicitly forced), so later
hand edits are never overwritten. Wave letters follow the design document and
are mapped to runtime template IDs here (CODES mirrors Chapter5UnitCatalog.CODES;
validation compares both source tables before writing any output).
"""
from collections import deque
from pathlib import Path
import argparse
import json
import math
import re

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT.parent / '_artifacts' / 'chapter5_maps'
# S/B/F/U left floor 5 in the roster shrink; DATA still authors them and SHRINK below removes them.
REMOVED_CODES = {'S': 'weak_phalanx_melee6', 'B': 'weak_phalanx_ranged6', 'F': 'c5_strong_phalanx_artillery8', 'U': 'c5_weak_group_wasteland10'}
CODES = {'P': 'weak_squad_police4', 'R': 'strong_squad_rhodes5',
         'M': 'strong_phalanx_mixed8', 'G': 'weak_group_rhodes11', 'C': 'weak_group_car1_police6', 'H': 'strong_group_heli1_police4',
         'W': 'strong_squad_weilong2', 'L': 'strong_squad_arts_master1_yaoguai4', 'A': 'strong_group_heli1_weilong2_arts_master2',
         'q': 'c5_weak_squad_mortar_cover5', 'Q': 'c5_strong_squad_mortar_suppress5',
         'D': 'c5_strong_squad_hound_elite6', 'E': 'c5_strong_phalanx_shell_cover6', 'X': 'c5_strong_squad_breach5',
         'T': 'c5_strong_group_elite_car6', 'V': 'c5_strong_group_mech_artillery8',
         'J': 'c5_strong_group_elite_air8', 'Z': 'c5_strong_group_elite_air11', 'K': 'c5_strong_group_commander6',
         'Y': 'c5_strong_squad_rhodes_specialists5',
         'p': 'c5_strong_squad_rhodes_repulsor5',
         'h': 'c5_strong_squad_rhodes_grapple5',
         'm': 'c5_strong_squad_rhodes_grapple_melee5',
         'd': 'c5_strong_squad_rhodes_repulsor_defender5'}
BOSS_CODES = {name: 'c5_boss_%s_group' % name for name in ('chen', 'hoshiguma', 'exusiai', 'texas', 'eyjafjalla', 'angelina')}
BOSS_ROSTERS = {
    'chen': ['enemy_chen'] + ['police_melee'] * 4 + ['police_ranged'] * 4 + ['c5_police_mortar'] * 2,
    'hoshiguma': ['enemy_hoshiguma'] + ['armored_car'] * 2 + ['rhodes_defender_elite'] * 4,
    'exusiai': ['enemy_exusiai'] + ['rhodes_sniper_elite'] * 4 + ['rhodes_melee'] * 4,
    'texas': ['enemy_texas'] + ['rhodes_melee'] * 4 + ['rhodes_melee_elite'] * 4 + ['c5_hound_elite'] * 4,
    'eyjafjalla': ['enemy_eyjafjalla'] + ['rhodes_caster_elite'] * 4 + ['arts_master'] * 4,
    'angelina': ['enemy_angelina'] + ['weilong'] * 8 + ['yaoguai'] * 8,
}
SIZES = {'P': 4, 'R': 5, 'M': 8, 'G': 9, 'C': 7, 'H': 5, 'W': 2, 'L': 5, 'A': 5, 'q': 4, 'Q': 4,
         'D': 6, 'E': 6, 'X': 5, 'T': 6, 'V': 8, 'J': 8, 'Z': 11, 'K': 6, 'Y': 5, 'p': 5, 'h': 5, 'm': 5, 'd': 5}
SIZES.update({code: len(roster) for code, roster in BOSS_ROSTERS.items()})
CATEGORY = {code: ('squad' if 'squad' in tid else 'phalanx' if 'phalanx' in tid else 'group') for code, tid in CODES.items()}
CATEGORY.update({code: 'group' for code in BOSS_CODES})
VEHICLES = set('CHATVJZ') | {'hoshiguma'}
INTERLUDE_REPLACEMENT = {'T': 'elite_supply_convoy', 'Q': 'artillery_rush', 'A': 'elite_air_escort', 'J': 'elite_air_escort',
                         'Z': 'elite_air_escort', 'X': 'breach_column', 'M': 'command_sweep'}
# Prop sprites (px) and their solid foot footprint (cells, bottom-anchored).
PROPS = {'crystal_tall_0': (3, 2), 'crystal_tall_1': (3, 2), 'crystal_tall_2': (2, 2), 'crystal_tall_3': (3, 2),
         'crystal_low_0': (3, 1), 'crystal_low_1': (3, 1), 'crystal_low_2': (3, 1), 'crystal_low_3': (3, 1),
         'wreck_transport': (3, 2), 'wreck_helicopter': (3, 2), 'wreck_engine': (3, 2), 'wreck_barricade': (3, 1),
         'ruin_sandstone_corner': (3, 2), 'ruin_steel_corner': (3, 2), 'ruin_checkpoint': (3, 2), 'ruin_foundation': (3, 2)}
# Design document section 2 / section 5 numbers for the four P3 maps.
# actors / garrison are the post-shrink totals (see SHRINK below).
TABLE = {'normal_1': dict(size=(64, 42), open=70, blue=7, red=2, platforms=4, steel=1, sand=1, waves=4, actors=61, garrison=14),
         'normal_2': dict(size=(60, 44), open=38, blue=7, red=1, platforms=4, steel=0, sand=1, waves=4, actors=63, garrison=12),
         'normal_3': dict(size=(64, 40), open=76, blue=6, red=2, platforms=4, steel=0, sand=0, waves=4, actors=60, garrison=9),
         'normal_4': dict(size=(76, 34), open=54, blue=7, red=1, platforms=4, steel=0, sand=1, waves=4, actors=60, garrison=14),
         'hard_1': dict(size=(68, 48), open=52, blue=8, red=2, platforms=5, steel=1, sand=1, waves=5, actors=82, garrison=16),
         'hard_2': dict(size=(72, 44), open=66, blue=9, red=2, platforms=5, steel=2, sand=0, waves=5, actors=101, garrison=10),
         'hard_3': dict(size=(72, 48), open=78, blue=8, red=2, platforms=5, steel=1, sand=0, waves=5, actors=96, garrison=15),
         'hard_4': dict(size=(74, 48), open=44, blue=9, red=1, platforms=6, steel=1, sand=2, waves=5, actors=81, garrison=20),
         'extreme_1': dict(size=(84, 56), open=72, blue=10, red=2, platforms=6, steel=2, sand=1, waves=5, actors=118, garrison=20),
         'extreme_2': dict(size=(96, 38), open=58, blue=10, red=1, platforms=6, steel=1, sand=1, waves=6, actors=117, garrison=26),
         'extreme_3': dict(size=(82, 60), open=60, blue=12, red=2, platforms=7, steel=2, sand=2, waves=5, actors=116, garrison=26),
         # Route Boss arena: same 72x50 canvas as the floor-4 Boss hall; its seven fixed waves live in chapter5_boss.tres (Doctor battle).
         'boss': dict(size=(72, 50), open=55, blue=7, red=3, platforms=6, steel=1, sand=1, waves=0, actors=0, garrison=0)}
COMMANDERS = {'normal': 1, 'hard': 1, 'extreme': 2, 'boss': 0} ## Design section 5: placeholder commanders (K) per map, garrison or wave.
INTERLUDES = ROOT / 'resources/config/battle_interludes.json'


def _gate(x, y, role, dx, dy):
    return dict(cell=[x, y], role=role, offset=[dx, dy])


_TALL = ['crystal_tall_0', 'crystal_tall_1', 'crystal_tall_3', 'crystal_tall_1']


def ridge_v(x, y0, y1, phase=0):
    """Vertical crystal ridge: 3-cell-wide tall crystals stacked over rows y0..y1 (a low crystal fills an odd last row)."""
    props = []
    y = y0
    while y <= y1:
        if y == y1:
            props.append(('crystal_low_%d' % ((phase + y) % 4), x, y))
        else:
            props.append((_TALL[(phase + y) % 4], x, y))
        y += 2
    return props


def ridge_h(x0, x1, y, phase=0):
    """Horizontal crystal ridge two rows tall over columns x0..x1 (last crystal aligned to x1)."""
    starts = list(range(x0, x1 - 1, 3))
    if starts[-1] + 2 < x1:
        starts.append(x1 - 2)
    return [(_TALL[(phase + i) % 4], sx, y) for i, sx in enumerate(starts)]


DATA = [
 dict(id='normal_1', title='黄沙对垒', number=1, kind='开阔阵地战', base='sand',
      theme='西侧我方集结带、中央三处错位完整掩体、东侧双层敌阵；北侧晶簇绕路、南侧车骸绕路，两翼各一条不穿主火力面的可走路。',
      zones=[(1, 19, 62, 4, 'road'), (50, 14, 12, 15, 'stone'), (1, 1, 9, 40, 'stone')],
      walls=[(24, 11, 2, 7, 'steel'), (31, 17, 2, 8, 'steel'), (38, 24, 2, 7, 'steel'),
             (44, 8, 1, 8, 'sandstone'), (44, 26, 1, 8, 'sandstone'), (53, 2, 1, 9, 'sandstone'), (53, 31, 1, 9, 'sandstone'),
             (55, 14, 7, 1, 'sandstone'), (55, 28, 7, 1, 'sandstone')],
      props=[('crystal_tall_0', 16, 3), ('crystal_low_0', 20, 7), ('crystal_tall_3', 40, 2), ('crystal_low_2', 26, 4),
             ('wreck_transport', 20, 35), ('wreck_engine', 28, 37), ('wreck_barricade', 35, 34), ('wreck_helicopter', 41, 36),
             ('ruin_sandstone_corner', 58, 34), ('ruin_steel_corner', 58, 5)],
      red=[[5, 8], [5, 33]],
      blue=[_gate(15, 31, 'front', 0, -3), _gate(15, 10, 'front', 0, 3), _gate(30, 32, 'flank', 0, -3), _gate(29, 9, 'flank', 0, 3),
            _gate(47, 34, 'flank', 0, -3), _gate(47, 6, 'flank', 0, 3), _gate(58, 21, 'deep', -3, 0)],
      platforms=[[11, 15], [20, 26], [41, 12], [41, 28]],
      fortresses=[('F0', 'steel', 34, 5, 'W', 'center_north'), ('F1', 'sandstone', 49, 13, 'W', 'east_front')],
      checkpoints={'east_front': [46, 20], 'center_north': [28, 14], 'center_south': [34, 28], 'crystal_gap': [24, 8],
                   'northwest_front': [14, 14], 'wreck_outer': [24, 32], 'southwest_front': [14, 27]},
      routes={0: ['southwest_front', 'center_south'], 1: ['northwest_front', 'center_north'], 2: ['center_south', 'southwest_front'],
              3: ['center_north', 'northwest_front'], 4: ['wreck_outer', 'southwest_front'], 5: ['crystal_gap', 'northwest_front'],
              6: ['east_front', 'center_south']},
      player=[8, 20], exits=[[3, 14], [3, 27]],
      garrisons=[(0, 'P', [17, 27]), (2, 'q', [33, 30]), (3, 'S', [27, 13]), (5, 'B', [48, 10]), (6, 'K', [57, 21])],
      waves=[[(0, 'P'), (2, 'q'), (5, 'S')], [(1, 'M'), (3, 'P'), (4, 'D')], [(2, 'F'), (5, 'C'), (6, 'R')],
             [(0, 'E'), (4, 'T'), (6, 'q')], [(3, 'V'), (5, 'H'), (6, 'M')]],
      interludes=[(3, 4, 'T'), (2, 2, 'F')],
      decor=[(12, 5, 0), (13, 5, 0), (12, 6, 1), (35, 12, 0), (36, 12, 0), (45, 18, 2), (22, 30, 2), (55, 15, 4), (55, 27, 4),
             (52, 13, 5), (37, 9, 6), (19, 6, 7), (42, 4, 7), (29, 6, 7), (60, 20, 3), (6, 21, 4)]),
 dict(id='normal_2', title='埋沙街区', number=2, kind='复杂巷战', base='sand',
      theme='西/中/东三条宽街由北、南两条横巷串联成两个完整绕行环；南院、北院、货院与东端警备所提供侧击，车辆只走主街。',
      floors=[(7, 2, 4, 39), (26, 2, 6, 39), (46, 2, 4, 39), (7, 12, 43, 2), (7, 30, 43, 2), (1, 33, 6, 8), (11, 35, 2, 4),
              (13, 34, 10, 7), (16, 32, 3, 2), (34, 3, 9, 7), (32, 5, 2, 3), (43, 4, 3, 3), (50, 33, 2, 4), (52, 32, 6, 8),
              (50, 19, 2, 5), (52, 17, 6, 9), (50, 26, 8, 5), (53, 30, 4, 2), (11, 20, 15, 4), (32, 20, 14, 4), (11, 2, 15, 2)],
      floor_material='sandstone', zones=[(26, 2, 6, 39, 'road'), (7, 2, 4, 39, 'road'), (46, 2, 4, 39, 'road'), (52, 17, 6, 9, 'steel'),
                                         (52, 32, 6, 8, 'stone'), (34, 3, 9, 7, 'stone')],
      walls=[(55, 11, 3, 4, 'steel')], props=[('wreck_barricade', 36, 21), ('wreck_engine', 18, 21),
                                              ('crystal_low_1', 14, 39), ('wreck_transport', 34, 8)],
      red=[[3, 38]],
      blue=[_gate(8, 4, 'front', 0, 3), _gate(18, 37, 'front', -3, 0), _gate(28, 22, 'flank', 0, 3), _gate(38, 7, 'flank', 0, -3),
            _gate(47, 28, 'flank', 0, -3), _gate(55, 37, 'deep', 0, -3), _gate(55, 21, 'deep', -3, 0)],
      platforms=[[20, 35], [40, 4], [30, 15], [56, 23]],
      fortresses=[('F0', 'sandstone', 53, 27, 'W', 'cargo_apron')],
      checkpoints={'west_street': [8, 25], 'mid_street': [28, 27], 'mid_south': [28, 36], 'mid_north': [28, 9], 'east_street': [47, 16],
                   'east_north': [47, 6], 'north_yard': [36, 6], 'south_yard': [15, 37], 'north_lane': [18, 12], 'south_lane': [38, 30],
                   'cargo_apron': [51, 29]},
      routes={0: ['west_street', 'north_lane'], 1: ['south_yard', 'west_street'], 2: ['mid_street', 'mid_south'], 3: ['north_yard', 'mid_north'],
              4: ['east_street', 'east_north'], 5: ['cargo_apron', 'east_street'], 6: ['east_street', 'east_north']},
      player=[4, 36], exits=[[2, 40], [5, 40]],
      garrisons=[(0, 'P', [8, 8]), (2, 'P', [28, 18]), (4, 'q', [47, 24]), (6, 'S', [54, 21])],
      waves=[[(0, 'P'), (2, 'q'), (4, 'R')], [(1, 'D'), (3, 'P'), (5, 'E')], [(2, 'M'), (4, 'Q'), (6, 'R')],
             [(1, 'X'), (5, 'C'), (6, 'F')], [(3, 'R'), (4, 'T'), (6, 'K')]],
      interludes=[(3, 6, 'F'), (4, 4, 'T')],
      decor=[(9, 16, 0), (28, 33, 1), (47, 10, 0), (20, 22, 2), (40, 22, 2), (53, 18, 4), (57, 18, 4), (53, 33, 5), (36, 4, 6),
             (15, 40, 7), (29, 5, 3), (48, 36, 3)]),
 dict(id='normal_3', title='低空航道', number=3, kind='大规模空战入门', base='sand',
      theme='开阔空地间三段完整钢墙与两片相通的大型废墟遮挡岛；南北两条飞行走廊交叉，每处至少一个可移动避让方向。',
      zones=[(1, 2, 12, 12, 'steel_floor'), (1, 26, 12, 12, 'steel_floor'), (26, 1, 14, 8, 'road'), (26, 31, 14, 8, 'road'),
             (52, 1, 11, 38, 'stone')],
      walls=[(20, 15, 1, 11, 'steel'), (40, 5, 9, 1, 'steel'), (40, 34, 9, 1, 'steel'),
             (27, 12, 3, 2, 'deck'), (32, 12, 2, 3, 'deck'), (36, 13, 3, 2, 'deck'), (29, 16, 2, 2, 'deck'),
             (27, 25, 3, 2, 'deck'), (32, 24, 2, 3, 'deck'), (36, 25, 3, 2, 'deck'), (29, 22, 2, 2, 'deck')],
      props=[('ruin_foundation', 34, 17), ('wreck_helicopter', 23, 19), ('ruin_steel_corner', 46, 15), ('wreck_engine', 46, 23),
             ('crystal_low_3', 14, 19), ('crystal_tall_1', 57, 9), ('crystal_tall_2', 57, 29)],
      red=[[5, 7], [5, 32]],
      blue=[_gate(16, 5, 'front', 0, 3), _gate(16, 34, 'front', 0, -3), _gate(33, 5, 'flank', 0, 3), _gate(33, 34, 'flank', 0, -3),
            _gate(49, 20, 'flank', -3, 0), _gate(59, 20, 'deep', -3, 0)],
      platforms=[[23, 7], [43, 9], [23, 31], [43, 29]],
      fortresses=[],
      checkpoints={'north_lane': [30, 9], 'south_lane': [30, 30], 'west_facility': [14, 15], 'west_south': [14, 25],
                   'east_field': [45, 20], 'center': [26, 20]},
      routes={0: ['north_lane', 'center'], 1: ['south_lane', 'center'], 2: ['north_lane', 'west_facility'],
              3: ['south_lane', 'west_south'], 4: ['east_field', 'center'], 5: ['east_field', 'center']},
      player=[8, 20], exits=[[3, 15], [3, 25]],
      garrisons=[(1, 'P', [17, 31]), (3, 'L', [33, 30]), (5, 'B', [56, 20])],
      waves=[[(0, 'W'), (2, 'P'), (4, 'L')], [(1, 'L'), (3, 'R'), (5, 'P')], [(0, 'A'), (2, 'M'), (4, 'W')],
             [(1, 'H'), (3, 'Q'), (5, 'E')], [(2, 'J'), (4, 'R'), (5, 'K')]],
      interludes=[(2, 0, 'A'), (4, 2, 'J')],
      decor=[(6, 4, 4), (6, 35, 4), (10, 4, 5), (10, 35, 5), (30, 20, 2), (44, 12, 2), (44, 27, 2), (54, 4, 3), (54, 35, 3),
             (58, 12, 7), (58, 32, 7), (25, 4, 0), (25, 35, 0)]),
 dict(id='normal_4', title='断路转进', number=4, kind='追逐战入门', base='sand',
      theme='西至东三段展开、两处折角隔开远程视线；每段有主路和短绕路，西侧追兵后方长环线比玩家绕行线更长，前方守军短暂阻击。',
      zones=[(1, 15, 23, 10, 'road'), (26, 19, 18, 13, 'road'), (44, 1, 31, 9, 'road'), (66, 10, 9, 22, 'stone')],
      walls=[(6, 6, 18, 2, 'sandstone'), (1, 12, 19, 2, 'sandstone'), (5, 26, 10, 1, 'sandstone'),
             (24, 5, 2, 19, 'sandstone'), (32, 10, 12, 8, 'steel'), (36, 24, 2, 4, 'steel'),
             (50, 12, 2, 21, 'sandstone'), (54, 11, 9, 7, 'steel'), (52, 22, 2, 1, 'sandstone'), (58, 22, 7, 1, 'sandstone'),
             (64, 23, 1, 5, 'sandstone'), (70, 26, 3, 2, 'steel'), (44, 26, 3, 2, 'steel')],
      props=[('wreck_transport', 13, 2), ('crystal_tall_0', 40, 29), ('crystal_low_1', 40, 20), ('wreck_barricade', 28, 13),
             ('crystal_tall_3', 69, 3), ('ruin_checkpoint', 57, 3), ('wreck_engine', 8, 29)],
      red=[[4, 20]],
      blue=[_gate(4, 3, 'front', 3, 0), _gate(16, 29, 'front', 0, -3), _gate(29, 27, 'flank', 0, -3), _gate(38, 4, 'flank', 0, 3),
            _gate(46, 23, 'flank', 0, -3), _gate(58, 27, 'flank', 0, -3), _gate(71, 18, 'deep', -3, 0)],
      platforms=[[11, 19], [28, 21], [46, 6], [68, 13]],
      fortresses=[('F0', 'sandstone', 52, 23, 'E', 'east_bay')],
      checkpoints={'west_back': [14, 9], 'west_main': [14, 20], 'bend_south': [28, 28], 'mid_node': [38, 21], 'mid_north': [38, 8],
                   'mid_east': [46, 18], 'bend_north': [52, 5], 'east_bay': [60, 25], 'evac': [69, 18]},
      routes={0: ['west_back', 'west_main'], 1: ['west_main', 'bend_south'], 2: ['bend_south', 'mid_node'], 3: ['mid_north', 'mid_east'],
              4: ['mid_node', 'bend_south'], 5: ['east_bay', 'evac'], 6: ['evac', 'bend_north']},
      player=[7, 22], exits=[[3, 15], [3, 24]],
      garrisons=[(0, 'P', [8, 3]), (2, 'q', [31, 24]), (4, 'P', [47, 20]), (6, 'K', [69, 21])],
      waves=[[(0, 'D'), (2, 'P'), (4, 'q')], [(1, 'X'), (3, 'E'), (5, 'R')], [(0, 'U'), (4, 'Q'), (6, 'P')],
             [(2, 'D'), (5, 'T'), (6, 'M')], [(1, 'R'), (3, 'H'), (6, 'F')]],
      interludes=[(3, 5, 'T'), (1, 1, 'X')],
      decor=[(8, 25, 0), (9, 25, 0), (20, 30, 1), (40, 14, 2), (48, 12, 2), (66, 10, 4), (72, 14, 4), (66, 31, 5), (35, 8, 6),
             (29, 29, 7), (56, 24, 7), (70, 30, 3)]),
 dict(id='hard_1', title='火山学者', number=5, kind='晶簇分割／侧击', base='sand',
      theme='两道纵向与一道横向巨大晶脊把战场切成西/北/南/东四区；北外环、中央口、南外环三条跨区路线，晶簇只在落地脚部碰撞。',
      zones=[(1, 1, 20, 46, 'stone'), (24, 20, 21, 8, 'road'), (48, 19, 19, 10, 'road')],
      walls=[(6, 13, 7, 1, 'sandstone'), (6, 35, 7, 1, 'sandstone'), (28, 9, 1, 6, 'sandstone'), (40, 4, 1, 6, 'sandstone'),
             (28, 33, 1, 6, 'sandstone'), (40, 38, 1, 6, 'sandstone'), (52, 13, 7, 1, 'steel'), (52, 35, 7, 1, 'steel'),
             (62, 14, 1, 6, 'steel'), (62, 29, 1, 6, 'steel')],
      props=ridge_v(21, 8, 19) + ridge_v(21, 28, 39, 1) + ridge_v(45, 8, 19, 2) + ridge_v(45, 28, 39, 3)
            + ridge_h(27, 31, 23) + ridge_h(37, 41, 23, 2)
            + [('wreck_barricade', 14, 21), ('crystal_low_1', 9, 28), ('ruin_sandstone_corner', 36, 1), ('wreck_engine', 36, 44),
               ('crystal_tall_2', 55, 4), ('wreck_transport', 57, 42), ('ruin_steel_corner', 63, 23),
               ('crystal_low_0', 4, 3), ('crystal_low_2', 4, 44), ('crystal_low_3', 14, 3), ('crystal_low_1', 14, 44), ('crystal_low_0', 26, 17),
               ('crystal_low_1', 26, 30), ('crystal_low_3', 34, 30), ('crystal_low_0', 31, 10), ('crystal_low_2', 31, 37),
               ('crystal_low_1', 50, 5), ('crystal_low_3', 50, 42), ('crystal_low_0', 56, 16), ('crystal_low_2', 56, 31), ('crystal_low_1', 64, 3),
               ('crystal_low_3', 64, 44), ('crystal_low_0', 17, 26), ('crystal_low_2', 41, 26),
               ('crystal_low_1', 36, 7), ('crystal_low_3', 42, 12), ('crystal_low_1', 36, 40), ('crystal_low_3', 42, 35), ('crystal_low_2', 51, 10),
               ('crystal_low_0', 51, 37), ('crystal_low_2', 9, 5), ('crystal_low_0', 9, 42),
               ('crystal_low_1', 28, 27), ('crystal_low_3', 52, 8), ('crystal_low_2', 58, 30), ('crystal_low_0', 12, 30), ('crystal_low_1', 13, 16)],
      red=[[5, 40], [5, 8]],
      blue=[_gate(15, 38, 'front', 0, -3), _gate(15, 9, 'front', 0, 3), _gate(28, 5, 'flank', 4, 0), _gate(40, 17, 'flank', 0, -3),
            _gate(28, 43, 'flank', 4, 0), _gate(40, 31, 'flank', 0, 3), _gate(60, 24, 'deep', -4, 0), _gate(58, 7, 'deep', 0, 3)],
      platforms=[[10, 18], [25, 13], [25, 33], [54, 27], [34, 27]],
      fortresses=[('F0', 'steel', 33, 13, 'S', 'center_gap'), ('F1', 'sandstone', 52, 39, 'W', 'south_zone')],
      checkpoints={'west_mid': [12, 24], 'north_gap': [22, 4], 'south_gap': [22, 43], 'center_west': [22, 24], 'center_gap': [34, 24],
                   'center_east': [46, 24], 'north_zone': [34, 9], 'south_zone': [34, 37], 'east_zone': [56, 24], 'ne_gap': [46, 4],
                   'se_gap': [46, 43]},
      routes={0: ['west_mid'], 1: ['west_mid'], 2: ['north_gap', 'west_mid'], 3: ['center_gap', 'center_west'],
              4: ['south_gap', 'west_mid'], 5: ['south_zone', 'center_west'], 6: ['center_east', 'center_gap'], 7: ['ne_gap', 'north_zone']},
      player=[6, 24], exits=[[3, 20], [3, 28]],
      garrisons=[(0, 'P', [16, 33]), (2, 'F', [32, 7]), (4, 'E', [33, 40]), (6, 'K', [57, 21])],
      waves=[[(0, 'P'), (2, 'q'), (4, 'E'), (6, 'R')], [(1, 'D'), (3, 'F'), (5, 'P')], [(2, 'C'), (4, 'X'), (7, 'L')],
             [(0, 'U'), (5, 'T'), (6, 'Q')], [(1, 'R'), (3, 'J'), (7, 'M')], [(2, 'V'), (4, 'eyjafjalla'), (6, 'H')]],
      interludes=[(3, 5, 'T'), (4, 3, 'J')],
      decor=[(12, 5, 4), (12, 42, 4), (30, 18, 0), (38, 30, 1), (35, 20, 2), (50, 9, 2), (60, 40, 5), (64, 9, 6), (26, 2, 7),
             (31, 45, 7), (17, 16, 3), (55, 20, 3)]),
 dict(id='hard_2', title='剑雨连绵', number=6, kind='拉锯战', base='sand',
      theme='中央争夺带（上下两道断墙夹出）比两侧后方窄，南北两条迂回环路绕过主争夺带；带内错位钢墙切断长射线。',
      zones=[(1, 1, 10, 42, 'stone'), (22, 14, 28, 16, 'road'), (56, 1, 15, 42, 'steel_floor')],
      walls=[(22, 12, 10, 2, 'sandstone'), (40, 12, 10, 2, 'sandstone'), (22, 30, 10, 2, 'sandstone'), (40, 30, 10, 2, 'sandstone'),
             (31, 23, 1, 4, 'steel'), (41, 16, 1, 4, 'steel'), (17, 3, 1, 5, 'sandstone'), (17, 36, 1, 5, 'sandstone'),
             (60, 18, 1, 8, 'steel'), (66, 20, 3, 1, 'steel'), (18, 15, 1, 4, 'sandstone'), (18, 26, 1, 4, 'sandstone'),
             (64, 6, 4, 1, 'steel'), (64, 38, 4, 1, 'steel'), (55, 34, 1, 4, 'steel')],
      props=[('wreck_transport', 28, 5), ('crystal_tall_0', 44, 3), ('ruin_sandstone_corner', 22, 7), ('wreck_helicopter', 46, 36),
             ('crystal_low_2', 28, 38), ('ruin_checkpoint', 52, 6), ('wreck_barricade', 36, 16), ('wreck_barricade', 34, 27),
             ('crystal_low_1', 9, 3), ('crystal_low_3', 9, 40), ('crystal_low_0', 26, 40), ('crystal_low_2', 42, 7), ('crystal_low_1', 42, 38)],
      red=[[5, 8], [5, 36]],
      blue=[_gate(13, 8, 'front', 0, 3), _gate(13, 36, 'front', 0, -4), _gate(26, 17, 'flank', 4, 0), _gate(26, 27, 'flank', 3, 0),
            _gate(36, 22, 'flank', 0, -3), _gate(46, 17, 'flank', -3, 0), _gate(46, 27, 'flank', -3, 0), _gate(60, 8, 'deep', 0, 3),
            _gate(62, 34, 'deep', -4, 0)],
      platforms=[[17, 21], [35, 8], [35, 35], [53, 15], [56, 22]],
      fortresses=[('F0', 'steel', 51, 25, 'W', 'band_east'), ('F1', 'steel', 65, 28, 'W', 'east_rear')],
      checkpoints={'west_north': [20, 9], 'west_south': [20, 35], 'band_west': [22, 22], 'band_center': [36, 26], 'band_east': [50, 22],
                   'north_ring': [36, 4], 'south_ring': [36, 40], 'east_rear': [58, 22]},
      routes={0: ['west_north', 'band_west'], 1: ['west_south', 'band_west'], 2: ['band_west'], 3: ['band_west'], 4: ['band_center', 'band_west'],
              5: ['band_center', 'band_west'], 6: ['band_center', 'band_west'], 7: ['north_ring', 'west_north'], 8: ['east_rear', 'band_east']},
      player=[5, 22], exits=[[3, 17], [3, 27]],
      garrisons=[(0, 'S', [14, 14]), (2, 'B', [28, 20]), (4, 'F', [38, 25]), (6, 'S', [45, 24]), (8, 'K', [60, 30])],
      waves=[[(0, 'M'), (3, 'q'), (5, 'P'), (8, 'R')], [(1, 'D'), (4, 'F'), (6, 'E')], [(2, 'C'), (5, 'Q'), (7, 'M')],
             [(0, 'X'), (3, 'U'), (8, 'H')], [(1, 'T'), (4, 'F'), (6, 'R'), (7, 'L')], [(2, 'V'), (5, 'texas'), (8, 'J')]],
      interludes=[(4, 1, 'T'), (1, 4, 'F')],
      decor=[(6, 4, 4), (6, 40, 4), (24, 3, 0), (25, 3, 0), (48, 40, 1), (30, 21, 2), (44, 22, 2), (58, 4, 5), (66, 40, 6),
             (12, 22, 3), (40, 3, 7), (32, 41, 7)]),
 dict(id='hard_3', title='酸橙信使', number=7, kind='重型空地战', base='sand',
      theme='四片地面遮蔽岛与南北两条大空地走廊，中央不放全向安全高台；航线与地面推进线交叉但不同时覆盖所有退路。',
      zones=[(1, 1, 12, 46, 'stone'), (57, 1, 14, 46, 'steel_floor'), (13, 22, 44, 4, 'road')],
      walls=[(23, 14, 3, 2, 'deck'), (28, 13, 2, 3, 'deck'), (25, 18, 3, 2, 'deck'),
             (23, 32, 3, 2, 'deck'), (28, 32, 2, 3, 'deck'), (25, 28, 3, 2, 'deck'),
             (40, 13, 3, 2, 'deck'), (45, 14, 2, 3, 'deck'), (42, 18, 3, 2, 'deck'),
             (40, 33, 3, 2, 'deck'), (45, 31, 2, 3, 'deck'), (42, 28, 3, 2, 'deck')],
      props=[('wreck_transport', 9, 9), ('wreck_helicopter', 9, 37), ('ruin_foundation', 31, 17), ('ruin_steel_corner', 31, 28),
             ('wreck_engine', 37, 16), ('ruin_foundation', 37, 29), ('crystal_tall_1', 52, 4), ('crystal_tall_3', 52, 42)],
      red=[[5, 12], [5, 36]],
      blue=[_gate(16, 6, 'front', 0, 4), _gate(16, 42, 'front', 0, -4), _gate(34, 7, 'flank', 0, 4), _gate(34, 41, 'flank', 0, -3),
            _gate(50, 20, 'flank', -4, 0), _gate(50, 28, 'flank', -4, 0), _gate(62, 12, 'deep', -3, 0), _gate(62, 36, 'deep', -3, 0)],
      platforms=[[20, 4], [20, 42], [53, 9], [53, 37], [58, 24]],
      fortresses=[('F0', 'steel', 64, 15, 'W', 'airfield')],
      checkpoints={'north_arc': [34, 4], 'south_arc': [34, 44], 'west_mid': [14, 24], 'center': [34, 24], 'east_front': [52, 24],
                   'airfield': [60, 24], 'nw_island': [21, 18], 'sw_island': [21, 30]},
      routes={0: ['nw_island', 'west_mid'], 1: ['sw_island', 'west_mid'], 2: ['nw_island', 'west_mid'], 3: ['sw_island', 'west_mid'],
              4: ['center', 'west_mid'], 5: ['center', 'west_mid'], 6: ['airfield', 'east_front', 'center'], 7: ['airfield', 'east_front', 'center']},
      player=[6, 24], exits=[[3, 20], [3, 28]],
      garrisons=[(0, 'P', [17, 13]), (2, 'L', [34, 13]), (4, 'F', [52, 20]), (7, 'K', [63, 31])],
      waves=[[(0, 'W'), (2, 'L'), (4, 'P'), (6, 'R')], [(1, 'A'), (3, 'Q'), (5, 'W')], [(0, 'J'), (4, 'M'), (7, 'L')],
             [(2, 'H'), (3, 'D'), (6, 'F')], [(1, 'Z'), (5, 'T'), (7, 'R')], [(0, 'angelina'), (4, 'A'), (6, 'Q')]],
      interludes=[(2, 0, 'J'), (4, 1, 'Z')],
      decor=[(6, 4, 4), (6, 43, 4), (26, 24, 0), (27, 24, 1), (44, 23, 0), (34, 20, 2), (34, 34, 2), (60, 4, 5), (60, 43, 5),
             (66, 22, 6), (66, 26, 6), (20, 10, 7), (48, 40, 7), (30, 6, 3), (40, 44, 3)]),
 dict(id='hard_4', title='杀戮天使', number=8, kind='纵深攻坚', base='sand',
      theme='三道南北向防线各有正面宽口与两个侧口，两线之间的横向交通壕连通侧口；主路至少4格，残骸不是唯一推进方式。',
      zones=[(1, 1, 18, 46, 'stone'), (22, 20, 16, 8, 'road'), (40, 20, 16, 8, 'road'), (58, 1, 15, 46, 'steel_floor')],
      walls=[(20, 1, 2, 3, 'sandstone'), (20, 8, 2, 12, 'sandstone'), (20, 27, 2, 12, 'sandstone'), (20, 44, 2, 3, 'sandstone'),
             (38, 1, 2, 3, 'steel'), (38, 8, 2, 12, 'steel'), (38, 27, 2, 12, 'steel'), (38, 44, 2, 3, 'steel'),
             (56, 1, 2, 3, 'sandstone'), (56, 8, 2, 12, 'sandstone'), (56, 27, 2, 12, 'sandstone'), (56, 44, 2, 3, 'sandstone'),
             (25, 11, 7, 2, 'sandstone'), (25, 35, 7, 2, 'sandstone'), (43, 11, 7, 2, 'steel'), (43, 35, 7, 2, 'steel'),
             (32, 2, 1, 8, 'sandstone'), (32, 15, 1, 6, 'sandstone'), (32, 27, 1, 6, 'sandstone'), (32, 38, 1, 8, 'sandstone'),
             (50, 2, 1, 8, 'steel'), (50, 15, 1, 6, 'steel'), (50, 28, 1, 5, 'steel'), (50, 38, 1, 8, 'steel'),
             (63, 11, 6, 2, 'sandstone'), (63, 35, 6, 2, 'sandstone'), (29, 15, 2, 3, 'deck'), (29, 30, 2, 3, 'deck'),
             (47, 15, 2, 3, 'deck'), (47, 30, 2, 3, 'deck'),
             *[(px, py, 1, 2, 'sandstone') for px in (8, 12, 16) for py in (3, 9, 15, 29, 35, 41)],
             *[(4, py, 1, 2, 'sandstone') for py in (3, 9, 15, 37, 43)], (66, 9, 1, 2, 'steel'), (66, 37, 1, 2, 'steel'), (26, 26, 2, 2, 'deck'),
             *[(px, py, 1, 2, 'sandstone') for px in (10, 14) for py in (6, 12, 32, 38)], (69, 14, 1, 5, 'steel'), (69, 28, 1, 5, 'steel'),
             (23, 2, 2, 2, 'deck'), (46, 44, 2, 2, 'deck'), (28, 44, 2, 2, 'deck'),
             *[(px, py, 1, 2, 'steel') for px in (63, 70) for py in (3, 15, 29, 43)],
             (65, 17, 1, 4, 'steel'), (65, 27, 1, 4, 'steel')],
      props=[('wreck_barricade', 12, 16), ('wreck_barricade', 12, 31), ('crystal_low_0', 31, 4), ('crystal_low_2', 31, 43),
             ('ruin_checkpoint', 49, 4), ('wreck_engine', 49, 42), ('ruin_steel_corner', 67, 4)],
      red=[[5, 23]],
      blue=[_gate(26, 6, 'front', 0, 3), _gate(26, 17, 'front', 0, 3), _gate(26, 40, 'front', 0, 3), _gate(44, 6, 'flank', 0, 3),
            _gate(44, 24, 'flank', 0, -4), _gate(44, 41, 'flank', 0, -3), _gate(62, 6, 'deep', 0, 3), _gate(62, 24, 'deep', -3, 0),
            _gate(64, 41, 'deep', 0, -3)],
      platforms=[[23, 14], [23, 31], [41, 14], [41, 31], [59, 15], [59, 30]],
      fortresses=[('F0', 'sandstone', 28, 40, 'W', 'trench1'), ('F1', 'steel', 49, 25, 'W', 'trench2'), ('F2', 'sandstone', 67, 21, 'W', 'trench3')],
      checkpoints={'west_field': [10, 23], 'l1_gap': [20, 23], 'l1_north': [20, 5], 'l1_south': [20, 42], 'trench1': [33, 23],
                   'l2_gap': [38, 23], 'l2_north': [38, 5], 'l2_south': [38, 42], 'trench2': [51, 21], 'l3_gap': [56, 23], 'trench3': [61, 19]},
      routes={0: ['l1_north', 'west_field'], 1: ['l1_gap', 'west_field'], 2: ['l1_south', 'west_field'], 3: ['l2_north', 'trench1'],
              4: ['l2_gap', 'trench1'], 5: ['l2_south', 'trench1'], 6: ['l3_gap', 'trench2'], 7: ['l3_gap', 'trench2'], 8: ['l3_gap', 'trench2']},
      player=[6, 23], exits=[[3, 30], [3, 34]],
      garrisons=[(0, 'S', [27, 9]), (2, 'q', [27, 37]), (3, 'F', [45, 15]), (5, 'E', [45, 38]), (7, 'B', [60, 21]), (8, 'K', [63, 37])],
      waves=[[(0, 'P'), (2, 'q'), (4, 'E')], [(1, 'M'), (3, 'F'), (6, 'R')], [(2, 'C'), (5, 'Q'), (7, 'D')],
             [(0, 'X'), (4, 'T'), (8, 'M')], [(3, 'V'), (6, 'F'), (8, 'L')], [(1, 'U'), (5, 'exusiai'), (7, 'H'), (8, 'Q')]],
      interludes=[(3, 4, 'T'), (4, 6, 'F')],
      decor=[(6, 4, 4), (6, 43, 4), (30, 23, 0), (48, 22, 0), (34, 8, 2), (52, 40, 2), (66, 8, 5), (70, 40, 6), (15, 4, 7),
             (15, 44, 7), (63, 23, 3), (28, 26, 1)]),
 dict(id='extreme_1', title='二番战！龙门近卫局！', number=9, kind='大型阵地会战／指挥纵深', base='sand',
      theme='中央宽阔战线被一片源石晶簇分成南北两面，错位钢掩体切断横贯射线；南北外围道路由断墙隔开，可绕入东侧钢板指挥纵深。',
      zones=[(1, 1, 12, 54, 'stone'), (1, 2, 82, 4, 'road'), (1, 50, 82, 4, 'road'), (64, 8, 19, 40, 'steel_floor')],
      walls=[(16, 7, 10, 1, 'sandstone'), (32, 7, 12, 1, 'sandstone'), (50, 7, 10, 1, 'sandstone'),
             (16, 48, 10, 1, 'sandstone'), (32, 48, 12, 1, 'sandstone'), (50, 48, 10, 1, 'sandstone'),
             (26, 13, 5, 2, 'steel'), (26, 41, 5, 2, 'steel'), (22, 25, 2, 6, 'steel'), (54, 22, 2, 4, 'steel'), (54, 30, 2, 4, 'steel'),
             (56, 12, 4, 2, 'steel'), (56, 42, 4, 2, 'steel'), (35, 21, 3, 1, 'deck'), (47, 34, 3, 1, 'deck'),
             (66, 9, 1, 8, 'steel'), (66, 39, 1, 8, 'steel'), (70, 15, 8, 1, 'steel'), (70, 38, 5, 1, 'steel'), (79, 24, 1, 8, 'steel')],
      props=ridge_h(35, 49, 24) + ridge_h(36, 48, 26, 1) + ridge_h(37, 47, 28, 2) + ridge_h(36, 48, 30, 3)
            + [('wreck_transport', 18, 11), ('wreck_engine', 18, 43), ('crystal_low_1', 48, 18), ('crystal_low_2', 48, 37),
               ('ruin_checkpoint', 72, 30), ('ruin_steel_corner', 74, 10), ('crystal_tall_0', 30, 31), ('wreck_barricade', 62, 27)],
      red=[[5, 14], [5, 41]],
      blue=[_gate(17, 40, 'front', 0, -3), _gate(17, 15, 'front', 0, 3), _gate(30, 37, 'flank', 3, 0), _gate(30, 18, 'flank', 3, 0),
            _gate(43, 40, 'flank', 0, -3), _gate(43, 15, 'flank', 0, 3), _gate(58, 38, 'flank', -3, 0), _gate(58, 17, 'flank', -3, 0),
            _gate(71, 43, 'deep', -3, 0), _gate(74, 21, 'deep', -3, 0)],
      platforms=[[13, 21], [13, 33], [40, 44], [61, 9], [61, 45], [69, 27]],
      fortresses=[('F0', 'steel', 61, 33, 'W', 'east_south'), ('F1', 'steel', 76, 40, 'W', 'command_south'), ('F2', 'sandstone', 49, 11, 'W', 'center_north')],
      checkpoints={'west_north': [16, 22], 'west_south': [16, 34], 'midwest_north': [27, 20], 'midwest_south': [27, 36], 'center_north': [42, 19],
                   'center_south': [42, 36], 'east_north': [52, 19], 'east_south': [52, 36], 'north_road': [40, 3], 'south_road': [40, 52],
                   'command_north': [71, 24], 'command_south': [70, 33]},
      routes={0: ['west_south'], 1: ['west_north'], 2: ['midwest_south', 'west_south'], 3: ['midwest_north', 'west_north'],
              4: ['center_south', 'midwest_south'], 5: ['center_north', 'midwest_north'], 6: ['east_south', 'center_south'],
              7: ['east_north', 'center_north'], 8: ['south_road', 'west_south'], 9: ['north_road', 'west_north']},
      player=[7, 28], exits=[[3, 24], [3, 32]],
      garrisons=[(0, 'M', [18, 36]), (2, 'S', [31, 34]), (4, 'F', [44, 36]), (6, 'B', [57, 35]), (7, 'K', [56, 19]), (9, 'K', [72, 25])],
      waves=[[(0, 'M'), (2, 'q'), (4, 'E'), (7, 'R')], [(1, 'D'), (3, 'F'), (6, 'C'), (9, 'L')], [(2, 'U'), (4, 'Q'), (8, 'T'), (9, 'M')],
             [(0, 'X'), (5, 'J'), (7, 'F'), (8, 'R')], [(1, 'V'), (3, 'G'), (6, 'A'), (9, 'Q')], [(2, 'hoshiguma'), (4, 'F'), (7, 'chen'), (8, 'H')],
             [(3, 'V'), (5, 'Z'), (8, 'G'), (9, 'M')]],
      interludes=[(2, 8, 'T'), (3, 5, 'J'), (6, 9, 'M')],
      decor=[(20, 22, 0), (21, 22, 0), (20, 34, 1), (34, 16, 0), (50, 40, 1), (28, 46, 2), (46, 9, 2), (8, 6, 4), (8, 49, 4),
             (70, 20, 5), (70, 44, 5), (24, 4, 7), (58, 52, 7), (38, 38, 3), (56, 27, 3), (14, 28, 6)]),
 dict(id='extreme_2', title='惊天！企鹅物流大劫案！', number=10, kind='高压追逐／连续阻击', base='sand',
      theme='五段错位长廊（主廊北-南-北交替、各带一条2–6格并行支路）由四片开阔战斗湾连接；西段两处后方口袋只向东开口，追兵须绕长环线，东段守军短线阻击。',
      zones=[(1, 1, 15, 36, 'stone'), (22, 7, 14, 15, 'road'), (42, 14, 14, 15, 'road'), (62, 7, 14, 15, 'road'), (82, 1, 13, 36, 'steel_floor')],
      walls=[(1, 9, 12, 2, 'sandstone'), (1, 28, 12, 2, 'sandstone'),
             (22, 5, 14, 2, 'sandstone'), (22, 22, 14, 2, 'sandstone'), (22, 26, 14, 11, 'sandstone'),
             (42, 1, 14, 9, 'steel'), (42, 12, 14, 2, 'steel'), (42, 29, 14, 2, 'steel'),
             (62, 5, 14, 2, 'sandstone'), (62, 22, 14, 2, 'sandstone'), (62, 26, 14, 11, 'sandstone'),
             (86, 6, 1, 4, 'steel'), (88, 21, 5, 1, 'steel'), (84, 15, 1, 4, 'steel'), (93, 23, 1, 5, 'steel'),
             (28, 12, 2, 2, 'deck'), (44, 19, 2, 2, 'deck'), (68, 12, 2, 2, 'deck')],
      props=[('crystal_low_1', 17, 14), ('wreck_barricade', 18, 25), ('wreck_transport', 37, 9), ('crystal_tall_1', 58, 9),
             ('wreck_engine', 57, 25), ('crystal_low_3', 77, 27), ('ruin_steel_corner', 78, 9), ('crystal_low_0', 9, 20),
             ('wreck_helicopter', 59, 33),
             ('ruin_foundation', 24, 29), ('crystal_tall_1', 28, 33), ('ruin_sandstone_corner', 31, 28), ('wreck_engine', 25, 34),
             ('ruin_steel_corner', 44, 2), ('wreck_transport', 50, 5), ('crystal_tall_2', 47, 6), ('ruin_checkpoint', 64, 29),
             ('crystal_tall_3', 68, 33), ('ruin_foundation', 71, 28), ('wreck_barricade', 64, 34)],
      red=[[4, 14]],
      blue=[_gate(6, 5, 'front', 3, 0), _gate(6, 33, 'front', 3, 0), _gate(28, 3, 'flank', 3, 0), _gate(39, 25, 'flank', 0, -3),
            _gate(48, 33, 'flank', 3, 0), _gate(50, 18, 'flank', 0, 3), _gate(66, 3, 'flank', 3, 0), _gate(71, 16, 'deep', 0, 3),
            _gate(87, 30, 'deep', 0, -3), _gate(89, 12, 'deep', -3, 0)],
      platforms=[[12, 14], [25, 17], [45, 24], [65, 16], [85, 24], [91, 4]],
      fortresses=[('F0', 'sandstone', 37, 30, 'N', 'bay2'), ('F1', 'steel', 89, 31, 'W', 'east_end')],
      checkpoints={'start_field': [9, 19], 'bay1': [18, 19], 'bay1_north': [18, 6], 'bay1_south': [18, 32], 's2_main': [30, 15],
                   'bay2': [38, 17], 's3_main': [51, 25], 'bay3': [58, 20], 's4_main': [71, 10], 'bay4': [78, 16], 'east_end': [86, 18]},
      routes={0: ['bay1_north', 'bay1', 'start_field'], 1: ['bay1_south', 'bay1', 'start_field'], 2: ['bay2', 's2_main'], 3: ['bay2', 's2_main'],
              4: ['s3_main', 'bay2'], 5: ['s3_main', 'bay2'], 6: ['bay3', 's3_main'], 7: ['s4_main', 'bay3'], 8: ['bay4', 's4_main'],
              9: ['east_end', 'bay4']},
      player=[7, 19], exits=[[3, 22], [3, 25]],
      garrisons=[(0, 'P', [9, 3]), (2, 'E', [32, 2]), (4, 'Q', [52, 34]), (5, 'K', [52, 20]), (7, 'F', [70, 19]), (9, 'K', [88, 15])],
      waves=[[(0, 'D'), (2, 'P'), (6, 'q'), (9, 'R')], [(1, 'U'), (3, 'X'), (7, 'M')], [(0, 'T'), (4, 'F'), (8, 'E')],
             [(2, 'D'), (5, 'J'), (9, 'Q')], [(1, 'exusiai'), (3, 'texas'), (6, 'R'), (8, 'F')], [(0, 'J'), (4, 'T'), (7, 'M'), (9, 'L')],
             [(2, 'U'), (5, 'V'), (8, 'Z'), (9, 'G')]],
      interludes=[(2, 0, 'T'), (1, 3, 'X'), (3, 5, 'J')],
      decor=[(18, 3, 0), (19, 3, 0), (18, 35, 1), (38, 4, 0), (39, 35, 1), (58, 4, 0), (59, 33, 1), (78, 3, 0), (79, 33, 1),
             (8, 3, 4), (8, 34, 4), (90, 3, 5), (92, 35, 6), (20, 17, 3), (60, 18, 3), (88, 25, 7)]),
 dict(id='extreme_3', title='揭秘！泰拉大陆奇谭！', number=11, kind='围困反击／多向拉锯', base='sand',
      theme='中央我方石板阵地四面各开一处6格缺口；外围北、南两条宽路，西侧砂岩与东侧钢板两片复杂废墟，四角是敌方纵深，北/南/东各有两条以上独立突围路。',
      zones=[(1, 12, 25, 38, 'stone'), (28, 20, 27, 22, 'stone'), (12, 4, 58, 6, 'road'), (12, 50, 58, 6, 'road'), (56, 12, 25, 38, 'steel_floor')],
      walls=[(27, 19, 9, 1, 'sandstone'), (42, 19, 13, 1, 'sandstone'), (27, 41, 14, 1, 'sandstone'), (47, 41, 8, 1, 'sandstone'),
             (27, 20, 1, 6, 'sandstone'), (27, 32, 1, 9, 'sandstone'), (54, 20, 1, 9, 'sandstone'), (54, 35, 1, 6, 'sandstone'),
             (31, 23, 1, 4, 'sandstone'), (32, 23, 4, 1, 'sandstone'), (31, 34, 1, 4, 'sandstone'), (32, 37, 4, 1, 'sandstone'),
             (45, 27, 3, 2, 'deck'), (40, 34, 3, 2, 'deck'),
             (4, 16, 7, 1, 'sandstone'), (5, 24, 1, 8, 'sandstone'), (10, 28, 6, 1, 'sandstone'), (19, 20, 1, 6, 'sandstone'),
             (6, 37, 1, 6, 'sandstone'), (10, 45, 6, 1, 'sandstone'), (18, 37, 5, 1, 'sandstone'), (22, 41, 1, 5, 'sandstone'),
             (12, 33, 4, 1, 'sandstone'),
             (62, 15, 1, 5, 'steel'), (62, 38, 6, 1, 'steel'), (66, 32, 1, 5, 'steel'), (71, 17, 6, 1, 'steel'), (76, 23, 1, 8, 'steel'),
             (66, 44, 1, 5, 'steel'), (74, 41, 5, 1, 'steel'), (60, 26, 4, 1, 'steel'),
             (68, 2, 1, 6, 'steel'), (13, 2, 1, 6, 'sandstone'), (68, 53, 1, 6, 'steel'), (13, 53, 1, 6, 'sandstone'),
             (24, 13, 1, 3, 'sandstone'), (33, 12, 3, 2, 'steel'), (58, 13, 1, 3, 'steel'), (50, 45, 3, 2, 'steel'), (26, 46, 1, 3, 'sandstone')],
      props=[('crystal_tall_0', 6, 19), ('crystal_low_1', 14, 23), ('wreck_transport', 17, 34), ('crystal_tall_3', 8, 40),
             ('wreck_engine', 69, 21), ('ruin_steel_corner', 70, 34), ('wreck_helicopter', 61, 42), ('crystal_low_2', 72, 47),
             ('ruin_foundation', 44, 12), ('wreck_barricade', 36, 47), ('crystal_low_0', 58, 31), ('ruin_sandstone_corner', 16, 8)],
      red=[[34, 27], [34, 34]],
      blue=[_gate(48, 15, 'front', -3, 0), _gate(58, 25, 'front', 0, 3), _gate(37, 45, 'front', 3, 0), _gate(23, 33, 'front', 0, -3),
            _gate(40, 7, 'flank', 0, 3), _gate(68, 12, 'flank', -3, 0), _gate(46, 53, 'flank', 0, -3), _gate(12, 40, 'flank', 3, 0),
            _gate(7, 8, 'deep', 3, 0), _gate(74, 8, 'deep', -3, 0), _gate(74, 52, 'deep', -3, 0), _gate(7, 52, 'deep', 3, 0)],
      platforms=[[36, 30], [47, 23], [24, 9], [60, 9], [60, 47], [21, 48], [66, 23]],
      fortresses=[('F0', 'steel', 52, 11, 'W', 'north_field'), ('F1', 'steel', 71, 26, 'W', 'east_ruins'),
                  ('F2', 'sandstone', 30, 45, 'N', 'south_field'), ('F3', 'sandstone', 14, 13, 'E', 'west_ruins')],
      checkpoints={'core': [41, 30], 'north_gap': [38, 21], 'south_gap': [43, 39], 'west_gap': [29, 28], 'east_gap': [52, 31],
                   'north_field': [40, 13], 'south_field': [44, 47], 'west_ruins': [17, 30], 'east_ruins': [64, 29], 'north_road': [28, 6],
                   'south_road': [56, 53], 'west_south': [15, 48]},
      routes={0: ['north_gap', 'core'], 1: ['east_gap', 'core'], 2: ['south_gap', 'core'], 3: ['west_gap', 'core'],
              4: ['north_field', 'north_gap'], 5: ['east_ruins', 'east_gap'], 6: ['south_field', 'south_gap'], 7: ['west_ruins', 'west_gap'],
              8: ['north_road', 'north_field'], 9: ['north_field', 'north_gap'], 10: ['south_road', 'south_field'], 11: ['west_ruins', 'west_gap']},
      player=[39, 30], exits=[[36, 25], [36, 36]],
      garrisons=[(0, 'S', [45, 18]), (2, 'M', [40, 47]), (4, 'F', [42, 10]), (6, 'E', [48, 51]), (8, 'B', [10, 10]), (9, 'K', [72, 10]),
                 (11, 'K', [10, 50])],
      waves=[[(0, 'M'), (3, 'q'), (6, 'E'), (9, 'R')], [(1, 'D'), (4, 'F'), (8, 'C'), (11, 'L')], [(2, 'X'), (5, 'U'), (7, 'T'), (10, 'Q')],
             [(0, 'J'), (4, 'M'), (9, 'F'), (11, 'R')], [(1, 'V'), (3, 'G'), (6, 'Q'), (10, 'H')], [(2, 'U'), (5, 'T'), (8, 'J'), (11, 'F')],
             [(3, 'eyjafjalla'), (6, 'angelina'), (9, 'G'), (10, 'M')]],
      interludes=[(2, 7, 'T'), (3, 0, 'J'), (6, 10, 'M')],
      decor=[(20, 14, 0), (21, 14, 0), (8, 34, 1), (40, 16, 0), (30, 52, 1), (52, 48, 0), (24, 44, 1), (62, 22, 2), (16, 26, 2),
             (4, 4, 4), (77, 4, 5), (77, 56, 5), (4, 56, 4), (42, 26, 3), (64, 46, 7), (48, 8, 6)]),
 # Route Boss arena (map only): two open plazas (west 6-leaf red gate, east 6-leaf blue gate) joined by a zig-zag avenue;
 # three dense alley districts interlock along it (north-west, centre, south-east), with the crystal belt to the north-east
 # and the three-trench fortress line to the south-west. red_columns / a blue gate's columns widen that door group.
 # Sand/debris lanes at (40..41,22..24) and (21,34..35) are open ground, with no buried steel/deck wall.
 dict(id='boss', title='巴别塔的恶灵', number=12, kind='Boss场地（博士关底，七波见chapter5_boss.tres）', base='sand',
      theme='西侧大红门广场与东侧大蓝门广场两片开阔地由折线中央大道相连；北巷、中巷、南巷三片密集巷战区沿大道错位咬合，'
            '东北源石晶簇带与西南三道战壕的堡垒区分列两翼。',
      zones=[(1, 12, 13, 26, 'stone'), (58, 13, 13, 24, 'steel_floor'), (13, 22, 18, 4, 'road'), (31, 22, 4, 8, 'road'),
             (31, 26, 16, 4, 'road'), (43, 21, 4, 9, 'road'), (43, 21, 16, 4, 'road'), (13, 11, 21, 3, 'road'), (24, 1, 3, 13, 'road'),
             (44, 30, 3, 18, 'road'), (40, 39, 18, 3, 'road')],
      walls=[(1, 11, 7, 1, 'sandstone'), (1, 38, 7, 1, 'sandstone'), (10, 2, 1, 5, 'sandstone'), (10, 43, 1, 5, 'sandstone'),
             (12, 19, 1, 2, 'sandstone'), (12, 29, 1, 2, 'sandstone'),
             (15, 1, 4, 3, 'sandstone'), (21, 1, 3, 2, 'sandstone'), (15, 6, 3, 3, 'sandstone'), (20, 4, 4, 3, 'sandstone'),
             (20, 9, 4, 2, 'sandstone'), (27, 1, 3, 3, 'sandstone'), (32, 1, 2, 5, 'sandstone'), (27, 6, 4, 3, 'sandstone'),
             (32, 8, 2, 3, 'sandstone'), (29, 9, 2, 2, 'sandstone'),
             (15, 15, 3, 4, 'sandstone'), (20, 14, 3, 3, 'sandstone'), (20, 18, 4, 3, 'sandstone'), (25, 15, 3, 4, 'sandstone'),
             (29, 14, 4, 3, 'sandstone'), (29, 18, 4, 3, 'sandstone'),
             (35, 16, 3, 3, 'steel'), (39, 16, 3, 2, 'sandstone'), (43, 16, 3, 3, 'steel'), (47, 16, 3, 4, 'sandstone'),
             (35, 22, 3, 3, 'steel'), (37, 19, 2, 1, 'deck'), (23, 27, 3, 3, 'sandstone'),
             (27, 27, 3, 3, 'steel'), (23, 32, 3, 2, 'sandstone'), (27, 31, 3, 3, 'sandstone'), (20, 28, 2, 3, 'sandstone'),
             (20, 32, 2, 2, 'steel'), (48, 26, 3, 3, 'steel'), (53, 27, 3, 3, 'sandstone'),
             (42, 32, 2, 3, 'steel'), (41, 36, 3, 2, 'steel'), (47, 31, 3, 3, 'steel'), (51, 30, 4, 3, 'steel'), (47, 35, 4, 3, 'steel'),
             (53, 34, 3, 4, 'steel'), (41, 43, 2, 4, 'steel'), (55, 43, 2, 4, 'steel'), (47, 47, 3, 1, 'steel'),
             (16, 37, 6, 1, 'deck'), (25, 37, 9, 1, 'deck'), (15, 41, 6, 1, 'deck'), (24, 41, 7, 1, 'deck'), (18, 45, 6, 1, 'deck'),
             (31, 45, 6, 1, 'deck'), (37, 37, 1, 3, 'deck'),
             (59, 15, 1, 4, 'steel'), (59, 32, 1, 4, 'steel'), (68, 14, 2, 1, 'steel'), (68, 36, 2, 1, 'steel'),
             (60, 40, 3, 2, 'sandstone'), (65, 43, 3, 3, 'sandstone'), (61, 46, 2, 2, 'sandstone')],
      props=(ridge_v(35, 1, 9, 0) + ridge_h(38, 44, 3, 1) + ridge_v(40, 6, 11, 2) + ridge_h(48, 56, 3, 3) + ridge_v(52, 7, 11, 1)
             + ridge_h(43, 46, 12, 0) + [('crystal_tall_2', 58, 3), ('crystal_low_1', 60, 9), ('crystal_tall_0', 67, 8),
                                        ('crystal_low_3', 67, 2), ('crystal_tall_3', 55, 9), ('crystal_low_0', 45, 6)]),
      red=[[5, 5], [5, 44], [5, 25]], red_columns={2: 7},
      blue=[_gate(25, 6, 'front', 0, 3), _gate(46, 9, 'flank', 3, 0), _gate(38, 32, 'front', 0, -3),
            _gate(27, 47, 'flank', 0, -3), _gate(51, 45, 'flank', 0, -3), _gate(64, 5, 'deep', 0, 3),
            dict(_gate(66, 25, 'deep', -4, 0), columns=7)],
      platforms=[[11, 15], [11, 33], [17, 26], [39, 36], [50, 21], [61, 20]],
      fortresses=[('F0', 'sandstone', 28, 38, 'W', 'trench_mid'), ('F1', 'steel', 33, 42, 'N', 'trench_east')],
      checkpoints={'west_plaza': [10, 25], 'avenue_west': [20, 23], 'avenue_mid': [38, 27], 'avenue_east': [52, 22],
                   'north_lane': [20, 12], 'crystal_pass': [42, 15], 'trench_mid': [23, 39], 'trench_east': [39, 43],
                   'south_lane': [45, 40], 'east_plaza': [62, 25], 'northeast_gap': [62, 12], 'southeast_gap': [62, 38]},
      routes={0: ['north_lane', 'avenue_west'], 1: ['crystal_pass', 'north_lane'], 2: ['avenue_mid', 'avenue_west'],
              3: ['trench_east', 'trench_mid'], 4: ['south_lane', 'avenue_mid'], 5: ['northeast_gap', 'crystal_pass'],
              6: ['east_plaza', 'avenue_east', 'avenue_mid']},
      player=[10, 25], exits=[[3, 14], [3, 36]],
      garrisons=[], waves=[], interludes=[],
      decor=[(12, 5, 0), (13, 6, 0), (12, 44, 1), (66, 46, 1), (64, 40, 0), (3, 20, 4), (3, 30, 4), (69, 20, 5), (69, 30, 5),
             (33, 24, 3), (50, 23, 3), (38, 12, 7), (55, 13, 7), (30, 44, 2), (20, 43, 2), (45, 33, 6)]),
]

# Wave trim: each map dropped its lightest middle wave(s) holding no interlude, commander (K) or Boss group;
# seven-wave maps lost two, the rest one (extreme_2 keeps six: its other middle waves are all taken).
# Indices are 0-based authored waves; the saved encounter resources were trimmed the same way.
WAVE_TRIM = {'normal_1': [1], 'normal_2': [1], 'normal_3': [1], 'normal_4': [2], 'hard_1': [2], 'hard_2': [3], 'hard_3': [1], 'hard_4': [2], 'extreme_1': [1, 4], 'extreme_2': [5], 'extreme_3': [1, 4]}
for _design in DATA:
    _removed = WAVE_TRIM.get(_design['id'], [])
    _design['waves'] = [wave for index, wave in enumerate(_design['waves']) if index not in _removed]
    _design['interludes'] = [(wave - sum(1 for r in _removed if r < wave), gate, code) for wave, gate, code in _design['interludes']]


# Roster shrink (post-trim indices): S/B/F/U leave every garrison and wave, except that an F slot carrying an
# artillery-rush interlude becomes Q in place; two front gates keep a P garrison where the removed phalanx stood,
# normal_4 drops its second P, and each double-Boss wave sends one Boss a wave earlier through the same gate.
# The saved encounter resources were shrunk the same way.
SHRINK_GARRISON_TO_P = {'hard_2': 0, 'hard_4': 0}
SHRINK_GARRISON_DROP = {'normal_4': [4]}
SHRINK_BOSS_MOVES = {'extreme_1': ('chen', 3, 2), 'extreme_2': ('texas', 4, 3), 'extreme_3': ('eyjafjalla', 4, 3)}
for _design in DATA:
    _id = _design['id']
    _rush = {(wave, gate) for wave, gate, code in _design['interludes'] if code == 'F'}
    _design['interludes'] = [(wave, gate, 'Q' if code == 'F' else code) for wave, gate, code in _design['interludes']]
    _garrisons = []
    for _gi, _code, _hold in _design['garrisons']:
        if _code in REMOVED_CODES and SHRINK_GARRISON_TO_P.get(_id) == _gi:
            _code = 'P'
        if _code in REMOVED_CODES or _gi in SHRINK_GARRISON_DROP.get(_id, []):
            continue
        _garrisons.append((_gi, _code, _hold))
    _design['garrisons'] = _garrisons
    _waves = []
    for _wi, _wave in enumerate(_design['waves']):
        _waves.append([(gi, 'Q' if code == 'F' and (_wi, gi) in _rush else code) for gi, code in _wave
                       if code not in REMOVED_CODES or (code == 'F' and (_wi, gi) in _rush)])
    if _id in SHRINK_BOSS_MOVES:
        _boss, _src, _dst = SHRINK_BOSS_MOVES[_id]
        _slot = next(slot for slot in _waves[_src] if slot[1] == _boss)
        _waves[_src].remove(_slot)
        _waves[_dst].append(_slot)
    _design['waves'] = _waves


# Checkpoint pass: every combat map gained 2-4 checkpoints (authored coordinates, settled with the rest after scaling)
# on flank lanes, belts and the front line, and its gates were re-routed through them: front gates push to the front
# line, flank and deep gates swing through a flank or belt checkpoint before they hold, so fewer gates share one lane.
# Only normal_1 and normal_3 were re-baked; the other saved scenes and encounters received the same markers and routes.
EXTRA_CHECKPOINTS = {
    'normal_1': {'west_road': [18, 21], 'center_road': [36, 21], 'north_field': [38, 10], 'south_field': [38, 33]},
    'normal_2': {'west_lane': [14, 21], 'east_lane': [42, 21], 'west_south': [8, 33]},
    'normal_3': {'north_west': [22, 12], 'south_west': [22, 27], 'ne_ruins': [52, 12], 'se_ruins': [52, 27]},
    'normal_4': {'south_road': [20, 27], 'center_north': [27, 7]},
    'hard_1': {'west_north': [15, 15], 'west_south': [15, 32], 'north_field': [34, 16]},
    'hard_2': {'front_north': [11, 15], 'front_south': [11, 29], 'north_belt': [48, 9]},
    'hard_3': {'front_north': [12, 14], 'front_south': [12, 32], 'north_mid': [48, 9], 'south_mid': [48, 37]},
    'hard_4': {'field_north': [11, 16], 'field_south': [11, 34], 'l3_north': [56, 5], 'l3_south': [56, 42]},
    'extreme_1': {'front_center': [16, 28], 'core_west': [29, 27], 'north_belt': [35, 11], 'south_belt': [35, 44]},
    'extreme_2': {'bay2_north': [37, 8], 'stage3_north': [59, 8], 'stage4_south': [81, 23]},
    'extreme_3': {'nw_quarter': [23, 16], 'ne_quarter': [56, 20], 'se_quarter': [59, 40], 'sw_quarter': [23, 40]},
}
ROUTES = {
    'normal_1': {0: ['southwest_front', 'west_road'], 1: ['northwest_front', 'west_road'], 2: ['center_south', 'wreck_outer', 'southwest_front'],
                 3: ['center_north', 'crystal_gap', 'northwest_front'], 4: ['south_field', 'center_south', 'southwest_front'],
                 5: ['north_field', 'center_north', 'northwest_front'], 6: ['east_front', 'center_road', 'west_road']},
    'normal_2': {0: ['west_street', 'west_south'], 1: ['south_yard', 'west_south', 'west_street'], 2: ['mid_south', 'mid_street'],
                 3: ['north_yard', 'mid_north', 'west_lane'], 4: ['east_street', 'east_lane'],
                 5: ['cargo_apron', 'east_street', 'east_north'], 6: ['east_lane', 'east_street', 'east_north']},
    'normal_3': {0: ['north_west', 'west_facility'], 1: ['south_west', 'west_south'], 2: ['north_lane', 'north_west', 'west_facility'],
                 3: ['south_lane', 'south_west', 'west_south'], 4: ['ne_ruins', 'north_lane', 'center'], 5: ['se_ruins', 'south_lane', 'center']},
    'normal_4': {0: ['west_back', 'west_main'], 1: ['south_road', 'west_main'], 2: ['bend_south', 'south_road', 'west_main'],
                 3: ['mid_north', 'center_north', 'west_back'], 4: ['mid_node', 'bend_south', 'south_road'],
                 5: ['east_bay', 'bend_north', 'mid_north'], 6: ['evac', 'bend_north', 'mid_east']},
    'hard_1': {0: ['west_south', 'west_mid'], 1: ['west_north', 'west_mid'], 2: ['north_gap', 'west_north', 'west_mid'],
               3: ['north_field', 'center_west', 'west_north'], 4: ['south_gap', 'west_south', 'west_mid'],
               5: ['south_zone', 'south_gap', 'west_south'], 6: ['center_east', 'center_gap', 'center_west'], 7: ['ne_gap', 'north_zone', 'center_west']},
    'hard_2': {0: ['west_north', 'front_north'], 1: ['west_south', 'front_south'], 2: ['band_west', 'front_north'], 3: ['band_west', 'front_south'],
               4: ['band_center', 'south_ring', 'west_south'], 5: ['north_belt', 'north_ring', 'west_north'],
               6: ['band_center', 'band_west', 'front_south'], 7: ['north_ring', 'west_north', 'front_north'], 8: ['east_rear', 'band_east', 'band_west']},
    'hard_3': {0: ['front_north', 'west_mid'], 1: ['front_south', 'west_mid'], 2: ['nw_island', 'front_north'], 3: ['sw_island', 'front_south'],
               4: ['center', 'nw_island', 'west_mid'], 5: ['center', 'sw_island', 'west_mid'],
               6: ['north_mid', 'north_arc', 'front_north'], 7: ['south_mid', 'south_arc', 'front_south']},
    'hard_4': {0: ['l1_north', 'field_north', 'west_field'], 1: ['l1_gap', 'west_field'], 2: ['l1_south', 'field_south', 'west_field'],
               3: ['l2_north', 'l1_north', 'field_north'], 4: ['l2_gap', 'trench1', 'l1_gap'], 5: ['l2_south', 'l1_south', 'field_south'],
               6: ['l3_north', 'l2_north', 'trench1'], 7: ['l3_gap', 'trench2', 'l2_gap'], 8: ['l3_south', 'l2_south', 'trench1']},
    'extreme_1': {0: ['west_south', 'front_center'], 1: ['west_north', 'front_center'], 2: ['midwest_south', 'core_west', 'west_south'],
                  3: ['midwest_north', 'core_west', 'west_north'], 4: ['south_belt', 'midwest_south', 'west_south'],
                  5: ['north_belt', 'midwest_north', 'west_north'], 6: ['east_south', 'center_south', 'midwest_south'],
                  7: ['east_north', 'center_north', 'midwest_north'], 8: ['south_road', 'south_belt', 'west_south'],
                  9: ['north_road', 'north_belt', 'west_north']},
    'extreme_2': {0: ['bay1_north', 'bay1', 'start_field'], 1: ['bay1_south', 'bay1', 'start_field'], 2: ['bay2_north', 's2_main', 'bay1'],
                  3: ['bay2', 's2_main', 'bay1'], 4: ['s3_main', 'bay2', 's2_main'], 5: ['bay2', 's2_main', 'start_field'],
                  6: ['stage3_north', 'bay3', 's3_main'], 7: ['s4_main', 'stage3_north', 'bay2_north'], 8: ['stage4_south', 'bay4', 'bay3'],
                  9: ['east_end', 's4_main', 'bay3']},
    'extreme_3': {0: ['north_field', 'north_gap', 'core'], 1: ['ne_quarter', 'east_gap', 'core'], 2: ['south_field', 'south_gap', 'core'],
                  3: ['sw_quarter', 'west_gap', 'core'], 4: ['north_road', 'nw_quarter', 'west_gap'], 5: ['ne_quarter', 'east_ruins', 'east_gap'],
                  6: ['south_field', 'se_quarter', 'east_gap'], 7: ['west_south', 'west_ruins', 'west_gap'],
                  8: ['north_road', 'north_field', 'north_gap'], 9: ['ne_quarter', 'north_field', 'north_gap'],
                  10: ['south_road', 'se_quarter', 'south_gap'], 11: ['west_south', 'sw_quarter', 'south_gap']},
}
for _design in DATA:
    _design['checkpoints'] = dict(_design['checkpoints'], **EXTRA_CHECKPOINTS.get(_design['id'], {}))
    _design['routes'] = ROUTES.get(_design['id'], _design['routes'])


for _design in DATA:
    _design['size'] = list(TABLE[_design['id']]['size'])
    _design['tier'] = _design['id'].split('_')[0]


# Shrink pass (chapter5_map_scaling.py): DATA above keeps the authored full-size coordinates; the maps that
# are validated, exported and baked are the scaled ones, plus platform cover added after the points settle.
import chapter5_map_scaling as _scaling
AUTHORED = DATA
DATA = []
for _design in AUTHORED:
    _scaled = _scaling.scale_design(_design, _scaling.SCALE.get(_design['id'], 1.0))
    TABLE[_design['id']] = dict(TABLE[_design['id']], size=tuple(_scaled['size']), authored_size=TABLE[_design['id']]['size'])
    DATA.append(_scaled)


def rects(items):
    return {(cx, cy) for x0, y0, w, h, *_ in items for cy in range(y0, y0 + h) for cx in range(x0, x0 + w)}


def geometry(d):
    """Return (walkable, solid_walls, prop_solids, platform_cells, fortress_cells) as cell sets."""
    width, height = d['size']
    every = {(x, y) for x in range(width) for y in range(height)}
    rim = {(x, y) for x, y in every if x in (0, width - 1) or y in (0, height - 1)}
    if 'floors' in d:
        walls = every - rects(d['floors'])
    else:
        walls = set()
    walls |= rim | rects(d['walls'])
    props = set()
    for name, x, y in d['props']:
        fw, fh = PROPS[name]
        props |= {(x + dx, y + dy) for dx in range(fw) for dy in range(fh)}
    platforms = {(x + dx, y + dy) for x, y in d['platforms'] for dx in (0, 1) for dy in (0, 1)}
    forts = set()
    for _, _, x, y, _, _ in d['fortresses']:
        forts |= {(x + dx, y + dy) for dx in range(4) for dy in range(3)}
    walkable = every - walls - props - platforms - forts
    return walkable, walls, props, platforms, forts


for _design in DATA:
    _scaling.settle_points(_design, geometry)
    _scaling.add_platform_cover(_design, geometry)


# Blue gate trim: captured blue gates pay the room's outpost coins, so floor 5's 6-12 gates paid far more than
# floor 4's 4-6. Every floor-5 battle map now keeps at most six initial blue gates. A removed gate keeps its index
# (BlueN names stay stable, leaving gaps) and is marked removed; its wave slots move to the listed kept gate
# (after that gate's own slots, seeds unchanged) and its garrison guards the listed kept gate. The saved scenes,
# route networks and encounters were edited the same way; wave rosters and totals are unchanged.
GATE_TRIM = {
    'normal_1': dict(remove=[1]),
    'normal_2': dict(remove=[5], moves={(2, 5): 4}),
    'normal_4': dict(remove=[4], moves={(0, 4): 3}),
    'hard_1': dict(remove=[0, 7], moves={(0, 0): 4, (3, 7): 6}, garrisons={0: 4}),
    'hard_2': dict(remove=[3, 4, 5], moves={(0, 3): 2, (1, 4): 2, (0, 5): 6, (2, 5): 6, (4, 5): 6}),
    'hard_3': dict(remove=[3, 5], moves={(2, 3): 1, (3, 5): 4}),
    'hard_4': dict(remove=[1, 3, 5], moves={(1, 1): 4, (3, 3): 0, (4, 5): 4}, garrisons={5: 4}),
    'extreme_1': dict(remove=[1, 2, 5, 6], moves={(0, 2): 4, (3, 2): 4, (2, 5): 3, (4, 5): 7}),
    'extreme_2': dict(remove=[2, 4, 6, 7], moves={(0, 2): 0, (3, 2): 0, (0, 6): 5, (4, 6): 9, (1, 7): 9}, garrisons={2: 0, 4: 3}),
    'extreme_3': dict(remove=[1, 2, 3, 4, 5, 7], moves={(1, 2): 6, (0, 3): 8, (3, 3): 11, (2, 4): 0, (3, 5): 9, (1, 7): 11},
                      garrisons={2: 6}),
}
for _design in DATA:
    _trim = GATE_TRIM.get(_design['id'])
    if not _trim:
        continue
    _gone = set(_trim['remove'])
    _moves = _trim.get('moves', {})
    _garrison_moves = _trim.get('garrisons', {})
    for _gi in _gone:
        _design['blue'][_gi] = dict(_design['blue'][_gi], removed=True)
    _slot_map = {}
    _waves = []
    for _wi, _wave in enumerate(_design['waves']):
        _stay = [(gi, code) for gi, code in _wave if gi not in _gone]
        _moved = [(_moves[(_wi, gi)], code, gi) for gi, code in _wave if gi in _gone]
        for _target, _code, _source in _moved:
            _slot_map[(_wi, _source, _code)] = _target
        _waves.append(_stay + [(target, code) for target, code, _ in _moved])
    assert set(_moves) == {(wi, source) for wi, source, _ in _slot_map}, _design['id']
    _design['waves'] = _waves
    assert all(gi not in _gone or gi in _garrison_moves for gi, _, _ in _design['garrisons']), _design['id']
    _design['garrisons'] = [(_garrison_moves.get(gi, gi), code, hold) for gi, code, hold in _design['garrisons']]
    _design['interludes'] = [(wave, _slot_map.get((wave, gate, code), gate), code) for wave, gate, code in _design['interludes']]
    _design['routes'] = {key: value for key, value in _design['routes'].items() if key not in _gone}
    TABLE[_design['id']]['blue'] = len(_design['blue']) - len(_gone)


# Substitute selected ordinary Rhodes squads after wave and gate trimming. Keep their gates and headcount.
SPECIALIST_SLOTS = {
    'normal_1': [(1, 6, 'p')],
    'normal_2': [(0, 4, 'Y')],
    'normal_3': [(3, 4, 'p')],
    'normal_4': [(1, 5, 'm')],
    'hard_1': [(3, 1, 'h')],
    'hard_2': [(3, 6, 'Y')],
    'hard_3': [(3, 7, 'd')],
    'extreme_1': [(0, 7, 'd')],
    'extreme_2': [(0, 9, 'm'), (4, 9, 'h')],
}
for _design in DATA:
    for _wave_index, _gate, _code in SPECIALIST_SLOTS.get(_design['id'], []):
        _wave = _design['waves'][_wave_index]
        _wave[_wave.index((_gate, 'R'))] = (_gate, _code)


def active_blue(d):
    """(index, gate) pairs of the initial blue gates still on the map (trimmed gates keep their index)."""
    return [(index, g) for index, g in enumerate(d['blue']) if not g.get('removed')]


def flood(cells, start):
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for p in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if p in cells and p not in seen:
                seen.add(p)
                queue.append(p)
    return seen


def bfs_path(cells, start, goal):
    prev = {start: None}
    queue = deque([start])
    while queue:
        cur = queue.popleft()
        if cur == goal:
            break
        x, y = cur
        for p in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if p in cells and p not in prev:
                prev[p] = cur
                queue.append(p)
    if goal not in prev:
        return []
    path = [goal]
    while prev[path[-1]] is not None:
        path.append(prev[path[-1]])
    return path[::-1]


def clear(cells, point, radius):
    return all((point[0] + dx, point[1] + dy) in cells for dx in range(-radius, radius + 1) for dy in range(-radius, radius + 1))


def visible(walls, a, b):
    steps = max(1, math.ceil(math.dist(a, b) * 3))
    for i in range(1, steps):
        t = i / steps
        cell = (math.floor(a[0] + .5 + (b[0] - a[0]) * t), math.floor(a[1] + .5 + (b[1] - a[1]) * t))
        if cell in walls:
            return False
    return True


def open_ratio(walkable):
    """Share of walkable cells outside 1-2 cell alleys and wall-hugging belts (3x3 clearance)."""
    wide = [p for p in walkable if clear(walkable, p, 1)]
    return 100.0 * len(wide) / max(1, len(walkable))


def wide_door_clear(walkable, cell, columns):
    """A door group draws `columns` 16px leaves centred on its cell; the whole leaf row and a row each side stay open."""
    reach = columns // 2
    return all((cell[0] + dx, cell[1] + dy) in walkable for dx in range(-reach, reach + 1) for dy in range(-1, 2))


def box_clear(walkable, point, size):
    """Some size x size fully walkable square contains point (vehicle body check)."""
    for ox in range(size):
        for oy in range(size):
            if all((point[0] - ox + dx, point[1] - oy + dy) in walkable for dx in range(size) for dy in range(size)):
                return True
    return False


_WIDE_CACHE = {}


def wide_cells(walkable, width):
    """Cells covered by some width x width fully walkable square (a body of that width fits)."""
    key = (id(walkable), width)
    if key not in _WIDE_CACHE:
        cells = set()
        for x, y in walkable:
            if all((x + dx, y + dy) in walkable for dx in range(width) for dy in range(width)):
                cells |= {(x + dx, y + dy) for dx in range(width) for dy in range(width)}
        _WIDE_CACHE[key] = cells
    return _WIDE_CACHE[key]


def width_ok(walkable, start, goal, width):
    """A route of at least `width` cells exists between the two points."""
    wide = wide_cells(walkable, width)
    near = lambda p: min((c for c in wide if abs(c[0] - p[0]) <= 2 and abs(c[1] - p[1]) <= 2), key=lambda c: math.dist(c, p), default=None)
    a, b = near(start), near(goal)
    return a is not None and b is not None and bool(bfs_path(wide, a, b))


FORTRESS_RANGE_PX = 160.0 ## chapter5_fortress_*.tres fire_range; fire is 360 deg, blocked only by walls/fortifications/wrecks.
WRECK_PX = (48.0, 32.0) ## chapter5_fortress_*.tres wreck_footprint.
SORTIE_RADIUS_PX = 12.0 + 8.0 ## DestructibleWreck: 12px clearance + largest ground sortie body (conservative 8px).


def fortress_wreck_rect(x, y):
    """World-pixel rect of the wreck a fortress at cell (x, y) leaves (chapter5_fortress.gd: centre + 0.1 * 48px down)."""
    cx, cy = (x + 2) * 16.0, (y + 1.5) * 16.0 + 48.0 * 0.1
    return (cx - WRECK_PX[0] / 2, cy - WRECK_PX[1] / 2, cx + WRECK_PX[0] / 2, cy + WRECK_PX[1] / 2)


def spawn_protection_zones(d):
    """Mirror DestructibleWreck.overlaps_spawn_protection: (label, point px, radius px, owner fortress id or None)."""
    zones = []
    for index, g in active_blue(d):
        zones.append(('Blue%d spawn' % index, ((g['cell'][0] + g['offset'][0]) * 16 + 8, (g['cell'][1] + g['offset'][1]) * 16 + 8), 20.0, None))
    for index, r in enumerate(d['red']):
        zones.append(('Red%d spawn' % index, ((r[0] + 1) * 16 + 8, r[1] * 16 + 8), 20.0, None)) ## Red doors spawn 16px to the right.
    for fid, _, x, y, facing, _ in d['fortresses']:
        vec = {'W': (-1, 0), 'E': (1, 0), 'N': (0, -1), 'S': (0, 1)}[facing]
        zones.append(('%s sortie exit' % fid, ((x + 2) * 16 + vec[0] * 56, (y + 1.5) * 16 + vec[1] * 56), SORTIE_RADIUS_PX, fid))
    return zones


FORTRESS_HALF_PX = (32.0, 24.0) ## chapter5_fortress_*.tres footprint 64x48 / 2.


def fortress_muzzle(center, point):
    """chapter5_fortress.gd _muzzle_for: the rectangle edge toward the target plus up to 2px clearance."""
    dx, dy = point[0] - center[0], point[1] - center[1]
    length = math.hypot(dx, dy)
    if length < 1e-6:
        return center
    ux, uy = dx / length, dy / length
    edge = min(FORTRESS_HALF_PX[0] / abs(ux) if abs(ux) > 1e-5 else math.inf, FORTRESS_HALF_PX[1] / abs(uy) if abs(uy) > 1e-5 else math.inf)
    clearance = min(2.0, max(0.0, length - edge) * 0.5)
    return (center[0] + ux * (edge + clearance), center[1] + uy * (edge + clearance))


def segment_clear_px(blockers, a, b):
    """Pixel segment free of blocking cells (sampled every 2px, like a thin World-layer ray)."""
    steps = max(1, math.ceil(math.dist(a, b) / 2.0))
    for i in range(steps + 1):
        t = i / steps
        if (math.floor((a[0] + (b[0] - a[0]) * t) / 16), math.floor((a[1] + (b[1] - a[1]) * t) / 16)) in blockers:
            return False
    return True


def fortress_fire(blockers, reach, x, y):
    """Mirror chapter5_fortress.gd _can_fire_at in 360 deg: range is measured from the edge muzzle (not the centre),
    and both centre->muzzle and muzzle->target must be clear. Returns (cells in range, cells under fire)."""
    center = ((x + 2) * 16.0, (y + 1.5) * 16.0)
    in_range, fire = [], set()
    for p in reach:
        aim = (p[0] * 16 + 8.0, p[1] * 16 + 8.0)
        muzzle = fortress_muzzle(center, aim)
        if math.dist(muzzle, aim) > FORTRESS_RANGE_PX:
            continue
        in_range.append(p)
        if segment_clear_px(blockers, center, muzzle) and segment_clear_px(blockers, muzzle, aim):
            fire.add(p)
    return in_range, fire


def rect_circle_gap(rect, point):
    nx = min(max(point[0], rect[0]), rect[2])
    ny = min(max(point[1], rect[1]), rect[3])
    return math.dist((nx, ny), point)


def rect_circle_hit(rect, point, radius):
    return rect_circle_gap(rect, point) <= radius


def validate(d, report):
    _WIDE_CACHE.clear() ## id() of a freed set can be reused by the next map.
    failures = []
    warnings = [] ## Reported, not fatal (e.g. already-baked P4 maps under the later 360 deg fortress rule).
    walkable, walls, props, platforms, forts = geometry(d)
    blocking = walls | props | platforms | forts
    table = TABLE[d['id']]
    name = d['id']
    if tuple(d['size']) != table['size']:
        failures.append('size')
    for key, count in (('blue', table['blue']), ('red', table['red']), ('platforms', table['platforms'])):
        present = len(active_blue(d)) if key == 'blue' else len(d[key])
        if present != count:
            failures.append('%s count %d != %d' % (key, present, count))
    if len(active_blue(d)) > 6 and d['id'] != 'boss':
        failures.append('more than six initial blue gates')
    for wave in d['waves']:
        if any(d['blue'][gi].get('removed') for gi, _ in wave):
            failures.append('a wave slot uses a removed blue gate')
    if any(d['blue'][gi].get('removed') for gi, _, _ in d['garrisons']):
        failures.append('a garrison guards a removed blue gate')
    if sum(1 for f in d['fortresses'] if f[1] == 'steel') != table['steel'] or sum(1 for f in d['fortresses'] if f[1] == 'sandstone') != table['sand']:
        failures.append('fortress counts')
    if len(d['waves']) != table['waves']:
        failures.append('wave count')
    actors = sum(SIZES[c] for wave in d['waves'] for _, c in wave)
    garrison = sum(SIZES[c] for _, c, _ in d['garrisons'])
    if actors != table['actors']:
        failures.append('wave actors %d != %d' % (actors, table['actors']))
    if garrison != table['garrison']:
        failures.append('garrison actors %d != %d' % (garrison, table['garrison']))
    commanders = sum(1 for wave in d['waves'] for _, c in wave if c == 'K') + sum(1 for _, c, _ in d['garrisons'] if c == 'K')
    if commanders != COMMANDERS[d['tier']]:
        failures.append('commanders %d != %d' % (commanders, COMMANDERS[d['tier']]))
    player = tuple(d['player'])
    if player not in walkable:
        failures.append('player blocked')
    reach = flood(walkable, player) if player in walkable else set()
    if reach != walkable:
        failures.append('disconnected walkable cells: %d' % len(walkable - reach))
    critical = {'player': player}
    for index, g in active_blue(d):
        critical['B%d' % index] = tuple(g['cell'])
        spawn = (g['cell'][0] + g['offset'][0], g['cell'][1] + g['offset'][1])
        critical['B%d_spawn' % index] = spawn
        if not clear(walkable, tuple(g['cell']), 1):
            failures.append('B%d gate 3x3 blocked' % index)
        if not 0 < math.dist((0, 0), g['offset']) <= 4:
            failures.append('B%d spawn offset' % index)
        vehicle = any(c in VEHICLES for wave in d['waves'] for gi, c in wave if gi == index)
        if not clear(walkable, spawn, 1):
            failures.append('B%d spawn 3x3 blocked' % index)
        if vehicle and not box_clear(walkable, spawn, 4):
            failures.append('B%d vehicle spawn lacks a 4x4 body clearance' % index)
        if not wide_door_clear(walkable, g['cell'], g.get('columns', 3)):
            failures.append('B%d wide door row blocked' % index)
    for index, r in enumerate(d['red']):
        critical['R%d' % index] = tuple(r)
        if not clear(walkable, tuple(r), 1):
            failures.append('R%d 3x3 blocked' % index)
        if not wide_door_clear(walkable, r, d.get('red_columns', {}).get(index, 3)):
            failures.append('R%d wide door row blocked' % index)
    for key, point in d['checkpoints'].items():
        critical['cp_' + key] = tuple(point)
    for index, point in enumerate(d['exits']):
        critical['aux%d' % index] = tuple(point)
    for gi, code, hold in d['garrisons']:
        critical['hold_B%d' % gi] = tuple(hold)
    for key, point in critical.items():
        if point not in walkable:
            failures.append('%s %s not walkable' % (key, point))
    # Fortress: door/sortie point open, 360 deg fire limited only by walls/props (no safe rear side any more),
    # a covered approach inside its range, and its future wreck footprint clear of every spawn-protection zone.
    fort_notes = {}
    zones = spawn_protection_zones(d)
    for fid, kind, x, y, facing, guard in d['fortresses']:
        center = (x + 2, y + 1.5)
        vec = {'W': (-1, 0), 'E': (1, 0), 'N': (0, -1), 'S': (0, 1)}[facing]
        door = (math.floor(center[0] + vec[0] * 3.5), math.floor(center[1] + vec[1] * 3.5))
        if not clear(walkable, door, 1):
            failures.append('%s sortie door %s blocked' % (fid, door))
        if guard not in d['checkpoints']:
            failures.append('%s guard checkpoint missing' % fid)
        own = {(x + dx, y + dy) for dx in range(4) for dy in range(3)}
        blockers = walls | props | (forts - own) ## Walls, props and the other fortresses block; the fortress's own body does not.
        in_range, fire = fortress_fire(blockers, reach, x, y)
        covered = [p for p in in_range if p not in fire]
        if own & (walls | props | platforms):
            failures.append('%s footprint overlaps walls/props/platforms %s' % (fid, sorted(own & (walls | props | platforms))[:4]))
        if not fire:
            failures.append('%s can hit nothing (centre or muzzle blocked)' % fid)
        wreck = fortress_wreck_rect(x, y)
        hits = [z for z in zones if rect_circle_hit(wreck, z[1], z[2])]
        margin = min((rect_circle_gap(wreck, z[1]) - z[2] for z in zones if z[3] != fid), default=999.0)
        fort_notes[fid] = dict(kind=kind, facing=facing, fire_cells_360=len(fire), fire_share=round(100 * len(fire) / len(walkable), 1),
                               covered_cells_in_range=len(covered), door=list(door), guard=guard,
                               wreck_rect_px=[round(v, 1) for v in wreck], wreck_spawn_margin_px=round(margin, 1))
        if len(fire) > 0.3 * len(walkable):
            failures.append('%s 360 deg fire covers more than 30%% of the map' % fid)
        if not covered:
            warnings.append('%s has no wall-covered approach inside its 360 deg range' % fid)
        for z in hits:
            failures.append('%s future wreck overlaps spawn protection %s' % (fid, z[0]))
    # Platforms: limited coverage (no full-map firing line); list covered checkpoints and blind share.
    plat_notes = []
    for x, y in d['platforms']:
        origin = (x + 1, y + 1)
        if not any(p in walkable for p in ((x - 1, y), (x + 2, y), (x, y - 1), (x, y + 2), (x - 1, y + 1), (x + 2, y + 1))):
            failures.append('platform %s unreachable' % [x, y])
        seen = {p for p in walkable if math.dist(origin, (p[0] + .5, p[1] + .5)) * 16 <= 150 and visible(walls | props, origin, p)}
        share = 100 * len(seen) / len(walkable)
        if share > 40:
            failures.append('platform %s covers %.0f%%' % ([x, y], share))
        plat_notes.append(dict(cell=[x, y], coverage_share=round(share, 1), blind_share=round(100 - share, 1),
                               checkpoints=[k for k, v in d['checkpoints'].items() if tuple(v) in seen]))
    # Routes: main (phalanx/group) >= 4 wide, squads >= 2 wide; two distinct approaches per blue gate.
    gate_notes = {}
    for index, g in active_blue(d):
        spawn = (g['cell'][0] + g['offset'][0], g['cell'][1] + g['offset'][1])
        codes =[c for wave in d['waves'] for gi, c in wave if gi == index] + [c for gi, c, _ in d['garrisons'] if gi == index]
        big = any(CATEGORY[c] != 'squad' for c in codes)
        route = d['routes'].get(index, [])
        if big and not 1 <= len(route) <= 3:
            failures.append('B%d needs a 1-3 checkpoint route' % index)
        previous = spawn
        length = 0
        for key in route:
            target = tuple(d['checkpoints'][key])
            path = bfs_path(walkable, previous, target)
            if not path:
                failures.append('B%d route to %s impossible' % (index, key))
                break
            if big and not width_ok(walkable, previous, target, 4):
                failures.append('B%d route segment to %s narrower than 4 cells' % (index, key))
            length += len(path) - 1
            previous = target
        main = bfs_path(walkable, player, tuple(g['cell']))
        alternative = False
        if main:
            middle = main[len(main) // 5: len(main) * 4 // 5]
            swath = {(x + dx, y + dy) for x, y in middle for dx in range(-2, 3) for dy in range(-2, 3)}
            # A front gate on a shrunk map sits close to the start: the swath must not swallow the start itself.
            swath -= {(player[0] + dx, player[1] + dy) for dx in range(-2, 3) for dy in range(-2, 3)}
            swath -= {(g['cell'][0] + dx, g['cell'][1] + dy) for dx in range(-1, 2) for dy in range(-1, 2)}
            alternative = tuple(g['cell']) in flood(walkable - swath, player)
        if not alternative:
            failures.append('B%d lacks a second distinct ground approach' % index)
        gate_notes['Blue%d' % index] = dict(role=g['role'], cell=g['cell'], spawn=list(spawn), spawn_clear_5x5=clear(walkable, spawn, 2),
                                            route=route, route_cells=length, post_route='hold_key' if big else 'squad_doctrine',
                                            second_approach=alternative, player_path_cells=len(main))
    # Not all gates covered from one spot and not collinear.
    gates = [tuple(g['cell']) for _, g in active_blue(d)]
    samples = [p for p in walkable if p[0] % 2 == 0 and p[1] % 2 == 0]
    for p in samples:
        if all(math.dist(p, g) * 16 <= 240 and visible(walls | props, p, g) for g in gates):
            failures.append('one spot %s sees every blue gate' % (p,))
            break
    xs = [g[0] for g in gates]
    ys = [g[1] for g in gates]
    if len(set(xs)) == 1 or len(set(ys)) == 1:
        failures.append('blue gates on one straight line')
    ratio = open_ratio(walkable)
    # Shrunk maps keep fixed-size props, platforms and fortresses, so their open share drops with the cut.
    if abs(ratio - table['open']) > 12 + 25 * (1 - d.get('scale', 1.0)):
        failures.append('open ratio %.1f far from target %d' % (ratio, table['open']))
    report[name] = dict(walkable=len(walkable), open_ratio=round(ratio, 1), open_target=table['open'], wave_actors=actors,
                        garrison_actors=garrison, gates=gate_notes, platforms=plat_notes, fortresses=fort_notes,
                        peak_wave=max((sum(SIZES[c] for _, c in wave) for wave in d['waves']), default=0), warnings=warnings)
    return failures


def validate_interludes(d, report):
    """Floor 5 whitelist rows in battle_interludes.json must match this map's declared candidate slots one to one;
    convoy routes must carry a vehicle (3-cell body) from the gate spawn through every checkpoint to the evac gate."""
    failures = []
    config = json.loads(INTERLUDES.read_text(encoding='utf-8'))
    themes = config.get('chapter5', {}).get('themes', {})
    rows = [r for r in config['candidates'] if r.get('floor') == 5 and r.get('room') == 'c5_' + d['id']]
    walkable = geometry(d)[0]
    notes = []
    for wave, gate, code in d['interludes']:
        match = [r for r in rows if r['wave'] == wave and r['gate'] == 'Blue%d' % gate]
        if len(match) != 1:
            failures.append('interlude W%d B%d has %d whitelist rows' % (wave + 1, gate, len(match)))
            continue
        row = match[0]
        slots = [c for gi, c in d['waves'][wave] if gi == gate]
        theme = INTERLUDE_REPLACEMENT[code]
        if wave < 1 or code not in slots or slots.index(code) != row['slot'] or row['replaces'] != CODES[code] or row['theme'] != theme:
            failures.append('interlude %s does not match the authored slot' % row['id'])
        if theme not in themes or row['template'] != themes[theme]['template'] or row['replaces'] not in themes[theme]['replaces']:
            failures.append('interlude %s template/replaces outside the Floor 5 theme table' % row['id'])
        if row['tiers'] != [d['tier']]:
            failures.append('interlude %s tiers' % row['id'])
        note = dict(id=row['id'], theme=theme, wave=wave + 1, gate=row['gate'], replaces=row['replaces'], template=row['template'])
        if theme == 'elite_supply_convoy':
            g = d['blue'][gate]
            previous = (g['cell'][0] + g['offset'][0], g['cell'][1] + g['offset'][1])
            evac_index = int(str(row.get('evac_gate', 'Blue-1'))[4:])
            if evac_index == gate or not 0 <= evac_index < len(d['blue']) or d['blue'][evac_index].get('removed'):
                failures.append('interlude %s evac gate' % row['id'])
                continue
            e = d['blue'][evac_index]
            length = 0
            for key in row.get('route', []) + ['@evac']:
                target = tuple(d['checkpoints'][key]) if key in d['checkpoints'] else (e['cell'][0] + e['offset'][0], e['cell'][1] + e['offset'][1]) if key == '@evac' else None
                if target is None:
                    failures.append('interlude %s route key %s missing' % (row['id'], key))
                    break
                if not width_ok(walkable, previous, target, 3):
                    failures.append('interlude %s convoy segment to %s lacks a 3-cell vehicle lane' % (row['id'], key))
                length += len(bfs_path(walkable, previous, target))
                previous = target
            note.update(route=row.get('route', []), evac_gate=row.get('evac_gate'), route_cells=length)
        notes.append(note)
    for row in rows:
        if not any(row['wave'] == w and row['gate'] == 'Blue%d' % g for w, g, _ in d['interludes']):
            failures.append('whitelist row %s is not declared by the map' % row['id'])
    report[d['id']]['interludes'] = notes
    return failures


def preview(d):
    from PIL import Image, ImageDraw
    walkable, walls, props, platforms, forts = geometry(d)
    width, height = d['size']
    scale = 14
    image = Image.new('RGB', (width * scale, height * scale), (30, 30, 30))
    draw = ImageDraw.Draw(image)
    for x in range(width):
        for y in range(height):
            colour = (205, 186, 130) if (x, y) in walkable else (90, 80, 70)
            if (x, y) in props:
                colour = (60, 60, 75)
            if (x, y) in platforms:
                colour = (120, 140, 150)
            if (x, y) in forts:
                colour = (150, 60, 50)
            draw.rectangle((x * scale, y * scale, x * scale + scale - 1, y * scale + scale - 1), fill=colour)
    for x, y in d.get('platform_cover', []):
        draw.rectangle((x * scale, y * scale, x * scale + scale - 1, y * scale + scale - 1), fill=(40, 200, 200))
    for i in range(0, max(width, height), 5):
        draw.line((i * scale, 0, i * scale, height * scale), fill=(0, 0, 0))
        draw.line((0, i * scale, width * scale, i * scale), fill=(0, 0, 0))
        draw.text((i * scale + 1, 1), str(i), fill=(255, 255, 255))
        draw.text((1, i * scale + 1), str(i), fill=(255, 255, 255))
    for fid, _, x, y, facing, _ in d['fortresses']:
        vec = {'W': (-1, 0), 'E': (1, 0), 'N': (0, -1), 'S': (0, 1)}[facing]
        door = (math.floor(x + 2 + vec[0] * 3.5), math.floor(y + 1.5 + vec[1] * 3.5))
        draw.rectangle((door[0] * scale, door[1] * scale, door[0] * scale + scale - 1, door[1] * scale + scale - 1), outline=(255, 0, 0))
        draw.text((x * scale + 2, y * scale + 2), fid, fill=(255, 255, 255))
    for index, g in active_blue(d):
        x, y = g['cell']
        draw.rectangle((x * scale - scale, y * scale, x * scale + 2 * scale - 1, y * scale + scale - 1), fill=(60, 110, 230))
        sx, sy = x + g['offset'][0], y + g['offset'][1]
        draw.rectangle((sx * scale, sy * scale, sx * scale + scale - 1, sy * scale + scale - 1), outline=(120, 170, 255))
        draw.text((x * scale, y * scale - 10), 'B%d' % index, fill=(255, 255, 255))
    for x, y in d['red']:
        draw.rectangle((x * scale - scale, y * scale, x * scale + 2 * scale - 1, y * scale + scale - 1), fill=(220, 60, 60))
    for key, (x, y) in d['checkpoints'].items():
        draw.ellipse((x * scale + 2, y * scale + 2, x * scale + 8, y * scale + 8), fill=(250, 230, 70))
    for gi, code, (x, y) in d['garrisons']:
        draw.text((x * scale, y * scale), code, fill=(255, 120, 80))
    x, y = d['player']
    draw.ellipse((x * scale, y * scale, x * scale + 9, y * scale + 9), fill=(80, 250, 120))
    OUT.mkdir(parents=True, exist_ok=True)
    image.save(OUT / ('%s_layout.png' % d['id']))


def export(report):
    payload = []
    registry = []
    for d in DATA:
        registry.append(dict(id='c5_' + d['id'], design_id=d['id'], title='5-NO.%02d · %s' % (d['number'], d['title']), tier=d['tier'],
                             kind=d['kind'], blue_gates=len(active_blue(d)), red_gates=len(d['red']),
                             scene_path='res://scene/chapter5/chapter5_%s.tscn' % d['id'],
                             encounter_path='res://resources/config/chapter5_%s.tres' % d['id'], user_authored_layout=False,
                             layout_source='baked once by _tools/data/bake_chapter5_maps.gd; the saved scene is the geometry source'))
        walkable, walls, props, platforms, forts = geometry(d)
        payload.append(dict(d, scene_path='res://scene/chapter5/chapter5_%s.tscn' % d['id'],
                            encounter_path='res://resources/config/chapter5_%s.tres' % d['id'],
                            room_id='c5_' + d['id'], display_title='5-NO.%02d · %s' % (d['number'], d['title']),
                            wall_cells=sorted([list(p) for p in walls]),
                            wall_materials={'%d,%d' % (x, y): m for x0, y0, w, h, m in d['walls'] for x in range(x0, x0 + w) for y in range(y0, y0 + h)},
                            prop_cells=sorted([list(p) for p in props]),
                            codes=CODES, boss_codes=BOSS_CODES, boss_rosters=BOSS_ROSTERS, sizes=SIZES,
                            interlude_names=INTERLUDE_REPLACEMENT, tactics=report[d['id']]))
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'bake_input.json').write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding='utf-8')
    registry_path = ROOT / 'resources/config/chapter5_rooms.json'
    # Route-only rooms (start, shops, rewards, events) and the route rules are authored in the registry itself; keep them.
    previous = json.loads(registry_path.read_text(encoding='utf-8')) if registry_path.exists() else {}
    designed = {row['id'] for row in registry}
    registry += [row for row in previous.get('rooms', []) if row.get('id') not in designed]
    content = dict(previous, version=1, note='Floor 5 route rooms: four normal + four hard + three extreme maps (52 waves), '
                   'the Boss arena, plus the start, shop, reward and event rooms of the twelve-room route.', rooms=registry)
    registry_path.write_text(json.dumps(content, ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
    return OUT / 'bake_input.json'


def validate_catalog_codes():
    catalog = ROOT / 'resources/config/chapter5_unit_catalog.gd'
    source = catalog.read_text(encoding='utf-8')
    table = re.search(r'^const CODES: Dictionary = (\{[^}]*\})', source, re.MULTILINE)
    if table is None:
        raise SystemExit('DESIGN_FAIL: missing CODES in the runtime unit catalog')
    runtime_codes = json.loads(re.sub(r',\s*}', '}', table[1]))
    if CODES != runtime_codes:
        raise SystemExit('DESIGN_FAIL: design-tool code table differs from the runtime unit catalog')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--preview', action='store_true')
    parser.add_argument('--export', action='store_true')
    args = parser.parse_args()
    validate_catalog_codes()
    report = {}
    total = 0
    for d in DATA:
        failures = validate(d, report)
        failures += validate_interludes(d, report)
        if args.preview:
            preview(d)
        for failure in failures:
            print('DESIGN_FAIL', d['id'], failure)
        for warning in report[d['id']]['warnings']:
            print('DESIGN_WARN', d['id'], warning)
        total += len(failures)
        r = report[d['id']]
        print(d['id'], 'open %.1f%% (target %d)' % (r['open_ratio'], r['open_target']), 'walkable', r['walkable'],
              'waves', r['wave_actors'], 'garrison', r['garrison_actors'], 'peak', r['peak_wave'])
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'design_report.json').write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding='utf-8')
    if total:
        raise SystemExit('%d design failures' % total)
    print('CHAPTER5_MAP_DESIGNS_PASS maps=%d' % len(DATA))
    if args.export:
        print('Bake input:', export(report))


if __name__ == '__main__':
    main()
