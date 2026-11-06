"""Pose W for the dusk title from her existing idle frame.

The squad art has no skeleton, so the frame is cut into limbs and re-posed at source resolution. The pose also writes a wind mask: 0 on the rigid face, torso
and legs, rising toward hair tips and cloth edges for scene/ui/title_wind.gdshader.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'resources/texture/title'
CELL = 128
WIND_REACH = 9.0  # Source pixels from the rigid core to full wind response.

W_IDLE_LEFT = ('resources/texture/squad/w.png', (384, 640))
W_HIP_Y, W_KNEE_Y, W_FOOT_Y = 80, 88, 97
W_LEGS = ((55, 63, 59), (63, 72, 67))  # Near and far leg: left, right, hip x.
W_LEG_BOX = (39, 80, 71, 98)  # Left, top, right, bottom of the redrawn leg area.
W_LEG_LINE = (22, 19, 21, 255)
W_LEG_GRAY = (168, 162, 164, 255)
W_LEG_LIGHT = (194, 188, 188, 255)
W_LEG_SHADE = (132, 126, 130, 255)
W_LEG_DEEP = (98, 92, 96, 255)
W_LEG_DARK = (42, 35, 39, 255)
W_LEG_DARKER = (29, 25, 28, 255)
W_LEG_RED = (168, 12, 14, 255)
W_LEG_RED_DEEP = (112, 6, 8, 255)
W_LEG_BOOT_LIGHT = (54, 50, 52, 255)
W_CONTACT_SHADOW = (40, 20, 14, 96)
W_CORE = ([(51, 51), (69, 51), (69, 65), (51, 65)], [(54, 41), (73, 41), (73, 51), (54, 51)],
          [(37, 65), (72, 65), (72, 79), (37, 79)], [(55, 79), (72, 79), (72, 97), (55, 97)])


def frame(source):
    path, (left, top) = source
    return Image.open(ROOT / path).convert('RGBA').crop((left, top, left + CELL, top + CELL))


def shift_rows(image, offset):
    """Shear by whole pixels per row, so the pose keeps crisp source pixels."""
    data = np.array(image)
    result = np.zeros_like(data)
    for y in range(CELL):
        result[y] = np.roll(data[y], offset(y), axis=0)
    return Image.fromarray(result)


def limb(image, box, pivot, angle, target):
    """Rotate one limb around its joint and move that joint to target."""
    part = Image.new('RGBA', (CELL, CELL))
    part.paste(image.crop(box), box[:2])
    part = part.rotate(angle, resample=Image.Resampling.NEAREST, center=pivot)
    moved = Image.new('RGBA', (CELL, CELL))
    moved.paste(part, (round(target[0] - pivot[0]), round(target[1] - pivot[1])))
    return moved


def seat_w(image):
    """Sit sideways, facing left: torso leans back, thighs forward, shins hanging."""
    result = Image.new('RGBA', (CELL, CELL))
    body = np.array(image)
    for left, right, _hip in W_LEGS:
        body[W_HIP_Y:, left:right] = 0
    torso = shift_rows(Image.fromarray(body), lambda y: round(max(W_HIP_Y - y, 0) * 0.1))
    for (left, right, hip_x), thigh, shin in reversed(tuple(zip(W_LEGS, (-62, -46), (-6, -16)))):
        hip = (hip_x, W_HIP_Y)
        knee = (hip_x - (W_KNEE_Y - W_HIP_Y) * np.sin(np.radians(-thigh)), W_HIP_Y + (W_KNEE_Y - W_HIP_Y) * np.cos(np.radians(thigh)))
        result.alpha_composite(limb(image, (left, W_KNEE_Y, right, W_FOOT_Y), (hip_x, W_KNEE_Y), shin, knee))
        result.alpha_composite(limb(image, (left, W_HIP_Y, right, W_KNEE_Y), hip, thigh, hip))
    result.alpha_composite(torso)
    return result


def draw_w_legs(image):
    """Redraw the seated legs at source pixels, following the user's marked-up screenshot.

    Black outlines keep the gray stocking from bleeding into the wreck behind it.
    """
    data = np.array(image)
    left, top, right, bottom = W_LEG_BOX
    data[top:bottom, left:right] = 0
    result = Image.fromarray(data)
    draw = ImageDraw.Draw(result)
    # Far leg: gray thigh, then a dark shin with a red edge.
    draw.polygon([(63, 83), (67, 80), (69, 82), (65, 87), (63, 87)], fill=W_LEG_DARK)
    draw.line([(69, 82), (65, 86)], fill=W_LEG_RED)
    draw.polygon([(60, 79), (65, 79), (67, 80), (63, 83), (60, 80)], fill=W_LEG_GRAY)
    # Near leg: stocking that widens to the calf, then the boot and red sole.
    draw.polygon([(59, 80), (60, 80), (63, 84), (63, 88), (59, 88)], fill=W_LEG_GRAY)
    draw.rectangle((58, 88, 63, 91), fill=W_LEG_LINE)
    draw.line([(59, 92), (63, 92)], fill=W_LEG_RED)
    # Black boundaries: outer stocking edges, and the crease between the two legs.
    draw.line([(58, 80), (58, 88)], fill=W_LEG_LINE)
    draw.line([(60, 80), (63, 84)], fill=W_LEG_LINE)
    draw.line([(63, 84), (64, 88)], fill=W_LEG_LINE)
    draw.line([(63, 83), (67, 80)], fill=W_LEG_LINE)
    # Red garter loop at the hip around a black fill.
    draw.rectangle((57, 79, 59, 81), fill=W_LEG_LINE)
    draw.line([(57, 77), (56, 81), (58, 82), (60, 79)], fill=W_LEG_RED)
    shade_w_legs(result)
    return result


def shade_w_legs(image):
    """Soften the redrawn legs: skirt shadow, stocking volume, boot highlight and roof contact."""
    pixels = image.load()

    def recolor(x, y, source, target):
        if pixels[x, y] == source:
            pixels[x, y] = target

    for x in range(58, 68):
        recolor(x, 79, W_LEG_GRAY, W_LEG_DEEP)  # Shadow cast by the skirt.
        recolor(x, 80, W_LEG_GRAY, W_LEG_SHADE)
    for y in range(81, 89):
        recolor(59, y, W_LEG_GRAY, W_LEG_LIGHT if 82 <= y <= 85 else W_LEG_GRAY)
        for x in range(60, 66):
            # The pixel beside each right-hand outline turns away from the light.
            if pixels[x, y] == W_LEG_GRAY and pixels[x + 1, y] == W_LEG_LINE:
                pixels[x, y] = W_LEG_SHADE
    for x in range(59, 64):
        recolor(x, 87, W_LEG_GRAY, W_LEG_SHADE)
        recolor(x, 87, W_LEG_LIGHT, W_LEG_SHADE)
    for y in range(84, 88):
        for x in range(63, 68):
            recolor(x, y, W_LEG_DARK, W_LEG_DARKER)
    for y in (89, 90):
        recolor(59, y, W_LEG_LINE, W_LEG_BOOT_LIGHT)
    for x in (62, 63):
        recolor(x, 92, W_LEG_RED, W_LEG_RED_DEEP)
    for x, y in ((66, 85), (65, 86)):
        recolor(x, y, W_LEG_RED, W_LEG_RED_DEEP)
    # Thin contact shadow on the roof, so the boot does not float over the wreck.
    for x, y in ((64, 89), (64, 90), (64, 91), (65, 89), (65, 90), (64, 92), (59, 93), (60, 93), (61, 93), (62, 93), (63, 93)):
        if pixels[x, y][3] == 0:
            pixels[x, y] = W_CONTACT_SHADOW


def wind_mask(posed_core):
    live = np.array(posed_core)[:, :, 3] > 0
    ys, xs = np.nonzero(live)
    grid_y, grid_x = np.mgrid[0:CELL, 0:CELL]
    distance = np.full((CELL, CELL), 1e9)
    for y, x in zip(ys, xs):
        distance = np.minimum(distance, (grid_y - y) ** 2 + (grid_x - x) ** 2)
    weight = np.clip(np.sqrt(distance) / WIND_REACH, 0.0, 1.0)
    return Image.fromarray((weight * 255).astype(np.uint8), 'L')


def core_image(polygons):
    image = Image.new('RGBA', (CELL, CELL))
    draw = ImageDraw.Draw(image)
    for polygon in polygons:
        draw.polygon(polygon, fill=(255, 255, 255, 255))
    return image


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    draw_w_legs(seat_w(frame(W_IDLE_LEFT))).save(OUT / 'dusk_w.png')
    mask = wind_mask(seat_w(core_image(W_CORE)))
    # Both legs stay rigid: displaced edge pixels made the near boot look broken.
    ImageDraw.Draw(mask).rectangle((38, 80, 74, 99), fill=0)
    mask.save(OUT / 'dusk_w_wind.png')


if __name__ == '__main__':
    main()
