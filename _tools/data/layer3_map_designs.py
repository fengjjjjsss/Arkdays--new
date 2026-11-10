"""Battle-mode layer 3 maps: drafts in the hand-painted chapter-2 street style, validation and bake export.

python _tools/data/layer3_map_designs.py            # generate, validate, print the report
python _tools/data/layer3_map_designs.py --export   # also write ../_artifacts/layer3_maps/bake_input.json

Layer 3 reuses chapter 2 room names and the floor-2 tiles (resources/layer3_tileset.tres adds the animated
details and the red/blue gate previews). Every map has one red gate and four or five blue gates.
Generated maps follow the style of the hand-painted 废城封锁线: a plain floor, one road band, wall lines,
a plaza, path loops and a few solid blocks. A map listed in HAND_PAINTED keeps its saved tiles: its walls
are read back from the scene and the baker only re-places gates, checkpoints, exits and the encounter.
Every gate, checkpoint, platform ring, exit and the player start must be joined by corridors three cells wide.
"""
from collections import deque
from pathlib import Path
import argparse
import base64
import json
import random
import re
import struct

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT.parent / '_artifacts' / 'layer3_maps'
SCENE_DIR = 'res://scene/battle/layer3/'
CONFIG_DIR = 'res://resources/config/'
HAND_PAINTED = {'normal_1'}
# Floor-2 tile semantics: (source, atlas x, atlas y).
SOLID = {(0, 0, 1), (0, 0, 2), (0, 0, 3), (0, 1, 0), (0, 1, 3), (0, 2, 0), (0, 2, 3),
         (1, 0, 1), (1, 0, 2), (1, 1, 2), (1, 2, 0), (1, 2, 1), (1, 2, 2), (1, 2, 3), (1, 3, 1), (1, 3, 2), (1, 3, 3)}
T = {'floor': (0, 1, 1), 'border': (0, 2, 0), 'road_edge': (1, 1, 3), 'road': (1, 1, 0), 'path': (1, 1, 1),
     'wall': (0, 0, 1), 'block': (0, 2, 3), 'rubble': (0, 0, 2), 'plaza_edge': (0, 2, 1), 'plaza': (0, 2, 2), 'mark': (1, 3, 0)}
# Placeholder-free layer-3 rosters (Chapter5UnitCatalog l3_*): four squads, five phalanxes, one group.
CODES = {'a': 'l3_squad_rhodes3', 'b': 'l3_squad_rhodes4', 'c': 'l3_squad_yaoguai4', 'd': 'l3_squad_baoling3',
         'M': 'l3_phalanx_melee5', 'N': 'l3_phalanx_sniper5', 'O': 'l3_phalanx_guard6', 'P': 'l3_phalanx_mixed6',
         'Q': 'l3_phalanx_drone8', 'G': 'l3_group_rhodes9'}
SIZES = {'a': 3, 'b': 4, 'c': 4, 'd': 3, 'M': 5, 'N': 5, 'O': 6, 'P': 6, 'Q': 8, 'G': 9}
WAVES = {
    'normal': ['abc', 'Mda', 'Pcb', 'NQd'],
    'hard': ['bcd', 'MNa', 'Ocb', 'PQd', 'GMc'],
    'extreme': ['bdMc', 'NOa', 'PQdb', 'GMcd', 'GOQ'],
    'boss': ['bcd', 'MPa', 'NOd', 'QPb', 'GMc'],
}
GARRISONS = {'normal': 'a', 'hard': 'ab', 'extreme': 'bac', 'boss': 'a'}
# id, title, tier, size, blue gates, platforms, road orientation, seed
MAPS = [
    ('normal_1', '废城封锁线', 'normal', (40, 28), 4, 3, 'v', 301),
    ('normal_2', '排水暗渠', 'normal', (42, 26), 4, 3, 'h', 302),
    ('normal_3', '货运堆场', 'normal', (40, 28), 4, 4, 'v', 303),
    ('normal_4', '废弃仓库', 'normal', (38, 30), 4, 3, 'h', 304),
    ('hard_1', '断桥枢纽', 'hard', (44, 30), 5, 4, 'v', 305),
    ('hard_2', '冶炼车间', 'hard', (44, 30), 4, 4, 'h', 306),
    ('extreme_1', '交错封锁', 'extreme', (48, 34), 5, 5, 'v', 307),
    ('extreme_2', '工业围剿', 'extreme', (48, 34), 5, 5, 'h', 308),
    ('boss_penguin', '企鹅物流', 'boss', (46, 32), 5, 4, 'v', 309),
    ('boss_volcano', '火山学者', 'boss', (46, 32), 5, 4, 'h', 310),
]
NUMBERS = {'normal_1': 1, 'normal_2': 2, 'normal_3': 3, 'normal_4': 4, 'hard_1': 5, 'hard_2': 6, 'extreme_1': 7, 'extreme_2': 8}


