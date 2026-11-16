"""Prepare the approved Skullshatterer walk and rebuild the shared actor art."""

import argparse
import hashlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

from pack_squad_assets import GEN, ROOT, binary


BODY = 288
CELL = 384
COLUMNS = 6
FOOT = (192, 320)
FPS = 8
MATTE_EDGE = 2
REFERENCES = ROOT / "art_source/references/squad"
WALK = REFERENCES / "skullshatterer_walk.png"
ATLAS = ROOT / "resources/texture/floor2/reunion_skullshatterer.png"
FRAMES = ROOT / "resources/animation/reunion/reunion_skullshatterer_frames.tres"
TEXTURES = ROOT / "resources/texture/squad"
REVIEW = ROOT.parent / "_artifacts/skull_walk"
FRONT_ORDER = (1, 2, "together", 4, 5, 6, 7)
BACK_ORDER = (1, 2, 3, 4, 5, 6, 7)
HEAD_SCALE, BODY_SCALE = 1.18, 0.88
COLLAR_OVERLAP = 5
FINAL_HEAD_SCALE = (1.12, 1.03)
FINAL_BODY_SCALE = (1.08, 1.0)
PIXEL_STEP = 3
HOOD_EDGE_DEPTH = 4
LAUNCHER_SIZE = (80, 25)
FRONT_CUT = ((0, 135), (144, 135), (157, 149), (173, 155), (189, 166),
             (206, 161), (231, 164), (247, 150), (384, 150))
BACK_CUT = ((0, 161), (156, 161), (169, 153), (187, 154), (198, 144),
            (217, 142), (233, 150), (384, 150))
STANDING_CUT = ((0, 123), (139, 123), (157, 139), (173, 148), (189, 158),
                (211, 156), (230, 159), (246, 151), (256, 142), (384, 142))
DOWNED_CUT = ((0, 221), (208, 221), (232, 226), (254, 231),
              (276, 235), (294, 245), (384, 245))
FRONT_FINISH_CUT = ((0, 169), (149, 169), (163, 174), (184, 186),
                    (207, 185), (222, 181), (244, 185), (384, 185))
BACK_FINISH_CUT = ((0, 174), (153, 178), (168, 179), (187, 174),
                   (203, 165), (221, 163), (239, 162), (384, 164))
STANDING_FINISH_CUT = ((0, 137), (129, 137), (151, 156), (170, 167),
                       (188, 179), (214, 177), (237, 180), (256, 170),
                       (268, 160), (384, 160))
DOWNED_FINISH_CUT = ((0, 218), (225, 218), (242, 222), (260, 228),
                     (278, 231), (291, 235), (310, 248), (384, 248))


def ingest_walk(path):
    """Key the pale grid using the border, keeping pale details inside the silhouette."""
    with Image.open(path) as image:
        rgb = np.array(image.convert("RGB"))
    low, high = rgb.min(axis=2), rgb.max(axis=2)
    backdrop = Image.fromarray(((low >= 180) & (high - low <= 14)).astype("uint8") * 255).copy()
    ImageDraw.floodfill(backdrop, (0, 0), 127)
    alpha = np.where(np.asarray(backdrop) == 127, 0, 255).astype("uint8")
    rgba = np.dstack((rgb, alpha))
    rgba[alpha == 0] = 0
    Image.fromarray(rgba).save(WALK, optimize=True)


def load_art(path):
    with Image.open(path) as image:
        return binary(image)


