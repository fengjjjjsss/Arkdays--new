"""烘焙二/三层旁支挑战图：每层「难图」「高难图」各一张，共 4 张场景及其波次资源。

用法：
    python _tools/data/build_early_floor_challenges.py           # 自检 -> 烘焙 -> 复验
    python _tools/data/build_early_floor_challenges.py --check   # 只自检，不写任何文件

产物（只写这些；主线房间、TileSet、敌人资源一律不碰）：
    scene/floor2/floor2_hard.tscn         难度·交错封锁   resources/config/floor2_hard_*.tres
    scene/floor2/floor2_extreme.tscn      高难·工业围剿   resources/config/floor2_extreme_*.tres
    scene/chapter3/chapter3_hard.tscn     难度·岩隘交火   resources/config/chapter3_hard_*.tres
    scene/chapter3/chapter3_extreme.tscn  高难·荒原合围   resources/config/chapter3_extreme_*.tres

复用：
  * 二层：floor2_geometry.validate_layout / tile_at —— 同一套墙沿与地表规则、同一组战场断言
    （连通、3x3 净空、红门落点余量、出生点距玩家 >= 5 格、窄路只走小体型）。
  * 三层：chapter3_geometry.cliff_coords / platform_blocks / clear3 / walkable /
    check_textures / check_tileset_text —— 崖壁四沿、高台 2x2 切块与 TileSet 红线同口径。
    地表散斑用简单取模代替原 FNV 哈希（只影响沙地花纹，不影响碰撞与导航）。
  * 波次 / 关卡 .tres 与现行文件同格式。

约束：
  * 普通怪血量沿用各层原值：二层不写倍率（floor2_room.gd 默认 1.25），三层写 2.0（与章三战斗房一致）；
    难度来自配兵、进攻方向、驻台守卫与节奏，不靠加血。
  * 资源名不落入 chapter3_wave_* / floor2_wave_* / *_level_<N> 通配，避免被主线构建器当过期文件清理。
  * tile_map_data 写十进制 PackedByteArray（Godot 文本解析器与 base64 等价接受），一行一排地图格便于审阅；
    编辑器再次保存会转回 base64，属正常。
  * 目标场景若带 metadata/editor_owned_layout = true（已在编辑器里接手），拒绝覆盖。
  * LevelGate.next_level_path 先指向同层 Boss，路线组件运行时会覆盖。
  * 过程日志写到项目树外 ../_artifacts/early_floor_routes/build_log.txt。
"""
from pathlib import Path
import math
import re
import struct
import sys

import floor2_geometry as f2
import chapter3_geometry as c3

ROOT = Path(__file__).resolve().parents[2]
CONF = ROOT / "resources" / "config"
ARTIFACTS = ROOT.parent / "_artifacts" / "early_floor_routes"

# 敌人键 -> resources/enemies/<阵营>/<文件>（阵营规则与 scene/combat/enemy_paths.gd 一致）
ENEMY_SCENES = {
    "hound": "reunion/enemy_reunion_hound",
    "soldier": "reunion/enemy_reunion_soldier",
    "scavenger": "reunion/enemy_reunion_scavenger",
    "rioter": "reunion/enemy_reunion_rioter",
    "rioter_elite": "reunion/enemy_reunion_rioter_elite",
    "caster": "reunion/enemy_reunion_caster",
    "caster_elite": "reunion/enemy_reunion_caster_elite",
    "fast": "reunion/enemy_floor2_fast",
    "basic": "common/enemy_basic",
    "bomber": "common/enemy_bomber",
    "blade": "sarkaz/enemy_sarkaz_blade",
    "greatsword": "sarkaz/enemy_sarkaz_greatsword",
    "shieldman": "sarkaz/enemy_sarkaz_shieldman",
    "s_caster": "sarkaz/enemy_sarkaz_caster",
    "s_caster_elite": "sarkaz/enemy_sarkaz_caster_elite",
    "archer": "sarkaz/enemy_sarkaz_archer",
    "mortar": "sarkaz/enemy_sarkaz_mortar",
    "baoling": "drone/enemy_drone_baoling",
    "weilong": "drone/enemy_drone_weilong",
    "yaoguai": "drone/enemy_drone_yaoguai",
}
# 各层可用兵种（只用该层已有敌人）
FLOOR_ROSTER = {
    2: {"hound", "soldier", "scavenger", "rioter", "rioter_elite", "caster", "caster_elite",
        "fast", "basic", "bomber"},
    3: {"hound", "rioter", "blade", "greatsword", "shieldman", "s_caster", "s_caster_elite",
        "archer", "mortar", "baoling", "weilong", "yaoguai"},
}
ELITES = {"rioter_elite", "caster_elite", "s_caster_elite"}
FLOOR_BOSS = {2: "res://scene/floor2/floor2_arena.tscn", 3: "res://scene/chapter3/chapter3_heart.tscn"}
HP_MULTIPLIER = {2: None, 3: 2.0}  # None = 不写，沿用 floor2_room.gd 默认 1.25

FAILURES = []


def check(ok: bool, label: str, detail: str = "") -> None:
    """记一条断言；不过只记账不中断，一次报出全部问题。"""
    if not ok:
        FAILURES.append(label + (" | " + detail if detail else ""))


def enemy_path(key: str) -> str:
    return "res://resources/enemies/%s.tscn" % ENEMY_SCENES[key]


def door(x: int, y: int) -> dict:
    """出生点 (x,y)，正上方一排三扇红门；落点 = 门格下一格 = 出生点那一排。"""
    return {"cell": [x, y], "gate_cells": [[x - 1, y - 1], [x, y - 1], [x + 1, y - 1]]}


def points(**cells) -> dict:
    return {name: {"cell": list(cell)} for name, cell in cells.items()}


def g(spawn: int, route: str, entries: str, delay: float = 0.0) -> dict:
    """一个出生点小队：route / entries 用空格分隔的简写，如 g(1, "W1 N1 W3", "hound:4 fast:3")。"""
    return {"spawn_point": "SpawnPoint%d" % spawn,
            "route": route.split(),
            "entries": [{"enemy": item.split(":")[0], "count": int(item.split(":")[1])}
                        for item in entries.split()],
            "delay": float(delay)}


