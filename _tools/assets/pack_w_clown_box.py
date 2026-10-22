"""Package the generated clown-box strip without regenerating enemy artwork."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
TEXTURES = ROOT / 'resources/texture/floor3'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--source', required=True)
    args = parser.parse_args()
    raw = ROOT / 'art_source/generated/floor3/w_clown_box_imagegen.png'
    shutil.copyfile(args.source, raw)
    source = Image.open(raw).convert('RGBA')
    crops = []
    for index in range(4):
        frame = source.crop((round(index * source.width / 4), 0,
                             round((index + 1) * source.width / 4), source.height))
        alpha = frame.getchannel('A').point(lambda value: 255 if value >= 128 else 0)
        frame.putalpha(alpha)
        bounds = alpha.getbbox()
        assert bounds is not None
        crops.append(frame.crop(bounds))
    cell = 24
    scale = min(22 / max(frame.width for frame in crops), 22 / max(frame.height for frame in crops))
    output = Image.new('RGBA', (cell * 4, cell))
    for index, frame in enumerate(crops):
        size = (max(1, round(frame.width * scale)), max(1, round(frame.height * scale)))
        packed = frame.resize(size, Image.Resampling.NEAREST)
        # All states keep the base of the toy box on the same pixel row.
        output.alpha_composite(packed, (index * cell + (cell - packed.width) // 2, cell - 1 - packed.height))
    discrete = output.convert('RGB').quantize(colors=12, dither=Image.Dither.NONE).convert('RGB')
    discrete.putalpha(output.getchannel('A'))
    discrete.putdata([pixel if pixel[3] else (0, 0, 0, 0) for pixel in discrete.get_flattened_data()])
    destination = TEXTURES / 'w_bomb.png'
    discrete.save(destination)
    preview = Image.new('RGBA', (544, 184), (63, 66, 68, 255))
    preview.alpha_composite(discrete.resize((512, 128), Image.Resampling.NEAREST), (16, 32))
    ImageDraw.Draw(preview).text((16, 12), 'W / Jack-in-the-box / closed - winding - opening - burst', fill=(240, 243, 244))
    report_dir = ROOT.parent / '_artifacts' / 'w_clown_box'
    report_dir.mkdir(parents=True, exist_ok=True)
    preview.save(report_dir / 'preview.png')
    manifest_path = ROOT / 'docs/chapter3_asset_manifest.json'
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    manifest['assets']['w_clown_box'] = {
        'output': str(destination.relative_to(ROOT)).replace('\\', '/'),
        'sha256': sha(destination), 'generated_source': str(raw.relative_to(ROOT)).replace('\\', '/'),
        'generated_sha256': sha(raw), 'sheet_px': [96, 24], 'frame_px': [24, 24],
        'tool': 'image_gen.imagegen', 'alpha_values': [0, 255], 'palette_limit': 12,
        'frames': ['closed', 'winding', 'opening', 'clown_burst'],
        'prompt_summary': 'Transparent four-cell strip, red charcoal jack-in-the-box, white clown emblem/head, winding crank, progressive opening, crisp tiny pixel style; no orange explosion.',
        'source_kind': 'Original generated W equipment sprite; not extracted original game artwork',
    }
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print('W_CLOWN_BOX_PACKED', destination, discrete.size)

if __name__ == '__main__':
    main()
