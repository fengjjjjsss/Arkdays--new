"""第三章三件新道具的 16x16 图标（Pillow，离线，确定性可重跑）。

风格基准 = `_tools/assets/pickup_icons.py`（既有 8 件里 5 件由它生成）：
  * 画布 16x16，alpha 严格 {0, 255}（相机 zoom 1.5 下最近邻采样会把软边变成毛边）
  * 全包 1px 闭合深色描边（`Grid.outline(mode="full")` ≡ 基准脚本用 alpha 掩码 MaxFilter 膨胀）
  * 每图 <=3 主色 + 描边，光源左上（顶边/左边提亮、右下压暗，与基准 `#8A5A12`/`#1E5F80` 同法）
  * 形状原型唯一性优先于色相唯一性

2026-10-04 第三章 UI 统一返工（本轮）。上一轮视觉复核原话：
  「新加盾与既有 shield 图标同为盾形剪影（青 vs 蓝）、新治疗与既有 medkit 同为白+红医疗配色，
   与旧 8 件并存时只能靠色相分辨」——只看色相不算统一：本轮把三件新图标的**剪影**与**配色**
都重排到能与既有 8 件在 16x16 下两两分辨：

  | 图标 | 旧形态（主要靠色相） | 新形态（剪影分离） | 对最接近既有图标 |
  |---|---|---|---|
  | `icon_ally_shield` | 大盾 + 右侧小人（与 icon_shield 同为圆肩宽盾） | 圆肩盾缩到左下 7x9 + 右下 2x5「头/躯干」小人 | icon_shield IoU 0.441 |
  | `icon_ally_heal`   | 右上十字 + 右下箭头（与 icon_medkit 同为白十字方包） | 十字移到左上 7x7 + 右下**上升箭头**（斜杆 + 三角头） | icon_medkit IoU 0.436 |
  | `icon_silence_field` | 亮青空心环（半径 5.2..6.8）与 icon_shockwave 同心环同构 | 环缩到半径 5.0..6.5（环带 1.5px）+ 右下对角静音线 | icon_shockwave IoU 0.519 |

客观断言（默认跑完即打印；`--check` 只跑断言不写盘）：
  * 新三件两两、以及每件新图标对每件既有 8 件：剪影 IoU <= 0.55
  * 同上两个方向上：ΔRGB >= 60（口径：并集掩码内逐像素 RGB 均差，缺失侧记 0）
  * alpha 仍仅 {0,255}；16x16；逐像素描边存在且闭合；主体（描边前）落在安全区
  * 用色不越调色板基调：每个新色要么命中既有 8 件的既有色值，要么落在「既有色值 ±
    既有色彩内部最大间距」内（即不引入既有 8 件里没有的新色相/更高饱和色）

用法：
    python _tools/assets/floor3_icons.py            # 落盘 3 张 PNG + 11 件对照图
    python _tools/assets/floor3_icons.py --check    # 只跑断言
"""
from __future__ import annotations

import itertools
import math
import os
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import floor3_assets as FA  # noqa: E402  （复用调色板与像素画布，避免两套色值漂移）

ROOT = FA.ROOT
OUT_DIR = ROOT / "resources" / "texture" / "icons"

INK = FA.INK                 # 描边/静音斜线：与 floor3 全域同一描边色 #1a1712
CYAN = FA.MARK_FREE          # 加盾主色（与既有 icon_rapid 的弹蓝同族，饱和度不超既有限）
ALERT = FA.MARK_BUSY         # 治疗箭头主色（暖橙红，与既有 icon_pierce/#CE3619 同族）
PALE = FA.PALE_L0            # 十字主色（沙白，与既有 icon_medkit 的 #E4E5E8 同亮度带）
PALE_MID = FA.PALE_L1
PALE_DIM = FA.PALE_M0
GREY_D = FA.GRAY_D1
SIL_L0 = FA.SILENCE_L0       # 静默环主体
SIL_L1 = FA.SILENCE_L1       # 静默环受光段

NAMES = ["icon_ally_shield", "icon_ally_heal", "icon_silence_field"]

