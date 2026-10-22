"""Pack the two ImageGen rescue collectibles using the existing 64px pipeline.

Generated originals stay in art_source; only the small atlas is imported at run
time. Use --preview-dir outside the repository for optional visual QA outputs.
"""
from pathlib import Path
import argparse
import json
from PIL import Image
from pack_collectible_expansion import prepare

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/collectibles"
DEST = ROOT / "resources/texture/collectibles"
ATLAS_NAME = "rescue_collectible_icons.png"
ICONS = (
    ("c046", "battlefield_tourniquet.png"),
    ("c047", "emergency_thermal_blanket.png"),
)


def main():
    """Reuse the atlas preparation rules without changing the older atlas."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview-dir", type=Path)
    args = parser.parse_args()
    if args.preview_dir and args.preview_dir.resolve().is_relative_to(ROOT):
        parser.error("Previews must be outside the project")
    atlas = Image.new("RGBA", (128, 64))
    stats = {}
    DEST.mkdir(parents=True, exist_ok=True)
    for index, (resource_id, filename) in enumerate(ICONS):
        source = Image.open(SOURCE / filename).convert("RGBA")
        if source.getchannel("A").getextrema() != (0, 255):
            raise ValueError("Source must have genuine transparent padding: " + filename)
        icon = prepare(source, (0, 0, source.width, source.height))
        atlas.alpha_composite(icon, (index * 64, 0))
        pixels = [pixel for pixel in icon.get_flattened_data() if pixel[3]]
        stats[resource_id] = {
            "source": filename,
            "size": list(icon.size),
            "opaque_pixels": len(pixels),
            "colors": len(set(pixels)),
            "alpha_values": sorted(set(icon.getchannel("A").get_flattened_data())),
            "region": [index * 64, 0, 64, 64],
        }
        (DEST / (resource_id + ".tres")).write_text(
            '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n'
            '[ext_resource type="Texture2D" path="res://resources/texture/collectibles/'
            + ATLAS_NAME + '" id="1"]\n\n'
            '[resource]\natlas = ExtResource("1")\n'
            'region = Rect2(%d, 0, 64, 64)\nfilter_clip = true\n' % (index * 64),
            encoding="utf-8",
        )
    atlas.save(DEST / ATLAS_NAME, optimize=True)
    if args.preview_dir:
        args.preview_dir.mkdir(parents=True, exist_ok=True)
        preview = Image.new("RGBA", atlas.size, (35, 39, 45, 255))
        preview.alpha_composite(atlas)
        preview.resize((768, 384), Image.Resampling.NEAREST).save(
            args.preview_dir / "rescue_icons_preview.png"
        )
        (args.preview_dir / "packing_report.json").write_text(
            json.dumps(stats, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
