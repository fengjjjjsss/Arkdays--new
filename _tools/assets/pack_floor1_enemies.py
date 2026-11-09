"""Pack source-drawn first-floor enemies; preserve world size and legacy atlases."""
from pathlib import Path
import hashlib
import json
import re

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/floor1"
TEXTURE = ROOT / "resources/texture/floor1"
ANIMATION = ROOT / "resources/animation/floor1"
PREVIEW = ROOT.parent / "_artifacts/floor1_enemies"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def pack(name, rows, cell, targets, baseline):
    """Crop equal source cells, align feet, and sample genuine source detail."""
    source_path = SOURCE / (name + ".png")
    source = Image.open(source_path).convert("RGBA")
    source.putalpha(source.getchannel("A").point(lambda a: 255 if a >= 128 else 0))
    atlas = Image.new("RGBA", (cell * 3, cell * rows))
    records = []
    for row in range(rows):
        crops = []
        boxes = []
        for col in range(3):
            region = (round(col * source.width / 3), round(row * source.height / rows),
                      round((col + 1) * source.width / 3), round((row + 1) * source.height / rows))
            tile = source.crop(region)
            bounds = tile.getchannel("A").getbbox()
            if bounds is None:
                raise ValueError(f"Empty source: {name} {row}/{col}")
            crops.append(tile.crop(bounds))
            boxes.append([region[0] + bounds[0], region[1] + bounds[1],
                          region[0] + bounds[2], region[1] + bounds[3]])
        width, height = targets[row]
        scale = min(width / max(c.width for c in crops), height / max(c.height for c in crops))
        for col, crop in enumerate(crops):
            sprite = crop.resize((max(1, round(crop.width * scale)), max(1, round(crop.height * scale))), Image.Resampling.NEAREST)
            x, y = (cell - sprite.width) // 2, baseline - sprite.height
            assert x > 0 and y > 0 and x + sprite.width < cell and baseline < cell
            atlas.alpha_composite(sprite, (col * cell + x, row * cell + y))
            records.append({"row": row, "column": col, "source_crop": boxes[col],
                            "bounds": [x, y, x + sprite.width, baseline], "scale": scale})
    alpha = atlas.getchannel("A")
    atlas = atlas.convert("RGB").quantize(colors=96, method=Image.Quantize.MEDIANCUT,
                                          dither=Image.Dither.NONE).convert("RGBA")
    atlas.putalpha(alpha)
    atlas.save(TEXTURE / (name + ".png"))
    return {"source": str(source_path.relative_to(ROOT)).replace("\\", "/"),
            "source_sha256": digest(source_path), "output_sha256": digest(TEXTURE / (name + ".png")),
            "cell": cell, "baseline": baseline, "frames": records}


def animations():
    """Create separate resources so later floors retain their existing art."""
    for name in ("basic", "fast", "shelled", "bomber", "ranged", "boss"):
        old = ROOT / f"resources/animation/enemy/enemy_{name}_frames.tres"
        content = re.sub(r' uid="[^"]+"', '', old.read_text(encoding="utf-8"))
        target = "pompeii" if name == "boss" else "ranged" if name == "ranged" else "slug"
        content = content.replace("resources/texture/slug_ranged.png", f"resources/texture/floor1/{target}.png")
        content = content.replace("resources/texture/slug.png", f"resources/texture/floor1/{target}.png")
        content = content.replace("resources/texture/explosion_fx.png", "resources/texture/floor1/explosion_fx.png")

        def region(match):
            x, y, w, h = map(int, match.groups())
            if name == "boss":
                x, y, w, h = x * 8, (256 if y == 160 else 0), 256, 256
            else:
                x, y, w, h = x * 4, y * 4, w * 4, h * 4
            return f"region = Rect2({x}, {y}, {w}, {h})"

        content = re.sub(r'region = Rect2\((\d+), (\d+), (\d+), (\d+)\)', region, content)
        (ANIMATION / old.name).write_text(content, encoding="utf-8", newline="\n")
    # Existing explosion animation is retained, only density changes to compensate
    # for the new body sprite scale. It is not represented as newly drawn art.
    effect = Image.open(ROOT / "resources/texture/explosion_fx.png")
    effect.resize((effect.width * 4, effect.height * 4), Image.Resampling.NEAREST).save(TEXTURE / "explosion_fx.png")


