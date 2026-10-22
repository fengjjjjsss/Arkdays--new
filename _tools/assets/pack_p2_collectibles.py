"""Prepare seven P2 ImageGen collectibles using the established 64px pipeline.

The source manifest records the full prompts and original files. This packer
does not alter gameplay configuration or any existing collectible atlas.
"""
from pathlib import Path
import argparse
import hashlib
import json
from PIL import Image
from pack_collectible_expansion import prepare

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / "art_source/generated/collectibles"
DEST = ROOT / "resources/texture/collectibles"
MANIFEST = SOURCES / "p2_collectible_generation.json"
ATLAS_NAME = "p2_collectible_icons.png"


def main():
    """Build a four-column atlas, resource regions and optional external preview."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview-dir", type=Path)
    args = parser.parse_args()
    if args.preview_dir and args.preview_dir.resolve().is_relative_to(ROOT):
        parser.error("Preview directory must be outside the project")
    assets = json.loads(MANIFEST.read_text(encoding="utf-8"))["assets"]
    if [asset["resource"] for asset in assets] != ["c%03d" % n for n in range(48, 55)]:
        raise ValueError("Expected seven ordered C048-C054 assets")
    atlas = Image.new("RGBA", (256, 128))
    stats = {}
    DEST.mkdir(parents=True, exist_ok=True)
    for index, asset in enumerate(assets):
        source_path = SOURCES / asset["source"]
        with Image.open(source_path) as original:
            if original.mode != "RGBA":
                raise ValueError("Expected RGBA original: " + str(source_path))
            source = original.copy()
        if source.getchannel("A").getextrema() != (0, 255):
            raise ValueError("Expected real transparent padding: " + str(source_path))
        icon = prepare(source, (0, 0, source.width, source.height))
        region = (index % 4 * 64, index // 4 * 64, 64, 64)
        alpha_values = sorted(set(icon.getchannel("A").get_flattened_data()))
        pixels = [p for p in icon.get_flattened_data() if p[3]]
        if alpha_values != [0, 255] or len(set(pixels)) > 32:
            raise ValueError("Prepared icon violates the existing palette/alpha rules")
        atlas.alpha_composite(icon, region[:2])
        stats[asset["resource"]] = {
            "source": asset["source"],
            "source_sha256": hashlib.sha256(source_path.read_bytes()).hexdigest(),
            "source_size": list(source.size),
            "region": list(region),
            "colors": len(set(pixels)),
            "alpha_values": alpha_values,
            "opaque_pixels": len(pixels),
        }
        (DEST / (asset["resource"] + ".tres")).write_text(
            '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n'
            '[ext_resource type="Texture2D" path="res://resources/texture/collectibles/'
            + ATLAS_NAME + '" id="1"]\n\n'
            '[resource]\natlas = ExtResource("1")\n'
            'region = Rect2(%d, %d, 64, 64)\nfilter_clip = true\n' % region[:2],
            encoding="utf-8",
        )
    if atlas.crop((192, 64, 256, 128)).getbbox() is not None:
        raise ValueError("Eighth cell must stay transparent")
    atlas.save(DEST / ATLAS_NAME, optimize=True)
    if args.preview_dir:
        args.preview_dir.mkdir(parents=True, exist_ok=True)
        preview = Image.new("RGBA", atlas.size, (35, 39, 45, 255))
        preview.alpha_composite(atlas)
        preview.resize((1024, 512), Image.Resampling.NEAREST).save(
            args.preview_dir / "p2_collectibles_preview.png"
        )
        (args.preview_dir / "packing_report.json").write_text(
            json.dumps(stats, indent=2), encoding="utf-8"
        )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
