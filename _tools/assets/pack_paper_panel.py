"""
pack_paper_panel.py — 生成窗口用的战地残纸九宫格贴图 resources/ui/paper_panel.png

风格：战场上捡回的作战简报——轮廓不规则的撕裂边、右上角缺一块、左下一侧焚毁
（焦黑卷边 + 烟熏 + 两个烧穿小洞）、咖啡渍与尘点、揉成一团再展开的碎面褶皱、外圈 1px 深色描边便于压在深色战场上。
先按逻辑像素生成，再 2 倍最近邻放大成像素风；固定随机种子，重跑结果一致。
由 MenuStyle.paper_panel() 以 StyleBoxTexture 九宫格使用（边距见 PAPER_MARGINS）。

用法：python _tools/assets/pack_paper_panel.py
"""

import os

import numpy as np
from PIL import Image

W, H = 320, 210          # 逻辑像素尺寸（输出为 2 倍）
SCALE = 2
INSET = 6                # 纸张离贴图边缘的留白（投影与撕边起伏用）
PAPER = np.array([214, 196, 152], dtype=np.float32)
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "resources", "ui", "paper_panel.png")
rng = np.random.default_rng(20261021)


def noise(cell):
    """平滑值噪声 0..1：随机格点双三次插值放大。"""
    gw, gh = W // cell + 3, H // cell + 3
    grid = (rng.random((gh, gw)) * 255).astype(np.uint8)
    big = Image.fromarray(grid, "L").resize((gw * cell, gh * cell), Image.BICUBIC)
    return np.asarray(big, dtype=np.float32)[:H, :W] / 255.0


def lerp(a, b, t):
    return a + (b - a) * t[..., None]


def main():
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    n_fine, n_mid, n_big = noise(3), noise(9), noise(40)
    # 到矩形边的距离（内正）
    d = np.minimum.reduce([xs, ys, W - 1 - xs, H - 1 - ys]) - INSET
    # 焚毁权重：左下最重
    burn = np.clip((ys / H * 1.25 + (1 - xs / W) * 0.95 - 1.72) * 3.4, 0, 1)
    edge_cut = 1.0 + 3.0 * n_fine + 2.0 * n_mid + burn * (3 + 9 * n_mid)
    m = d - edge_cut
    # 右上角撕掉一小块
    corner = (W - 1 - xs) + ys - (40 + 9 * n_mid + 3 * n_fine)
    m = np.minimum(m, corner)
    # 两个烧穿小洞
    hole_char = np.zeros_like(m)
    for cx, cy, r in [(48, 182, 2.8)]:
        h = np.hypot(xs - cx, ys - cy) - r * (0.75 + 0.6 * n_fine)
        m = np.minimum(m, h)
        hole_char = np.maximum(hole_char, np.clip(1 - h / 4.0, 0, 1))
    mask = m > 0

    # 纸面：颗粒 + 大块泛黄斑驳 + 边缘发暗
    col = np.broadcast_to(PAPER, (H, W, 3)).copy()
    shade = (rng.random((H, W)) - 0.5) * 9 + (n_big - 0.5) * 22 - np.clip(10 - m, 0, 10) * 1.4
    col += shade[..., None] * np.array([1.0, 0.95, 1.25])
    # 揉成一团再展开：两层 Voronoi 碎面（大面 + 小面），每个面带随机倾斜，
    # 面与面交界（F2-F1 小处）形成不规则的短折棱；按左上光源打明暗
    height = noise(24) * 2.0
    for count, ridge, tilt in [(26, 0.075, 0.16), (110, 0.05, 0.10)]:
        px = rng.uniform(-10, W + 10, count)
        py = rng.uniform(-10, H + 10, count)
        dist = np.hypot(xs[None] - px[:, None, None], ys[None] - py[:, None, None])
        order = np.argsort(dist, axis=0)
        f1 = np.take_along_axis(dist, order[:1], axis=0)[0]
        f2 = np.take_along_axis(dist, order[1:2], axis=0)[0]
        cell = order[0]
        tx = rng.uniform(-tilt, tilt, count)[cell]
        ty = rng.uniform(-tilt, tilt, count)[cell]
        height += np.minimum(f2 - f1, 12.0) * ridge + tx * (xs - px[cell]) + ty * (ys - py[cell])
    gy, gx = np.gradient(height)
    light = -(gx * 0.7 + gy * 0.7)
    col += (np.clip(light, -0.5, 0.5) * 34)[..., None]
    # 烟熏：焚毁区周围的灰黑晕
    soot = np.clip(burn * 1.3 - 0.15, 0, 1) * (0.55 + 0.45 * n_mid)
    col = lerp(col, np.array([88, 76, 62], dtype=np.float32), soot * 0.3)
    # 咖啡渍：一圈深色环 + 极淡内部
    ring = np.hypot(xs - 238, ys - 74)
    ring_r = 24 + 3 * (n_mid - 0.5)
    stain = np.clip(1 - np.abs(ring - ring_r) / 2.2, 0, 1) * 0.35 + (ring < ring_r) * 0.08
    col = lerp(col, np.array([140, 98, 58], dtype=np.float32), stain * (0.6 + 0.4 * n_fine))
    # 尘点
    specks = rng.random((H, W)) < 0.0025
    col[specks] *= 0.72
    # 焦边：越靠近焚毁边越黑（褐 → 深褐 → 焦黑）
    k = np.clip(1 - m / (2.5 + 13 * burn), 0, 1) * np.clip(burn * 1.6, 0, 1)
    k = np.maximum(k, hole_char)
    brown = np.array([150, 104, 58], dtype=np.float32)
    dark = np.array([66, 40, 22], dtype=np.float32)
    black = np.array([22, 14, 9], dtype=np.float32)
    char_col = np.where((k < 0.5)[..., None], lerp(brown, dark, np.clip(k * 2, 0, 1)), lerp(dark, black, np.clip(k * 2 - 1, 0, 1)))
    col = lerp(col, char_col, np.clip(k * 1.4, 0, 1))
    # 未焚毁的撕边：零星浅色纤维
    fiber = (m < 1.3) & (burn < 0.2) & (rng.random((H, W)) < 0.5)
    col[fiber] = [232, 221, 192]

    rgba = np.zeros((H, W, 4), dtype=np.float32)
    rgba[..., :3] = np.clip(col, 0, 255)
    rgba[..., 3] = mask * 255
    # 外圈 1px 深色描边 + 右下投影
    padded = np.pad(mask, 1)
    ring1 = (padded[:-2, 1:-1] | padded[2:, 1:-1] | padded[1:-1, :-2] | padded[1:-1, 2:]) & ~mask
    rgba[ring1] = [40, 28, 18, 200]
    shadow = np.zeros_like(mask)
    shadow[3:, 3:] = mask[:-3, :-3]
    shadow &= ~mask & ~ring1
    rgba[shadow] = [0, 0, 0, 90]

    img = Image.fromarray(rgba.astype(np.uint8), "RGBA")
    img = img.resize((W * SCALE, H * SCALE), Image.NEAREST)
    img.save(OUT)
    print("wrote", os.path.normpath(OUT), img.size)


if __name__ == "__main__":
    main()
