"""第三（战斗模式，scene/battle/layer3）、四、五层路线网络生成：把房间可走格的中轴线（或用户手绘草图的红线）拟合成正交折线，写成
`scene/<章>/<房间>_route_network.tscn` 并以 RouteNetwork 实例化进房间场景。

用法（在项目根目录）：
  python _tools/data/build_route_networks.py chapter4_normal_1 chapter5_hard_2
  python _tools/data/build_route_networks.py chapter5_hard_4 --sketch chapter5_hard_4=D:/sketch.png --force
  python _tools/data/build_route_networks.py chapter5_hard_3 --extend chapter5_hard_3=D:/loops.png

- 默认只生成尚无路线网络的房间；已有网络（可能已在编辑器手调）需加 --force 才覆盖。
- 补路：--extend 读编辑器截图上手绘的紫线，吸附可走格后追加到已有网络（断头 4 格内自动接旧路），旧节点不动。
- 草图：截图上用纯红线画路，蓝门图标用于自动标定比例与偏移；可写 `房间=图片@比例,偏移x,偏移y` 给初值。
- 生成后的折线只经过可走格、全部出生门接入、路网图连通；预览图写到 --preview 目录（默认项目树外）。
- 运行时导航见 scene/world/route_network.gd；回归 _tools/tests/chapter5/test_floor_route_networks.gd。
"""
import argparse, heapq, json, os, random, re, subprocess, sys, tempfile
from collections import deque

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GODOT = r'D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
PREVIEW = r'D:\myproject\_artifacts\route_networks'
CELL = 16
JOIN = 1.5  # 与 route_network.gd 的 JOIN_DISTANCE（24 像素）一致，单位为格。
DIRS = [(1, 0), (0, 1), (-1, 0), (0, -1)]
N8 = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)]


# ---------- 栅格工具 ----------

def shift_or(mask, radius, combine):
    h, w = mask.shape
    out = mask.copy()
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            shifted = np.zeros_like(mask)
            shifted[max(0, -dy):h + min(0, -dy), max(0, -dx):w + min(0, -dx)] = mask[max(0, dy):h + min(0, dy), max(0, dx):w + min(0, dx)]
            out = combine(out, shifted)
    return out


def erode(mask, radius):
    return shift_or(mask, radius, np.logical_and)


def thin(mask):
    """Zhang-Suen 细化。"""
    img = np.pad(mask.astype(np.uint8), 1)
    changed = True
    while changed:
        changed = False
        for step in range(2):
            p = [np.roll(np.roll(img, -dy, 0), -dx, 1) for dx, dy in [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)]]
            b = sum(p)
            seq = p + [p[0]]
            a = sum(((seq[i] == 0) & (seq[i + 1] == 1)).astype(np.uint8) for i in range(8))
            if step == 0:
                cond = (p[0] * p[2] * p[4] == 0) & (p[2] * p[4] * p[6] == 0)
            else:
                cond = (p[0] * p[2] * p[6] == 0) & (p[0] * p[4] * p[6] == 0)
            kill = (img == 1) & (b >= 2) & (b <= 6) & (a == 1) & cond
            if kill.any():
                img[kill] = 0
                changed = True
    return img[1:-1, 1:-1].astype(bool)


def neighbors8(mask, x, y):
    h, w = mask.shape
    for dx, dy in N8:
        nx, ny = x + dx, y + dy
        if 0 <= nx < w and 0 <= ny < h and mask[ny, nx]:
            yield nx, ny


def components(mask, nbrs=DIRS):
    cells = {(x, y) for y, x in zip(*np.nonzero(mask))}
    comps = []
    while cells:
        start = cells.pop()
        comp = {start}
        queue = deque([start])
        while queue:
            x, y = queue.popleft()
            for dx, dy in nbrs:
                n = (x + dx, y + dy)
                if n in cells:
                    cells.remove(n)
                    comp.add(n)
                    queue.append(n)
        comps.append(comp)
    return comps


