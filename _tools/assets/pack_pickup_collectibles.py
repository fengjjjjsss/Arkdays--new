"""Build the three pickup-specialist collectible icons from ImageGen sources."""

from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/collectibles"
OUTPUT = ROOT / "resources/texture/collectibles"
ICONS = {
    "c055": "mercenary_modification_case.png",
    "c056": "rhodes_emergency_satchel.png",
    "c057": "tactical_patchboard.png",
}


def remove_alpha_specks(icon: Image.Image) -> None:
    """Discard detached generation specks while retaining the main cutout alpha."""
    alpha = icon.getchannel("A")
    remaining = {
        (x, y) for y in range(icon.height) for x in range(icon.width)
        if alpha.getpixel((x, y)) > 0
    }
    largest = set()
    while remaining:
        pending = [remaining.pop()]
        component = set(pending)
        while pending:
            x, y = pending.pop()
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    neighbor = (x + dx, y + dy)
                    if neighbor in remaining:
                        remaining.remove(neighbor)
                        component.add(neighbor)
                        pending.append(neighbor)
        if len(component) > len(largest):
            largest = component
    for y in range(icon.height):
        for x in range(icon.width):
            if (x, y) not in largest:
                icon.putpixel((x, y), (0, 0, 0, 0))


def main() -> None:
    """Fit each alpha cutout inside a 64-pixel inventory icon."""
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
        remove_alpha_specks(icon)
        icon.save(OUTPUT / f"{collectible}.png", optimize=True)
        resource = (
            '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n'
            f'[ext_resource type="Texture2D" path="res://resources/texture/collectibles/{collectible}.png" id="1"]\n\n'
            '[resource]\natlas = ExtResource("1")\n'
            'region = Rect2(0, 0, 64, 64)\nfilter_clip = true\n'
        )
        (OUTPUT / f"{collectible}.tres").write_text(resource, encoding="utf-8")
        print(f"{collectible}: 64x64 RGBA, source={filename}, bounds={bounds}")


if __name__ == "__main__":
    main()
