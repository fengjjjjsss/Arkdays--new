"""三阶段大剑红化：把百夫长原画里"剑身"像素改成红色（保留原纹理亮度），刀身边缘压成近黑。

- 输入 `resources/texture/floor3/centurion.png`（第 0 行 16 帧原画；第 1 行由
  `refine_enemy_sprites.py --only centurion` 生成的 4×8 行走 + 8 帧插剑呼吸）
- 输出 `resources/texture/floor3/centurion_phase3.png`（同布局）+ 帧资源 + 6× 对照预览
- 第 1 行每帧沿用其来源原画帧的剑位（行走只有 ≤1px 的上下错位，带宽足够覆盖）
- 剑身位置用 `centurion_visual.gd` 里已实测的剑位表（local = 帧像素 - (32, 52)），
  在轴线周围留一条半宽 6px 的带；带内按亮度映射到红色渐变，避免整只 Boss 变红。
用法：python _tools/assets/build_centurion_phase3.py
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "resources/texture/floor3/centurion.png"
OUTPUT = ROOT / "resources/texture/floor3/centurion_phase3.png"
PREVIEW = ROOT.parent / "_artifacts/character_tile_details/centurion_phase3_preview.png"
FRAMES = ROOT / "resources/animation/sarkaz/enemy_sarkaz_centurion_frames.tres"
FRAMES_OUT = ROOT / "resources/animation/sarkaz/enemy_sarkaz_centurion_phase3_frames.tres"

FRAME = 64
BAND_HALF_WIDTH = 6.0
DARK_CUTOFF = 16  # 带内亮度低于此值 = 真正的外描边 → 近黑；其余按亮度转红（保留纹理层次）
BLACK = (10, 4, 6, 255)
MASK_COLOR = (255, 0, 255, 255)

## 实测剑位表（local 坐标）：[锚点, 方向(单位), 长度]
FRONT = ((-14.0, -2.0), (-0.70, 0.70), 10.0)
BACK = ((12.0, -4.0), (0.85, 0.50), 12.0)
LEFT = ((-10.0, -6.0), (-0.85, 0.50), 16.0)
RIGHT = ((10.0, -6.0), (0.85, 0.50), 16.0)
PLANT = ((-7.0, -27.0), (-0.55, -0.83), 12.0)
SLASH = ((0.0, -11.0), (1.0, 0.0), 22.0)
CHARGE = ((-12.0, -13.0), (-0.92, 0.39), 20.0)

## manifest 帧序 → 剑位（None = 该帧不改，例如倒地）
POSE_BY_FRAME = [FRONT, FRONT, BACK, BACK, LEFT, LEFT, RIGHT, RIGHT,
                 PLANT, PLANT, SLASH, SLASH, CHARGE, CHARGE, CHARGE, None]

## 逐帧修正（覆盖姿态表）：move_left 两帧原画里剑身是**伸到体外的右下斜线**
## （x≈41..56, y≈43..57），共享姿态表的 LEFT 条目却落在左侧腿部，红化后看起来像"多了一把剑"。
FRAME_BAND_OVERRIDES = {
    4: ((40.0, 42.0), (0.62, 0.78), 20.0),
    5: ((40.0, 42.0), (0.62, 0.78), 20.0),
}
PLANT_FRAME = 9


def row1_source(index: int) -> int:
    """第 1 行帧 → 来源原画帧：前 32 帧为四向各 8 帧行走（取该方向首帧剑位），之后为插剑待机。"""
    return (index // 8) * 2 if index < 32 else PLANT_FRAME


def frame_cells(source: Image.Image) -> list[tuple[int, int, int]]:
    """(x 起点, y 起点, 剑位来源帧)；第 0 行按帧号，第 1 行按 row1_source。"""
    cells = [(index * FRAME, 0, index) for index in range(min(16, source.size[0] // FRAME))]
    if source.size[1] >= FRAME * 2:
        for index in range(source.size[0] // FRAME):
            box = source.crop((index * FRAME, FRAME, (index + 1) * FRAME, FRAME * 2))
            if box.getbbox() is not None:
                cells.append((index * FRAME, FRAME, row1_source(index)))
    return cells


def red_of(luminance: float) -> tuple[int, int, int, int]:
    """亮度 → 红色渐变：保留原纹理的明暗层次，低亮深红、高亮偏橙红。"""
    ratio = max(0.0, min(1.0, luminance / 255.0))
    return (int(round(90.0 + 165.0 * ratio)),
            int(round(14.0 + 58.0 * ratio)),
            int(round(12.0 + 44.0 * ratio)),
            255)


def in_band(x: int, y: int, pose) -> bool:
    (ax, ay), (dx, dy), length = pose
    anchor_x = ax + 32.0
    anchor_y = ay + 52.0
    offset_x = x + 0.5 - anchor_x
    offset_y = y + 0.5 - anchor_y
    along = offset_x * dx + offset_y * dy
    if along < -1.0 or along > length + 1.0:
        return False
    across = abs(offset_x * -dy + offset_y * dx)
    return across <= BAND_HALF_WIDTH


def in_frame_band(x: int, y: int, band) -> bool:
    """帧坐标下的剑位带：band = (锚点(帧坐标), 方向, 半长)。"""
    (anchor_x, anchor_y), (dx, dy), half_length = band
    offset_x = x + 0.5 - anchor_x
    offset_y = y + 0.5 - anchor_y
    along = offset_x * dx + offset_y * dy
    if abs(along) > half_length + 1.0:
        return False
    across = abs(offset_x * -dy + offset_y * dx)
    return across <= BAND_HALF_WIDTH


def main() -> int:
    source = Image.open(SOURCE).convert("RGBA")
    result = source.copy()
    source_pixels = source.load()
    result_pixels = result.load()
    recoloured_total = 0
    for left, top, index in frame_cells(source):
        pose = POSE_BY_FRAME[index]
        if pose is None:
            print("frame (%d,%d) skipped (no sword in this pose)" % (left, top))
            continue
        override = FRAME_BAND_OVERRIDES.get(index)
        touched = 0
        for y in range(FRAME):
            for x in range(FRAME):
                r, g, b, a = source_pixels[left + x, top + y]
                inside = in_frame_band(x, y, override) if override is not None else in_band(x, y, pose)
                if a == 0 or not inside:
                    continue
                luminance = (r + g + b) / 3.0
                result_pixels[left + x, top + y] = BLACK if luminance <= DARK_CUTOFF else red_of(luminance)
                touched += 1
        recoloured_total += touched

    # 带外像素必须逐字节不变
    unchanged = 0
    for left, top, index in frame_cells(source):
        pose = POSE_BY_FRAME[index]
        override = FRAME_BAND_OVERRIDES.get(index)
        for y in range(FRAME):
            for x in range(FRAME):
                inside = in_frame_band(x, y, override) if override is not None else (pose is not None and in_band(x, y, pose))
                if inside and source_pixels[left + x, top + y][3] > 0:
                    continue
                if source_pixels[left + x, top + y] == result_pixels[left + x, top + y]:
                    unchanged += 1
    print("band-untouched pixels identical:", unchanged)

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    result.save(OUTPUT)

    ## 6× 三行对照预览（只挑 4 个关键帧：站立 / 插剑 / 挥斩 / 蓄力），便于目视剑位圈得准不准
    scale = 6
    key_frames = [4, 9, 11, 12]
    mask_view = source.copy()
    mask_pixels = mask_view.load()
    for index in range(16):
        pose = POSE_BY_FRAME[index]
        override = FRAME_BAND_OVERRIDES.get(index)
        if pose is None and override is None:
            continue
        for y in range(FRAME):
            for x in range(FRAME):
                px = index * FRAME + x
                inside = in_frame_band(x, y, override) if override is not None else in_band(x, y, pose)
                if source_pixels[px, y][3] > 0 and inside:
                    mask_pixels[px, y] = MASK_COLOR
    width = FRAME * scale * len(key_frames)
    height = FRAME * scale
    preview = Image.new("RGBA", (width, height * 3 + 16), (24, 22, 26, 255))
    for row, picture in enumerate((source, mask_view, result)):
        for column, index in enumerate(key_frames):
            tile = picture.crop((index * FRAME, 0, (index + 1) * FRAME, FRAME))
            tile = tile.resize((FRAME * scale, FRAME * scale), Image.NEAREST)
            preview.paste(tile, (column * FRAME * scale, row * (height + 8)))
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    preview.save(PREVIEW)

    ## 帧资源：复制原文件，只把图集换成 phase3；已有文件保留自己的资源与纹理 UID
    text = FRAMES.read_text(encoding="utf-8")
    header = '[gd_resource type="SpriteFrames" format=3]'
    texture = '[ext_resource type="Texture2D" path="res://resources/texture/floor3/centurion_phase3.png" id="1"]'
    if FRAMES_OUT.exists():
        old_lines = FRAMES_OUT.read_text(encoding="utf-8").splitlines()
        header = next(line for line in old_lines if line.startswith("[gd_resource"))
        texture = next(line for line in old_lines if line.startswith("[ext_resource"))
    text = text.replace('[gd_resource type="SpriteFrames" format=3 uid="uid://dvn2jovtj8vm2"]', header)
    text = text.replace(
        '[ext_resource type="Texture2D" uid="uid://b4y6nv5rnwy0v" path="res://resources/texture/floor3/centurion.png" id="1"]',
        texture)
    FRAMES_OUT.write_text(text, encoding="utf-8", newline="\n")
    print("wrote", OUTPUT.relative_to(ROOT), "+", FRAMES_OUT.relative_to(ROOT), "+", PREVIEW)
    print("recoloured_total", recoloured_total)
    return 0 if recoloured_total > 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