def fill_holes(mask, area):
    """填掉双描线围出的小空洞。"""
    out = mask.copy()
    for comp in components(~mask):
        if len(comp) < area and not any(x in (0, mask.shape[1] - 1) or y in (0, mask.shape[0] - 1) for x, y in comp):
            for x, y in comp:
                out[y, x] = True
    return out


def bfs_distance(sources, shape, passable=None):
    h, w = shape
    dist = np.full(shape, 999, dtype=np.int32)
    queue = deque()
    for x, y in sources:
        dist[y, x] = 0
        queue.append((x, y))
    while queue:
        x, y = queue.popleft()
        for dx, dy in DIRS:
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h and dist[ny, nx] > dist[y, x] + 1 and (passable is None or passable[ny, nx]):
                dist[ny, nx] = dist[y, x] + 1
                queue.append((nx, ny))
    return dist


def snap(cell, *targets):
    """依次在 targets 里找离 cell 最近（半径 5 格内）的格。"""
    x0, y0 = cell
    for target in targets:
        h, w = target.shape
        best = None
        for r in range(0, 6):
            for y in range(y0 - r, y0 + r + 1):
                for x in range(x0 - r, x0 + r + 1):
                    if 0 <= x < w and 0 <= y < h and target[y, x]:
                        d = (x - x0) ** 2 + (y - y0) ** 2
                        if best is None or d < best[0]:
                            best = (d, (x, y))
            if best is not None:
                return best[1]
    return None