def flood(open_cells, start):
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for nxt in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if nxt in open_cells and nxt not in seen:
                seen.add(nxt)
                queue.append(nxt)
    return seen


def wide(open_cells):
    """Cells whose 3x3 neighbourhood is open: where a three-cell corridor can pass."""
    return {(x, y) for (x, y) in open_cells if all((x + dx, y + dy) in open_cells for dx in (-1, 0, 1) for dy in (-1, 0, 1))}


def square(center, radius):
    cx, cy = center
    return {(x, y) for x in range(cx - radius, cx + radius + 1) for y in range(cy - radius, cy + radius + 1)}


def saved_tiles(map_id):
    """Ground cells of a hand-painted scene: {(x, y): (source, ax, ay)}."""
    text = (ROOT / 'scene' / 'battle' / 'layer3' / ('layer3_%s.tscn' % map_id)).read_text(encoding='utf-8')
    match = re.search(r'\[node name="GroundTileMapLayer"[^\n]*\]\n(?:[^\[\n][^\n]*\n)*?tile_map_data = PackedByteArray\("([^"]*)"\)', text)
    raw = base64.b64decode(match.group(1))
    cells = {}
    for index in range(2, len(raw), 12):
        x, y, source, ax, ay, _alt = struct.unpack('<hhHHHH', raw[index:index + 12])
        cells[(x, y)] = (source, ax, ay)
    return cells