def wave(name: str, *groups) -> dict:
    return {"name": name, "groups": list(groups)}


# =============================================================================
# 房间定义
# =============================================================================

FLOOR2_HARD = {
    "id": "floor2_hard", "floor": 2, "difficulty": "hard",
    "title": "难度·交错封锁", "scene": "scene/floor2/floor2_hard.tscn",
    "battlefield": True, "stagger": 0.0,
    # 三道错位封锁条：上下两道留中央口与两侧边道，中间一道留左右双口与两条 1 格窄缝。
    "layout": [
        "################################",
        "#..............................#",
        "#..............................#",
        "#..............................#",
        "#..............................#",
        "#...##########....##########...#",
        "#...##########....##########...#",
        "#..............................#",
        "#...........##.................#",
        "#...........##.................#",
        "#..............................#",
        "####.####...########...####.####",
        "####.####...########...####.####",
        "#..............................#",
        "#.................##...........#",
        "#.................##...........#",
        "#..............................#",
        "#...##########....##########...#",
        "#...##########....##########...#",
        "#..............................#",
        "#..............................#",
        "#..............................#",
        "#..............................#",
        "################################",
    ],
    "player_cell": [16, 9], "gate_cell": [16, 21],
    "spawn_cells": [door(6, 2), door(25, 2), door(6, 21), door(25, 21)],
    "checkpoints": points(W1=(2, 9), W2=(29, 9), W3=(10, 14), W4=(21, 14), W5=(16, 14),
                          W6=(15, 3), W7=(8, 9), W8=(23, 9), W9=(16, 19), N1=(4, 11), N2=(27, 12)),
    "narrow_passages": [{"rect": [4, 11, 4, 12]}, {"rect": [27, 11, 27, 12]}],
    "surface_zones": [
        {"rect": [1, 7, 30, 10], "surface": "road"},
        {"rect": [1, 13, 30, 16], "surface": "road"},
        {"rect": [14, 5, 17, 6], "surface": "hazard"},
        {"rect": [14, 17, 17, 18], "surface": "hazard"},
        {"rect": [9, 11, 11, 12], "surface": "metal"},
        {"rect": [20, 11, 22, 12], "surface": "metal"},
    ],
    "dynamic_details": [{"cell": [2, 3], "atlas_y": 2}, {"cell": [29, 3], "atlas_y": 4},
                        {"cell": [2, 21], "atlas_y": 4}, {"cell": [29, 21], "atlas_y": 2}],
    "initial_guards": [{"enemy": "caster", "checkpoint": "W6"}, {"enemy": "caster", "checkpoint": "W9"}],
    "waves": [
        wave("交错封锁·先锋", g(1, "W1 N1 W3", "hound:4 fast:3"), g(2, "W8 W4 W5", "soldier:5 scavenger:2")),
        wave("交错封锁·双翼", g(3, "W3 W5", "soldier:4 rioter:2"), g(4, "W4 W5", "scavenger:4 basic:3"),
             g(2, "W2 N2 W4", "hound:3")),
        wave("交错封锁·压线", g(1, "W7 W3 W5", "rioter:3 soldier:3"), g(2, "W8 W4 W5", "caster:2 scavenger:3"),
             g(3, "W9 W5", "bomber:3")),
        wave("交错封锁·夹击", g(3, "W3 W7", "hound:5 fast:3"), g(4, "W4 W8", "rioter:3 soldier:4"),
             g(1, "W1 N1 W3", "basic:4")),
        wave("交错封锁·炮台", g(2, "W2 N2 W4", "fast:5"), g(1, "W7 W3", "caster:2 soldier:4"),
             g(4, "W9 W5", "rioter:4")),
        wave("交错封锁·穿插", g(3, "W9 W5", "scavenger:5 bomber:2"), g(2, "W8 W5", "soldier:5 rioter:2"),
             g(1, "W1 N1 W3", "hound:5")),
        wave("交错封锁·重压", g(1, "W7 W3 W5", "rioter_elite:1 rioter:3"), g(4, "W4 W8", "caster:3 soldier:4"),
             g(3, "W3 W7", "hound:4 basic:3")),
        wave("交错封锁·合拢", g(1, "W1 N1 W3", "hound:4 fast:3"), g(2, "W8 W4 W5", "soldier:5 caster:2"),
             g(3, "W9 W5", "rioter:4"), g(4, "W4 W5", "scavenger:4 bomber:2")),
    ],
}

