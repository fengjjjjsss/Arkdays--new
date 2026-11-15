"""Battle-mode layer 3 maps: per-map layout styles, validation and bake export.

python _tools/data/layer3_map_designs.py            # generate, validate, print the report
python _tools/data/layer3_map_designs.py --export   # also write ../_artifacts/layer3_maps/bake_input.json

Layer 3 reuses chapter 2 room names and the floor-2 tiles (resources/layer3_tileset.tres adds the animated
details and the red/blue gate previews). Every map has one red gate and four or five blue gates.
Maps in USER_OWNED were drawn or finished by hand in the editor: the tool only reads their tiles and markers
back for validation and the room registry, and the baker never touches them.
Every other map has its own layout style (lanes, container yard, warehouse halls, centre hub, iron-plate
workshop, encirclement, loading docks) with its own red gate position and blue gates spread over the map.
Every gate, spawn point, checkpoint, platform ring, exit and the player start must be joined by corridors
three cells wide.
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
USER_OWNED = {'normal_1', 'extreme_1', 'boss_volcano'}
# Floor-2 tile semantics: (source, atlas x, atlas y).
SOLID = {(0, 0, 1), (0, 0, 2), (0, 0, 3), (0, 1, 0), (0, 1, 3), (0, 2, 0), (0, 2, 3),
         (1, 0, 1), (1, 0, 2), (1, 1, 2), (1, 2, 0), (1, 2, 1), (1, 2, 2), (1, 2, 3), (1, 3, 1), (1, 3, 2), (1, 3, 3)}
T = {
    # walkable
    'plain': (0, 0, 0), 'cracked': (0, 1, 1), 'cracked2': (0, 1, 2), 'street': (1, 0, 0), 'road': (1, 1, 0),
    'hazard': (1, 1, 1), 'grate': (1, 1, 3), 'safe': (1, 0, 3), 'mark': (1, 3, 0), 'frame': (0, 2, 1), 'lava': (0, 2, 2),
    # solid
    'border': (0, 2, 0), 'wall': (0, 0, 1), 'rubble': (0, 0, 2), 'iron': (0, 1, 0), 'plate': (0, 2, 3), 'crate': (1, 3, 3),
}
CODES = {'a': 'l3_squad_rhodes3', 'b': 'l3_squad_rhodes4', 'c': 'l3_squad_yaoguai4', 'd': 'l3_squad_baoling3',
         'M': 'l3_phalanx_melee5', 'N': 'l3_phalanx_sniper5', 'O': 'l3_phalanx_guard6', 'P': 'l3_phalanx_mixed6',
         'Q': 'l3_phalanx_drone8', 'G': 'l3_group_rhodes9',
         'g': 'l3_squad_guard_cart3', 'm': 'l3_squad_medic_cart3',
         'x': 'l3_squad_bomb_cart2', 'r': 'l3_squad_mixed_cart4'}
SIZES = {'a': 3, 'b': 4, 'c': 4, 'd': 3, 'M': 5, 'N': 5, 'O': 6, 'P': 6, 'Q': 8, 'G': 9, 'g': 3, 'm': 3, 'x': 2, 'r': 4}
WAVES = {
    'normal': ['abcd', 'Mdab', 'Pcba', 'NQda'],
    'hard': ['bcda', 'MNac', 'Ocbd', 'PQdb', 'GMca'],
    'extreme': ['bdMca', 'NOacd', 'PQdba', 'GMcdb', 'GOQb'],
    'boss': ['bcd', 'MPa', 'NOd', 'QPb', 'GMc'],
}
# Individual natural-wave slots keyed by zero-based wave and position before gate rotation.
WAVE_REPLACEMENTS = {
    'normal_1': {(0, 0): 'g', (2, 2): 'r'},
    'normal_2': {(1, 2): 'm'},
    'hard_1': {(2, 2): 'r'},
    'hard_2': {(1, 2): 'g'},
    'extreme_1': {(1, 4): 'x'},
}
# Additional slots keyed by zero-based wave, with explicit blue gate index.
WAVE_ADDITIONS = {
    'normal_2': {3: [(2, 'x')]},
    'hard_1': {1: [(0, 'm')]},
    'extreme_1': {2: [(1, 'm')]},
}
GARRISONS = {'normal': 'a', 'hard': 'ab', 'extreme': 'bac', 'boss': 'a'}
# id, title, tier, size, platforms, style, seed. Gate anchors come from STYLES (fractions of the map size).
MAPS = [
    ('normal_1', '废城封锁线', 'normal', (40, 28), 3, None, 301),
    ('normal_2', '排水暗渠', 'normal', (42, 26), 3, 'lanes', 302),
    ('normal_3', '货运堆场', 'normal', (40, 28), 4, 'yard', 303),
    ('normal_4', '废弃仓库', 'normal', (38, 30), 3, 'halls', 304),
    ('hard_1', '断桥枢纽', 'hard', (44, 30), 4, 'hub', 305),
    ('hard_2', '冶炼车间', 'hard', (44, 30), 4, 'iron', 306),
    ('extreme_1', '交错封锁', 'extreme', (48, 34), 5, None, 307),
    ('extreme_2', '工业围剿', 'extreme', (48, 34), 5, 'encircle', 308),
    ('boss_penguin', '企鹅物流', 'boss', (46, 32), 4, 'docks', 309),
    ('boss_volcano', '火山学者', 'boss', (46, 32), 4, None, 310),
]
# Red gate and blue gates as (fx, fy) fractions of the playable area; blue gates spread around the map.
STYLES = {
    'lanes': dict(red=(0.06, 0.5), blue=[(0.32, 0.14), (0.9, 0.18), (0.6, 0.5), (0.86, 0.86)]),
    'yard': dict(red=(0.08, 0.84), blue=[(0.12, 0.13), (0.52, 0.13), (0.9, 0.2), (0.88, 0.78), (0.55, 0.55)][:4]),
    'halls': dict(red=(0.1, 0.13), blue=[(0.86, 0.15), (0.24, 0.86), (0.78, 0.86), (0.52, 0.5)]),
    'hub': dict(red=(0.5, 0.5), blue=[(0.5, 0.1), (0.94, 0.5), (0.5, 0.9), (0.06, 0.5), (0.88, 0.14)]),
    'iron': dict(red=(0.06, 0.5), blue=[(0.42, 0.12), (0.62, 0.88), (0.93, 0.32), (0.88, 0.8)]),
    'encircle': dict(red=(0.5, 0.9), blue=[(0.07, 0.55), (0.14, 0.12), (0.5, 0.1), (0.86, 0.12), (0.93, 0.55)]),
    'docks': dict(red=(0.5, 0.1), blue=[(0.08, 0.86), (0.92, 0.86), (0.5, 0.9), (0.06, 0.42), (0.94, 0.42)]),
}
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


def rect(x, y, w, h):
    return {(x + i, y + j) for i in range(w) for j in range(h)}


def saved_tiles(map_id):
    """Ground cells of a saved scene: {(x, y): (source, ax, ay)}."""
    text = (ROOT / 'scene' / 'battle' / 'layer3' / ('layer3_%s.tscn' % map_id)).read_text(encoding='utf-8')
    match = re.search(r'\[node name="GroundTileMapLayer"[^\n]*\]\n(?:[^\[\n][^\n]*\n)*?tile_map_data = PackedByteArray\("([^"]*)"\)', text)
    raw = base64.b64decode(match.group(1))
    cells = {}
    for index in range(2, len(raw), 12):
        x, y, source, ax, ay, _alt = struct.unpack('<hhHHHH', raw[index:index + 12])
        cells[(x, y)] = (source, ax, ay)
    return cells


def saved_markers(map_id):
    """Node name -> (parent, cell) for every positioned node of a saved scene, plus garrison holds of its encounter."""
    text = (ROOT / 'scene' / 'battle' / 'layer3' / ('layer3_%s.tscn' % map_id)).read_text(encoding='utf-8')
    nodes = {}
    for match in re.finditer(r'\[node name="([^"]+)"([^\n]*)\]\n((?:[^\[\n][^\n]*\n)*)', text):
        parent_match = re.search(r'parent="([^"]*)"', match.group(2))
        name, parent, body = match.group(1), parent_match.group(1) if parent_match else '', match.group(3)
        pos = re.search(r'^position = Vector2\(([-\d.]+), ([-\d.]+)\)', body, re.M)
        offset = re.search(r'^spawn_offset = Vector2\(([-\d.]+), ([-\d.]+)\)', body, re.M)
        if pos:
            px, py = float(pos.group(1)), float(pos.group(2))
            nodes[(parent, name)] = dict(cell=[int(px // 16), int(py // 16)], px=[px, py],
                                         offset=[float(offset.group(1)), float(offset.group(2))] if offset else None)
    encounter = (ROOT / 'resources' / 'config' / ('battle_layer3_%s.tres' % map_id)).read_text(encoding='utf-8')
    holds = [[int(float(x) // 16), int(float(y) // 16)] for x, y in re.findall(r'"hold": \[([-\d.]+), ([-\d.]+)\]', encounter)]
    return nodes, holds


def nearest_open(point, open_cells, avoid, radius_needed=2):
    """Closest cell to point whose square is open and clear of avoid (keeps markers out of walls)."""
    best = None
    px, py = point
    for radius in range(0, 10):
        for x in range(px - radius, px + radius + 1):
            for y in range(py - radius, py + radius + 1):
                area = square((x, y), radius_needed)
                if area <= open_cells and not area & avoid:
                    distance = abs(x - px) + abs(y - py)
                    if best is None or distance < best[0]:
                        best = (distance, [x, y])
        if best is not None:
            return best[1]
    return list(point)


def inward(cell, w, h, cells=3):
    """Spawn offset (in cells) from a gate toward the map centre along the dominant axis."""
    dx, dy = w / 2.0 - cell[0], h / 2.0 - cell[1]
    if abs(dx) / w >= abs(dy) / h:
        return [cells if dx > 0 else -cells, 0]
    return [0, cells if dy > 0 else -cells]


def base(w, h, floor):
    tiles = {(x, y): T[floor] for x in range(w) for y in range(h)}
    for x in range(w):
        tiles[(x, 0)] = tiles[(x, h - 1)] = T['border']
    for y in range(h):
        tiles[(0, y)] = tiles[(w - 1, y)] = T['border']
    return tiles


def put(tiles, cells, tile, w, h, only=None):
    for c in cells:
        if 0 < c[0] < w - 1 and 0 < c[1] < h - 1 and (only is None or tiles[c] in only):
            tiles[c] = tile


def scatter(tiles, rng, w, h, tile, count, on):
    for _ in range(count):
        c = (rng.randint(2, w - 3), rng.randint(2, h - 3))
        if tiles[c] in on:
            tiles[c] = tile


# ===== Layout styles: each returns ground tiles before the anchor areas are cleared =====

def style_lanes(w, h, rng):
    """排水暗渠: three east-west lanes split by long drain walls with culvert gaps; the middle lane is a grated
    drain channel blocked by sluice walls, so no straight run reaches the red gate."""
    tiles = base(w, h, 'cracked')
    rows = [h // 3, h * 2 // 3]
    put(tiles, rect(7, rows[0] + 2, w - 9, rows[1] - rows[0] - 2), T['grate'], w, h)
    for y0 in rows:
        put(tiles, rect(7, y0, w - 9, 2), T['wall'], w, h)
        gaps = sorted(rng.sample(range(10, w - 8, 5), 3))
        for gx in gaps:
            put(tiles, rect(gx, y0, 4, 2), T['frame'], w, h)
    for index, sx in enumerate(range(13, w - 8, 8)):
        top = index % 2 == 0
        put(tiles, rect(sx, rows[0] + 2 if top else rows[1] - 4, 2, 3), T['iron'], w, h)
    for _ in range(6):
        bx, by = rng.randint(9, w - 6), rng.choice([rng.randint(3, rows[0] - 3), rng.randint(rows[1] + 3, h - 4)])
        put(tiles, rect(bx, by, rng.choice([2, 3]), 1), T['rubble'], w, h, only={T['cracked']})
    scatter(tiles, rng, w, h, T['mark'], 8, {T['cracked']})
    return tiles


def style_yard(w, h, rng):
    """货运堆场: a grid of container stacks with aisles; plain street floor and painted aisle marks."""
    tiles = base(w, h, 'street')
    for gx in range(6, w - 5, 7):
        for gy in range(4, h - 4, 6):
            if rng.random() < 0.25:
                continue
            cw, ch = rng.choice([(3, 2), (2, 3), (4, 2)])
            put(tiles, rect(gx + rng.randint(0, 1), gy + rng.randint(0, 1), cw, ch), T['crate'], w, h)
    for gy in range(3, h - 3, 6):
        put(tiles, rect(2, gy, w - 4, 1), T['road'], w, h, only={T['street']})
    scatter(tiles, rng, w, h, T['mark'], 10, {T['street']})
    return tiles


def style_halls(w, h, rng):
    """废弃仓库: three walled warehouse halls with wide doorways; clean plain floor inside, cracked yard outside."""
    tiles = base(w, h, 'cracked')
    halls = [(16, 3, w - 20, h // 2 - 4), (4, h // 2 + 1, w // 2 - 6, h // 2 - 4), (w // 2 + 1, h // 2 + 1, w // 2 - 4, h // 2 - 4)]
    for hx, hy, hw, hh in halls:
        inner = rect(hx + 1, hy + 1, hw - 2, hh - 2)
        ring = rect(hx, hy, hw, hh) - inner
        put(tiles, ring, T['border'], w, h)
        put(tiles, inner, T['plain'], w, h)
        for side in rng.sample(['n', 's', 'e', 'w'], 3):
            if side in 'ns':
                dx = rng.randint(hx + 2, hx + hw - 7)
                dy = hy if side == 'n' else hy + hh - 1
                put(tiles, rect(dx, dy, 5, 1), T['frame'], w, h)
            else:
                dy = rng.randint(hy + 2, hy + hh - 7) if hh > 9 else hy + 2
                dx = hx if side == 'w' else hx + hw - 1
                put(tiles, rect(dx, dy, 1, 5), T['frame'], w, h)
        for _ in range(3):
            put(tiles, rect(rng.randint(hx + 2, hx + hw - 5), rng.randint(hy + 2, hy + hh - 4), 2, 2), T['crate'], w, h, only={T['plain']})
    scatter(tiles, rng, w, h, T['mark'], 8, {T['cracked']})
    return tiles


def style_hub(w, h, rng):
    """断桥枢纽: the red gate holds a central plaza; four broken bridge roads run to the edges, ruins fill the quadrants."""
    tiles = base(w, h, 'cracked')
    cx, cy = w // 2, h // 2
    put(tiles, rect(1, cy - 2, w - 2, 5), T['road'], w, h)
    put(tiles, rect(cx - 2, 1, 5, h - 2), T['road'], w, h)
    for x in (cx - 13, cx + 10):
        put(tiles, rect(x, cy - 2, 3, 5), T['hazard'], w, h)
    for y in (cy - 10, cy + 8):
        put(tiles, rect(cx - 2, y, 5, 2), T['hazard'], w, h)
    put(tiles, rect(cx - 5, cy - 4, 11, 9), T['frame'], w, h)
    put(tiles, rect(cx - 4, cy - 3, 9, 7), T['safe'], w, h)
    for qx, qy in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        ox, oy = cx + qx * rng.randint(8, 11), cy + qy * rng.randint(6, 8)
        arm = rng.randint(4, 6)
        put(tiles, rect(ox if qx > 0 else ox - arm + 1, oy, arm, 2), T['wall'], w, h)
        put(tiles, rect(ox, oy if qy > 0 else oy - arm + 1, 2, arm), T['wall'], w, h)
        put(tiles, rect(ox + qx * 6, oy + qy * 3, 2, 2), T['plate'], w, h)
    scatter(tiles, rng, w, h, T['mark'], 8, {T['cracked']})
    return tiles


def style_iron(w, h, rng):
    """冶炼车间: an iron-plate workshop. Grate floor almost everywhere, iron furnace rows with molten cracks in front,
    a few plain service strips and iron pillars."""
    tiles = base(w, h, 'grate')
    for row, y in enumerate((5, h // 2 - 1, h - 7)):
        x = 8 + rng.randint(0, 2)
        while x < w - 9:
            length = rng.randint(4, 6)
            put(tiles, rect(x, y, length, 2), T['iron'], w, h)
            put(tiles, rect(x, y + 2, length, 1), T['lava'], w, h)
            x += length + rng.randint(4, 6)
    for x in (w // 3, w * 2 // 3):
        put(tiles, rect(x, 2, 2, h - 4), T['plain'], w, h, only={T['grate']})
    for _ in range(8):
        put(tiles, rect(rng.randint(6, w - 5), rng.randint(3, h - 4), 1, 1), T['plate'], w, h, only={T['grate']})
    scatter(tiles, rng, w, h, T['hazard'], 10, {T['grate']})
    return tiles


def style_encircle(w, h, rng):
    """工业围剿: broken concentric barricades arc around the red gate at the south edge; the enemy closes in from all sides."""
    tiles = base(w, h, 'street')
    cx, cy = w // 2, h - 3
    for radius, tile, gaps in ((8, 'wall', 3), (16, 'rubble', 4), (24, 'wall', 5)):
        ring = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)
                if radius <= max(abs(x - cx) * 0.8, abs(y - cy)) < radius + 2}
        put(tiles, ring, T[tile], w, h)
        # Breaches: cut gaps through the barricade at spread positions along its arc.
        arc = sorted(ring, key=lambda c: (c[0] - cx) if c[1] <= cy - radius + 1 else (-100 + c[1] if c[0] < cx else 100 - c[1]))
        for k in range(gaps):
            gx, gy = arc[(k * 2 + 1) * len(arc) // (gaps * 2)]
            put(tiles, square((gx, gy), 2), T['street'], w, h, only=SOLID)
    put(tiles, rect(cx - 6, cy - 5, 13, 5), T['grate'], w, h)
    for _ in range(10):
        put(tiles, rect(rng.randint(3, w - 5), rng.randint(3, h - 12), rng.choice([2, 3]), 2), T['plate'], w, h, only={T['street']})
    scatter(tiles, rng, w, h, T['mark'], 10, {T['street']})
    scatter(tiles, rng, w, h, T['hazard'], 8, {T['street']})
    return tiles


def style_docks(w, h, rng):
    """企鹅物流: a loading yard. The red gate sits by the north dock; two diagonal truck roads fan out to the south
    corners with crate stacks and loading bays between them."""
    tiles = base(w, h, 'cracked2')
    cx = w // 2
    put(tiles, rect(cx - 8, 1, 17, 4), T['safe'], w, h)
    put(tiles, rect(cx - 9, 5, 19, 1), T['frame'], w, h)
    # Two diagonal pallet lines fan out from the dock, broken every few steps so squads can cut across.
    steps = h - 14
    for side in (-1, 1):
        for step in range(steps):
            if step % 6 in (4, 5):
                continue
            x = cx + side * (7 + step * (w // 2 - 12) // steps)
            put(tiles, rect(x, 8 + step, 2, 1), T['crate'], w, h)
    # Loading bays: short walls flank each south-side blue gate, open toward the yard.
    for fx in (0.08, 0.5, 0.92):
        gx = round(fx * w)
        for wx in (gx - 6, gx + 5):
            put(tiles, rect(wx, h - 8, 2, 5), T['wall'], w, h)
        put(tiles, rect(gx - 4, h - 5, 9, 3), T['grate'], w, h, only={T['cracked2']})
    for _ in range(8):
        cw, ch = rng.choice([(3, 2), (2, 2)])
        put(tiles, rect(rng.randint(3, w - 6), rng.randint(8, h - 10), cw, ch), T['crate'], w, h, only={T['cracked2']})
    scatter(tiles, rng, w, h, T['mark'], 8, {T['cracked2']})
    return tiles


PAINTERS = {'lanes': style_lanes, 'yard': style_yard, 'halls': style_halls, 'hub': style_hub, 'iron': style_iron,
            'encircle': style_encircle, 'docks': style_docks}
CLEAR_TILE = {'lanes': 'cracked', 'yard': 'street', 'halls': 'cracked', 'hub': 'cracked', 'iron': 'grate',
              'encircle': 'street', 'docks': 'cracked2'}


def at(frac, w, h):
    return [max(4, min(w - 5, round(frac[0] * w))), max(3, min(h - 4, round(frac[1] * h)))]


def anchors(style, w, h):
    """Red gate, blue gates, player start and three exits for a style (cells)."""
    spec = STYLES[style]
    red = at(spec['red'], w, h)
    blue = [at(f, w, h) for f in spec['blue']]
    toward = inward(red, w, h, 4)
    player = [red[0] + toward[0] + (0 if toward[0] else 3), red[1] + toward[1] + (0 if toward[1] else 0)]
    if toward[0] == 0:
        player = [red[0] + 4, red[1] + toward[1]]
    exits = [[player[0] + dx, player[1] + dy] for dx, dy in ((-3, -6), (-3, 6), (5, -6))]
    return red, blue, player, exits


def place(map_id, style, tier, w, h, platform_count, rng):
    red, blue, player, exits = anchors(style, w, h)
    offsets = [inward(b, w, h) for b in blue]
    spawns = [[b[0] + o[0], b[1] + o[1]] for b, o in zip(blue, offsets)]
    tiles = PAINTERS[style](w, h, rng)
    clear = set()
    for point in [red] + blue + spawns:
        clear |= square(tuple(point), 3)
    clear |= square(tuple(player), 2)
    put(tiles, clear, T[CLEAR_TILE[style]], w, h, only=SOLID)
    walls = {c for c, t in tiles.items() if t in SOLID}
    open_cells = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)} - walls
    reserved = square(tuple(red), 3)
    for point in blue:
        reserved |= square(tuple(point), 2)
    exits = [nearest_open([max(3, min(w - 4, e[0])), max(3, min(h - 4, e[1]))], open_cells, reserved) for e in exits]
    front = nearest_open([red[0] + inward(red, w, h, 6)[0], red[1] + inward(red, w, h, 6)[1]], open_cells, reserved)
    checkpoints = {'front': front}
    routes = {}
    for index, spawn in enumerate(spawns):
        lane = nearest_open([(spawn[0] + front[0]) // 2, (spawn[1] + front[1]) // 2], open_cells, set())
        checkpoints['lane_%d' % index] = lane
        routes[index] = ['lane_%d' % index, 'front']
    garrisons = []
    for index, code in enumerate(GARRISONS[tier]):
        gate = (len(blue) - 1 - index) % len(blue)
        hold = nearest_open([spawns[gate][0] + offsets[gate][0] // 3, spawns[gate][1] + offsets[gate][1] // 3], open_cells, set())
        garrisons.append([gate, code, hold])
    must = [tuple(p) for p in [red] + blue + spawns + exits + list(checkpoints.values()) + [g[2] for g in garrisons]]
    platforms = []
    candidates = sorted(open_cells)
    rng.shuffle(candidates)
    for spacing, x, y in [(s, cx, cy) for s in (7, 5) for cx, cy in candidates]:
        if len(platforms) >= platform_count:
            break
        ring = rect(x - 1, y - 1, 4, 4)
        if not ring <= open_cells or abs(x - red[0]) + abs(y - red[1]) < 8:
            continue
        if any(abs(x - px) < spacing and abs(y - py) < spacing for px, py in platforms):
            continue
        if any(ring & square(p, 3) for p in must):
            continue
        rest = open_cells - rect(x, y, 2, 2)
        if not all(p in flood(wide(rest), tuple(player)) for p in must):
            continue
        platforms.append([x, y])
        open_cells = rest
    return tiles, walls, red, blue, offsets, player, exits, checkpoints, routes, garrisons, platforms


def user_layout(spec):
    """A hand-made map: read tiles and markers back from the saved scene; nothing is regenerated."""
    map_id, title, tier, (w, h), platform_count, style, seed = spec
    tiles = saved_tiles(map_id)
    nodes, holds = saved_markers(map_id)
    walls = {c for c, t in tiles.items() if t in SOLID}
    blue = [v for (p, n), v in sorted(nodes.items()) if p == '.' and re.fullmatch(r'Blue\d+', n)]
    red = [v['cell'] for (p, n), v in sorted(nodes.items()) if p == '.' and re.fullmatch(r'Red\d+', n)]
    platforms = [[int(v['px'][0] // 16) - 1, int(v['px'][1] // 16) - 1] for (p, n), v in nodes.items() if p == '.' and n.startswith('HighPlatform')]
    exits = [nodes[('.', n)]['cell'] for n in ('LevelGate', 'LevelGateRight', 'LevelGateMid') if ('.', n) in nodes]
    checkpoints = {n: v['cell'] for (p, n), v in nodes.items() if p == 'Checkpoints'}
    garrisons = [[0, code, hold] for code, hold in zip(GARRISONS[tier], holds)]
    return dict(tiles=tiles, walls=walls, red=red, blue=[dict(cell=b['cell'], offset=[b['offset'][0] / 16, b['offset'][1] / 16]) for b in blue],
                player=nodes[('.', 'Player')]['cell'], exits=exits, checkpoints=checkpoints, routes={}, garrisons=garrisons, platforms=platforms)


def wave_slots(map_id, tier, blue_count):
    """Rotate the base slots, then append reinforcements on their assigned gates."""
    replacements = WAVE_REPLACEMENTS.get(map_id, {})
    additions = WAVE_ADDITIONS.get(map_id, {})
    waves = []
    for wave_index, codes in enumerate(WAVES[tier]):
        slots = [[(wave_index + i) % blue_count, replacements.get((wave_index, i), code)]
                 for i, code in enumerate(codes)]
        slots.extend([gate, code] for gate, code in additions.get(wave_index, []))
        waves.append(slots)
    return waves


def layout(spec):
    map_id, title, tier, (w, h), platform_count, style, seed = spec
    rng = random.Random(seed)
    number = NUMBERS.get(map_id, 0)
    display = title if tier == 'boss' else '3-%d %s' % (number, title)
    common = dict(id=map_id, room_id='l3_' + map_id, title=title, display_title=display, number=300 + (number or 9), tier=tier,
                  size=[w, h], style=style or 'hand', codes=CODES, scene_path=SCENE_DIR + 'layer3_%s.tscn' % map_id,
                  encounter_path=CONFIG_DIR + 'battle_layer3_%s.tres' % map_id)
    if map_id in USER_OWNED:
        d = user_layout(spec)
        d.pop('tiles')
        # Hand-made maps only take their waves from here (waves_only bake); scene, garrisons and routes stay as saved.
        common.update(d, user_owned=True, keep_tiles=True, ground=[], walls=sorted([list(c) for c in d['walls']]),
                      waves=wave_slots(map_id, tier, len(d['blue'])), decor=[])
        return common
    tiles, walls, red, blue, offsets, player, exits, checkpoints, routes, garrisons, platforms = place(map_id, style, tier, w, h, platform_count, rng)
    open_cells = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)} - walls
    decor = []
    edge_solids = sorted(c for c in walls if 0 < c[0] < w - 1 and 0 < c[1] < h - 1 and (c[0], c[1] + 1) in open_cells)
    rng.shuffle(edge_solids)
    for x, y in edge_solids[:10]:
        decor.append([x, y, rng.choice([2, 3, 4, 5])])
    waves = wave_slots(map_id, tier, len(blue))
    ground = [[x, y, t[0], t[1], t[2]] for (x, y), t in sorted(tiles.items())]
    common.update(user_owned=False, keep_tiles=False, ground=ground, walls=sorted([list(c) for c in walls]), red=[red],
                  blue=[dict(cell=c, offset=o) for c, o in zip(blue, offsets)], platforms=platforms, player=player, exits=exits,
                  checkpoints=checkpoints, routes=routes, waves=waves, garrisons=garrisons, decor=decor)
    return common


def validate(d):
    w, h = d['size']
    walls = {tuple(c) for c in d['walls']}
    platforms = {(x + dx, y + dy) for x, y in d['platforms'] for dx in (0, 1) for dy in (0, 1)}
    open_cells = {(x, y) for x in range(1, w - 1) for y in range(1, h - 1)} - walls - platforms
    reach = flood(wide(open_cells), tuple(d['player']))
    problems = []
    spawns = [[round(b['cell'][0] + b['offset'][0]), round(b['cell'][1] + b['offset'][1])] for b in d['blue']]
    points = d['red'] + [b['cell'] for b in d['blue']] + spawns + d['exits'] + list(d['checkpoints'].values()) + [g[2] for g in d['garrisons']]
    loose = flood(open_cells, tuple(d['player']))
    for point in points:
        if tuple(point) not in reach:
            # Hand-made maps: a marker beside a narrow passage only needs to be walkable.
            if not (d['user_owned'] and tuple(point) in loose):
                problems.append('unreachable %s' % point)
    if not d['user_owned'] and len(d['platforms']) < 3:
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
                                 ('l3_event_workshop', '整备所', 'event'), ('l3_event_drink', '饮料机', 'event'), ('l3_event_scout', '先行一步', 'event')]:
        rooms.append({'id': room_id, 'title': title, 'tier': tier, 'scene_path': SCENE_DIR + 'layer3_%s.tscn' % room_id[3:]})
        if room_id == 'l3_event_scout':
            ## 先行一步只在本层后段（第4房起）出现；本层先行的队员在第四层初始房归队。
            rooms[-1]['min_depth'] = 4
    rules = {'note': 'Battle-mode layer 3: start, a normal first fight, four mixed rooms, a fixed extreme room and the Boss (eight rooms). Rules follow the floor-5 route (version 3 semantics).',
             'room_count': 8, 'legacy_room_count': 8, 'final_room_tier': 'extreme', 'options': [2, 3], 'three_option_chance': 0.5, 'max_safe_options': 2,
             'required': {'shop': 1, 'event': 1, 'normal': 1}, 'caps': {'shop': 1, 'reward': 1, 'event': 2, 'normal': 3, 'hard': 2, 'extreme': 1},
             'weights': {'normal': 30, 'hard': 30, 'event': 16, 'shop': 10, 'reward': 10},
             'min_depth': {'hard': 2, 'event': 2, 'shop': 2, 'reward': 2, 'extreme': 6}}
    return {'version': 1, 'note': 'Generated by _tools/data/layer3_map_designs.py --export; scenes are hand-editable afterwards.', 'rooms': rooms, 'route_rules': rules}


def preview(d):
    """ASCII sketch: # solid, R red, B blue, P player, o platform, = grate/iron floor."""
    w, h = d['size']
    walls = {tuple(c) for c in d['walls']}
    grid = [['#' if (x, y) in walls else '.' for x in range(w)] for y in range(h)]
    for cell in d['ground']:
        if (cell[2], cell[3], cell[4]) == T['grate'] and grid[cell[1]][cell[0]] == '.':
            grid[cell[1]][cell[0]] = '='
    for x, y in d['platforms']:
        for dx in (0, 1):
            for dy in (0, 1):
                grid[y + dy][x + dx] = 'o'
    for b in d['blue']:
        grid[b['cell'][1]][b['cell'][0]] = 'B'
    for r in d['red']:
        grid[r[1]][r[0]] = 'R'
    grid[d['player'][1]][d['player'][0]] = 'P'
    return '\n'.join(''.join(row) for row in grid)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--export', action='store_true')
    parser.add_argument('--preview', action='store_true')
    args = parser.parse_args()
    designs = []
    for spec in MAPS:
        ## 固定种子出不了合格布局时按固定步长换种子重试，结果仍可复现。
        for retry in range(40):
            d = layout(spec[:-1] + (spec[-1] + retry * 1000,))
            if not validate(d)[0] or d['user_owned']:
                break
        designs.append(d)
    failed = 0
    for d in designs:
        problems, ratio = validate(d)
        failed += bool(problems)
        actors = [sum(SIZES[code] for _, code in slots) for slots in d['waves']]
        print('%-13s %-7s %-8s %sx%s open=%.0f%% red=%d blue=%d platforms=%d waves=%s %s%s' % (
            d['id'], d['tier'], d['style'], d['size'][0], d['size'][1], ratio * 100, len(d['red']), len(d['blue']), len(d['platforms']),
            actors, 'hand-made ' if d['user_owned'] else '', 'OK' if not problems else problems))
        if args.preview and not d['user_owned']:
            print(preview(d))
    if failed:
        print('LAYER3_DESIGN_FAIL: %d map(s)' % failed)
        return 1
    if args.export:
        OUT.mkdir(parents=True, exist_ok=True)
        bake = [d for d in designs if not d['user_owned']]
        bake += [{key: d[key] for key in ('id', 'room_id', 'number', 'tier', 'codes', 'blue', 'waves', 'scene_path', 'encounter_path')} | {'waves_only': True}
                 for d in designs if d['user_owned']]
        (OUT / 'bake_input.json').write_text(json.dumps(bake, ensure_ascii=False), encoding='utf-8')
        path = ROOT / 'resources' / 'config' / 'battle_layer3_rooms.json'
        path.write_text(json.dumps(registry(designs), ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
        print('exported', OUT / 'bake_input.json', 'and', path.relative_to(ROOT))
    print('LAYER3_DESIGN_PASS: %d maps' % len(designs))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
