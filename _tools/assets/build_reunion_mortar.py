"""Derive support mortar sprites from the existing 32px Reunion soldier.

The hood, mask, orange straps, body and walk/death poses reuse the shipped
soldier. Only the knife/weapon-side arm is replaced with a pixel mortar.
Attack poses are authored derivatives, not independent source animation.
128px cells at runtime scale .25 retain the soldier's 32px body and foot anchor.
Previews and source/output hashes are written outside the project tree.
"""
from pathlib import Path
import argparse
import hashlib
import json
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "resources/texture/floor2/reunion_soldier.png"
TEXTURE = ROOT / "resources/texture/floor2/reunion_mortar.png"
ANIMATION = ROOT / "resources/animation/reunion/support_reunion_mortar_frames.tres"
OUTLINE = (25, 25, 29, 255)
DARK = (49, 49, 54, 255)
METAL = (91, 91, 97, 255)
LIGHT = (145, 145, 149, 255)
ORANGE = (229, 158, 22, 255)


def body(source, index):
    """Keep the original body and foot placement; remove its projecting knife."""
    frame = source.crop((index * 32, 0, (index + 1) * 32, 32))
    if index < 3:
        ImageDraw.Draw(frame).rectangle((20, 19, 31, 31), fill=(0, 0, 0, 0))
    else:
        ImageDraw.Draw(frame).rectangle((23, 23, 31, 31), fill=(0, 0, 0, 0))
    return frame


def weapon(frame, deployed=False, recoil=False):
    """Draw a short angled tube with an open dark muzzle and a shoulder strap."""
    draw = ImageDraw.Draw(frame)
    dy = 1 if recoil else 0
    if deployed:
        draw.line((24, 22, 28, 28), fill=OUTLINE, width=2)
        draw.line((23, 23, 20, 28), fill=OUTLINE, width=2)
        draw.line((25, 25, 27, 28), fill=METAL, width=1)
        draw.rectangle((19, 28, 29, 28), fill=DARK)
    draw.line((17, 20, 22, 25), fill=ORANGE, width=1)
    draw.polygon([(19, 25 + dy), (23, 27 + dy), (29, 15 + dy),
                  (25, 13 + dy)], fill=OUTLINE)
    draw.polygon([(21, 24 + dy), (23, 25 + dy), (27, 16 + dy),
                  (25, 15 + dy)], fill=METAL)
    draw.line((22, 23 + dy, 26, 15 + dy), fill=LIGHT)
    draw.line((25, 14 + dy, 28, 15 + dy), fill=LIGHT, width=1)
    draw.line((25, 15 + dy, 27, 16 + dy), fill=OUTLINE, width=1)
    # Dark glove visibly wraps over the front of the tube.
    draw.line((17, 22, 21, 23 + dy), fill=OUTLINE, width=3)
    draw.line((18, 22, 21, 22 + dy), fill=METAL, width=1)
    return frame


