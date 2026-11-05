"""Bake the persistent wreck art for the elite armored car and helicopter.

The wreck sprite must stay inside its 48x32 collision footprint, otherwise
units visibly clip through art that overhangs the blocking rectangle.  Each
output is therefore a 192x128 canvas (the 4x texel density of the enemy
sprites) drawn at scale 0.25, so the canvas edge IS the footprint edge.

Source frames come from the elite idle sheets.  The hull is crushed column by
column (not a uniform squash), charred to readable ash tones, torn with ember-lit
splits and set on a scorched patch with scattered debris.  Fire and smoke are animated
at runtime by scene/world/destructible_wreck.gd.

Usage:
    python _tools/assets/pack_elite_wrecks.py
"""
from __future__ import annotations

import math
import random
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ENEMIES = ROOT / "resources" / "texture" / "floor5" / "enemies"
OUT_DIR = ROOT / "resources" / "texture" / "floor5" / "props"

FRAME = 384
CANVAS = (192, 128)
BLOCK = 4  # one world pixel
BASELINE = 118  # ground line of the crushed hull inside the canvas

SOOT = (17, 15, 16)
EMBER = (236, 104, 26)
EMBER_HOT = (255, 196, 92)


def first_frame(name: str) -> Image.Image:
    """Return the tight crop of frame 0 from an idle sheet."""
    sheet = Image.open(ENEMIES / name).convert("RGBA")
    frame = sheet.crop((0, 0, FRAME, FRAME))
    return frame.crop(frame.getbbox())


def smooth_noise(rng: random.Random, count: int, knots: int) -> list[float]:
    """Piecewise-cosine noise in -1..1, one value per column."""
    points = [rng.uniform(-1.0, 1.0) for _ in range(knots + 1)]
    values: list[float] = []
    for index in range(count):
        position = index / max(count - 1, 1) * knots
        low = min(int(position), knots - 1)
        blend = (1.0 - math.cos((position - low) * math.pi)) * 0.5
        values.append(points[low] * (1.0 - blend) + points[low + 1] * blend)
    return values


