"""Floor 5 map shrink and platform cover pass, applied to the authored designs in chapter5_map_designs.py.

The authored DATA keeps the original full-size coordinates. SCALE shrinks each map to 65%, 75%,
81.25% or 85% depending on its layout (see SCALE).
Rects keep at least one cell of thickness, streets of an authored street map keep their 4-cell
main width, and fixed-size bodies (props, platforms, fortresses) keep their footprint while
their anchors move. Points that land on a blocked cell are nudged to the nearest open cell
with the clearance the validator asks for. FIXES then patches what rounding cannot settle,
in the scaled coordinates, per map.

Platform cover: every high platform gets a short steel cover block on the side that faces
the enemy gates, unless walls already shield that side; cells that would touch a gate,
spawn, checkpoint or other critical point are skipped.
"""
from collections import deque
import math

# Per map, by layout: open fields shrink to 65%, mixed maps to 75%, street/corridor/line maps only to 85%
# (their 4-cell main routes would close at a deeper cut). Extreme maps field ~220 actors, so they stay at 75% or more.
# normal_1 and normal_3 were later enlarged by a quarter per side (0.65 * 1.25) to give their open fields room.
SCALE = {'normal_1': 0.8125, 'normal_2': 0.85, 'normal_3': 0.8125, 'normal_4': 0.85,
         'hard_1': 0.85, 'hard_2': 0.75, 'hard_3': 0.65, 'hard_4': 0.85,
         'extreme_1': 0.75, 'extreme_2': 0.75, 'extreme_3': 0.75}

# Per-map corrections in scaled cell coordinates: walls to add / wall rects to drop (by scaled
# rect), props to drop (by scaled (name, x, y)), point overrides. Each one reopens a 4-cell main
# route, a fortress sortie door or a vehicle spawn that rounding closed.
FIXES = {
    'normal_1': dict(drop_walls=[(36, 6, 1, 7)], walls=[(36, 5, 1, 5, 'sandstone')]),
    'normal_4': dict(drop_walls=[(5, 5, 15, 2), (1, 10, 16, 2)], walls=[(5, 5, 15, 1, 'sandstone'), (1, 10, 15, 2, 'sandstone')],
                     points={'fortress:0': (44, 20)}),
    'hard_1': dict(drop_props=[('crystal_low_1', 42, 4), ('crystal_tall_3', 38, 7)]),
    'hard_2': dict(drop_props=[('crystal_low_2', 31, 5)]),
    'hard_4': dict(drop_walls=[(10, 35, 1, 2)], drop_props=[('crystal_low_2', 26, 36)], points={'fortress:0': (23, 33), 'blue:2': (21, 34)}),
    'extreme_3': dict(drop_props=[('ruin_foundation', 33, 9)], points={'fortress:2': (22, 35)}),
    'extreme_2': dict(drop_walls=[(16, 4, 11, 1)], walls=[(16, 5, 11, 1, 'sandstone')], drop_props=[('wreck_barricade', 13, 19)]),
    'normal_2': dict(points={'fortress:0': (44, 22)}),
}


def _p(v, f):
    return int(math.floor((v + 0.5) * f))


def _span(x, w, f, keep=1):
    x0 = int(round(x * f))
    x1 = int(round((x + w) * f))
    return x0, max(keep, x1 - x0)


def _rect(r, f, keep=1):
    x, y, w, h, *rest = r
    x0, w1 = _span(x, w, f, min(w, keep))
    y0, h1 = _span(y, h, f, min(h, keep))
    return (x0, y0, max(1, w1), max(1, h1), *rest)


