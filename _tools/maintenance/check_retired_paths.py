#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check_retired_paths.py — 本次整理**已退役**的路径不得重新出现（只读）。

为什么需要（真实事故）：第 29 轮工作区里突然多出 **17 个整理前的旧文件**
（`scene/map1-4.tscn`、`scene/enemy_*.tscn`、`resources/animation/` 下 9 个旧平铺 `.tres`），
`resources/animation/fx/explosion_frames.tres` 还被改回引用旧中文名 `爆炸特效.png`。
`git add -A` 把它们一起提交了，直到 `check.cmd` 第 2 步失败才暴露。

**那次的原因至今未查明**（已排除 `check.cmd` 本身：删掉后连跑两次都没复现）。
既然不知道是谁写的，就**不要去猜来源，而是给结果上闸门** ——
本检查器列出所有已退役路径，只要有一个重新出现就报错。

这样一来，无论写入者是谁（Godot 调用、脚本、人工误操作），
**提交前必被拦住**，而不是靠"碰巧跑了一次 check.cmd 才发现"。
"""
import fnmatch
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# (glob 相对仓库根, 退役原因)
RETIRED = [
    ("scene/map[0-4].tscn", "#9 已改名为 scene/floor1_0..4.tscn"),
    ("scene/enemy.tscn", "#6 已搬到 resources/enemies/common/"),
    ("scene/enemy_*.tscn", "#6 敌人场景已按阵营搬到 resources/enemies/<阵营>/"),
    ("scene/enemy_*.gd", "#6 敌人行为脚本已搬到 resources/enemies/<阵营>/"),
    ("scene/boss.gd", "#6 已搬到 resources/enemies/common/"),
    ("scene/chapter3_enemy.gd", "#6 已搬到 resources/enemies/sarkaz/"),
    ("scene/drone_enemy.gd", "#6 已搬到 resources/enemies/drone/"),
    ("scene/reunion_enemy.gd", "#6 已搬到 resources/enemies/reunion/"),
    ("scene/sarkaz_centurion.gd", "#6 已搬到 resources/enemies/sarkaz/"),
    ("scene/skullshatterer.gd", "#6 已搬到 resources/enemies/sarkaz/"),
    ("resources/config/enemy_*.tres", "#6 已搬到 resources/enemies/<阵营>/"),
    ("resources/config/enemy_config.gd", "#6 已搬到 resources/enemies/"),
    ("resources/animation/*.tres", "#5 已按阵营分子目录，顶层不应再有 .tres"),
    ("resources/atlas", "#4 已并入 resources/pickups/atlas/"),
    ("resources/texture/icons", "#4 已并入 resources/pickups/icons/"),
    ("resources/texture/chapter3", "# 贴图目录应为 floor2/ floor3/ squad/"),
]

# 说明：`resources/animation/*.tres` 用的是"顶层"匹配（见下），不必递归。


# `scene/enemy_*.gd` 的 glob 会误伤一个**现行**文件，必须显式放行：
#   scene/combat/enemy_paths.gd —— #6 新建的路径唯一出口（EnemyPaths），它本就该留在 scene/
EXCEPT = {"scene/combat/enemy_paths.gd"}

# Completed migrations, discarded map authoring chain and one-off probes.
for name in (
    "rename_floor1_maps.py", "move_layer_scenes.py", "_apply_flow_stages.py",
    "enemy_knockback.stage.txt", "test_chapter3_flow.stage.txt",
    "stagger_heart_squads.py", "retarget_heart_patrols.py", "apply_squad_stagger.py",
    "chapter4_map_designs.py", "chapter4_wave_designs.py",
    "build_chapter4_map_layouts.py", "bake_chapter4_scenes.gd",
    "probe_tiles.gd", "probe_reward_floor.gd", "probe_packed_res.gd",
    "probe_font_glyphs.gd", "test_chapter4_tactics_config.gd", "verify_rebalance.py",
    "run_boss_visuals.py", "run_centurion_validation.py", "run_chapter3_validation.py",
    "run_chapter5_validation.py", "run_effect_suite.py", "run_floor2_combat.py",
    "run_floor2_flow.py", "run_mainline_squad.py", "run_rebalance_systems.py", "run_squad_prototype.py",
    "report_waves.py", "report_room_waves.py", "report_difficulty_curve.py",
    "report_pacing_hotspots.py", "report_chapter3_supplies.py",
    "test_chapter4_gate_fx.gd", "test_chapter4_skill_flash.gd", "test_chapter4_slash_fx.gd",
    "test_chapter4_platform_watch.gd", "test_chapter4_platform_seek.gd",
    "test_clown_box_effects.gd", "test_clown_box_tiers.gd",
    "test_kingslayer_intercept.gd", "test_kingslayer_laceration.gd",
    "visual_capture.gd", "floor3_preview.py", "floor3_lineup_preview.py", "floor3_visual_audit.py",
    "probe_prey_mark_shape.gd", "chapter5_asset_lab.gd", "test_boss_art_details.gd",
    "test_boss_visuals.gd", "test_chapter4_actor_visuals.gd", "test_party_shader.gd",
    "test_chapter4_map_visuals.gd", "test_floor3_decor.gd", "test_chapter4_hair_pixels.py",
    "test_exchange_merchant.gd",
):
    RETIRED.append(("_tools/" + name, "已完成或废弃的工具，不恢复旧设计覆盖现行内容"))
    if name.endswith(".gd"):
        RETIRED.append(("_tools/" + name + ".uid", "退役脚本的UID一并清退"))

RETIRED.extend([
    ("_tools/render_*.gd*", "纯截图入口已清退"),
    ("_tools/capture_*.gd*", "纯截图入口已清退"),
    ("scene/*.gd", "运行脚本按职责归位，不再平铺根目录"),
    ("scene/*.gdshader", "公共着色器集中在 effects/shaders"),
    ("_tools/*.py", "Python工具按职责分组"),
    ("_tools/*.gd", "Godot工具和测试按职责分组"),
    ("_tools/*.cjs", "素材构建工具放 assets"),
])


def main() -> int:
    hits = []
    for pat, why in RETIRED:
        for p in ROOT.glob(pat):
            if not p.exists():
                continue
            rel = str(p.relative_to(ROOT)).replace("\\", "/")
            if rel in EXCEPT:
                continue
            hits.append((rel, why))

    # 非 ASCII 文件名（#24 mp3 / #25 贴图）—— 已清零，不得回潮
    for p in list(ROOT.glob("resources/texture/*")) + list(ROOT.glob("resources/audio/*")):
        if p.is_file() and not p.name.endswith(".import"):
            if not re.match(r"^[A-Za-z0-9._-]+$", p.name):
                hits.append((str(p.relative_to(ROOT)).replace("\\", "/"),
                             "文件名非 ASCII（#24/#25 已清零）"))
    for p in ROOT.glob("resources/audio/*Prairie King*"):
        hits.append((str(p.relative_to(ROOT)).replace("\\", "/"), "#24 旧 mp3 名"))

    print("retired-path rules checked: %d  (exceptions: %s)"
          % (len(RETIRED), ", ".join(sorted(EXCEPT))))
    if hits:
        print("RESURRECTED: %d" % len(hits))
        for path, why in hits:
            print("   %-52s %s" % (path[:52], why))
        print("CHECK_RETIRED_PATHS_FAIL")
        return 1
    print("CHECK_RETIRED_PATHS_PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
