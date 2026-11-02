"""Bake enemy sprite sheets to one texel per world pixel and rebuild jittery cycles.

python _tools/assets/refine_enemy_sprites.py [--only bake heli car rhodes centurion arts]
       [--preview-dir D:/myproject/_artifacts/enemy_refine]

High-density originals are snapshotted once into art_source/sources/enemy_hd/ and
every run rebuilds from that snapshot, so the tool is idempotent. After rerunning an
older pack_* tool that writes HD sheets into resources/, delete the matching
snapshot and rerun this tool to bake again.

Baking: each output pixel covers its exact source footprint (anchor-preserving
mapping, so world placement is unchanged); coverage >= 40% keeps the pixel, edge
blocks favour the dark outline, interiors use the median colour, then the sheet's
own palette locks colours. Configs that scaled the HD art at runtime switch to
visual_scale 1.0 with the offset converted into world pixels.
"""
from pathlib import Path
import argparse
import re
import shutil
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TEX = ROOT / 'resources/texture'
HD = ROOT / 'art_source/sources/enemy_hd'
ANIM = ROOT / 'resources/animation'
PREVIEW = ROOT.parent / '_artifacts/enemy_refine'

RHODES_HAIR = ['', '_hair_dark_blue', '_hair_dark_brown', '_hair_dark_gray', '_hair_pale_yellow', '_hair_pink']
## (texture relative to resources/texture, HD cell px, runtime scale the HD art used)
BAKE = [('floor3/%s.png' % n, 128, 0.25) for n in (
    'sarkaz_archer', 'sarkaz_blade', 'sarkaz_caster', 'sarkaz_greatsword', 'sarkaz_mortar',
    'sarkaz_shieldman', 'drone_baoling', 'drone_weilong', 'drone_yaoguai')]
BAKE += [('floor2/reunion_mortar.png', 128, 0.25)]
BAKE += [('floor4/enemies/rhodes_reserve_%s%s_%s.png' % (unit, hair, action), 256, 0.365625)
         for unit in ('caster', 'sniper') for hair in RHODES_HAIR for action in ('move', 'attack', 'down')]
BAKE += [('floor4/enemies/lungmen_police_%s_%s.png' % (unit, action), 64, 0.9)
         for unit in ('melee', 'ranged') for action in ('move', 'attack', 'down')]
BAKE += [('floor5/enemies/lungmen_police_mortar_%s.png' % action, 64, 0.9)
         for action in ('move', 'attack', 'recover', 'idle', 'down')]
BOSS_SCALE = 23.4 * 1.25 / 64.0 ## Chen / Hoshiguma / operator bosses: 29.25 px visible body from 64 px art.
BAKE += [('floor4/bosses/boss_%s_%s.png' % (boss, action), 256, BOSS_SCALE)
         for boss, actions in (('chen', ('attack_back', 'attack_front', 'attack_left', 'attack_right', 'down', 'move_back',
                                         'move_front', 'move_front_left', 'move_left', 'move_right')),
                               ('hoshiguma', ('attack_back', 'attack_front', 'attack_left', 'attack_right', 'down',
                                              'move_back', 'move_front', 'move_left', 'move_right')))
         for action in actions]
BAKE += [('floor4/enemies/heisuo_%s_%s.png' % (action, side), 160, 0.65)
         for action in ('down', 'move', 'slash', 'thrust') for side in ('back', 'front', 'side')]
## Uncentred operator sheets: HD offset (-96, -144) becomes OPERATOR_OFFSET world px.
OPERATOR_OFFSET = (-44, -66)
OPERATOR_BAKE = [('operator_bosses/%s/%s_%s.png' % (boss, action, side), 192, BOSS_SCALE)
                 for boss in ('angelina', 'exusiai', 'eyjafjalla', 'texas')
                 for action in ('idle', 'move', 'attack', 'skill', 'down') for side in ('right', 'left')]
## Configs drawing a baked sheet at a different scale than it was baked at: new world offset.
BAKE_CONFIG_EXCEPTIONS = {'chapter4_heisuo': 'Vector2(0, -13)'}


# ============================================================================
# Snapshot and generic baking
# ============================================================================

def save_png(array, path):
    """An open Godot editor briefly locks textures while reimporting; retry the write."""
    import time
    for attempt in range(20):
        try:
            Image.fromarray(array).save(path, optimize=True)
            return
        except OSError:
            if attempt == 19:
                raise
            time.sleep(0.5)


def hd_source(rel, cell):
    """Return the preserved HD sheet; first run snapshots the runtime original."""
    target = HD / rel
    if not target.exists():
        runtime = TEX / rel
        image = Image.open(runtime)
        if image.height % cell or image.width % cell:
            raise ValueError('Runtime sheet is not an HD %dpx grid: %s' % (cell, runtime))
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(runtime, target)
    return Image.open(target).convert('RGBA')


def baked_cell(cell, scale):
    """Even output cell so the centred sprite keeps an integer pixel grid."""
    size = int(round(cell * scale))
    return size + (size % 2)


def sheet_palette(image, colors=48):
    data = np.array(image)
    rgb = np.where(data[:, :, 3:4] >= 128, data[:, :, :3], 0).astype(np.uint8)
    used = data[:, :, 3] >= 128
    if not used.any():
        return None
    swatch = Image.fromarray(rgb[used].reshape(1, -1, 3))
    quant = swatch.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    count = len(set(np.array(quant).ravel().tolist()))
    return np.array(quant.getpalette()[:count * 3], np.float32).reshape(-1, 3)


