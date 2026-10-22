"""Pack the user's six-frame shield and sword-energy edits for runtime use."""
from pathlib import Path
from PIL import Image
import argparse

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'art_source/generated/floor4'
OUT = ROOT / 'resources/texture/floor4/fx'
ANIM = ROOT / 'resources/animation/floor4'


def clean(frame, palette):
    rgb = frame.convert('RGB').quantize(palette=palette, dither=Image.Dither.NONE).convert('RGBA')
    alpha = frame.getchannel('A').point(lambda value: 255 if value >= 200 else 0)
    rgb.putalpha(alpha)
    # Remove isolated resampling specks, retaining the connected light trails.
    old = rgb.copy()
    for y in range(rgb.height):
        for x in range(rgb.width):
            if not old.getpixel((x, y))[3]:
                rgb.putpixel((x, y), (0, 0, 0, 0))
            elif not any(old.getpixel((a, b))[3] for b in range(max(0, y-1), min(rgb.height, y+2))
                         for a in range(max(0, x-1), min(rgb.width, x+2)) if (a, b) != (x, y)):
                rgb.putpixel((x, y), (0, 0, 0, 0))
    return rgb


def pack(name, cols, rows, cell, content, bands):
    image = Image.open(SOURCE / f'{name}.png').convert('RGBA')
    # Lock one shared palette before resampling any animation frame.
    palette = image.convert('RGB').quantize(colors=32 if name == 'spinning_shield' else 47,
                                          dither=Image.Dither.NONE)
    atlas = Image.new('RGBA', (cell[0] * 6, cell[1]))
    for i in range(6):
        col, row = i % cols, i // cols
        left, right = round(col * image.width / cols), round((col+1) * image.width / cols)
        frame = image.crop((left, bands[row][0], right, bands[row][1]))
        mask = frame.getchannel('A').point(lambda value: 255 if value >= 200 else 0)
        bounds = mask.getbbox()
        if not bounds:
            raise ValueError(f'Empty {name} frame {i}')
        frame = frame.crop(bounds)
        if name == 'spinning_shield':
            scale = min(content[0]/frame.width, content[1]/frame.height)
            size = (round(frame.width*scale), round(frame.height*scale))
        else:
            size = content  # Original average blue silhouette aspect 2.817; x1.25 ~= 3.52.
        frame = clean(frame.resize(size, Image.Resampling.NEAREST), palette)
        atlas.paste(frame, (i*cell[0]+(cell[0]-size[0])//2, (cell[1]-size[1])//2))
    OUT.mkdir(parents=True, exist_ok=True)
    ANIM.mkdir(parents=True, exist_ok=True)
    atlas.save(OUT / f'{name}.png')
    text = ['[gd_resource type="SpriteFrames" load_steps=8 format=3]', '',
            f'[ext_resource type="Texture2D" path="res://resources/texture/floor4/fx/{name}.png" id="1"]', '']
    for i in range(6):
        text.extend([f'[sub_resource type="AtlasTexture" id="Frame_{i}"]',
                     'atlas = ExtResource("1")', f'region = Rect2({i*cell[0]}, 0, {cell[0]}, {cell[1]})', ''])
    text.extend(['[resource]', 'animations = [{', '"frames": [' + ', '.join(
        '{"duration": 1.0, "texture": SubResource("Frame_%d")}' % i for i in range(6)) + '],',
        '"loop": true,', '"name": &"loop",', '"speed": 54.0' if name == 'spinning_shield' else '"speed": 12.0', '}]', ''])
    (ANIM / f'{name}.tres').write_text('\n'.join(text), encoding='utf-8')
    print(name, atlas.size, 'six frames, binary alpha')


if __name__ == '__main__':
    argparse.ArgumentParser(description=__doc__).parse_args()
    pack('spinning_shield', 6, 1, (64, 64), (60, 60), [(120, 560)])
    pack('sword_energy', 3, 2, (160, 64), (152, 43), [(220, 465), (500, 765)])