FLOOR2_EXTREME = {
    "id": "floor2_extreme", "floor": 2, "difficulty": "extreme",
    "title": "高难·工业围剿", "scene": "scene/floor2/floor2_extreme.tscn",
    "battlefield": True, "stagger": 0.0,
    # 中央厂区四门 + 两条 1 格检修缝，外环六组红门四面合围；四台机组与南北挡块切开外环。
    "layout": [
        "################################",
        "#..............................#",
        "#..............................#",
        "#..............................#",
        "#...###........##........###...#",
        "#...###........##........###...#",
        "#..............................#",
        "#........######..######........#",
        "#........#............#........#",
        "#........#..##.................#",
        "#........#..##........#........#",
        "#..............................#",
        "#..............................#",
        "#........#........##..#........#",
        "#.................##..#........#",
        "#........#............#........#",
        "#........######..######........#",
        "#..............................#",
        "#...###........##........###...#",
        "#...###........##........###...#",
        "#..............................#",
        "#..............................#",
        "#..............................#",
        "################################",
    ],
    "player_cell": [15, 12], "gate_cell": [16, 21],
    "spawn_cells": [door(9, 2), door(22, 2), door(9, 21), door(22, 21), door(3, 11), door(28, 11)],
    "checkpoints": points(W1=(6, 8), W2=(25, 8), W3=(6, 15), W4=(25, 15), W5=(16, 13),
                          W6=(17, 9), W7=(12, 5), W8=(19, 18), W9=(12, 14), N1=(9, 14), N2=(22, 9)),
    "narrow_passages": [{"rect": [9, 14, 9, 14]}, {"rect": [22, 9, 22, 9]}],
    "surface_zones": [
        {"rect": [1, 1, 30, 3], "surface": "road"},
        {"rect": [1, 20, 30, 22], "surface": "road"},
        {"rect": [10, 8, 21, 15], "surface": "metal"},
        {"rect": [15, 6, 16, 6], "surface": "hazard"},
        {"rect": [15, 17, 16, 17], "surface": "hazard"},
        {"rect": [8, 11, 8, 12], "surface": "hazard"},
        {"rect": [23, 11, 23, 12], "surface": "hazard"},
    ],
    "dynamic_details": [{"cell": [1, 6], "atlas_y": 2}, {"cell": [30, 6], "atlas_y": 4},
                        {"cell": [1, 17], "atlas_y": 4}, {"cell": [30, 17], "atlas_y": 2}],
    "initial_guards": [{"enemy": "caster", "checkpoint": "W6"}, {"enemy": "caster", "checkpoint": "W7"},
                       {"enemy": "caster_elite", "checkpoint": "W8"}],
    "waves": [
        wave("工业围剿·封门", g(1, "W7 W6 W5", "soldier:5 scavenger:3"), g(4, "W8 W5", "soldier:5 rioter:2"),
             g(5, "W9 W5", "hound:5")),
        wave("工业围剿·渗透", g(3, "W3 N1 W9", "hound:5 fast:4"), g(2, "W2 N2 W6", "fast:5 basic:3"),
             g(6, "W4 W5", "rioter:3 soldier:3")),
        wave("工业围剿·火线", g(1, "W1 W9 W5", "caster:2 soldier:4"), g(2, "W2 W5", "caster:2 scavenger:4"),
             g(4, "W8 W5", "bomber:4"), g(5, "W9 W5", "hound:4")),
        wave("工业围剿·重锤", g(5, "W1 W9 W5", "rioter_elite:1 rioter:3"), g(6, "W4 W5", "rioter:3 soldier:4"),
             g(3, "W3 N1 W9", "fast:6")),
        wave("工业围剿·四面", g(1, "W7 W6 W5", "soldier:4"), g(2, "W2 W5", "scavenger:4"),
             g(3, "W3 W9 W5", "soldier:4"), g(4, "W8 W5", "scavenger:4"), g(6, "W4 W5", "bomber:3")),
        wave("工业围剿·爆破", g(3, "W3 W9 W5", "bomber:4 basic:4"), g(4, "W8 W5", "bomber:3 rioter:3"),
             g(2, "W2 N2 W6", "hound:6")),
        wave("工业围剿·压制", g(1, "W1 W9 W5", "caster_elite:1 soldier:5"), g(6, "W4 W5", "caster:3 scavenger:3"),
             g(5, "W9 W5", "rioter:4"), g(4, "W8 W5", "hound:4", 4.0)),
        wave("工业围剿·绞杀", g(2, "W2 W5", "rioter_elite:1 rioter:4"), g(3, "W3 N1 W9", "hound:5 fast:5"),
             g(1, "W7 W6 W5", "soldier:5 caster:2")),
        wave("工业围剿·收网", g(5, "W1 W9 W5", "soldier:6 bomber:3"), g(6, "W4 W5", "soldier:6 scavenger:3"),
             g(4, "W8 W5", "caster:3 rioter:3")),
        wave("工业围剿·合围", g(1, "W7 W6 W5", "rioter_elite:1 soldier:5"), g(2, "W2 N2 W6", "hound:6"),
             g(3, "W3 W9 W5", "caster_elite:1 scavenger:5"), g(4, "W8 W5", "rioter:4 bomber:3", 4.0),
             g(6, "W4 W5", "soldier:5", 8.0)),
    ],
}

CHAPTER3_HARD = {
    "id": "chapter3_hard", "floor": 3, "difficulty": "hard",
    "title": "难度·岩隘交火", "scene": "scene/chapter3/chapter3_hard.tscn",
    "stagger": 6.0,
    # 两道南北岩脊夹出中央隘道；岩脊中段断口为东西交火口，上下各一条 1 格岩缝；四台全部贴岩。
    "layout": [
        "########################################",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#............###PP......###............#",
        "#............###PP......###............#",
        "#............###........###............#",
        "#....##.................###............#",
        "#....##......###........###PP..........#",
        "#............###........###PP..........#",
        "#............###........###............#",
        "#......................................#",
        "#..................##..................#",
        "#..................##..................#",
        "#......................................#",
        "#..........PP###........###............#",
        "#..........PP###........###......##....#",
        "#............###........###......##....#",
        "#............###.......................#",
        "#............###......PP###............#",
        "#............###......PP###............#",
        "#............###........###............#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "########################################",
    ],
    "player_cell": [19, 18], "gate_cell": [20, 2],
    "spawn_cells": [door(5, 3), door(34, 3), door(5, 24), door(34, 24)],
    "checkpoints": points(W1=(8, 12), W2=(31, 12), W3=(8, 19), W4=(31, 20), W5=(20, 10),
                          W6=(19, 7), W7=(30, 7), W8=(20, 22), N1=(14, 8), N2=(25, 19)),
    "narrow_passages": [{"rect": [13, 8, 15, 8]}, {"rect": [24, 19, 26, 19]}],
    "surface_zones": [
        {"rect": [16, 1, 23, 26], "surface": "hardpan"},
        {"rect": [1, 12, 12, 15], "surface": "rubble"},
        {"rect": [27, 12, 38, 15], "surface": "rubble"},
    ],
    "dynamic_details": [],
    # 平台编号按 (bx, by) 排序：1=(11,16) 2=(16,5) 3=(22,20) 4=(27,9)
    "initial_guards": [{"enemy": "s_caster", "checkpoint": "W6", "platform": "TacticalPlatform2"},
                       {"enemy": "mortar", "checkpoint": "W7", "platform": "TacticalPlatform4"}],
    "waves": [
        wave("岩隘交火·前哨", g(1, "W1 W5", "blade:5 archer:3"), g(2, "W7 W2 W5", "shieldman:3 blade:4")),
        wave("岩隘交火·隧口", g(1, "N1 W5", "hound:6"), g(4, "N2 W8", "hound:5"),
             g(3, "W3 W8", "greatsword:2 archer:4")),
        wave("岩隘交火·对射", g(2, "W2 W5", "archer:5 s_caster:2"), g(3, "W3 W1 W5", "blade:5 shieldman:2"),
             g(1, "W1 W5", "yaoguai:4")),
        wave("岩隘交火·炮击", g(4, "W4 W8", "mortar:2 shieldman:3 blade:4"), g(1, "W1 W5", "baoling:4 archer:3"),
             g(2, "W7 W2 W5", "hound:5")),
        wave("岩隘交火·夹道", g(1, "N1 W5", "hound:6"), g(2, "W2 W5", "greatsword:3 blade:4"),
             g(3, "W3 W8", "rioter:4 archer:3")),
        wave("岩隘交火·空袭", g(2, "W7 W2 W5", "weilong:2 yaoguai:4"), g(3, "W3 W8", "baoling:5 blade:4"),
             g(4, "W4 W8", "s_caster:2 shieldman:3")),
        wave("岩隘交火·重装", g(1, "W1 W5", "greatsword:3 shieldman:4"), g(4, "W4 W8", "mortar:2 archer:4"),
             g(2, "W2 W5", "blade:5")),
        wave("岩隘交火·决断", g(1, "W1 W5", "s_caster_elite:1 blade:5"), g(2, "W7 W2 W5", "greatsword:3 archer:4"),
             g(3, "W3 W8", "weilong:2 baoling:4"), g(4, "N2 W8", "hound:6")),
    ],
}

