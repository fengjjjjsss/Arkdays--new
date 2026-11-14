"""Pack the user-made Sarkaz Sentinel sheets (4x4, 96x88 cells) and banner strip; never redraws art.

Copies the three sources from art_source/generated/floor3/ into resources/texture/floor3/ after
validating cell size, hard alpha and non-empty cells, then writes the SpriteFrames resources.
Run: python _tools/assets/pack_sentinel_assets.py
"""
from pathlib import Path
import shutil
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/floor3"
TEX = ROOT / "resources/texture/floor3"
ANIM = ROOT / "resources/animation/sarkaz"
CELL = (96, 88)

# name -> (source file, output texture, frames resource, columns, rows, empty cells, animations)
# animations: name -> (frame indices, speed, loop)
SHEETS = {
    "sentinel": ("sarkaz_sentinel_actions.png", "sarkaz_sentinel.png", "enemy_sarkaz_sentinel_frames.tres", 4, 4, {15}, {
        "move": ([0, 1], 4.0, True),
        "move_front": ([0, 1], 4.0, True),
        "move_left": ([2, 3], 4.0, True),
        "idle": ([4, 5, 6, 7], 5.0, True),
        "pulse": ([8, 9, 10, 11], 8.0, False),
        "death": ([12, 13, 14], 4.0, False),
    }),
    "last_sentinel": ("sarkaz_last_sentinel_actions.png", "sarkaz_last_sentinel.png", "enemy_sarkaz_last_sentinel_frames.tres", 4, 4, {15}, {
        "move": ([0, 1], 4.0, True),
        "move_front": ([0, 1], 4.0, True),
        "move_left": ([2, 3], 4.0, True),
        "idle": ([4, 5, 6, 7], 5.0, True),
        "pulse": ([8, 9], 5.0, False),
        "death": ([10, 11, 12, 13, 14], 4.0, False),
        "kneel": ([14], 1.0, True),
    }),
    "banner": ("sarkaz_sentinel_banner.png", "sarkaz_sentinel_banner.png", "sarkaz_sentinel_banner_frames.tres", 4, 1, set(), {
        "wave": ([0, 1, 2, 3], 6.0, True),
    }),
}


def validate(image: Image.Image, columns: int, rows: int, empty: set) -> None:
    """Exact grid size, hard alpha, every authored cell non-empty."""
    if image.size != (CELL[0] * columns, CELL[1] * rows):
        raise ValueError(f"unexpected sheet size {image.size}")
    alpha = image.getchannel("A")
    values = set(alpha.get_flattened_data())
    if not values <= {0, 255}:
        raise ValueError("soft alpha found; source must be hard-edged pixel art")
    for index in range(columns * rows):
        box = ((index % columns) * CELL[0], (index // columns) * CELL[1], (index % columns + 1) * CELL[0], (index // columns + 1) * CELL[1])
        filled = alpha.crop(box).getbbox() is not None
        if filled == (index in empty):
            raise ValueError(f"cell {index} expected {'empty' if index in empty else 'filled'}")


def frames_resource(texture_name: str, columns: int, animations: dict) -> str:
    """Godot SpriteFrames text resource with one AtlasTexture per used cell."""
    used = sorted({i for frames, _speed, _loop in animations.values() for i in frames})
    lines = ['[gd_resource type="SpriteFrames" load_steps=%d format=3]' % (len(used) + 2), "",
             '[ext_resource type="Texture2D" path="res://resources/texture/floor3/%s" id="1"]' % texture_name, ""]
    for i in used:
        x, y = (i % columns) * CELL[0], (i // columns) * CELL[1]
        lines += ['[sub_resource type="AtlasTexture" id="f%d"]' % i, 'atlas = ExtResource("1")',
                  "region = Rect2(%d, %d, %d, %d)" % (x, y, CELL[0], CELL[1]), ""]
    blocks = []
    for name in sorted(animations):
        frames, speed, loop = animations[name]
        entries = ", ".join('{\n"duration": 1.0,\n"texture": SubResource("f%d")\n}' % i for i in frames)
        blocks.append('{\n"frames": [%s],\n"loop": %s,\n"name": &"%s",\n"speed": %.1f\n}' % (entries, "true" if loop else "false", name, speed))
    lines += ["[resource]", "animations = [%s]" % ", ".join(blocks), ""]
    return "\n".join(lines)


def main() -> None:
    TEX.mkdir(parents=True, exist_ok=True)
    for key, (source, output, resource, columns, rows, empty, animations) in SHEETS.items():
        image = Image.open(SOURCE / source).convert("RGBA")
        validate(image, columns, rows, empty)
        shutil.copyfile(SOURCE / source, TEX / output)
        (ANIM / resource).write_text(frames_resource(output, columns, animations), encoding="utf-8", newline="\n")
        print(f"{key}: {output} {image.size} -> {resource}")


if __name__ == "__main__":
    main()
