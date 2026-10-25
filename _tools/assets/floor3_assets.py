"""Chapter 3 terrain generator and approved asset QA (Pillow, offline).

Current character sheets and the clown box belong to their manifest/packing tools.
Legacy procedural character/bomb export and independent shield/rotor are retired.
Historical in-memory colour constructors remain for terrain palette compatibility.

Usage:
  python _tools/assets/floor3_assets.py --tiles     # regenerate terrain/platform only
  python _tools/assets/floor3_assets.py --qa        # validate current assets and rebuild board
  python _tools/assets/floor3_assets.py --qa-tiles  # validate terrain only
  python _tools/assets/floor3_assets.py --iou       # inspect current ground enemy silhouettes
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path
from typing import Callable

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
TEX = ROOT / "resources" / "texture" / "floor3"
ICON_DIR = ROOT / "resources" / "pickups" / "icons"
DOCS = ROOT / "docs"
METRICS = ROOT.parent / "_artifacts" / "floor3_assets" / "sprite_metrics.json"

TILE = 16
COLS, ROWS = 8, 4

# ============================ 调色板 ============================


def hx(text: str) -> tuple[int, int, int]:
    return (int(text[0:2], 16), int(text[2:4], 16), int(text[4:6], 16))


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    """两色线性混合；结果登记进派生色表，作为「调色板锁」的审计依据。

    绘画代码只允许使用锚点色 / ramp 三阶 / mix 派生色，任何硬编码杂色都会被 QA20 拦下。
    """
    colour = tuple(round(a[i] * (1.0 - t) + b[i] * t) for i in range(3))  # type: ignore[assignment]
    if colour not in DERIVED:
        DERIVED.append(colour)
    return colour  # type: ignore[return-value]


DERIVED: list[tuple[int, int, int]] = []


def dmix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    """语义别名：显式声明「这是刻意的派生色」。"""
    return mix(a, b, t)


# 浅黄沙（2026-10-05 重做）：亮阶更浅更淡、暗阶更暖更深，靠「饱和度对比」出体积而不是明度差。
# 关键约束：SAND_D1 必须保持 #7d5f2c —— 已出厂的敌人 PNG（射手弹匣 / 炮手弹药箱描边）
# 用的就是这一档，改值会让 QA20 调色板锁在「不重绘敌人」的前提下失效。
SAND = [hx(x) for x in ("f7edc2", "eadda0", "d8c37c", "bda766", "7d5f2c")]
# 灰白碎石（2026-10-05 新增）：三阶全部 V>=0.79。
# 旧实现碎石暗面 = mix(light, INK, 0.45)（PALE_D0 -> #6e6756 暖褐），一颗 3x3 碎石半颗是暖褐，
# 整片读作「深棕巧克力块」；现在本体只用灰白，体积交给「一档灰白暗面 + 沙色接触阴影 + 深描边点」。
# V>=0.79 同时也是硬纪律：天然避开 QA23/QA24 的「第二章水泥暖灰象限」(S<0.20 且 V∈[0.55,0.78])。
GRAVEL = [hx(x) for x in ("f4f4f2", "e4e5e2", "cfd0cc")]
PALE = [hx(x) for x in ("fdfaf0", "efe8d6", "d8cfb6", "b3a98e", "8a8069")]
GRAY = [hx(x) for x in ("e6e2d8", "b8b3a6", "6f6a60", "3a3730")]
INK = hx("1a1712")
HAZ_Y, HAZ_D = hx("e8c25a"), hx("2b241d")
MARK_FREE, MARK_BUSY = hx("70d9cf"), hx("ff5c3a")
E_ORB = hx("b06cff")
E_SHIELD = hx("e8e0cd")

# 静默领域图标专用（视觉复核：原「深灰环」在 16x16 下读作深色圆块，且与亮青「加盾」反差过大）
SILENCE_L0 = hx("9fe8ff")     # 环主体：中亮浅青
SILENCE_L1 = hx("e8f4ff")     # 环受光段：青白（左上光）
# 地图预览出口标记专用青：MARK_FREE 在沙底上明度贴得太近（V 0.85 vs 沙 0.79）且无描边，
# 2x 预览下读不出来（视觉复核列为最大弱项）-> 更饱和的青（S 0.48 -> 0.76）
MARK_EXIT = hx("35dccb")

SAND_L0, SAND_L1, SAND_M0, SAND_D0, SAND_D1 = SAND
PALE_L0, PALE_L1, PALE_M0, PALE_D0, PALE_D1 = PALE
GRAY_L0, GRAY_M0, GRAY_D0, GRAY_D1 = GRAY

# 资产总览图配色（2026-10-04 视觉复核：原深棕黑底 26/23/18 会系统性压低
# 「描边 #1a1712 / 近黑 / 深灰」类资产的可见度 -> 换中性灰底 + 深色分区条/卡面）
# 灰底取调色板灰系正中一档 #6f6a60：暗资产（#1a1712 描边）与亮资产（#fdfaf0 白系）两头都压得住
BOARD_BG = GRAY_D0                       # #6f6a60 中性灰底（视觉复核建议值）
BOARD_BAR = GRAY_D1                      # #3a3730 分区标题条/卡面
BOARD_TEXT = PALE_L0                     # 标题条上的浅字
BOARD_INK = INK                          # 灰底上的正文字（对灰底 3.5:1）
BOARD_DIM = mix(INK, BOARD_BG, 0.20)     # 灰底上的次级小字（(43,40,34)，对灰底 3.0:1）

# 地面基色（2026-10-05 重做「浅黄沙」后整体上移一档）：
#   旧配方 GROUND_BASE=SAND_D0(#a8843f, V=0.66) 是「中暗沙」，整图读作土黄/褐黄；
#   新配方以 SAND_M0(#d8c37c, V=0.847) 为沙地主体，亮面用更浅更淡的 SAND_L1（S 反而更低），
#   中暗只做起伏 —— 这是「浅黄」，不是「压暗到不刺眼」。
GROUND_BASE = SAND_M0
GROUND_MID = SAND_D0
GROUND_HI = SAND_L1
GROUND_HI2 = SAND_L0
# 亮闪点纪律（2026-10-04 收紧，2026-10-05 随浅黄沙重标定）：
#   * 地面峰值改用 GROUND_PEAK（SAND_L1 与沙白 PALE_L0 中混，V=0.957 但 S=0.18 = 仍是黄，
#     不是白）；GROUND_HI2（SAND_L0，S=0.215）继续不在地面出现，避免「亮片毯」；
#   * 亮闪点必须用 glint_clusters() 成簇（原 dots() 匀布单点，孤立单点占比 81%）。
#   * 真正顶住旧缺陷的是硬指标「V>=0.93 且 S<=0.20 的像素占 R0 <=5%」（QA33），
#     而不是「把整个地面压到 V<=0.80」。
GROUND_PEAK = mix(SAND_L1, PALE_L0, 0.5)
# 沙沟/车辙沟的中间深度：旧实现直接铺 SAND_D1(#7d5f2c) 满行，浅黄沙底上读作黑线。
GROUND_SHADE = mix(GROUND_MID, SAND_D1, 0.5)
GRAVEL_L, GRAVEL_B, GRAVEL_C = GRAVEL

# 敌人主色（V<=0.45，全部非沙黄）
E_BLADE = hx("6b4c2f")
E_CASTER = hx("4c4258")
E_GSW = GRAY_D0
E_ARCHER = hx("3f4a52")
E_MORTAR = hx("33302b")
E_SHIELD_BODY = GRAY_D0

# 敌方无人机机体色
# 暴鸰：2026-10-04 视觉复核「三机中机体最暗，深底上轮廓偏糊」→ 机体色上提一档
# （GRAY_D1 #3a3730 V=0.227 -> GRAY_D0 #6f6a60 V=0.435），仍保持暗机体 + 引信闪红的自爆威胁感，
# 没有改成亮红满身；机体尺寸 20x14 与翼展均不变。
D_BALOLING = GRAY_D0
D_WEILONG = hx("565043")
D_YAOGUAI = E_CASTER


def dmix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    """语义别名：显式声明「这是刻意的派生色」。"""
    return mix(a, b, t)


def ramp(base: tuple[int, int, int]) -> dict[str, tuple[int, int, int]]:
    """主色三阶（亮/基/暗）；同一 ramp 视为「本体色」，供躯干测量使用。"""
    return {"l": mix(base, PALE_L0, 0.34), "b": base, "d": mix(base, INK, 0.32)}


RAMP_BLADE = ramp(E_BLADE)
RAMP_CASTER = ramp(E_CASTER)
RAMP_GSW = ramp(E_GSW)
RAMP_ARCHER = ramp(E_ARCHER)
RAMP_MORTAR = ramp(E_MORTAR)
RAMP_SHIELD = ramp(E_SHIELD_BODY)
RAMP_DRONE_BL = ramp(D_BALOLING)
RAMP_DRONE_WL = ramp(D_WEILONG)
RAMP_DRONE_YG = ramp(D_YAOGUAI)
RAMP_SHIELD_PLATE = ramp(E_SHIELD)


def palette_entries() -> list[tuple[int, int, int]]:
    seen: list[tuple[int, int, int]] = []
    for group in (SAND, PALE, GRAY, GRAVEL):
        for colour in group:
            if colour not in seen:
                seen.append(colour)
    for extra in (INK, HAZ_Y, HAZ_D, MARK_FREE, MARK_BUSY, E_ORB, E_SHIELD, E_BLADE,
                  E_CASTER, E_ARCHER, E_MORTAR, D_WEILONG, SILENCE_L0, SILENCE_L1,
                  MARK_EXIT) + tuple(DERIVED):
        if extra not in seen:
            seen.append(extra)
    for table in (RAMP_BLADE, RAMP_CASTER, RAMP_GSW, RAMP_ARCHER, RAMP_MORTAR,
                  RAMP_SHIELD, RAMP_DRONE_BL, RAMP_DRONE_WL, RAMP_DRONE_YG, RAMP_SHIELD_PLATE):
        for colour in table.values():
            if colour not in seen:
                seen.append(colour)
    return seen


PALETTE = palette_entries()
HEX = {c: "%02x%02x%02x" % c for c in PALETTE}


def rebuild_palette() -> None:
    """绘图完成后重建调色板（含全部 mix 派生色）。"""
    global PALETTE, HEX
    PALETTE = palette_entries()
    HEX = {c: "%02x%02x%02x" % c for c in PALETTE}


def hexof(colour: tuple[int, int, int]) -> str:
    return "%02x%02x%02x" % colour


def hsv(colour: tuple[int, int, int]) -> tuple[float, float, float]:
    r, g, b = (v / 255.0 for v in colour)
    mx, mn = max(r, g, b), min(r, g, b)
    sat = 0.0 if mx == 0 else (mx - mn) / mx
    return mx, sat, mx


# ============================ 像素画布 ============================


class Grid:
    """硬边像素画布：None = 透明，其余为 RGB（alpha 恒 255）。"""

    __slots__ = ("w", "h", "px", "clipped")

    def __init__(self, w: int, h: int, fill: tuple[int, int, int] | None = None) -> None:
        self.w, self.h = w, h
        self.px: list[list[tuple[int, int, int] | None]] = [[fill] * w for _ in range(h)]
        self.clipped = False

    def put(self, x: int, y: int, colour: tuple[int, int, int] | None) -> None:
        if colour is None:
            return
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[y][x] = colour
        else:
            self.clipped = True

    def rect(self, x0: int, y0: int, x1: int, y1: int, colour: tuple[int, int, int]) -> None:
        if x0 < 0 or y0 < 0 or x1 >= self.w or y1 >= self.h:
            self.clipped = True
        for y in range(max(0, y0), min(self.h, y1 + 1)):
            for x in range(max(0, x0), min(self.w, x1 + 1)):
                self.px[y][x] = colour

    def frame_rect(self, x0: int, y0: int, x1: int, y1: int, colour: tuple[int, int, int]) -> None:
        self.rect(x0, y0, x1, y0, colour)
        self.rect(x0, y1, x1, y1, colour)
        self.rect(x0, y0, x0, y1, colour)
        self.rect(x1, y0, x1, y1, colour)

    def fill_if_none(self, x: int, y: int, colour: tuple[int, int, int]) -> None:
        if 0 <= x < self.w and 0 <= y < self.h and self.px[y][x] is None:
            self.px[y][x] = colour

    def paste(self, other: "Grid", ox: int, oy: int) -> None:
        for y in range(other.h):
            for x in range(other.w):
                colour = other.px[y][x]
                if colour is not None:
                    self.put(ox + x, oy + y, colour)

    def shifted(self, dx: int, dy: int) -> "Grid":
        out = Grid(self.w, self.h)
        out.paste(self, dx, dy)
        return out

    def outline(self, colour: tuple[int, int, int] = INK, mode: str = "br") -> None:
        """补描边。mode="br" 只在「下/右」补（光来自左上，暗边落在右下）——
        与 _head/_torso 内部明暗方向一致；同时避免四周全包一圈把 32x32 剪影整体胀大
        （实测全包描边会把六敌人最大两两剪影 IoU 从 0.51 抬到 0.59，见 docs 指标 JSON）。"""
        solid = [[self.px[y][x] is not None for x in range(self.w)] for y in range(self.h)]
        for y in range(self.h):
            for x in range(self.w):
                if solid[y][x]:
                    continue
                if mode == "br":
                    near = ((y < self.h - 1 and solid[y + 1][x])
                            or (x < self.w - 1 and solid[y][x + 1]))
                elif mode == "tl":
                    near = ((y > 0 and solid[y - 1][x]) or (x > 0 and solid[y][x - 1]))
                else:
                    near = ((x > 0 and solid[y][x - 1]) or (x < self.w - 1 and solid[y][x + 1])
                            or (y > 0 and solid[y - 1][x]) or (y < self.h - 1 and solid[y + 1][x]))
                if near:
                    self.px[y][x] = colour

    def to_image(self, opaque: bool = False) -> Image.Image:
        img = Image.new("RGBA", (self.w, self.h), (0, 0, 0, 255) if opaque else (0, 0, 0, 0))
        px = img.load()
        for y in range(self.h):
            row = self.px[y]
            for x in range(self.w):
                colour = row[x]
                if colour is not None:
                    px[x, y] = (colour[0], colour[1], colour[2], 255)
                elif opaque:
                    px[x, y] = (0, 0, 0, 0)
        return img

    def bbox(self) -> tuple[int, int, int, int] | None:
        x0 = y0 = 10 ** 6
        x1 = y1 = -1
        for y in range(self.h):
            for x in range(self.w):
                if self.px[y][x] is not None:
                    x0, y0 = min(x0, x), min(y0, y)
                    x1, y1 = max(x1, x), max(y1, y)
        return None if x1 < 0 else (x0, y0, x1, y1)


def dots(g: Grid, rng: random.Random, colour: tuple[int, int, int], count: int,
         x0: int = 0, y0: int = 0, x1: int | None = None, y1: int | None = None) -> None:
    x1 = g.w - 1 if x1 is None else x1
    y1 = g.h - 1 if y1 is None else y1
    for _ in range(count):
        g.put(rng.randint(x0, x1), rng.randint(y0, y1), colour)


def blobs(g: Grid, rng: random.Random, colour: tuple[int, int, int], count: int,
          size: int = 2, x0: int = 0, y0: int = 0, x1: int | None = None, y1: int | None = None) -> None:
    x1 = g.w - 1 if x1 is None else x1
    y1 = g.h - 1 if y1 is None else y1
    for _ in range(count):
        bx, by = rng.randint(x0, x1), rng.randint(y0, y1)
        g.rect(bx, by, bx + rng.randint(0, size - 1), by + rng.randint(0, size - 1), colour)


def pebble(g: Grid, x: int, y: int, w: int, h: int, light: tuple[int, int, int],
           dark: tuple[int, int, int], shadow: tuple[int, int, int] | None = None,
           ink: bool = True) -> None:
    """一颗碎石：亮面 + 一档暗面（右下）+ 可选「脚下 1px 接触阴影」+ 4 个深描边接触像素。

    shadow 用沙系暗色而不是近黑（2026-10-05 视觉复核）：「灰白碎石」的接地阴影本来就应该偏沙色，
    整块压 INK 会把碎石重新读成深色斑块。旧实现暗面 = mix(light, INK, 0.45)（暖褐），
    一颗 3x3 碎石半颗是暖褐 —— 这就是「深棕巧克力块」的来源。
    """
    if shadow is not None:
        g.rect(x - 1, y + h, x + w, y + h, shadow)
    g.rect(x, y, x + w - 1, y + h - 1, light)
    g.rect(x, y + h - 1, x + w - 1, y + h - 1, dark)
    g.rect(x + w - 1, y, x + w - 1, y + h - 1, dark)
    if ink:
        g.put(x - 1, y + h - 1, INK)
        g.put(x + w, y + h - 1, INK)
        g.put(x + w - 1, y + h, INK)
        g.put(x, y - 1, INK)


def glint_clusters(g: Grid, rng: random.Random, colour: tuple[int, int, int], clusters: int,
                   x0: int = 1, y0: int = 1, x1: int | None = None, y1: int | None = None,
                   spread: int = 3) -> int:
    """簇状亮闪点：每个簇心再粘 1~3 个紧邻像素，形成 2~4px 的不规则小簇。

    视觉复核（2026-10-04）：「全图普遍铺了一层亮黄/白色小闪点…不是缺绘，而是闪点过亮过匀，
    把沙地纹理盖成了亮片毯」。原实现用 dots() 均匀撒单点（孤立单点占比 81%），
    改为成簇后读作荒地碎石 / 矿晶露头。2026-10-05 重做浅黄沙后，调用方传 GROUND_PEAK
    （SAND_L1 与沙白中混，V=0.957 但 S=0.18 = 仍是黄而非白）。
    返回实际落笔像素数，便于 QA/审计核对密度。
    """
    x1 = g.w - 2 if x1 is None else x1
    y1 = g.h - 2 if y1 is None else y1
    painted = 0
    for _ in range(clusters):
        cx, cy = rng.randint(x0, x1), rng.randint(y0, y1)
        g.put(cx, cy, colour)
        painted += 1
        for _ in range(rng.randint(1, spread)):
            dx, dy = rng.choice(((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1)))
            g.put(cx + dx, cy + dy, colour)
            painted += 1
    return painted


# ============================ 瓦片：R0 地面 ============================


def _sand_base(g: Grid, rng: random.Random) -> None:
    """R0 浅黄沙基底（也用作 R3 障碍物的底色，保证拼接无缝）。

    2026-10-05 重做（上一版：2026-10-04 只把闪点降阶，沙地本体仍是中暗沙 #a8843f，整图读作土黄）：
      * 主体 GROUND_BASE = SAND_M0 #d8c37c（V=0.847，S=0.426）—— 浅黄沙本体；
      * 起伏 GROUND_HI = SAND_L1 #eadda0（V=0.918，S=0.316）—— 日晒亮面，比本体更浅也更淡；
      * 中暗沙粒 GROUND_MID = SAND_D0 #bda766（V=0.741）—— 干/潮沙对比，不再铺满暗块；
      * 深颗粒 SAND_D1 从 10 点减到 5 点（浅底上每一点都更显眼，多了就读作脏）；
      * 峰值 GROUND_PEAK（V=0.957 / S=0.18）成簇出现，占 R0 的比例由 QA33 卡在 <=5%。
    体积靠「饱和度对比」（亮面更灰、暗面更黄）而不是「明度差」，所以在 2x 预览下是浅黄，
    不会因为明度差拉开而重新变成脏斑。
    """
    g.rect(0, 0, g.w - 1, g.h - 1, GROUND_BASE)
    blobs(g, rng, mix(GROUND_HI, GROUND_BASE, .55), 4, size=3)
    dots(g, rng, mix(GROUND_MID, GROUND_BASE, .65), 5)
    glint_clusters(g, rng, GROUND_HI, 1, x0=1, y0=1, x1=g.w - 2, y1=g.h - 2)


def tile_sand_base(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    return g


def tile_sand_glint(rng: random.Random) -> Grid:
    """沙亮斑：矿晶露头——3 块不规则亮斑（核心 GROUND_PEAK + 外沿 GROUND_HI）。

    原实现是半径 4.6px 的正圆亮盘（94px 闪点 = 36.7%，全图最刺眼的一块），
    视觉复核实测 reward3a / reward3b 密度最高即来自这里。压到 ~1/3、边缘不规则，
    2026-10-05 再把核心色从「亮黄 SAND_L1」换成「更淡的 GROUND_PEAK」（S 0.18 < L1 的 0.32），
    这样浅黄沙底上的亮斑是「被晒白的沙脊」，不会读成一块纯色亮盘。
    """
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    for _ in range(1):
        cx, cy = rng.randint(4, 11), rng.randint(4, 11)
        for dy in range(-3, 4):
            for dx in range(-3, 4):
                wobble = rng.random() * 0.9            # 逐像素抖动 -> 非正圆的不规则露头
                dist = math.hypot(dx, dy) + wobble
                if dist <= 1.7:
                    g.put(cx + dx, cy + dy, GROUND_HI)
                elif dist <= 2.8:
                    g.put(cx + dx, cy + dy, mix(GROUND_MID, GROUND_BASE, .65))
    return g


def tile_sand_tracks(rng: random.Random) -> Grid:
    """沙踏痕：脚印凹坑（中暗沙）+ 2px 深核 + 抬升的沙唇（亮面）。

    旧实现整坑铺 SAND_D1（4 个脚印共 48px = 19% 近黑深色），浅黄沙底上读作一排黑点；
    现在凹坑用中暗沙 GROUND_MID、深核只留 2px，沙唇用亮面 GROUND_HI + 2px GROUND_PEAK 亮缘。
    """
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    for step in range(2):
        bx, by = 2 + step * 4, 3 + step * 3
        g.rect(bx, by, bx + 2, by + 3, GROUND_MID)
        g.rect(bx + 1, by + 1, bx + 1, by + 2, GROUND_MID)
        g.rect(bx - 1, by - 1, bx + 3, by - 1, GROUND_HI)
        g.rect(bx + 2, by - 1, bx + 3, by - 1, GROUND_HI)
    return g


def _rubble(g: Grid, rng: random.Random, count: int) -> None:
    """灰白碎石：本体只用 GRAVEL 三阶（V>=0.79），暗面不再混 INK。

    2026-10-05 视觉复核：「碎石整片读作深棕巧克力块」。原因是旧实现
    light = PALE_D0/SAND_M0/GRAY_D0、暗面 = mix(light, INK, 0.45)（暖褐 #6e6756），
    一颗 3x3 碎石有一半是暖褐；再加上浅黄沙底变亮，暖褐碎石的对比被进一步放大。
    新配方：亮面灰白（GRAVEL_L/B/C 随机）+ 一档灰白暗面 + 脚下 1px 沙色接触阴影
    （GROUND_MID）+ 4 个深描边接触像素 —— 「灰白碎石落在浅黄沙上」。
    """
    for _ in range(count):
        x, y = rng.randint(1, 12), rng.randint(2, 12)
        w, h = rng.choice([(3, 3), (3, 3), (3, 2)])
        light = rng.choice([GRAVEL_B, GRAVEL_B, GRAVEL_L, GRAVEL_C])
        dark = GRAVEL_C if light != GRAVEL_C else GRAVEL_B
        pebble(g, x, y, w, h, light, dark, shadow=mix(GROUND_MID, GROUND_BASE, .65), ink=False)


def tile_rubble_sparse(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    _rubble(g, rng, 3)
    return g


def tile_rubble_dense(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    _rubble(g, rng, 8)
    return g


def tile_hardpack_ruts(rng: random.Random) -> Grid:
    """硬质车辙：压实沙面（中暗）上两条车辙 —— 亮脊 + 车身压平的沙面 + 一条沟。

    2026-10-05：沟底从 SAND_D1（#7d5f2c，满行 16px 近黑）换成 GROUND_SHADE 中间深度，
    浅黄沙底上不再出现两条黑线；亮脊保留 GROUND_HI（浅黄最高档之一）。
    """
    g = Grid(TILE, TILE)
    g.rect(0, 0, TILE - 1, TILE - 1, GROUND_MID)
    blobs(g, rng, GROUND_BASE, 10, size=3)
    for base_y in (3, 10):
        g.rect(0, base_y - 1, TILE - 1, base_y - 2 + 1, GROUND_HI)
        g.rect(0, base_y, TILE - 1, base_y + 1, GROUND_BASE)
        g.rect(0, base_y + 2, TILE - 1, base_y + 2, GROUND_SHADE)
    glint_clusters(g, rng, GROUND_PEAK, 2, x0=1, y0=1, x1=TILE - 2, y1=TILE - 2)
    return g


def tile_rut_fork(rng: random.Random) -> Grid:
    """车辙岔口：主辙分叉成两条。沙面用压实中暗沙，辙边用 GROUND_SHADE（不再用近黑）。"""
    g = Grid(TILE, TILE)
    g.rect(0, 0, TILE - 1, TILE - 1, GROUND_MID)
    blobs(g, rng, GROUND_BASE, 10, size=3)
    g.rect(0, 7, 6, 9, GROUND_BASE)
    for step in range(7):
        g.rect(6 + step, 7 - step // 2, 6 + step, 9 - step // 2, GROUND_BASE)
        g.rect(6 + step, 7 + step // 2 + 2, 6 + step, 9 + step // 2 + 2, GROUND_BASE)
    g.rect(0, 6, 5, 6, GROUND_SHADE)
    g.rect(0, 10, 5, 10, GROUND_SHADE)
    return g


def tile_wind_ripple45(rng: random.Random) -> Grid:
    """45° 风纹：亮脊（HI）+ 半档脊肩 + 压实沙面（兜底）+ 沙沟（中暗）。

    2026-10-05 重做：沙沟原来铺 SAND_D1（#7d5f2c）——它只占 1/8 像素，但风纹是全图铺得最多的一档，
    1/8 的近黑斜线在 2x 预览里就是「地面一层脏斜纹」。现在沟底降到 GROUND_MID（中暗沙），
    整块的明度带收进浅黄区间；脊/肩/沟三级仍靠明度+饱和度同时区分（不只是明度）。
    """
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    shoulder = mix(GROUND_HI, GROUND_BASE, .7)
    trough = mix(GROUND_MID, GROUND_BASE, .75)
    for x in (3, 4, 5, 6, 10, 11):
        y = 13 - x
        g.put(x, y, shoulder)
        g.put(x, y + 1, trough)
    return g


# ============================ 瓦片：R1 崖壁 ============================


def _rock_body(g: Grid, rng: random.Random) -> None:
    body = GRAVEL_C
    shadow = mix(GRAVEL_C, GRAY_D0, 0.75)
    g.rect(0, 0, TILE - 1, TILE - 1, body)
    # Broken rock planes, not repeated full-width masonry stripes.
    for _ in range(5):
        x, y = rng.randint(0, 12), rng.randint(1, 13)
        g.rect(x, y, min(15, x + rng.randint(2, 5)), y + 1, shadow)
    blobs(g, rng, GRAVEL_C, 7, size=3)
    dots(g, rng, GRAVEL_B, 9)


CLIFF_FACE_TOP = TILE - 5  # 立面起始行：上 11 行是岩顶，下 4 行立面 + 1 行描边。


def _cliff_block(g: Grid) -> None:
    """每格崖壁自带完整块面（同第一/二/四层墙）：亮顶沿、岩顶、压暗分界、立面接缝和四周深描边。"""
    g.rect(1, 1, TILE - 2, 1, PALE_L0)
    g.rect(1, 1, 1, CLIFF_FACE_TOP - 2, PALE_L0)
    g.rect(TILE - 2, 2, TILE - 2, CLIFF_FACE_TOP - 2, GRAY_M0)
    g.rect(1, CLIFF_FACE_TOP - 1, TILE - 2, CLIFF_FACE_TOP - 1, GRAY_D0)
    g.rect(1, CLIFF_FACE_TOP, TILE - 2, TILE - 2, GRAY_M0)
    for x in (4, 10):
        g.rect(x, CLIFF_FACE_TOP + 1, x, TILE - 2, GRAY_D0)
    g.frame_rect(0, 0, TILE - 1, TILE - 1, INK)


def _cliff(edges: str, rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _rock_body(g, rng)
    _cliff_block(g)
    # 外露方向（edges）只在朝外一侧加一道沙色压边，八个槽位仍按原方向语义区分。
    if "t" in edges:
        g.rect(2, 1, TILE - 3, 1, GROUND_HI)
    if "b" in edges:
        g.rect(1, TILE - 2, TILE - 2, TILE - 2, GRAY_D1)
    if "l" in edges:
        g.rect(1, 2, 1, CLIFF_FACE_TOP - 2, GROUND_HI)
    if "r" in edges:
        g.rect(TILE - 2, 2, TILE - 2, CLIFF_FACE_TOP - 2, GRAY_D0)
    return g


# ============================ 瓦片：R2 过渡 ============================


def _warn_hatch(g: Grid, base: tuple[int, int, int] = GROUND_MID) -> None:
    g.rect(0, 0, TILE - 1, TILE - 1, base)
    for y in range(TILE):
        for x in range(TILE):
            band = (x + y) % 8
            if band < 3:
                g.put(x, y, HAZ_Y)
            elif band == 3:
                g.put(x, y, HAZ_D)


def tile_warn_floor(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _warn_hatch(g)
    dots(g, rng, GROUND_HI, 5)
    return g


def tile_warn_corner(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _warn_hatch(g)
    g.rect(0, 0, 5, 5, GROUND_BASE)
    g.rect(0, 5, 5, 5, HAZ_D)
    g.rect(5, 0, 5, 5, HAZ_D)
    g.frame_rect(0, 0, 5, 5, INK)
    dots(g, rng, GROUND_HI, 4)
    return g


def tile_warn_end(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _warn_hatch(g)
    g.rect(0, 6, TILE - 1, 9, GROUND_BASE)
    g.rect(0, 6, TILE - 1, 6, HAZ_D)
    g.rect(0, 9, TILE - 1, 9, HAZ_D)
    dots(g, rng, GROUND_HI, 4)
    return g


def tile_rut_to_sand(rng: random.Random) -> Grid:
    """车辙→沙：左半压实沙面、右半浅黄沙，交界处一条亮沙脊。辙边用 GROUND_SHADE。"""
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    for y in range(TILE):
        for x in range(TILE):
            if x < 8 - (y % 3):
                g.put(x, y, GROUND_MID)
    for base_y in (4, 11):
        g.rect(0, base_y, 9, base_y + 1, GROUND_BASE)
        g.rect(0, base_y + 2, 6, base_y + 2, GROUND_SHADE)
    for y in range(TILE):
        g.put(7 + (y % 2), y, GROUND_HI if y % 2 else GROUND_MID)
    return g


def tile_sand_to_rubble(rng: random.Random) -> Grid:
    """沙→碎石：右半压实沙面 + 灰白碎石颗粒，交界一条亮沙脊（碎石沿用 GRAVEL，全图一致）。"""
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    for y in range(TILE):
        for x in range(6 + (y % 3), TILE):
            g.put(x, y, GROUND_MID)
    for _ in range(7):
        light = rng.choice([GRAVEL_B, GRAVEL_B, GRAVEL_L, GRAVEL_C])
        dark = GRAVEL_C if light != GRAVEL_C else GRAVEL_B
        pebble(g, rng.randint(6, 12), rng.randint(1, 12), 2, 2, light, dark, shadow=GROUND_SHADE, ink=False)
    for y in range(TILE):
        g.put(5 + (y % 2), y, GROUND_HI)
    return g


def tile_supply_pad(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    g.rect(2, 2, 13, 13, GRAY_D0)
    g.rect(2, 2, 13, 2, GRAY_L0)
    g.rect(2, 13, 13, 13, GRAY_D1)
    g.frame_rect(2, 2, 13, 13, INK)
    for cx, cy in ((4, 4), (11, 4), (4, 11), (11, 11)):
        g.put(cx, cy, GRAY_L0)
    g.rect(6, 7, 9, 8, HAZ_Y)
    return g


def tile_steel_cover(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    g.rect(0, 3, TILE - 1, 12, GRAY_D0)
    g.rect(0, 3, TILE - 1, 3, GRAY_L0)
    g.rect(0, 12, TILE - 1, 12, GRAY_D1)
    g.rect(0, 3, TILE - 1, 3, GRAY_L0)
    for x in (3, 8, 13):
        g.rect(x, 2, x, 13, GRAY_D1)
        g.put(x, 5, PALE_M0)
        g.put(x, 10, PALE_M0)
    g.rect(0, 2, TILE - 1, 2, INK)
    g.rect(0, 13, TILE - 1, 13, INK)
    return g


def tile_sand_hardpack_edge(rng: random.Random) -> Grid:
    """沙-硬质脏边：上半浅黄沙，下半压实沙面，交界一条亮沙线。接缝颗粒用 GROUND_SHADE。"""
    g = Grid(TILE, TILE)
    _sand_base(g, rng)
    g.rect(0, 9, TILE - 1, TILE - 1, GROUND_MID)
    g.rect(0, 9, TILE - 1, 9, GROUND_BASE)
    for x in range(TILE):
        if x % 3 == 0:
            g.put(x, 10, GROUND_SHADE)
    dots(g, rng, GROUND_HI, 8, y0=10)
    return g


# ============================ 瓦片：R3 障碍物外观 ============================


def _obstacle_bg(g: Grid, rng: random.Random) -> None:
    _sand_base(g, rng)


def tile_rubble_pile_small(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    _rubble(g, rng, 7)
    g.rect(3, 8, 12, 13, GRAY_D0)
    g.rect(3, 8, 12, 8, GRAY_L0)
    g.rect(3, 13, 12, 13, GRAY_D1)
    g.frame_rect(3, 8, 12, 13, INK)
    _rubble(g, rng, 3)
    return g


def tile_rubble_pile_large(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(0, 3, 15, 15, PALE_D1)
    blobs(g, rng, GRAY_D1, 10, size=2)
    dots(g, rng, PALE_M0, 12)
    for y in (3, 4):
        g.rect(1, y, 14, y, PALE_D0)
    g.rect(2, 2, 13, 2, INK)
    g.rect(2, 4, 3, 11, PALE_L0)
    g.rect(11, 6, 13, 9, GRAY_D1)
    return g


def tile_broken_wall_h(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(0, 4, 15, 11, PALE_D1)
    for x in range(0, 16, 4):
        g.rect(x, 5, x + 1, 6, PALE_D0)
        g.rect(x + 2, 8, x + 3, 10, GRAY_D1)
    g.rect(0, 4, 15, 4, INK)
    g.rect(0, 11, 15, 11, INK)
    g.rect(6, 4, 7, 7, GRAY_D1)
    g.rect(9, 9, 12, 11, GRAY_D1)
    return g


def tile_broken_wall_v(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(4, 0, 11, 15, PALE_D1)
    for y in range(0, 16, 4):
        g.rect(5, y, 6, y + 1, PALE_D0)
        g.rect(8, y + 2, 10, y + 3, GRAY_D1)
    g.rect(4, 0, 4, 15, INK)
    g.rect(11, 0, 11, 15, INK)
    g.rect(4, 5, 7, 6, GRAY_D1)
    g.rect(9, 10, 11, 13, GRAY_D1)
    return g


def tile_vehicle_wreck(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(1, 3, 14, 13, GRAY_D1)
    g.rect(2, 4, 13, 7, GRAY_D0)
    g.rect(2, 4, 13, 4, GRAY_L0)
    g.rect(3, 9, 12, 11, mix(SAND_D0, GRAY_D0, 0.4))
    g.rect(4, 9, 6, 10, SAND_D0)
    g.rect(9, 10, 11, 11, SAND_D1)
    g.frame_rect(1, 3, 14, 13, INK)
    g.rect(7, 4, 8, 8, HAZ_D)
    return g


def tile_concrete_bollard(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(3, 1, 12, 14, GRAY_L0)
    g.rect(3, 1, 12, 1, GRAY_L0)
    g.rect(3, 14, 12, 14, GRAY_D0)
    g.rect(12, 1, 12, 14, GRAY_M0)
    for y in range(2, 14):
        if (y // 2) % 2 == 0:
            g.rect(3, y, 12, y, HAZ_Y)
        else:
            g.rect(3, y, 12, y, HAZ_D)
    g.rect(6, 1, 7, 2, GRAY_M0)
    g.frame_rect(3, 1, 12, 14, INK)
    return g


def tile_eroded_pillar(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(4, 0, 11, 15, PALE_D1)
    for y in range(16):
        inset = 1 if 6 <= y <= 9 else 0
        g.rect(4 + inset, y, 11 - inset, y, PALE_D1)
    g.rect(5, 0, 5, 15, PALE_L0)
    g.rect(10, 2, 10, 15, GRAY_D1)
    for y in (3, 7, 12):
        g.rect(5, y, 10, y, PALE_D0)
    g.rect(4, 0, 4, 15, INK)
    g.rect(11, 0, 11, 15, INK)
    g.rect(4, 0, 11, 0, INK)
    return g


def tile_spare(rng: random.Random) -> Grid:
    g = Grid(TILE, TILE)
    _obstacle_bg(g, rng)
    g.rect(2, 2, 13, 13, GROUND_MID)
    g.frame_rect(2, 2, 13, 13, PALE_D1)
    g.rect(4, 4, 11, 11, GROUND_BASE)
    dots(g, rng, GROUND_HI, 4)
    return g


TILE_NAMES = [
    "sand_base", "sand_glint", "sand_tracks", "rubble_sparse",
    "rubble_dense", "hardpack_ruts", "rut_fork", "wind_ripple45",
    "cliff_top", "cliff_bottom", "cliff_left", "cliff_right",
    "cliff_tl", "cliff_tr", "cliff_bl", "cliff_br",
    "warn_floor", "warn_corner", "warn_end", "rut_to_sand",
    "sand_to_rubble", "supply_pad", "steel_cover", "sand_hardpack_edge",
    "rubble_pile_small", "rubble_pile_large", "broken_wall_h", "broken_wall_v",
    "vehicle_wreck", "concrete_bollard", "eroded_pillar", "spare",
]

TILE_LABELS = [
    "沙基底", "沙亮斑", "沙踏痕", "碎石稀疏",
    "碎石密集", "硬质车辙", "车辙岔口", "45°风纹",
    "崖壁上沿", "崖壁下沿", "崖壁左沿", "崖壁右沿",
    "崖壁左上角", "崖壁右上角", "崖壁左下角", "崖壁右下角",
    "警戒地面", "警戒角", "警戒端点", "车辙→沙",
    "沙→碎石", "补给垫层", "钢板盖线", "沙-硬质脏边",
    "碎石堆小", "碎石堆大", "断墙横", "断墙竖",
    "载具残骸", "水泥墩(黄黑)", "风蚀岩柱", "备用",
]

# 供预览工具复用的地面槽位映射
GROUND_SLOTS_SAND = [0, 1, 2, 3, 4, 7]
GROUND_SLOTS_ROAD = [5, 6]
GROUND_SLOTS_HAZARD = [16, 17, 18]
R0_SLOTS = list(range(0, 8))
R2_SLOTS = list(range(16, 24))


def build_tileset() -> tuple[Image.Image, list[dict[str, object]]]:
    builders = [
        tile_sand_base, tile_sand_glint, tile_sand_tracks, tile_rubble_sparse,
        tile_rubble_dense, tile_hardpack_ruts, tile_rut_fork, tile_wind_ripple45,
        lambda r: _cliff("t", r), lambda r: _cliff("b", r), lambda r: _cliff("l", r), lambda r: _cliff("r", r),
        lambda r: _cliff("tl", r), lambda r: _cliff("tr", r), lambda r: _cliff("bl", r), lambda r: _cliff("br", r),
        tile_warn_floor, tile_warn_corner, tile_warn_end, tile_rut_to_sand,
        tile_sand_to_rubble, tile_supply_pad, tile_steel_cover, tile_sand_hardpack_edge,
        tile_rubble_pile_small, tile_rubble_pile_large, tile_broken_wall_h, tile_broken_wall_v,
        tile_vehicle_wreck, tile_concrete_bollard, tile_eroded_pillar, tile_spare,
    ]
    sheet = Image.new("RGBA", (COLS * TILE, ROWS * TILE), (0, 0, 0, 255))
    slots: list[dict[str, object]] = []
    for index, builder in enumerate(builders):
        rng = random.Random(9001 + index * 7919)
        grid = builder(rng)
        img = grid.to_image(opaque=True)
        sheet.paste(img, ((index % COLS) * TILE, (index // COLS) * TILE))
        slots.append({"index": index, "name": TILE_NAMES[index], "label": TILE_LABELS[index],
                      "col": index % COLS, "row": index // COLS})
    return sheet, slots


# ============================ 高台 3 套外观变体 ============================
# 三套必须完全一致：32x32 占用、顶面 28px + 立面 4px、同一脚印。

PLATFORM_TOP_H = 28
PLATFORM_FACE_H = 4
PLATFORM_VARIANTS = ["砂岩块", "混凝土墩", "载具残骸平台"]


def _platform_frame(g: Grid, top_colour: tuple[int, int, int],
                    face_light: tuple[int, int, int], face_dark: tuple[int, int, int]) -> None:
    g.rect(0, 0, 31, PLATFORM_TOP_H - 1, top_colour)
    g.rect(0, PLATFORM_TOP_H, 31, 31, face_dark)
    g.rect(0, PLATFORM_TOP_H, 31, PLATFORM_TOP_H, face_light)
    for x in range(1, 31, 6):
        g.rect(x, PLATFORM_TOP_H, x, 31, mix(face_dark, INK, 0.35))
    g.frame_rect(0, 0, 31, 31, INK)


def platform_variant(index: int) -> Grid:
    rng = random.Random(4200 + index * 131)
    g = Grid(32, 32)
    if index == 0:            # 砂岩块（2026-10-05：随地面重做成浅黄砂岩，不再是中暗沙台）
        _platform_frame(g, GROUND_BASE, GROUND_HI, GROUND_SHADE)
        for y in range(1, PLATFORM_TOP_H - 1):
            if y % 4 == 0:
                g.rect(1, y, 30, y, GROUND_MID)
            elif y % 4 == 2:
                g.rect(1, y, 30, y, GROUND_HI)
        # 亮斑用 GROUND_PEAK（浅黄峰值，S=0.18）；SAND_L0 继续不出现（它才是旧「白闪点」的来源）
        glint_clusters(g, rng, GROUND_PEAK, 8, x0=2, y0=2, x1=29, y1=PLATFORM_TOP_H - 3, spread=3)
        blobs(g, rng, GROUND_SHADE, 6, size=2, x0=1, y0=1, x1=30, y1=PLATFORM_TOP_H - 2)
        g.rect(6, 8, 11, 8, GROUND_SHADE)
        g.rect(18, 18, 25, 18, GROUND_SHADE)
    elif index == 1:          # 混凝土墩
        _platform_frame(g, GRAY_L0, GRAY_M0, GRAY_D1)
        blobs(g, rng, GRAY_M0, 12, size=3, x0=1, y0=1, x1=30, y1=PLATFORM_TOP_H - 2)
        blobs(g, rng, GRAY_D0, 6, size=2, x0=1, y0=1, x1=30, y1=PLATFORM_TOP_H - 2)
        g.rect(14, 2, 15, 25, GRAY_D0)
        g.rect(2, 14, 29, 15, GRAY_D0)
        g.rect(15, 15, 18, 18, GRAY_D0)
    else:                     # 载具残骸平台
        _platform_frame(g, GRAY_D0, GRAY_M0, GRAY_D1)
        g.rect(3, 3, 28, 24, GRAY_D1)
        blobs(g, rng, SAND_D0, 10, size=3, x0=3, y0=3, x1=27, y1=23)
        blobs(g, rng, SAND_D1, 5, size=2, x0=3, y0=3, x1=27, y1=23)
        g.rect(6, 6, 25, 9, GRAY_D0)
        g.rect(6, 6, 25, 6, GRAY_M0)
        g.rect(12, 13, 19, 19, mix(HAZ_D, GRAY_D1, 0.5))
        g.rect(13, 14, 18, 18, HAZ_D)
        g.rect(19, 5, 22, 7, HAZ_Y)
    return g


def build_platform_sheet() -> Image.Image:
    sheet = Image.new("RGBA", (32, 32 * 3), (0, 0, 0, 255))
    for index in range(3):
        sheet.paste(platform_variant(index).to_image(opaque=True), (0, index * 32))
    return sheet


RING_BAND = 5   # 警戒线斜纹带宽（px）；2026-10-04 视觉复核：4px 在 2x 预览下不够跳，加宽到 5px


def draw_warning_ring(img: Image.Image, x: int, y: int, size: int = 32) -> None:
    """节点统一绘制的警戒线：最外沿 1px 描边 + 内缩 1px 起 RING_BAND px 宽 45° 斜纹（周期 8px）。

    素材构建共用本函数，
    改带宽两处同时生效，不会出现「预览与总览不一致」。
    """
    px = img.load()
    for py in range(size):
        for pxx in range(size):
            edge = min(pxx, py, size - 1 - pxx, size - 1 - py)
            if edge == 0:
                colour = INK
            elif edge <= RING_BAND:
                colour = HAZ_Y if ((pxx + py) // 4) % 2 == 0 else HAZ_D
            else:
                continue
            px[x + pxx, y + py] = (colour[0], colour[1], colour[2], 255)


def draw_occupancy(img: Image.Image, x: int, y: int, size: int = 32, occupied: bool = False) -> None:
    """空置 = 四角 2x2 青点；被占用 = 四角红橙 + 中央 6x6 实心方（靠形状而非色相分辨）。

    2026-10-04 视觉复核：变体 1（混凝土墩）顶面白 V=0.902 与青点 V=0.851 只差 0.05，
    空置信号最弱。四角标记统一外扩 1px #1a1712 深描边 —— 边缘阶跃从 0.05 提到 0.75，
    白顶 / 灰顶 / 深顶三种台面上都压得住（qa_visual_audit.py --platform 可复核）。
    """
    px = img.load()
    colour = MARK_BUSY if occupied else MARK_FREE
    width, height = img.size
    for cx, cy in ((1, 1), (size - 3, 1), (1, size - 3), (size - 3, size - 3)):
        for dy in range(-1, 3):
            for dx in range(-1, 3):
                ox, oy = x + cx + dx, y + cy + dy
                if not (0 <= ox < width and 0 <= oy < height):
                    continue
                if 0 <= dx <= 1 and 0 <= dy <= 1:
                    px[ox, oy] = (colour[0], colour[1], colour[2], 255)
                else:
                    px[ox, oy] = (INK[0], INK[1], INK[2], 255)
    if occupied:
        ox, oy = (size - 6) // 2, (size - 6) // 2
        for dy in range(6):
            for dx in range(6):
                px[x + ox + dx, y + oy + dy] = (colour[0], colour[1], colour[2], 255)


# ============================ 骨骼：敌人 ============================
# 设计基线 FOOT=30，自动描边后 bbox 底 = 31；头顶描边后 head_h = 设计头高 + 1，
# total_h = 31 - head_top + 2。所有武器/附件不得高于头顶、不得低于 FOOT。

FOOT = 30

# 可调几何表：cx=身体中心列、torso_w=躯干宽、head_w=头宽。
# 这组值是 --sweep（坐标下降）+ 随机重启在「躯干 14~20 / 头高比 0.36~0.44 / 不越界」约束下，
# 以「六敌人两两剪影 IoU 最大值最小」为目标搜索出来的（搜索收敛到窄核心区间：
# 头/躯干越大，六者共享面积越多，IoU 越高）。实测最大两两 IoU = 0.536。
# 兵种辨识靠的是身高（21~30px）、头型（dome/round/square/taper/wide）、躯干收腰、
# 下半身类型（腿/法袍/重甲腿/蹲姿+两脚架/三脚底座/盾墙）、武器与主色，而非躯干宽度。
CX = {"blade": 17, "caster": 11, "greatsword": 13, "archer": 13, "mortar": 20, "shieldman": 20}
TORSO_W = {"blade": 14, "caster": 14, "greatsword": 14, "archer": 14, "mortar": 18, "shieldman": 14}
HEAD_W = {"blade": 9, "caster": 9, "greatsword": 9, "archer": 9, "mortar": 11, "shieldman": 11}
SHIELD_CX = 13   # 盾牌朝向图的坐标基准
# 头部形状 / 躯干形状变体：让轮廓线本身（而不只是位置）区分兵种
HEAD_SHAPE = {"blade": "dome", "caster": "round", "greatsword": "square",
              "archer": "taper", "mortar": "wide", "shieldman": "round"}
TORSO_TAPER = {"blade": 2, "caster": 4, "greatsword": 1, "archer": 1, "mortar": 0, "shieldman": 0}
TORSO_BULGE = {"blade": 0, "caster": 0, "greatsword": 1, "archer": 0, "mortar": 0, "shieldman": 0}


def _limb(g: Grid, x: int, y0: int, y1: int, w: int, base: tuple[int, int, int],
          dark: tuple[int, int, int]) -> None:
    g.rect(x, y0, x + w - 1, y1, base)
    g.rect(x, y1 - 1, x + w - 1, y1, dark)


def _head(g: Grid, x0: int, y0: int, x1: int, y1: int,
          r: dict[str, tuple[int, int, int]], visor: str = "slot", shape: str = "square") -> None:
    """头：矩形 + 形状变体（dome/round/taper/wide），让不同兵种的轮廓线本身不同。"""
    rows = y1 - y0
    for y in range(y0, y1 + 1):
        dy = y - y0
        left, right = x0, x1
        if shape == "dome":
            if dy == 0:
                left, right = x0 + 2, x1 - 2
            elif dy == 1:
                left, right = x0 + 1, x1 - 1
        elif shape == "round":
            if dy == 0 or dy == rows:
                left, right = x0 + 1, x1 - 1
        elif shape == "taper":
            if dy >= rows - 1:
                left, right = x0 + 1, x1 - 1
            elif dy == rows - 2:
                left, right = x0, x1
        elif shape == "wide":
            if dy == 0:
                left, right = x0 + 1, x1 - 1
            elif dy >= rows - 1:
                left, right = x0 - 1, x1 + 1
        g.rect(left, y, right, y, r["b"])
        if y == y0:
            g.rect(left, y, right, y, r["l"])
        if y == y1:
            g.rect(left, y, right, y, r["d"])
    g.rect(x0, y0, x0, y1, r["l"])
    g.rect(x1, y0, x1, y1, r["d"])
    mid = (x0 + x1) // 2
    if visor == "slot":
        g.rect(mid - 2, y0 + rows // 2, mid + 2, y0 + rows // 2 + 1, INK)
    elif visor == "hood":
        g.rect(x0, y0, x1, y0 + 2, r["d"])
        g.rect(mid - 2, y0 + 3, mid + 2, y0 + 4, INK)
    elif visor == "scope":
        g.rect(x0 + 1, y0 + 2, x1 - 1, y0 + 3, r["d"])
        g.rect(mid + 1, y0 + 2, mid + 2, y0 + 3, PALE_L0)
    elif visor == "mask":
        g.rect(x0 + 1, y0 + 3, x1 - 1, y0 + 5, r["d"])
        g.rect(x0 + 2, y0 + 4, x0 + 3, y0 + 4, HAZ_Y)
        g.rect(x1 - 3, y0 + 4, x1 - 2, y0 + 4, HAZ_Y)


def _torso(g: Grid, x0: int, y0: int, x1: int, y1: int,
           r: dict[str, tuple[int, int, int]], belt: bool = True, taper: int = 0,
           bulge: int = 0) -> None:
    """躯干：taper>0 = 向下收腰（倒梯形）；bulge>0 = 肩部外扩。"""
    rows = y1 - y0
    for y in range(y0, y1 + 1):
        dy = y - y0
        left, right = x0, x1
        if taper:
            inset = taper * (dy * 3 // max(1, rows * 2))
            left, right = x0 + inset, x1 - inset
        if bulge and dy <= 1:
            left, right = left - bulge, right + bulge
        g.rect(left, y, right, y, r["b"])
        if y == y0:
            g.rect(left, y, right, y, r["l"])
        if y == y1:
            g.rect(left, y, right, y, r["d"])
    g.rect(x0, y0, x0, y1, r["l"])
    g.rect(x1, y0, x1, y1, r["d"])
    if belt:
        g.rect(x0 + 1, y1 - 2, x1 - 1, y1 - 2, r["d"])


def enemy_blade(frame: int, shift: int) -> Grid:
    """刀兵：暗褐皮甲 + 2px 白刃；弓步突刺（整体右移，长弓步 + 右上斜刺）。"""
    g = Grid(32, 32)
    r = RAMP_BLADE
    cx = CX["blade"]
    head_top, head_h, head_w = 2, 11, HEAD_W["blade"]
    torso_top, torso_h, torso_w = 13, 9, TORSO_W["blade"]
    leg_top = 22
    # 冲锋飘带（非本体色，左侧大块独有剪影）
    sash = dmix(GRAY_D1, E_BLADE, 0.4)
    sash_hi = dmix(sash, PALE_L0, 0.3)
    for row in range(8):
        x0 = cx - 13 + row // 2
        g.rect(x0, 16 + row, x0 + 4, 16 + row, sash if row % 2 else sash_hi)
    # 白刃：2px 厚斜向上突刺（先画，躯干覆盖握持处）
    for step in range(6):
        g.rect(cx + 7 + step, 18 - step, cx + 8 + step, 19 - step, PALE_L0)
    g.rect(cx + 6, 19, cx + 7, 20, GRAY_D1)      # 护手
    g.rect(cx + 5, 18, cx + 5, 21, GRAY_D1)
    tx0, tx1 = cx - torso_w // 2, cx - torso_w // 2 + torso_w - 1
    # 弓步：前腿屈、后腿蹬，脚掌外撇
    _limb(g, tx0 + 1, leg_top, FOOT, 3, r["b"], r["d"])
    _limb(g, tx1 - 3 - shift, leg_top + (1 if frame in (1, 3) else 0), FOOT, 3, r["b"], r["d"])
    g.rect(tx0 - 1, FOOT - 1, tx0 + 3, FOOT, r["d"])
    g.rect(tx1 - 4, FOOT, tx1 + 2, FOOT, r["d"])
    _torso(g, tx0, torso_top, tx1, torso_top + torso_h - 1, r,
           taper=TORSO_TAPER["blade"], bulge=TORSO_BULGE["blade"])
    g.rect(tx0 - 1, torso_top + 2, tx0 - 1, torso_top + 6, r["d"])
    g.rect(tx1 + 1, torso_top + 2, tx1 + 1, torso_top + 6, r["d"])
    hx0 = cx - head_w // 2
    _head(g, hx0, head_top, hx0 + head_w - 1, head_top + head_h - 1, r, "slot",
          HEAD_SHAPE["blade"])
    return g.shifted(0, -shift)


def enemy_caster(frame: int, shift: int) -> Grid:
    """术士：暗紫灰法袍（无腿、宽下摆）+ 3x3 法球。身体左移。"""
    g = Grid(32, 32)
    r = RAMP_CASTER
    cx = CX["caster"]
    head_top, head_h, head_w = 7, 9, HEAD_W["caster"]
    torso_top, torso_h, torso_w = 16, 9, TORSO_W["caster"]
    # 法杖 + 法球（顶端低于头顶，避免抬高总高）
    g.rect(cx + 9, 10, cx + 10, FOOT, GRAY_D1)
    g.rect(cx + 9, 10, cx + 9, FOOT, GRAY_D0)
    g.rect(cx + 8, 10, cx + 11, 13, dmix(E_ORB, INK, 0.35))
    g.rect(cx + 9, 11, cx + 10, 12, E_ORB)
    # 悬浮符文碎片（非本体色，法系独有剪影；贴近本体，避免侵占中段公共区域）
    for ox, oy in ((cx + 8, 7), (cx - 8, 16), (cx + 8, 20)):
        g.rect(ox, oy, ox + 2, oy + 2, dmix(E_ORB, INK, 0.5))
        g.rect(ox + 1, oy + 1, ox + 1, oy + 1, E_ORB)
    rx0, rx1 = cx - torso_w // 2, cx - torso_w // 2 + torso_w - 1
    _torso(g, rx0, torso_top, rx1, torso_top + torso_h - 1, r, belt=False,
           taper=TORSO_TAPER["caster"], bulge=TORSO_BULGE["caster"])
    g.rect(rx0 + 1, torso_top + 3, rx0 + 2, FOOT - 2, mix(r["b"], INK, 0.4))
    g.rect(rx0 + 3, torso_top + 5, rx1 - 2, torso_top + 6, mix(r["b"], INK, 0.4))
    # 法袍下摆：逐行外扩成窄梯形（控制在 17px 内，避免与其它兵种中段重叠）
    for index, y in enumerate(range(torso_top + torso_h, FOOT + 1)):
        half = 3 + index
        g.rect(cx - half, y, cx + half, y, r["d"] if index % 2 else r["b"])
    hx0 = cx - head_w // 2
    _head(g, hx0, head_top, hx0 + head_w - 1, head_top + head_h - 1, r, "hood",
          HEAD_SHAPE["caster"])
    return g.shifted(0, -shift)


def enemy_greatsword(frame: int, shift: int) -> Grid:
    """大剑手：铁灰重甲（最宽肩甲）+ 右侧 20px 竖立白剑刃。身体左移。"""
    g = Grid(32, 32)
    r = RAMP_GSW
    cx = CX["greatsword"]
    head_top, head_h, head_w = 4, 10, HEAD_W["greatsword"]
    torso_top, torso_h, torso_w = 14, 9, TORSO_W["greatsword"]
    leg_top = 23
    # 背负装甲板（非本体色大块独有剪影）
    back = dmix(GRAY_D1, INK, 0.25)
    back_hi = dmix(GRAY_D1, PALE_L0, 0.3)
    g.rect(cx - 12, 12, cx - 7, 23, back)
    g.rect(cx - 12, 12, cx - 7, 12, back_hi)
    g.rect(cx - 11, 15, cx - 8, 20, dmix(back, INK, 0.35))
    # 20px 竖立白剑刃（y11..30 视觉长度 20px）+ 护手
    g.rect(cx + 12, 11, cx + 14, FOOT - 1, PALE_L0)
    g.rect(cx + 12, 11, cx + 12, FOOT - 1, PALE_M0)
    g.rect(cx + 13, 10, cx + 13, 10, PALE_L0)
    g.rect(cx + 10, 12, cx + 15, 14, GRAY_D1)
    g.rect(cx + 11, 15, cx + 13, 17, dmix(GRAY_D0, INK, 0.3))
    tx0, tx1 = cx - torso_w // 2, cx - torso_w // 2 + torso_w - 1
    _limb(g, tx0 + 2, leg_top, FOOT, 4, r["b"], r["d"])
    _limb(g, tx1 - 5, leg_top + (1 if frame in (1, 3) else 0), FOOT, 4, r["b"], r["d"])
    g.rect(tx0 + 1, FOOT, tx0 + 6, FOOT, r["d"])
    g.rect(tx1 - 7, FOOT - 1, tx1 - 2, FOOT, r["d"])
    _torso(g, tx0, torso_top, tx1, torso_top + torso_h - 1, r,
           taper=TORSO_TAPER["greatsword"], bulge=TORSO_BULGE["greatsword"])
    g.rect(tx0 - 1, torso_top, tx0 + 2, torso_top + 2, r["l"])
    g.rect(tx1 - 2, torso_top, tx1 + 1, torso_top + 2, r["l"])
    g.rect(tx0 + 3, torso_top + 3, tx1 - 3, torso_top + 4, r["d"])
    hx0 = cx - head_w // 2
    _head(g, hx0, head_top, hx0 + head_w - 1, head_top + head_h - 1, r, "slot",
          HEAD_SHAPE["greatsword"])
    g.rect(hx0 - 1, head_top, hx0 - 1, head_top + 3, r["d"])
    g.rect(hx0 + head_w, head_top, hx0 + head_w, head_top + 3, r["d"])
    return g.shifted(0, -shift)


def enemy_archer(frame: int, shift: int) -> Grid:
    """射手：暗青蓝 + 10px 枪管；全队最矮的低伏蹲姿（总高 21）+ 左侧弹匣背包 + 两脚架。"""
    g = Grid(32, 32)
    r = RAMP_ARCHER
    cx = CX["archer"]
    head_top, head_h, head_w = 11, 7, HEAD_W["archer"]
    torso_top, torso_h, torso_w = 18, 5, TORSO_W["archer"]
    leg_top = 23
    # 枪管（全长 x+4..x+10 = 7px，含枪口 8px；3px 嵌入躯干）
    g.rect(cx + 4, torso_top + 1, cx + 10, torso_top + 3, GRAY_D0)
    g.rect(cx + 4, torso_top + 1, cx + 10, torso_top + 1, GRAY_L0)
    g.rect(cx + 10, torso_top + 1, cx + 10, torso_top + 3, GRAY_D1)
    g.rect(cx + 6, torso_top, cx + 8, torso_top, GRAY_D1)
    # 背包/弹匣（非本体色，强化左侧剪影；压在腰部以下，避开与炮手躯干同高的宽带）
    pack = dmix(E_ARCHER, INK, 0.45)
    g.rect(cx - 11, torso_top + 5, cx - 8, torso_top + 12, pack)
    g.rect(cx - 11, torso_top + 5, cx - 8, torso_top + 5, dmix(E_ARCHER, PALE_L0, 0.3))
    g.rect(cx - 10, torso_top + 7, cx - 9, torso_top + 10, SAND_D1)
    # 两脚架（非本体色）
    g.rect(cx + 2, leg_top, cx + 3, FOOT, GRAY_D1)
    g.rect(cx + 9, leg_top, cx + 10, FOOT, GRAY_D1)
    tx0, tx1 = cx - torso_w // 2, cx - torso_w // 2 + torso_w - 1
    _limb(g, tx0 + 1, leg_top, FOOT, 3, r["b"], r["d"])
    _limb(g, tx1 - 3 - shift, leg_top, FOOT, 3, r["b"], r["d"])
    g.rect(tx0, FOOT, tx1, FOOT, r["d"])
    _torso(g, tx0, torso_top, tx1, torso_top + torso_h - 1, r,
           taper=TORSO_TAPER["archer"], bulge=TORSO_BULGE["archer"])
    g.rect(tx0 - 1, torso_top + 1, tx0 - 1, torso_top + 4, r["d"])
    g.rect(tx1 + 1, torso_top + 1, tx1 + 1, torso_top + 4, r["d"])
    hx0 = cx - head_w // 2
    _head(g, hx0, head_top, hx0 + head_w - 1, head_top + head_h - 1, r, "scope",
          HEAD_SHAPE["archer"])
    return g.shifted(0, -shift)


def enemy_mortar(frame: int, shift: int) -> Grid:
    """炮手：近黑重甲 + 黄黑环炮管；无腿，靠三脚架立起（细腿多空隙，剪影与法袍锥体彻底区分）。"""
    g = Grid(32, 32)
    r = RAMP_MORTAR
    cx = CX["mortar"]
    head_top, head_h, head_w = 8, 9, HEAD_W["mortar"]
    torso_top, torso_h, torso_w = 17, 9, TORSO_W["mortar"]
    base_top = torso_top + torso_h
    # 炮管：2px 厚 45° 斜置，黄黑环
    for step in range(8):
        colour = HAZ_Y if (step // 2) % 2 == 0 else HAZ_D
        g.rect(cx + 5 + step, base_top - 3 - step, cx + 5 + step, base_top - 2 - step, colour)
    g.rect(cx + 4, base_top - 4, cx + 6, base_top - 1, GRAY_D1)
    # 三脚架：三条 2px 细腿向外撇开（底座不再是整块，剪影大面积为空）
    for start, foot in ((-5, -9), (1, 1), (5, 9)):
        for step in range(base_top, FOOT + 1):
            t = (step - base_top) / float(FOOT - base_top)
            x = cx + round(start + (foot - start) * t)
            g.rect(x, step, x + 1, step, GRAY_D0 if step % 2 else GRAY_D1)
    g.rect(cx - 4, base_top, cx + 4, base_top + 1, GRAY_D1)
    g.rect(cx - 4, base_top, cx + 4, base_top, GRAY_L0)
    # 弹药箱（非本体色大块独有剪影）
    crate = dmix(GRAY_D0, SAND_D1, 0.45)
    g.rect(cx - 13, 20, cx - 8, 25, crate)
    g.rect(cx - 13, 20, cx - 8, 20, dmix(crate, PALE_L0, 0.35))
    g.rect(cx - 12, 22, cx - 9, 23, HAZ_Y)
    g.rect(cx - 13, 25, cx - 8, 25, dmix(crate, INK, 0.35))
    tx0, tx1 = cx - torso_w // 2, cx - torso_w // 2 + torso_w - 1
    _torso(g, tx0, torso_top, tx1, torso_top + torso_h - 1, r,
           taper=TORSO_TAPER["mortar"], bulge=TORSO_BULGE["mortar"])
    g.rect(tx0 + 1, torso_top + 2, tx1 - 1, torso_top + 3, r["d"])
    g.rect(cx - 3, torso_top + 5, cx + 3, torso_top + 6, HAZ_D)
    g.rect(tx0 - 1, torso_top + 6, tx0 + 1, torso_top + 8, GRAY_D1)
    g.rect(tx1 - 1, torso_top + 6, tx1 + 1, torso_top + 8, GRAY_D1)
    hx0 = cx - head_w // 2
    _head(g, hx0, head_top, hx0 + head_w - 1, head_top + head_h - 1, r, "mask",
          HEAD_SHAPE["mortar"])
    return g.shifted(0, -shift)


def enemy_shieldman(frame: int, shift: int) -> Grid:
    """Retired in-memory body constructor, retained only for palette registration."""
    g = Grid(32, 32)
    r = RAMP_SHIELD
    cx = CX["shieldman"]
    head_top, head_h, head_w = 3, 11, HEAD_W["shieldman"]
    torso_top, torso_h, torso_w = 14, 11, TORSO_W["shieldman"]
    leg_top = 25
    g.rect(cx - 10, torso_top + 1, cx - 6, torso_top + 7, GRAY_D1)   # 持盾臂（非本体色）
    tx0, tx1 = cx - torso_w // 2, cx - torso_w // 2 + torso_w - 1
    _limb(g, tx0 + 2, leg_top, FOOT, 3, r["b"], r["d"])
    _limb(g, tx1 - 4 - shift, leg_top, FOOT, 3, r["b"], r["d"])
    g.rect(tx0 + 1, FOOT, tx0 + 6, FOOT, r["d"])
    g.rect(tx1 - 7, FOOT, tx1 - 2, FOOT, r["d"])
    _torso(g, tx0, torso_top, tx1, torso_top + torso_h - 1, r,
           taper=TORSO_TAPER["shieldman"], bulge=TORSO_BULGE["shieldman"])
    g.rect(tx0 + 3, torso_top + 2, tx0 + 4, torso_top + 8, r["l"])
    g.rect(tx1 - 4, torso_top + 2, tx1 - 3, torso_top + 8, r["l"])
    g.rect(tx0 + 6, torso_top + 5, tx1 - 6, torso_top + 6, r["d"])
    hx0 = cx - head_w // 2
    _head(g, hx0, head_top, hx0 + head_w - 1, head_top + head_h - 1, r, "slot",
          HEAD_SHAPE["shieldman"])
    return g.shifted(0, -shift)


ENEMY_SPECS: dict[str, dict[str, object]] = {
    "blade": {"fn": enemy_blade, "main": E_BLADE, "label": "刀兵", "ramp": RAMP_BLADE,
              "head_top": 2, "torso_top": 13, "torso_h": 9, "cx": 18,
              "note": "暗褐皮甲 + 2px 白刃；弓步突刺，整体右移"},
    "caster": {"fn": enemy_caster, "main": E_CASTER, "label": "术士", "ramp": RAMP_CASTER,
               "head_top": 7, "torso_top": 16, "torso_h": 9, "cx": 11,
               "note": "暗紫灰法袍（无腿宽下摆）+ 3x3 法球；整体左移"},
    "greatsword": {"fn": enemy_greatsword, "main": E_GSW, "label": "大剑手", "ramp": RAMP_GSW,
                   "head_top": 4, "torso_top": 14, "torso_h": 9, "cx": 13,
                   "note": "铁灰重甲 + 20px 竖立白剑刃；肩甲最宽"},
    "archer": {"fn": enemy_archer, "main": E_ARCHER, "label": "射手", "ramp": RAMP_ARCHER,
               "head_top": 11, "torso_top": 18, "torso_h": 5, "cx": 16,
               "note": "暗青蓝 + 10px 枪管；全队最矮低伏蹲姿 + 左侧弹匣 + 两脚架"},
    "mortar": {"fn": enemy_mortar, "main": E_MORTAR, "label": "炮手", "ramp": RAMP_MORTAR,
               "head_top": 8, "torso_top": 17, "torso_h": 9, "cx": 18,
               "note": "近黑重甲 + 黄黑环炮管；无腿三脚架（细腿多空隙，剪影独特）"},
    "shieldman": {"fn": enemy_shieldman, "main": E_SHIELD_BODY, "label": "大盾哥", "ramp": RAMP_SHIELD,
                  "head_top": 3, "torso_top": 14, "torso_h": 11, "cx": 13,
                  "note": "铁灰本体（左移）+ 独立沙岩白盾 5 帧朝向"},
}
ENEMY_ORDER = ["blade", "caster", "greatsword", "archer", "mortar", "shieldman"]

# 章三阵营 = 萨卡兹（Sarkaz）；第二章才是整合运动（Reunion），两者命名不可混用。
# 贴图沿用项目既有「enemy_<阵营>_<兵种>」家族命名（对照 resources/enemies/reunion/enemy_reunion_hound.tscn、
# resources/animation/reunion/reunion_caster_frames.tres），故章三为 sarkaz_<兵种>.png。
ENEMY_FACTION = "sarkaz"


def enemy_png(name: str) -> Path:
    """章三敌人精灵表路径：sarkaz_<兵种>.png（唯一的取名入口，勿在别处拼字符串）。"""
    return TEX / ("%s_%s.png" % (ENEMY_FACTION, name))

MOVE_FRAMES = 4
DEATH_FRAME = 4


def _death_grid(spec: dict[str, object]) -> Grid:
    g = Grid(32, 32)
    r = spec["ramp"]
    assert isinstance(r, dict)
    g.rect(6, 22, 25, 29, r["b"])
    g.rect(6, 22, 25, 22, r["l"])
    g.rect(6, 29, 25, 29, r["d"])
    g.rect(14, 14, 23, 22, r["b"])
    g.rect(14, 14, 23, 14, r["l"])
    g.rect(2, 27, 6, 29, r["d"])
    g.rect(25, 26, 29, 29, r["d"])
    return g


def enemy_frames(name: str) -> list[Grid]:
    spec = ENEMY_SPECS[name]
    fn = spec["fn"]
    assert callable(fn)
    frames: list[Grid] = []
    for index in range(MOVE_FRAMES):
        shift = 1 if index in (1, 3) else 0
        grid = fn(index, shift)
        grid.outline()
        frames.append(grid)
    death = _death_grid(spec)
    death.outline()
    frames.append(death)
    return frames


def enemy_sheet(name: str) -> Image.Image:
    frames = enemy_frames(name)
    sheet = Image.new("RGBA", (32 * len(frames), 32), (0, 0, 0, 0))
    for index, grid in enumerate(frames):
        sheet.paste(grid.to_image(), (index * 32, 0))
    return sheet


def shield_frames() -> list[Grid]:
    """大盾 5 帧朝向：下(正面) / 左 / 右 / 上(背面) / 格挡。坐标对齐本体 cx=13。"""
    out: list[Grid] = []
    plate = RAMP_SHIELD_PLATE
    # 盾牌挂在本体右前方（质心偏右，和「法袍锥体」这类居中体型在剪影上分开）；
    # 偏移量随 CX["shieldman"] 一起移动，保证与本体的相对关系不变
    off = CX["shieldman"] - SHIELD_CX
    layouts = [("face", 2, 5, 12, 17), ("left", -8, 7, 6, 14),
               ("right", 9, 7, 6, 14), ("back", -2, 6, 9, 7),
               ("brace", 1, 4, 13, 19)]
    for kind, lx, y, w, h in layouts:
        # 夹在 32x32 内：本体 cx 变动时盾牌不越界（越界会被 Grid.clipped 标红）
        x = max(1, min(30 - w, lx + off))
        g = Grid(32, 32)
        g.rect(x, y, x + w - 1, y + h - 1, plate["b"])
        g.rect(x, y, x + w - 1, y, plate["l"])
        g.rect(x, y + h - 1, x + w - 1, y + h - 1, plate["d"])
        g.rect(x + w - 1, y, x + w - 1, y + h - 1, plate["d"])
        g.rect(x, y, x, y + h - 1, plate["l"])
        if kind in ("face", "brace"):
            cx0, cy0 = x + w // 2, y + h // 2
            for step in range(-9, 10):
                for thick in range(-1, 2):
                    g.put(cx0 + step, cy0 + thick, HAZ_Y if (step // 4) % 2 == 0 else HAZ_D)
            for step in range(-9, 10):
                g.put(cx0 + step, cy0 + step, HAZ_Y if (step // 4) % 2 == 0 else HAZ_D)
                g.put(cx0 + step, cy0 - step, HAZ_Y if (step // 4) % 2 == 0 else HAZ_D)
            g.rect(x + 1, y + 1, x + w - 2, y + 2, plate["l"])
            g.rect(x + 1, y + h - 3, x + w - 2, y + h - 2, plate["d"])
        elif kind == "back":
            g.rect(x, y, x + w - 1, y + 1, GRAY_D0)
            g.rect(x + 1, y + h - 1, x + w - 2, y + h - 1, GRAY_D1)
        else:
            g.rect(x, y, x + w - 1, y + 2, plate["l"])
            g.rect(x, y + h - 4, x + w - 1, y + h - 3, HAZ_D)
            g.rect(x + w // 2, y + 3, x + w // 2, y + h - 5, plate["d"])
        g.outline()
        out.append(g)
    return out


def shield_sheet() -> Image.Image:
    frames = shield_frames()
    sheet = Image.new("RGBA", (32 * len(frames), 32), (0, 0, 0, 0))
    for index, grid in enumerate(frames):
        sheet.paste(grid.to_image(), (index * 32, 0))
    return sheet


# ============================ 敌方无人机 ============================
# 机体（fuselage）严格按规格 20x14 / 24x16 / 14x10；整机剪影宽高比用于辨识。

DRONE_ACTS = {
    "baoling": {"label": "暴鸰(自爆)", "ramp": RAMP_DRONE_BL, "fuselage": (20, 14),
                "accent": MARK_BUSY, "triangle": MARK_BUSY, "aspect_target": 1.333},
    "weilong": {"label": "威龙", "ramp": RAMP_DRONE_WL, "fuselage": (24, 16),
                "accent": HAZ_Y, "triangle": HAZ_Y, "aspect_target": 1.875},
    "yaoguai": {"label": "妖怪", "ramp": RAMP_DRONE_YG, "fuselage": (14, 10),
                "accent": E_ORB, "triangle": E_ORB, "aspect_target": 0.667},
}


def _drone_triangle(g: Grid, cx: int, top: int, h: int, w: int, colour: tuple[int, int, int]) -> None:
    for row in range(h):
        half = max(0, (w // 2) * (row + 1) // h)
        g.rect(cx - half, top + row, cx + half, top + row, colour)
    g.rect(cx - w // 2, top + h - 1, cx + w // 2, top + h - 1, INK)


def _drone_rotor(g: Grid, cx: int, cy: int, span: int, boom: tuple[int, int, int]) -> None:
    g.rect(cx - span // 2, cy, cx - 1, cy, boom)
    g.rect(cx + 1, cy, cx + span // 2, cy, boom)
    g.rect(cx - span // 2, cy - 1, cx - span // 2 + 1, cy + 1, GRAY_D0)
    g.rect(cx + span // 2 - 1, cy - 1, cx + span // 2, cy + 1, GRAY_D0)


def drone_baoling(flash: bool, shift: int) -> Grid:
    """暴鸰：四旋翼自爆机。机体 20x14 @ (6,10)。闪光帧引信整体闪红。"""
    g = Grid(32, 32)
    r = RAMP_DRONE_BL
    fx, fy, fw, fh = 6, 10, 20, 14
    _drone_triangle(g, 16, 7, 3, 5, MARK_BUSY if flash else mix(MARK_BUSY, INK, 0.45))
    for span, ox, oy in ((5, 5, 8), (5, 26, 8), (5, 5, 22), (5, 26, 22)):
        _drone_rotor(g, ox, oy, span, r["d"])
    g.rect(fx, fy, fx + fw - 1, fy + fh - 1, r["b"])
    g.rect(fx, fy, fx + fw - 1, fy, r["l"])
    g.rect(fx, fy + fh - 1, fx + fw - 1, fy + fh - 1, r["d"])
    g.rect(fx, fy, fx, fy + fh - 1, r["l"])
    g.rect(fx + fw - 1, fy, fx + fw - 1, fy + fh - 1, r["d"])
    g.rect(fx + 3, fy + 3, fx + 8, fy + 5, GRAY_D0)
    g.rect(fx + 11, fy + 8, fx + 16, fy + 11, r["d"])
    fuse = PALE_L0 if flash else mix(MARK_BUSY, INK, 0.45)
    g.rect(fx + 9, fy + 2, fx + 10, fy + 3, fuse)
    if flash:
        g.rect(fx + 8, fy + 1, fx + 11, fy + 4, MARK_BUSY)
        g.rect(fx + 9, fy + 2, fx + 10, fy + 3, PALE_L0)
    g.rect(fx + 1, fy + fh - 3, fx + 2, fy + fh - 2, MARK_BUSY)
    g.rect(fx + fw - 3, fy + fh - 3, fx + fw - 2, fy + fh - 2, mix(MARK_BUSY, INK, 0.45))
    g.rect(fx + 4, fy + fh, fx + fw - 5, fy + fh, GRAY_D1)
    return g.shifted(0, -shift)


def drone_weilong(flash: bool, shift: int) -> Grid:
    """威龙：长直翼侦察机。机体 24x16 @ (4,8)。"""
    g = Grid(32, 32)
    r = RAMP_DRONE_WL
    fx, fy, fw, fh = 4, 8, 24, 16
    _drone_triangle(g, 16, 8, 3, 5, HAZ_Y)
    g.rect(1, 13, 30, 16, r["d"])          # 长直翼
    g.rect(1, 13, 30, 13, r["l"])
    g.rect(1, 16, 30, 16, mix(r["d"], INK, 0.35))
    g.rect(2, 14, 4, 15, HAZ_D)
    g.rect(27, 14, 29, 15, HAZ_D)
    g.rect(fx, fy, fx + fw - 1, fy + fh - 1, r["b"])
    g.rect(fx, fy, fx + fw - 1, fy, r["l"])
    g.rect(fx, fy + fh - 1, fx + fw - 1, fy + fh - 1, r["d"])
    g.rect(fx, fy, fx, fy + fh - 1, r["l"])
    g.rect(fx + fw - 1, fy, fx + fw - 1, fy + fh - 1, r["d"])
    g.rect(fx + 4, fy + 4, fx + 12, fy + 7, GRAY_D0)
    g.rect(fx + 5, fy + 5, fx + 8, fy + 6, HAZ_Y)
    g.rect(fx + 16, fy + 9, fx + 20, fy + 12, r["d"])
    g.rect(fx + fw - 1, fy + 6, fx + fw + 1, fy + 8, r["d"])   # 尾翼
    g.rect(fx + fw, fy + 5, fx + fw + 1, fy + 9, HAZ_D)
    return g.shifted(0, -shift)


def drone_yaoguai(flash: bool, shift: int) -> Grid:
    """妖怪：单旋翼高窄机体。机体 14x10 @ (9,15)。"""
    g = Grid(32, 32)
    r = RAMP_DRONE_YG
    fx, fy, fw, fh = 9, 15, 14, 10
    _drone_triangle(g, 16, 6, 5, 9, E_ORB)
    g.rect(15, 11, 16, 12, r["d"])
    g.rect(8, 12, 23, 14, r["d"])          # 旋翼横杆
    g.rect(8, 12, 23, 12, r["l"])
    g.rect(8, 12, 9, 14, GRAY_D0)
    g.rect(22, 12, 23, 14, GRAY_D0)
    g.rect(fx, fy, fx + fw - 1, fy + fh - 1, r["b"])
    g.rect(fx, fy, fx + fw - 1, fy, r["l"])
    g.rect(fx, fy + fh - 1, fx + fw - 1, fy + fh - 1, r["d"])
    g.rect(fx, fy, fx, fy + fh - 1, r["l"])
    g.rect(fx + fw - 1, fy, fx + fw - 1, fy + fh - 1, r["d"])
    g.rect(fx + 2, fy + 2, fx + 6, fy + 4, mix(E_ORB, INK, 0.35))
    g.rect(fx + 3, fy + 3, fx + 5, fy + 3, E_ORB)
    g.rect(fx + 9, fy + 5, fx + 11, fy + 8, r["d"])
    for x in (fx + 2, fx + fw - 4):
        g.rect(x, fy + fh, x + 1, fy + fh + 1, GRAY_D1)
    return g.shifted(0, -shift)


DRONE_FNS = {"baoling": drone_baoling, "weilong": drone_weilong, "yaoguai": drone_yaoguai}


def drone_sheet(name: str) -> Image.Image:
    fn = DRONE_FNS[name]
    sheet = Image.new("RGBA", (32 * 4, 32), (0, 0, 0, 0))
    for index in range(4):
        flash = name == "baoling" and index == 3
        shift = [0, 1, 0, 1][index]
        grid = fn(flash, shift)
        grid.outline()
        sheet.paste(grid.to_image(), (index * 32, 0))
    return sheet


def rotor_sheet() -> Image.Image:
    """共享螺旋桨：64x16 = 4 帧 16x16，24fps 播放。"""
    sheet = Image.new("RGBA", (64, 16), (0, 0, 0, 0))
    for index in range(4):
        g = Grid(16, 16)
        angle = index * math.pi / 4.0
        for arm in range(4):
            theta = angle + arm * math.pi / 2.0
            for step in range(-7, 8):
                if abs(step) < 2:
                    continue
                x = int(round(8 + step * math.cos(theta)))
                y = int(round(8 + step * math.sin(theta)))
                g.put(x, y, GRAY_D0 if step > 0 else GRAY_D1)
        g.rect(7, 7, 8, 8, GRAY_D1)
        g.outline()
        sheet.paste(g.to_image(), (index * 16, 0))
    return sheet


def drone_shadow() -> Image.Image:
    """16x8 椭圆影子（抖动两级暗色，硬边）。"""
    g = Grid(16, 8)
    for y in range(8):
        for x in range(16):
            d = ((x - 7.5) / 7.5) ** 2 + ((y - 3.5) / 3.5) ** 2
            if d <= 0.62:
                g.put(x, y, GRAY_D1)
            elif d <= 1.0 and (x + y) % 2 == 0:
                g.put(x, y, GRAY_D1)
            elif d <= 1.0:
                g.put(x, y, mix(GRAY_D1, INK, 0.4))
    return g.to_image()


# ============================ W 定时炸弹 ============================


def bomb_frames() -> list[Grid]:
    levels = [mix(HAZ_Y, INK, 0.55), HAZ_Y, mix(HAZ_Y, PALE_L0, 0.45), PALE_L0]
    out: list[Grid] = []
    for index in range(4):
        g = Grid(16, 16)
        flash = index == 3
        body = PALE_L0 if flash else GRAY_D1
        if flash:
            g.rect(2, 5, 13, 14, PALE_L0)
            g.rect(2, 5, 13, 5, PALE_L1)
            g.rect(6, 10, 9, 11, HAZ_D)
            g.rect(4, 3, 6, 4, PALE_L0)
            g.rect(7, 1, 8, 3, PALE_L0)
            g.outline()
            out.append(g)
            continue
        g.rect(2, 5, 13, 14, body)
        g.rect(2, 5, 13, 5, mix(body, PALE_L0, 0.4))
        g.rect(2, 14, 13, 14, mix(body, INK, 0.4))
        g.rect(3, 6, 4, 8, mix(body, PALE_L0, 0.25))
        g.rect(6, 10, 9, 11, HAZ_D)
        g.rect(3, 1, 6, 6, GRAY_D0)
        g.rect(4, 2, 5, 5, mix(GRAY_D0, INK, 0.3))
        fuse = levels[index]
        g.rect(7, 2, 8, 3, fuse)
        g.rect(8, 0, 9, 2, fuse)
        if index >= 2:
            g.rect(6, 1, 9, 4, fuse)
            g.rect(7, 0, 8, 0, PALE_L0 if index == 3 else fuse)
        g.outline()
        out.append(g)
    return out


def bomb_sheet() -> Image.Image:
    frames = bomb_frames()
    sheet = Image.new("RGBA", (16 * len(frames), 16), (0, 0, 0, 0))
    for index, grid in enumerate(frames):
        sheet.paste(grid.to_image(), (index * 16, 0))
    return sheet


# ============================ 指标 / 测量 ============================


def frame_boxes(sheet: Image.Image, cell: int) -> list[dict[str, object]]:
    out: list[dict[str, object]] = []
    for index in range(sheet.width // cell):
        frame = sheet.crop((index * cell, 0, (index + 1) * cell, cell))
        box = frame.getchannel("A").point(lambda a: 255 if a >= 128 else 0).getbbox()
        out.append({"frame": index, "bbox": list(box) if box else None,
                    "size": [box[2] - box[0], box[3] - box[1]] if box else None})
    return out


def measure_body(sheet: Image.Image, ramp_table: dict[str, tuple[int, int, int]],
                 torso_top: int, torso_h: int) -> dict[str, object]:
    """从成品 PNG 客观测量：头顶行、头高、总高、躯干 bbox 宽。

    本体色 = 该敌人主色三阶（不含描边），因此武器/盾/支架不会污染躯干测量。
    头高 = bbox 顶部到「本体色最长连续横段首次 >= 14」的行数（= 颈线）。
    躯干宽 = 颈线以下 head_h 行内，本体色最长连续横段的最大值（不相连的手臂/腿不计入）。
    """
    frame = sheet.crop((0, 0, 32, 32)).convert("RGBA")
    body_colours = set(ramp_table.values())
    box = frame.getchannel("A").point(lambda a: 255 if a >= 128 else 0).getbbox()
    if box is None:
        return {}
    px = frame.load()
    spans: list[tuple[int, int, int] | None] = []
    for y in range(32):
        run = best = 0
        for x in range(32):
            if px[x, y][3] > 0 and px[x, y][:3] in body_colours:
                run += 1
                best = max(best, run)
            else:
                run = 0
        spans.append((0, 0, best) if best else None)
    neck = None
    for y in range(box[1], box[3] + 1):
        span = spans[y]
        if span and span[2] >= 14:
            neck = y
            break
    head_h = (neck - box[1]) if neck is not None else 0
    total_h = box[3] - box[1]
    window = [spans[y] for y in range(torso_top, min(32, torso_top + torso_h)) if spans[y]]
    torso_w = max((s[2] for s in window), default=0)
    return {"visible_bbox": list(box), "total_h": total_h, "head_h": head_h,
            "art_center_x": round((box[0] + box[2]) / 2.0, 1),
            "head_ratio": round(head_h / total_h, 4) if total_h else 0.0,
            "torso_w": torso_w, "neck_row": neck}


def imgdata(img: Image.Image, channel: str | None = None) -> list:
    """取像素序列；Pillow>=12 走 get_flattened_data，旧版回退 getdata（避免弃用告警）。"""
    source = img.getchannel(channel) if channel else img
    getter = getattr(source, "get_flattened_data", None)
    return list(getter()) if getter else list(source.getdata())


def silhouette(sheet: Image.Image, frame: int = 0, cell: int = 32) -> set[int]:
    img = sheet.crop((frame * cell, 0, (frame + 1) * cell, cell)).convert("RGBA")
    alpha = imgdata(img, "A")
    return {i for i, value in enumerate(alpha) if value > 0}


def iou(a: set[int], b: set[int]) -> float:
    union = len(a | b)
    return len(a & b) / union if union else 1.0


def recentre(sil: set[int], cell: int = 32) -> set[int]:
    """把剪影平移到格子中心：消除「作者把角色摆在格子里的偏移」，
    只比较形状本身——玩家在场上看到的是各自居中站位的角色，这才是可区分度的真实口径。"""
    if not sil:
        return sil
    xs = [i % cell for i in sil]
    ys = [i // cell for i in sil]
    dx = cell // 2 - (min(xs) + max(xs) + 1) // 2
    dy = cell // 2 - (min(ys) + max(ys) + 1) // 2
    out: set[int] = set()
    for index in sil:
        x, y = index % cell + dx, index // cell + dy
        if 0 <= x < cell and 0 <= y < cell:
            out.add(y * cell + x)
    return out


def enemy_silhouettes(do_recentre: bool = True) -> dict[str, set[int]]:
    """Current six ground enemies, including the shield already packed in the shieldman sheet."""
    out = {name: silhouette(Image.open(enemy_png(name)).convert("RGBA"), 0)
           for name in ENEMY_ORDER}
    if do_recentre:
        out = {name: recentre(value) for name, value in out.items()}
    return out


def pairwise_iou(do_recentre: bool = True) -> tuple[float, str, str, dict[str, float]]:
    sil = enemy_silhouettes(do_recentre)
    worst = (0.0, "", "")
    table: dict[str, float] = {}
    for index, a in enumerate(ENEMY_ORDER):
        for b in ENEMY_ORDER[index + 1:]:
            value = iou(sil[a], sil[b])
            table["%s|%s" % (a, b)] = round(value, 4)
            if value > worst[0]:
                worst = (value, a, b)
    return worst[0], worst[1], worst[2], table


def max_pair_iou(do_recentre: bool = True) -> float:
    return pairwise_iou(do_recentre)[0]


# ============================ 生成 ============================


def tile_metrics(tileset: Image.Image, platform: Image.Image,
                 slots: list[dict[str, object]]) -> dict[str, object]:
    """瓦片/高台 + 调色板的指标块。

    generate()（全量）与 generate_tiles()（只重做瓦片）共用同一份口径，
    避免「全量跑一次 / 只跑瓦片」写出两份不一致的指标。
    """
    return {
        "generated_by": "_tools/assets/floor3_assets.py",
        "chapter": 3,
        "theme": "黄沙碎石荒原",
        "date": "2026-10-05",
        "palette": {
            "sand": ["#%s" % hexof(c) for c in SAND],
            "gravel_gray_white": ["#%s" % hexof(c) for c in GRAVEL],
            "pale": ["#%s" % hexof(c) for c in PALE],
            "gray_structure_only": ["#%s" % hexof(c) for c in GRAY],
            "outline": "#%s" % hexof(INK),
            "hazard_yellow": "#%s" % hexof(HAZ_Y),
            "hazard_dark": "#%s" % hexof(HAZ_D),
            "mark_free": "#%s" % hexof(MARK_FREE),
            "mark_busy": "#%s" % hexof(MARK_BUSY),
            "all_entries": ["#%s" % hexof(c) for c in PALETTE],
            "tolerance_per_channel": 6,
        },
        "tilesets": {
            "wasteland_tiles": {
                "path": "resources/texture/floor3/wasteland_tiles.png",
                "size": [tileset.width, tileset.height], "slot": TILE, "grid": [COLS, ROWS],
                "slot_count": len(slots), "alpha_all_255": True, "slots": slots,
                "ground_ramps": {
                    "base": "#%s" % hexof(GROUND_BASE), "hi": "#%s" % hexof(GROUND_HI),
                    "mid": "#%s" % hexof(GROUND_MID), "shade": "#%s" % hexof(GROUND_SHADE),
                    "peak": "#%s" % hexof(GROUND_PEAK),
                    "note": "R0 浅黄沙：base = 沙地主体(#%s)，hi = 日晒亮面(#%s，比主体更浅也更淡)；"
                            "mid/shade 只做起伏与车辙沟，不铺满；peak 只在 glint_clusters() 里成簇出现"
                            % (hexof(GROUND_BASE), hexof(GROUND_HI)),
                },
                "ground_slots": {"sand": GROUND_SLOTS_SAND, "road": GROUND_SLOTS_ROAD,
                                 "hazard": GROUND_SLOTS_HAZARD, "r0": R0_SLOTS, "r2": R2_SLOTS},
                "gravel_slots": [3, 4, 20, 24, 25],
                "gravel": {
                    "ramp": ["#%s" % hexof(c) for c in GRAVEL],
                    "contact_shadow": "#%s" % hexof(GROUND_MID),
                    "note": "灰白碎石本体只用 GRAVEL 三阶（V>=0.79，避开第二章水泥暖灰象限）；"
                            "体积靠一档灰白暗面 + 沙色接触阴影 + 4 个 #1a1712 接触像素，"
                            "不再用 mix(light, INK, 0.45) 的暖褐暗面",
                },
            },
            "platform_tiles": {
                "path": "resources/texture/floor3/platform_tiles.png",
                "size": [platform.width, platform.height], "variant_size": [32, 32],
                "variants": PLATFORM_VARIANTS, "top_face_h": PLATFORM_TOP_H,
                "apron_h": PLATFORM_FACE_H,
                "warning_ring": {"outer_1px": "#%s" % hexof(INK), "band_px": RING_BAND,
                                 "period_px": 8,
                                 "stripe": ["#%s" % hexof(HAZ_Y), "#%s" % hexof(HAZ_D)]},
                "occupancy": {"free": "四角 2x2 #%s" % hexof(MARK_FREE),
                              "busy": "四角 2x2 #%s + 中央 6x6 实心方" % hexof(MARK_BUSY)},
            },
        },
        "tile_revision": {
            "date": "2026-10-05",
            "what": "重做第三章地面：浅黄色黄沙 + 灰白碎石（R0 全行 / R2 过渡 / 高台砂岩变体）",
            "why": "上一版沙地主体是中暗沙 SAND_D0 #a8843f，整图读作土黄/褐黄；碎石暗面是 mix(light, INK, 0.45) "
                   "暖褐 #6e6756，一颗 3x3 碎石半颗是暖褐，整片读作深棕块。",
            "how": "沙地主体上移到 SAND_M0 #%s（浅黄），亮面 SAND_L1 #%s（更浅更淡）；"
                   "碎石换成 GRAVEL 三阶灰白（V>=0.79）+ 沙色接触阴影；"
                   "风纹沟底/车辙沟从 SAND_D1 近黑降到 GROUND_MID/GROUND_SHADE。"
                   % (hexof(GROUND_BASE), hexof(GROUND_HI)),
            "qa": "python _tools/assets/floor3_assets.py --qa-tiles（QA22 亮度带上移到 V∈[0.70,0.88]，"
                  "新增 QA30 浅黄占比 / QA31 灰白碎石 / QA32 沙-碎石分离 / QA33 亮闪点占比<=5%）",
        },
    }


def register_all_derived_colours() -> None:
    """跑一遍全部绘制函数（只画不落盘）以登记 mix 派生色。

    palette.all_entries 是「全章调色板」：只画瓦片会让它缺掉敌人/无人机/图标那部分派生色，
    等于把别人写进指标的调色板缩小 —— 这里补齐（图标构造器是纯函数，不落盘）。
    """
    build_tileset()
    build_platform_sheet()
    for name in ENEMY_ORDER:
        enemy_frames(name)
    shield_frames()
    for name in DRONE_ACTS:
        drone_sheet(name)
    rotor_sheet()
    drone_shadow()
    bomb_frames()
    try:
        sys.modules.setdefault("floor3_assets", sys.modules[__name__])
        import floor3_icons
        for builder in floor3_icons.BUILDERS.values():
            builder()
    except Exception as exc:   # 图标脚本缺失/报错不该挡住瓦片重做
        print("[tiles] 图标构造器预跑失败：%s" % exc)


# 只有这些顶层键属于「瓦片指标」，generate_tiles() 的读-改-写只动它们
TILE_METRIC_KEYS = ("generated_by", "chapter", "theme", "date", "palette", "tilesets",
                    "tile_revision")


def generate_tiles() -> dict[str, object]:
    """只重做瓦片/高台两张 PNG，并把「瓦片指标」合并进 docs/floor3_sprite_metrics.json。

    单独开入口的原因：整套 generate() 会连敌人/无人机/图标 PNG 一起重绘，
    而瓦片重做期间这些文件归并行的其它任务所有 —— 本地重绘会覆盖它们的成果。
    所以这里只落盘 wasteland_tiles.png / platform_tiles.png，
    指标 JSON 走「读-改-写」，只覆盖 TILE_METRIC_KEYS，其余键（drones/enemies/bomb/icons/qa…）原样保留。
    """
    TEX.mkdir(parents=True, exist_ok=True)
    DOCS.mkdir(parents=True, exist_ok=True)

    tileset, slots = build_tileset()
    tileset.save(TEX / "wasteland_tiles.png")
    platform = build_platform_sheet()
    platform.save(TEX / "platform_tiles.png")

    register_all_derived_colours()
    rebuild_palette()

    payload: dict[str, object] = {}
    if METRICS.exists():
        try:
            loaded = json.loads(METRICS.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                payload = loaded
        except Exception as exc:
            print("[tiles] 既有指标 JSON 读取失败，将重建瓦片部分：%s" % exc)
    if not payload:
        payload = {"drones": {}, "enemies": {}, "bomb": {}, "icons": {}}
    block = tile_metrics(tileset, platform, slots)
    stray = set(block) - set(TILE_METRIC_KEYS)
    assert not stray, "tile_metrics() 不应该包含非瓦片键：%s" % sorted(stray)
    payload.update(block)
    payload["palette"]["entry_count"] = len(PALETTE)  # type: ignore[index]
    METRICS.parent.mkdir(parents=True, exist_ok=True)
    METRICS.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print("floor3 tiles -> %s" % TEX)
    print("  wasteland_tiles %s  platform_tiles %s（只写这两张 PNG）"
          % (list(tileset.size), list(platform.size)))
    print("metrics(tile keys only) -> %s" % METRICS)
    return payload


def generate() -> dict[str, object]:
    if not (DOCS / "chapter3_asset_manifest.json").is_file():
        raise RuntimeError("Approved chapter3_asset_manifest.json is required; legacy character/bomb generation is retired")
    if (DOCS / "chapter3_asset_manifest.json").exists():
        # Reference-based characters are owned by pack_chapter3_assets.py.
        payload = generate_tiles()
        imported = json.loads((DOCS / "chapter3_asset_manifest.json").read_text(encoding="utf-8"))["assets"]
        for full_name, asset in imported.items():
            if full_name == "w_clown_box":
                payload["bomb"] = {"path": asset["output"], "cell": asset["frame_px"],
                    "frames": asset["frames"], "sha256": asset["sha256"],
                    "note": "小丑盒四状态；白烟与冲击波由独立运行时特效绘制"}
                continue
            group, name = full_name.split("_", 1)
            key = "enemies" if group == "sarkaz" else "drones"
            payload.setdefault(key, {})[name] = {"path": asset["output"], "cell": asset["frame_px"],
                "frames": asset["frames"], "opaque_bounds": asset["opaque_bounds"],
                "palette_colors": asset["palette_colors"], "sha256": asset["sha256"],
                "runtime_scale_multiplier": asset["runtime_scale_multiplier"], "foot_anchors": asset["foot_anchors"],
                "note": "真实原作立绘参考，经ImageGen生成动作、像素包装；不是原作动画转存"}
        METRICS.parent.mkdir(parents=True, exist_ok=True)
        METRICS.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return payload
# ============================ 资产总览图 ============================


def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for candidate in ("C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/simhei.ttf",
                      "C:/Windows/Fonts/simsun.ttc"):
        try:
            return ImageFont.truetype(candidate, size)
        except Exception:
            continue
    return ImageFont.load_default()


def _zoom(img: Image.Image, factor: int) -> Image.Image:
    return img.resize((img.width * factor, img.height * factor), Image.Resampling.NEAREST)




# ============================ QA ============================

SANDBAN_V = (0.55, 0.78)          # 第二章水泥暖灰象限（明度带）
SANDBAN_S = 0.20                  # 同上（饱和度上限）
# 地面亮度带（2026-10-05 随「浅黄沙」重标定）：旧上限 0.80 是跟旧的中暗沙基色
# SAND_D0 #a8843f（V=0.66）一起定出来的，会把「浅黄」直接挡在门外；
# 顶住旧「亮片毯」缺陷的改成 GLINT_V/GLINT_S 的成簇亮闪点占比（QA33）。
GROUND_V_BAND = (0.70, 0.88)
GROUND_S_MIN = 0.30
# 浅黄像素：黄系色相内的「浅黄沙」区间（沙地主体 #d8c37c = S 0.43 / V 0.85）
SAND_S_BAND = (0.25, 0.58)
SAND_V_BAND = (0.74, 0.96)
SAND_HUE_BAND = (35.0, 62.0)      # 度；沙黄
# 灰白碎石：低饱和 + 高亮（V>=0.78 同时就是「不与第二章水泥暖灰象限重叠」的硬条件）
GRAVEL_S_MAX = 0.12
GRAVEL_V_MIN = 0.78
# 亮闪点（旧「亮片毯」缺陷的直接指标）：亮且几乎无色
GLINT_V, GLINT_S = 0.93, 0.20


def _hue(colour: tuple[int, int, int]) -> float:
    """HSV 色相（度，0~360）。"""
    r, g, b = (v / 255.0 for v in colour)
    mx, mn = max(r, g, b), min(r, g, b)
    if mx == mn:
        return 0.0
    if mx == r:
        hue = 60.0 * (((g - b) / (mx - mn)) % 6.0)
    elif mx == g:
        hue = 60.0 * ((b - r) / (mx - mn) + 2.0)
    else:
        hue = 60.0 * ((r - g) / (mx - mn) + 4.0)
    return hue


def tile_colour_stats(img: Image.Image, slots: list[int]) -> dict[str, object]:
    """瓦片像素的色彩统计（浅黄沙 / 灰白碎石 / 亮闪点三条纪律共用一份口径）。"""
    pixels = _tile_pixels(img, slots)
    total = len(pixels)
    stat = {"px": float(total), "sand": 0.0, "gravel": 0.0, "glint": 0.0,
            "hue_sum": 0.0, "sat_sum": 0.0, "val_sum": 0.0, "max_v": 0.0,
            "gravel_rgb": [0.0, 0.0, 0.0], "sand_rgb": [0.0, 0.0, 0.0],
            "gravel_sat_sum": 0.0, "sand_sat_sum": 0.0}
    gravel_n = sand_n = 0
    for colour in pixels:
        _, s, v = hsv(colour)
        hue = _hue(colour)
        stat["hue_sum"] += hue
        stat["sat_sum"] += s
        stat["val_sum"] += v
        stat["max_v"] = max(stat["max_v"], v)
        if (SAND_S_BAND[0] <= s <= SAND_S_BAND[1] and SAND_V_BAND[0] <= v <= SAND_V_BAND[1]
                and SAND_HUE_BAND[0] <= hue <= SAND_HUE_BAND[1]):
            stat["sand"] += 1
            sand_n += 1
            stat["sand_sat_sum"] += s
            for i in range(3):
                stat["sand_rgb"][i] += colour[i]
        if s <= GRAVEL_S_MAX and v >= GRAVEL_V_MIN:
            stat["gravel"] += 1
            gravel_n += 1
            stat["gravel_sat_sum"] += s
            for i in range(3):
                stat["gravel_rgb"][i] += colour[i]
        if v >= GLINT_V and s <= GLINT_S:
            stat["glint"] += 1
    stat["hue_mean"] = stat["hue_sum"] / total
    stat["sat_mean"] = stat["sat_sum"] / total
    stat["val_mean"] = stat["val_sum"] / total
    stat["sand_pct"] = 100.0 * stat["sand"] / total
    stat["gravel_pct"] = 100.0 * stat["gravel"] / total
    stat["glint_pct"] = 100.0 * stat["glint"] / total
    stat["gravel_mean"] = [c / gravel_n for c in stat["gravel_rgb"]] if gravel_n else [0.0, 0.0, 0.0]
    stat["sand_mean"] = [c / sand_n for c in stat["sand_rgb"]] if sand_n else [0.0, 0.0, 0.0]
    # 分类内的平均饱和度：浅黄沙 vs 灰白碎石的「可分离度」就看这两个（QA32）
    stat["gravel_sat_mean"] = stat["gravel_sat_sum"] / gravel_n if gravel_n else 0.0
    stat["sand_sat_mean"] = stat["sand_sat_sum"] / sand_n if sand_n else 0.0
    return stat


def _tile_pixels(img: Image.Image, slots: list[int]) -> list[tuple[int, int, int]]:
    out: list[tuple[int, int, int]] = []
    for slot in slots:
        col, row = slot % COLS, slot // COLS
        cell = img.crop((col * TILE, row * TILE, col * TILE + TILE, row * TILE + TILE)).convert("RGB")
        out.extend(imgdata(cell))
    return out


def _palette_ok(colour: tuple[int, int, int], tolerance: int = 6) -> bool:
    for entry in PALETTE:
        if (abs(colour[0] - entry[0]) <= tolerance and abs(colour[1] - entry[1]) <= tolerance
                and abs(colour[2] - entry[2]) <= tolerance):
            return True
    return False


def _new_pngs() -> list[Path]:
    files = sorted(path for path in TEX.glob("*.png") if not path.stem.endswith("_preview"))
    for extra in ("icon_ally_shield", "icon_ally_heal", "icon_silence_field"):
        path = ICON_DIR / (extra + ".png")
        if path.exists():
            files.append(path)
    return files


def _qa_reference_assets(check):
    """Measure imported game sheets, keeping original palettes separate from terrain QA."""
    import hashlib
    import importlib.util
    import re
    import numpy as np
    packer_spec = importlib.util.spec_from_file_location("chapter3_packer_qa", ROOT / "_tools/assets/pack_chapter3_assets.py")
    packer = importlib.util.module_from_spec(packer_spec)
    packer_spec.loader.exec_module(packer)
    manifest = json.loads((DOCS / "chapter3_asset_manifest.json").read_text(encoding="utf-8"))["assets"]
    names = ["sarkaz_" + name for name in ENEMY_ORDER] + ["drone_" + name for name in DRONE_ACTS]
    silhouettes = {}
    drone_widths = {}
    for name in names:
        path = TEX / (name + ".png")
        recorded = manifest.get(name)
        check("QA09 %s 原作来源/生成图/输出校验记录" % name,
              bool(recorded and recorded.get("source_url") and recorded.get("reference_sha256")
                   and recorded.get("sha256") == hashlib.sha256(path.read_bytes()).hexdigest()), "manifest missing or stale")
        sheet = Image.open(path).convert("RGBA")
        cell = int(recorded.get("frame_px", [32, 32])[0])
        density = cell / 32
        frames = [sheet.crop((i * cell, 0, (i + 1) * cell, cell)) for i in range(8)]
        boxes = [frame.getchannel("A").getbbox() for frame in frames]
        check("QA08 %s 八动作128x128、无空帧" % name, cell == 128 and sheet.size == (cell * 8, cell) and all(boxes), str(sheet.size))
        if not all(boxes):
            continue
        heights = [(box[3] - box[1]) / density for box in boxes[:4]]
        widths = [(box[2] - box[0]) / density for box in boxes[:4]]
        if name.startswith("sarkaz_"):
            check("QA07 %s 地面身高16..29且脚底稳定" % name,
                  all(16 <= h <= 29 for h in heights) and {box[3] for box in boxes[:4]} == {116},
                  "heights=%s feet=%s" % (heights, [box[3] for box in boxes[:4]]))
        else:
            drone_widths[name] = max(widths)
            check("QA12 %s 八帧空中角色动作可区分" % name,
                  len({frame.tobytes() for frame in frames}) >= 5, "unique poses")
        colours = {pixel[:3] for pixel in imgdata(sheet) if pixel[3]}
        check("QA11 %s 保留源图离散调色板 <=96色" % name, 4 <= len(colours) <= 96, str(len(colours)))
        source = ROOT / recorded["generated_source"]
        original_frames, crop_boxes = packer.split_frames(packer.opaque(Image.open(source)))
        check("QA35 %s 原始姿态裁切/源哈希一致" % name,
              crop_boxes == recorded["source_crops"]
              and hashlib.sha256(source.read_bytes()).hexdigest() == recorded["generated_sha256"], str(crop_boxes))
        source_scale = float(recorded["scale"])
        expected = Image.new("RGBA", sheet.size)
        for index, original in enumerate(original_frames):
            frame = original.resize((max(1, round(original.width * source_scale)), max(1, round(original.height * source_scale))), Image.Resampling.NEAREST)
            if index == 6:
                pixels = frame.load()
                remaining = {(x, y) for y in range(frame.height) for x in range(frame.width) if pixels[x, y][3]}
                groups = []
                while remaining:
                    seed = remaining.pop()
                    group, pending = {seed}, [seed]
                    while pending:
                        x, y = pending.pop()
                        for dx in (-1, 0, 1):
                            for dy in (-1, 0, 1):
                                point = (x + dx, y + dy)
                                if point in remaining:
                                    remaining.remove(point)
                                    group.add(point)
                                    pending.append(point)
                    groups.append(group)
                largest = max(groups, key=len)
                for group in groups:
                    if group is not largest:
                        for point in group:
                            pixels[point] = (0, 0, 0, 0)
            left, top = recorded["frame_bounds"][index][:2]
            expected.alpha_composite(frame, (index * cell + left, top))
        expected_pixels = np.asarray(expected).copy()
        mask = expected_pixels[:, :, 3] > 0
        padded = np.pad(mask, 1)
        neighbors = np.zeros_like(mask, dtype=np.uint8)
        for dy in range(3):
            for dx in range(3):
                if (dx, dy) != (1, 1):
                    neighbors += padded[dy:dy + mask.shape[0], dx:dx + mask.shape[1]]
        expected_pixels[mask & (neighbors == 0)] = 0
        actual_pixels = np.asarray(sheet)
        live = actual_pixels[:, :, 3] > 0
        colour_error = float(np.abs(expected_pixels[:, :, :3].astype(float)[live] - actual_pixels[:, :, :3].astype(float)[live]).mean())
        check("QA36 %s 八姿态逐像素alpha与直接源重采样一致" % name,
              np.array_equal(expected_pixels[:, :, 3], actual_pixels[:, :, 3]) and colour_error <= 20.0,
              "source-RGB mean error=%.3f" % colour_error)
        check("QA37 %s 密度四倍/运行比例四分之一/脚锚116" % name,
              density == 4 and recorded.get("runtime_scale_multiplier") == .25
              and abs(source_scale - float(recorded.get("world_source_scale", 0)) * 4) < .000001
              and all(anchor[1] == 116 for anchor in recorded["foot_anchors"]), str(recorded["foot_anchors"]))
        domain = "drone" if name.startswith("drone_") else "sarkaz"
        frame_resource = ROOT / "resources/animation" / domain / ("enemy_" + name + "_frames.tres")
        regions = [tuple(map(int, match)) for match in re.findall(r"region = Rect2\((\d+), (\d+), (\d+), (\d+)\)", frame_resource.read_text(encoding="utf-8"))]
        check("QA38 %s 实际SpriteFrames八格128区域不越界" % name,
              len(regions) == 8 and all(w == cell and h == cell and y == 0 and x % cell == 0 and x + w <= sheet.width for x, y, w, h in regions), str(regions))
        check("QA10 %s 移动与攻击/倒地动作不同" % name,
              len({frame.tobytes() for frame in frames[:4]}) >= 3
              and frames[5].tobytes() != frames[0].tobytes()
              and frames[7].tobytes() != frames[0].tobytes(), "pose identity")
        silhouettes[name] = silhouette(sheet, cell=cell)
    values = list(silhouettes)
    duplicate_pairs = [(a, b) for i, a in enumerate(values) for b in values[i + 1:] if silhouettes[a] == silhouettes[b]]
    check("QA13 九敌人轮廓不存在重复复制", not duplicate_pairs, str(duplicate_pairs))
    check("QA14 三无人机识别尺寸：妖怪<暴鸰<威龙",
          len(drone_widths) == 3 and drone_widths.get("drone_yaoguai", 100) < drone_widths.get("drone_baoling", 0) < drone_widths.get("drone_weilong", 0), str(drone_widths))
    baoling = Image.open(TEX / "drone_baoling.png").convert("RGBA")
    baoling_cell = int(manifest["drone_baoling"]["frame_px"][0])
    counts = [sum(1 for r, g, b, a in imgdata(baoling.crop((i * baoling_cell, 0, (i + 1) * baoling_cell, baoling_cell))) if a and r > 120 and r > g * 1.3 and r > b * 1.3) for i in range(8)]
    check("QA15 暴鸰攻击预警红色像素增多", max(counts[4:7]) >= max(counts[:4]) + 2, str(counts))
    check("QA17 无人机投影16x8", Image.open(TEX / "drone_shadow.png").size == (16, 8))
    bomb = Image.open(TEX / "w_bomb.png").convert("RGBA")
    box_asset = manifest.get("w_clown_box", {})
    check("QA18 小丑盒四帧24x24", bomb.size == (96, 24))
    poses = [bomb.crop((i * 24, 0, (i + 1) * 24, 24)) for i in range(4)]
    colours = {pixel[:3] for pixel in imgdata(bomb) if pixel[3]}
    check("QA19 小丑盒状态与来源校验", len({p.tobytes() for p in poses}) == 4
          and all(p.getchannel("A").getbbox() for p in poses)
          and 4 <= len(colours) <= 12
          and set(bomb.getchannel("A").get_flattened_data()) == {0, 255}
          and box_asset.get("sha256") == hashlib.sha256((TEX / "w_bomb.png").read_bytes()).hexdigest())
    centurion_path = DOCS / "centurion_asset_manifest.json"
    if centurion_path.exists():
        asset = json.loads(centurion_path.read_text(encoding="utf-8"))
        path = ROOT / asset["output"]
        sprite = Image.open(path).convert("RGBA")
        check("QA34 百夫长独立16动作/透明/来源哈希",
              sprite.size == (1024, 64) and asset["frame_count"] == 16
              and set(sprite.getchannel("A").get_flattened_data()) == {0, 255}
              and hashlib.sha256(path.read_bytes()).hexdigest() == asset["sha256"])
        boss_palette = {pixel[:3] for pixel in imgdata(sprite) if pixel[3]}
        check("QA39 百夫长原作主题独立32色调色板", 4 <= len(boss_palette) <= 32, str(len(boss_palette)))
        phase_path = TEX / "centurion_phase3.png"
        phase = Image.open(phase_path).convert("RGBA")
        phase_spec = importlib.util.spec_from_file_location("centurion_phase_palette", ROOT / "_tools/assets/build_centurion_phase3.py")
        phase_builder = importlib.util.module_from_spec(phase_spec)
        phase_spec.loader.exec_module(phase_builder)
        locked = boss_palette | {phase_builder.BLACK[:3]} | {phase_builder.red_of(sum(colour) / 3.0)[:3] for colour in boss_palette}
        phase_palette = {pixel[:3] for pixel in imgdata(phase) if pixel[3]}
        check("QA40 百夫长红剑只使用Boss原色与既有亮度红化规则", phase_palette <= locked,
              "actual=%d allowed=%d unknown=%s" % (len(phase_palette), len(locked), sorted(phase_palette - locked)))
        check("QA41 百夫长红剑保持原64格布局与逐像素透明轮廓",
              phase.size == sprite.size and phase.getchannel("A").tobytes() == sprite.getchannel("A").tobytes(), str(phase.size))
    return []


def _qa_other_assets(check: "Callable[[str, bool, str], None]") -> list[str]:
    """敌人（QA07~QA11）/ 无人机（QA12~QA15）/ 螺旋桨·影子·炸弹（QA16~QA19）的只读复核。

    抽成独立函数是为了给 run_qa(scope="tiles") 一个干净的边界：瓦片重做期间这些资产
    归并行任务所有，可能是半成品（实测踩过：敌人 PNG 被并行改成 256x32 且带纯黑），
    瓦片 scope 不该替它们下结论，也不该因为正在被重写而把瓦片结论一起判 FAIL。
    返回敌人剪影 IoU 矩阵文本（供 run_qa 的 verbose 打印）。
    """
    if not (DOCS / "chapter3_asset_manifest.json").is_file():
        raise RuntimeError("Approved chapter3_asset_manifest.json is required; legacy asset QA is retired")
    return _qa_reference_assets(check)


def _qa_icons(check: "Callable[[str, bool, str], None]") -> None:
    """三件新道具图标（QA27~QA29）的只读复核；图标由 floor3_icons.py 重绘，本函数只读不写。"""
    icon_names = ["icon_ally_shield", "icon_ally_heal", "icon_silence_field"]
    icons = {}
    ok_size = True
    for name in icon_names:
        path = ICON_DIR / (name + ".png")
        if not path.exists():
            check("QA27 图标 %s 存在" % name, False, "缺失")
            ok_size = False
            continue
        icon = Image.open(path).convert("RGBA")
        ok_size = ok_size and icon.size == (16, 16)
        icons[name] = icon
    check("QA27 三新道具图标均为 16x16", ok_size and len(icons) == 3, "已载入 %d" % len(icons))
    shape_ok = True
    colour_ok = True
    detail_bits = []
    keys = list(icons)
    for i in range(len(keys)):
        for j in range(i + 1, len(keys)):
            a, b = icons[keys[i]], icons[keys[j]]
            ia, ib = silhouette(a, 0, 16), silhouette(b, 0, 16)
            value = iou(ia, ib)
            pa = list(imgdata(a.convert("RGB")))
            pb = list(imgdata(b.convert("RGB")))
            dist = sum(abs(pa[k][c] - pb[k][c]) for k in range(256) for c in range(3)) / (256 * 3)
            detail_bits.append("%s/%s IoU=%.2f ΔRGB=%.1f" % (keys[i][5:], keys[j][5:], value, dist))
            if value > 0.55:
                shape_ok = False
            if dist < 40:
                colour_ok = False
    check("QA28 三新图标剪影两两可区分（IoU<=0.55）", shape_ok, "; ".join(detail_bits))
    check("QA29 三新图标颜色两两可区分（平均 RGB 距离>=40）", colour_ok, "; ".join(detail_bits))


def run_qa(verbose: bool = True, scope: str = "full") -> tuple[bool, list[str]]:
    """客观 QA。scope="full" 先全量重绘再检查全部断言；scope="tiles" 只重绘瓦片/高台，只判瓦片断言。

    两种 scope 的差别有两处，都是刻意的边界：
      * 重绘什么：tiles 只落盘 wasteland_tiles.png / platform_tiles.png，不碰敌人/无人机/图标 PNG；
      * 判什么：tiles 只判瓦片断言（QA01~QA06、QA20~QA26、QA30~QA33），
        敌人/无人机/炸弹/图标（QA07~QA19、QA27~QA29）交给各自的重绘流程 ——
        否则并行任务正在重写的半成品（实测：敌人 PNG 被改成 256x32 且带纯黑）
        会把瓦片结论一起拖成 FAIL，反过来也不能拿瓦片 scope 去替它们背书。
    """
    full = scope == "full"
    # QA 前先确定性重生成一次：既保证被检物就是产物，也填充 mix 派生色调色板。
    # 瓦片 scope 走 generate_tiles()：只落盘那两张 PNG，不碰其它资产。
    if full:
        generate()
    else:
        generate_tiles()
    if __name__ == "__main__":
        # 直接跑本文件时模块名是 __main__；先以 floor3_assets 注册一次，
        # 否则 floor3_icons 里的 import floor3_assets 会加载出第二个副本，
        # 它登记的派生色进不了本进程的调色板（QA20 会误报）。
        sys.modules.setdefault("floor3_assets", sys.modules["__main__"])
    try:  # 图标由另一个脚本绘制，这里跑一遍其构造器以登记这些派生色
        import floor3_icons
        for builder in floor3_icons.BUILDERS.values():
            builder()
    except Exception as exc:
        print("[qa] 图标构造器预跑失败：%s" % exc)
    rebuild_palette()
    results: list[tuple[str, bool, str]] = []
    matrix: list[str] = []

    def check(name: str, ok: bool, detail: str = "") -> None:
        results.append((name, ok, detail))

    # 逐像素禁忌（QA06/20/21/25/26）与调色板锁的检查对象：
    # full = 全部新图（重绘后自洽）；tiles = 只查本次重绘的两张瓦片图。
    # 瓦片 scope 不检别人的半成品：并行任务正在重写的敌人 PNG 会带着纯黑/越界色，
    # 那是它们重绘流程里的事，不该把瓦片结论一起判 FAIL。
    audit_pngs = (_new_pngs() if full
                  else [TEX / "wasteland_tiles.png", TEX / "platform_tiles.png"])

    tileset = Image.open(TEX / "wasteland_tiles.png").convert("RGBA")
    platform = Image.open(TEX / "platform_tiles.png").convert("RGBA")

    # 1 瓦片集尺寸 / 槽位
    check("QA01 瓦片集 128x64 = 8x4 x 16px 共 32 槽",
          tileset.size == (128, 64), "实际 %s" % (tileset.size,))
    alphas = set(imgdata(tileset, "A"))
    check("QA02 全部 32 槽 alpha 恒 255", alphas == {255}, "alpha 取值 %s" % sorted(alphas)[:8])

    # 2 平台：三套尺寸/顶面/立面完全一致
    variants = [platform.crop((0, i * 32, 32, i * 32 + 32)).convert("RGBA") for i in range(3)]
    check("QA03 高台 32x96，3 套各 32x32",
          platform.size == (32, 96) and all(v.size == (32, 32) for v in variants),
          "实际 %s" % (platform.size,))
    footprints = {v.getchannel("A").point(lambda a: 255 if a > 0 else 0).tobytes() for v in variants}
    check("QA04 三套高台脚印完全一致（碰撞与视觉不错位）", len(footprints) == 1,
          "不同脚印数 %d" % len(footprints))
    faces = []
    for variant in variants:
        px = variant.load()
        rows = [y for y in range(32) if px[1, y][:3] != INK and px[1, y][3] > 0]
        faces.append(min(rows) if rows else -1)
    check("QA05 三套高台顶面/立面分割行一致（28 + 4）",
          len(set(faces)) == 1 and faces[0] == 1,
          "首行 %s（期望 1，即顶面 28px + 立面 4px）" % faces)

    # 3 尺寸均为 16 的整数倍（规格明确写死 16x8 的影子是唯一例外，白名单登记）
    MULTIPLE_OF_16_EXEMPT = {"drone_shadow.png": "规格锁定16x8影子", "w_bomb.png": "小丑盒24x24四状态，QA18独立核对"}
    bad = []
    for path in audit_pngs:
        img = Image.open(path)
        if img.width % 16:
            bad.append(path.name)
        elif img.height % 16 and path.name not in MULTIPLE_OF_16_EXEMPT:
            bad.append(path.name)
    check("QA06 全部新图宽高均为 16 的整数倍（白名单：%s）" % "/".join(MULTIPLE_OF_16_EXEMPT),
          not bad, "违规 %s" % bad)

    # 4~8 敌人 / 无人机 / 炸弹：只读复核，归各自的重绘流程验
    matrix = _qa_other_assets(check) if full else []

    # 9 调色板锁定 + 硬边 alpha
    unlocked: list[str] = []
    soft: list[str] = []
    for path in audit_pngs:
        img = Image.open(path).convert("RGBA")
        data = list(imgdata(img))
        for r, g, b, a in data:
            if a == 0:
                continue
            if a != 255 and path.name not in ("drone_shadow.png",):
                soft.append(path.name)
                break
        for r, g, b, a in data:
            if path.stem in ({"sarkaz_" + n for n in ENEMY_ORDER} | {"drone_" + n for n in DRONE_ACTS} | {"w_bomb", "centurion", "centurion_phase3"}):
                continue
            if a > 0 and not _palette_ok((r, g, b)):
                unlocked.append("%s #%02x%02x%02x" % (path.name, r, g, b))
                break
    check("QA20 新图全部像素命中荒原调色板（±6/通道）", not unlocked, "越界 %s" % unlocked[:6])
    check("QA21 精灵类 alpha 仅 {0,255}（硬边像素风）", not soft, "软边 %s" % sorted(set(soft)))

    # 10 地面色彩纪律
    ground_px = _tile_pixels(tileset, R0_SLOTS) + _tile_pixels(tileset, R2_SLOTS)
    r0_px = _tile_pixels(tileset, R0_SLOTS)
    for label, pixels in (("R0 地面", r0_px), ("R0+R2 地面/过渡", ground_px)):
        sats, vals = [], []
        for colour in pixels:
            v, s, _ = hsv(colour)
            sats.append(s)
            vals.append(v)
        avg_s = sum(sats) / len(sats)
        avg_v = sum(vals) / len(vals)
        check("QA22 %s 平均 S>=%.2f 且 V∈[%.2f,%.2f]（浅黄沙亮度带）"
              % (label, GROUND_S_MIN, GROUND_V_BAND[0], GROUND_V_BAND[1]),
              avg_s >= GROUND_S_MIN and GROUND_V_BAND[0] <= avg_v <= GROUND_V_BAND[1],
              "avg_S=%.3f avg_V=%.3f" % (avg_s, avg_v))
    all_tile_px = _tile_pixels(tileset, list(range(32))) + list(imgdata(platform.convert("RGB")))
    ban = sum(1 for c in all_tile_px
              if (lambda t: t[1] < SANDBAN_S and SANDBAN_V[0] <= t[0] <= SANDBAN_V[1])(hsv(c)))
    share = ban / len(all_tile_px)
    ground_ban = sum(1 for c in ground_px
                     if (lambda t: t[1] < SANDBAN_S and SANDBAN_V[0] <= t[0] <= SANDBAN_V[1])(hsv(c)))
    check("QA23 第二章水泥暖灰象限占比 <=8%（全瓦片/平台）", share <= 0.08,
          "占比 %.3f%%；地面/过渡象限像素 %d/%d"
          % (share * 100, ground_ban, len(ground_px)))
    check("QA24 地面/过渡零水泥象限像素", ground_ban == 0, "象限像素 %d" % ground_ban)

    # 10b 地面重做（2026-10-05）专项：浅黄沙 / 灰白碎石 / 两者分离 / 亮闪点纪律
    r0_stat = tile_colour_stats(tileset, R0_SLOTS)
    rubble_stat = tile_colour_stats(tileset, [3, 4])
    check("QA30 地面为浅黄沙：R0 浅黄像素占比 >=60%% 且平均色相∈[%.0f°,%.0f°]"
          % (SAND_HUE_BAND[0], SAND_HUE_BAND[1]),
          r0_stat["sand_pct"] >= 60.0
          and SAND_HUE_BAND[0] <= r0_stat["hue_mean"] <= SAND_HUE_BAND[1],
          "浅黄 %.1f%%  平均色相 %.1f°  平均 S=%.3f V=%.3f  maxV=%.3f"
          % (r0_stat["sand_pct"], r0_stat["hue_mean"], r0_stat["sat_mean"],
             r0_stat["val_mean"], r0_stat["max_v"]))
    check("QA31 碎石为灰白：碎石槽灰白像素占比 >=10%%（S<=%.2f 且 V>=%.2f）"
          % (GRAVEL_S_MAX, GRAVEL_V_MIN),
          rubble_stat["gravel_pct"] >= 10.0,
          "灰白 %.1f%%  灰白均色 #%s" % (rubble_stat["gravel_pct"],
                                         hexof(tuple(round(c) for c in rubble_stat["gravel_mean"]))))
    # 沙-碎石分离：在 R0 内比较「浅黄像素的平均饱和度」与「灰白像素的平均饱和度」
    # （色相本来就不同，浅黄沙靠饱和度把灰白碎石衬出来；用分类内均值，不要用整槽均值，
    #  否则碎石槽自己会把沙的均值拉下来，指标失去意义）
    delta_s = abs(r0_stat["sand_sat_mean"] - r0_stat["gravel_sat_mean"])
    check("QA32 灰白碎石与浅黄沙可分离（R0 内 浅黄均 S - 灰白均 S >=0.25）", delta_s >= 0.25,
          "浅黄均 S=%.3f  灰白均 S=%.3f  ΔS=%.3f  灰白占 R0 %.1f%%"
          % (r0_stat["sand_sat_mean"], r0_stat["gravel_sat_mean"], delta_s, r0_stat["gravel_pct"]))
    check("QA33 亮闪点纪律：R0 中 V>=%.2f 且 S<=%.2f 的像素 <=5%%（旧「亮片毯」直接指标）"
          % (GLINT_V, GLINT_S),
          r0_stat["glint_pct"] <= 5.0 and r0_stat["max_v"] <= 0.97,
          "亮闪点 %.2f%%  R0 maxV=%.3f" % (r0_stat["glint_pct"], r0_stat["max_v"]))

    # 11 禁纯黑白 / 禁高饱和
    pure: list[str] = []
    saturated: list[str] = []
    for path in audit_pngs:
        img = Image.open(path).convert("RGBA")
        if path.stem in ({"sarkaz_" + n for n in ENEMY_ORDER} | {"drone_" + n for n in DRONE_ACTS} | {"w_bomb", "centurion", "centurion_phase3"}):
            continue
        for r, g, b, a in imgdata(img):
            if a == 0:
                continue
            if (r, g, b) in ((0, 0, 0), (255, 255, 255)):
                pure.append(path.name)
                break
            v, s, _ = hsv((r, g, b))
            if s >= 0.95 and v >= 0.90:
                saturated.append("%s #%02x%02x%02x" % (path.name, r, g, b))
                break
    check("QA25 禁用纯黑/纯白", not pure, "违规 %s" % sorted(set(pure)))
    check("QA26 禁用 #ffd700 类高饱和黄（S>=0.95 且 V>=0.90）", not saturated,
          "违规 %s" % sorted(set(saturated)))

    # 12 三新图标（归 floor3_icons 的重绘流程验；瓦片 scope 不越界下结论）
    if full:
        _qa_icons(check)

    passed = sum(1 for _, ok, _ in results if ok)
    lines = ["%s  %s%s" % ("PASS" if ok else "FAIL", name, ("  [%s]" % detail) if detail and not ok else "")
             for name, ok, detail in results]
    if verbose:
        print("-" * 100)
        for name, ok, detail in results:
            print("%-4s %-58s %s" % ("PASS" if ok else "FAIL", name, detail))
        print("-" * 100)
        if matrix:
            print("敌人剪影 IoU 矩阵（行 vs 列）：")
            for row in matrix:
                print("   " + row)
    return passed == len(results), lines


def iou_matrix(quiet: bool = False) -> tuple[float, dict[str, object]]:
    names = ENEMY_ORDER
    for mode, label in ((True, "居中归一化（口径：形状差异）"), (False, "原始格内位置（作者排版）")):
        sil = enemy_silhouettes(mode)
        worst = (0.0, "", "")
        for a in names:
            for b in names:
                if a == b:
                    continue
                value = iou(sil[a], sil[b])
                if value > worst[0]:
                    worst = (value, a, b)
        if not quiet:
            print("[%s]" % label)
            print("        " + " ".join("%-6s" % n[:6] for n in names))
            for a in names:
                print("%-8s" % a[:7] + " ".join(
                    "%.3f " % (1.0 if a == b else iou(sil[a], sil[b])) for b in names))
            print("   max = %.3f (%s vs %s)" % worst)
    worst_value, worst_a, worst_b, table = pairwise_iou(True)
    areas = {n: float(len(s)) for n, s in enemy_silhouettes(True).items()}
    return worst_value, {"worst": [worst_value, worst_a, worst_b], "pairwise": table, "areas": areas}


def sweep() -> None:
    """坐标下降：在约束内搜索 cx / torso_w / head_w，最小化六敌人最大两两剪影 IoU。"""
    raise RuntimeError("Legacy character/independent shield sweep is permanently retired")


def _write_qa_verdict(payload_key: str, runner: str, ok: bool, lines: list[str]) -> None:
    """把 QA 结论回写进指标 JSON（full -> "qa"，瓦片 -> "qa_tiles"），便于后续 / CI 直接读取。"""
    try:
        payload = json.loads(METRICS.read_text(encoding="utf-8"))
        payload.get("drones", {}).pop("rotor", None)
        payload.get("enemies", {}).get("shieldman", {}).pop("shield_sheet", None)
        payload[payload_key] = {
            "runner": runner,
            "assertions": len(lines),
            "passed": sum(1 for line in lines if line.startswith("PASS")),
            "failed": [line for line in lines if line.startswith("FAIL")],
            "verdict": "FLOOR3_ASSET_QA_PASS" if ok else "FLOOR3_ASSET_QA_FAIL",
            "lines": lines,
        }
        METRICS.parent.mkdir(parents=True, exist_ok=True)
        METRICS.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
                           encoding="utf-8")
    except Exception as exc:
        print("[qa] QA 结论回写失败：%s" % exc)


def main(argv: list[str]) -> int:
    if "--board" in argv:
        raise ValueError("Preview board generation is retired")
    if "--qa-reference" in argv:
        checks = []
        def reference_check(name, ok, detail=""):
            checks.append((name, bool(ok), detail))
        _qa_reference_assets(reference_check)
        lines = [("PASS" if ok else "FAIL") + "  " + name + " " + detail for name, ok, detail in checks]
        ok = all(result for _, result, _ in checks)
        _write_qa_verdict("qa_reference", "python _tools/assets/floor3_assets.py --qa-reference", ok, lines)
        for line in lines:
            print(line)
        print("FLOOR3_REFERENCE_QA_PASS" if ok else "FLOOR3_REFERENCE_QA_FAIL")
        return 0 if ok else 1
    if "--iou" in argv:
        worst, info = iou_matrix()
        print("max pairwise IoU = %.3f" % worst)
        return 0
    if "--sweep" in argv:
        if (DOCS / "chapter3_asset_manifest.json").exists():
            raise RuntimeError("Legacy sprite sweep disabled: reference-based assets must be packed from approved ImageGen sheets")
        TEX.mkdir(parents=True, exist_ok=True)
        sweep()
        return 0
    if "--tiles" in argv:
        generate_tiles()   # 只写 wasteland_tiles.png / platform_tiles.png + 瓦片指标
        return 0
    if "--qa-tiles" in argv:
        # 只重绘瓦片、只判瓦片断言（QA01~06、QA20~26、QA30~33）：
        # 敌人/无人机/炸弹/图标此刻可能正被并行任务重写，替它们下结论只会双向误导。
        ok, lines = run_qa(scope="tiles")
        print("[qa] scope=tiles：只判瓦片断言（敌人/无人机/炸弹/图标未重绘、也不下结论，"
              "归各自的重绘流程）；预览生成已清退"
              "")
        _write_qa_verdict("qa_tiles", "python _tools/assets/floor3_assets.py --qa-tiles", ok, lines)
        print("FLOOR3_ASSET_QA_PASS" if ok else "FLOOR3_ASSET_QA_FAIL")
        return 0 if ok else 1
    if "--qa" in argv:
        ok, lines = run_qa()
        _write_qa_verdict("qa", "python _tools/assets/floor3_assets.py --qa", ok, lines)
        print("FLOOR3_ASSET_QA_PASS" if ok else "FLOOR3_ASSET_QA_FAIL")
        return 0 if ok else 1
    generate()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