CHAPTER3_EXTREME = {
    "id": "chapter3_extreme", "floor": 3, "difficulty": "extreme",
    "title": "高难·荒原合围", "scene": "scene/chapter3/chapter3_extreme.tscn",
    "stagger": 5.0,
    # 开阔荒原：八块风蚀岩围出破碎外环，五座贴岩高台俯瞰中心；六组红门（四角 + 左上 + 右下）合围。
    "layout": [
        "########################################",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#.................####.................#",
        "#.......###.......####.......###.......#",
        "#.......###PP.....PP.........###.......#",
        "#.......###PP.....PP.........###.......#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#....##..........................##....#",
        "#....##PP........................##....#",
        "#....##PP........................##....#",
        "#....##..........................##....#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#.......###.........PP.....PP###.......#",
        "#.......###.........PP.....PP###.......#",
        "#.......###.......####.......###.......#",
        "#.................####.................#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "#......................................#",
        "########################################",
    ],
    "player_cell": [20, 14], "gate_cell": [20, 25],
    "spawn_cells": [door(4, 3), door(35, 3), door(4, 24), door(35, 24), door(3, 9), door(36, 18)],
    "checkpoints": points(W1=(13, 4), W2=(26, 4), W3=(13, 23), W4=(26, 23), W5=(20, 11),
                          W6=(15, 9), W7=(24, 18), W8=(32, 10), W9=(7, 17)),
    "narrow_passages": [],
    "surface_zones": [
        {"rect": [13, 9, 26, 18], "surface": "hardpan"},
        {"rect": [1, 1, 17, 4], "surface": "rubble"},
        {"rect": [22, 23, 38, 26], "surface": "rubble"},
    ],
    "dynamic_details": [],
    # 平台编号按 (bx, by) 排序：1=(7,13) 2=(11,7) 3=(18,7) 4=(20,19) 5=(27,19)
    "initial_guards": [{"enemy": "s_caster", "checkpoint": "W6", "platform": "TacticalPlatform3"},
                       {"enemy": "mortar", "checkpoint": "W7", "platform": "TacticalPlatform5"},
                       {"enemy": "s_caster", "checkpoint": "W9", "platform": "TacticalPlatform1"}],
    "waves": [
        wave("荒原合围·围拢", g(1, "W1 W6 W5", "blade:5 archer:3"), g(4, "W4 W7 W5", "blade:5 shieldman:3"),
             g(5, "W6 W5", "hound:6")),
        wave("荒原合围·游骑", g(2, "W2 W8 W5", "hound:6 rioter:3"), g(3, "W3 W7 W5", "blade:5 archer:3"),
             g(6, "W7 W5", "yaoguai:5")),
        wave("荒原合围·对射", g(1, "W1 W6 W5", "archer:5 s_caster:2"), g(2, "W2 W8 W5", "shieldman:4 blade:4"),
             g(3, "W3 W7 W5", "baoling:5"), g(6, "W7 W5", "archer:4")),
        wave("荒原合围·炮阵", g(4, "W4 W7 W5", "mortar:2 shieldman:4"), g(5, "W6 W5", "greatsword:3 blade:4"),
             g(2, "W2 W8 W5", "baoling:4 yaoguai:4")),
        wave("荒原合围·重锤", g(1, "W1 W6 W5", "greatsword:3 shieldman:3"), g(3, "W3 W7 W5", "greatsword:3 blade:4"),
             g(6, "W7 W5", "hound:6"), g(2, "W2 W8 W5", "archer:4")),
        wave("荒原合围·空袭", g(2, "W2 W8 W5", "weilong:2 baoling:5"), g(5, "W6 W5", "yaoguai:5 blade:4"),
             g(4, "W4 W7 W5", "s_caster:2 archer:4")),
        wave("荒原合围·绞索", g(1, "W1 W2 W8", "hound:6"), g(3, "W3 W4 W7", "hound:6"),
             g(6, "W7 W5", "rioter:4 greatsword:3"), g(5, "W6 W5", "s_caster_elite:1 blade:5")),
        wave("荒原合围·烈焰", g(2, "W2 W8 W5", "s_caster:3 shieldman:4"), g(4, "W4 W7 W5", "mortar:2 archer:4"),
             g(1, "W1 W6 W5", "baoling:4 yaoguai:4"), g(3, "W3 W7 W5", "blade:5")),
        wave("荒原合围·压境", g(5, "W6 W5", "greatsword:4 shieldman:3"), g(6, "W7 W5", "weilong:2 archer:4"),
             g(3, "W3 W7 W5", "rioter:5 blade:4"), g(2, "W2 W8 W5", "hound:6")),
        wave("荒原合围·终局", g(1, "W1 W6 W5", "s_caster_elite:1 greatsword:3 blade:4"),
             g(2, "W2 W8 W5", "mortar:2 shieldman:4"), g(3, "W3 W7 W5", "weilong:2 baoling:4"),
             g(4, "W4 W7 W5", "archer:5 blade:4"), g(6, "W7 W5", "hound:6")),
    ],
}

ROOMS = [FLOOR2_HARD, FLOOR2_EXTREME, CHAPTER3_HARD, CHAPTER3_EXTREME]