def line_cells(pts):
    out = []
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(n + 1):
            out.append((x0 + (x1 - x0) * i // n, y0 + (y1 - y0) * i // n))
    return out


def dedupe(pts):
    clean = []
    for p in pts:
        if not clean or clean[-1] != p:
            clean.append(p)
    out = [clean[0]]
    for k in range(1, len(clean) - 1):
        a, b, c = out[-1], clean[k], clean[k + 1]
        if a[0] == b[0] == c[0] or a[1] == b[1] == c[1]:
            continue
        out.append(b)
    if len(clean) > 1:
        out.append(clean[-1])
    return out


# ---------- 骨架 ----------

def skeleton_edges(skel):
    """8 连通骨架按端点/交叉点（交替数≠2）拆成链；每个线格只用一次，正交步优先。"""
    cells = {(x, y) for y, x in zip(*np.nonzero(skel))}
    h, w = skel.shape

    def crossings(c):
        on = [0 <= c[0] + dx < w and 0 <= c[1] + dy < h and bool(skel[c[1] + dy, c[0] + dx]) for dx, dy in N8]
        return sum(1 for i in range(8) if not on[i] and on[(i + 1) % 8])

    nodes = {c for c in cells if crossings(c) != 2}
    edges, seen, used = [], set(), set()

    def ordered(c):
        return sorted(neighbors8(skel, *c), key=lambda n: abs(n[0] - c[0]) + abs(n[1] - c[1]))

    def walk(start, nxt):
        chain = [start, nxt]
        prev, cur = start, nxt
        if cur not in nodes:
            used.add(cur)
        while cur not in nodes:
            options = [n for n in ordered(cur) if n != prev and n not in chain and (n in nodes or n not in used)]
            if not options:
                break
            prev, cur = cur, options[0]
            chain.append(cur)
            if cur not in nodes:
                used.add(cur)
        return chain

    for node in sorted(nodes):
        for n in ordered(node):
            if (node, n) in seen or (n not in nodes and n in used):
                continue
            chain = walk(node, n)
            seen.add((node, n))
            seen.add((chain[-1], chain[-2]))
            edges.append(chain)
    rest = cells - nodes - used
    while rest:
        start = min(rest)
        nodes.add(start)
        for n in ordered(start):
            if n in used:
                continue
            chain = walk(start, n)
            if chain[-1] != start and start in neighbors8(skel, *chain[-1]):
                chain.append(start)
            edges.append(chain)
            break
        rest = cells - nodes - used
    return edges


def prune(skel, keep, length):
    """剪掉短于 length 格、且不连着 keep 格（门口/检查点）的死胡同。"""
    skel = skel.copy()
    for _ in range(4):
        removed = False
        for chain in skeleton_edges(skel):
            ends = [chain[0], chain[-1]]
            degs = [len(list(neighbors8(skel, *c))) for c in ends]
            if 1 in degs and len(chain) < length and not any(c in keep for c in chain):
                for c in chain:
                    if len(list(neighbors8(skel, *c))) <= 2 or c == ends[degs.index(1)]:
                        skel[c[1], c[0]] = False
                removed = True
        if not removed:
            break
        skel = thin(skel)
    return skel


# ---------- 寻路与拟合 ----------

class Router:
    """带转弯惩罚的 Dijkstra：偏好三格宽（周围一圈都可走）的格子。"""

    def __init__(self, walk, good, wide, narrow):
        self.walk, self.good, self.wide, self.narrow = walk, good, wide, narrow

    def route(self, start, goals, turn=4.0):
        h, w = self.walk.shape
        goals = set(goals)
        best, parent = {}, {}
        heap = [(0.0, start, -1, None)]
        while heap:
            cost, cell, d, par = heapq.heappop(heap)
            key = (cell, d)
            if key in best:
                continue
            best[key] = cost
            parent[key] = par
            if cell in goals:
                path = []
                while key is not None:
                    path.append(key[0])
                    key = parent[key]
                return path[::-1]
            x, y = cell
            for nd, (dx, dy) in enumerate(DIRS):
                nx, ny = x + dx, y + dy
                if not (0 <= nx < w and 0 <= ny < h) or not self.walk[ny, nx]:
                    continue
                step = 1.0 + (self.narrow if not self.good[ny, nx] else (0.6 if not self.wide[ny, nx] else 0.0))
                if d >= 0 and nd != d:
                    step += turn
                if ((nx, ny), nd) not in best:
                    heapq.heappush(heap, (cost + step, (nx, ny), nd, key))
        return None


def corners(path):
    pts = [path[0]]
    for i in range(1, len(path) - 1):
        a, b, c = path[i - 1], path[i], path[i + 1]
        if (b[0] - a[0], b[1] - a[1]) != (c[0] - b[0], c[1] - b[1]):
            pts.append(b)
    pts.append(path[-1])
    return pts


def straighten(chain, walk, tol=1):
    """贪心正交拟合：每段都在一条可走横线/竖线的 tol 格内。"""
    def ok(axis, ref, along):
        x, y = (along, ref) if axis == 0 else (ref, along)
        return 0 <= y < walk.shape[0] and 0 <= x < walk.shape[1] and walk[y, x]
    segs, i, n = [], 0, len(chain)
    while i < n - 1:
        best = None
        for axis in (0, 1):
            for shift in (0, -1, 1):
                ref = chain[i][1 - axis] + shift
                if not ok(axis, ref, chain[i][axis]):
                    continue
                j = i
                while j + 1 < n and abs(chain[j + 1][1 - axis] - ref) <= tol and all(ok(axis, ref, a) for a in range(min(chain[j][axis], chain[j + 1][axis]), max(chain[j][axis], chain[j + 1][axis]) + 1)):
                    j += 1
                if best is None or j > best[2] or (j == best[2] and shift == 0):
                    best = (axis, ref, j)
        if best is None:
            best = (0, chain[i][1], i)
        axis, ref, j = best
        j = max(j, i + 1)
        segs.append((axis, ref, j))
        i = j
    pts = [chain[0]]
    for axis, ref, b in segs:
        prev = pts[-1]
        if axis == 0:
            pts += [(prev[0], ref), (chain[b][0], ref)]
        else:
            pts += [(ref, prev[1]), (ref, chain[b][1])]
    end, last = chain[-1], pts[-1]
    if last != end:
        pts.append((last[0], end[1]) if last[0] == end[0] or abs(last[1] - end[1]) > abs(last[0] - end[0]) else (end[0], last[1]))
        pts.append(end)
    return dedupe(pts)


def _seg_dist(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = dx * dx + dy * dy
    t = 0.0 if length == 0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / length))
    return ((a[0] + t * dx - p[0]) ** 2 + (a[1] + t * dy - p[1]) ** 2) ** 0.5


def simplify_l(pts, walk, good, dev=2.5):
    """台阶状的连续小折用一个 L 形代替：L 走三格宽的格、离原线不超过 dev 格。"""
    out, i = [pts[0]], 0
    while i < len(pts) - 1:
        best = (i + 1, [pts[i + 1]])
        for k in range(i + 2, len(pts)):
            a, b = pts[i], pts[k]
            original = line_cells(pts[i:k + 1])
            own = set(original)
            for corner in ((b[0], a[1]), (a[0], b[1])):
                shape = [a, corner, b]
                cells = line_cells(shape)
                if not all(walk[y, x] and (good[y, x] or (x, y) in own) for x, y in cells):
                    continue
                if max(min(_seg_dist(p, shape[0], shape[1]), _seg_dist(p, shape[1], shape[2])) for p in original) > dev:
                    continue
                if max(min(abs(c[0] - o[0]) + abs(c[1] - o[1]) for o in original) for c in cells) > dev:
                    continue
                best = (k, [corner, b])
                break
        out.extend(best[1])
        i = best[0]
    return dedupe(out)


def graph_components(polylines):
    """按 route_network.gd 的建图规则（顶点、交叉点、JOIN 内接驳、同段共线）求连通块。"""
    segs = [(p[i], p[i + 1]) for p in polylines for i in range(len(p) - 1)]
    nodes = []

    def node(pt):
        for i, q in enumerate(nodes):
            if abs(q[0] - pt[0]) + abs(q[1] - pt[1]) < 0.01:
                return i
        nodes.append(pt)
        return len(nodes) - 1

    for a, b in segs:
        node(a), node(b)
    for i in range(len(segs)):
        for j in range(i + 1, len(segs)):
            (a, b), (c, d) = segs[i], segs[j]
            for (p, q), (r, s) in (((a, b), (c, d)), ((c, d), (a, b))):
                if p[0] == q[0] and r[1] == s[1] and min(r[0], s[0]) <= p[0] <= max(r[0], s[0]) and min(p[1], q[1]) <= r[1] <= max(p[1], q[1]):
                    node((p[0], r[1]))
    parent = {}

    def find(x):
        parent.setdefault(x, x)
        while parent[x] != x:
            x = parent[x]
        return x

    def union(a, b):
        parent[find(a)] = find(b)

    for index, (a, b) in enumerate(segs):
        on = [i for i, q in enumerate(nodes) if _seg_dist(q, a, b) <= 0.03]
        for i in on:
            union(i, ('seg', index))
    for i, v in enumerate(nodes):
        for index, (a, b) in enumerate(segs):
            if 0.03 < _seg_dist(v, a, b) <= JOIN:
                union(i, ('seg', index))  # 接驳：端点到邻近折线的投影点也在该段上。
    groups = {}
    for i, q in enumerate(nodes):
        groups.setdefault(find(i), []).append(q)
    return sorted(groups.values(), key=len, reverse=True)


def build(room, walk, sketch=None, prune_len=6):
    """返回正交折线（格坐标）。sketch 为草图格掩码；没有草图时取三格宽可走区的中轴线。"""
    good, wide = erode(walk, 1), erode(walk, 2)
    router = Router(walk, good, wide, 3.0 if sketch is not None else 12.0)
    terminals = []
    for door in room['doors']:
        terminals.append(('door', snap((int(door['sx'] // CELL), int(door['sy'] // CELL)), good, walk)))
    for cp in room['checkpoints']:
        terminals.append(('cp', snap((int(cp['x'] // CELL), int(cp['y'] // CELL)), good, walk)))
    keep = {(c[0] + dx, c[1] + dy) for _, c in terminals if c is not None for dx in range(-3, 4) for dy in range(-3, 4)}
    base = prune(thin(fill_holes(sketch, 4)), set(), 3) if sketch is not None else prune(thin(good), keep, prune_len)
    net = np.zeros(walk.shape, dtype=bool)
    for y, x in zip(*np.nonzero(base)):
        c = (x, y) if walk[y, x] else snap((x, y), walk)
        if c is not None and abs(c[0] - x) <= 2 and abs(c[1] - y) <= 2:
            net[c[1], c[0]] = True
    for kind, cell in terminals:
        if cell is None or net[cell[1], cell[0]]:
            continue
        targets = [(x, y) for y, x in zip(*np.nonzero(net))]
        if kind == 'cp' and targets and min(abs(x - cell[0]) + abs(y - cell[1]) for x, y in targets) <= 2:
            continue
        for x, y in (router.route(cell, targets) if targets else None) or []:
            net[y, x] = True
    comps = components(net, N8)
    while len(comps) > 1:
        comps.sort(key=len, reverse=True)
        dist = bfs_distance(list(comps[0]), walk.shape, walk)
        path = router.route(min(comps[1], key=lambda c: dist[c[1], c[0]]), list(comps[0]))
        if not path:
            print('  无法连上 %d 格的孤立路段' % len(comps[1]))
            comps = [comps[0]] + comps[2:]
            continue
        for x, y in path:
            net[y, x] = True
        comps = components(net, N8)
    net = thin(net)
    if sketch is None:
        net = prune(net, keep, prune_len)
    chains = {}
    for c in skeleton_edges(net):
        if len(c) < 2 or c[0] == c[-1] and len(c) <= 8:
            continue
        group = chains.setdefault(frozenset([c[0], c[-1]]), [])
        if any(max(len(o), len(c)) <= 8 for o in group):
            if len(c) < min(len(o) for o in group):
                group[:] = [c]
            continue
        group.append(c)
    polylines = [simplify_l(straighten(c, walk), walk, good) for group in chains.values() for c in group]
    for kind, cell in terminals:
        on = {c for pts in polylines for c in line_cells(pts)}
        if kind != 'door' or cell is None or any((cell[0] + dx, cell[1] + dy) in on for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
            continue
        path = router.route(cell, list(on))
        if path:
            polylines.append(corners(path))
    for _ in range(20):
        comps = graph_components(polylines)
        if len(comps) <= 1:
            break
        main = set(comps[0])
        targets = {c for pts in polylines if any(p in main for p in pts) for c in line_cells(pts)}
        best = None
        for q in comps[1]:
            path = router.route((int(q[0]), int(q[1])), list(targets))
            if path and (best is None or len(path) < len(best)):
                best = path
        if best is None:
            print('  路网图有无法连通的分块', comps[1][:3])
            break
        polylines.append(corners(best))
    return polylines


def extend(walk, polylines, sketch):
    """在已有折线上补画草图里的新路段（通常用来把外围断头连成环）：
    草图线吸附到可走格，断头 4 格内有旧路就接上去；只返回新增折线，旧折线原样保留。"""
    good, wide = erode(walk, 1), erode(walk, 2)
    router = Router(walk, good, wide, 3.0)
    old = {c for pts in polylines for c in line_cells(pts)}
    net = np.zeros(walk.shape, dtype=bool)
    for y, x in zip(*np.nonzero(thin(fill_holes(sketch, 4)))):
        c = (x, y) if walk[y, x] else snap((x, y), walk)
        if c is not None and abs(c[0] - x) <= 2 and abs(c[1] - y) <= 2:
            net[c[1], c[0]] = True
    # 草图线断开的小缺口（笔画抖动、跨过障碍角）先在可走格上补齐。
    comps = components(net, N8)
    while len(comps) > 1:
        comps.sort(key=len, reverse=True)
        joined = False
        for i in range(1, len(comps)):
            dist = bfs_distance(list(comps[0]), walk.shape, walk)
            start = min(comps[i], key=lambda c: dist[c[1], c[0]])
            if dist[start[1], start[0]] <= 4:
                for x, y in router.route(start, list(comps[0])) or []:
                    net[y, x] = True
                joined = True
                break
        if not joined:
            break
        comps = components(net, N8)
    for comp in components(net, N8):
        ends = [c for c in comp if len([n for n in neighbors8(net, *c)]) <= 1] or [min(comp)]
        for end in ends:
            if any((end[0] + dx, end[1] + dy) in old for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
                continue
            dist = bfs_distance([end], walk.shape, walk)
            target = min(old, key=lambda c: dist[c[1], c[0]])
            if dist[target[1], target[0]] <= 4:
                for x, y in router.route(end, [target]) or []:
                    net[y, x] = True
    added = []
    for chain in skeleton_edges(thin(net)):
        if len(chain) < 2:
            continue
        near = sum(1 for c in chain if any((c[0] + dx, c[1] + dy) in old for dx in (-1, 0, 1) for dy in (-1, 0, 1)))
        if near >= 0.8 * len(chain):
            continue
        added.append(simplify_l(straighten(chain, walk), walk, good))
    return added


def read_network(path):
    """读已有路线网络场景的折线（格坐标）与原文。"""
    text = open(path, encoding='utf-8').read()
    polylines = []
    for match in re.finditer(r'points = PackedVector2Array\(([^)]*)\)', text):
        values = [int(round(float(v))) for v in match.group(1).split(',')]
        polylines.append([((values[i] - CELL // 2) // CELL, (values[i + 1] - CELL // 2) // CELL) for i in range(0, len(values), 2)])
    return polylines, text


def append_roads(name, text, start, polylines):
    """把新增折线追加为 road_NN 节点，不改动已有节点（编辑器里的手调保留）。"""
    rnd = random.Random('%s+%d' % (name, start))
    out = [text.rstrip('\n'), '']
    for i, pts in enumerate(polylines, start):
        coords = ', '.join('%d, %d' % (x * CELL + CELL // 2, y * CELL + CELL // 2) for x, y in pts)
        out += ['[node name="road_%02d" type="Line2D" parent="." unique_id=%d]' % (i, rnd.randint(1, 2 ** 31 - 1)),
                'points = PackedVector2Array(%s)' % coords, 'width = 4.0', 'default_color = Color(0.9, 0.12, 0.12, 0.7)', '']
    return '\n'.join(out)


# ---------- 草图 ----------

def sketch_mask(image_path, room, walk, guess, color='red'):
    """红线（color='purple' 时取紫线）→格掩码；用蓝门图标与蓝门坐标最小二乘标定 图片=比例×世界+偏移。"""
    im = np.asarray(Image.open(image_path).convert('RGB')).astype(int)
    r, g, b = im[..., 0], im[..., 1], im[..., 2]
    purple = (b > 150) & (g < 50) & (r > 70) & (r < 170)
    red = purple if color == 'purple' else (r > 170) & (g < 70) & (b < 70)
    # 蓝门图标：编辑器里半透明叠在沙地上也偏蓝；排除手绘紫线。
    ys, xs = np.nonzero((b - r > 50) & (b - g > 50) & ~purple)
    scale, ox, oy = guess if guess else (im.shape[1] / (walk.shape[1] * CELL), 0.0, 0.0)
    blues = [(d['x'], d['y']) for d in room['doors'] if d['blue']]
    for _ in range(3):
        src, dst = [], []
        for wx, wy in blues:
            sel = (np.abs(xs - (wx * scale + ox)) < 40 * scale) & (np.abs(ys - (wy * scale + oy)) < 40 * scale)
            if sel.sum() > 20:
                src.append((xs[sel].mean(), ys[sel].mean()))
                dst.append((wx, wy))
        if len(src) < 2:
            sys.exit('草图标定失败：找不到足够的蓝门图标，请用 房间=图片@比例,偏移x,偏移y 给初值')
        src, dst = np.array(src), np.array(dst)
        a = np.zeros((2 * len(src), 3))
        a[0::2, 0], a[0::2, 1] = dst[:, 0], 1
        a[1::2, 0], a[1::2, 2] = dst[:, 1], 1
        (scale, ox, oy), *_ = np.linalg.lstsq(a, src.reshape(-1), rcond=None)
    print('  草图标定 比例 %.3f 偏移 (%.1f, %.1f)，%d 个蓝门' % (scale, ox, oy, len(src)))
    ys, xs = np.nonzero(red)
    cx, cy = ((xs - ox) / scale // CELL).astype(int), ((ys - oy) / scale // CELL).astype(int)
    ok = (cx >= 0) & (cy >= 0) & (cx < walk.shape[1]) & (cy < walk.shape[0])
    mask = np.zeros(walk.shape, dtype=bool)
    mask[cy[ok], cx[ok]] = True
    return mask


# ---------- 输出 ----------

def scene_dir(name):
    """房间场景目录（相对 scene/），战斗专用图按所在层归档。"""
    prefix = name.split('_', 1)[0]
    return f'battle/{prefix}' if prefix.startswith('layer') else prefix


def network_scene(name, polylines):
    rnd = random.Random(name)
    out = ['[gd_scene format=4]', '', '[node name="RouteNetwork" type="Node2D" unique_id=%d]' % rnd.randint(1, 2 ** 31 - 1), 'z_index = 20', '']
    for i, pts in enumerate(polylines):
        coords = ', '.join('%d, %d' % (x * CELL + CELL // 2, y * CELL + CELL // 2) for x, y in pts)
        out += ['[node name="road_%02d" type="Line2D" parent="." unique_id=%d]' % (i, rnd.randint(1, 2 ** 31 - 1)),
                'points = PackedVector2Array(%s)' % coords, 'width = 4.0', 'default_color = Color(0.9, 0.12, 0.12, 0.7)', '']
    return '\n'.join(out)


def install(scene_path, network_res):
    """房间场景里还没有 RouteNetwork 时追加外部场景引用与实例节点（保留原换行风格）。"""
    raw = open(scene_path, 'rb').read().decode('utf-8')
    newline = '\r\n' if '\r\n' in raw else '\n'
    text = raw.replace('\r\n', '\n')
    if 'name="RouteNetwork"' in text:
        return False
    lines = text.rstrip('\n').split('\n')
    last_ext = max(i for i, line in enumerate(lines) if line.startswith('[ext_resource'))
    lines.insert(last_ext + 1, '[ext_resource type="PackedScene" path="%s" id="route_network"]' % network_res)
    match = re.match(r'(\[gd_scene[^\]]*load_steps=)(\d+)', lines[0])
    if match:
        lines[0] = lines[0].replace(match.group(0), match.group(1) + str(int(match.group(2)) + 1), 1)
    uid = ' unique_id=%d' % random.Random(scene_path).randint(1, 2 ** 31 - 1) if 'unique_id=' in text else ''
    node = ['[node name="RouteNetwork" parent="."%s instance=ExtResource("route_network")]' % uid, '']
    conn = next((i for i, line in enumerate(lines) if line.startswith('[connection')), None)
    if conn is None:
        lines += [''] + node[:1]
    else:
        lines[conn:conn] = node
    open(scene_path, 'wb').write(('\n'.join(lines) + '\n').replace('\n', newline).encode('utf-8'))
    return True


def preview(path, room, walk, polylines, sketch=None, scale=8):
    h, w = walk.shape
    cor = np.zeros(walk.shape, dtype=bool)
    for x, y in (c for pts in polylines for c in line_cells(pts)):
        cor[max(0, y - 1):y + 2, max(0, x - 1):x + 2] = True
    img = Image.new('RGB', (w * scale, h * scale))
    draw = ImageDraw.Draw(img)
    for y in range(h):
        for x in range(w):
            col = (240, 200, 120) if cor[y, x] and walk[y, x] else ((205, 205, 195) if walk[y, x] else (60, 60, 66))
            draw.rectangle([x * scale, y * scale, x * scale + scale - 1, y * scale + scale - 1], fill=col)
    if sketch is not None:
        for y, x in zip(*np.nonzero(sketch)):
            draw.rectangle([x * scale + 2, y * scale + 2, x * scale + scale - 3, y * scale + scale - 3], fill=(110, 90, 240))
    for pts in polylines:
        draw.line([(x * scale + scale // 2, y * scale + scale // 2) for x, y in pts], fill=(220, 30, 30), width=2)
    for door in room['doors']:
        x, y = door['sx'] / CELL * scale, door['sy'] / CELL * scale
        draw.rectangle([x - 4, y - 4, x + 4, y + 4], outline=(30, 60, 230) if door['blue'] else (230, 30, 30), width=2)
        draw.text((x + 5, y - 5), str(door['id']), fill=(0, 0, 0))
    img.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('rooms', nargs='+', help='房间名，如 chapter4_normal_1')
    parser.add_argument('--sketch', action='append', default=[], help='房间=图片[@比例,偏移x,偏移y]')
    parser.add_argument('--extend', action='append', default=[], help='房间=图片[@比例,偏移x,偏移y]：已有网络上追加草图里的紫线')
    parser.add_argument('--force', action='store_true', help='覆盖已有路线网络')
    parser.add_argument('--preview', default=PREVIEW, help='预览图目录（项目树外）')
    parser.add_argument('--godot', default=GODOT)
    options = parser.parse_args()
    sketches, extensions = {}, {}
    for items, store in ((options.sketch, sketches), (options.extend, extensions)):
        for item in items:
            room, _, rest = item.partition('=')
            image, _, guess = rest.partition('@')
            store[room] = (image, tuple(float(v) for v in guess.split(',')) if guess else None)
    scenes = {name: 'res://scene/%s/%s.tscn' % (scene_dir(name), name) for name in options.rooms}
    todo = [n for n in options.rooms if n in extensions or options.force or not os.path.exists(os.path.join(ROOT, 'scene', scene_dir(n), n + '_route_network.tscn'))]
    if not todo:
        print('全部房间已有路线网络；需要重生成请加 --force')
        return
    dump_path = os.path.join(tempfile.gettempdir(), 'route_rooms.json')
    subprocess.run([options.godot, '--headless', '--path', ROOT, '--script', 'res://_tools/data/dump_route_rooms.gd', '--', dump_path] + [scenes[n] for n in todo], check=True, capture_output=True)
    dump = json.load(open(dump_path, encoding='utf-8'))
    os.makedirs(options.preview, exist_ok=True)
    for name in todo:
        room = dump[scenes[name]]
        walk = np.array([[c == '.' for c in row] for row in room['rows']], dtype=bool)
        chapter = scene_dir(name)
        network_file = os.path.join(ROOT, 'scene', chapter, name + '_route_network.tscn')
        if name in extensions:
            polylines, text = read_network(network_file)
            sketch = sketch_mask(extensions[name][0], room, walk, extensions[name][1], 'purple')
            added = extend(walk, polylines, sketch)
            if len(graph_components(polylines + added)) > 1:
                print('  警告：追加后路网图不连通')
            open(network_file, 'w', encoding='utf-8', newline='\n').write(append_roads(name, text, len(polylines), added))
            preview(os.path.join(options.preview, name + '.png'), room, walk, polylines + added, sketch)
            print('%s：追加 %d 条折线 %s' % (name, len(added), added))
            continue
        sketch =sketch_mask(sketches[name][0], room, walk, sketches[name][1]) if name in sketches else None
        polylines = build(room, walk, sketch)
        open(network_file, 'w', encoding='utf-8', newline='\n').write(network_scene(name, polylines))
        installed = install(os.path.join(ROOT, 'scene', chapter, name + '.tscn'), 'res://scene/%s/%s_route_network.tscn' % (chapter, name))
        preview(os.path.join(options.preview, name + '.png'), room, walk, polylines, sketch)
        print('%s：%d 条折线，%s' % (name, len(polylines), '已接入房间场景' if installed else '房间场景已有 RouteNetwork'))


if __name__ == '__main__':
    main()