def lock_palette(frame, palette):
    if palette is None:
        return frame
    live = frame[:, :, 3] > 0
    if not live.any():
        return frame
    pixels = frame[live, :3].astype(np.float32)
    nearest = ((pixels[:, None, :] - palette[None]) ** 2).sum(2).argmin(1)
    frame[live, :3] = palette[nearest].astype(np.uint8)
    return frame


def bake_frame(source, scale, out_size, offset=(0.0, 0.0), new_offset=(0, 0), palette=None):
    """Area-sample one centred HD cell into out_size world pixels.

    Output pixel i covers world [i - out/2 + new_off, i + 1 - out/2 + new_off];
    in HD texels that is world / scale + cell/2 - old_off.
    """
    height, width = source.shape[:2]
    return area_sample(source, scale, (out_size, out_size),
                       (width / 2 - offset[0], height / 2 - offset[1]),
                       (out_size / 2 - new_offset[0], out_size / 2 - new_offset[1]), palette)


def area_sample(source, scale, out_wh, src_origin, dst_origin, palette=None):
    """Output pixel i spans source [(i - dst)/scale + src, (i + 1 - dst)/scale + src]."""
    height, width = source.shape[:2]
    alpha = source[:, :, 3] >= 128
    rgb = source[:, :, :3].astype(np.float32)
    luma = rgb @ np.array([0.299, 0.587, 0.114], np.float32)
    out_w, out_h = out_wh
    result = np.zeros((out_h, out_w, 4), np.uint8)
    xs = (np.arange(out_w + 1) - dst_origin[0]) / scale + src_origin[0]
    ys = (np.arange(out_h + 1) - dst_origin[1]) / scale + src_origin[1]
    for j in range(out_h):
        y0, y1 = int(np.floor(ys[j])), int(np.ceil(ys[j + 1]))
        y0, y1 = max(0, y0), min(height, max(y1, y0 + 1))
        if y0 >= y1:
            continue
        for i in range(out_w):
            x0, x1 = int(np.floor(xs[i])), int(np.ceil(xs[i + 1]))
            x0, x1 = max(0, x0), min(width, max(x1, x0 + 1))
            if x0 >= x1:
                continue
            mask = alpha[y0:y1, x0:x1]
            coverage = mask.mean()
            if coverage < 0.4:
                continue
            colors = rgb[y0:y1, x0:x1][mask]
            lights = luma[y0:y1, x0:x1][mask]
            keep = max(1, len(lights) // 3)
            if coverage < 0.95:
                # Silhouette blocks keep the authored dark outline.
                chosen = colors[np.argsort(lights)[:keep]].mean(0)
            elif lights.max() - lights.min() > 90:
                chosen = colors[np.argsort(np.abs(lights - np.median(lights)))[:keep]].mean(0)
            else:
                chosen = np.median(colors, 0)
            result[j, i, :3] = chosen
            result[j, i, 3] = 255
    return lock_palette(result, palette)


def drop_orphans(frame):
    """Remove single pixels with no 8-neighbour; they flicker between frames."""
    live = frame[:, :, 3] > 0
    padded = np.pad(live, 1)
    count = sum(padded[1 + dy:1 + dy + live.shape[0], 1 + dx:1 + dx + live.shape[1]]
                for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx)
    frame[live & (count == 0)] = 0
    return frame


def bake_sheet(rel, cell, scale, offset=(0.0, 0.0)):
    source = hd_source(rel, cell)
    data = np.array(source)
    out = baked_cell(cell, scale)
    new_offset = (int(round(offset[0] * scale)), int(round(offset[1] * scale)))
    palette = sheet_palette(source)
    cols, rows = source.width // cell, source.height // cell
    sheet = np.zeros((rows * out, cols * out, 4), np.uint8)
    for row in range(rows):
        for col in range(cols):
            frame = bake_frame(data[row * cell:(row + 1) * cell, col * cell:(col + 1) * cell],
                               scale, out, offset, new_offset, palette)
            sheet[row * out:(row + 1) * out, col * out:(col + 1) * out] = drop_orphans(frame)
    save_png(sheet, TEX / rel)
    return out


def bake_uncentred(rel, cell, scale, hd_offset_px, world_offset):
    """centered=false sheets: texel u draws at (u + hd_offset) * scale; baked at u' + world_offset."""
    source = hd_source(rel, cell)
    data = np.array(source)
    out = baked_cell(cell, scale)
    palette = sheet_palette(source)
    cols, rows = source.width // cell, source.height // cell
    sheet = np.zeros((rows * out, cols * out, 4), np.uint8)
    src_origin = (-hd_offset_px[0], -hd_offset_px[1])
    dst_origin = (-world_offset[0], -world_offset[1])
    for row in range(rows):
        for col in range(cols):
            frame = area_sample(data[row * cell:(row + 1) * cell, col * cell:(col + 1) * cell],
                                scale, (out, out), src_origin, dst_origin, palette)
            sheet[row * out:(row + 1) * out, col * out:(col + 1) * out] = drop_orphans(frame)
    save_png(sheet, TEX / rel)
    return out


# ============================================================================
# Resource rewrites
# ============================================================================

def texture_ids(text):
    return {m.group(2): m.group(1) for m in re.finditer(
        r'\[ext_resource type="Texture2D"[^\]]*path="res://resources/texture/([^"]+)" id="([^"]+)"\]', text)}


def rewrite_regions(frames_path, cells):
    """Map grid-aligned AtlasTexture regions of baked textures to the new grid."""
    text = frames_path.read_text(encoding='utf-8')
    ids = texture_ids(text)

    def repl(match):
        rel = ids.get(match.group(1))
        if rel not in cells:
            return match.group(0)
        old, new = cells[rel]
        x, y, w, h = [float(v) for v in match.group(2).split(',')]
        if w == new and h == new:
            return match.group(0)
        if w != old or h != old or x % old or y % old:
            raise ValueError('Region off the %d grid in %s' % (old, frames_path))
        return 'atlas = ExtResource("%s")\nregion = Rect2(%d, %d, %d, %d)' % (
            match.group(1), x / old * new, y / old * new, new, new)

    updated = re.sub(r'atlas = ExtResource\("([^"]+)"\)\s*region = Rect2\(([^)]+)\)', repl, text)
    if updated != text:
        frames_path.write_text(updated, encoding='utf-8', newline='\n')
    return set(ids.values())


def frames_textures(frames_res):
    path = ROOT / frames_res.replace('res://', '')
    return set(texture_ids(path.read_text(encoding='utf-8')).values())


def configs():
    for path in sorted(list((ROOT / 'resources/enemies').rglob('*.tres')) + list((ROOT / 'resources/config').glob('*.tres'))):
        text = path.read_text(encoding='utf-8')
        match = re.search(r'type="SpriteFrames" path="(res://[^"]+)"', text)
        if match and 'visual_scale' in text:
            yield path, text, match.group(1)


def normalize_configs(scales, overrides=None):
    """visual_scale -> 1.0 for configs whose frames were baked; offsets to world px."""
    overrides = overrides or {}
    changed = []
    for path, text, frames in configs():
        textures = frames_textures(frames)
        hits = {scales[t] for t in textures if t in scales}
        if not hits:
            continue
        if len(hits) != 1:
            raise ValueError('Mixed bake scales in ' + str(path))
        bake = hits.pop()
        current = float(re.search(r'visual_scale = ([\d.]+)', text).group(1))
        if current == 1.0:
            continue
        if path.stem in BAKE_CONFIG_EXCEPTIONS:
            text = re.sub(r'visual_scale = [\d.]+', 'visual_scale = 1.0', text)
            text = re.sub(r'visual_offset = Vector2\([^)]*\)', 'visual_offset = ' + BAKE_CONFIG_EXCEPTIONS[path.stem], text)
            path.write_text(text, encoding='utf-8', newline='\n')
            changed.append(path.name)
            continue
        if abs(current - bake) > 1e-6:
            raise ValueError('%s uses visual_scale %s but sheet baked at %s' % (path.name, current, bake))
        text = re.sub(r'visual_scale = [\d.]+', 'visual_scale = 1.0', text)
        offset = re.search(r'visual_offset = Vector2\(([-\d.]+), ([-\d.]+)\)', text)
        if offset:
            ox, oy = (int(round(float(v) * bake)) for v in offset.groups())
            text = text.replace(offset.group(0), 'visual_offset = Vector2(%d, %d)' % (ox, oy))
        for key, value in overrides.get(path.stem, {}).items():
            text = re.sub(r'%s = [^\n]+' % key, '%s = %s' % (key, value), text)
        path.write_text(text, encoding='utf-8', newline='\n')
        changed.append(path.name)
    return changed


def hd_offset(rel):
    """HD-texel visual_offset the configs used with this sheet (base Enemy sheets: none)."""
    if '/rhodes_reserve_' in rel:
        return (0.0, -32.0)
    if '/lungmen_police_' in rel:
        return (0.0, -13.0)
    if rel.startswith('floor4/bosses/'):
        return (0.0, -32.0)
    return (0.0, 0.0)


def run_bake():
    cells, scales = {}, {}
    for rel, cell, scale in BAKE:
        cells[rel] = (cell, bake_sheet(rel, cell, scale, hd_offset(rel)))
        scales[rel] = scale
    for rel, cell, scale in OPERATOR_BAKE:
        cells[rel] = (cell, bake_uncentred(rel, cell, scale, (-96.0, -144.0), OPERATOR_OFFSET))
        scales[rel] = scale
    touched = []
    for frames_path in sorted(ANIM.rglob('*.tres')):
        text = frames_path.read_text(encoding='utf-8')
        if any(('res://resources/texture/' + rel) in text for rel in cells):
            rewrite_regions(frames_path, cells)
            touched.append(frames_path.name)
    changed = normalize_configs(scales)
    add_boss_portraits()
    print('BAKED', len(cells), 'sheets;', len(touched), 'frame resources;', 'configs:', ', '.join(changed) or 'none')


def add_boss_portraits():
    """Dialogue portraits keep HD detail: upper 55% of the HD front frame as a `portrait` animation."""
    for boss in ('chen', 'hoshiguma'):
        hd = hd_source('floor4/bosses/boss_%s_move_front.png' % boss, 256).crop((0, 0, 256, 256))
        box = hd.getbbox()
        top = (box[0], box[1], box[2], box[1] + int(np.ceil((box[3] - box[1]) * 0.55)))
        save_png(np.array(hd.crop(top)), TEX / ('floor4/bosses/boss_%s_portrait.png' % boss))
        path = ANIM / ('floor4/boss_%s_frames.tres' % boss)
        text = path.read_text(encoding='utf-8')
        if '&"portrait"' in text:
            continue
        ext = '[ext_resource type="Texture2D" path="res://resources/texture/floor4/bosses/boss_%s_portrait.png" id="portrait"]\n' % boss
        first_sub = text.index('[sub_resource')
        text = text[:first_sub] + ext + '\n' + text[first_sub:]
        entry = '{"frames": [{"duration": 1.0, "texture": ExtResource("portrait")}], "loop": false, "name": &"portrait", "speed": 1.0}'
        closing = text.rstrip().rindex(']')
        text = text[:closing].rstrip() + ', ' + entry + ']\n'
        path.write_text(text, encoding='utf-8', newline='\n')


# ============================================================================
# Shared frame-sheet writing
# ============================================================================

def floor4_packer():
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import pack_floor4_enemies as packer
    packer.GENERATED_MODE = True
    return packer


def write_frames(res_path, tex_dir, name, actions, cell, speeds, loops):
    """One horizontal sheet per action plus a SpriteFrames resource (stable ids)."""
    lines = ['[gd_resource type="SpriteFrames" format=3]', '']
    for action in actions:
        lines.append('[ext_resource type="Texture2D" path="res://resources/texture/%s/%s_%s.png" id="%s"]'
                     % (tex_dir, name, action, action))
    for action, frames in actions.items():
        sheet = np.zeros((cell, cell * len(frames), 4), np.uint8)
        for index, frame in enumerate(frames):
            sheet[:, index * cell:(index + 1) * cell] = frame
        save_png(sheet, TEX / tex_dir / ('%s_%s.png' % (name, action)))
        for index in range(len(frames)):
            lines += ['', '[sub_resource type="AtlasTexture" id="%s_%d"]' % (action, index),
                      'atlas = ExtResource("%s")' % action,
                      'region = Rect2(%d, 0, %d, %d)' % (index * cell, cell, cell)]
    lines += ['', '[resource]', 'animations = [']
    entries = []
    for action, frames in actions.items():
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %.1f}' % (
            ', '.join('{"duration": 1.0, "texture": SubResource("%s_%d")}' % (action, i) for i in range(len(frames))),
            'true' if loops.get(action, False) else 'false', action, speeds.get(action, 10.0)))
    lines += [',\n'.join(entries), ']', '']
    (ROOT / res_path).write_text('\n'.join(lines), encoding='utf-8', newline='\n')


