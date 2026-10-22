"""Shared read-only geometry helpers; no whole-chapter rebuild entry point."""
from pathlib import Path




import re



from PIL import Image

ROOT = Path(__file__).resolve().parents[2]

COLS = 40

ROWS = 28

TILE = 16

WALL_LAYER = 1  # physics_layer_0：崖壁 / 障碍（World）

PLATFORM_LAYER = 16  # physics_layer_1：高台（第 5 物理层）

WASTELAND = ROOT / "resources/texture/floor3/wasteland_tiles.png"  # 128x64 = 8x4

PLATFORM_TEX = ROOT / "resources/texture/floor3/platform_tiles.png"  # 32x96 = 2x6

DYNAMIC_TEX = ROOT / "resources/texture/tiles_dynamic.png"  # 红门(16x32) + 动态装饰

TILESET = ROOT / "resources/floor3_tileset.tres"

PLATFORM_VARIANTS = ["砂岩块", "混凝土墩", "载具残骸平台"]

PLATFORM_CORNERS = [(0, 0), (1, 0), (0, 1), (1, 1)]  # 2x2 块内 (col,row) 偏移

CHECKS = 0

FAILURES = []

def check(ok: bool, label: str, detail: str = "") -> None:
    """记录一条前置断言；不过只记账不中断，便于一次报出全部问题。"""
    global CHECKS
    CHECKS += 1
    if not ok:
        FAILURES.append(label + (" | " + detail if detail else ""))

def vec(cell) -> str:
    return "Vector2(%d, %d)" % (cell[0] * TILE + TILE // 2, cell[1] * TILE + TILE // 2)

def grid_of(room) -> list:
    return [list(row) for row in room["layout"]]

def walkable(grid: set, start) -> set:
    if start not in grid:
        return set()
    seen = {start}
    stack = [start]
    while stack:
        x, y = stack.pop()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            point = (x + dx, y + dy)
            if point in grid and point not in seen:
                seen.add(point)
                stack.append(point)
    return seen

def platform_blocks(grid: list):
    """把 P 格切成 2x2 块；返回 (blocks, errors)，block = (bx, by, 贴墙邻格数)。"""
    height = len(grid)
    width = len(grid[0])
    cells = {(x, y) for y in range(height) for x in range(width) if grid[y][x] == "P"}
    seen = set()
    blocks = []
    errors = []
    for y in range(height):
        for x in range(width):
            if (x, y) not in cells or (x, y) in seen:
                continue
            if (x - 1, y) in cells or (x, y - 1) in cells:
                continue
            quad = [(x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)]
            if not all(q in cells for q in quad):
                errors.append("P 未构成完整 2x2 块，起点 %s" % ([x, y],))
                seen.add((x, y))
                continue
            seen.update(quad)
            walls = set()
            for qx, qy in quad:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    point = (qx + dx, qy + dy)
                    if point in quad:
                        continue
                    if 0 <= point[0] < width and 0 <= point[1] < height and grid[point[1]][point[0]] == "#":
                        walls.add(point)
            blocks.append((x, y, len(walls)))
    leftover = sorted(cells - seen)
    if leftover:
        errors.append("未归属的 P 格：%s" % (leftover,))
    return blocks, errors

def clear3(grid: list, x: int, y: int) -> bool:
    height = len(grid)
    width = len(grid[0])
    for by in range(y - 1, y + 2):
        for bx in range(x - 1, x + 2):
            if bx < 0 or by < 0 or bx >= width or by >= height or grid[by][bx] != ".":
                return False
    return True

def cliff_coords(grid: list, x: int, y: int):
    """崖壁四沿/四角：开口方向对着的那条边才画沿（_tools/assets/floor3_assets.py _cliff 同义）。"""
    def is_wall(px: int, py: int) -> bool:
        return 0 <= py < len(grid) and 0 <= px < len(grid[py]) and grid[py][px] == "#"

    up = not is_wall(x, y - 1)
    down = not is_wall(x, y + 1)
    left = not is_wall(x - 1, y)
    right = not is_wall(x + 1, y)
    if up and left:
        return 4, 1
    if up and right:
        return 5, 1
    if down and left:
        return 6, 1
    if down and right:
        return 7, 1
    if up:
        return 0, 1
    if down:
        return 1, 1
    if left:
        return 2, 1
    if right:
        return 3, 1
    return 1, 1

def platform_center(block, room) -> list:
    bx, by = block[0], block[1]
    return [bx * TILE + TILE, by * TILE + TILE]

def name_is_safe(name: str) -> bool:
    return bool(re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name))

def check_textures(rooms: list) -> None:
    """贴图存在 / 尺寸 / 用到的图集格不透明（对照 build_floor2_scenes.py:143 的透明格断言）。

    逐格结果聚合成每张贴图一条断言，避免断言计数被上千个像素格淹没。
    """
    for path, size, used in (
            (WASTELAND, (128, 64), None),
            (PLATFORM_TEX, (32, 96), None)):
        check(path.exists(), "贴图存在 %s" % path.name, str(path))
        if not path.exists():
            continue
        image = Image.open(path).convert("RGBA")
        check(image.size == size, "%s 尺寸 %s" % (path.name, size), str(image.size))
        transparent = []
        for row in range(image.height // TILE):
            for col in range(image.width // TILE):
                alpha = image.crop((col * TILE, row * TILE, col * TILE + TILE,
                                    row * TILE + TILE)).getextrema()[3]
                if alpha != (255, 255):
                    transparent.append((col, row, alpha))
        check(not transparent, "%s 全图集不透明（%d 格）" % (path.name, (image.width // TILE) * (image.height // TILE)),
              str(transparent[:4]))
    check(DYNAMIC_TEX.exists(), "红门贴图存在", str(DYNAMIC_TEX))
    if DYNAMIC_TEX.exists():
        image = Image.open(DYNAMIC_TEX).convert("RGBA")
        check(image.width >= TILE and image.height >= 80, "红门贴图覆盖 16x32 门与动态装饰行", str(image.size))

def check_tileset_text(text: str, report) -> None:
    """TileSet 文本级 P0 红线（C.2 / C.3）：两层物理层分工 + 高台零导航。

    前置自检与烘焙后复验共用同一份判定（report 分别是 check / vcheck）。
    """
    atlas3 = text.split('[sub_resource type="TileSetAtlasSource" id="Atlas3"]')[1].split("\n[resource]")[0]
    report("physics_layer_0/collision_layer = %d" % WALL_LAYER in text,
           "TileSet：崖壁/障碍走 physics_layer_0（World=1）")
    report("physics_layer_1/collision_layer = %d" % PLATFORM_LAYER in text,
           "TileSet：高台走 physics_layer_1（第 5 物理层=16）")
    report(text.count("physics_layer_1/polygon_0/points") == 12, "TileSet：12 个高台格都写第二物理层多边形",
           str(text.count("physics_layer_1/polygon_0/points")))
    report(text.count("physics_layer_0/polygon_0/points") == 16, "TileSet：R1 崖壁 8 + R3 障碍 8 = 16 格写第一物理层",
           str(text.count("physics_layer_0/polygon_0/points")))
    report(text.count("navigation_layer_0/polygon") == 16, "TileSet：仅 R0/R2 共 16 格带导航多边形",
           str(text.count("navigation_layer_0/polygon")))
    report("navigation_layer_0" not in atlas3, "TileSet：高台图集零导航多边形（导航空洞）")
    report("physics_layer_0" not in atlas3, "TileSet：高台图集不写第一物理层")
