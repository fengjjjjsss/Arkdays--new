"""Draw the 64x64 pixel icon for C066 (Chixiao sheath) into its own atlas.

The icon only uses straight pixel rows along a 45-degree axis plus a dark
outline, matching the existing 64x64 collectible sheets.  Output:
resources/texture/collectibles/crisis_collectible_icons.png (one cell).
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "resources" / "texture" / "collectibles" / "crisis_collectible_icons.png"
SIZE = 64

OUTLINE = (24, 14, 22, 255)
SHEATH_DARK = (34, 32, 52, 255)
SHEATH = (54, 54, 82, 255)
SHEATH_LIGHT = (86, 90, 128, 255)
GOLD_DARK = (150, 98, 34, 255)
GOLD = (214, 160, 58, 255)
GOLD_LIGHT = (250, 214, 120, 255)
BLADE_DARK = (120, 14, 24, 255)
BLADE = (206, 34, 44, 255)
BLADE_LIGHT = (255, 120, 112, 255)
WRAP = (140, 24, 30, 255)
WRAP_LIGHT = (196, 54, 52, 255)
GLOW = (255, 80, 70, 120)


def _band(img: Image.Image, start: tuple[int, int], length: int, colors: list[tuple[int, int, int, int]]) -> None:
    """Paint a diagonal bar running up-right; colors are the cross-section from one edge to the other."""
    x0, y0 = start
    half = len(colors) // 2
    for step in range(length):
        cx = x0 + step
        cy = y0 - step
        for offset, color in enumerate(colors):
            d = offset - half
            for px, py in ((cx + d, cy + d), (cx + d + 1, cy + d)):
                if 0 <= px < SIZE and 0 <= py < SIZE:
                    img.putpixel((px, py), color)


def _outline(img: Image.Image) -> Image.Image:
    """Add a one-pixel dark rim around every opaque pixel."""
    out = img.copy()
    for y in range(SIZE):
        for x in range(SIZE):
            if img.getpixel((x, y))[3] > 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < SIZE and 0 <= ny < SIZE and img.getpixel((nx, ny))[3] == 255:
                    out.putpixel((x, y), OUTLINE)
                    break
    return out


def build() -> Image.Image:
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    # Scabbard: lower-left long body with gold chape, band and throat.
    _band(img, (6, 57), 25, [SHEATH_DARK, SHEATH, SHEATH, SHEATH_LIGHT, SHEATH_DARK])
    for start, length in (((6, 57), 3), ((16, 47), 2), ((28, 35), 3)):
        _band(img, start, length, [GOLD_DARK, GOLD, GOLD, GOLD_LIGHT, GOLD_DARK])
    # Half-drawn red blade between the throat and the guard.
    _band(img, (31, 32), 12, [BLADE_DARK, BLADE, BLADE, BLADE_LIGHT])
    # Guard: short gold bar across the axis.
    for i in range(-4, 5):
        for w in range(2):
            x, y = 43 + i + w, 20 + i
            if 0 <= x < SIZE and 0 <= y < SIZE:
                img.putpixel((x, y), GOLD_LIGHT if w == 0 else GOLD_DARK)
    # Grip: red wrap with lighter diamonds, gold pommel at the tip.
    _band(img, (45, 18), 10, [WRAP, WRAP, WRAP_LIGHT, WRAP])
    for step in range(1, 10, 3):
        img.putpixel((45 + step, 18 - step), GOLD_LIGHT)
    _band(img, (55, 8), 3, [GOLD_DARK, GOLD, GOLD_LIGHT, GOLD_DARK])
    return _outline(img)


def main() -> None:
    icon = build()
    sheet = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    sheet.alpha_composite(icon)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT)
    print(f"wrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
