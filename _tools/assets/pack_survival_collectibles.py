"""Build the rescue/survival/copy collectible icons (C058-C065) from ImageGen sources."""

from pathlib import Path

from PIL import Image

from pack_pickup_collectibles import OUTPUT, SOURCE, remove_alpha_specks


ICONS = {
    "c058": "c058_last_muster_whistle.png",
    "c059": "c059_spare_identity_tag.png",
    "c060": "c060_patched_stretcher.png",
    "c061": "c061_unarmored_medical_kit.png",
    "c063": "c063_punishment_coil.png",
    "c064": "c064_comrade_alarm.png",
    "c065": "c065_carbon_copy_paper.png",
}
ALPHA_CUTOFF = 128


def main() -> None:
    """Fit each cutout inside a 64-pixel icon with hard-edged alpha for world-pixel sampling."""
    for collectible, filename in ICONS.items():
        image = Image.open(SOURCE / filename).convert("RGBA")
        bounds = image.getchannel("A").getbbox()
        if bounds is None:
            raise ValueError(f"Empty source image: {filename}")
        image = image.crop(bounds)
        scale = 60 / max(image.size)
        dimensions = tuple(max(1, round(edge * scale)) for edge in image.size)
        image = image.resize(dimensions, Image.Resampling.NEAREST)
        icon = Image.new("RGBA", (64, 64))
        icon.alpha_composite(image, ((64 - image.width) // 2, (64 - image.height) // 2))
        alpha = icon.getchannel("A").point(lambda value: 255 if value >= ALPHA_CUTOFF else 0)
        icon.putalpha(alpha)
        remove_alpha_specks(icon)
        icon.save(OUTPUT / f"{collectible}.png", optimize=True)
        resource = (
            '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n'
            f'[ext_resource type="Texture2D" path="res://resources/texture/collectibles/{collectible}.png" id="1"]\n\n'
            '[resource]\natlas = ExtResource("1")\n'
            'region = Rect2(0, 0, 64, 64)\nfilter_clip = true\n'
        )
        (OUTPUT / f"{collectible}.tres").write_text(resource, encoding="utf-8", newline="\n")
        print(f"{collectible}: 64x64 RGBA, source={filename}, bounds={bounds}")


if __name__ == "__main__":
    main()
