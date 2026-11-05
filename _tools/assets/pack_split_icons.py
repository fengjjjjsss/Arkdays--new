"""Draw the icons that used to borrow older art, so every item has its own.

  * pickup_reinforcement_beacon  was sharing 状态强化 (pickup_spiral)
  * pickup_tactical_battery      was sharing 扳机过载 (pickup_rapid)
  * C044 调兵密令 / C045 扩编名册  were sharing the disabled C019 cell

Pickups follow the rules in pickup_icons.py (16x16, hard alpha, closed outline).
Collectibles are drawn on a 32px grid and doubled to the 64x64 collectible size.

Usage:
    python _tools/assets/pack_split_icons.py
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pickup_icons import apply_outline  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
PICKUP_DIR = ROOT / "resources" / "pickups" / "icons"
COLLECTIBLE_DIR = ROOT / "resources" / "texture" / "collectibles"

OUTLINE = (20, 19, 28, 255)
RED = (229, 57, 53, 255)
RED_DARK = (140, 28, 34, 255)
AMBER = (255, 214, 96, 255)
GREEN = (102, 222, 120, 255)
GREEN_DARK = (34, 120, 76, 255)
STEEL = (168, 178, 190, 255)
STEEL_DARK = (92, 102, 118, 255)
PAPER = (232, 222, 196, 255)
PAPER_DARK = (178, 160, 124, 255)
INK = (86, 72, 62, 255)
NAVY = (46, 62, 104, 255)
NAVY_LIGHT = (84, 108, 162, 255)
SKIN = (236, 196, 150, 255)


def draw_beacon() -> Image.Image:
    """A red-lit mast sending signal arcs: the only silhouette with detached arcs."""
    layer = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    draw.polygon([(6, 12), (9, 12), (8, 6), (7, 6)], fill=STEEL)
    draw.rectangle([4, 12, 11, 13], fill=STEEL_DARK)
    draw.rectangle([6, 3, 9, 5], fill=RED)
    draw.point((7, 3), fill=AMBER)
    draw.line([(3, 2), (2, 3), (2, 5), (3, 6)], fill=AMBER)
    draw.line([(12, 2), (13, 3), (13, 5), (12, 6)], fill=AMBER)
    return layer


def draw_battery() -> Image.Image:
    """A horizontal cell with green charge bars and a terminal nub."""
    layer = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    draw.rectangle([2, 5, 12, 11], fill=STEEL_DARK)
    draw.rectangle([13, 7, 13, 9], fill=STEEL)
    draw.rectangle([3, 6, 4, 10], fill=GREEN)
    draw.rectangle([6, 6, 7, 10], fill=GREEN)
    draw.rectangle([9, 6, 10, 10], fill=GREEN_DARK)
    draw.line([(3, 6), (4, 6)], fill=(204, 255, 200, 255))
    return layer


def draw_secret_order() -> Image.Image:
    """调兵密令: a folded dispatch closed with a red wax seal and a ribbon."""
    layer = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    draw.polygon([(4, 8), (27, 6), (28, 25), (5, 27)], fill=PAPER)
    draw.polygon([(4, 8), (27, 6), (16, 17)], fill=PAPER_DARK)
    draw.line([(4, 8), (16, 17), (27, 6)], fill=INK)
    for y in (20, 23):
        draw.line([(8, y), (13, y)], fill=INK)
    draw.polygon([(13, 18), (11, 28), (14, 26), (16, 29), (17, 19)], fill=RED_DARK)
    draw.ellipse([11, 12, 21, 22], fill=RED)
    draw.ellipse([13, 14, 19, 20], fill=RED_DARK)
    draw.line([(14, 15), (16, 14)], fill=(255, 150, 130, 255))
    draw.line([(16, 17), (18, 17)], fill=AMBER)
    draw.line([(16, 15), (16, 19)], fill=AMBER)
    return layer


def draw_roster() -> Image.Image:
    """扩编名册: an open ledger of three heads with a green plus for the added recruit."""
    layer = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    draw.rectangle([3, 7, 28, 27], fill=NAVY)
    draw.rectangle([3, 26, 28, 27], fill=NAVY_LIGHT)
    draw.rectangle([5, 6, 15, 24], fill=PAPER)
    draw.rectangle([16, 6, 26, 24], fill=PAPER)
    draw.line([(15, 6), (15, 24)], fill=PAPER_DARK)
    draw.line([(16, 6), (16, 24)], fill=PAPER_DARK)
    for index, y in enumerate((8, 13, 18)):
        draw.rectangle([7, y, 9, y + 2], fill=SKIN)
        draw.rectangle([6, y + 3, 10, y + 3], fill=NAVY_LIGHT)
        draw.line([(11, y + 1), (14, y + 1)], fill=INK)
    for y in (9, 12):
        draw.line([(18, y), (25, y)], fill=INK)
    draw.rectangle([20, 15, 23, 25], fill=GREEN)
    draw.rectangle([17, 18, 26, 22], fill=GREEN)
    draw.rectangle([21, 16, 22, 24], fill=(204, 255, 200, 255))
    draw.rectangle([18, 19, 25, 21], fill=(204, 255, 200, 255))
    return layer


def outlined_collectible(layer: Image.Image) -> Image.Image:
    """Dark rim on the 32px grid, then a nearest doubling to the 64x64 cell."""
    return apply_outline(layer).resize((64, 64), Image.NEAREST)


def main() -> int:
    outputs = {
        PICKUP_DIR / "icon_reinforcement_beacon.png": apply_outline(draw_beacon()),
        PICKUP_DIR / "icon_tactical_battery.png": apply_outline(draw_battery()),
        COLLECTIBLE_DIR / "c044.png": outlined_collectible(draw_secret_order()),
        COLLECTIBLE_DIR / "c045.png": outlined_collectible(draw_roster()),
    }
    for path, image in outputs.items():
        assert set(image.getchannel("A").getdata()) <= {0, 255}, path
        image.save(path, "PNG", optimize=True)
        print(path.name, image.size)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