def crush(source: Image.Image, width: int, height: int, rng: random.Random, sag: float) -> Image.Image:
    """Flatten to width x height, varying the crushed height per 4px column."""
    base = source.resize((width, source.height), Image.NEAREST)
    noise = smooth_noise(rng, width // BLOCK + 1, 7)
    tilt = rng.choice((-1.0, 1.0))
    result = Image.new("RGBA", (width, height + 12), (0, 0, 0, 0))
    for x in range(width):
        block = x // BLOCK
        column_height = max(8, int(height * (1.0 + noise[block] * sag)))
        column = base.crop((x, 0, x + 1, base.height)).resize((1, column_height), Image.NEAREST)
        lean = int(tilt * (x / width - 0.5) * 8.0 / BLOCK) * BLOCK
        result.alpha_composite(column, (x, height + 6 - column_height + lean))
    return result


def block_noise(rng: random.Random, size: tuple[int, int]) -> dict[tuple[int, int], float]:
    """Random 0..1 value per world pixel, so charring keeps the sprite's pixel grain."""
    return {(x, y): rng.random() for x in range(size[0] // BLOCK + 2) for y in range(size[1] // BLOCK + 2)}


def char(layer: Image.Image, rng: random.Random) -> Image.Image:
    """Burn the hull: ash-grey panels stretched from the dark source, faded paint in patches."""
    noise = block_noise(rng, layer.size)
    source = layer.copy().load()
    pixels = layer.load()
    for y in range(layer.height):
        for x in range(layer.width):
            red, green, blue, alpha = pixels[x, y]
            if alpha == 0:
                continue
            light = (red * 0.3 + green * 0.59 + blue * 0.11) / 255.0
            patch = noise[(x // BLOCK, y // BLOCK)]
            keep = 0.42 if patch > 0.7 else 0.14
            grey = 40.0 + min(light, 0.6) ** 0.75 * 130.0 - (16.0 if patch < 0.22 else 0.0)
            top_edge = y >= BLOCK and source[x, y - BLOCK][3] == 0
            if top_edge:
                grey += 34.0
            pixels[x, y] = (
                int(grey * 1.04 * (1.0 - keep) + red * keep),
                int(grey * 0.97 * (1.0 - keep) + green * keep),
                int(grey * 0.92 * (1.0 - keep) + blue * keep),
                255,
            )
    return layer


def gashes(layer: Image.Image, rng: random.Random, count: int) -> Image.Image:
    """Tear ragged black splits through the hull, with single embers smouldering along them."""
    alpha = layer.getchannel("A")
    box = alpha.getbbox()
    if box is None:
        return layer
    pixels = layer.load()

    def paint(column: int, row: int, color: tuple[int, int, int]) -> None:
        for py in range(row * BLOCK, row * BLOCK + BLOCK):
            for px in range(column * BLOCK, column * BLOCK + BLOCK):
                if 0 <= px < layer.width and 0 <= py < layer.height and pixels[px, py][3] > 0:
                    pixels[px, py] = (*color, 255)

    for _ in range(count):
        column = rng.randrange(box[0] // BLOCK + 3, box[2] // BLOCK - 3)
        row = rng.randrange(box[1] // BLOCK + 2, box[3] // BLOCK - 2)
        for step in range(rng.randint(5, 9)):
            paint(column, row, SOOT)
            if rng.random() < 0.5:
                paint(column, row + 1, SOOT)
            if rng.random() < 0.22:
                paint(column, row - 1, EMBER if rng.random() < 0.7 else EMBER_HOT)
            column += 1
            row += rng.choice((-1, 0, 0, 1))
    return layer


def rect(canvas: Image.Image, x: int, y: int, w: int, h: int, color: tuple[int, ...]) -> None:
    """Fill whole world pixels; anything outside the canvas is dropped."""
    fill = Image.new("RGBA", (w * BLOCK, h * BLOCK), (*color[:3], color[3] if len(color) > 3 else 255))
    canvas.alpha_composite(fill, (x * BLOCK, y * BLOCK)) if 0 <= x and 0 <= y and (x + w) * BLOCK <= canvas.width and (y + h) * BLOCK <= canvas.height else None


def scorch(canvas: Image.Image, rng: random.Random) -> None:
    """Translucent soot under the wreck; the ragged rim thins out on the pixel grid."""
    columns = canvas.width // BLOCK
    rows = canvas.height // BLOCK
    for y in range(rows):
        for x in range(columns):
            nx = (x + 0.5 - columns / 2) / (columns / 2)
            ny = (y + 0.5 - rows * 0.68) / (rows * 0.31)
            distance = nx * nx + ny * ny
            if distance > 1.0 + rng.uniform(-0.16, 0.0):
                continue
            strength = 1.0 - distance
            if strength < 0.25 and rng.random() < 0.45:
                continue
            rect(canvas, x, y, 1, 1, (*SOOT, 150 if strength > 0.4 else 95))


def debris(canvas: Image.Image, rng: random.Random, count: int) -> None:
    """Scatter hull shards over the upper footprint so the blocked ground reads as wreckage."""
    columns = canvas.width // BLOCK
    for _ in range(count):
        x = rng.randrange(3, columns - 5)
        y = rng.randrange(8, 14) if rng.random() < 0.6 else rng.randrange(27, 30)
        w = rng.randint(1, 3)
        rect(canvas, x, y, w, 1, (112, 104, 98, 255))
        rect(canvas, x, y + 1, w, 1, (48, 43, 43, 255))
        if rng.random() < 0.3:
            rect(canvas, x + w - 1, y, 1, 1, (*EMBER, 255))


def place_hull(canvas: Image.Image, hull: Image.Image) -> None:
    """Sit the hull's lowest opaque row on the baseline, centered on the footprint."""
    box = hull.getbbox()
    trimmed = hull.crop(box)
    canvas.alpha_composite(trimmed, ((canvas.width - trimmed.width) // 2, BASELINE - trimmed.height))


def build_car() -> Image.Image:
    rng = random.Random(4417)
    canvas = Image.new("RGBA", CANVAS, (0, 0, 0, 0))
    scorch(canvas, rng)
    debris(canvas, rng, 7)
    hull = crush(first_frame("lungmen_armored_car_elite_idle.png"), 180, 84, rng, 0.14)
    hull = gashes(char(hull, rng), rng, 4)
    place_hull(canvas, hull)
    return canvas


def strip_rotor(frame: Image.Image) -> Image.Image:
    """Drop the spinning main rotor; only the mast stub stays on the fuselage."""
    result = frame.copy()
    pixels = result.load()
    mast = int(frame.width * 0.38)
    for y in range(16):
        for x in range(frame.width):
            if abs(x - mast) > 12:
                pixels[x, y] = (0, 0, 0, 0)
    return result


def snap_tail(frame: Image.Image) -> Image.Image:
    """Break the tail boom and droop it; the nose side (left) stays in place."""
    split = int(frame.width * 0.62)
    body = frame.crop((0, 0, split, frame.height))
    tail = frame.crop((split, 0, frame.width, frame.height)).rotate(-12, resample=Image.NEAREST, expand=True)
    result = Image.new("RGBA", (frame.width + 12, frame.height + 24), (0, 0, 0, 0))
    result.alpha_composite(body, (0, 12))
    result.alpha_composite(tail, (split + 6, 18))
    return result


def blade(canvas: Image.Image, start: tuple[int, int], length: int, drop: int) -> None:
    """A bent rotor blade, one world pixel thick, with a pale leading edge."""
    for step in range(length):
        x = start[0] + step
        y = start[1] + drop * step // max(length, 1)
        rect(canvas, x, y, 1, 1, (58, 53, 52, 255))
        if step % 3 == 0:
            rect(canvas, x, y - 1, 1, 1, (128, 120, 112, 255))


def build_helicopter() -> Image.Image:
    rng = random.Random(9023)
    canvas = Image.new("RGBA", CANVAS, (0, 0, 0, 0))
    scorch(canvas, rng)
    debris(canvas, rng, 6)
    blade(canvas, (6, 16), 13, 3)
    hull = crush(snap_tail(strip_rotor(first_frame("lungmen_helicopter_elite_idle.png"))), 184, 80, rng, 0.12)
    hull = gashes(char(hull, rng), rng, 3)
    place_hull(canvas, hull)
    blade(canvas, (15, 13), 16, 7)
    blade(canvas, (26, 15), 12, -3)
    return canvas


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, image in (("wreck_elite_car", build_car()), ("wreck_elite_helicopter", build_helicopter())):
        assert image.size == CANVAS
        image.save(OUT_DIR / (name + ".png"), "PNG", optimize=True)
        print(name, image.size, image.getbbox())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
