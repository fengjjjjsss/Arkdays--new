"""Pack the battle-mode floor-one hound boss's five left-facing animations."""

import hashlib
import json
from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
NAME = "rabid_hound_promax"
SOURCE = ROOT / "art_source/generated/floor1"
TEXTURE = ROOT / f"resources/texture/floor1/{NAME}.png"
FRAMES = ROOT / f"resources/animation/floor1/{NAME}_frames.tres"
PREVIEW = ROOT.parent / "_artifacts" / NAME
CELL = (320, 256)
ANCHOR = (160, 176)
DENSITY = 4
COLUMNS = 6
ANIMATIONS = (
    ("run", 12, True, (1, 1, 1, 1, 1, 1), (0, 0, 0, 23, 0, 0)),
    ("pounce", 12, False, (2, 1, 1, 2, 1, 2), (0, 0, 4, 25, 0, 0)),
    ("bite", 14, False, (2, 2, 1, 1, 1, 2), (0, 0, 0, 0, 0, 0)),
    ("backhop", 12, False, (2, 1, 1, 2, 1, 2), (0, 0, 17, 23, 0, 0)),
    ("death", 9, False, (1, 1, 1, 1, 2, 4), (0, 0, 0, 0, 0, 0)),
)


def pack(source_path):
    source = Image.open(source_path).convert("RGBA")
    if source.size != (1536, 1024):
        raise ValueError(f"Unexpected source size: {source.size}")
    source.putalpha(source.getchannel("A").point(lambda alpha: 255 if alpha >= 128 else 0))
    width, height = CELL
    atlas = Image.new("RGBA", (width * COLUMNS, height * len(ANIMATIONS)))
    records = []
    for row, (name, _, _, _, lifts) in enumerate(ANIMATIONS):
        for col, lift in enumerate(lifts):
            left = col * source.width // COLUMNS
            top = row * source.height // len(ANIMATIONS)
            right = (col + 1) * source.width // COLUMNS
            bottom = (row + 1) * source.height // len(ANIMATIONS)
            # The extended pounce's nose lands on the nominal column boundary.
            if name == "pounce" and col == 2:
                right -= 4
            if name == "pounce" and col == 3:
                left -= 4
            tile = source.crop((left, top, right, bottom))
            bounds = tile.getchannel("A").getbbox()
            if bounds is None:
                raise ValueError(f"Empty source frame: {name}/{col + 1}")
            if bounds[0] == 0 or bounds[1] == 0 or bounds[2] == tile.width or bounds[3] == tile.height:
                raise ValueError(f"Source frame touches neighboring cell: {name}/{col + 1}")
            sprite = tile.crop(bounds)
            x = ANCHOR[0] - sprite.width // 2
            y = ANCHOR[1] - lift - sprite.height
            if not (0 < x < x + sprite.width < width and 0 < y < y + sprite.height < height):
                raise ValueError(f"Packed frame exceeds cell: {name}/{col + 1}")
            atlas.alpha_composite(sprite, (col * width + x, row * height + y))
            records.append({
                "animation": name,
                "frame": col,
                "source_crop": [left + bounds[0], top + bounds[1], left + bounds[2], top + bounds[3]],
                "cell_offset": [x, y],
            })
    alpha = atlas.getchannel("A")
    atlas = atlas.convert("RGB").quantize(
        colors=96, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE
    ).convert("RGBA")
    atlas.putalpha(alpha)
    return atlas, records


def sprite_frames():
    width, height = CELL
    lines = [
        '[gd_resource type="SpriteFrames" format=3]',
        "",
        f'[ext_resource type="Texture2D" path="res://{TEXTURE.relative_to(ROOT).as_posix()}" id="1"]',
        "",
    ]
    animations = []
    for row, (name, fps, loop, durations, _) in enumerate(ANIMATIONS):
        frames = []
        for col, duration in enumerate(durations):
            frame_id = f"{name}_{col}"
            lines.extend([
                f'[sub_resource type="AtlasTexture" id="{frame_id}"]',
                'atlas = ExtResource("1")',
                f"region = Rect2({col * width}, {row * height}, {width}, {height})",
                "filter_clip = true",
                "",
            ])
            frames.append(f'{{\n"duration": {float(duration)},\n"texture": SubResource("{frame_id}")\n}}')
        entries = ", ".join(frames)
        animations.append(
            f'{{\n"frames": [{entries}],\n"loop": {str(loop).lower()},\n"name": &"{name}",\n"speed": {float(fps)}\n}}'
        )
    lines.extend(["[resource]", "animations = [" + ", ".join(animations) + "]", ""])
    return "\n".join(lines)


def preview(atlas):
    PREVIEW.mkdir(parents=True, exist_ok=True)
    width, height = CELL
    frames = []
    delays = []
    for row, (_, fps, loop, durations, _) in enumerate(ANIMATIONS):
        repeats = 3 if loop else 1
        for _ in range(repeats):
            for col, duration in enumerate(durations):
                sprite = atlas.crop((col * width, row * height, (col + 1) * width, (row + 1) * height))
                sprite = sprite.resize((width // 2, height // 2), Image.Resampling.NEAREST)
                frame = Image.new("RGBA", sprite.size, "#333b45")
                frame.alpha_composite(sprite)
                frames.append(frame.convert("RGB"))
                delays.append(round(1000 * duration / fps))
        delays[-1] += 500
    frames[0].save(PREVIEW / f"{NAME}.gif", save_all=True, append_images=frames[1:], duration=delays, loop=0)


def main():
    source_path = SOURCE / f"{NAME}_imagegen.png"
    atlas, records = pack(source_path)
    atlas.save(TEXTURE)
    FRAMES.write_text(sprite_frames(), encoding="utf-8", newline="\n")
    manifest = {
        "generator": "ImageGen",
        "source": source_path.name,
        "prompt": f"{NAME}_prompt.txt",
        "source_sha256": hashlib.sha256(source_path.read_bytes()).hexdigest(),
        "texture_sha256": hashlib.sha256(TEXTURE.read_bytes()).hexdigest(),
        "cell": CELL,
        "anchor": ANCHOR,
        "density": DENSITY,
        "palette": 96,
        "sampling": "native source pixels; binary alpha threshold 128",
        "facing": "left",
        "frames": records,
    }
    (SOURCE / f"{NAME}_manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n"
    )
    preview(atlas)


if __name__ == "__main__":
    main()
