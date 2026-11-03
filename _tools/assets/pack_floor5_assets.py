"""Pack the eight Floor 5 wasteland source sheets into runtime pixel assets.

python _tools/assets/pack_floor5_assets.py          # rebuild every runtime asset + manifest
python _tools/assets/pack_floor5_assets.py --qa     # rebuild, then run the QA report

Source sheets stay in art_source/generated/floor5/ (.gdignore). Every crop is taken
from real alpha components or measured cell gutters, never from a blind 1254/8
split; logical pixels are re-sampled with a majority window, alpha is binary and
each asset family uses one locked median-cut palette. Previews/QA images go to
D:/myproject/_artifacts/floor5/ (outside the project tree).
"""
from pathlib import Path
from collections import Counter, deque
import argparse
import hashlib
import json
import math
import shutil
import sys
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'art_source/generated/floor5'
TEXTURE = ROOT / 'resources/texture/floor5'
ANIMATION = ROOT / 'resources/animation/floor5'
TILESET = ROOT / 'resources/floor5_tileset.tres'
MANIFEST = SOURCE / 'pack_manifest.json'
PREVIEW = ROOT.parent / '_artifacts/floor5'
sys.path.insert(0, str(Path(__file__).resolve().parent))

STATIC_ROWS = ['sand', 'sand_marked', 'stone', 'steel_floor', 'sandstone_wall', 'steel_wall', 'deck', 'road']
WALL_ROWS = ('sandstone_wall', 'steel_wall', 'deck')
DYNAMIC_ROWS = [('flowing_sand', 6.0, 'square'), ('sand_whirl', 6.0, 'square'), ('dust_wisp', 8.0, 'center'),
                ('vent_smoke', 8.0, 'bottom'), ('lamp_amber', 4.0, 'bottom'), ('lamp_red', 4.0, 'bottom'),
                ('vent_ember', 6.0, 'bottom'), ('crystal_glint', 6.0, 'bottom')]
PROP_NAMES = ['crystal_tall_0', 'crystal_tall_1', 'crystal_tall_2', 'crystal_tall_3',
              'crystal_low_0', 'crystal_low_1', 'crystal_low_2', 'crystal_low_3',
              'wreck_transport', 'wreck_helicopter', 'wreck_engine', 'wreck_barricade',
              'ruin_sandstone_corner', 'ruin_steel_corner', 'ruin_checkpoint', 'ruin_foundation']
PROP_SCALE = 0.2 ## One world pixel per five source pixels (~one authored logical pixel).
FORTRESS_WIDTH = 72 ## World width of the intact fortress silhouette (collision is 4x3 cells).
FORTRESS_FRAME = 80
FORTRESS_ACTIONS = ['idle', 'fire', 'door', 'damage']
MORTAR_ACTIONS = ['move', 'attack_full', 'idle', 'down']
GATE_TEXTURE_ORIGIN_Y = 8 ## 16x32 door leaf sits on the cell below the leaf centre: positive origin draws it 8 px higher.
POLICE_BODY_HEIGHT = 26 ## Same packed walking height as the two existing police sheets.
POLICE_DENSITY = 3.6 ## texel multiplier for 4 texels per world px (old 64px pack was shown at 0.9).


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rel(path):
    return str(Path(path).relative_to(ROOT)).replace('\\', '/')