def build(preview):
    """Build deterministic move, load/fire and fallen poses and inspectable previews."""
    source = Image.open(SOURCE).convert("RGBA")
    # Existing tiny sheet has soft alpha; this derivative uses binary transparency.
    source.putalpha(source.getchannel("A").point(lambda value: 255 if value >= 128 else 0))
    source = source.quantize(colors=32, method=Image.Quantize.FASTOCTREE).convert("RGBA")
    frames = [weapon(body(source, index)) for index in (0, 1, 2)]
    load = weapon(body(source, 0), deployed=True)
    draw = ImageDraw.Draw(load)
    draw.line((17, 21, 20, 16), fill=OUTLINE, width=3)
    draw.line((20, 15, 23, 12), fill=LIGHT, width=2)
    draw.point((23, 12), fill=ORANGE)
    frames.extend([load, weapon(body(source, 0), deployed=True),
                   weapon(body(source, 0), deployed=True, recoil=True)])
    # The release frame visibly fires; smoke is left to runtime shell effects.
    flash = ImageDraw.Draw(frames[-1])
    flash.polygon([(26, 14), (27, 10), (28, 12), (30, 10),
                   (29, 14), (30, 15), (27, 16)], fill=ORANGE)
    flash.line((27, 14, 28, 12), fill=(255, 232, 156, 255), width=1)
    fallen = body(source, 3)
    draw = ImageDraw.Draw(fallen)
    draw.rectangle((20, 27, 29, 30), fill=OUTLINE)
    draw.rectangle((21, 27, 27, 28), fill=METAL)
    draw.line((21, 27, 27, 27), fill=LIGHT)
    frames.append(fallen)
    sheet = Image.new("RGBA", (128 * len(frames), 128))
    for index, frame in enumerate(frames):
        sheet.paste(frame.resize((128, 128), Image.Resampling.NEAREST), (128 * index, 0))
    sheet.save(TEXTURE, optimize=True)
    lines = ['[gd_resource type="SpriteFrames" format=3]', '',
             '[ext_resource type="Texture2D" path="res://resources/texture/floor2/reunion_mortar.png" id="1"]']
    for index in range(len(frames)):
        lines += ['', f'[sub_resource type="AtlasTexture" id="f{index}"]',
                  'atlas = ExtResource("1")', f'region = Rect2({128 * index}, 0, 128, 128)']
    actions = [("move", [0, 1, 2, 1], True, 7.0), ("idle", [0], True, 4.0),
               ("attack", [3, 4, 5], False, 7.0), ("death", [6], False, 4.0)]
    entries = []
    for name, sequence, loop, speed in actions:
        parts = ', '.join('{"duration": 1.0, "texture": SubResource("f%d")}' % index for index in sequence)
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %.1f}' %
                       (parts, str(loop).lower(), name, speed))
    lines += ['', '[resource]', 'animations = [', ',\n'.join(entries), ']', '']
    ANIMATION.write_text('\n'.join(lines), encoding="utf-8")
    preview.mkdir(parents=True, exist_ok=True)
    board = Image.new("RGB", (128 * len(frames), 300), "#20252e")
    draw = ImageDraw.Draw(board)
    for index, frame in enumerate(frames):
        up = frame.resize((128, 128), Image.Resampling.NEAREST)
        board.paste(up, (128 * index, 12), up)
        draw.rectangle((128 * index, 160, 128 * (index + 1), 299), fill="#c7c3b8")
        board.paste(up, (128 * index, 166), up)
    board.save(preview / "reunion_mortar_contact.png")
    animated = []
    for index in [0, 1, 2, 1] * 2 + [3, 4, 5, 0] * 2 + [6] * 3:
        canvas = Image.new("RGB", (256, 192), "#303740")
        draw = ImageDraw.Draw(canvas)
        draw.line((0, 148, 256, 148), fill="#6a7380")
        up = frames[index].resize((160, 160), Image.Resampling.NEAREST)
        canvas.paste(up, (48, 3), up)
        animated.append(canvas)
    animated[0].save(preview / "reunion_mortar_motion.gif", save_all=True,
                     append_images=animated[1:], duration=143, loop=0, disposal=2)
    assert set(sheet.getchannel("A").get_flattened_data()) <= {0, 255}
    assert all(frame.getbbox() is not None for frame in frames)
    report = {"source": str(SOURCE.relative_to(ROOT)),
              "source_sha256": hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
              "output_sha256": hashlib.sha256(TEXTURE.read_bytes()).hexdigest(),
              "frame_px": [128, 128], "logical_frame_px": [32, 32],
              "standing_foot_y": 116, "visual_scale": 0.25,
              "actions": {name: len(sequence) for name, sequence, _, _ in actions},
              "note": "Reuse soldier walk and death; hand-authored mortar and derived load/fire poses."}
    (preview / "reunion_mortar_manifest.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", type=Path,
                        default=Path("D:/myproject/_artifacts/chapter5-finale-fixes"))
    build(parser.parse_args().preview)