def clean_matte(image):
    """Replace pale spill at the silhouette with nearby ink, keeping alpha and interior RGB."""
    rgba = np.array(image)
    alpha = image.getchannel("A")
    padded = ImageOps.expand(alpha, border=MATTE_EDGE, fill=0)
    interior = np.asarray(padded.filter(ImageFilter.MinFilter(2 * MATTE_EDGE + 1)))[
        MATTE_EDGE:-MATTE_EDGE, MATTE_EDGE:-MATTE_EDGE
    ] == 255
    lightness = rgba[:, :, :3].min(axis=2).astype("int16")
    chroma = rgba[:, :, :3].max(axis=2) - lightness
    fringe = (rgba[:, :, 3] == 255) & ~interior & (lightness >= 70) & (chroma <= 42)
    for y, x in zip(*np.nonzero(fringe)):
        left, top = max(0, x - 4), max(0, y - 4)
        yy, xx = np.nonzero(interior[top:y + 5, left:x + 5])
        if not len(yy):
            continue
        yy, xx = yy + top, xx + left
        distance = (yy - y) ** 2 + (xx - x) ** 2
        nearest = distance == distance.min()
        candidates = rgba[yy[nearest], xx[nearest], :3]
        ink = candidates[np.argsort(candidates.min(axis=1))[len(candidates) // 2]]
        if lightness[y, x] - int(ink.min()) >= 32:
            rgba[y, x, :3] = ink
    return Image.fromarray(rgba)


def walk_cell(sheet, row, column):
    cell_width, cell_height = sheet.width // 8, sheet.height // 2
    x, y = (column - 1) * cell_width, row * cell_height
    cell = sheet.crop((x, y, x + cell_width, y + cell_height))
    bounds = cell.getbbox()
    if not bounds or bounds[0] == 0 or bounds[2] == cell.width or bounds[1] == 0 or bounds[3] == cell.height:
        raise ValueError(f"Opaque margin or clipped walk frame {row + 1}:{column}")
    return cell.crop(bounds)


def place(image, factor=1.0, *, center=False):
    tile = Image.new("RGBA", (CELL, CELL))
    art = clean_matte(image)
    if factor != 1.0:
        # Only the larger, separately authored poses need to be matched to the walk sheet.
        size = (round(image.width * factor), round(image.height * factor))
        art = binary(art.resize(size, Image.Resampling.LANCZOS))
    # Register by the hood so moving legs cannot pull the torso sideways.
    anchor = image.width / 2 if center else hood_center(image)
    offset = (FOOT[0] - round(anchor * factor), FOOT[1] - art.height)
    if not (0 <= offset[0] and offset[0] + art.width <= CELL and 0 <= offset[1] and FOOT[1] <= CELL):
        raise ValueError("Skullshatterer pose exceeds its atlas cell")
    tile.paste(art, offset)
    return tile


def hood_center(image):
    hood = image.crop((0, 0, image.width, round(image.height * 0.36))).getbbox()
    return (hood[0] + hood[2]) / 2


def scale_layer(layer, source_anchor, target_anchor, scale):
    """Apply the same inverse scale on both axes, with nearest-neighbor sampling."""
    x = source_anchor[0] - target_anchor[0] / scale
    y = source_anchor[1] - target_anchor[1] / scale
    return layer.transform(layer.size, Image.Transform.AFFINE, (1 / scale, 0, x, 0, 1 / scale, y),
                           Image.Resampling.NEAREST)


def proportion_pose(art, cut, neck, *, resolution=1.0, lying=False):
    """Split at the collar, transform the two layers, and overlap them at the seam."""
    pixels = np.asarray(art)
    y, x = np.ogrid[:art.height, :art.width]
    along, across = (y, x) if lying else (x, y)
    knots, positions = np.asarray(cut).T * resolution
    edge = np.interp(along + 0.5, knots, positions)
    overlap = COLLAR_OVERLAP * resolution
    if lying:
        head_mask = across + 0.5 >= edge
        body_mask = across + 0.5 < edge + overlap
    else:
        head_mask = across + 0.5 <= edge
        body_mask = across + 0.5 > edge - overlap
    foot = np.asarray(FOOT) * resolution
    pivot = np.asarray(neck) * resolution
    head_origin = foot + (pivot - foot) * BODY_SCALE
    if lying:
        # Settle the enlarged mask against the ground without shifting the boots.
        head_origin[1] -= 10 * resolution
    body = scale_layer(Image.fromarray(np.where(body_mask[..., None], pixels, 0)), foot, foot, BODY_SCALE)
    head = scale_layer(Image.fromarray(np.where(head_mask[..., None], pixels, 0)), pivot, head_origin, HEAD_SCALE)
    body.alpha_composite(head)
    bounds = body.getbbox()
    if not bounds or bounds[0] <= 0 or bounds[1] <= 0 or bounds[2] >= art.width or bounds[3] >= art.height:
        raise ValueError("Proportioned Skullshatterer pose reached the atlas edge")
    return body


def proportion_standing(standing):
    """Use the standing collar contour for the portrait source."""
    resolution = standing.height / BODY
    dimension = round(CELL * resolution)
    canvas = Image.new("RGBA", (dimension, dimension))
    canvas.paste(clean_matte(standing),
                 (round(FOOT[0] * resolution - hood_center(standing)), round(FOOT[1] * resolution) - standing.height))
    result = proportion_pose(canvas, STANDING_CUT, (192, 154), resolution=resolution)
    result = finish_pose(result, STANDING_FINISH_CUT, (191, 174), resolution=resolution)
    return result.crop(result.getbbox())


def sample_layer(pixels, x, y):
    """Sample texture coordinates on the registered frame, with transparency outside."""
    width, height = pixels.shape[1], pixels.shape[0]
    x = np.floor(x + 0.5).astype(int)
    y = np.floor(y + 0.5).astype(int)
    valid = (x >= 0) & (x < width) & (y >= 0) & (y < height)
    return np.where(valid[..., None], pixels[y.clip(0, height - 1), x.clip(0, width - 1)], 0)


def finish_pose(art, cut, neck, *, resolution=1.0, lying=False):
    """Apply the approved proportions and pixel grid, keeping the top hood contour."""
    pixels = np.asarray(art)
    y, x = np.ogrid[:art.height, :art.width]
    foot = np.asarray(FOOT) * resolution
    neck = np.asarray(neck) * resolution
    knots, edge_positions = np.asarray(cut).T * resolution
    # The downed pose lies on its side, so width runs across the sprite vertically.
    body_scale = FINAL_BODY_SCALE[::-1] if lying else FINAL_BODY_SCALE
    head_scale = FINAL_HEAD_SCALE[::-1] if lying else FINAL_HEAD_SCALE
    head_origin = foot + (neck - foot) * body_scale if lying else neck

    body_x = foot[0] + (x - foot[0]) / body_scale[0]
    body_y = foot[1] + (y - foot[1]) / body_scale[1]
    head_x = neck[0] + (x - head_origin[0]) / head_scale[0]
    head_y = neck[1] + (y - head_origin[1]) / head_scale[1]
    if lying:
        body_mask = body_x <= np.interp(body_y, knots, edge_positions) + resolution
        head_mask = head_x >= np.interp(head_y, knots, edge_positions)
    else:
        body_mask = body_y >= np.interp(body_x, knots, edge_positions) - resolution
        head_mask = head_y < np.interp(head_x, knots, edge_positions)
    body = sample_layer(pixels, body_x, body_y)
    head = sample_layer(pixels, head_x, head_y)
    smooth = np.where((head_mask & (head[..., 3] != 0))[..., None],
                      head, np.where(body_mask[..., None], body, 0))
    step = round(PIXEL_STEP * resolution)
    grain = smooth[(y // step * step + step // 2).clip(0, art.height - 1),
                   (x // step * step + step // 2).clip(0, art.width - 1)]
    keep_hood_edge(grain, smooth, resolution, lying)

    # Replicating the last pixel block can leave a stray row below the foot line.
    ground = round(foot[1])
    grain[ground:] = 0
    if lying or art.getbbox()[3] == ground:
        grain[ground - 1] = np.where((grain[ground - 1, :, 3] != 0)[:, None],
                                     grain[ground - 1], smooth[ground - 1])
    return Image.fromarray(grain)


def keep_hood_edge(grain, smooth, resolution, lying):
    """Replace just a thin strip at the top silhouette, up to the hood trim."""
    start = round(218 * resolution) if lying else 0
    stop_y = round((237 if lying else 110) * resolution)
    depth = round(HOOD_EDGE_DEPTH * resolution)
    for x in range(start, smooth.shape[1]):
        smooth_rows = np.flatnonzero(smooth[:stop_y, x, 3])
        grain_rows = np.flatnonzero(grain[:stop_y, x, 3])
        smooth_top = smooth_rows[0] if len(smooth_rows) else stop_y
        grain_top = grain_rows[0] if len(grain_rows) else stop_y
        first = min(smooth_top, grain_top)
        end = min(stop_y, max(smooth_top, grain_top) + depth)
        grain[first:end, x] = smooth[first:end, x]


def walk_pose(tile, *, back):
    """Finish a registered front or back walk frame, including the shared idle poses."""
    cut = BACK_CUT if back else FRONT_CUT
    finish_cut, neck = (BACK_FINISH_CUT, (191, 169)) if back else (FRONT_FINISH_CUT, (191, 181))
    return finish_pose(proportion_pose(tile, cut, (192, 159)), finish_cut, neck)


def write_frames(animations):
    texture = ATLAS.relative_to(ROOT).as_posix()
    lines = ['[gd_resource type="SpriteFrames" format=3]', '',
             f'[ext_resource type="Texture2D" path="res://{texture}" id="1"]']
    for i in sorted({i for indices, _, _ in animations.values() for i in indices}):
        lines += ['', f'[sub_resource type="AtlasTexture" id="f{i}"]',
                  'atlas = ExtResource("1")',
                  f'region = Rect2({i % COLUMNS * CELL}, {i // COLUMNS * CELL}, {CELL}, {CELL})',
                  'filter_clip = true']
    entries = []
    for name, (indices, speed, loop) in animations.items():
        frames = ', '.join(f'{{"duration": 1.0, "texture": SubResource("f{i}")}}' for i in indices)
        entries.append(f'{{"frames": [{frames}], "loop": {int(loop)}, "name": &"{name}", "speed": {speed}.0}}')
    lines += ['', '[resource]', 'animations = [', ',\n'.join(entries), ']', '']
    FRAMES.write_text('\n'.join(lines), encoding="utf-8", newline="\n")


def write_preview(front, back, standing, downed):
    REVIEW.mkdir(parents=True, exist_ok=True)
    views = []
    board = Image.new("RGB", (112 * len(front), 280), "#29333d")
    draw = ImageDraw.Draw(board)
    follow_crop = (FOOT[0] - 119, FOOT[1] - BODY - 16, FOOT[0] + 119, FOOT[1])
    for col, (a, b) in enumerate(zip(front, back)):
        card = Image.new("RGB", (224, 150), "#29333d")
        for row, tile in enumerate((a, b)):
            cropped = tile.crop(follow_crop).resize((112, 142), Image.Resampling.NEAREST)
            card.paste(cropped, (row * 112, 0), cropped)
            board.paste(cropped, (col * 112, row * 137 - 10), cropped)
            draw.text((col * 112 + 6, row * 137 + 6), str(col + 1), fill="white")
        views.append(card)
    board.save(REVIEW / "walk-frames.png")
    ticks = [round(i * 100 / FPS) for i in range(len(views) + 1)]
    durations = [10 * (end - start) for start, end in zip(ticks, ticks[1:])]
    views[0].save(REVIEW / "walk.gif", save_all=True, append_images=views[1:], duration=durations, loop=0)
    states = Image.new("RGB", (CELL * 2, CELL), "#c1c6cf")
    for x, tile in enumerate((standing, downed)):
        states.paste(tile, (x * CELL, 0), tile)
    states.save(REVIEW / "standing-downed.png")


def pack():
    sheet = load_art(WALK)
    together = load_art(GEN / "skullshatterer_walk_together.png")
    together = together.crop(together.getbbox())
    # Keep the native atlas resolution and registered feet through the proportion changes.
    front_height = max(walk_cell(sheet, 0, n).height for n in FRONT_ORDER if n != "together")
    front = [place(together, front_height / together.height) if n == "together"
             else place(walk_cell(sheet, 0, n)) for n in FRONT_ORDER]
    back = [place(walk_cell(sheet, 1, n)) for n in BACK_ORDER]
    front = [walk_pose(tile, back=False) for tile in front]
    back = [walk_pose(tile, back=True) for tile in back]

    standing = load_art(REFERENCES / "skullshatterer_front.png")
    standing = standing.crop(standing.getbbox())
    proportion_standing(standing).save(TEXTURES / "skull_standing.png", optimize=True)
    downed = load_art(GEN / "skullshatterer_downed.png")
    downed = downed.crop(downed.getbbox())
    downed_tile = proportion_pose(place(downed, (70 / 64 * BODY) / downed.width, center=True),
                                  DOWNED_CUT, (232, 252), lying=True)
    downed_tile = finish_pose(downed_tile, DOWNED_FINISH_CUT, (227, 250), lying=True)

    cells = dict(enumerate(front))
    cells.update(enumerate(back, 8))
    cells[17] = downed_tile
    atlas = Image.new("RGBA", (COLUMNS * CELL, (max(cells) // COLUMNS + 1) * CELL))
    for i, frame in cells.items():
        atlas.paste(frame, (i % COLUMNS * CELL, i // COLUMNS * CELL))
    atlas.save(ATLAS, optimize=True)

    front_ids = tuple(range(len(front)))
    back_ids = tuple(range(8, 8 + len(back)))
    animations = {
        "move": (front_ids, FPS, True),
        "move_down": (front_ids, FPS, True),
        "move_right": (front_ids, FPS, True),
        "move_left": (front_ids, FPS, True),
        "move_up": (back_ids, FPS, True),
        "idle_down": ((front_ids[0],), 4, False),
        "idle_up": ((back_ids[0],), 4, False),
        "death": ((17,), 4, False),
        "down": ((17,), 4, False),
        "downed": ((17,), 4, False),
    }
    write_frames(animations)
    launcher = load_art(REFERENCES / "skullshatterer_launcher.png")
    launcher = clean_matte(launcher.crop(launcher.getbbox()))
    launcher.resize(LAUNCHER_SIZE, Image.Resampling.NEAREST).save(TEXTURES / "skull_launcher.png", optimize=True)
    write_preview(front, back, front[0], downed_tile)
    return {
        "body_height_px": BODY, "cell_px": CELL, "columns": COLUMNS, "foot_anchor_px": list(FOOT),
        "matte_edge_px": MATTE_EDGE,
        "proportions": {
            "head_scale": HEAD_SCALE, "body_scale": BODY_SCALE,
            "final_head_scale": FINAL_HEAD_SCALE, "final_body_scale": FINAL_BODY_SCALE,
        },
        "body_pixel_step": PIXEL_STEP,
        "launcher_size_px": LAUNCHER_SIZE,
        "texture_sha256": hashlib.sha256(ATLAS.read_bytes()).hexdigest(),
        "bounds": [tile.getbbox() for tile in cells.values()],
        "actions": {name: {"frames": len(ids), "speed_fps": fps, "loop": loop}
                    for name, (ids, fps, loop) in animations.items()},
        "walk_source_order": {"front": FRONT_ORDER, "back": BACK_ORDER},
        "source": {
            "walk": WALK.relative_to(ROOT).as_posix(),
            "standing": "art_source/references/squad/skullshatterer_front.png",
            "launcher": "art_source/references/squad/skullshatterer_launcher.png",
            "walk_together": "art_source/generated/squad/skullshatterer_walk_together.png",
            "downed": "art_source/generated/squad/skullshatterer_downed.png",
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--walk-source", type=Path, help="Ingest the user's unmodified 8×2 sheet.")
    args = parser.parse_args()
    if args.walk_source:
        ingest_walk(args.walk_source)
    pack()


if __name__ == "__main__":
    main()
