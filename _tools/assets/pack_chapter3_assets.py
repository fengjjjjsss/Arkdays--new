"""Pack reference-based ImageGen sheets into deterministic eight-frame game assets.

Use --source sarkaz_blade=C:/path/sheet.png to ingest a new generation; a plain
run rebuilds all previously ingested sheets. Original references remain untouched.
"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
TEX = ROOT / "resources/texture/floor3"
CACHE = ROOT / "art_source/generated/floor3"
MANIFEST = ROOT / "docs/chapter3_asset_manifest.json"
COMPARISON = ROOT.parent / "_artifacts/chapter4_revision/chapter3_enemy_comparison.png"
DENSITY = 4
CELL = 32 * DENSITY
PALETTE_LIMIT = 96
ORDER = ["sarkaz_blade", "sarkaz_caster", "sarkaz_greatsword", "sarkaz_archer",
         "sarkaz_mortar", "sarkaz_shieldman", "drone_baoling", "drone_weilong", "drone_yaoguai"]
FRAME_NAMES = ["move_0", "move_1", "move_2", "move_3", "windup", "attack", "recovery", "down"]
HEIGHTS = {"sarkaz_blade": 25, "sarkaz_caster": 26, "sarkaz_greatsword": 27,
           "sarkaz_archer": 25, "sarkaz_mortar": 26, "sarkaz_shieldman": 27}
WIDTHS = {"drone_baoling": 22, "drone_weilong": 28, "drone_yaoguai": 14}
REFERENCE_IDS = {"sarkaz_blade": "enemy_1071_dftman", "sarkaz_caster": "enemy_1022_dmage",
                 "sarkaz_greatsword": "enemy_1010_demon", "sarkaz_archer": "enemy_1012_dcross",
                 "sarkaz_mortar": "enemy_1024_mortar", "sarkaz_shieldman": "enemy_1006_shield",
                 "drone_baoling": "enemy_1040_bombd", "drone_weilong": "enemy_1005_yokai_3",
                 "drone_yaoguai": "enemy_1005_yokai"}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def opaque(image):
    image = image.convert("RGBA")
    alpha = image.getchannel("A").point(lambda value: 255 if value >= 128 else 0)
    image.putalpha(alpha)
    return image


def split_frames(image):
    """Find transparent separators near the authored 4x2 grid, preserving long weapons."""
    width, height = image.size
    frames, boxes = [], []
    for row in range(2):
        top, bottom = round(row * height / 2), round((row + 1) * height / 2)
        strip = image.crop((0, top, width, bottom))
        alpha = strip.getchannel("A")
        cuts = [0]
        for column in range(1, 4):
            nominal = round(column * width / 4)
            candidates = [x for x in range(max(cuts[-1] + 16, nominal - width // 12), min(width - 1, nominal + width // 12))
                          if alpha.crop((x, 0, x + 1, bottom - top)).getbbox() is None]
            cuts.append(min(candidates, key=lambda x: abs(x - nominal)) if candidates else nominal)
        cuts.append(width)
        for column in range(4):
            tile = strip.crop((cuts[column], 0, cuts[column + 1], bottom - top))
            bbox = tile.getchannel("A").getbbox()
            if bbox is None:
                raise ValueError("Empty generated action frame %d" % len(frames))
            boxes.append([cuts[column] + bbox[0], top + bbox[1], cuts[column] + bbox[2], top + bbox[3]])
            frames.append(tile.crop(bbox))
    return frames, boxes


def body_anchor(frame):
    """Locate feet using the densest lower-body column window, excluding long weapons."""
    alpha = frame.getchannel("A")
    width, height = frame.size
    bottom = alpha.crop((0, int(height * .78), width, height))
    weights = [sum(bottom.crop((x, 0, x + 1, bottom.height)).get_flattened_data()) for x in range(width)]
    window = max(4, int(height * .32))
    start = max(range(max(1, width - window + 1)), key=lambda x: sum(weights[x:x + window]))
    total = sum(weights[start:start + window])
    return sum(x * weights[x] for x in range(start, min(width, start + window))) / total if total else width / 2


def register_offset(reference, frame, search=40, upper=.42):
    """Horizontal offset placing `frame` over `reference` by matching the head and shoulders.

    Both frames share the feet baseline. Long weapons, shields and tripods skew a
    lower-body anchor from pose to pose, while the head barely travels sideways in
    a walk cycle, so aligning the upper silhouette keeps the loop from jumping.
    Returns dx where frame_left = reference_left + dx.
    """
    import numpy as np
    ref = np.asarray(reference).astype(np.int32)
    cur = np.asarray(frame).astype(np.int32)
    rows = max(4, int(min(ref.shape[0], cur.shape[0]) * upper))
    best, best_score = 0, None
    for bob in range(-6, 7):
        # Feet stay on the baseline; heads may bob a few pixels between poses.
        ref_top = ref.shape[0] - cur.shape[0] + bob
        for dx in range(-search, search + 1):
            score = 0
            for y in range(rows):
                ry = ref_top + y
                if not 0 <= ry < ref.shape[0]:
                    continue
                x0, x1 = max(0, -dx), min(cur.shape[1], ref.shape[1] - dx)
                if x0 >= x1:
                    continue
                a, b = cur[y, x0:x1], ref[ry, x0 + dx:x1 + dx]
                live_a, live_b = a[:, 3] > 0, b[:, 3] > 0
                close = np.abs(a[:, :3] - b[:, :3]).sum(axis=1) < 60
                score += int((live_a & live_b & close).sum()) - int((live_a ^ live_b).sum()) // 2
            if best_score is None or score > best_score or (score == best_score and abs(dx) < abs(best)):
                best, best_score = dx, score
    return best


def walk_lefts(frames, anchors):
    """Shared placement for the move loop: registered poses, cycle centred on the cell."""
    offsets = [0] + [register_offset(frames[0], frame) for frame in frames[1:]]
    centre = sum(offset + anchor for offset, anchor in zip(offsets, anchors)) / len(frames)
    base = round(CELL / 2 - centre)
    low = max(DENSITY - offset for offset in offsets)
    high = min(CELL - frame.width - DENSITY - offset for offset, frame in zip(offsets, frames))
    base = min(high, max(low, base))
    return [base + offset for offset in offsets], base + centre


def pack(name, source):
    original = opaque(Image.open(source))
    frames, boxes = split_frames(original)
    if name in WIDTHS:
        scale = WIDTHS[name] / max(frame.width for frame in frames[:4])
    else:
        scale = HEIGHTS[name] / max(frame.height for frame in frames[:4])
    scale = min(scale, 30 / max(frame.width for frame in frames), 29 / max(frame.height for frame in frames))
    world_scale = scale
    scale *= DENSITY
    resized = [frame.resize((max(1, round(frame.width * scale)), max(1, round(frame.height * scale))), Image.Resampling.NEAREST) for frame in frames]
    # Generation effects can spill over a grid boundary; recovery keeps its body component.
    recovery = resized[6]
    pixels = recovery.load()
    remaining = {(x, y) for y in range(recovery.height) for x in range(recovery.width) if pixels[x, y][3]}
    components = []
    while remaining:
        seed = remaining.pop()
        component, stack = {seed}, [seed]
        while stack:
            x, y = stack.pop()
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    point = (x + dx, y + dy)
                    if point in remaining:
                        remaining.remove(point)
                        component.add(point)
                        stack.append(point)
        components.append(component)
    keep = max(components, key=len)
    for component in components:
        if component is not keep:
            for point in component:
                pixels[point] = (0, 0, 0, 0)
    sheet = Image.new("RGBA", (CELL * 8, CELL))
    bounds, anchors = [], []
    frame_anchors = [frame.width / 2 if index == 7 or name in WIDTHS else body_anchor(frame) for index, frame in enumerate(resized)]
    # Sarkaz walk poses are registered as one loop; hovering drones keep per-frame centring.
    move_lefts, move_anchor = (None, None) if name in WIDTHS else walk_lefts(resized[:4], frame_anchors[:4])
    for index, frame in enumerate(resized):
        anchor = frame_anchors[index]
        left = min(CELL - frame.width - DENSITY, max(DENSITY, round(CELL / 2 - anchor)))
        if move_lefts is not None and index < 4:
            # The whole loop shares one recorded foot anchor.
            left = move_lefts[index]
            anchor = move_anchor - left
        top = 29 * DENSITY - frame.height
        sheet.alpha_composite(frame, (index * CELL + left, top))
        bounds.append([left, top, left + frame.width, top + frame.height])
        anchors.append([round(left + anchor, 2), 29 * DENSITY])
    # A single per-enemy discrete palette retains original uniforms and weapon colors.
    opaque_colors = [p[:3] for p in sheet.get_flattened_data() if p[3]]
    swatch = Image.new("RGB", (len(opaque_colors), 1))
    swatch.putdata(opaque_colors)
    palette_image = swatch.quantize(colors=PALETTE_LIMIT, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    rgb = sheet.convert("RGB").quantize(palette=palette_image, dither=Image.Dither.NONE).convert("RGB")
    rgb.putalpha(sheet.getchannel("A"))
    # One-pixel source flecks can survive high-density nearest sampling. Remove
    # isolated islands before auditing/export; authored multi-pixel effects stay.
    import numpy as np
    data = np.asarray(rgb).copy()
    live = data[:, :, 3] > 0
    padded = np.pad(live, 1)
    neighbors = np.zeros_like(live, dtype=np.uint8)
    for dy in range(3):
        for dx in range(3):
            if (dx, dy) != (1, 1):
                neighbors += padded[dy:dy + live.shape[0], dx:dx + live.shape[1]]
    data[live & (neighbors == 0)] = 0
    rgb = Image.fromarray(data)
    pixels = [pixel if pixel[3] else (0, 0, 0, 0) for pixel in rgb.get_flattened_data()]
    rgb.putdata(pixels)
    destination = TEX / (name + ".png")
    rgb.save(destination, optimize=True)
    palette = {pixel[:3] for pixel in pixels if pixel[3]}
    actual_bounds = [list(rgb.crop((index * CELL, 0, (index + 1) * CELL, CELL)).getchannel("A").getbbox()) for index in range(8)]
    assert set(rgb.getchannel("A").get_flattened_data()) <= {0, 255}
    assert all(0 <= box[0] < box[2] <= CELL and 0 <= box[1] < box[3] <= CELL for box in bounds)
    update_frame_regions(name)
    return {"output": str(destination.relative_to(ROOT)).replace("\\", "/"), "sha256": sha(destination),
            "generated_source": str(source.relative_to(ROOT)).replace("\\", "/"), "generated_sha256": sha(source),
            "source_crops": boxes, "scale": scale, "world_source_scale": world_scale, "runtime_scale_multiplier": 1 / DENSITY,
            "sheet_px": [CELL * 8, CELL], "frame_px": [CELL, CELL],
            "frame_bounds": bounds, "opaque_bounds": actual_bounds, "foot_anchors": anchors, "palette_colors": len(palette), "alpha_values": [0, 255],
            "resize": "nearest", "palette_method": "source-derived locked 96 colors; no dithering",
            "frames": FRAME_NAMES, "tool": "image_gen.imagegen", "generation_mode": "reference-based style transfer"}


def update_frame_regions(name):
    """Retain animation identities and UIDs while changing source atlas density.

    Runtime sprites use one-quarter of their previous visual scale; physics and
    world-space feet remain unchanged. Existing four move and four action slots
    continue loading the same named textures.
    """
    import re
    domain = "drone" if name.startswith("drone_") else "sarkaz"
    target = ROOT / "resources/animation" / domain / ("enemy_" + name + "_frames.tres")
    text = target.read_text(encoding="utf-8")
    def region(match):
        x, y, width, height = map(int, match.groups())
        previous_cell = width
        return "region = Rect2(%d, %d, %d, %d)" % (x // previous_cell * CELL, y // previous_cell * CELL, CELL, CELL)
    text = re.sub(r"region = Rect2\((\d+), (\d+), (\d+), (\d+)\)", region, text)
    target.write_text(text, encoding="utf-8", newline="\n")


def comparison(assets):
    COMPARISON.parent.mkdir(parents=True, exist_ok=True)
    font = ImageFont.load_default()
    board = Image.new("RGBA", (1120, 170 + len(assets) * 178), (217, 216, 197, 255))
    draw = ImageDraw.Draw(board)
    draw.text((16, 10), "CHAPTER 3 / Reference-based sprites / 1x and 4x / 8 actions", font=font, fill=(31, 33, 36))
    allies = [("W", ROOT / "resources/texture/W.png", (0, 0, 32, 32)),
              ("Kingslayer", ROOT / "resources/texture/squad/kingslayer_face_fixed.png", (128, 0, 160, 32)),
              ("Skull", ROOT / "resources/texture/squad/skull_standing.png", None)]
    for index, (name, path, crop) in enumerate(allies):
        if path.exists():
            sprite = Image.open(path).convert("RGBA")
            if crop is not None:
                sprite = sprite.crop(crop)
            else:
                sprite.thumbnail((32, 32), Image.Resampling.NEAREST)
            board.alpha_composite(sprite, (420 + index * 88, 30))
            board.alpha_composite(sprite.resize((128, 128), Image.Resampling.NEAREST), (700 + index * 128, 25))
            draw.text((420 + index * 88, 65), name, font=font, fill=(31, 33, 36))
    for row, name in enumerate(assets):
        y = 170 + row * 178
        sheet = Image.open(TEX / (name + ".png")).convert("RGBA")
        draw.text((16, y + 2), name, font=font, fill=(31, 33, 36))
        board.alpha_composite(sheet.resize((256, 32), Image.Resampling.NEAREST), (170, y))
        board.alpha_composite(sheet.resize((1024, 128), Image.Resampling.NEAREST), (16, y + 38))
        draw.line((16, y + 165, 1040, y + 165), fill=(155, 157, 145))
    board.save(COMPARISON, optimize=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", action="append", default=[], help="enemy_name=generated_image_path")
    args = parser.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8")) if MANIFEST.exists() else {"schema_version": 1, "assets": {}}
    for argument in args.source:
        name, path = argument.split("=", 1)
        if name not in ORDER:
            raise ValueError("Unknown enemy: " + name)
        shutil.copyfile(path, CACHE / (name + "_imagegen.png"))
    for name in ORDER:
        source = CACHE / (name + "_imagegen.png")
        if not source.exists():
            continue
        prior = manifest["assets"].get(name, {})
        result = pack(name, source)
        reference = ROOT / "art_source/references/floor3" / (name + ".png")
        result.update(reference=str(reference.relative_to(ROOT)).replace("\\", "/"), reference_sha256=sha(reference))
        result["source_url"] = "https://raw.githubusercontent.com/fexli/ArknightsResource/main/enemy/" + REFERENCE_IDS[name] + ".png"
        result["source_kind"] = "Original Arknights character illustration; generated animation poses, not extracted original game frames"
        result["prompt_summary"] = "Preserve original illustration identity, horned helmet/weapons/uniform colors. Transparent 4-column 2-row equal-cell sheet: four walking/hover poses, then windup/attack/recovery/down. Face right slightly toward viewer, shared foot anchor, sharp pixel clusters, no blur/dither/gradient/text, 32px game-character scale. AI-reconstructed animation poses from reference illustration, not original game animation extraction."
        for key in ("source_url", "prompt", "prompt_summary"):
            if key in prior:
                result[key] = prior[key]
        manifest["assets"][name] = result
        print("PACK_PASS", name, result["sheet_px"], "palette", result["palette_colors"], "scale", round(result["scale"], 4))
    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    comparison([name for name in ORDER if name in manifest["assets"]])


if __name__ == "__main__":
    main()