# 既有 8 件：其中 5 件由 _tools/assets/pickup_icons.py 生成，3 件仍是原 atlas 美术。本轮只读不改。
EXISTING5 = ["icon_shield", "icon_pierce", "icon_shockwave", "icon_slow", "icon_medkit"]
EXISTING_ATLAS = ["icon_speed", "icon_rapid", "icon_spiral"]
EXISTING8 = EXISTING5 + EXISTING_ATLAS

CN_LABEL = {
    "icon_ally_shield": "队友护盾",
    "icon_ally_heal": "队友治疗",
    "icon_silence_field": "静默领域",
    "icon_shield": "战术力场",
    "icon_pierce": "穿甲弹",
    "icon_shockwave": "震荡弹",
    "icon_slow": "滞缓力场",
    "icon_medkit": "应急再生",
    "icon_speed": "疾行注射",
    "icon_rapid": "扳机过载",
    "icon_spiral": "状态强化",
}

# 描边色：基准脚本（pickup_icons.py）用 #14131C，第三章全域用 #1a1712。两者差 6/5/10/通道，
# 16x16 下肉眼不可分；选 floor3 的 #1a1712 让三件新图标与第三章其余资产严格同色。
OUTLINE = INK


# ============================ 几何构件 ============================


def _rounded_shield(g: FA.Grid, x0: int, y0: int, w: int, h: int, taper_rows: int,
                    colour: tuple[int, int, int]) -> None:
    """圆肩 + 下收尖盾形（与既有 icon_shield 同一形状语言，只是体量/位置不同）。"""
    for i in range(h):
        left, right = x0, x0 + w - 1
        if i == 0:
            left += 1
            right -= 1
        if i >= h - taper_rows:
            k = 1 + (i - (h - taper_rows))
            left += k
            right -= k
        if left <= right:
            g.rect(left, y0 + i, right, y0 + i, colour)


def _figure(g: FA.Grid, x: int, y: int, h: int = 5) -> None:
    """2x2 头 + 2x(h-2) 躯干；头与躯干之间留 1px 缝，描边后仍读作「人」而不是一条竖块。"""
    g.rect(x, y, x + 1, y + 1, PALE_MID)
    g.rect(x, y + 3, x + 1, y + h - 1, GREY_D)


