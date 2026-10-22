"""Pack C033-C043 transparent cutouts into the runtime icon atlas.

The supplied reference sheet and ImageGen alpha cutout have separate source roles.
Only deterministic asset preparation happens here: crop, binary alpha, nearest
sampling, palette reduction and a padded 64px atlas. Gameplay config is separate.
"""
from pathlib import Path
import argparse
import json
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/collectibles/collectible_expansion_cutout.png"
DEST = ROOT / "resources/texture/collectibles"
SIZE = 64
PADDING = 4
COLORS = 32
# Calibrated object-only rectangles on the 1536x1024 transparent source.
CROPS = {
    "c033": (12, 160, 282, 447),
    "c034": (325, 150, 590, 449),
    "c035": (619, 175, 903, 451),
    "c036": (922, 145, 1234, 457),
    "c037": (1253, 128, 1524, 451),
    "c038": (14, 611, 263, 846),
    "c039": (274, 618, 505, 843),
    "c040": (508, 589, 767, 854),
    "c041": (771, 592, 1026, 853),
    "c042": (1031, 583, 1286, 851),
    "c043": (1289, 604, 1526, 856),
}


def prepare(source, rect):
    """Lock source-derived palette before producing each 64px icon."""
    image = source.crop(rect).convert("RGBA")
    alpha = image.getchannel("A").point(lambda a: 255 if a >= 128 else 0)
    image.putalpha(alpha)
    box = alpha.getbbox()
    if box is None:
        raise ValueError("Empty icon rectangle: %r" % (rect,))
    image = image.crop(box)
    # Derive the locked palette from opaque source pixels, excluding transparent RGB.
    pixels = [image.getpixel((x, y))[:3] for y in range(image.height)
              for x in range(image.width) if image.getpixel((x, y))[3] == 255]
    swatch = Image.new("RGB", (len(pixels), 1))
    swatch.putdata(pixels)
    palette = swatch.quantize(colors=COLORS, method=Image.Quantize.MEDIANCUT)
    factor = (SIZE - 2 * PADDING) / max(image.size)
    dimensions = tuple(max(1, round(n * factor)) for n in image.size)
    image = image.resize(dimensions, Image.Resampling.NEAREST)
    alpha = image.getchannel("A")
    colored = image.convert("RGB").quantize(palette=palette, dither=Image.Dither.NONE).convert("RGBA")
    colored.putalpha(alpha)
    # Remove single isolated resampling artifacts, preserving all connected detail.
    original = colored.copy()
    for y in range(colored.height):
        for x in range(colored.width):
            if original.getpixel((x, y))[3] == 0:
                colored.putpixel((x, y), (0, 0, 0, 0))
                continue
            neighbors = any(
                0 <= x + dx < colored.width and 0 <= y + dy < colored.height
                and original.getpixel((x + dx, y + dy))[3] == 255
                for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dx or dy
            )
            if not neighbors:
                colored.putpixel((x, y), (0, 0, 0, 0))
    icon = Image.new("RGBA", (SIZE, SIZE))
    icon.alpha_composite(colored, ((SIZE - colored.width) // 2, (SIZE - colored.height) // 2))
    return icon


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview-dir", type=Path, help="Optional previews outside the project")
    args = parser.parse_args()
    if args.preview_dir and args.preview_dir.resolve().is_relative_to(ROOT):
        parser.error("Preview directory must be outside the project")
    source = Image.open(SOURCE).convert("RGBA")
    if source.size != (1536, 1024):
        raise ValueError("Expected a calibrated 1536x1024 cutout sheet")
    atlas = Image.new("RGBA", (SIZE * 6, SIZE * 2))
    DEST.mkdir(parents=True, exist_ok=True)
    if args.preview_dir:
        args.preview_dir.mkdir(parents=True, exist_ok=True)
    stats = {}
    for index, (name, rect) in enumerate(CROPS.items()):
        icon = prepare(source, rect)
        x, y = index % 6 * SIZE, index // 6 * SIZE
        atlas.alpha_composite(icon, (x, y))
        opaque = [icon.getpixel((x, y)) for y in range(SIZE)
                  for x in range(SIZE) if icon.getpixel((x, y))[3]]
        stats[name] = {"opaque_pixels": len(opaque), "colors": len(set(opaque)), "region": [x, y, SIZE, SIZE]}
        (DEST / (name + ".tres")).write_text(
            '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n'
            '[ext_resource type="Texture2D" path="res://resources/texture/collectibles/collectible_expansion_icons.png" id="1"]\n\n'
            '[resource]\natlas = ExtResource("1")\nregion = Rect2(%d, %d, 64, 64)\nfilter_clip = true\n' % (x, y),
            encoding="utf-8",
        )
        if args.preview_dir:
            icon.save(args.preview_dir / (name + ".png"))
    atlas.save(DEST / "collectible_expansion_icons.png", optimize=True)
    if args.preview_dir:
        preview = Image.new("RGBA", atlas.size, (35, 39, 45, 255))
        preview.alpha_composite(atlas)
        preview.resize((atlas.width * 4, atlas.height * 4), Image.Resampling.NEAREST).save(args.preview_dir / "icons_preview.png")
        (args.preview_dir / "packing_report.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