def anchors(w, h, blue_count):
    mid = h // 2
    red = [3, mid]
    slots = [[w - 5, mid], [w * 2 // 3, 4], [w * 2 // 3, h - 5], [w - 6, 5], [w - 6, h - 6]]
    blue = slots[:3] + [[w // 2, mid]] if blue_count == 4 else slots
    return red, blue, [6, mid], [[4, 3], [4, h - 4], [9, 3]], {'west_front': [11, mid], 'center': [w // 2 - 3, mid],
                                                                 'north': [w // 2, 6], 'south': [w // 2, h - 7]}


def nearest_open(point, open_cells, avoid):
    """Closest cell to point whose 7x7 square is open (keeps gates and exits out of walls)."""
    best = None
    px, py = point
    for radius in range(0, 8):
        for x in range(px - radius, px + radius + 1):
            for y in range(py - radius, py + radius + 1):
                if square((x, y), 2) <= open_cells and not square((x, y), 2) & avoid:
                    distance = abs(x - px) + abs(y - py)
                    if best is None or distance < best[0]:
                        best = (distance, [x, y])
        if best is not None:
            return best[1]
    return list(point)


def paint(spec, rng, protected):
    """Street-style ground: road band, wall lines, plaza, path loops, blocks; returns {(x, y): tile}."""
    map_id, title, tier, (w, h), blue_count, platform_count, road, seed = spec
    tiles = {(x, y): T['floor'] for x in range(w) for y in range(h)}
    for x in range(w):
        tiles[(x, 0)] = tiles[(x, h - 1)] = T['border']
    for y in range(h):
        tiles[(0, y)] = tiles[(w - 1, y)] = T['border']
    if road == 'v':
        x0 = rng.randint(w * 2 // 5, w // 2)
        for y in range(1, h - 1):
            for x in range(x0, x0 + 5):
                tiles[(x, y)] = T['road_edge'] if x in (x0, x0 + 4) else T['road']
        road_cells = {(x, y) for x in range(x0, x0 + 5) for y in range(h)}
    else:
        y0 = rng.randint(h * 2 // 5, h // 2) - 6
        y0 = max(3, y0)
        for x in range(1, w - 1):
            for y in range(y0, y0 + 5):
                tiles[(x, y)] = T['road_edge'] if y in (y0, y0 + 4) else T['road']
        road_cells = {(x, y) for y in range(y0, y0 + 5) for x in range(w)}
    keep_clear = protected | road_cells

    def stamp(cells, tile):
        cells = {c for c in cells if 0 < c[0] < w - 1 and 0 < c[1] < h - 1}
        if cells & keep_clear:
            return False
        for c in cells:
            tiles[c] = tile
        return True

    # Path loops (walkable decoration).
    for _ in range(2):
        lw, lh = rng.randint(7, 11), rng.randint(5, 7)
        lx, ly = rng.randint(2, w - lw - 2), rng.randint(2, h - lh - 2)
        ring = {(x, y) for x in range(lx, lx + lw) for y in range(ly, ly + lh) if x in (lx, lx + lw - 1) or y in (ly, ly + lh - 1)}
        for c in ring - road_cells:
            if tiles[c] == T['floor']:
                tiles[c] = T['path']
    # Plaza.
    px, py = rng.randint(w // 2, w - 9), rng.randint(3, h - 9)
    plaza = {(x, y) for x in range(px, px + 5) for y in range(py, py + 5)}
    if not plaza & road_cells:
        for (x, y) in plaza:
            tiles[(x, y)] = T['plaza_edge'] if x in (px, px + 4) or y in (py, py + 4) else T['plaza']
    solids = []
    # Wall lines: keep trying until the target count is placed.
    target_walls, attempts = rng.randint(6, 8), 0
    while len(solids) < target_walls and attempts < 200:
        attempts += 1
        if rng.random() < 0.5:
            length, thick = rng.randint(4, 9), rng.randint(1, 2)
            x, y = rng.randint(2, w - 3 - thick), rng.randint(2, h - 2 - length)
            cells = {(x + i, y + j) for i in range(thick) for j in range(length)}
        else:
            length, thick = rng.randint(4, 9), rng.randint(1, 2)
            x, y = rng.randint(2, w - 2 - length), rng.randint(2, h - 3 - thick)
            cells = {(x + i, y + j) for i in range(length) for j in range(thick)}
        if stamp(cells, T['wall']):
            solids.append(cells)
    # Solid blocks and rubble rows.
    target_blocks, attempts = len(solids) + rng.randint(5, 7), 0
    while len(solids) < target_blocks and attempts < 200:
        attempts += 1
        bw, bh = rng.choice([(3, 2), (2, 3), (4, 1), (2, 2), (5, 1)])
        x, y = rng.randint(2, w - 3 - bw), rng.randint(2, h - 3 - bh)
        cells = {(x + i, y + j) for i in range(bw) for j in range(bh)}
        if stamp(cells, T['block'] if bh > 1 else T['rubble']):
            solids.append(cells)
    for _ in range(9):
        c = (rng.randint(2, w - 3), rng.randint(2, h - 3))
        if tiles[c] == T['floor']:
            tiles[c] = T['mark']
    return tiles


def layout(spec):
    map_id, title, tier, (w, h), blue_count, platform_count, road, seed = spec
    rng = random.Random(seed)
    red, blue, player, exits, checkpoints = anchors(w, h, blue_count)
    if map_id in HAND_PAINTED:
        tiles = saved_tiles(map_id)
        open_cells = {c for c, t in tiles.items() if t not in SOLID}
        avoid = set()
        red = nearest_open(red, open_cells, avoid)
        avoid |= square(tuple(red), 3)
        blue = [nearest_open(b, open_cells, avoid) for b in blue]
        player = nearest_open(player, open_cells, set())
        exits = [nearest_open(e, open_cells, square(tuple(red), 3)) for e in exits]
        checkpoints = {k: nearest_open(v, open_cells, set()) for k, v in checkpoints.items()}
    else:
        protected = set()
        for point in [red] + blue:
            protected |= square(tuple(point), 3)
        for point in [player] + exits + list(checkpoints.values()):
            protected |= square(tuple(point), 2)
        tiles = paint(spec, rng, protected)
    walls = {c for c, t in tiles.items() if t in SOLID}
    open_cells = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)} - walls
    platforms = []
    if map_id not in HAND_PAINTED:
        must = [tuple(p) for p in [red] + blue + exits + list(checkpoints.values())]
        candidates = sorted(open_cells)
        rng.shuffle(candidates)
        for spacing, x, y in [(s, cx, cy) for s in (7, 5) for cx, cy in candidates]:
            if len(platforms) >= platform_count:
                break
            ring = {(x + dx, y + dy) for dx in range(-1, 3) for dy in range(-1, 3)}
            if not ring <= open_cells or not 8 <= x <= w - 10 or any(abs(x - px) < spacing and abs(y - py) < spacing for px, py in platforms):
                continue
            if any(ring & square(p, 3) for p in must):
                continue
            body = {(x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)}
            rest = open_cells - body
            if not all(p in flood(wide(rest), tuple(player)) for p in must):
                continue
            platforms.append([x, y])
            open_cells = rest
    # Animated details on solid cells next to open floor.
    decor = []
    edge_solids = sorted(c for c in walls if 0 < c[0] < w - 1 and 0 < c[1] < h - 1 and (c[0], c[1] + 1) in open_cells)
    rng.shuffle(edge_solids)
    for x, y in edge_solids[:10]:
        decor.append([x, y, rng.choice([2, 3, 4, 5])])
    mid = h // 2
    routes = {}
    for index, (bx, by) in enumerate(blue):
        side = 'north' if by < mid - 3 else 'south' if by > mid + 3 else 'center'
        routes[index] = [side, 'west_front']
    waves = []
    for wave_index, codes in enumerate(WAVES[tier]):
        waves.append([[(wave_index + i) % len(blue), code] for i, code in enumerate(codes)])
    garrisons = []
    for index, code in enumerate(GARRISONS[tier]):
        gate = (len(blue) - 1 - index) % len(blue)
        bx, by = blue[gate]
        hold = nearest_open([bx - 4, by], open_cells, set())
        garrisons.append([gate, code, hold])
    number = NUMBERS.get(map_id, 0)
    display = title if tier == 'boss' else '3-%d %s' % (number, title)
    ground = [[x, y, t[0], t[1], t[2]] for (x, y), t in sorted(tiles.items())]
    return dict(id=map_id, room_id='l3_' + map_id, title=title, display_title=display, number=300 + (number or 9), tier=tier,
                size=[w, h], keep_tiles=map_id in HAND_PAINTED, ground=[] if map_id in HAND_PAINTED else ground,
                walls=sorted([list(c) for c in walls]), red=[red], blue=[dict(cell=c, offset=[-3, 0]) for c in blue],
                platforms=platforms, player=player, exits=exits, checkpoints=checkpoints, routes=routes, waves=waves,
                garrisons=garrisons, decor=decor, codes=CODES, scene_path=SCENE_DIR + 'layer3_%s.tscn' % map_id,
                encounter_path=CONFIG_DIR + 'battle_layer3_%s.tres' % map_id)


def validate(d):
    w, h = d['size']
    walls = {tuple(c) for c in d['walls']}
    platforms = {(x + dx, y + dy) for x, y in d['platforms'] for dx in (0, 1) for dy in (0, 1)}
    open_cells = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)} - walls - platforms
    reach = flood(wide(open_cells), tuple(d['player']))
    problems = []
    points = d['red'] + [b['cell'] for b in d['blue']] + d['exits'] + list(d['checkpoints'].values()) + [g[2] for g in d['garrisons']]
    for point in points:
        if tuple(point) not in reach:
            problems.append('unreachable %s' % point)
    if not d['keep_tiles'] and len(d['platforms']) < 3:
        problems.append('only %d platforms' % len(d['platforms']))
    if len(d['red']) != 1 or not 4 <= len(d['blue']) <= 5:
        problems.append('gates %d red / %d blue' % (len(d['red']), len(d['blue'])))
    ratio = len(open_cells) / float((w - 2) * (h - 2))
    return problems, ratio


def registry(designs):
    rooms = [{'id': 'l3_start', 'title': '第三层初始房', 'tier': 'start', 'scene_path': SCENE_DIR + 'layer3_start.tscn', 'route_pool': False}]
    for d in designs:
        entry = {'id': d['room_id'], 'title': d['display_title'], 'tier': d['tier'], 'blue_gates': len(d['blue']), 'red_gates': len(d['red']),
                 'scene_path': d['scene_path'], 'encounter_path': d['encounter_path']}
        if d['tier'] == 'boss':
            entry['route_pool'] = False
        rooms.append(entry)
    for room_id, title, tier in [('l3_shop_1', '商店', 'shop'), ('l3_reward_1', '前线补给', 'reward'), ('l3_reward_2', '战前整备', 'reward'),
                                 ('l3_event_workshop', '整备所', 'event'), ('l3_event_drink', '饮料机', 'event')]:
        rooms.append({'id': room_id, 'title': title, 'tier': tier, 'scene_path': SCENE_DIR + 'layer3_%s.tscn' % room_id[3:]})
    rules = {'note': 'Battle-mode layer 3: start, a normal first fight, four mixed rooms, a fixed extreme room and the Boss (eight rooms). Rules follow the floor-5 route (version 3 semantics).',
             'room_count': 8, 'legacy_room_count': 8, 'final_room_tier': 'extreme', 'options': [2, 3], 'three_option_chance': 0.5, 'max_safe_options': 2,
             'required': {'shop': 1, 'event': 1, 'normal': 1}, 'caps': {'shop': 1, 'reward': 1, 'event': 2, 'normal': 3, 'hard': 2, 'extreme': 1},
             'weights': {'normal': 30, 'hard': 30, 'event': 16, 'shop': 10, 'reward': 10},
             'min_depth': {'hard': 2, 'event': 2, 'shop': 2, 'reward': 2, 'extreme': 6}}
    return {'version': 1, 'note': 'Generated by _tools/data/layer3_map_designs.py --export; scenes are hand-editable afterwards.', 'rooms': rooms, 'route_rules': rules}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--export', action='store_true')
    args = parser.parse_args()
    designs = []
    for spec in MAPS:
        ## 固定种子出不了合格布局时按固定步长换种子重试，结果仍可复现。
        for retry in range(30):
            d = layout(spec[:-1] + (spec[-1] + retry * 1000,))
            if not validate(d)[0]:
                break
        designs.append(d)
    failed = 0
    for d in designs:
        problems, ratio = validate(d)
        failed += bool(problems)
        actors = [sum(SIZES[c] for c in codes) for codes in WAVES[d['tier']]]
        print('%-13s %-7s %sx%s open=%.0f%% red=%d blue=%d platforms=%d waves=%s %s%s' % (
            d['id'], d['tier'], d['size'][0], d['size'][1], ratio * 100, len(d['red']), len(d['blue']), len(d['platforms']),
            actors, 'hand-painted ' if d['keep_tiles'] else '', 'OK' if not problems else problems))
    if failed:
        print('LAYER3_DESIGN_FAIL: %d map(s)' % failed)
        return 1
    if args.export:
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / 'bake_input.json').write_text(json.dumps(designs, ensure_ascii=False), encoding='utf-8')
        path = ROOT / 'resources' / 'config' / 'battle_layer3_rooms.json'
        path.write_text(json.dumps(registry(designs), ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
        print('exported', OUT / 'bake_input.json', 'and', path.relative_to(ROOT))
    print('LAYER3_DESIGN_PASS: %d maps' % len(designs))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