def set_config(stem, values):
    path = next(p for p in list((ROOT / 'resources/enemies').rglob(stem + '.tres')) + list((ROOT / 'resources/config').glob(stem + '.tres')))
    text = path.read_text(encoding='utf-8')
    for key, value in values.items():
        if value is None:
            text = re.sub(r'\n%s = [^\n]+' % key, '', text)
        elif re.search(r'^%s = ' % key, text, re.M):
            text = re.sub(r'^%s = [^\n]+' % key, '%s = %s' % (key, value), text, flags=re.M)
        else:
            text = text.rstrip('\n') + '\n%s = %s\n' % (key, value)
    path.write_text(text, encoding='utf-8', newline='\n')


def preview(name, actions, zoom=4):
    PREVIEW.mkdir(parents=True, exist_ok=True)
    rows = list(actions.values())
    cell = rows[0][0].shape[0]
    width = max(len(r) for r in rows) * cell
    canvas = Image.new('RGBA', (width, cell * len(rows)), (88, 108, 92, 255))
    for r, frames in enumerate(rows):
        for c, frame in enumerate(frames):
            canvas.alpha_composite(Image.fromarray(frame), (c * cell, r * cell))
    canvas.resize((canvas.width * zoom, canvas.height * zoom), Image.NEAREST).save(PREVIEW / (name + '.png'))


