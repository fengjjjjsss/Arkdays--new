"""Build the reviewed Skullshatterer poses for the squad, boss and finale."""
import hashlib
import json
import os
from pathlib import Path
import subprocess

from PIL import Image

from pack_squad_assets import GEN, ROOT, SRC


CELL, COLUMNS = 384, 6
FOOT = (192, 320)
ATLAS = ROOT / "resources/texture/floor2/reunion_skullshatterer.png"
FRAMES = ROOT / "resources/animation/reunion/reunion_skullshatterer_frames.tres"
TEXTURES = ROOT / "resources/texture/squad"
LAUNCHER_SIZE = (80, 25)
SOURCES = ("side", "five", "poses", "steps", "depth")


def clips():
    animations = {}
    for direction, start in (("right", 0), ("left", 0), ("down", 5), ("up", 10)):
        animations["idle_" + direction] = ([start], 1, False)
        animations["move_" + direction] = (list(range(start + 1, start + 5)), 6, True)
    for direction, start in (("right", 15), ("down", 20)):
        animations["carry_" + direction] = ([start], 1, False)
        animations["walk_" + direction] = (list(range(start + 1, start + 5)), 6, True)
    animations["move"] = animations["move_right"]
    # Preserve both the boss's 0.25s death and the actor's 0.5s knockdown.
    animations["death"] = ([25, 26, 27, 28], 16, False)
    animations["down"] = ([25, 26, 27, 28], 8, False)
    animations["downed"] = ([28], 1, False)
    return animations


def write_frames(animations):
    texture = ATLAS.relative_to(ROOT).as_posix()
    lines = ['[gd_resource type="SpriteFrames" format=3]', '',
             f'[ext_resource type="Texture2D" path="res://{texture}" id="1"]']
    for i in sorted({i for indices, _, _ in animations.values() for i in indices}):
        lines += ['', f'[sub_resource type="AtlasTexture" id="f{i}"]',
                  'atlas = ExtResource("1")',
                  f'region = Rect2({i % COLUMNS * CELL}, {i // COLUMNS * CELL}, {CELL}, {CELL})',
                  'filter_clip = true']
    entries = []
    for name, (indices, speed, loop) in animations.items():
        frames = ', '.join(f'{{"duration": 1.0, "texture": SubResource("f{i}")}}' for i in indices)
        entries.append(f'{{"frames": [{frames}], "loop": {int(loop)}, "name": &"{name}", "speed": {speed}.0}}')
    lines += ['', '[resource]', 'animations = [', ',\n'.join(entries), ']', '']
    FRAMES.write_text('\n'.join(lines), encoding="utf-8", newline="\n")


def pack():
    env = os.environ.copy()
    modules = ROOT.parent / "_artifacts/node-tools/node_modules"
    if modules.is_dir():
        env["NODE_PATH"] = os.pathsep.join(filter(None, (env.get("NODE_PATH"), str(modules))))
    subprocess.run(["node", str(Path(__file__).with_name("pack_skull_atlas.cjs"))],
                   cwd=ROOT, env=env, check=True)
    animations = clips()
    write_frames(animations)
    bounds = []
    with Image.open(ATLAS) as image:
        rgba = image.convert("RGBA")
        for i in sorted({i for ids, _, _ in animations.values() for i in ids}):
            x, y = i % COLUMNS * CELL, i // COLUMNS * CELL
            bounds.append(rgba.crop((x, y, x + CELL, y + CELL)).getbbox())
    return {
        "body_height_px": 288, "cell_px": CELL, "columns": COLUMNS,
        "foot_anchor_px": list(FOOT), "logical_height": 64, "palette_limit": 96,
        "texture_sha256": hashlib.sha256(ATLAS.read_bytes()).hexdigest(),
        "bounds": bounds,
        "actions": {key: {"frames": len(ids), "speed_fps": fps, "loop": loop}
                    for key, (ids, fps, loop) in animations.items()},
        "source": {key: (GEN / f"skull_{key}.png").relative_to(ROOT).as_posix() for key in SOURCES},
    }


if __name__ == "__main__":
    manifest = SRC / "squad_assets.json"
    data = json.loads(manifest.read_text(encoding="utf-8"))
    data["roles"]["skullshatterer"] = pack()
    manifest.write_text(json.dumps(data, indent=2), encoding="utf-8", newline="\n")
