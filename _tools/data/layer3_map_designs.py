"""Battle-mode layer 3 maps: generated drafts, validation and bake export.

python _tools/data/layer3_map_designs.py            # generate, validate, print the report
python _tools/data/layer3_map_designs.py --export   # also write ../_artifacts/layer3_maps/bake_input.json

Layer 3 reuses chapter 2 room names and the floor-2 tileset, on larger maps with
obstacles and red/blue gate stronghold play. Layouts are generated from a fixed
seed per map and accepted only when every gate, checkpoint, platform ring, exit
and the player start are connected by corridors at least three cells wide.
Saved scenes are the geometry source of truth: the baker only creates scenes
that do not exist yet, so hand edits in the editor are never overwritten.
Enemy codes are placeholders (Chapter5UnitCatalog.CODES); the formal roster is
still to be decided.
"""
from collections import deque
from pathlib import Path
import argparse
import json
import random

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT.parent / '_artifacts' / 'layer3_maps'
SCENE_DIR = 'res://scene/battle/layer3/'
CONFIG_DIR = 'res://resources/config/'
CODES = {'R': 'strong_squad_rhodes5', 'G': 'weak_group_rhodes11', 'W': 'strong_squad_weilong2', 'L': 'strong_squad_arts_master1_yaoguai4'}
# id, title, tier, size, red gates, blue gates, platforms, seed
MAPS = [
    ('normal_1', '废城封锁线', 'normal', (40, 28), 2, 3, 3, 311),
    ('normal_2', '排水暗渠', 'normal', (42, 26), 1, 3, 3, 302),
    ('normal_3', '货运堆场', 'normal', (40, 28), 2, 4, 4, 303),
    ('normal_4', '废弃仓库', 'normal', (38, 30), 2, 3, 3, 304),
    ('hard_1', '断桥枢纽', 'hard', (44, 30), 2, 4, 4, 305),
    ('hard_2', '冶炼车间', 'hard', (44, 30), 2, 4, 4, 306),
    ('extreme_1', '交错封锁', 'extreme', (48, 34), 2, 4, 5, 307),
    ('extreme_2', '工业围剿', 'extreme', (48, 34), 2, 4, 5, 308),
    ('boss_penguin', '企鹅物流', 'boss', (46, 32), 2, 4, 4, 309),
    ('boss_volcano', '火山学者', 'boss', (46, 32), 2, 4, 4, 310),
]
# Placeholder waves per tier: each wave lists codes, assigned round-robin to the blue gates.
WAVES = {
    'normal': [['R', 'W'], ['R', 'L'], ['R', 'W', 'L'], ['R', 'R', 'W']],
    'hard': [['R', 'W'], ['R', 'L', 'W'], ['R', 'R', 'L'], ['G', 'W'], ['R', 'R', 'W', 'L']],
    'extreme': [['R', 'W', 'L'], ['R', 'R', 'W'], ['G', 'L', 'W'], ['R', 'R', 'L', 'W'], ['G', 'R', 'W', 'L']],
    'boss': [['R', 'W'], ['R', 'L'], ['R', 'W'], ['R', 'R', 'L'], ['G', 'W']],
}
GARRISONS = {'normal': ['R'], 'hard': ['R', 'L'], 'extreme': ['R', 'R', 'L'], 'boss': ['R']}
NUMBERS = {'normal_1': 1, 'normal_2': 2, 'normal_3': 3, 'normal_4': 4, 'hard_1': 5, 'hard_2': 6, 'extreme_1': 7, 'extreme_2': 8}


def frame(width, height):
    return {(x, y) for x in range(width) for y in range(height) if x in (0, width - 1) or y in (0, height - 1)}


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


def protect(cells, center, radius):
    cx, cy = center
    for x in range(cx - radius, cx + radius + 1):
        for y in range(cy - radius, cy + radius + 1):
            cells.add((x, y))