# ============================================================================
# Rhodes melee / heavy: restore the cropped legs, one uniform scale
# ============================================================================

RHODES_CELL = 56
RHODES_FOOT = 14 ## foot row sits RHODES_FOOT px below the cell centre; config offset is its negative.
RHODES_HEIGHT = 25 ## standing world height after the legs are restored.
## per unit: (fraction of the HD crouch height where the thighs begin, leg stretch)
RHODES_LEGS = {'rhodes_reserve_melee': (0.64, 1.6), 'rhodes_reserve_defender': (0.6, 1.95)}


def drop_specks(frame, size=4):
    """Remove detached components of at most `size` pixels (label remnants, dust flecks)."""
    live = frame[:, :, 3] > 0
    seen = np.zeros_like(live)
    h, w = live.shape
    for y, x in zip(*np.nonzero(live)):
        if seen[y, x]:
            continue
        stack, part = [(y, x)], []
        seen[y, x] = True
        while stack:
            cy, cx = stack.pop()
            part.append((cy, cx))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and live[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
        if len(part) <= size:
            for cy, cx in part:
                frame[cy, cx] = 0
    return frame


def rhodes_hd_frames(packer, name):
    definition = packer.specs()[name]
    actions = {}
    for action, specs in definition.items():
        frames = []
        for number, box, checker in specs:
            if name == 'rhodes_reserve_defender' and action == 'move':
                # The authored walk row ended at the knees; its boots end four px lower.
                box = (box[0], box[1], box[2], box[3] + 4)
            frames.append(packer.clean_rhodes_labels(packer.cutout(number, box, checker)))
        actions[action] = frames
    return actions


def stretch_legs(frame, hip_ratio, factor):
    """Nearest-stretch the HD rows below the hip; head, torso and shield top stay authored."""
    box = frame.getbbox()
    hip = box[1] + int(round((box[3] - box[1]) * hip_ratio))
    upper = frame.crop((0, 0, frame.width, hip))
    lower = frame.crop((0, hip, frame.width, box[3]))
    lower = lower.resize((frame.width, int(round(lower.height * factor))), Image.NEAREST)
    result = Image.new('RGBA', (frame.width, hip + lower.height))
    result.paste(upper, (0, 0))
    result.paste(lower, (0, hip))
    return result


def build_rhodes():
    packer = floor4_packer()
    for name in ('rhodes_reserve_melee', 'rhodes_reserve_defender'):
        hd = rhodes_hd_frames(packer, name)
        hip, stretch = RHODES_LEGS[name]
        # Only the walk row was drawn as a deep crouch; attack rows already stand on visible legs.
        hd['move'] = [stretch_legs(f, hip, stretch) for f in hd['move']]
        # The authored sheet draws every row at one scale, so heads match across actions.
        basis = hd['move'][0].getbbox()
        scales = dict.fromkeys(hd, RHODES_HEIGHT / (basis[3] - basis[1]))
        swatch = Image.new('RGBA', (sum(f.width for fs in hd.values() for f in fs), max(f.height for fs in hd.values() for f in fs)))
        x = 0
        for frames in hd.values():
            for f in frames:
                swatch.paste(f, (x, 0))
                x += f.width
        palette = sheet_palette(swatch, 32)
        actions = {}
        for action, frames in hd.items():
            baked = []
            for frame in frames:
                cx, foot = packer.anchor(frame)
                data = np.array(frame)
                out = area_sample(data, scales[action], (RHODES_CELL, RHODES_CELL), (cx, foot),
                                  (RHODES_CELL / 2, RHODES_CELL / 2 + RHODES_FOOT), palette)
                baked.append(drop_specks(drop_orphans(out), 6))
            actions[action] = baked
        write_frames('resources/animation/floor4/%s_frames.tres' % name, 'floor4/enemies', name, actions,
                     RHODES_CELL, {'move': 10.0, 'attack': 10.0, 'down': 10.0}, {'move': True})
        preview(name, actions)
    for stem in ('chapter4_rhodes_melee', 'chapter4_rhodes_defender', 'chapter4_rhodes_elite_placeholder'):
        set_config(stem, {'visual_scale': '1.0', 'visual_width': None, 'visual_offset': 'Vector2(0, %d)' % -RHODES_FOOT})
    print('RHODES melee/defender rebuilt at %dpx cells' % RHODES_CELL)


# ============================================================================
# Helicopter: one side-view airframe, procedural high-speed rotors
# ============================================================================

HELI_CELL = 96
HELI_HUB = (52.5, 40.0) ## main rotor hub in the baked idle frame.
HELI_ROTOR = (20.5, 2.6) ## projected rotor disc radii; the disc spans the reviewed 52px silhouette.
HELI_TAIL = (80.0, 45.0) ## tail rotor centre on the fin.
HELI_FPS = 16.0
HELI_SETS = {'lungmen_helicopter': ('floor4/enemies', 'resources/animation/floor4/lungmen_helicopter_frames.tres'),
             'lungmen_helicopter_elite': ('floor5/enemies', 'resources/animation/floor5/lungmen_helicopter_elite_frames.tres')}


def baked_strip(rel, cell, scale):
    source = hd_source(rel, cell)
    data = np.array(source)
    out = baked_cell(cell, scale)
    palette = sheet_palette(source)
    return [bake_frame(data[:, k * cell:(k + 1) * cell], scale, out, palette=palette)
            for k in range(source.width // cell)], palette


def heli_airframe(frame):
    """Strip the authored (inconsistent) rotor blur; keep mast hub and tail fin."""
    body = frame.copy()
    yy, xx = np.indices(body.shape[:2])
    rotor = (yy <= 44) & (xx < 74) & ~((xx >= 48) & (xx <= 57) & (yy >= 41))
    body[rotor] = 0
    return drop_specks(body, 12)


def put(frame, x, y, color, alpha=255):
    x, y = int(round(x)), int(round(y))
    if 0 <= y < frame.shape[0] and 0 <= x < frame.shape[1]:
        if frame[y, x, 3] and alpha < 255:
            return
        frame[y, x, :3] = color
        frame[y, x, 3] = alpha


def line(frame, x0, y0, x1, y1, color, alpha=255):
    steps = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    for t in np.linspace(0.0, 1.0, steps + 1):
        put(frame, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, color, alpha)


def draw_rotor(frame, index, blur, blade, spin=33.75):
    """Translucent disc plus four strobed blades; 8 x 33.75 deg = 3/4 turn loops on 4-fold symmetry."""
    cx, cy = HELI_HUB
    rx, ry = HELI_ROTOR
    overlay = np.zeros_like(frame)
    for y in range(int(cy - ry - 1), int(cy + ry + 2)):
        for x in range(int(cx - rx - 1), int(cx + rx + 2)):
            if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                put(overlay, x, y, blur, 70)
    base = np.radians(index * spin)
    for k in range(4):
        angle = base + k * np.pi / 2
        ghost = angle - np.radians(14)
        line(overlay, cx, cy, cx + rx * np.cos(ghost), cy + ry * np.sin(ghost), blur, 150)
        line(overlay, cx, cy, cx + rx * np.cos(angle), cy + ry * np.sin(angle), blade, 255)
    line(overlay, cx - 1, cy, cx + 1, cy, blade, 255)
    line(overlay, cx, cy, cx, 43, blade, 255)
    # Tail rotor faces the viewer: a small vertical disc with a turning blade.
    tx, ty = HELI_TAIL
    for y in range(int(ty) - 3, int(ty) + 4):
        for x in range(int(tx) - 2, int(tx) + 3):
            if ((x - tx) / 2.5) ** 2 + ((y - ty) / 3.5) ** 2 <= 1.0:
                put(overlay, x, y, blur, 60)
    tail = np.radians(index * 67.5)
    line(overlay, tx - 2.5 * np.cos(tail), ty - 3.5 * np.sin(tail), tx + 2.5 * np.cos(tail), ty + 3.5 * np.sin(tail), blade, 255)
    # Blades pass behind the cabin roof only where the body is opaque below the hub.
    under = frame[:, :, 3] > 0
    paint = (overlay[:, :, 3] > 0) & ~(under & (np.indices(under.shape)[0] > cy + 1))
    result = frame.copy()
    solid = paint & (overlay[:, :, 3] == 255)
    result[solid] = overlay[solid]
    soft = paint & (overlay[:, :, 3] < 255) & (frame[:, :, 3] == 0)
    result[soft] = overlay[soft]
    return result


def muzzle_layers(attack_frames, base):
    """Bright warm muzzle pixels from the authored attack row, aligned to the base airframe."""
    def anchor(frame):
        live = frame[:, :, 3] > 0
        live[:45] = False
        ys, xs = np.nonzero(live)
        return xs.max(), ys.max()
    bx, by = anchor(base)
    layers = []
    for frame in attack_frames:
        ax, ay = anchor(frame)
        rgb = frame[:, :, :3].astype(int)
        warm = (frame[:, :, 3] > 0) & (rgb.mean(2) > 105) & (rgb[:, :, 0] >= rgb[:, :, 2])
        warm[:, 40:] = False
        layer = np.zeros_like(frame)
        ys, xs = np.nonzero(warm)
        for y, x in zip(ys, xs):
            put(layer, x + bx - ax, y + by - ay, frame[y, x, :3])
        layers.append(layer)
    return layers


def build_helicopters():
    for name, (tex_dir, frames_res) in HELI_SETS.items():
        strips = {}
        for action in ('idle', 'attack', 'down'):
            strips[action], palette = baked_strip('%s/%s_%s.png' % (tex_dir, name, action), 384, 0.25)
        hd_source('%s/%s_move.png' % (tex_dir, name), 384)
        base = heli_airframe(strips['idle'][0])
        live = base[:, :, 3] > 0
        rgb = base[live, :3].astype(int)
        blade = tuple(int(v) for v in rgb[rgb.sum(1).argmin()])
        blur = (168, 174, 186)
        flashes = muzzle_layers(strips['attack'], base)
        actions = {'idle': [], 'attack': [], 'move': [], 'down': []}
        for index in range(8):
            frame = draw_rotor(base, index, blur, blade)
            actions['idle'].append(frame)
            actions['move'].append(frame)
            shot = frame.copy()
            mask = flashes[index][:, :, 3] > 0
            shot[mask] = flashes[index][mask]
            actions['attack'].append(shot)
        actions['down'] = [drop_specks(drop_orphans(f), 3) for f in strips['down']]
        write_frames(frames_res, tex_dir, name, actions, HELI_CELL,
                     {'idle': HELI_FPS, 'move': HELI_FPS, 'attack': 10.0, 'down': 10.0},
                     {'idle': True, 'move': True})
        preview(name, actions)
    set_config('chapter4_helicopter', {'visual_scale': '1.0', 'visual_offset': 'Vector2(0, -15)'})
    print('HELICOPTER airframes rebuilt with procedural rotors')


# ============================================================================
# Armored car: one chassis, turning wheels, suspension, dust and recoil
# ============================================================================

CAR_SETS = {'lungmen_armored_car': ('floor4/enemies', 'resources/animation/floor4/lungmen_armored_car_frames.tres'),
            'lungmen_armored_car_elite': ('floor5/enemies', 'resources/animation/floor5/lungmen_armored_car_elite_frames.tres')}
CAR_WHEEL_TOP = 54 ## rows from here down are wheels and never bob.


def strip(rel, cell):
    data = np.array(hd_source(rel, cell))
    return [data[:, k * cell:(k + 1) * cell].copy() for k in range(data.shape[1] // cell)]


def body_anchor(frame):
    """Rear-most and lowest dark chassis pixel; dust and smoke stay attached to it."""
    rgb = frame[:, :, :3].astype(int)
    dark = (frame[:, :, 3] > 0) & (rgb.mean(2) < 60)
    ys, xs = np.nonzero(dark)
    return xs.max(), ys.max()


def wheel_hubs(frame):
    rgb = frame[:, :, :3].astype(int)
    bright = (frame[:, :, 3] > 0) & (rgb.mean(2) > 62)
    bright[:CAR_WHEEL_TOP] = False
    hubs = []
    for y, x in zip(*np.nonzero(bright)):
        for hub in hubs:
            if abs(hub[0] / hub[2] - x) <= 3 and abs(hub[1] / hub[2] - y) <= 3:
                hub[0] += x
                hub[1] += y
                hub[2] += 1
                break
        else:
            hubs.append([x, y, 1])
    return [(int(round(hx / n)), int(round(hy / n))) for hx, hy, n in hubs]


def turn_wheels(frame, hubs, quarter):
    """Rotate each 5x5 hub patch by quarter turns (exact on the pixel grid)."""
    result = frame.copy()
    for cx, cy in hubs:
        patch = frame[cy - 2:cy + 3, cx - 2:cx + 3]
        if patch.shape[:2] != (5, 5):
            continue
        turned = np.rot90(patch, -quarter)
        keep = (patch[:, :, 3] > 0) & (turned[:, :, 3] > 0)
        region = result[cy - 2:cy + 3, cx - 2:cx + 3]
        region[keep] = turned[keep]
    return result


def shift_rows(frame, top, bottom, dx, dy, left=0, right=None):
    """Move a rectangular slab by (dx, dy) over the frame; uncovered pixels clear."""
    right = frame.shape[1] if right is None else right
    slab = frame[top:bottom, left:right].copy()
    result = frame.copy()
    result[top:bottom, left:right][slab[:, :, 3] > 0] = 0
    ys, xs = np.nonzero(slab[:, :, 3] > 0)
    for y, x in zip(ys, xs):
        ny, nx = top + y + dy, left + x + dx
        if 0 <= ny < frame.shape[0] and 0 <= nx < frame.shape[1]:
            result[ny, nx] = slab[y, x]
    return result


def lifted(frames, base, select):
    """Copy selected authored pixels (dust, flash, smoke) into base-frame coordinates."""
    bx, by = body_anchor(base)
    layers = []
    for frame in frames:
        ax, ay = body_anchor(frame)
        mask = select(frame)
        layer = np.zeros_like(frame)
        for y, x in zip(*np.nonzero(mask)):
            put(layer, x + bx - ax, y + by - ay, frame[y, x, :3])
        layers.append(layer)
    return layers


def over(frame, layer, behind=False):
    result = frame.copy()
    mask = layer[:, :, 3] > 0
    if behind:
        mask &= frame[:, :, 3] == 0
    result[mask] = layer[mask]
    return result


def build_cars():
    for name, (tex_dir, frames_res) in CAR_SETS.items():
        source = {action: strip('%s/%s_%s.png' % (tex_dir, name, action), 96) for action in ('idle', 'attack', 'move')}
        base = drop_specks(source['idle'][0].copy(), 6)
        hubs = wheel_hubs(base)
        bx, _ = body_anchor(base)

        def dust(frame):
            rgb = frame[:, :, :3].astype(int)
            neutral = (rgb.max(2) - rgb.min(2) <= 40) & (rgb.mean(2) >= 65) & (frame[:, :, 3] > 0)
            neutral[:45] = False
            neutral[:, :body_anchor(frame)[0] - 8] = False
            return neutral

        def muzzle(frame):
            rgb = frame[:, :, :3].astype(int)
            pale = (frame[:, :, 3] > 0) & (rgb.mean(2) >= 80)
            pale[34:] = False
            pale[:, 37:] = False
            return pale

        dusts = lifted(source['move'], base, dust)
        flashes = lifted(source['attack'], base, muzzle)
        actions = {'idle': [], 'attack': [], 'move': []}
        for index in range(8):
            idle = base if index not in (4, 5) else shift_rows(base, 0, CAR_WHEEL_TOP, 0, 1)
            actions['idle'].append(idle)
            moving = turn_wheels(base, hubs, index % 4)
            if index % 4 in (1, 2):
                moving = shift_rows(moving, 0, CAR_WHEEL_TOP, 0, 1)
            actions['move'].append(over(moving, dusts[index], behind=True))
            firing = base if index > 1 else shift_rows(base, 24, 32, 1, 0, 36, 60)
            actions['attack'].append(over(firing, flashes[index], behind=True))
        write_frames(frames_res, tex_dir, name, actions, 96,
                     {'idle': 8.0, 'attack': 10.0, 'move': 10.0}, {'idle': True, 'move': True})
        preview(name, actions)
    print('ARMORED CAR rebuilt from one chassis')


# ============================================================================
# Centurion: 8-frame walks and a breathing sword-planted idle (row 1)
# ============================================================================

CENT = 64
CENT_DIRS = ('front', 'back', 'left', 'right') ## row-0 contact pairs (0,1) (2,3) (4,5) (6,7).
CENT_PLANT = 9 ## authored sword-planted frame used for idle.
CENT_HIP = 0.62
CENT_CHEST = 0.42
CENT_WALK_FPS = 14.0
CENT_IDLE_FPS = 5.0
CENT_IDLE_BREATH = (0, 0, 1, 1, 1, 1, 0, 0) ## head and shoulders sink 1px, then rise.


def shift_upper(frame, cut, dy):
    """Move rows above `cut` by dy; rising duplicates the seam row so no gap opens."""
    out = frame.copy()
    upper = frame[:cut].copy()
    out[:cut - 1 if dy < 0 else cut] = 0
    for y in range(cut):
        ny = y + dy
        if 0 <= ny < frame.shape[0]:
            mask = upper[y, :, 3] > 0
            out[ny, mask] = upper[y, mask]
    return out


def passing_pose(a, b, cut):
    """Legs where both contact poses overlap, widened 1px: the feet pass under the body."""
    result = a.copy()
    la, lb = a[cut:, :, 3] > 0, b[cut:, :, 3] > 0
    both = la & lb
    grow = both.copy()
    grow[:, 1:] |= both[:, :-1]
    grow[:, :-1] |= both[:, 1:]
    legs = np.zeros_like(a[cut:])
    legs[lb] = b[cut:][lb]
    legs[la] = a[cut:][la]
    legs[~(grow & (la | lb))] = 0
    result[cut:] = legs
    return result


def cent_cut(frame, ratio):
    ys = np.flatnonzero(frame[:, :, 3].any(1))
    return ys[0] + int((ys[-1] - ys[0]) * ratio)


def centurion_row(row0):
    frames = []
    for d in range(4):
        a, b = row0[2 * d], row0[2 * d + 1]
        cut = cent_cut(a, CENT_HIP)
        p1, p2 = passing_pose(a, b, cut), passing_pose(b, a, cut)
        frames += [a, shift_upper(a, cut, 1), shift_upper(p1, cut, -1), p1,
                   b, shift_upper(b, cut, 1), shift_upper(p2, cut, -1), p2]
    plant = row0[CENT_PLANT]
    chest = cent_cut(plant, CENT_CHEST)
    frames += [plant if dy == 0 else shift_upper(plant, chest, dy) for dy in CENT_IDLE_BREATH]
    return frames


def cent_frames_text(header, texture_line, animations):
    """SpriteFrames text: row-0 ids f0..f15 stay, row-1 frames are r1_<n>."""
    lines = [header, '', texture_line, '']
    for index in range(16):
        lines += ['[sub_resource type="AtlasTexture" id="f%d"]' % index, 'atlas = ExtResource("1")',
                  'region = Rect2(%d, 0, 64, 64)' % (index * CENT), '']
    for index in range(40):
        lines += ['[sub_resource type="AtlasTexture" id="r1_%d"]' % index, 'atlas = ExtResource("1")',
                  'region = Rect2(%d, 64, 64, 64)' % (index * CENT), '']
    entries = []
    for name, ids, loop, speed in animations:
        frames = ', '.join('{"duration": 1.0, "texture": SubResource("%s")}' % i for i in ids)
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %.1f}' % (frames, 'true' if loop else 'false', name, speed))
    lines += ['[resource]', 'animations = [' + ',\n'.join(entries) + ']', '']
    return '\n'.join(lines)


def walk_ids(direction):
    d = CENT_DIRS.index(direction)
    return ['r1_%d' % (d * 8 + k) for k in range(8)]


def build_centurion():
    source = hd_source('floor3/centurion.png', CENT)
    data = np.array(source)[:CENT]
    row0 = [data[:, k * CENT:(k + 1) * CENT].copy() for k in range(16)]
    row1 = centurion_row(row0)
    sheet = np.zeros((CENT * 2, CENT * len(row1), 4), np.uint8)
    sheet[:CENT, :CENT * 16] = data[:, :CENT * 16]
    for index, frame in enumerate(row1):
        sheet[CENT:, index * CENT:(index + 1) * CENT] = frame
    save_png(sheet, TEX / 'floor3/centurion.png')
    texture = '[ext_resource type="Texture2D" uid="uid://b4y6nv5rnwy0v" path="res://resources/texture/floor3/centurion.png" id="1"]'
    animations = [('charge_windup', ['f12'], False, 2.0), ('death', ['f15'], False, 2.0)]
    animations += [('move_' + d, walk_ids(d), True, CENT_WALK_FPS) for d in CENT_DIRS]
    animations += [('idle', ['r1_%d' % (32 + k) for k in range(8)], True, CENT_IDLE_FPS),
                   ('plant', ['f8', 'f9'], False, 4.0), ('slash', ['f11'], False, 4.0),
                   ('slash_windup', ['f10'], False, 3.0), ('spin', ['f13', 'f14'], True, 12.0)]
    (ANIM / 'sarkaz/enemy_sarkaz_centurion_frames.tres').write_text(cent_frames_text(
        '[gd_resource type="SpriteFrames" format=3 uid="uid://dvn2jovtj8vm2"]', texture, animations), encoding='utf-8', newline='\n')
    support = [('move', walk_ids('right'), True, CENT_WALK_FPS), ('attack', ['f11'], False, 4.0),
               ('death', ['f15'], False, 2.0)]
    (ANIM / 'sarkaz/support_sarkaz_centurion_frames.tres').write_text(cent_frames_text(
        '[gd_resource type="SpriteFrames" format=3]', texture, support), encoding='utf-8', newline='\n')
    actions = {d: row1[i * 8:(i + 1) * 8] for i, d in enumerate(CENT_DIRS)}
    actions['idle'] = row1[32:]
    preview('centurion', actions)
    print('CENTURION row 1: 4 x 8 walk + 8 idle; rerun build_centurion_phase3.py next')


# ============================================================================
# Entry
# ============================================================================

STEPS = {'bake': run_bake, 'rhodes': build_rhodes, 'heli': build_helicopters, 'car': build_cars,
         'centurion': build_centurion}


def main():
    global PREVIEW
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--only', nargs='+', choices=list(STEPS))
    parser.add_argument('--preview-dir', type=Path)
    args = parser.parse_args()
    if args.preview_dir:
        PREVIEW = args.preview_dir
    for name, step in STEPS.items():
        if not args.only or name in args.only:
            step()


if __name__ == '__main__':
    main()
