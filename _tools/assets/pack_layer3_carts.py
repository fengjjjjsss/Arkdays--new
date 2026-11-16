"""Build the three 96px cart atlases from their original source images."""
from pathlib import Path
from PIL import Image, ImageDraw
from pack_chapter3_assets import opaque

ROOT = Path(__file__).resolve().parents[2]
CELL = 96
FOOT = 84
HEIGHTS = {"guard": 75, "medic": 72, "bomb": 78}


def pose(body, angle=0, squash=1.0, darkness=1.0, drift=0):
    """Pose the hull around the wheel baseline and keep hard pixel edges."""
    image = body.resize((body.width, round(body.height * squash)), Image.Resampling.NEAREST)
    image = image.rotate(angle, resample=Image.Resampling.NEAREST, expand=True)
    image = image.crop(image.getbbox())
    if darkness < 1.0:
        image = Image.blend(image, Image.new("RGBA", image.size), 1.0 - darkness)
        image = opaque(image)
    frame = Image.new("RGBA", (CELL, CELL))
    frame.alpha_composite(image, ((CELL - image.width) // 2 + drift, FOOT - image.height))
    return frame


def pack(kind, height):
    name = f"l3_{kind}_cart"
    source = opaque(Image.open(ROOT / f"art_source/generated/battle_layer3/{name}_imagegen.png"))
    body = source.crop(source.getbbox())
    body = body.resize((min(72, round(body.width * height / body.height)), height), Image.Resampling.NEAREST)
    frames = [
        pose(body),
        pose(body, angle=-7),
        pose(body, angle=-18, squash=0.66, darkness=0.73, drift=4),
        pose(body, angle=-24, squash=0.40, darkness=0.56, drift=7),
    ]
    for frame, sparks in zip(frames[1:], [
        [(59, 29, 3), (71, 39, 4), (66, 53, 2), (77, 27, 2)],
        [(70, 49, 3), (83, 58, 2), (76, 67, 4), (64, 41, 2)],
        [(85, 73, 2), (80, 62, 2)],
    ]):
        draw = ImageDraw.Draw(frame)
        for x, y, size in sparks:
            draw.rectangle((x, y, x + size, y + size), fill="#e66b27")
            draw.point((x, y), fill="#ffdb81")
    atlas = Image.new("RGBA", (CELL * len(frames), CELL))
    for index, frame in enumerate(frames):
        atlas.paste(frame, (index * CELL, 0))
    atlas.save(ROOT / f"resources/texture/floor3/{name}.png")


if __name__ == "__main__":
    for kind, height in HEIGHTS.items():
        pack(kind, height)