# =============================================================================
# 瓦片
# =============================================================================

def floor3_platform_tiles(blocks: list) -> dict:
    """第 n 座（按 (bx,by) 排序）高台用第 n%3 套变体；块内 4 格取该变体的 2x2 四象限。"""
    result = {}
    for index, (bx, by, _walls) in enumerate(sorted(blocks)):
        variant = index % len(c3.PLATFORM_VARIANTS)
        for dx, dy in c3.PLATFORM_CORNERS:
            result[(bx + dx, by + dy)] = (dx, variant * 2 + dy)
    return result


def floor3_tile(room: dict, x: int, y: int, ch: str, platform_tiles: dict) -> tuple:
    """返回 (source, atlas_x, atlas_y)：崖壁复用 cliff_coords；地面沿用章三的门垫/墙脚口径。"""
    grid = room["layout"]
    if ch == "#":
        ax, ay = c3.cliff_coords(grid, x, y)
        return 0, ax, ay
    if ch == "P":
        ax, ay = platform_tiles[(x, y)]
        return 3, ax, ay
    gate_x, gate_y = room["gate_cell"]
    if abs(gate_x - x) <= 1 and abs(gate_y - y) <= 1:
        return 0, 5, 2  # 出口垫层
    for dx, dy in ((1, 0), (0, 1), (-1, 0), (0, -1)):
        nx, ny = x + dx, y + dy
        if 0 <= ny < len(grid) and 0 <= nx < len(grid[ny]) and grid[ny][nx] in "#P":
            return 0, 7, 2  # 墙脚/台脚过渡带
    surface = "sand"
    for zone in room.get("surface_zones", []):
        a, b, c, d = zone["rect"]
        if a <= x <= c and b <= y <= d:
            surface = zone["surface"]
    if surface == "hardpan":
        return 0, 5, 0
    if surface == "rubble":
        return 0, 3, 0
    speck = (x + 2 * y) % 11  # 沙地稀疏踏痕/亮斑
    if speck == 0:
        return 0, 2, 0
    if speck == 5:
        return 0, 1, 0
    return 0, 0, 0


def ground_tiles(room: dict) -> list:
    """逐排返回 [(x, y, source, ax, ay), ...]。"""
    rows = []
    if room["floor"] == 2:
        for y, line in enumerate(room["layout"]):
            rows.append([(x, y) + tuple(f2.tile_at(room, x, y, ch)) for x, ch in enumerate(line)])
        return rows
    blocks, _errors = c3.platform_blocks(c3.grid_of(room))
    platform_tiles = floor3_platform_tiles(blocks)
    for y, line in enumerate(room["layout"]):
        rows.append([(x, y) + tuple(floor3_tile(room, x, y, ch, platform_tiles)) for x, ch in enumerate(line)])
    return rows


def overlay_tiles(room: dict) -> list:
    cells = [(gx, gy, 1, 0, 0) for spawn in room["spawn_cells"] for gx, gy in spawn["gate_cells"]]
    cells.append((room["gate_cell"][0], room["gate_cell"][1], 1, 0, 0))
    cells += [(d["cell"][0], d["cell"][1], 2, 0, d.get("atlas_y", 2)) for d in room.get("dynamic_details", [])]
    return cells


def cell_bytes(cell: tuple) -> str:
    x, y, source, ax, ay = cell
    return ", ".join(str(b) for b in struct.pack("<hhHHHH", x, y, source, ax, ay, 0))


def packed(lines: list) -> str:
    """TileMapLayer 数据：uint16 版本头 0 + 每格 12 字节；十进制写出，一行一组。"""
    return "PackedByteArray(0, 0,\n" + ",\n".join(lines) + ")"