def scale_design(d, f):
    """Return a new design dict with every coordinate shrunk by f."""
    s = dict(d)
    w, h = d['size']
    s['size'] = [int(round(w * f)), int(round(h * f))]
    s['scale'] = f
    s['zones'] = [_rect(z, f) for z in d.get('zones', [])]
    if 'floors' in d:
        s['floors'] = [_rect(r, f, keep=4) for r in d['floors']]
    s['walls'] = [_rect(r, f) for r in d['walls']]
    s['props'] = [(name, _p(x, f), _p(y, f)) for name, x, y in d['props']]
    s['red'] = [[_p(x, f), _p(y, f)] for x, y in d['red']]
    s['blue'] = [dict(g, cell=[_p(g['cell'][0], f), _p(g['cell'][1], f)]) for g in d['blue']]
    s['platforms'] = [[int(round((x + 1) * f)) - 1, int(round((y + 1) * f)) - 1] for x, y in d['platforms']]
    s['fortresses'] = [(fid, kind, int(round((x + 2) * f)) - 2, int(round((y + 1.5) * f - 1.5)), facing, guard)
                       for fid, kind, x, y, facing, guard in d['fortresses']]
    s['checkpoints'] = {k: [_p(x, f), _p(y, f)] for k, (x, y) in d['checkpoints'].items()}
    s['player'] = [_p(d['player'][0], f), _p(d['player'][1], f)]
    s['exits'] = [[_p(x, f), _p(y, f)] for x, y in d['exits']]
    s['supports'] = [[_p(x, f), _p(y, f)] for x, y in d['supports']]
    s['garrisons'] = [(gi, code, [_p(x, f), _p(y, f)]) for gi, code, (x, y) in d['garrisons']]
    s['decor'] = [(_p(x, f), _p(y, f), kind) for x, y, kind in d['decor']]
    fix = FIXES.get(d['id'], {})
    drop_props = {tuple(p) for p in fix.get('drop_props', [])}
    s['props'] = [p for p in s['props'] if tuple(p) not in drop_props]
    drop_walls = [tuple(r) for r in fix.get('drop_walls', [])]
    s['walls'] = [r for r in s['walls'] if tuple(r[:4]) not in drop_walls] + [tuple(r) for r in fix.get('walls', [])]
    for key, value in fix.get('points', {}).items():
        _set_point(s, key, value)
    return s


def _set_point(s, key, value):
    kind, _, rest = key.partition(':')
    if kind == 'cp':
        s['checkpoints'][rest] = list(value)
    elif kind == 'blue':
        s['blue'][int(rest)] = dict(s['blue'][int(rest)], cell=list(value))
    elif kind == 'offset':
        s['blue'][int(rest)] = dict(s['blue'][int(rest)], offset=list(value))
    elif kind == 'red':
        s['red'][int(rest)] = list(value)
    elif kind == 'platform':
        s['platforms'][int(rest)] = list(value)
    elif kind == 'fortress':
        row = list(s['fortresses'][int(rest)])
        row[2], row[3] = value
        s['fortresses'][int(rest)] = tuple(row)
    elif kind == 'support':
        s['supports'][int(rest)] = list(value)
    elif kind == 'exit':
        s['exits'][int(rest)] = list(value)
    elif kind == 'hold':
        gi, code, _ = s['garrisons'][int(rest)]
        s['garrisons'][int(rest)] = (gi, code, list(value))
    elif kind == 'player':
        s['player'] = list(value)


def _clear(cells, p, r):
    return all((p[0] + dx, p[1] + dy) in cells for dx in range(-r, r + 1) for dy in range(-r, r + 1))


def _nearest(cells, p, r, taken=()):
    """Nearest cell to p (BFS over all cells, ring by ring) with an r-radius clear square."""
    start = tuple(p)
    if start in cells and _clear(cells, start, r) and start not in taken:
        return list(start)
    best = None
    for radius in range(1, 12):
        ring = [(start[0] + dx, start[1] + dy) for dx in range(-radius, radius + 1) for dy in range(-radius, radius + 1)
                if max(abs(dx), abs(dy)) == radius]
        ring = [c for c in ring if c in cells and _clear(cells, c, r) and c not in taken]
        if ring:
            best = min(ring, key=lambda c: math.dist(c, start))
            break
    return list(best) if best else list(start)


def settle_points(s, geometry):
    """Move scaled points off blocked cells: gates/spawns/red doors need 3x3, others 1x1."""
    walkable = geometry(s)[0]
    locked = set(FIXES.get(s['id'], {}).get('points', {}))
    for i, g in enumerate(s['blue']):
        if 'blue:%d' % i not in locked:
            s['blue'][i] = dict(g, cell=_nearest(walkable, g['cell'], 1))
        g = s['blue'][i]
        spawn = (g['cell'][0] + g['offset'][0], g['cell'][1] + g['offset'][1])
        if not _clear(walkable, spawn, 1) and 'offset:%d' % i not in locked:
            options = [(dx, dy) for dx, dy in ((0, 3), (0, -3), (3, 0), (-3, 0), (0, 4), (0, -4), (4, 0), (-4, 0), (2, 2), (-2, 2), (2, -2), (-2, -2))
                       if _clear(walkable, (g['cell'][0] + dx, g['cell'][1] + dy), 1)]
            if options:
                s['blue'][i] = dict(g, offset=list(options[0]))
    for i, r in enumerate(s['red']):
        if 'red:%d' % i not in locked:
            s['red'][i] = _nearest(walkable, r, 1)
    for k in list(s['checkpoints']):
        if 'cp:' + k not in locked:
            s['checkpoints'][k] = _nearest(walkable, s['checkpoints'][k], 0)
    if 'player' not in locked:
        s['player'] = _nearest(walkable, s['player'], 0)
    taken = {tuple(s['player'])}
    for i, p in enumerate(s['exits']):
        if 'exit:%d' % i not in locked:
            s['exits'][i] = _nearest(walkable, p, 0, taken)
        taken.add(tuple(s['exits'][i]))
    for i, p in enumerate(s['supports']):
        if 'support:%d' % i not in locked:
            s['supports'][i] = _nearest(walkable, p, 0, taken)
        taken.add(tuple(s['supports'][i]))
    for i, (gi, code, hold) in enumerate(s['garrisons']):
        if 'hold:%d' % i not in locked:
            s['garrisons'][i] = (gi, code, _nearest(walkable, hold, 0))
    return s


