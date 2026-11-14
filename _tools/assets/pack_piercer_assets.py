"""Pack the user-made "Champion" Piercer sheets; never redraws art.

Copies art_source/generated/floor3/sarkaz_piercer_actions.png (4x4, 96x88 cells; walk row is side-only by design)
and sarkaz_piercer_fx.png (4x2, 64x64 cells: air current loop drawn pointing up, impact sparks pointing right)
into resources/texture/floor3/ after validating cell size, hard alpha and non-empty cells, then writes SpriteFrames.
Run: python _tools/assets/pack_piercer_assets.py
"""
from pathlib import Path
import shutil
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/floor3"
TEX = ROOT / "resources/texture/floor3"
ANIM = ROOT / "resources/animation/sarkaz"

# name -> (source, output texture, frames resource, cell, columns, rows, empty cells, animations)
# animations: name -> (frame indices, speed, loop)
SHEETS = {
    "piercer": ("sarkaz_piercer_actions.png", "sarkaz_piercer.png", "enemy_sarkaz_piercer_frames.tres", (96, 88), 4, 4, {15}, {
        "move": ([0, 1, 2, 3], 8.0, True),
        "idle": ([4, 5], 3.0, True),
        "windup": ([6, 7], 6.0, False),
        "charge": ([8, 9, 10, 11], 12.0, True),
        "impact": ([12], 1.0, False),
        "stun": ([13], 1.0, True),
        "death": ([14], 1.0, False),
    }),
    "fx": ("sarkaz_piercer_fx.png", "sarkaz_piercer_fx.png", "sarkaz_piercer_fx_frames.tres", (64, 64), 4, 2, set(), {
        "air": ([0, 1, 2, 3], 8.0, True),
        "sparks": ([4, 5, 6, 7], 16.0, False),
    }),
}


def validate(image: Image.Image, cell: tuple, columns: int, rows: int, empty: set) -> None:
    """Exact grid size, hard alpha, every authored cell non-empty."""
    if image.size != (cell[0] * columns, cell[1] * rows):
        raise ValueError(f"unexpected sheet size {image.size}")
    alpha = image.getchannel("A")
    if not set(alpha.get_flattened_data()) <= {0, 255}:
        raise ValueError("soft alpha found; source must be hard-edged pixel art")
    for index in range(columns * rows):
        box = ((index % columns) * cell[0], (index // columns) * cell[1], (index % columns + 1) * cell[0], (index // columns + 1) * cell[1])
        filled = alpha.crop(box).getbbox() is not None
        if filled == (index in empty):
            raise ValueError(f"cell {index} expected {'empty' if index in empty else 'filled'}")


def frames_resource(texture_name: str, cell: tuple, columns: int, animations: dict) -> str:
    """Godot SpriteFrames text resource with one AtlasTexture per used cell."""
    used = sorted({i for frames, _speed, _loop in animations.values() for i in frames})
    lines = ['[gd_resource type="SpriteFrames" load_steps=%d format=3]' % (len(used) + 2), "",
             '[ext_resource type="Texture2D" path="res://resources/texture/floor3/%s" id="1"]' % texture_name, ""]
    for i in used:
        x, y = (i % columns) * cell[0], (i // columns) * cell[1]
        lines += ['[sub_resource type="AtlasTexture" id="f%d"]' % i, 'atlas = ExtResource("1")',
                  "region = Rect2(%d, %d, %d, %d)" % (x, y, cell[0], cell[1]), ""]
    blocks = []
    for name in sorted(animations):
        frames, speed, loop = animations[name]
        entries = ", ".join('{\n"duration": 1.0,\n"texture": SubResource("f%d")\n}' % i for i in frames)
        blocks.append('{\n"frames": [%s],\n"loop": %s,\n"name": &"%s",\n"speed": %.1f\n}' % (entries, "true" if loop else "false", name, speed))
    lines += ["[resource]", "animations = [%s]" % ", ".join(blocks), ""]
    return "\n".join(lines)


def main() -> None:
    TEX.mkdir(parents=True, exist_ok=True)
    for key, (source, output, resource, cell, columns, rows, empty, animations) in SHEETS.items():
        image = Image.open(SOURCE / source).convert("RGBA")
        validate(image, cell, columns, rows, empty)
        shutil.copyfile(SOURCE / source, TEX / output)
        (ANIM / resource).write_text(frames_resource(output, cell, columns, animations), encoding="utf-8", newline="\n")
        print(f"{key}: {output} {image.size} -> {resource}")


if __name__ == "__main__":
    main()