def decode_packed(text: str) -> list:
    values = [int(v) for v in re.split(r"[,\s]+", text.strip()) if v]
    raw = bytes(values)
    return [struct.unpack_from("<hhHHHH", raw, 2 + i * 12)[:5] for i in range((len(raw) - 2) // 12)]


# =============================================================================
# 自检
# =============================================================================

def floor3_blocks(room: dict) -> list:
    blocks, _errors = c3.platform_blocks(c3.grid_of(room))
    return sorted(blocks)


def check_common(room: dict) -> None:
    rid = room["id"]
    names = set(room["checkpoints"])
    spawn_names = {"SpawnPoint%d" % (i + 1) for i in range(len(room["spawn_cells"]))}
    roster = FLOOR_ROSTER[room["floor"]]
    for index, w in enumerate(room["waves"], 1):
        check(bool(w["groups"]), "%s 第%d波有小队" % (rid, index))
        for group in w["groups"]:
            check(group["spawn_point"] in spawn_names, "%s 第%d波出生点存在" % (rid, index), group["spawn_point"])
            missing = [p for p in group["route"] if p not in names]
            check(not missing, "%s 第%d波路线检查点存在" % (rid, index), str(missing))
            for entry in group["entries"]:
                key = entry["enemy"]
                check(key in roster, "%s 只用本层已有敌人" % rid, key)
                if key in ENEMY_SCENES:
                    check((ROOT / enemy_path(key).replace("res://", "")).exists(), "%s 敌人场景存在" % rid, key)
                check(entry["count"] > 0, "%s 数量为正" % rid, key)
    for guard in room["initial_guards"]:
        check(guard["enemy"] in roster, "%s 驻守敌人属本层" % rid, guard["enemy"])
        check(guard["checkpoint"] in names, "%s 驻守检查点存在" % rid, guard["checkpoint"])
    for name in list(names) + sorted(spawn_names):
        check(c3.name_is_safe(name), "%s 标记名可作节点名" % rid, name)
    target = ROOT / room["scene"]
    if target.exists():
        check("metadata/editor_owned_layout = true" not in target.read_text(encoding="utf-8"),
              "%s 未被编辑器接手（否则拒绝覆盖）" % rid, room["scene"])


def check_floor2(room: dict) -> None:
    try:
        f2.validate_layout(room)  # 断言式：任一失败抛 AssertionError
    except AssertionError as error:
        check(False, "%s floor2_geometry.validate_layout" % room["id"], str(error))


def check_floor3(room: dict) -> None:
    rid = room["id"]
    grid = c3.grid_of(room)
    layout = room["layout"]
    bad_rows = [i for i, row in enumerate(layout) if len(row) != c3.COLS]
    bad_chars = sorted({ch for row in layout for ch in row} - set("#.P"))
    check(len(layout) == c3.ROWS and not bad_rows and not bad_chars, "%s 画布 28x40 且字符仅 # . P" % rid,
          "rows=%d 异常行=%s 非法字符=%s" % (len(layout), bad_rows[:4], bad_chars))
    if bad_rows or len(layout) != c3.ROWS:
        return
    floors = {(x, y) for y in range(c3.ROWS) for x in range(c3.COLS) if grid[y][x] == "."}
    reach = c3.walkable(floors, tuple(room["player_cell"]))
    check(reach == floors, "%s 可走集无孤岛" % rid, "孤岛=%s" % sorted(floors - reach)[:6])
    markers = [("player", room["player_cell"]), ("gate", room["gate_cell"])]
    markers += [("SpawnPoint%d" % (i + 1), s["cell"]) for i, s in enumerate(room["spawn_cells"])]
    markers += [(k, v["cell"]) for k, v in room["checkpoints"].items() if not k.startswith("N")]
    bad = [n for n, (x, y) in markers if (x, y) not in reach or not c3.clear3(grid, x, y)]
    check(not bad, "%s 全部标记可达且 3x3 净空" % rid, str(bad))
    bad_narrow = [k for k, v in room["checkpoints"].items() if k.startswith("N") and tuple(v["cell"]) not in reach]
    check(not bad_narrow, "%s 窄路检查点可达" % rid, str(bad_narrow))
    for passage in room.get("narrow_passages", []):
        a, b, c, d = passage["rect"]
        check(all((x, y) in floors for x in range(a, c + 1) for y in range(b, d + 1)), "%s 窄路畅通" % rid, str(passage))
    landings = []
    for i, spawn in enumerate(room["spawn_cells"]):
        check(len(spawn["gate_cells"]) >= 2, "%s SpawnPoint%d 至少两扇红门" % (rid, i + 1))
        for x, y in spawn["gate_cells"]:
            ok = all((a, b) in reach for a in range(x - 1, x + 2) for b in range(y, y + 3))
            check(ok, "%s 红门 (%d,%d) 与落点 3x3 余量可走" % (rid, x, y))
            landings.append((x, y + 1))
    near = min(math.dist(room["player_cell"], p) for p in landings)
    check(near >= 5, "%s 玩家距红门落点 >= 5 格" % rid, "%.1f" % near)
    blocks, errors = c3.platform_blocks(grid)
    want = 5 if room["difficulty"] == "extreme" else 4
    check(not errors and len(blocks) == want, "%s 高台 %d 座且严格 2x2" % (rid, want), "%d %s" % (len(blocks), errors))
    check(sum(n >= 2 for _x, _y, n in blocks) >= 2, "%s 至少两座贴岩高台" % rid)
    for bx, by, _n in blocks:
        quad = {(bx, by), (bx + 1, by), (bx, by + 1), (bx + 1, by + 1)}
        sides = {(qx + dx, qy + dy) for qx, qy in quad for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))} - quad
        approach = sides & reach
        check(len(approach) >= 4, "%s 高台 (%d,%d) 至少 4 个可达登台格" % (rid, bx, by), str(len(approach)))
    count = len(blocks)
    for guard in room["initial_guards"]:
        match = re.fullmatch(r"TacticalPlatform(\d+)", guard.get("platform", ""))
        check(match is not None and 1 <= int(match.group(1)) <= count, "%s 驻台守卫的平台存在" % rid, str(guard))
        cell = room["checkpoints"][guard["checkpoint"]]["cell"]
        check(min(math.dist(cell, p) for p in landings) >= 2, "%s 守卫距红门落点 >= 2 格" % rid, guard["checkpoint"])
    check(room["player_cell"] != room["checkpoints"]["W5"]["cell"], "%s 玩家不占汇合点 W5" % rid)


def pressure(room: dict) -> dict:
    counts = [sum(e["count"] for gr in w["groups"] for e in gr["entries"]) for w in room["waves"]]
    elites = sum(e["count"] for w in room["waves"] for gr in w["groups"] for e in gr["entries"] if e["enemy"] in ELITES)
    elites += sum(1 for gd in room["initial_guards"] if gd["enemy"] in ELITES)
    return {"waves": len(counts), "enemies": sum(counts), "peak": max(counts), "elites": elites,
            "guards": len(room["initial_guards"]), "spawns": len(room["spawn_cells"]),
            "max_groups": max(len(w["groups"]) for w in room["waves"])}


def check_pressure() -> None:
    """高难图在总量、单波峰值、精英、出生方向、驻守上全部不低于难图，且总量与峰值严格更高。"""
    for floor in (2, 3):
        hard = pressure(next(r for r in ROOMS if r["floor"] == floor and r["difficulty"] == "hard"))
        extreme = pressure(next(r for r in ROOMS if r["floor"] == floor and r["difficulty"] == "extreme"))
        check(extreme["enemies"] > hard["enemies"] and extreme["peak"] > hard["peak"],
              "第%d层高难总量与峰值高于难图" % floor, "%s vs %s" % (extreme, hard))
        for key in ("waves", "elites", "guards", "spawns", "max_groups"):
            check(extreme[key] >= hard[key], "第%d层高难 %s 不低于难图" % (floor, key), "%s vs %s" % (extreme[key], hard[key]))


# =============================================================================
# 烘焙
# =============================================================================

OVERLAY_SUBS = [
    '\n[sub_resource type="TileSetAtlasSource" id="RedGate"]\ntexture = ExtResource("3")\n'
    'texture_region_size = Vector2i(16, 32)\n0:0/animation_speed = 4.0\n'
    '0:0/animation_frame_0/duration = 1.0\n0:0/animation_frame_1/duration = 1.0\n'
    '0:0/animation_frame_2/duration = 1.0\n0:0/animation_frame_3/duration = 1.0\n0:0/0 = 0',
    '\n[sub_resource type="TileSetAtlasSource" id="DynamicDetail"]\ntexture = ExtResource("3")\n'
    '0:2/animation_speed = 8.0\n0:2/animation_frame_0/duration = 1.0\n0:2/animation_frame_1/duration = 1.0\n'
    '0:2/animation_frame_2/duration = 1.0\n0:2/animation_frame_3/duration = 1.0\n0:2/0 = 0\n'
    '0:4/animation_speed = 8.0\n0:4/animation_frame_0/duration = 1.0\n0:4/animation_frame_1/duration = 1.0\n'
    '0:4/animation_frame_2/duration = 1.0\n0:4/animation_frame_3/duration = 1.0\n0:4/0 = 0',
    '\n[sub_resource type="TileSet" id="Overlay"]\nsources/1 = SubResource("RedGate")\n'
    'sources/2 = SubResource("DynamicDetail")',
]