def add_platform_cover(s, geometry):
    """Give each high platform a steel cover block on its enemy-facing side unless walls already shield it."""
    walkable, walls, props, platforms, forts = geometry(s)
    blocked = walls | props | forts
    critical = set()
    for g in s['blue']:
        cx, cy = g['cell']
        sx, sy = cx + g['offset'][0], cy + g['offset'][1]
        critical |= {(cx + dx, cy + dy) for dx in range(-2, 3) for dy in range(-2, 3)}
        critical |= {(sx + dx, sy + dy) for dx in range(-2, 3) for dy in range(-2, 3)}
    for x, y in s['red']:
        critical |= {(x + dx, y + dy) for dx in range(-2, 4) for dy in range(-2, 3)}
    points = list(s['checkpoints'].values()) + s['exits'] + s['supports'] + [h for _, _, h in s['garrisons']]
    critical |= {tuple(p) for p in points} ## Route points only need their own cell; gates/spawns keep a 5x5.
    critical |= {(s['player'][0] + dx, s['player'][1] + dy) for dx in range(-1, 2) for dy in range(-1, 2)}
    for _, _, fx, fy, facing, _ in s['fortresses']:
        vec = {'W': (-1, 0), 'E': (1, 0), 'N': (0, -1), 'S': (0, 1)}[facing]
        door = (math.floor(fx + 2 + vec[0] * 3.5), math.floor(fy + 1.5 + vec[1] * 3.5))
        critical |= {(door[0] + dx, door[1] + dy) for dx in range(-2, 3) for dy in range(-2, 3)}
    gates = [g['cell'] for g in s['blue']]
    added = []
    for px, py in s['platforms']:
        center = (px + 1, py + 1)
        enemy = (sum(g[0] for g in gates) / len(gates) - center[0], sum(g[1] for g in gates) / len(gates) - center[1])
        # Two bracket shoulders at the corners of one side: they stop oblique fire from that side while the
        # 2-cell lane straight ahead stays open, so the occupant can still shoot forward (walls block both ways).
        # Sides are tried from the most enemy-facing one; a side that already has walls/props in front counts as
        # covered, and a side whose shoulders would touch a gate, spawn or route point falls through to the next.
        length = math.hypot(*enemy) or 1.0
        sides = sorted(((1, 0), (-1, 0), (0, 1), (0, -1)), key=lambda v: -(v[0] * enemy[0] + v[1] * enemy[1]))
        cover = []
        for vx, vy in sides:
            if (vx * enemy[0] + vy * enemy[1]) / length < -0.3:
                break
            if vx:
                front_x = px + 2 if vx > 0 else px - 1
                inner_x = px + 1 if vx > 0 else px
                shoulders = [[(front_x, py - 1), (inner_x, py - 1)], [(front_x, py + 2), (inner_x, py + 2)]]
                near = {(front_x + vx * k, py + dy) for k in range(0, 3) for dy in range(-1, 3)}
            else:
                front_y = py + 2 if vy > 0 else py - 1
                inner_y = py + 1 if vy > 0 else py
                shoulders = [[(px - 1, front_y), (px - 1, inner_y)], [(px + 2, front_y), (px + 2, inner_y)]]
                near = {(px + dx, front_y + vy * k) for k in range(0, 3) for dx in range(-1, 3)}
            if near & blocked:
                break
            cover = [c for pair in shoulders if all(p in walkable and p not in critical for p in pair) for c in pair]
            if cover:
                break
        for c in cover:
            added.append((c[0], c[1], 1, 1, 'steel'))
            walkable.discard(c)
    s['walls'] = list(s['walls']) + added
    s['platform_cover'] = [list(r[:2]) for r in added]
    return s


def flood_ok(walkable, start):
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for p in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if p in walkable and p not in seen:
                seen.add(p)
                queue.append(p)
    return seen
