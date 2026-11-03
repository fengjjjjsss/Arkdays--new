"""Pack the Arts Master A2 reference-derived source into world-sized pixel frames."""
from pathlib import Path
import argparse
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'art_source/generated/floor4/enemies/arts_master.png'
TEXTURE = ROOT / 'resources/texture/floor4/enemies/arts_master.png'
FRAMES = ROOT / 'resources/animation/floor4/arts_master_frames.tres'
DENSITY = 4 ## texels per world px, matching the sharpest enemy sheets (drawn at visual_scale 0.25).
CELL = 64 * DENSITY
BODY = 30 * DENSITY ## source cell drawn 30 world px wide (was 40; the A2 read too large beside its escorts).
FOOT = 50 * DENSITY ## cell row where the source cell's bottom edge lands, unchanged from the 40px pack.


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--preview-dir', type=Path, default=Path('D:/myproject/_artifacts/arts_master'))
    args = parser.parse_args()
    source = Image.open(SOURCE).convert('RGBA')
    atlas = Image.new('RGBA', (CELL * 4, CELL * 3))
    # Fixed grid and shared transform keep the living body scale stable across frames.
    for index in range(12):
        col, row = index % 4, index // 4
        box = (round(col * source.width / 4), round(row * source.height / 3),
               round((col + 1) * source.width / 4), round((row + 1) * source.height / 3))
        # Box filtering keeps the fine source detail; binary alpha keeps hard pixel edges.
        cell = source.crop(box).resize((BODY, BODY), Image.Resampling.BOX)
        alpha = cell.getchannel('A').point(lambda value: 255 if value >= 128 else 0)
        cell.putalpha(alpha)
        atlas.paste(cell, (col * CELL + (CELL - BODY) // 2, row * CELL + FOOT - BODY))
    alpha = atlas.getchannel('A')
    palette = atlas.convert('RGB').quantize(colors=96, method=Image.Quantize.MEDIANCUT).convert('RGBA')
    palette.putalpha(alpha)
    TEXTURE.parent.mkdir(parents=True, exist_ok=True)
    palette.save(TEXTURE)
    lines = ['[gd_resource type="SpriteFrames" format=3]', '',
             '[ext_resource type="Texture2D" path="res://resources/texture/floor4/enemies/arts_master.png" id="1"]', '']
    for index in range(12):
        lines += [f'[sub_resource type="AtlasTexture" id="f{index}"]', 'atlas = ExtResource("1")',
                  f'region = Rect2({index % 4 * CELL}, {index // 4 * CELL}, {CELL}, {CELL})', '']
    animations = []
    for name, start, loop, speed in [('move', 0, True, 7.0), ('attack', 4, False, 7.0), ('death', 8, False, 8.0)]:
        textures = ', '.join('{"duration": 1.0, "texture": SubResource("f%d")}' % n for n in range(start, start + 4))
        animations.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %s}' % (textures, str(loop).lower(), name, speed))
    lines += ['[resource]', 'animations = [' + ',\n'.join(animations) + ']', '']
    FRAMES.write_text('\n'.join(lines), encoding='utf-8', newline='\n')
    args.preview_dir.mkdir(parents=True, exist_ok=True)
    background = Image.new('RGBA', atlas.size, '#243341')
    background.alpha_composite(palette)
    background.save(args.preview_dir / 'contact_sheet.png')
    print(f'Packed 12 frames, {CELL}px cells, 96 colors, binary alpha: {TEXTURE}')


if __name__ == '__main__':
    main()