def scene_text(room: dict) -> str:
    floor3 = room["floor"] == 3
    level_id = "8" if floor3 else "7"
    parts = ['[gd_scene format=3]\n',
             '[ext_resource type="PackedScene" path="res://scene/base_level.tscn" id="1"]',
             '[ext_resource type="TileSet" path="res://resources/%s_tileset.tres" id="2"]' % ("floor3" if floor3 else "floor2"),
             '[ext_resource type="Texture2D" path="res://resources/texture/tiles_dynamic.png" id="3"]',
             '[ext_resource type="Script" path="res://scene/world/level_builder.gd" id="4"]',
             '[ext_resource type="PackedScene" path="res://scene/player.tscn" id="5"]',
             '[ext_resource type="Script" path="res://scene/floor2/floor2_room.gd" id="6"]']
    if floor3:
        parts.append('[ext_resource type="PackedScene" path="res://scene/tactical_platform.tscn" id="7"]')
    parts.append('[ext_resource type="Resource" path="res://resources/config/%s_level.tres" id="%s"]' % (room["id"], level_id))
    parts += OVERLAY_SUBS
    parts.append('\n[node name="%s" instance=ExtResource("1")]\nscript = ExtResource("6")\nreward_room = false\n'
                 'reward_id = ""\nroom_title = "%s"' % (room["id"], room["title"]))
    guards = []
    for guard in room["initial_guards"]:
        text = '{"scene": "%s", "checkpoint": "%s"' % (enemy_path(guard["enemy"]), guard["checkpoint"])
        if floor3:
            text += ', "platform": "%s"' % guard["platform"]
        guards.append(text + "}")
    parts.append("initial_guards = Array[Dictionary]([%s])" % ", ".join(guards))
    multiplier = HP_MULTIPLIER[room["floor"]]
    if multiplier is not None:
        parts.append("ordinary_enemy_hp_multiplier = %.1f\nboss_hp_multiplier = %.1f" % (multiplier, multiplier))
    parts.append('\n[node name="WaveSpawner" parent="." index="0"]\nlevel_config = ExtResource("%s")\n'
                 'combat_music = "alt"' % level_id)
    parts.append('\n[node name="LevelGate" parent="." index="1"]\nposition = %s\nnext_level_path = "%s"\n'
                 'gate_radius = 15.0' % (c3.vec(room["gate_cell"]), FLOOR_BOSS[room["floor"]]))
    ground = [", ".join(cell_bytes(c) for c in row) for row in ground_tiles(room)]
    parts.append('\n[node name="GroundTileMapLayer" type="TileMapLayer" parent="." index="3"]\n'
                 'tile_set = ExtResource("2")\ntile_map_data = ' + packed(ground))
    parts.append('\n[node name="OverLayTileMapLayer" type="TileMapLayer" parent="." index="4"]\n'
                 'tile_set = SubResource("Overlay")\ntile_map_data = ' + packed([cell_bytes(c) for c in overlay_tiles(room)]))
    for i, spawn in enumerate(room["spawn_cells"]):
        doors = ", ".join(c3.vec([x, y + 1]) for x, y in spawn["gate_cells"])
        parts.append('\n[node name="SpawnPoint%d" type="Marker2D" parent="."]\nposition = %s\n'
                     'metadata/door_positions = Array[Vector2]([%s])' % (i + 1, c3.vec(spawn["cell"]), doors))
    for name, point in room["checkpoints"].items():
        parts.append('\n[node name="%s" type="Marker2D" parent="."]\nposition = %s' % (name, c3.vec(point["cell"])))
    if floor3:
        for order, block in enumerate(floor3_blocks(room), start=1):
            cx, cy = c3.platform_center(block, room)
            parts.append('\n[node name="TacticalPlatform%d" parent="." instance=ExtResource("7")]\n'
                         'position = Vector2(%d, %d)\nplatform_size = Vector2(32, 32)' % (order, cx, cy))
    parts.append('\n[node name="LevelBuilder" type="Node2D" parent="."]\nscript = ExtResource("4")\n'
                 'build_wide_navigation = false')
    parts.append('\n[node name="Player" parent="." instance=ExtResource("5")]\nposition = ' + c3.vec(room["player_cell"]))
    if floor3:
        parts.append('\n[node name="Camera2D" type="Camera2D" parent="Player" index="4"]\ntop_level = true\n'
                     'zoom = Vector2(1.1, 1.1)\nlimit_left = 0\nlimit_top = 0\nlimit_right = 640\n'
                     'limit_bottom = 448\nposition = Vector2(320, 224)\n')
    else:
        parts.append('\n[node name="Camera2D" type="Camera2D" parent="Player" index="4"]\n'
                     'zoom = Vector2(1.5,1.5)\nlimit_left = 0\nlimit_top = 0\nlimit_right = 512\n'
                     'limit_bottom = 384\nposition = Vector2(0,0)\n')
    return "\n".join(parts)


