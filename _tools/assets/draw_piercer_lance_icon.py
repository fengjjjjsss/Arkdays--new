"""C071 前进号图标：按“冠军”穿刺手长枪的外形与配色逐像素绘制 64x64 藏品图标。

斜向锥形骑枪（铜色枪身、中线高光）、暗色护手与琥珀宝石、缠布枪柄，闭合深色描边、硬边透明。
配色取自 art_source/generated/floor3/sarkaz_piercer_actions.png 的冲刺帧。
用法：python _tools/assets/draw_piercer_lance_icon.py [--preview 输出预览PNG路径]
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "resources" / "texture" / "collectibles" / "c071.png"
SIZE = 64
VAMPLATE = (19.0, 45.0)
TIP = (59.0, 5.0)
CONE_RADIUS = 7.2
GUARD_RADIUS = 9.5
GRIP_HALF = 2.2

OUTLINE = (38, 22, 22, 255)
CORE = (250, 216, 168, 255)
LIGHT = (214, 128, 84, 255)
MID = (167, 71, 49, 255)
SHADOW = (112, 46, 36, 255)
GUARD = (58, 48, 58, 255)
GUARD_LIGHT = (96, 84, 98, 255)
GEM = (236, 160, 48, 255)
GEM_LIGHT = (255, 222, 120, 255)
WRAP = (196, 192, 200, 255)
WRAP_DARK = (120, 114, 128, 255)
POMMEL = (70, 60, 70, 255)


def color_at(x: float, y: float) -> tuple[int, int, int, int] | None:
    """返回像素中心 (x, y) 的颜色；不在枪上返回 None。"""
    ux, uy = TIP[0] - VAMPLATE[0], TIP[1] - VAMPLATE[1]
    length = math.hypot(ux, uy)
    ux, uy = ux / length, uy / length
    dx, dy = x - VAMPLATE[0], y - VAMPLATE[1]
    t = dx * ux + dy * uy
    s = dx * uy - dy * ux
    if 2.0 <= t <= length:
        radius = CONE_RADIUS * (1.0 - (t - 2.0) / (length - 2.0))
        if abs(s) <= radius + 0.35:
            n = s / max(radius, 0.6)
            if t > length - 6.0:
                return LIGHT if n < 0.3 else MID
            if abs(n) < 0.22:
                return CORE
            if n < 0.0:
                return LIGHT
            return MID if n < 0.62 else SHADOW
    if -1.5 <= t < 2.0 and abs(s) <= GUARD_RADIUS - abs(t + 0.5) * 0.6:
        if math.hypot(t - 0.2, s) <= 2.3:
            return GEM_LIGHT if (s < -0.4 and t < 0.6) else GEM
        return GUARD_LIGHT if s < -3.5 else GUARD
    if -15.0 <= t < -1.5 and abs(s) <= GRIP_HALF:
        band = int(math.floor(-t / 2.0)) % 2 == 0
        return WRAP if band else WRAP_DARK
    if -18.5 <= t < -15.0 and abs(s) <= 3.2:
        return POMMEL
    return None


def draw() -> Image.Image:
    """逐像素填色，再给透明邻格补闭合描边。"""
    image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    pixels = image.load()
    for y in range(SIZE):
        for x in range(SIZE):
            color = color_at(x + 0.5, y + 0.5)
            if color is not None:
                pixels[x, y] = color
    filled = {(x, y) for y in range(SIZE) for x in range(SIZE) if pixels[x, y][3] > 0}
    for x, y in list(filled):
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < SIZE and 0 <= ny < SIZE and (nx, ny) not in filled:
                pixels[nx, ny] = OUTLINE
    return image


def main() -> None:
    """写出图标，可选输出放大预览。"""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", type=Path, default=None, help="放大6倍的预览图路径（写到项目树外）")
    args = parser.parse_args()
    image = draw()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUTPUT)
    print("wrote", OUTPUT)
    if args.preview is not None:
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        image.resize((SIZE * 6, SIZE * 6), Image.NEAREST).save(args.preview)
        print("preview", args.preview)


if __name__ == "__main__":
    main()