def components(mask):
    """Four-connected components of a boolean mask; returns arrays of (y, x)."""
    seen = np.zeros(mask.shape, dtype=bool)
    height, width = mask.shape
    result = []
    for y, x in zip(*np.nonzero(mask)):
        if seen[y, x]:
            continue
        seen[y, x] = True
        pending = deque([(int(y), int(x))])
        points = []
        while pending:
            py, px = pending.pop()
            points.append((py, px))
            for ny, nx in ((py - 1, px), (py + 1, px), (py, px - 1), (py, px + 1)):
                if 0 <= ny < height and 0 <= nx < width and mask[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    pending.append((ny, nx))
        result.append(np.array(points, dtype='int32'))
    return result


def majority(window):
    """Most frequent opaque colour of a sample window (alpha decided by majority)."""
    flat = window.reshape(-1, window.shape[-1])
    opaque = flat[flat[:, 3] >= 128] if flat.shape[1] == 4 else flat
    if flat.shape[1] == 4 and len(opaque) * 2 < len(flat):
        return (0, 0, 0, 0)
    colour = Counter(map(tuple, opaque[:, :3])).most_common(1)[0][0]
    return tuple(colour) + ((255,) if flat.shape[1] == 4 else ())


def logical_sample(image, x0, y0, columns, rows, step, radius=2):
    """Sample a logical pixel grid whose first cell starts at (x0, y0)."""
    channels = image.shape[2]
    out = np.zeros((rows, columns, channels), dtype='uint8')
    height, width = image.shape[:2]
    for j in range(rows):
        for i in range(columns):
            cx = int(x0 + (i + .5) * step)
            cy = int(y0 + (j + .5) * step)
            if not (0 <= cx < width and 0 <= cy < height):
                continue
            window = image[max(0, cy - radius):cy + radius + 1, max(0, cx - radius):cx + radius + 1]
            out[j, i] = majority(window)
    return out


def binary_alpha(image):
    data = np.array(image.convert('RGBA'))
    data[:, :, 3] = np.where(data[:, :, 3] >= 128, 255, 0).astype('uint8')
    data[data[:, :, 3] == 0, :3] = 0
    return data


def drop_isolated(data):
    occupied = data[:, :, 3] > 0
    padded = np.pad(occupied, 1)
    neighbours = np.zeros(occupied.shape, dtype='uint8')
    for dy in range(3):
        for dx in range(3):
            if dx != 1 or dy != 1:
                neighbours += padded[dy:dy + occupied.shape[0], dx:dx + occupied.shape[1]]
    data[occupied & (neighbours == 0)] = 0
    return data


def palette_for(images, colours):
    """One locked median-cut palette shared by an asset family.

    Only opaque pixels vote: transparent cell padding must not dilute small
    highlight colours such as the police helmets.
    """
    pixels = []
    for image in images:
        opaque = image[:, :, 3] > 0 if image.shape[2] == 4 else np.ones(image.shape[:2], bool)
        pixels.append(image[:, :, :3][opaque])
    flat = np.concatenate(pixels)
    side = int(np.ceil(np.sqrt(len(flat))))
    swatch = np.zeros((side * side, 3), dtype='uint8')
    swatch[:len(flat)] = flat
    swatch[len(flat):] = flat[0]
    return Image.fromarray(swatch.reshape(side, side, 3)).quantize(colors=colours, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)


def apply_palette(image, palette):
    rgb = Image.fromarray(image[:, :, :3]).quantize(palette=palette, dither=Image.Dither.NONE).convert('RGB')
    out = np.array(rgb)
    if image.shape[2] == 4:
        out = np.dstack((out, image[:, :, 3]))
        out[out[:, :, 3] == 0, :3] = 0
    return out


# ----------------------------------------------------------------------------- tiles

def frame_wall(tile, face):
    """Bevel one 16 px wall tile: dark outline, lit top/left rim, shaded right edge and optional front face."""
    out = tile.astype('float32')
    ink = tile.reshape(-1, 3)[tile.reshape(-1, 3).sum(1).argmin()].astype('float32') * 0.55
    out[1, 1:15] = out[1, 1:15] * 0.55 + np.array([250, 240, 214], 'float32') * 0.45
    out[2:13, 1] = out[2:13, 1] * 0.75 + np.array([250, 240, 214], 'float32') * 0.25
    out[2:15, 14] *= 0.78
    if face:
        out[11, 1:15] *= 0.55
        out[12:15, 1:15] *= 0.78
    out[0, :] = ink
    out[15, :] = ink
    out[:, 0] = ink
    out[:, 15] = ink
    return np.clip(out, 0, 255).astype('uint8')


def static_tiles(report):
    source = np.array(Image.open(SOURCE / 'tiles/wasteland_tiles.png').convert('RGB'))
    lum = source.mean(2)
    gutters = {}
    for axis, profile in (('x', lum.mean(0)), ('y', lum.mean(1))):
        cuts = [0]
        for index in range(1, 8):
            nominal = round(len(profile) * index / 8)
            cuts.append(min(range(nominal - 8, nominal + 9), key=lambda value: profile[value]))
        cuts.append(len(profile))
        gutters[axis] = cuts
    tiles = {}
    for row in range(8):
        for column in range(8):
            x0, x1 = gutters['x'][column], gutters['x'][column + 1]
            y0, y1 = gutters['y'][row], gutters['y'][row + 1]
            step = ((x1 - x0) / 16 + (y1 - y0) / 16) / 2
            tile = logical_sample(source, x0, y0, 16, 16, step)
            # Gutter colours never appear inside the authored tile; replace edge
            # samples that do not exist in the interior by their inner neighbour.
            interior = set(map(tuple, tile[1:15, 1:15].reshape(-1, 3)))
            for j in range(16):
                for i in range(16):
                    if (i in (0, 15) or j in (0, 15)) and tuple(tile[j, i]) not in interior:
                        tile[j, i] = tile[min(max(j, 1), 14), min(max(i, 1), 14)]
            tiles[(row, column)] = tile
    # Derived wall tops for thick walls: repeat authored top-strip / panel rows.
    sand_module = tiles[(4, 0)]
    steel_module = tiles[(5, 0)]
    # Thick sandstone tops reuse the authored brick face rows (4..11) so solid
    # building blocks never read as open sand; variant b staggers the courses.
    sand_top = np.zeros((16, 16, 3), 'uint8')
    sand_top_b = np.zeros((16, 16, 3), 'uint8')
    for j in range(16):
        sand_top[j] = sand_module[5 + j % 4]
        sand_top_b[j] = np.roll(sand_module[5 + j % 4], 8 if (j // 4) % 2 else 0, axis=0)
    steel_top = np.zeros((16, 16, 3), 'uint8')
    for j in range(16):
        steel_top[j] = steel_module[0 if j in (0, 15) else 4]
    steel_top_b = steel_top.copy()
    steel_top_b[7] = steel_module[0]
    # Solid ground bases: identical floor art with collision, placed under crystal
    # and static-wreck feet so the route grid and bodies see the real footprint.
    derived = [sand_top, sand_top_b, steel_top, steel_top_b, tiles[(0, 0)], tiles[(2, 0)], tiles[(3, 0)], tiles[(7, 0)]]
    atlas = np.zeros((16 * 9, 16 * 8, 3), 'uint8')
    for (row, column), tile in tiles.items():
        atlas[row * 16:row * 16 + 16, column * 16:column * 16 + 16] = tile
    for index, tile in enumerate(derived):
        atlas[128:144, index * 16:index * 16 + 16] = tile
    palette = Image.fromarray(atlas).quantize(colors=48, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    atlas = np.array(palette.convert('RGB'))
    # Floor families share one base tone so different variants tile without a checkerboard.
    for rows in ((0, 1), (2,), (3,), (7,)):
        cells = [(row, column) for row in rows for column in range(8)]
        modes = []
        for row, column in cells:
            block = atlas[row * 16:row * 16 + 16, column * 16:column * 16 + 16].reshape(-1, 3)
            modes.append(Counter(map(tuple, block)).most_common(1)[0][0])
        target = Counter(modes).most_common(1)[0][0]
        for (row, column), mode in zip(cells, modes):
            block = atlas[row * 16:row * 16 + 16, column * 16:column * 16 + 16]
            block[(block == np.array(mode)).all(2)] = target
    for column, (row, source) in enumerate(((0, 0), (2, 0), (3, 0), (7, 0)), start=4):
        atlas[128:144, column * 16:column * 16 + 16] = atlas[row * 16:row * 16 + 16, source * 16:source * 16 + 16]
    # Every collision tile carries its own block frame like floors 1/2/4: front rows
    # (sandstone/steel/deck) also get a shaded face, thick-wall tops only the frame.
    # Framing runs after the palette is locked and snaps back to it, so floor tiles keep their colours.
    walls = [(row, column, True) for row in (4, 5, 6) for column in range(8)] + [(8, column, False) for column in range(4)]
    for row, column, face in walls:
        block = atlas[row * 16:row * 16 + 16, column * 16:column * 16 + 16]
        framed = Image.fromarray(frame_wall(block, face)).quantize(palette=palette, dither=Image.Dither.NONE)
        atlas[row * 16:row * 16 + 16, column * 16:column * 16 + 16] = np.array(framed.convert('RGB'))
    TEXTURE.mkdir(parents=True, exist_ok=True)
    path = TEXTURE / 'wasteland_static.png'
    Image.fromarray(atlas).save(path, optimize=True)
    report['static'] = {'source': 'tiles/wasteland_tiles.png', 'gutters_px': gutters, 'grid': [8, 9], 'tile_px': 16,
                        'rows': STATIC_ROWS + ['derived_wall_tops'], 'colours': len(set(map(tuple, atlas.reshape(-1, 3)))),
                        'derived': 'row 9: sandstone/steel wall tops repeated from authored module rows', 'sha256': sha(path)}
    return atlas


BLEND_MATERIALS = [('sand', (0, 0)), ('stone', (2, 0)), ('road', (7, 0))] ## (name, base tile (row, col)); priority high -> low.
## Three fringe depth profiles per edge; every profile ends at 5 px so any neighbour variant joins.
_PROFILES = [[5, 5, 6, 7, 7, 6, 5, 4, 4, 5, 6, 8, 7, 6, 5, 5],
             [5, 6, 6, 5, 4, 4, 5, 6, 7, 7, 6, 5, 4, 4, 5, 5],
             [5, 4, 4, 5, 6, 7, 8, 7, 6, 5, 5, 6, 6, 5, 4, 5]]
BLEND_VARIANTS = len(_PROFILES)


def blend_masks():
    """47 canonical 8-neighbour masks (N1 E2 S4 W8 NE16 SE32 SW64 NW128); a diagonal
    only counts when neither adjacent cardinal is set. Order is shared with Godot."""
    result = set()
    for mask in range(256):
        canonical = mask & 15
        for bit, a, b in ((16, 1, 2), (32, 4, 2), (64, 4, 8), (128, 1, 8)):
            if mask & bit and not (mask & a) and not (mask & b):
                canonical |= bit
        result.add(canonical)
    return sorted(result)


def _covered(mask, x, y, extra, variant):
    a = _PROFILES[variant]
    b = _PROFILES[(variant + 1) % BLEND_VARIANTS]
    if mask & 1 and y < a[x] + extra:
        return True
    if mask & 4 and 15 - y < a[15 - x] + extra:
        return True
    if mask & 8 and x < b[y] + extra:
        return True
    if mask & 2 and 15 - x < b[15 - y] + extra:
        return True
    for bit, cx, cy in ((16, 16, 0), (32, 16, 16), (64, 0, 16), (128, 0, 0)):
        if mask & bit and math.dist((x + .5, y + .5), (cx, cy)) < 5.5 + extra:
            return True
    return False


def blend_tiles(atlas, report):
    """Transparent fringe tiles: the higher-priority floor creeps over its neighbour
    with an irregular edge and a one-pixel dithered band, using the base tile's own
    pixels (seamless with the material, no new colours)."""
    masks = blend_masks()
    sheet = np.zeros((16 * len(BLEND_MATERIALS) * BLEND_VARIANTS, 16 * len(masks), 4), 'uint8')
    for material_index, (name, (tile_row, tile_col)) in enumerate(BLEND_MATERIALS):
        base = atlas[tile_row * 16:tile_row * 16 + 16, tile_col * 16:tile_col * 16 + 16]
        for variant in range(BLEND_VARIANTS):
            row = material_index * BLEND_VARIANTS + variant
            for column, mask in enumerate(masks):
                for y in range(16):
                    for x in range(16):
                        speck = ((x * 7 + y * 13 + variant * 5 + mask) % 11) == 0
                        solid = _covered(mask, x, y, 0, variant)
                        band = _covered(mask, x, y, 1, variant) and (x + y) % 2 == 0
                        scatter = _covered(mask, x, y, 3, variant) and speck
                        if solid or band or scatter:
                            sheet[row * 16 + y, column * 16 + x, :3] = base[y, x]
                            sheet[row * 16 + y, column * 16 + x, 3] = 255
    path = TEXTURE / 'wasteland_blend.png'
    Image.fromarray(sheet).save(path, optimize=True)
    report['blend'] = {'materials': [name for name, _ in BLEND_MATERIALS], 'variants': BLEND_VARIANTS, 'masks': masks, 'tile_px': 16,
                       'rule': 'higher-priority material fringes over lower-priority neighbours; runtime layer built by scene/chapter5/floor5_ground_blend.gd',
                       'sha256': sha(path)}


def find_squares(alpha, limit_y):
    """Opaque terrain animation squares (decor rows 1-2) as real component bboxes."""
    parts = [part for part in components(alpha[:limit_y]) if len(part) > 6000]
    boxes = []
    for part in parts:
        ys, xs = part[:, 0], part[:, 1]
        boxes.append((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
    boxes.sort(key=lambda box: (round(box[1] / 80), box[0]))
    return boxes


def dynamic_tiles(report):
    image = Image.open(SOURCE / 'tiles/wasteland_decor.png').convert('RGBA')
    data = binary_alpha(image)
    alpha = data[:, :, 3] > 0
    cell = image.width / 8
    frames = {}
    crops = {}
    squares = find_squares(alpha, int(cell * 2.3))
    if len(squares) != 16:
        raise ValueError('Expected sixteen opaque decor squares, got %d' % len(squares))
    for index, box in enumerate(squares):
        row = index // 8
        x0, y0, x1, y1 = box
        tile = logical_sample(data, x0, y0, 16, 16, ((x1 - x0) + (y1 - y0)) / 32)
        tile[:, :, 3] = 255
        frames.setdefault(row, []).append(tile)
        crops.setdefault(DYNAMIC_ROWS[row][0], []).append(list(box))
    for row in range(2, 8):
        name, _, anchor = DYNAMIC_ROWS[row]
        top, bottom = round(cell * row), round(cell * (row + 1))
        band = alpha[top:bottom]
        groups = [[] for _ in range(8)]
        for part in components(band):
            if len(part) < 12:
                continue
            column = min(7, int(part[:, 1].mean() // cell))
            groups[column].append(part)
        boxes = []
        for column, group in enumerate(groups):
            if not group:
                raise ValueError('Empty decor frame %s/%d' % (name, column))
            points = np.concatenate(group)
            ys, xs = points[:, 0] + top, points[:, 1]
            boxes.append((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
        crops[name] = [list(box) for box in boxes]
        step = cell / 16
        width = max(box[2] - box[0] for box in boxes)
        height = max(box[3] - box[1] for box in boxes)
        row_frames = []
        for box in boxes:
            x0, y0, x1, y1 = box
            if anchor == 'bottom':
                # Fixed foot: bottom-centre of each real silhouette, shared tile pivot.
                base = data[max(y0, y1 - 12):y1, x0:x1, 3] > 0
                centre = x0 + float(np.nonzero(base)[1].mean()) if base.any() else (x0 + x1) / 2
                origin_x = centre - 8 * step
                origin_y = y1 - 16 * step
            else:
                origin_x = (x0 + x1) / 2 - 8 * step
                origin_y = (y0 + y1) / 2 - 8 * step
            tile = logical_sample(data, origin_x, origin_y, 16, 16, step)
            row_frames.append(drop_isolated(tile))
        frames[row] = row_frames
        report.setdefault('dynamic_extents_px', {})[name] = [width, height]
    sheet = np.zeros((128, 128, 4), 'uint8')
    for row in range(8):
        for column, tile in enumerate(frames[row]):
            sheet[row * 16:row * 16 + 16, column * 16:column * 16 + 16] = tile
    palette = palette_for([sheet], 40)
    sheet = apply_palette(sheet, palette)
    path = TEXTURE / 'wasteland_dynamic.png'
    Image.fromarray(sheet).save(path, optimize=True)
    report['dynamic'] = {'source': 'tiles/wasteland_decor.png', 'rows': [row[0] for row in DYNAMIC_ROWS],
                         'frames_per_row': 8, 'tile_px': 16, 'source_crops_px': crops, 'sha256': sha(path)}
    return sheet


def tileset_resource():
    lines = ['[gd_resource type="TileSet" format=3]', '',
             '[ext_resource type="Texture2D" path="res://resources/texture/floor5/wasteland_static.png" id="1"]',
             '[ext_resource type="Texture2D" path="res://resources/texture/floor5/wasteland_dynamic.png" id="2"]',
             '[ext_resource type="Texture2D" path="res://resources/texture/floor5/wasteland_blend.png" id="3"]',
             '[ext_resource type="Texture2D" path="res://resources/texture/tiles_dynamic.png" id="4"]',
             '[ext_resource type="Shader" path="res://scene/effects/shaders/chapter4_door.gdshader" id="5"]', '',
             '[sub_resource type="ShaderMaterial" id="GateBlue"]', 'shader = ExtResource("5")',
             'shader_parameter/blue = true', '',
             '[sub_resource type="NavigationPolygon" id="Nav"]',
             'vertices = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)',
             'polygons = Array[PackedInt32Array]([PackedInt32Array(0, 1, 2, 3)])', 'agent_radius = 0.0', '',
             '[sub_resource type="TileSetAtlasSource" id="Static"]', 'texture = ExtResource("1")',
             'texture_region_size = Vector2i(16, 16)']
    for row, name in enumerate(STATIC_ROWS):
        for column in range(8):
            key = '%d:%d/0' % (column, row)
            lines += [key + ' = 0', key + '/custom_data_0 = "%s_%d"' % (name, column)]
            if name in WALL_ROWS:
                lines.append(key + '/physics_layer_0/polygon_0/points = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)')
            else:
                lines.append(key + '/navigation_layer_0/polygon = SubResource("Nav")')
    for column, name in enumerate(['sandstone_top_0', 'sandstone_top_1', 'steel_top_0', 'steel_top_1',
                                   'solid_sand', 'solid_stone', 'solid_steel_floor', 'solid_road']):
        key = '%d:8/0' % column
        lines += [key + ' = 0', key + '/custom_data_0 = "%s"' % name,
                  key + '/physics_layer_0/polygon_0/points = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)']
    lines += ['', '[sub_resource type="TileSetAtlasSource" id="Dynamic"]', 'texture = ExtResource("2")',
              'texture_region_size = Vector2i(16, 16)']
    for row, (name, speed, _) in enumerate(DYNAMIC_ROWS):
        key = '0:%d' % row
        lines += [key + '/animation_columns = 8', key + '/animation_speed = %.1f' % speed]
        lines += [key + '/animation_frame_%d/duration = 1.0' % frame for frame in range(8)]
        lines += [key + '/0 = 0', key + '/0/custom_data_0 = "%s"' % name]
    lines += ['', '[sub_resource type="TileSetAtlasSource" id="Blend"]', 'texture = ExtResource("3")',
              'texture_region_size = Vector2i(16, 16)']
    for material_index, (name, _) in enumerate(BLEND_MATERIALS):
        for variant in range(BLEND_VARIANTS):
            for column, mask in enumerate(blend_masks()):
                key = '%d:%d/0' % (column, material_index * BLEND_VARIANTS + variant)
                lines += [key + ' = 0', key + '/custom_data_0 = "blend_%s_%d_v%d"' % (name, mask, variant)]
    # Door leaves for editor preview only (DynamicMapDetails); alternative 0 = red, 1 = blue via the door
    # shader. Chapter4Door erases its own leaf cells at runtime and draws the live, ownership-aware sprites.
    lines += ['', '[sub_resource type="TileSetAtlasSource" id="Gate"]', 'texture = ExtResource("4")',
              'texture_region_size = Vector2i(16, 32)', '0:0/animation_speed = 4.0']
    lines += ['0:0/animation_frame_%d/duration = 1.0' % frame for frame in range(4)]
    lines += ['0:0/0 = 0', '0:0/0/texture_origin = Vector2i(0, %d)' % GATE_TEXTURE_ORIGIN_Y, '0:0/0/custom_data_0 = "gate_red"',
              '0:0/1 = 1', '0:0/1/texture_origin = Vector2i(0, %d)' % GATE_TEXTURE_ORIGIN_Y, '0:0/1/material = SubResource("GateBlue")',
              '0:0/1/custom_data_0 = "gate_blue"']
    lines += ['', '[resource]', 'tile_size = Vector2i(16, 16)', 'physics_layer_0/collision_layer = 1',
              'navigation_layer_0/layers = 1', 'custom_data_layer_0/name = "purpose"', 'custom_data_layer_0/type = 4',
              'sources/0 = SubResource("Static")', 'sources/1 = SubResource("Dynamic")', 'sources/2 = SubResource("Blend")',
              'sources/3 = SubResource("Gate")', '']
    TILESET.write_text('\n'.join(lines), encoding='utf-8')


# ----------------------------------------------------------------------------- grouped sheets

def row_groups(alpha, rows, columns, minimum=40, main_ratio=0.25):
    """Assign alpha components to authored frames by real bodies, not equal cells.

    The largest components of each row band become frame bodies (sorted by x);
    smaller detached pieces (muzzle flashes, smoke, debris) join the nearest body.
    """
    height = alpha.shape[0]
    result = []
    for row in range(rows):
        top, bottom = round(height * row / rows), round(height * (row + 1) / rows)
        parts = [part for part in components(alpha[top:bottom]) if len(part) >= minimum]
        parts.sort(key=len, reverse=True)
        if len(parts) < columns:
            raise ValueError('Row %d has only %d components' % (row, len(parts)))
        largest = len(parts[0])
        main = sorted([part for part in parts if len(part) >= largest * main_ratio][:columns], key=lambda part: part[:, 1].mean())
        if len(main) != columns:
            # Merged neighbours: fall back to centroid columns of equal width.
            width = alpha.shape[1] / columns
            groups = [[] for _ in range(columns)]
            for part in parts:
                groups[min(columns - 1, int(part[:, 1].mean() // width))].append(part)
        else:
            centres = [float(part[:, 1].mean()) for part in main]
            groups = [[part] for part in main]
            main_ids = {id(part) for part in main}
            for part in parts:
                if id(part) not in main_ids:
                    groups[min(range(columns), key=lambda index: abs(float(part[:, 1].mean()) - centres[index]))].append(part)
        frames = []
        for group in groups:
            points = np.concatenate(group)
            points[:, 0] += top
            frames.append(points)
        result.append(frames)
    return result


def frame_image(data, points):
    ys, xs = points[:, 0], points[:, 1]
    box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    kept = np.zeros_like(data)
    kept[ys, xs] = data[ys, xs]
    return kept[box[1]:box[3], box[0]:box[2]], box


def foot_anchor(image):
    opaque = image[:, :, 3] > 0
    rows = np.nonzero(opaque.any(1))[0]
    foot = int(rows[-1]) + 1
    lower = opaque[max(0, foot - max(3, round(image.shape[0] * .2))):foot]
    xs = np.nonzero(lower)[1]
    return float(xs.mean()) if len(xs) else image.shape[1] / 2, foot


def place(frame, scale, size, anchor, step_radius=1):
    """Logical-sample one cropped frame into a square cell at a bottom-centre anchor."""
    cx, foot = foot_anchor(frame)
    step = 1.0 / scale
    columns = int(np.ceil(frame.shape[1] * scale)) + 2
    rows = int(np.ceil(frame.shape[0] * scale)) + 2
    sampled = logical_sample(frame, -step, -step, columns, rows, step, step_radius)
    sampled = drop_isolated(sampled)
    left = round(anchor[0] - (cx + step) * scale)
    top = round(anchor[1] - (foot + step) * scale)
    cell = np.zeros((size[1], size[0], 4), 'uint8')
    bbox = Image.fromarray(sampled).getbbox()
    if bbox is None:
        raise ValueError('Empty sampled frame')
    for y in range(sampled.shape[0]):
        for x in range(sampled.shape[1]):
            if sampled[y, x, 3]:
                tx, ty = left + x, top + y
                if not (0 <= tx < size[0] and 0 <= ty < size[1]):
                    raise ValueError('Frame clipped at %s' % str((tx, ty, size)))
                cell[ty, tx] = sampled[y, x]
    return cell


def write_frames(name, actions, size, speeds, loops):
    """SpriteFrames with one horizontal sheet per action, nearest pixel textures."""
    ANIMATION.mkdir(parents=True, exist_ok=True)
    enemy_dir = TEXTURE / 'enemies'
    enemy_dir.mkdir(parents=True, exist_ok=True)
    total = 1 + len(actions) + sum(len(frames) for frames in actions.values())
    lines = ['[gd_resource type="SpriteFrames" load_steps=%d format=3]' % total, '']
    hashes = {}
    for action, frames in actions.items():
        sheet = np.zeros((size[1], size[0] * len(frames), 4), 'uint8')
        for index, frame in enumerate(frames):
            sheet[:, index * size[0]:(index + 1) * size[0]] = frame
        path = enemy_dir / ('%s_%s.png' % (name, action))
        assert set(np.unique(sheet[:, :, 3])) <= {0, 255}
        Image.fromarray(sheet).save(path, optimize=True)
        hashes[action] = sha(path)
        lines.append('[ext_resource type="Texture2D" path="res://%s" id="%s"]' % (rel(path), action))
    for action, frames in actions.items():
        for index in range(len(frames)):
            lines += ['', '[sub_resource type="AtlasTexture" id="%s_%d"]' % (action, index),
                      'atlas = ExtResource("%s")' % action,
                      'region = Rect2(%d, 0, %d, %d)' % (index * size[0], size[0], size[1])]
    lines += ['', '[resource]', 'animations = [']
    entries = []
    for action, frames in actions.items():
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %.2f}' % (
            ', '.join('{"duration": 1.0, "texture": SubResource("%s_%d")}' % (action, index) for index in range(len(frames))),
            'true' if loops.get(action, False) else 'false', action, speeds.get(action, 10.0)))
    lines += [',\n'.join(entries), ']', '']
    (ANIMATION / ('%s_frames.tres' % name)).write_text('\n'.join(lines), encoding='utf-8')
    return hashes


def fortress(kind, report):
    path = SOURCE / ('enemies/fortress_%s.png' % kind)
    data = binary_alpha(Image.open(path))
    groups = row_groups(data[:, :, 3] > 0, 4, 4, minimum=60)
    idle, _ = frame_image(data, groups[0][0])
    scale = FORTRESS_WIDTH / idle.shape[1]
    raw = {}
    crops = {}
    for row, action in enumerate(FORTRESS_ACTIONS):
        raw[action] = []
        for points in groups[row]:
            frame, box = frame_image(data, points)
            raw[action].append(frame)
            crops.setdefault(action, []).append(list(box))
    size = (FORTRESS_FRAME, FORTRESS_FRAME)
    anchor = (FORTRESS_FRAME // 2, FORTRESS_FRAME - 6)
    actions = {action: [place(frame, scale, size, anchor) for frame in frames] for action, frames in raw.items()}
    palette = palette_for([frame for frames in actions.values() for frame in frames], 40)
    actions = {action: [drop_isolated(apply_palette(frame, palette)) for frame in frames] for action, frames in actions.items()}
    name = 'fortress_%s' % kind
    hashes = write_frames(name, actions, size, {'idle': 4.0, 'fire': 10.0, 'door': 6.0, 'damage': 5.0}, {'idle': True})
    report[name] = {'source': rel(path), 'source_sha256': sha(path), 'scale': scale, 'frame_px': list(size),
                    'anchor_px': list(anchor), 'source_crops_px': crops, 'sha256': hashes,
                    'note': 'damage/3 is the rubble pose reused by the persistent fortress wreck'}


def mortar(report):
    path = SOURCE / 'enemies/lungmen_police_mortar.png'
    data = binary_alpha(Image.open(path))
    groups = row_groups(data[:, :, 3] > 0, 4, 8, minimum=30)
    walk, _ = frame_image(data, groups[0][0])
    # 4 texels per world px like the Floor 4 police: the 64px pack (shown at 0.9) times 3.6.
    scale = POLICE_BODY_HEIGHT / walk.shape[0] * POLICE_DENSITY
    size = (232, 232)
    anchor = (116, 163)
    raw = {}
    crops = {}
    for row, action in enumerate(MORTAR_ACTIONS):
        raw[action] = []
        for points in groups[row]:
            frame, box = frame_image(data, points)
            raw[action].append(frame)
            crops.setdefault(action, []).append(list(box))
    actions = {action: [place(frame, scale, size, anchor) for frame in frames] for action, frames in raw.items()}
    palette = palette_for([frame for frames in actions.values() for frame in frames], 96)
    actions = {action: [drop_isolated(apply_palette(frame, palette)) for frame in frames] for action, frames in actions.items()}
    # Runtime attack is deploy -> load -> fire (frames 0..5): release happens on the
    # muzzle-flash frame. Smoke/recovery frames stay available as "recover".
    packed = {'move': actions['move'], 'attack': actions['attack_full'][:6], 'recover': actions['attack_full'][6:],
              'idle': actions['idle'], 'down': actions['down']}
    hashes = write_frames('lungmen_police_mortar', packed, size,
                          {'move': 10.0, 'attack': 6.0 / 0.9, 'recover': 6.0, 'idle': 6.0, 'down': 10.0},
                          {'move': True, 'idle': True})
    report['lungmen_police_mortar'] = {'source': rel(path), 'source_sha256': sha(path), 'scale': scale,
                                       'frame_px': list(size), 'anchor_px': list(anchor), 'body_height_px': POLICE_BODY_HEIGHT,
                                       'source_crops_px': crops, 'sha256': hashes,
                                       'attack': 'frames 0..5 at 6.67fps = 0.9s warned windup; release on muzzle-flash frame'}


def props(report):
    path = SOURCE / 'tiles/wasteland_props.png'
    data = binary_alpha(Image.open(path))
    # Crystal sand footprints cross the nominal cell rows, so bodies are found on
    # the whole sheet: sixteen largest components, debris joins the nearest body.
    parts = [part for part in components(data[:, :, 3] > 0) if len(part) >= 40]
    parts.sort(key=len, reverse=True)
    main = parts[:16]
    cell = data.shape[0] / 4
    main.sort(key=lambda part: (int(part[:, 0].mean() // cell), part[:, 1].mean()))
    boxes = [(part[:, 1].min(), part[:, 0].min(), part[:, 1].max(), part[:, 0].max()) for part in main]
    groups_flat = [[part] for part in main]
    for part in parts[16:]:
        cy, cx = part[:, 0].mean(), part[:, 1].mean()
        def gap(box):
            dx = max(box[0] - cx, 0, cx - box[2])
            dy = max(box[1] - cy, 0, cy - box[3])
            return dx * dx + dy * dy
        nearest = min(range(16), key=lambda index: gap(boxes[index]))
        if gap(boxes[nearest]) <= 24 * 24:
            groups_flat[nearest].append(part)
    groups = [[np.concatenate(groups_flat[row * 4 + column]) for column in range(4)] for row in range(4)]
    out_dir = TEXTURE / 'props'
    out_dir.mkdir(parents=True, exist_ok=True)
    sampled = []
    crops = {}
    for row in range(4):
        for column in range(4):
            frame, box = frame_image(data, groups[row][column])
            crops[PROP_NAMES[row * 4 + column]] = list(box)
            width = int(np.ceil(frame.shape[1] * PROP_SCALE)) * 2 + 8
            height = int(np.ceil(frame.shape[0] * PROP_SCALE)) + 6
            sampled.append(place(frame, PROP_SCALE, (width, height), (width // 2, height - 2)))
    palette = palette_for(sampled, 48)
    entries = {}
    for name, image in zip(PROP_NAMES, sampled):
        image = drop_isolated(apply_palette(image, palette))
        box = Image.fromarray(image).getbbox()
        image = image[box[1]:box[3], box[0]:box[2]]
        target = out_dir / (name + '.png')
        Image.fromarray(image).save(target, optimize=True)
        entries[name] = {'size_px': [image.shape[1], image.shape[0]], 'sha256': sha(target), 'source_crop_px': crops[name]}
    report['props'] = {'source': rel(path), 'source_sha256': sha(path), 'scale': PROP_SCALE, 'items': entries,
                       'anchor': 'bottom-centre of each PNG is the ground foot'}


def platform_preview(report):
    # Editor-only stand-in for TacticalPlatform._draw (32x32, empty): same body, face,
    # warning ring and free corner marks; the node hides it at runtime and draws itself.
    size = 32
    image = np.zeros((size, size, 4), np.uint8)
    image[:, :] = (0x4d, 0x53, 0x60, 255)
    face = round(size / 3)
    image[size - face:, :] = (0x30, 0x34, 0x40, 255)
    image[1:3, 2:size - 2] = (0x92, 0x97, 0xa0, 255)
    for y in range(size):
        for x in range(size):
            edge = min(x, y, size - 1 - x, size - 1 - y)
            if edge == 0:
                image[y, x] = (0x1a, 0x17, 0x12, 255)
            elif edge <= 5:
                image[y, x] = (0xe8, 0xc2, 0x5a, 255) if ((x + y) >> 2) % 2 == 0 else (0x2b, 0x24, 0x1d, 255)
    for cx, cy in ((1, 1), (size - 3, 1), (1, size - 3), (size - 3, size - 3)):
        image[max(cy - 1, 0):cy + 3, max(cx - 1, 0):cx + 3] = (0x1a, 0x17, 0x12, 255)
        image[cy:cy + 2, cx:cx + 2] = (0x70, 0xd9, 0xcf, 255)
    path = TEXTURE / 'platform_preview.png'
    Image.fromarray(image).save(path, optimize=True)
    report['platform_preview'] = {'path': rel(path), 'size_px': [size, size], 'sha256': sha(path),
                                  'use': 'HighPlatform/EditorPreview Sprite2D, hidden at runtime'}


def vehicle_elite(report):
    """Pack the recoloured elite vehicles with the Floor 4 crop logic and scale."""
    import pack_floor4_enemies as floor4
    staging = PREVIEW / 'elite_staging'
    staging.mkdir(parents=True, exist_ok=True)
    original = floor4.GENERATED
    shutil.copyfile(SOURCE / 'enemies/lungmen_helicopter_elite.png', staging / 'reference_01.png')
    shutil.copyfile(SOURCE / 'enemies/lungmen_armored_car_elite.png', staging / 'reference_02.png')
    floor4.GENERATED_MODE = True
    for name, source_name in (('lungmen_helicopter', 'lungmen_helicopter_elite'), ('lungmen_armored_car', 'lungmen_armored_car_elite')):
        scales = {}
        for label, folder in (('original', original), ('elite', staging)):
            floor4.GENERATED = folder
            definition = floor4.specs()[name]
            actions = {action: [floor4.cutout(*spec) for spec in frames] for action, frames in definition.items()}
            body_width = None
            if name == 'lungmen_helicopter':
                actions, _, body_width = floor4.helicopter_frames()
            else:
                actions['move'] = [floor4.primary_body(frame, index) for index, frame in enumerate(actions['move'])]
                for action in ('idle', 'attack'):
                    actions[action] = [floor4.isolated_vehicle_body(frame) for frame in actions[action]]
            density = floor4.HELICOPTER_DENSITY if name == 'lungmen_helicopter' else 1
            basis = actions['move'][0]
            box = basis.getchannel('A').getbbox()
            scale = 50 * density / (body_width if body_width is not None else box[2] - box[0])
            scales[label] = (scale, actions)
        floor4.GENERATED = original
        scale, actions = scales['elite']
        drift = abs(scale / scales['original'][0] - 1)
        if drift > 0.02:
            raise ValueError('%s elite scale drifts %.3f from Floor 4' % (name, drift))
        scale = scales['original'][0]
        size = 96 * (floor4.HELICOPTER_DENSITY if name == 'lungmen_helicopter' else 1)
        offset = 15 * (floor4.HELICOPTER_DENSITY if name == 'lungmen_helicopter' else 1)
        anchor_y = size // 2 + offset
        colours = 96 if name == 'lungmen_helicopter' else 32
        swatch = Image.new('RGB', (sum(frame.width for frames in actions.values() for frame in frames), max(frame.height for frames in actions.values() for frame in frames)))
        x = 0
        for frames in actions.values():
            for frame in frames:
                swatch.paste(frame.convert('RGB'), (x, 0))
                x += frame.width
        palette = swatch.quantize(colors=colours, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        packed = {}
        for action, frames in actions.items():
            cells = []
            for frame in frames:
                cx, foot = floor4.anchor(frame)
                resized = frame.resize((round(frame.width * scale), round(frame.height * scale)), Image.Resampling.NEAREST)
                rgba = resized.convert('RGB').quantize(palette=palette, dither=Image.Dither.NONE).convert('RGBA')
                rgba.putalpha(resized.getchannel('A'))
                pixels = np.array(rgba)
                pixels[pixels[:, :, 3] == 0, :3] = 0
                cell = np.zeros((size, size, 4), 'uint8')
                left = round(size // 2 - cx * scale)
                top = round(anchor_y - foot * scale)
                bbox = Image.fromarray(pixels).getbbox()
                if bbox and not (0 <= left + bbox[0] < left + bbox[2] <= size and 0 <= top + bbox[1] < top + bbox[3] <= size):
                    raise ValueError('Clipping %s/%s' % (name, action))
                target = Image.fromarray(cell)
                target.alpha_composite(Image.fromarray(pixels), (left, top))
                cells.append(drop_isolated(np.array(target)))
            packed[action] = cells
        speeds = {action: (10.0 if action != 'idle' else 8.0) for action in packed}
        loops = {action: not action.startswith(('down', 'attack')) for action in packed}
        hashes = write_frames(source_name, packed, (size, size), speeds, loops)
        report[source_name] = {'source': 'art_source/generated/floor5/enemies/%s.png' % source_name,
                               'source_sha256': sha(SOURCE / ('enemies/%s.png' % source_name)),
                               'crop_logic': '_tools/assets/pack_floor4_enemies.py (%s)' % name, 'scale': scale,
                               'scale_drift_vs_floor4': drift, 'frame_px': [size, size], 'anchor_px': [size // 2, anchor_y],
                               'sha256': hashes}
    shutil.rmtree(staging, ignore_errors=True)


# ----------------------------------------------------------------------------- QA

def qa(report):
    failures = []
    PREVIEW.mkdir(parents=True, exist_ok=True)
    static = np.array(Image.open(TEXTURE / 'wasteland_static.png').convert('RGB')).astype(int)
    seams = {}
    for row, name in enumerate(STATIC_ROWS):
        if name in WALL_ROWS:
            continue
        edge = []
        inner = []
        for a in range(8):
            for b in range(8):
                left = static[row * 16:row * 16 + 16, a * 16:a * 16 + 16]
                right = static[row * 16:row * 16 + 16, b * 16:b * 16 + 16]
                edge.append(np.abs(left[:, 15] - right[:, 0]).sum(1).mean())
                inner.append(np.abs(left[:, 7] - left[:, 8]).sum(1).mean())
        seams[name] = {'mean_edge_delta': round(float(np.mean(edge)), 2), 'mean_inner_delta': round(float(np.mean(inner)), 2)}
        if np.mean(edge) > np.mean(inner) * 2.5 + 8:
            failures.append('visible seam in %s' % name)
    dynamic = np.array(Image.open(TEXTURE / 'wasteland_dynamic.png').convert('RGBA')).astype(int)
    loops = {}
    for row, (name, _, _) in enumerate(DYNAMIC_ROWS):
        frames = [dynamic[row * 16:row * 16 + 16, column * 16:column * 16 + 16] for column in range(8)]
        if any(frame[:, :, 3].sum() == 0 for frame in frames):
            failures.append('empty dynamic frame in %s' % name)
        steps = [np.abs(frames[index] - frames[(index + 1) % 8]).sum() for index in range(8)]
        loops[name] = {'wrap_delta': int(steps[7]), 'max_step_delta': int(max(steps[:7])), 'mean_step_delta': int(np.mean(steps[:7]))}
        if steps[7] > max(steps[:7]) * 1.8 + 200:
            failures.append('loop seam in %s' % name)
    for path in list(TEXTURE.rglob('*.png')):
        image = np.array(Image.open(path).convert('RGBA'))
        if not set(np.unique(image[:, :, 3])) <= {0, 255}:
            failures.append('non-binary alpha %s' % rel(path))
    report['qa'] = {'floor_seams': seams, 'dynamic_loops': loops, 'failures': failures}
    contact(report)
    print('FLOOR5_QA', 'failures=%d' % len(failures))
    for failure in failures:
        print('FLOOR5_QA_FAIL:', failure)
    return not failures


def contact(report):
    """External preview: atlas x4, dynamic strips, props, fortresses and sprite sheets."""
    sheets = [('static x4', Image.open(TEXTURE / 'wasteland_static.png').convert('RGBA'), 4),
              ('dynamic x4', Image.open(TEXTURE / 'wasteland_dynamic.png').convert('RGBA'), 4)]
    for path in sorted((TEXTURE / 'enemies').glob('*.png')):
        image = Image.open(path).convert('RGBA')
        sheets.append((path.stem + ' x2', image, 2 if image.height <= 96 else 1))
    width = max(image.width * zoom for _, image, zoom in sheets) + 20
    height = sum(image.height * zoom + 26 for _, image, zoom in sheets)
    props_row = [Image.open(TEXTURE / 'props' / (name + '.png')).convert('RGBA') for name in PROP_NAMES]
    height += max(image.height for image in props_row) * 3 + 30
    width = max(width, sum(image.width * 3 + 6 for image in props_row) + 20)
    for background, suffix in (((52, 50, 46, 255), 'dark'), ((214, 196, 150, 255), 'sand')):
        board = Image.new('RGBA', (width, height), background)
        draw = ImageDraw.Draw(board)
        y = 0
        for label, image, zoom in sheets:
            draw.text((8, y + 6), label, fill='white' if suffix == 'dark' else 'black')
            board.alpha_composite(image.resize((image.width * zoom, image.height * zoom), Image.Resampling.NEAREST), (8, y + 22))
            y += image.height * zoom + 26
        x = 8
        draw.text((8, y + 4), 'props x3', fill='white' if suffix == 'dark' else 'black')
        for image in props_row:
            board.alpha_composite(image.resize((image.width * 3, image.height * 3), Image.Resampling.NEAREST), (x, y + 22))
            x += image.width * 3 + 6
        board.convert('RGB').save(PREVIEW / ('floor5_contact_%s.png' % suffix))
    # A small tiled terrain sample proves floors and wall modules join on the real grid.
    static = Image.open(TEXTURE / 'wasteland_static.png').convert('RGBA')
    room = Image.new('RGBA', (16 * 20, 16 * 12))
    for y in range(12):
        for x in range(20):
            if y in (2, 3) and 4 <= x <= 15:
                tile = (x % 4 if x % 4 != 3 else 5, 4) if y == 3 else (x % 2, 8)
            elif y in (8, 9) and 2 <= x <= 7:
                tile = (x % 3, 5) if y == 9 else (2 + x % 2, 8)
            elif x >= 12 and y >= 6:
                tile = ((x * 5 + y * 3) % 8, 2)
            elif y >= 10:
                tile = ((x * 3 + y) % 8, 7)
            else:
                tile = (((x * 7 + y * 3) % 8), 0 if (x * 11 + y * 5) % 9 else 1)
            room.alpha_composite(static.crop((tile[0] * 16, tile[1] * 16, tile[0] * 16 + 16, tile[1] * 16 + 16)), (x * 16, y * 16))
    room.resize((room.width * 3, room.height * 3), Image.Resampling.NEAREST).convert('RGB').save(PREVIEW / 'floor5_terrain_sample.png')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--qa', action='store_true', help='Run the QA report and previews after packing')
    parser.add_argument('--qa-only', action='store_true', help='Only QA existing runtime assets')
    args = parser.parse_args()
    PREVIEW.mkdir(parents=True, exist_ok=True)
    report = json.loads(MANIFEST.read_text(encoding='utf-8')) if args.qa_only and MANIFEST.exists() else {}
    if not args.qa_only:
        report = {'schema': 1, 'sources': {rel(path): sha(path) for path in sorted(SOURCE.rglob('*.png'))}}
        blend_tiles(static_tiles(report), report)
        dynamic_tiles(report)
        tileset_resource()
        props(report)
        platform_preview(report)
        for kind in ('steel', 'sandstone'):
            fortress(kind, report)
        mortar(report)
        vehicle_elite(report)
    ok = True
    if args.qa or args.qa_only:
        ok = qa(report)
    MANIFEST.write_text(json.dumps(report, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    print('FLOOR5_PACK_PASS' if ok else 'FLOOR5_PACK_QA_FAILED', 'manifest:', rel(MANIFEST))
    print('Preview:', PREVIEW)
    if not ok:
        sys.exit(1)


if __name__ == '__main__':
    main()