def wave_text(room: dict, w: dict) -> str:
    used = []
    for group in w["groups"]:
        for entry in group["entries"]:
            if entry["enemy"] not in used:
                used.append(entry["enemy"])
    lines = ['[gd_resource type="Resource" script_class="WaveConfig" format=3]', '',
             '[ext_resource type="Script" path="res://resources/config/wave_config.gd" id="1_wave"]',
             '[ext_resource type="Script" path="res://resources/config/spawn_group.gd" id="2_group"]',
             '[ext_resource type="Script" path="res://resources/config/spawn_entry.gd" id="3_entry"]']
    lines += ['[ext_resource type="PackedScene" path="%s" id="s%d"]' % (enemy_path(k), i) for i, k in enumerate(used)]
    lines.append('')
    group_ids = []
    for gi, group in enumerate(w["groups"]):
        entry_ids = []
        for ei, entry in enumerate(group["entries"]):
            entry_ids.append("E%d_%d" % (gi, ei))
            lines += ['[sub_resource type="Resource" id="%s"]' % entry_ids[-1], 'script = ExtResource("3_entry")',
                      'enemy_scene = ExtResource("s%d")' % used.index(entry["enemy"]),
                      'count = %d' % entry["count"], '']
        group_ids.append("G%d" % gi)
        lines += ['[sub_resource type="Resource" id="G%d"]' % gi, 'script = ExtResource("2_group")',
                  'spawn_point_name = "%s"' % group["spawn_point"],
                  'spawn_entries = Array[ExtResource("3_entry")]([%s])' % ", ".join('SubResource("%s")' % e for e in entry_ids)]
        delay = room["stagger"] * gi + group["delay"]
        if delay > 0:
            lines.append('start_delay = %g' % delay)
        lines += ['patrol_points = Array[String]([%s])' % ", ".join('"%s"' % p for p in group["route"]), '']
    lines += ['[resource]', 'script = ExtResource("1_wave")', 'wave_name = "%s"' % w["name"],
              'delay_before_start = 3.0',
              'spawn_groups = Array[ExtResource("2_group")]([%s])' % ", ".join('SubResource("%s")' % i for i in group_ids), '']
    return "\n".join(lines)


def level_text(room: dict) -> str:
    lines = ['[gd_resource type="Resource" script_class="LevelConfig" format=3]',
             '[ext_resource type="Script" path="res://resources/config/level_config.gd" id="level"]',
             '[ext_resource type="Script" path="res://resources/config/wave_config.gd" id="wave"]']
    for index in range(1, len(room["waves"]) + 1):
        lines.append('[ext_resource type="Resource" path="res://resources/config/%s_wave_%d.tres" id="W%d"]'
                     % (room["id"], index, index))
    lines += ['', '[resource]', 'script = ExtResource("level")', 'level_name = "%s"' % room["title"],
              'waves = Array[ExtResource("wave")]([%s])' % ", ".join('ExtResource("W%d")' % i
                                                                     for i in range(1, len(room["waves"]) + 1)), '']
    return "\n".join(lines)


def outputs(room: dict) -> dict:
    files = {room["scene"]: scene_text(room),
             "resources/config/%s_level.tres" % room["id"]: level_text(room)}
    for index, w in enumerate(room["waves"], 1):
        files["resources/config/%s_wave_%d.tres" % (room["id"], index)] = wave_text(room, w)
    return files


# =============================================================================
# 复验（读回盘上文件）
# =============================================================================

def verify(room: dict) -> list:
    problems = []
    path = ROOT / room["scene"]
    data = path.read_text(encoding="utf-8")
    for needle in ('room_title = "%s"' % room["title"], 'next_level_path = "%s"' % FLOOR_BOSS[room["floor"]],
                   'script = ExtResource("6")', "%s_level.tres" % room["id"]):
        if needle not in data:
            problems.append("%s 缺少 %s" % (room["id"], needle))
    match = re.search(r'name="GroundTileMapLayer".*?tile_map_data = PackedByteArray\(([^)]*)\)', data, re.S)
    if match is None:
        return problems + ["%s 地面层无 tile_map_data" % room["id"]]
    got = decode_packed(match.group(1))
    want = [cell for row in ground_tiles(room) for cell in row]
    if got != want:
        diff = [(w, g_) for w, g_ in zip(want, got) if w != g_][:3]
        problems.append("%s 地面瓦片与规则不一致：%d/%d %s" % (room["id"], len(got), len(want), diff))
    if data.count('[node name="SpawnPoint') != len(room["spawn_cells"]):
        problems.append("%s 出生点数量" % room["id"])
    if room["floor"] == 3 and data.count('instance=ExtResource("7")') != len(floor3_blocks(room)):
        problems.append("%s 高台节点数量" % room["id"])
    for index in range(1, len(room["waves"]) + 1):
        if not (CONF / ("%s_wave_%d.tres" % (room["id"], index))).exists():
            problems.append("%s 缺第 %d 波资源" % (room["id"], index))
    return problems


def main() -> int:
    check_only = "--check" in sys.argv
    for room in ROOMS:
        check_common(room)
        if room["floor"] == 2:
            check_floor2(room)
        else:
            check_floor3(room)
    check_pressure()
    c3.check_textures([])
    c3.check_tileset_text(c3.TILESET.read_text(encoding="utf-8"), c3.check)
    FAILURES.extend(c3.FAILURES)
    report = []
    for room in ROOMS:
        stats = pressure(room)
        report.append("%-17s %s 波=%d 敌=%d 峰值=%d 精英=%d 驻守=%d 出生点=%d 单波最多小队=%d" % (
            room["id"], room["title"], stats["waves"], stats["enemies"], stats["peak"], stats["elites"],
            stats["guards"], stats["spawns"], stats["max_groups"]))
    print("\n".join(report))
    print("EARLY_CHALLENGE_PRECHECK: failed=%d" % len(FAILURES))
    if FAILURES:
        for failure in FAILURES:
            print("  FAIL " + failure)
        print("EARLY_CHALLENGE_PRECHECK_FAIL: 未写任何文件")
        return 1
    if check_only:
        print("EARLY_CHALLENGE_PRECHECK_PASS: --check 模式，未写文件")
        return 0
    written = []
    for room in ROOMS:
        for rel, text in outputs(room).items():
            (ROOT / rel).write_text(text, encoding="utf-8", newline="\n")
            written.append(rel)
    problems = [p for room in ROOMS for p in verify(room)]
    print("EARLY_CHALLENGE_BUILD: 写出 %d 个文件" % len(written))
    for problem in problems:
        print("  FAIL " + problem)
    try:
        ARTIFACTS.mkdir(parents=True, exist_ok=True)
        (ARTIFACTS / "build_log.txt").write_text("\n".join(report + written + problems) + "\n", encoding="utf-8")
    except OSError as error:
        print("[warn] 过程日志未写出：%s" % error)
    if problems:
        return 1
    print("EARLY_CHALLENGE_BUILD_PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