def layout(spec):
    map_id, title, tier, (w, h), red_count, blue_count, platform_count, seed = spec
    rng = random.Random(seed)
    mid = h // 2
    red = [[3, mid]] if red_count == 1 else [[3, h // 3], [3, h - 1 - h // 3]]
    blue_slots = [[w - 5, mid], [w * 2 // 3, 4], [w * 2 // 3, h - 5], [w - 6, 5], [w - 6, h - 6]]
    blue = blue_slots[:blue_count] if blue_count != 4 else [blue_slots[0], blue_slots[1], blue_slots[2], [w // 2, mid]]
    player = [6, mid]
    exits = [[4, 3], [4, h - 4], [9, 3]]
    checkpoints = {'west_front': [11, mid], 'center': [w // 2 - 3, mid], 'north': [w // 2, 6], 'south': [w // 2, h - 7]}
    protected = set()
    for point in red + blue:
        protect(protected, tuple(point), 3)
    for point in [player] + exits + list(checkpoints.values()):
        protect(protected, tuple(point), 2)
    walls = set(frame(w, h))
    interior = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)}
    target = (w * h) // 9
    attempts = 0
    while sum(1 for c in walls if c in interior) < target and attempts < 600:
        attempts += 1
        bw, bh = rng.choice([(2, 2), (2, 3), (3, 2), (2, 4), (4, 2), (1, 4), (4, 1), (3, 3)])
        x0, y0 = rng.randint(2, w - 3 - bw), rng.randint(2, h - 3 - bh)
        block = {(x, y) for x in range(x0, x0 + bw) for y in range(y0, y0 + bh)}
        if block & protected:
            continue
        trial = walls | block
        open_cells = {c for c in interior if c not in trial}
        reach = flood(wide(open_cells), tuple(player))
        if all(tuple(p) in reach for p in red + blue + [player] + exits + list(checkpoints.values())):
            walls = trial
    open_cells = {c for c in interior if c not in walls}
    platforms = []
    reach = flood(wide(open_cells), tuple(player))
    candidates = sorted(open_cells)
    rng.shuffle(candidates)
    for spacing, x, y in [(s, cx, cy) for s in (7, 5) for cx, cy in candidates]:
        if len(platforms) >= platform_count:
            break
        ring = {(x + dx, y + dy) for dx in range(-1, 3) for dy in range(-1, 3)}
        if not ring <= open_cells or ring & protected or not 8 <= x <= w - 10:
            continue
        if any(abs(x - px) < spacing and abs(y - py) < spacing for px, py in platforms):
            continue
        body = {(x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)}
        rest = open_cells - body
        rest_reach = flood(wide(rest), tuple(player))
        if not all(tuple(p) in rest_reach for p in red + blue + exits + list(checkpoints.values())):
            continue
        platforms.append([x, y])
        open_cells = rest
    routes = {}
    for index, (bx, by) in enumerate(blue):
        side = 'north' if by < mid - 3 else 'south' if by > mid + 3 else 'center'
        routes[index] = [side, 'west_front']
    waves = []
    for codes in WAVES[tier]:
        waves.append([[i % len(blue), code] for i, code in enumerate(codes)])
    garrisons = []
    for index, code in enumerate(GARRISONS[tier]):
        gate = (len(blue) - 1 - index) % len(blue)
        bx, by = blue[gate]
        garrisons.append([gate, code, [bx - 4, by]])
    number = NUMBERS.get(map_id, 0)
    display = title if tier == 'boss' else '3-%d %s' % (number, title)
    return dict(id=map_id, room_id='l3_' + map_id, title=title, display_title=display, number=300 + (number or 9), tier=tier,
                size=[w, h], walls=sorted([list(c) for c in walls]), red=red, blue=[dict(cell=c, offset=[-3, 0]) for c in blue],
                platforms=platforms, player=player, exits=exits, checkpoints=checkpoints, routes=routes, waves=waves,
                garrisons=garrisons, codes=CODES, scene_path=SCENE_DIR + 'layer3_%s.tscn' % map_id,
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
    if len(d['platforms']) < 3:
        problems.append('only %d platforms' % len(d['platforms']))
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
        for retry in range(20):
            d = layout(spec[:-1] + (spec[-1] + retry * 1000,))
            if not validate(d)[0]:
                break
        designs.append(d)
    failed = 0
    for d in designs:
        problems, ratio = validate(d)
        failed += bool(problems)
        print('%-13s %-6s %sx%s open=%.0f%% blue=%d red=%d platforms=%d %s' % (d['id'], d['tier'], d['size'][0], d['size'][1], ratio * 100,
              len(d['blue']), len(d['red']), len(d['platforms']), 'OK' if not problems else problems))
    if failed:
        print('LAYER3_DESIGN_FAIL: %d map(s)' % failed)
        return 1
    if args.export:
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / 'bake_input.json').write_text(json.dumps(designs, ensure_ascii=False, indent=1), encoding='utf-8')
        path = ROOT / 'resources' / 'config' / 'battle_layer3_rooms.json'
        path.write_text(json.dumps(registry(designs), ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
        print('exported', OUT / 'bake_input.json', 'and', path.relative_to(ROOT))
    print('LAYER3_DESIGN_PASS: %d maps' % len(designs))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
