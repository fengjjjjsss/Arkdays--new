"""Rebuild jittery enemy cycles at full texture density (4 texels per world pixel).

python _tools/assets/refine_enemy_sprites.py [--only heli car rhodes centurion]
       [--preview-dir D:/myproject/_artifacts/enemy_refine]

Every sheet this tool writes keeps the sharpest density already used by the
floor-3 Sarkaz and the helicopter (DENSITY texels per world pixel, drawn at
visual_scale 1/DENSITY), so rebuilt units read as crisp as their neighbours.

Sources: the helicopter and the Centurion are snapshotted once into
art_source/sources/enemy_hd/ and every run rebuilds from that snapshot (the tool
is idempotent). The armored car and Rhodes melee/heavy are cut straight from the
transparent generated references through pack_floor4_enemies.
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
DENSITY = 4 ## texels per world pixel for every sheet written here.


# ============================================================================
# Shared helpers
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
    """Return the preserved source sheet; first run snapshots the runtime original."""
    target = HD / rel
    if not target.exists():
        runtime = TEX / rel
        image = Image.open(runtime)
        if image.height % cell or image.width % cell:
            raise ValueError('Runtime sheet is not a %dpx grid: %s' % (cell, runtime))
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(runtime, target)
    return Image.open(target).convert('RGBA')


def quantize_frames(frames, colors=96):
    """One shared palette per unit, binary alpha, transparent RGB cleared."""
    live = [f[f[:, :, 3] > 0, :3] for f in frames]
    pixels = np.concatenate(live)
    swatch = Image.fromarray(pixels.reshape(1, -1, 3))
    palette = swatch.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    result = []
    for frame in frames:
        rgb = Image.fromarray(np.ascontiguousarray(frame[:, :, :3]))
        mapped = np.array(rgb.quantize(palette=palette, dither=Image.Dither.NONE).convert('RGB'))
        out = np.zeros_like(frame)
        alive = frame[:, :, 3] > 0
        out[alive, :3] = mapped[alive]
        out[alive, 3] = 255
        result.append(out)
    return result


def place(image, scale, cell, anchor, target, resample=Image.Resampling.NEAREST):
    """Resize a cutout and drop it into a cell so the source `anchor` lands on `target`."""
    resized = image.resize((max(1, round(image.width * scale)), max(1, round(image.height * scale))), resample)
    data = np.array(resized)
    data[:, :, 3] = np.where(data[:, :, 3] >= 128, 255, 0)
    data[data[:, :, 3] == 0, :3] = 0
    left = round(target[0] - anchor[0] * scale)
    top = round(target[1] - anchor[1] * scale)
    ys, xs = np.nonzero(data[:, :, 3])
    if xs.size and not (0 <= left + xs.min() and left + xs.max() < cell and 0 <= top + ys.min() and top + ys.max() < cell):
        raise ValueError('Cutout clips its %dpx cell (left %d, top %d)' % (cell, left, top))
    frame = np.zeros((cell, cell, 4), np.uint8)
    frame[top + ys, left + xs] = data[ys, xs]
    return frame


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


def shifted(mask, dy, dx):
    out = np.zeros_like(mask)
    h, w = mask.shape
    out[max(0, dy):h + min(0, dy), max(0, dx):w + min(0, dx)] = mask[max(0, -dy):h + min(0, -dy), max(0, -dx):w + min(0, -dx)]
    return out


def opened(mask, radius):
    """Morphological opening with a square: strokes thinner than 2r+1 vanish."""
    core = mask.copy()
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            core &= shifted(mask, dy, dx)
    grown = core.copy()
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            grown |= shifted(core, dy, dx)
    return grown & mask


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


def preview(name, actions, zoom=1):
    PREVIEW.mkdir(parents=True, exist_ok=True)
    rows = list(actions.values())
    cell = rows[0][0].shape[0]
    width = max(len(r) for r in rows) * cell
    canvas = Image.new('RGBA', (width, cell * len(rows)), (88, 108, 92, 255))
    for r, frames in enumerate(rows):
        for c, frame in enumerate(frames):
            canvas.alpha_composite(Image.fromarray(frame), (c * cell, r * cell))
    canvas.resize((canvas.width * zoom, canvas.height * zoom), Image.NEAREST).save(PREVIEW / (name + '.png'))


def put(frame, x, y, color, alpha=255):
    x, y = int(round(x)), int(round(y))
    if 0 <= y < frame.shape[0] and 0 <= x < frame.shape[1]:
        if frame[y, x, 3] and alpha < 255:
            return
        frame[y, x, :3] = color
        frame[y, x, 3] = alpha


def line(frame, x0, y0, x1, y1, color, alpha=255, width=1):
    steps = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    for t in np.linspace(0.0, 1.0, steps + 1):
        for k in range(width):
            put(frame, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t + k, color, alpha)


# ============================================================================
# Rhodes melee / heavy: one steady pose, swinging legs, distinct shields
# ============================================================================

RHODES_CELL = 80 * DENSITY
RHODES_FOOT = 14 ## world px from the cell centre down to the foot row; config offset is its negative.
RHODES_HIP = 0.8 ## fraction of the figure height where the legs begin.
RHODES_LEG_STRETCH = 1.2 ## modest leg extension; the chibi source draws almost no legs.
RHODES_WALK = (5, 5, 3) ## texels: leg swing, foot lift, body bob.
## per unit: (standing world height, shield scale x, shield scale y)
RHODES_UNITS = {'rhodes_reserve_melee': (25.0, 0.6, 0.6), 'rhodes_reserve_defender': (27.5, 1.3, 1.15)}
RHODES_WALK_FPS = 10.0
RHODES_BEHIND_SHIELD = 0.3 ## fraction of the old plate width that hid the torso; refilled when it shrinks.


def rhodes_hd_frames(packer, name):
    definition = packer.specs()[name]
    actions = {}
    for action, specs in definition.items():
        actions[action] = [packer.clean_rhodes_labels(packer.cutout(number, box, checker)) for number, box, checker in specs]
    return actions


def stretch_legs(frame, hip_ratio, factor):
    """Nearest-stretch the source rows below the hip; head, torso and shield top stay authored."""
    box = frame.getbbox()
    hip = box[1] + int(round((box[3] - box[1]) * hip_ratio))
    upper = frame.crop((0, 0, frame.width, hip))
    lower = frame.crop((0, hip, frame.width, box[3]))
    lower = lower.resize((frame.width, int(round(lower.height * factor))), Image.NEAREST)
    result = Image.new('RGBA', (frame.width, hip + lower.height))
    result.paste(upper, (0, 0))
    result.paste(lower, (0, hip))
    return result


def components(mask):
    """Connected 4-neighbour regions of a mask, largest first, as (ys, xs) index arrays."""
    seen = np.zeros_like(mask)
    h, w = mask.shape
    parts = []
    for y, x in zip(*np.nonzero(mask)):
        if seen[y, x]:
            continue
        stack, ys, xs = [(y, x)], [], []
        seen[y, x] = True
        while stack:
            cy, cx = stack.pop()
            ys.append(cy)
            xs.append(cx)
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    stack.append((ny, nx))
        parts.append((np.array(ys), np.array(xs)))
    return sorted(parts, key=lambda part: -len(part[0]))


def shield_rect(data, reference=None):
    """Front shield: the largest neutral-grey plate (armour is darker and bluish) right of the body centre.

    With reference=(width, height) of an upright plate seen elsewhere, a plate partly hidden by an
    effect is accepted from its visible top-left corner and given the reference size."""
    live = data[:, :, 3] > 0
    rgb = data[:, :, :3].astype(int)
    plate = live & (rgb.mean(2) >= 42) & (rgb.mean(2) <= 90) & (rgb.max(2) - rgb.min(2) <= 9)
    xs_live = np.nonzero(live)[1]
    middle = (xs_live.min() + xs_live.max()) / 2.0
    for ys, xs in components(opened(plate, 2)):
        if len(ys) < live.sum() * 0.05:
            return None
        height, width = ys.max() - ys.min() + 1, xs.max() - xs.min() + 1
        figure = np.flatnonzero(live.any(1))
        # An upright plate: tall against its width and against the figure (lying poses or a slash hide it).
        upright = height >= 1.2 * width and height >= 0.45 * (figure[-1] - figure[0] + 1)
        if xs.mean() > middle and not upright and reference is not None:
            return xs.min() - 2, ys.min() - 2, xs.min() - 2 + reference[0], ys.min() - 2 + reference[1]
        if xs.mean() > middle and upright:
            pad = 2 ## the plate's dark rim sits just outside the grey face
            return (max(0, xs.min() - pad), max(0, ys.min() - pad),
                    min(data.shape[1], xs.max() + 1 + pad), min(data.shape[0], ys.max() + 1 + pad))
    return None


def resize_shield(frame, rect, sx, sy):
    """Rescale the shield plate: shrinking anchors its grip (left, middle), growing anchors left-bottom."""
    data = np.array(frame)
    left, top, right, bottom = rect
    plate = Image.fromarray(data[top:bottom, left:right])
    width, height = max(2, round(plate.width * sx)), max(2, round(plate.height * sy))
    plate = np.array(plate.resize((width, height), Image.NEAREST))
    if sx < 1.0:
        # The body continues a little behind the old plate: fill that strip with the adjacent armour tone.
        beside = data[top:bottom, max(0, left - 6):left]
        armour = beside[beside[:, :, 3] > 0]
        data[top:bottom, left:right] = 0
        if len(armour):
            data[top:bottom, left:left + int((right - left) * RHODES_BEHIND_SHIELD)] = np.append(np.median(armour[:, :3], 0).astype(np.uint8), 255)
        nx, ny = left, top + (bottom - top - height) // 2
    else:
        nx, ny = left, bottom - height
    pad_l, pad_t = max(0, -nx), max(0, -ny)
    pad_r = max(0, nx + width - data.shape[1])
    if pad_l or pad_t or pad_r:
        data = np.pad(data, ((pad_t, 0), (pad_l, pad_r), (0, 0)))
        nx, ny = nx + pad_l, ny + pad_t
    region = data[ny:ny + height, nx:nx + width]
    mask = plate[:, :, 3] > 0
    region[mask] = plate[mask]
    return Image.fromarray(data)


def walk_cycle(frame, rect):
    """8 frames from one pose: legs (below the hip, left of the shield) swing and lift, the body bobs."""
    data = np.array(frame)
    live = data[:, :, 3] > 0
    ys = np.flatnonzero(live.any(1))
    top, foot = ys[0], ys[-1]
    hip = top + int((foot - top) * RHODES_HIP)
    yy, xx = np.indices(live.shape)
    # Pale pixels (the blade held across the hips) stay with the body instead of swinging.
    pale = data[:, :, :3].astype(int).mean(2) > 100
    legs = live & (yy >= hip) & (xx < rect[0]) & ~pale
    body = live & ~legs
    lx = np.nonzero(legs)[1]
    split = (lx.min() + lx.max()) / 2.0
    swing, lift, bob = RHODES_WALK
    frames = []
    for k in range(8):
        phi = 2 * np.pi * k / 8
        out = np.zeros_like(data)
        for side, sign in ((xx < split, 1), (xx >= split, -1)):
            ly, lx2 = np.nonzero(legs & side)
            t = (ly - hip) / max(1.0, foot - hip)
            dx = np.round(sign * swing * np.cos(phi) * t).astype(int)
            raise_by = lift * max(0.0, sign * np.sin(phi))
            dy = np.round(-raise_by * t).astype(int)
            ny, nx = ly + dy, np.clip(lx2 + dx, 0, data.shape[1] - 1)
            out[ny, nx] = data[ly, lx2]
        # The body dips onto the legs at contact; it never lifts off them, so no gap opens at the hips.
        down = int(round(bob * abs(np.cos(phi))))
        by, bx = np.nonzero(body)
        out[np.minimum(by + down, data.shape[0] - 1), bx] = data[by, bx]
        frames.append(Image.fromarray(out))
    return frames


def build_rhodes():
    packer = floor4_packer()
    foot = RHODES_CELL // 2 + RHODES_FOOT * DENSITY
    for name in ('rhodes_reserve_melee', 'rhodes_reserve_defender'):
        height, sx, sy = RHODES_UNITS[name]
        hd = rhodes_hd_frames(packer, name)
        frames = {'attack': [stretch_legs(f, RHODES_HIP, RHODES_LEG_STRETCH) for f in hd['attack']], 'down': hd['down']}
        # The stance plate's size completes a plate that a slash effect partly hides.
        stance_plate = shield_rect(np.array(frames['attack'][0]))
        reference = (stance_plate[2] - stance_plate[0], stance_plate[3] - stance_plate[1])
        resized = []
        for f in frames['attack']:
            rect = shield_rect(np.array(f), reference)
            resized.append((resize_shield(f, rect, sx, sy) if rect is not None else f, rect))
        frames['attack'] = [f for f, _ in resized]
        # Hurt poses still hold the plate upright; lying poses keep the authored shield.
        hurt = []
        for f in frames['down']:
            rect = shield_rect(np.array(f))
            hurt.append(resize_shield(f, rect, sx, sy) if rect is not None else f)
        frames['down'] = hurt
        # Legs stop at the plate's left edge, which resizing keeps in place.
        stance, stance_rect = resized[0]
        frames['move'] = walk_cycle(stance, stance_rect)
        basis = frames['move'][0].getbbox()
        scale = height * DENSITY / (basis[3] - basis[1])
        order = ('move', 'attack', 'down')
        placed = {action: [place(f, scale, RHODES_CELL, packer.anchor(f), (RHODES_CELL / 2, foot)) for f in frames[action]]
                  for action in order}
        flat = quantize_frames([f for action in order for f in placed[action]])
        actions, start = {}, 0
        for action in order:
            actions[action] = [drop_specks(f, 24) for f in flat[start:start + len(placed[action])]]
            start += len(placed[action])
        write_frames('resources/animation/floor4/%s_frames.tres' % name, 'floor4/enemies', name, actions,
                     RHODES_CELL, {'move': RHODES_WALK_FPS, 'attack': 10.0, 'down': 10.0}, {'move': True})
        preview(name, actions)
    for stem in ('chapter4_rhodes_melee', 'chapter4_rhodes_defender', 'chapter4_rhodes_elite_placeholder'):
        set_config(stem, {'visual_scale': str(1.0 / DENSITY), 'visual_width': None,
                          'visual_offset': 'Vector2(0, %d)' % (-RHODES_FOOT * DENSITY)})
    print('RHODES melee/defender rebuilt at %dpx cells' % RHODES_CELL)


# ============================================================================
# Helicopter: one side-view airframe, procedural high-speed rotors
# ============================================================================

HELI_CELL = 384
HELI_ROTOR = (82.0, 10.0) ## projected main-rotor disc radii in texels.
HELI_TAIL = (316.0, 205.0) ## tail rotor centre on the fin's authored fan.
HELI_TAIL_RADII = (10.0, 14.0)
HELI_ROTOR_ZONE = (186, 300) ## rows above / columns left of these hold the authored rotor blur.
HELI_FPS = 16.0
HELI_SETS = {'lungmen_helicopter': ('floor4/enemies', 'resources/animation/floor4/lungmen_helicopter_frames.tres'),
             'lungmen_helicopter_elite': ('floor5/enemies', 'resources/animation/floor5/lungmen_helicopter_elite_frames.tres')}


def source_strip(rel, cell):
    data = np.array(hd_source(rel, cell))
    return [data[:, k * cell:(k + 1) * cell].copy() for k in range(data.shape[1] // cell)]


def heli_airframe(frame):
    """Strip the authored (inconsistent) rotor blur: thin strokes above the cabin; mast and fin stay."""
    live = frame[:, :, 3] > 0
    yy, xx = np.indices(live.shape)
    zone = (yy <= HELI_ROTOR_ZONE[0]) & (xx < HELI_ROTOR_ZONE[1])
    body = frame.copy()
    body[live & ~opened(live, 3) & zone] = 0
    return drop_specks(body, 40)


def heli_hub(base):
    """Mast top: the highest airframe pixels near the cabin centre."""
    live = base[:, :, 3] > 0
    ys, xs = np.nonzero(live)
    body_x = (xs.min() + xs.max()) / 2.0
    near = np.abs(xs - (body_x - 20)) < 40
    top = ys[near].min()
    cols = xs[near & (ys <= top + 2)]
    return float(cols.mean()), float(top + 2)


def draw_rotor(frame, hub, index, blur, blade, spin=33.75):
    """Translucent disc plus four strobed blades; 8 x 33.75 deg = 3/4 turn loops on 4-fold symmetry."""
    cx, cy = hub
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
        line(overlay, cx, cy, cx + rx * np.cos(ghost), cy + ry * np.sin(ghost), blur, 150, 2)
        line(overlay, cx, cy, cx + rx * np.cos(angle), cy + ry * np.sin(angle), blade, 255, 3)
    for dx in range(-4, 5):
        line(overlay, cx + dx, cy - 1, cx + dx, cy + 8, blade, 255)
    # Tail rotor faces the viewer: a small vertical disc with a turning blade.
    tx, ty = HELI_TAIL
    trx, try_ = HELI_TAIL_RADII
    for y in range(int(ty - try_), int(ty + try_) + 1):
        for x in range(int(tx - trx), int(tx + trx) + 1):
            if ((x - tx) / trx) ** 2 + ((y - ty) / try_) ** 2 <= 1.0:
                put(overlay, x, y, blur, 60)
    tail = np.radians(index * 67.5)
    for off in (-1, 0, 1):
        line(overlay, tx - trx * np.cos(tail) + off, ty - try_ * np.sin(tail),
             tx + trx * np.cos(tail) + off, ty + try_ * np.sin(tail), blur, 255)
    # Blades pass behind the cabin roof only where the body is opaque below the hub.
    under = frame[:, :, 3] > 0
    paint = (overlay[:, :, 3] > 0) & ~(under & (np.indices(under.shape)[0] > cy + 4))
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
        live[:HELI_ROTOR_ZONE[0]] = False
        ys, xs = np.nonzero(live)
        return xs.max(), ys.max()
    bx, by = anchor(base)
    layers = []
    for frame in attack_frames:
        ax, ay = anchor(frame)
        rgb = frame[:, :, :3].astype(int)
        warm = (frame[:, :, 3] > 0) & (rgb.mean(2) > 105) & (rgb[:, :, 0] >= rgb[:, :, 2])
        warm[:, 160:] = False
        layer = np.zeros_like(frame)
        ys, xs = np.nonzero(warm)
        for y, x in zip(ys, xs):
            put(layer, x + bx - ax, y + by - ay, frame[y, x, :3])
        layers.append(layer)
    return layers


def build_helicopters():
    for name, (tex_dir, frames_res) in HELI_SETS.items():
        strips = {action: source_strip('%s/%s_%s.png' % (tex_dir, name, action), HELI_CELL)
                  for action in ('idle', 'attack', 'down')}
        hd_source('%s/%s_move.png' % (tex_dir, name), HELI_CELL)
        base = heli_airframe(strips['idle'][0])
        hub = heli_hub(base)
        live = base[:, :, 3] > 0
        rgb = base[live, :3].astype(int)
        blade = tuple(int(v) for v in rgb[rgb.sum(1).argmin()])
        blur = (168, 174, 186)
        flashes = muzzle_layers(strips['attack'], base)
        actions = {'idle': [], 'attack': [], 'move': [], 'down': strips['down']}
        for index in range(8):
            frame = draw_rotor(base, hub, index, blur, blade)
            actions['idle'].append(frame)
            actions['move'].append(frame)
            shot = frame.copy()
            mask = flashes[index][:, :, 3] > 0
            shot[mask] = flashes[index][mask]
            actions['attack'].append(shot)
        write_frames(frames_res, tex_dir, name, actions, HELI_CELL,
                     {'idle': HELI_FPS, 'move': HELI_FPS, 'attack': 10.0, 'down': 10.0},
                     {'idle': True, 'move': True})
        preview(name, actions)
    print('HELICOPTER airframes rebuilt with procedural rotors')


# ============================================================================
# Armored car: one chassis, turning hubs, suspension, dust and recoil
# ============================================================================

CAR_CELL = 96 * DENSITY
CAR_FOOT = CAR_CELL // 2 + 15 * DENSITY ## foot row; config offset (0, -15) world px.
CAR_WIDTH = 50 ## world px body width, as the Floor 4 packer sized it.
CAR_WHEEL_TOP = 204 ## rows from here down are tyres and never bob.
CAR_TURRET = (100, 140, 140, 240) ## top, bottom, left, right of the turret slab that recoils.
CAR_BARREL_BAND = (104, 134) ## rows that hold the gun barrel (the cab roof starts below).
CAR_REAR_BAND = (150, 200) ## chassis rows whose rear edge anchors the dust.
CAR_SPOKE = (22, 24, 30) ## spoke colour over the grey hub centres.
CAR_BOB = {'idle': (0, 0, 1, 2, 2, 2, 1, 0), 'move': (0, 2, 4, 2, 0, 2, 4, 2)}
CAR_SETS = {'lungmen_armored_car': ('floor4/enemies', 'resources/animation/floor4/lungmen_armored_car_frames.tres', None),
            'lungmen_armored_car_elite': ('floor5/enemies', 'resources/animation/floor5/lungmen_armored_car_elite_frames.tres',
                                          'art_source/generated/floor5/enemies/lungmen_armored_car_elite.png')}


def car_cutouts(packer):
    definition = packer.specs()['lungmen_armored_car']
    actions = {action: [packer.cutout(*spec) for spec in frames] for action, frames in definition.items()}
    actions['move'] = [packer.primary_body(frame, index) for index, frame in enumerate(actions['move'])]
    for action in ('idle', 'attack'):
        actions[action] = [packer.isolated_vehicle_body(frame) for frame in actions[action]]
    return actions


def rear_wall(frame):
    """Rear-most chassis column at body height, above the low dust cloud."""
    live = frame[:, :, 3] > 0
    live[:CAR_REAR_BAND[0]] = False
    live[CAR_REAR_BAND[1]:] = False
    return int(np.nonzero(live)[1].max())


def barrel_tip(frame, effects=None):
    """Left-most chassis pixel in the barrel band (effects excluded) and its row."""
    live = frame[:, :, 3] > 0
    if effects is not None:
        live &= ~effects
    band = np.zeros_like(live)
    band[CAR_BARREL_BAND[0]:CAR_BARREL_BAND[1]] = True
    ys, xs = np.nonzero(live & band & opened(live, 2))
    x = xs.min()
    return x, float(ys[xs <= x + 2].mean())


def hubs(frame):
    """Blue hub rings below the chassis: centre and projected radii per wheel."""
    rgb = frame[:, :, :3].astype(int)
    blue = (frame[:, :, 3] > 0) & (rgb[:, :, 2] > rgb[:, :, 0] + 25) & (rgb[:, :, 2] > 70)
    blue[:CAR_WHEEL_TOP + 8] = False
    cols = np.flatnonzero(blue.any(0))
    groups, start = [], cols[0]
    for a, b in zip(cols, cols[1:]):
        if b - a > 3:
            groups.append((start, a))
            start = b
    groups.append((start, cols[-1]))
    result = []
    for left, right in groups:
        ys = np.flatnonzero(blue[:, left:right + 1].any(1))
        result.append(((left + right) / 2.0, (ys[0] + ys[-1]) / 2.0, (right - left) / 2.0, (ys[-1] - ys[0]) / 2.0))
    return result


def spin_hubs(frame, wheels, color, index):
    """Three dark spokes per hub, 45 deg per frame (3-fold symmetry loops in 8 frames)."""
    result = frame.copy()
    for cx, cy, rx, ry in wheels:
        for k in range(3):
            angle = np.radians(index * 45 + k * 120)
            for t in np.linspace(0.15, 0.85, 16):
                x, y = cx + rx * t * np.cos(angle), cy + ry * t * np.sin(angle)
                put(result, x, y, color)
                put(result, x + 1, y, color)
    return result


def shift_rows(frame, top, bottom, dx, dy, left=0, right=None):
    """Move a rectangular slab by (dx, dy) over the frame; uncovered pixels clear."""
    right = frame.shape[1] if right is None else right
    slab = frame[top:bottom, left:right].copy()
    result = frame.copy()
    result[top:bottom, left:right][slab[:, :, 3] > 0] = 0
    ys, xs = np.nonzero(slab[:, :, 3] > 0)
    ny, nx = ys + top + dy, xs + left + dx
    ok = (ny >= 0) & (ny < frame.shape[0]) & (nx >= 0) & (nx < frame.shape[1])
    result[ny[ok], nx[ok]] = slab[ys[ok], xs[ok]]
    return result


def over(frame, layer, behind=False):
    result = frame.copy()
    mask = layer[:, :, 3] > 0
    if behind:
        mask &= frame[:, :, 3] == 0
    result[mask] = layer[mask]
    return result


def moved_layer(frame, mask, dx, dy):
    layer = np.zeros_like(frame)
    ys, xs = np.nonzero(mask)
    ny, nx = ys + dy, xs + dx
    ok = (ny >= 0) & (ny < frame.shape[0]) & (nx >= 0) & (nx < frame.shape[1])
    layer[ny[ok], nx[ok]] = frame[ys[ok], xs[ok]]
    return layer


def dust_layers(frames, base):
    """Neutral dust behind the rear wheel, re-anchored to the base chassis rear wall."""
    bx = rear_wall(base)
    layers = []
    for frame in frames:
        ax = rear_wall(frame)
        rgb = frame[:, :, :3].astype(int)
        dust = (rgb.max(2) - rgb.min(2) <= 48) & (rgb.mean(2) >= 70) & (frame[:, :, 3] > 0)
        dust[:CAR_REAR_BAND[1]] = False
        dust[:, :ax - 24] = False
        layers.append(moved_layer(frame, dust, bx - ax, 0))
    return layers


def muzzle_layers_car(frames, base):
    """Flash and smoke left of each authored barrel, moved onto the base barrel tip."""
    tx, ty = barrel_tip(base)
    layers = []
    for frame in frames:
        live = frame[:, :, 3] > 0
        rgb = frame[:, :, :3].astype(int)
        effect = live & ((rgb.mean(2) >= 80) | (rgb[:, :, 0] > rgb[:, :, 2] + 40))
        effect[CAR_BARREL_BAND[1] + 10:] = False
        fx, fy = barrel_tip(frame, effect)
        # Grey smoke is dark too: anything ahead of the authored barrel belongs to the effect.
        ahead = live.copy()
        ahead[:, fx - 1:] = False
        ahead[CAR_BARREL_BAND[1] + 10:] = False
        effect |= ahead
        effect[:, fx + 4:] = False
        if not effect.any():
            layers.append(np.zeros_like(frame))
            continue
        # The authored flash overlaps its own barrel; butt its trailing edge onto the base tip.
        ex = np.nonzero(effect)[1].max()
        layers.append(moved_layer(frame, effect, int(tx + 2 - ex), int(round(ty - fy))))
    return layers


def build_cars():
    packer = floor4_packer()
    regular = car_cutouts(packer)
    box = regular['move'][0].getbbox()
    scale = CAR_WIDTH * DENSITY / (box[2] - box[0])
    for name, (tex_dir, frames_res, elite_source) in CAR_SETS.items():
        source = regular
        if elite_source:
            staging = PREVIEW / 'elite_staging'
            staging.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / elite_source, staging / 'reference_02.png')
            original, packer.GENERATED = packer.GENERATED, staging
            source = car_cutouts(packer)
            packer.GENERATED = original
        placed = {action: [place(f, scale, CAR_CELL, packer.anchor(f), (CAR_CELL / 2, CAR_FOOT)) for f in frames]
                  for action, frames in source.items()}
        flat = quantize_frames([f for frames in placed.values() for f in frames])
        start = 0
        for action, frames in placed.items():
            placed[action] = flat[start:start + len(frames)]
            start += len(frames)
        base = drop_specks(placed['idle'][0].copy(), 24)
        wheels = hubs(base)
        dusts = dust_layers(placed['move'], base)
        flashes = muzzle_layers_car(placed['attack'], base)
        actions = {'idle': [], 'attack': [], 'move': []}
        for index in range(8):
            actions['idle'].append(shift_rows(base, 0, CAR_WHEEL_TOP, 0, CAR_BOB['idle'][index]))
            moving = shift_rows(spin_hubs(base, wheels, CAR_SPOKE, index), 0, CAR_WHEEL_TOP, 0, CAR_BOB['move'][index])
            actions['move'].append(over(moving, dusts[index], behind=True))
            top, bottom, left, right = CAR_TURRET
            recoil = {0: 4, 1: 2}.get(index, 0)
            firing = shift_rows(base, top, bottom, recoil, 0, left, right) if recoil else base
            actions['attack'].append(over(firing, flashes[index], behind=True))
        write_frames(frames_res, tex_dir, name, actions, CAR_CELL,
                     {'idle': 8.0, 'attack': 10.0, 'move': 10.0}, {'idle': True, 'move': True})
        preview(name, actions)
        if not elite_source:
            tip = barrel_tip(base)
            set_config('chapter4_armored_car', {'visual_scale': str(1.0 / DENSITY),
                                                'visual_offset': 'Vector2(0, %d)' % (-15 * DENSITY),
                                                'projectile_anchor': 'Vector2(%d, %d)' % (tip[0], round(tip[1]))})
    print('ARMORED CAR rebuilt from one chassis at %dpx cells' % CAR_CELL)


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
               ('death', ['f15'], False, 2.0), ('idle', ['r1_%d' % (32 + k) for k in range(8)], True, CENT_IDLE_FPS)]
    (ANIM / 'sarkaz/support_sarkaz_centurion_frames.tres').write_text(cent_frames_text(
        '[gd_resource type="SpriteFrames" format=3]', texture, support), encoding='utf-8', newline='\n')
    actions = {d: row1[i * 8:(i + 1) * 8] for i, d in enumerate(CENT_DIRS)}
    actions['idle'] = row1[32:]
    preview('centurion', actions, 4)
    print('CENTURION row 1: 4 x 8 walk + 8 idle; rerun build_centurion_phase3.py next')


# ============================================================================
# Entry
# ============================================================================

STEPS = {'rhodes': build_rhodes, 'heli': build_helicopters, 'car': build_cars, 'centurion': build_centurion}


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