def preview():
    """Show packed frames on light/dark backgrounds plus a three-frame loop."""
    choices = [("slug", 1, 128), ("slug", 2, 128), ("slug", 3, 128),
               ("slug", 0, 128), ("ranged", 0, 128), ("pompeii", 0, 256)]
    row_height = 224
    page_height = row_height * 2
    board = Image.new("RGB", (960, page_height * 2), "#ddd7c7")
    draw = ImageDraw.Draw(board)
    loop = []
    for frame in range(3):
        page = Image.new("RGB", (960, page_height), "#29313b")
        for index, (name, row, cell) in enumerate(choices):
            atlas = Image.open(TEXTURE / f"{name}.png")
            sprite = atlas.crop((frame * cell, row * cell, (frame + 1) * cell, (row + 1) * cell))
            bounds = sprite.getbbox()
            sprite = sprite.crop(bounds).resize((bounds[2] - bounds[0], bounds[3] - bounds[1]), Image.Resampling.NEAREST)
            # Common display zoom of two, except the already larger Boss.
            sprite = sprite.resize((sprite.width * 2, sprite.height * 2), Image.Resampling.NEAREST)
            x = (index % 3) * 320 + (320 - sprite.width) // 2
            y = (index // 3 + 1) * row_height - 12 - sprite.height
            page.paste(sprite, (x, y), sprite)
        loop.append(page)
    for row, color in enumerate(("#ddd7c7", "#29313b")):
        draw.rectangle((0, row * page_height, 960, (row + 1) * page_height), fill=color)
        for index, (name, source_row, cell) in enumerate(choices):
            atlas = Image.open(TEXTURE / f"{name}.png")
            sprite = atlas.crop((0, source_row * cell, cell, (source_row + 1) * cell))
            sprite = sprite.crop(sprite.getbbox())
            sprite = sprite.resize((sprite.width * 2, sprite.height * 2), Image.Resampling.NEAREST)
            x = (index % 3) * 320 + (320 - sprite.width) // 2
            y = row * page_height + (index // 3 + 1) * row_height - 12 - sprite.height
            board.paste(sprite, (x, y), sprite)
    board.save(PREVIEW / "enemy_preview.png")
    loop[0].save(PREVIEW / "enemy_motion.gif", save_all=True, append_images=loop[1:], duration=200, loop=0)


def connect():
    """Retarget only the first-floor configs, preserving resource identities."""
    names = ("basic", "fast", "shelled", "bomber", "ranged", "boss", "reward", "bomber_elite")
    paths = [ROOT / f"resources/enemies/common/enemy_{name}.tres" for name in names]
    paths.append(ROOT / "resources/enemies/common/enemy_ranged.tscn")
    for path in paths:
        content = path.read_text(encoding="utf-8")
        lines = []
        for line in content.splitlines():
            if 'type="SpriteFrames"' in line and 'resources/animation/enemy/' in line:
                line = re.sub(r' uid="[^"]+"', '', line)
                line = line.replace('resources/animation/enemy/', 'resources/animation/floor1/')
            lines.append(line)
        path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")


def main():
    for folder in (TEXTURE, ANIMATION, PREVIEW):
        folder.mkdir(parents=True, exist_ok=True)
    records = {
        "slug": pack("slug", 6, 128, [(68, 52), (68, 52), (56, 40), (100, 60), (72, 60), (68, 36)], 88),
        "ranged": pack("ranged", 2, 128, [(92, 84), (92, 84)], 88),
        "pompeii": pack("pompeii", 2, 256, [(136, 104), (136, 104)], 176),
    }
    animations()
    connect()
    preview()
    (SOURCE / "pack_manifest.json").write_text(json.dumps({"density": 4, "palette": 96,
        "sampling": "nearest; alpha threshold 128; shared row scale; centered foot baseline",
        "provenance": "ImageGen redrawn movement/death poses; original explosion upsampled for density only",
        "assets": records}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("Packed floor-one atlases and animations; previews:", PREVIEW)


if __name__ == "__main__":
    main()