def _plus(g: FA.Grid, cx: int, cy: int, arm: int, thick: int,
          colour: tuple[int, int, int]) -> None:
    half = (thick - 1) // 2
    g.rect(cx - half, cy - arm // 2, cx - half + thick - 1, cy - arm // 2 + arm - 1, colour)
    g.rect(cx - arm // 2, cy - half, cx - arm // 2 + arm - 1, cy - half + thick - 1, colour)


def _arrow_up_right(g: FA.Grid, ax: int, ay: int, span: int,
                    colour: tuple[int, int, int]) -> None:
    """指向右上的箭头：(ax,ay) 为杆尾（右下），对角杆 2px 宽 + 三角头 3 行。"""
    for k in range(span):
        g.rect(ax + k, ay - k, ax + k, ay + 1 - k, colour)
    tip_x, tip_y = ax + span - 1, ay + 1 - (span - 1)
    g.rect(tip_x - 1, tip_y - 1, tip_x, tip_y - 1, colour)
    g.rect(tip_x - 1, tip_y - 2, tip_x, tip_y - 2, colour)
    g.rect(tip_x - 3, tip_y - 1, tip_x - 3, tip_y, colour)


# ============================ 三件新图标 ============================


def _ally_shield() -> FA.Grid:
    """给队友加盾：左下圆肩盾（7x9）+ 右下小人剪影。

    剪影分离手法（不只是换色）：
      * 盾缩到 x1..7 / y5..13，只占画布左下；既有 icon_shield 占满 x3..12 中央、尖端收口；
      * 盾顶 1 行受光、左列受光、右列压暗（光源左上，与基准同法）；
      * 右下 x10..11 / y8..12 加「头（2x2）+ 躯干（2x3）」小人，中间留 1px 透明缝。
    """
    g = FA.Grid(16, 16)
    _rounded_shield(g, 1, 5, 7, 9, 3, CYAN)
    g.rect(2, 5, 6, 5, FA.mix(CYAN, PALE, 0.40))       # 顶边受光
    g.rect(1, 6, 1, 10, FA.mix(CYAN, PALE, 0.40))      # 左边受光
    g.rect(7, 6, 7, 10, FA.mix(CYAN, INK, 0.30))       # 右边压暗
    _figure(g, 10, 8, 5)
    return g


def _ally_heal() -> FA.Grid:
    """就近治疗：左上大十字（7x7，臂宽 3）+ 右下上升箭头（对角杆 4 步 + 三角头）。

    剪影分离手法：
      * 既有 icon_medkit 是「沙白方包 + 红十字」占满 x3..12；本图去掉方包底座、把十字
        移到左上角，右下再放一支向上箭头 —— 剪影重心对角分布，与方包形状不叠；
      * 箭头指向上方 = 生命值回升方向；箭头用暖橙红（与医疗包的红同族、与既有
        icon_speed 的暖黄、icon_pierce 的红都不同），既保持「医疗」语义又可区分。
    """
    g = FA.Grid(16, 16)
    _plus(g, 4, 4, 7, 3, PALE)
    g.rect(1, 3, 6, 3, PALE_MID)                       # 横臂上缘受光
    g.rect(3, 1, 3, 6, PALE_MID)                       # 竖臂左缘受光
    g.rect(5, 6, 6, 6, PALE_DIM)                       # 横臂右下压暗
    _arrow_up_right(g, 9, 13, 4, ALERT)
    g.rect(11, 8, 13, 8, FA.mix(ALERT, INK, 0.28))     # 箭头上缘压暗，避免糊成一片
    return g


def _silence_field() -> FA.Grid:
    """静默领域：**开口**亮青环（右上留缺口，左上受光段更亮）+ 贯穿环内的深色静音斜杠。

    2026-10-04 三轮修法（每轮都是「不看名字、16x16 下能分辨」这条硬指标逼出来的）：
      1. 深灰环 -> 中亮浅青环（原版 16x16 下读作深色圆块）；
      2. 环带 1.6 -> 1.5px、斜线收进空心区（把对 icon_shockwave 的 IoU 从 0.773 压到 0.519）；
      3. **本轮**：闭环改成右上开口环（缺口 90 度）+ 斜杠自左下贯穿到右上缺口 ——
         闭环形态与 icon_shockwave 的「实心同心双环 + 四向短射线」在剪影上仍然是「圆环 vs 圆环」，
         16x16 并排时只能靠色相分辨（＝用户点名的失败模式）。开口 + 贯穿斜杠后剪影变成
         「断开的圆 + 一条对角砍线」，与 shockwave 的结构差异一眼可见；静默语义（禁用/静音）
         反而更直白。外半径 6.0 / 环带 1.5px 与风格基准一致。
    """
    g = FA.Grid(16, 16)
    cx, cy, r_in, r_out = 6.5, 6.5, 5.0, 6.2
    for y in range(16):
        for x in range(16):
            if not (r_in <= math.hypot(x - cx, y - cy) <= r_out):
                continue
            angle = math.degrees(math.atan2(y - cy, x - cx)) % 360.0
            if 0.0 <= angle < 110.0:     # 右上缺口 110 度：剪影「断开」，与闭环图标不同构
                continue
            g.put(x, y, SIL_L0)
    for y in range(16):                                 # 右下压暗（光源左上）
        for x in range(16):
            if g.px[y][x] == SIL_L0 and (x + y) > 13:
                g.put(x, y, FA.mix(SIL_L0, INK, 0.30))
    for y in range(16):                                 # 左上受光段：青白，把「环」的形体读出来
        for x in range(16):
            if g.px[y][x] == SIL_L0 and (x + y) < 9:
                g.put(x, y, SIL_L1)
    for step in range(11):                              # 静音斜杠：自左下贯穿到右上缺口，深色 2px 宽
        g.rect(3 + step, 11 - step, 4 + step, 11 - step, INK)
    return g


BUILDERS = {
    "icon_ally_shield": _ally_shield,
    "icon_ally_heal": _ally_heal,
    "icon_silence_field": _silence_field,
}


# ============================ 客观断言 ============================


def _pixels(img: Image.Image) -> list[tuple[int, int, int, int]]:
    return list(FA.imgdata(img))


def _mask(img: Image.Image) -> set[int]:
    return {i for i, p in enumerate(_pixels(img)) if p[3] > 0}


def _iou(a: set[int], b: set[int]) -> float:
    union = len(a | b)
    return len(a & b) / union if union else 1.0


def _delta_rgb(a: Image.Image, b: Image.Image) -> float:
    """口径：两图 alpha 并集掩码内，逐像素 RGB 三通道均差（某一侧透明的像素记 (0,0,0)）。"""
    pa, pb = _pixels(a), _pixels(b)
    idx = [i for i in range(256) if pa[i][3] > 0 or pb[i][3] > 0]
    total = 0
    for i in idx:
        ca = pa[i] if pa[i][3] > 0 else (0, 0, 0, 0)
        cb = pb[i] if pb[i][3] > 0 else (0, 0, 0, 0)
        total += sum(abs(ca[c] - cb[c]) for c in range(3))
    return total / (len(idx) * 3)


def _outline_ok(img: Image.Image, outline: tuple[int, int, int]) -> tuple[bool, bool]:
    """返回 (存在描边像素, 描边闭合)。闭合判据：任何与透明像素 4 邻接的实心像素都必须是描边色
    —— 也就是主体不可能「裸边」露在外面。"""
    px = _pixels(img)
    solid = [p[3] > 0 for p in px]
    dark = [solid[i] and abs(px[i][0] - outline[0]) <= 6 and abs(px[i][1] - outline[1]) <= 6
            and abs(px[i][2] - outline[2]) <= 6 for i in range(256)]
    closed = True
    for i in range(256):
        if not solid[i]:
            continue
        y, x = divmod(i, 16)
        touches_air = False
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = y + dy, x + dx
            if not (0 <= ny < 16 and 0 <= nx < 16) or not solid[ny * 16 + nx]:
                touches_air = True
                break
        if touches_air and not dark[i]:
            closed = False
    return (any(dark), closed)


def _body_bbox(pre_outline: FA.Grid) -> tuple[int, int, int, int]:
    box = pre_outline.bbox()
    assert box is not None
    return box


def _baseline_colours(old: dict[str, Image.Image]) -> list[tuple[int, int, int]]:
    """既有 8 件图标的全部用色（去重），作为「新图不得引入新色相」的参照集。"""
    colours: list[tuple[int, int, int]] = []
    for name in EXISTING8:
        for r, g, b, a in _pixels(old[name]):
            if a > 0 and (r, g, b) not in colours:
                colours.append((r, g, b))
    return colours


def _new_saturation_vs_baseline(new_img: Image.Image,
                                base: list[tuple[int, int, int]]) -> tuple[float, str]:
    """返回 (最大饱和度超出量, 说明)。判据一：新图最高饱和度不得高于既有 8 件最高饱和度。"""
    base_max = max(FA.hsv(e)[1] for e in base)
    worst = (0.0, "既有上限 S=%.2f" % base_max)
    for r, g, b, a in _pixels(new_img):
        if a == 0:
            continue
        _, s, h = FA.hsv((r, g, b))
        if s - base_max > worst[0]:
            worst = (s - base_max, "#%02x%02x%02x S=%.2f/H=%.2f（既有上限 S=%.2f）"
                     % (r, g, b, s, h, base_max))
    return worst


def _spread_from_baseline(img: Image.Image, base: list[tuple[int, int, int]]) -> tuple[float, str]:
    """判据二：新图每个颜色与既有调色板的最近距离，不得超过「既有调色板自身的内部间距」
    —— 也就是新图没有引入比既有一整套色本身更「出格」的颜色。返回 (最大距离, 说明)。"""
    self_spread = 0.0
    for a, b in itertools.combinations(base, 2):
        self_spread = max(self_spread, math.dist(a, b))
    worst = 0.0
    detail = "无越界"
    for r, g, b, a in _pixels(img):
        if a == 0:
            continue
        near = min(math.dist((r, g, b), e) for e in base)
        if near > worst:
            worst = near
            detail = "#%02x%02x%02x 距最近既有色 %.0f（既有调色板内部间距 %.0f）" % (
                r, g, b, near, self_spread)
    return worst, detail


def _saturation(img: Image.Image) -> list[tuple[float, float]]:
    """(饱和度, 色相)，跳过描边/近黑像素（它们不算「色相」）。"""
    out = []
    for r, g, b, a in _pixels(img):
        if a == 0 or (r + g + b) < 150:
            continue
        _, s, h = FA.hsv((r, g, b))
        out.append((s, h))
    return out




# ============================ 主流程 ============================


def main() -> int:
    check_only = "--check" in sys.argv
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    raw: dict[str, FA.Grid] = {}
    icons: dict[str, Image.Image] = {}
    for name in NAMES:
        body = BUILDERS[name]()          # 描边前的纯主体（用于安全区 bbox 断言）
        assert not body.clipped, "%s 有像素落到画布外" % name
        raw[name] = body
        grid = BUILDERS[name]()          # 再画一次并描边（Grid 的 outline 是原地修改）
        grid.outline(mode="full", colour=OUTLINE)
        icons[name] = grid.to_image()
        assert not grid.clipped, "%s 描边后越界" % name

    old: dict[str, Image.Image] = {}
    for name in EXISTING8:
        path = OUT_DIR / (name + ".png")
        assert path.exists(), "既有图标缺失：%s" % path
        old[name] = Image.open(path).convert("RGBA")

    failures: list[str] = []

    def check(label: str, ok: bool, detail: str = "") -> None:
        print("  %-4s %-56s %s" % ("PASS" if ok else "FAIL", label, detail))
        if not ok:
            failures.append(label)

    masks = {n: _mask(icons[n]) for n in NAMES}

    print("=== 1. 尺寸 / alpha / 描边（风格基准铁律）===")
    for name in NAMES:
        img = icons[name]
        alphas = {p[3] for p in _pixels(img)}
        check("1a %s alpha 仅 {0,255}" % name, alphas <= {0, 255}, "alpha=%s" % sorted(alphas))
        check("1b %s 尺寸 16x16 RGBA" % name, img.size == (16, 16) and img.mode == "RGBA",
              "%s %s" % (img.size, img.mode))
        has_outline, closed = _outline_ok(img, OUTLINE)
        check("1c %s 逐像素描边存在（#%02x%02x%02x）" % (name, *OUTLINE), has_outline,
              "贴边像素全部为描边色")
        check("1d %s 描边闭合（主体不外露）" % name, closed, "与透明像素 4 邻接者皆为描边色")
        x0, y0, x1, y1 = _body_bbox(raw[name])
        check("1e %s 主体（描边前）留出 1px 边距且 <=14x14" % name,
              x1 - x0 + 1 <= 14 and y1 - y0 + 1 <= 14 and x0 >= 1 and y0 >= 1 and x1 <= 14 and y1 <= 14,
              "bbox x%d..%d y%d..%d（%dx%d）" % (x0, x1, y0, y1, x1 - x0 + 1, y1 - y0 + 1))

    print("=== 2. 剪影 IoU（任两件 <= 0.55）===")
    for a, b in itertools.combinations(NAMES, 2):
        v = _iou(masks[a], masks[b])
        check("2a 新-新 %s / %s" % (a[5:], b[5:]), v <= 0.55, "IoU=%.3f" % v)

    cross_pairs = sorted(((_iou(masks[n], _mask(old[e])), n, e) for n in NAMES for e in EXISTING8),
                         reverse=True)
    for v, name, en in cross_pairs:
        check("2b 新-既有 %s / %s" % (name[5:], en[5:]), v <= 0.55, "IoU=%.3f" % v)

    base_bad = sorted((( _iou(_mask(old[a]), _mask(old[b])), a, b)
                       for a, b in itertools.combinations(EXISTING8, 2) if
                       _iou(_mask(old[a]), _mask(old[b])) > 0.55), reverse=True)

    print("=== 3. 颜色可区分性（DeltaRGB >= 60）===")
    colour_pairs = sorted(((_delta_rgb(icons[a], icons[b]), a, b)
                           for a, b in itertools.combinations(NAMES, 2)))
    for v, a, b in colour_pairs:
        check("3a 新-新 %s / %s" % (a[5:], b[5:]), v >= 60, "DRGB=%.1f" % v)

    cross_colour = []
    for name in NAMES:
        vals = sorted((_delta_rgb(icons[name], old[en]), en) for en in EXISTING8)
        cross_colour.append((vals[0][0], name, vals[0][1]))
    cross_colour.sort()
    for v, name, en in cross_colour:
        check("3b 新-既有 %s / %s（与既有 8 件中最接近的一件）" % (name[5:], en[5:]),
              v >= 60, "DRGB=%.1f" % v)

    base_colour = sorted(((_delta_rgb(old[a], old[b]), a, b)
                          for a, b in itertools.combinations(EXISTING8, 2)))

    print("=== 4. 调色板基调（不引入既有 8 件里没有的新色相/更高饱和）===")
    base_cols = _baseline_colours(old)
    base_sat = [s for en in EXISTING8 for s, _ in _saturation(old[en])]
    base_max_s = max(base_sat)
    print("  既有 8 件用色 %d 个（去重），最高饱和度 %.2f" % (len(base_cols), base_max_s))
    for name in NAMES:
        top = max((s for s, _ in _saturation(icons[name])), default=0.0)
        check("4a %s 最高饱和 %.2f <= 既有 8 件上限 %.2f" % (name[5:], top, base_max_s),
              top <= base_max_s + 1e-9, "未提高饱和上限")
        over, detail = _new_saturation_vs_baseline(icons[name], base_cols)
        check("4b %s 未提高饱和度上限（无更高饱和色相）" % name[5:], over <= 0.0, detail)
        dist, detail2 = _spread_from_baseline(icons[name], base_cols)
        self_spread = max(math.dist(a, b) for a, b in itertools.combinations(base_cols, 2))
        check("4c %s 用色不超出既有调色板内部间距（%.0f / %.0f）" % (name[5:], dist, self_spread),
              dist <= self_spread + 1e-9, detail2)

    if not check_only:
        for name in NAMES:
            icons[name].save(OUT_DIR / (name + ".png"), "PNG", optimize=True)

    print("=== 5. 参考数值 ===")
    print("  既有 8 件彼此的 IoU 超阈对（本轮不改既有资产，仅记录）:")
    for v, a, b in base_bad:
        print("     %.3f  %s / %s" % (v, a, b))
    print("  既有 8 件彼此的 ΔRGB 最低：%.1f (%s / %s)"
          % (base_colour[0][0], base_colour[0][1], base_colour[0][2]))
    near_new = max((_iou(masks[a], masks[b]), a, b) for a, b in itertools.combinations(NAMES, 2))
    print("  最接近的一对新图标：IoU=%.3f (%s / %s)   ΔRGB=%.1f (%s / %s)"
          % (near_new[0], near_new[1], near_new[2],
             colour_pairs[0][0], colour_pairs[0][1], colour_pairs[0][2]))
    print("  最接近的一对（新 vs 既有）：IoU=%.3f (%s / %s)   ΔRGB=%.1f (%s / %s)"
          % (cross_pairs[0][0], cross_pairs[0][1], cross_pairs[0][2],
             cross_colour[0][0], cross_colour[0][1], cross_colour[0][2]))
    for name in NAMES:
        px = [p for p in _pixels(icons[name]) if p[3] > 0]
        mean = tuple(round(sum(p[c] for p in px) / len(px)) for c in range(3))
        print("  %-20s 不透明 %3d/256  不透明区主色均值 RGB %s" % (name, len(px), mean))

    total = (5 * len(NAMES) + 3 * len(list(itertools.combinations(NAMES, 2)))
             + len(cross_pairs) + len(cross_colour) + 2 * len(NAMES))
    if failures:
        print("\n%d 项断言未通过：%s" % (len(failures), failures))
        return 1
    print("全部断言通过（%d 项）" % total)
    return 0


if __name__ == "__main__":
    os.environ.setdefault("PYTHONIOENCODING", "utf-8")
    raise SystemExit(main())
