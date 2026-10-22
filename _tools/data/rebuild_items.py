"""Rebuild the pickup resources and every enemy drop pool.

Contract enforced here (see docs/assets.md + docs/gameplay.md):
  * every *drop* is a temporary effect - nothing writes GameState
  * only the reward rooms grant run-permanent upgrades
  * the duplicate shield item (pickup_battery) is gone; the permanent-damage
    drop (pickup_damage) becomes the temporary 穿甲弹 pierce item
  * fresh 16x16 icons from _tools/assets/pickup_icons.py are wired in directly (no more
    AtlasTexture regions that do not line up with the 16px grid)

Usage:
    python _tools/data/rebuild_items.py            # dry run
    python _tools/data/rebuild_items.py --apply
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "resources" / "config"
ENEMY = ROOT / "resources" / "enemies"
PICKUP = ROOT / "resources" / "pickups"


def enemy_dir(key: str):
    """敌人资源按阵营分目录（口径与 scene/combat/enemy_paths.gd 的 EnemyPaths 一致）。"""
    if key.startswith("enemy_reunion_") or key == "enemy_floor2_fast":
        return ENEMY / "reunion"
    if key.startswith("enemy_sarkaz_") or key == "enemy_skullshatterer":
        return ENEMY / "sarkaz"
    if key.startswith("enemy_drone_"):
        return ENEMY / "drone"
    return ENEMY / "common"


def config_path(name: str):
    """道具 -> resources/pickups/；敌人 -> resources/enemies/<阵营>/；其余（波次/关卡）-> resources/config/。"""
    if name.startswith("pickup_"):
        return PICKUP / ("%s.tres" % name)
    if name.startswith("enemy_"):
        return enemy_dir(name) / ("%s.tres" % name)
    return CONFIG / ("%s.tres" % name)


SCRIPT_LINE = '[ext_resource type="Script" path="res://resources/pickups/pickup_config.gd" id="1"]'

# name -> (body lines, icon path)
ATLAS = "res://resources/pickups/atlas/%s.tres"
ICON = "res://resources/pickups/icons/%s.png"
PICKUPS: dict[str, tuple[list[str], str]] = {
    "pickup_speed": (
        [
            "pickup_type = 0",
            'display_name = "疾行注射 · 移速×1.5（6秒）"',
            "drop_weight = 14.0",
            'duration = 6.0',
            'move_speed_multiplier = 1.5',
            "fire_rate_multiplier = 0.5",
        ],
        # 用户明确表示最早这三件的原始美术是满意的，回滚到原 AtlasTexture
        ATLAS % "pickup_speed",
    ),
    "pickup_rapid": (
        [
            "pickup_type = 1",
            'display_name = "扳机过载 · 攻速×1.35（5秒）"',
            "drop_weight = 13.0",
            "duration = 5.0",
            'fire_rate_multiplier = 0.675',
        ],
        ATLAS % "pickup_rapid",
    ),
    "pickup_spiral": (
        [
            "pickup_type = 2",
            'display_name = "状态强化（6秒）"',
            "drop_weight = 5.0",
            "duration = 6.0",
            "fire_rate_multiplier = 6.0",
            "player_form_mode = 1",
            "shot_pattern = 1",
        ],
        ATLAS % "pickup_spiral",
    ),
    "pickup_shield": (
        [
            "pickup_type = 3",
            'display_name = "战术力场 · +1护盾"',
            "drop_weight = 12.0",
            "duration = 0.0",
            "fire_rate_multiplier = 0.5",
            "shield_cells = 1",
        ],
        ICON % "icon_shield",
    ),
    "pickup_medkit": (
        [
            "pickup_type = 4",
            'display_name = "应急再生 · 2秒后回1生命"',
            "drop_weight = 8.0",
            'duration = 2.0',
            "fire_rate_multiplier = 0.5",
            "heal_amount = 1",
        ],
        ICON % "icon_medkit",
    ),
    "pickup_pierce": (
        [
            "pickup_type = 6",
            'display_name = "穿甲弹 · 子弹穿透3敌（10秒）"',
            "drop_weight = 7.0",
            "duration = 10.0",
            "fire_rate_multiplier = 0.5",
            "pierce_count = 3",
        ],
        ICON % "icon_pierce",
    ),
    "pickup_shockwave": (
        [
            "pickup_type = 7",
            'display_name = "震荡弹 · 半径80，伤害3"',
            "drop_weight = 8.0",
            "duration = 0.0",
            "fire_rate_multiplier = 0.5",
            'shockwave_radius = 80.0',
            'shockwave_damage = 3',
        ],
        ICON % "icon_shockwave",
    ),
    "pickup_slowfield": (
        [
            "pickup_type = 8",
            'display_name = "滞缓力场 · 6秒减速区"',
            "drop_weight = 6.0",
            "duration = 0.0",
            "fire_rate_multiplier = 0.5",
            "slow_field_multiplier = 0.4",
            "slow_field_radius = 80.0",
            'slow_field_duration = 6.0',
        ],
        ICON % "icon_slow",
    ),
}

## 第一层只放最基础的五个（用户要求）：移速、射速、螺旋、护盾、回血。
## 对策群怪的三件（穿透/冲击波/滞缓）与其余强化留给第二层。
CH1_POOL: list[str] = [
    "pickup_speed",
    "pickup_rapid",
    "pickup_spiral",
    "pickup_shield",
    "pickup_medkit",
]

## 第二层的完整临时道具池（8 件）
CH2_POOL: list[str] = [
    "pickup_speed",
    "pickup_rapid",
    "pickup_shield",
    "pickup_medkit",
    "pickup_spiral",
    "pickup_pierce",
    "pickup_shockwave",
    "pickup_slowfield",
]

PICKUPS.update({
    "pickup_ally_shield": (["pickup_type = 9", 'display_name = "协同护盾 · 附近队友+1护盾"', "drop_weight = 8.0", "duration = 0.0", "fire_rate_multiplier = 0.5", "support_radius = 160.0"], ICON % "icon_ally_shield"),
    "pickup_ally_heal": (["pickup_type = 10", 'display_name = "急救支援 · 优先救治最低生命比例队友"', "drop_weight = 8.0", "duration = 0.0", "fire_rate_multiplier = 0.5"], ICON % "icon_ally_heal"),
    "pickup_silence_field": (["pickup_type = 11", 'display_name = "静默领域 · 4秒攻击封锁"', "drop_weight = 6.0", 'duration = 4.0', "fire_rate_multiplier = 0.5", "support_radius = 80.0"], ICON % "icon_silence_field"),
})
CH3_POOL = CH2_POOL + ["pickup_ally_shield", "pickup_ally_heal", "pickup_silence_field"]
DROP_POOL_TARGETS_CH3 = ["enemy_sarkaz_" + key for key in ("blade", "caster", "caster_elite", "greatsword", "archer", "mortar", "shieldman")] + ["enemy_drone_" + key for key in ("yaoguai", "baoling", "weilong")]

# Per-enemy weights do not mutate shared PickupConfig.drop_weight.
# Authored per-type rates and weights are the canonical early-floor balance.
DROP_PROFILES: dict[str, dict[str, object]] = {
    "enemy_basic": {"chance": 0.13, "items": {"pickup_speed": 5, "pickup_rapid": 3, "pickup_shield": 1}},
    "enemy_fast": {"chance": 0.23, "items": {"pickup_speed": 6, "pickup_shield": 2, "pickup_medkit": 1}},
    "enemy_shelled": {"chance": 0.38, "items": {"pickup_shield": 4, "pickup_medkit": 3, "pickup_rapid": 3}},
    "enemy_bomber": {"chance": 0.38, "items": {"pickup_shield": 3, "pickup_medkit": 3, "pickup_spiral": 1}},
    "enemy_ranged": {"chance": 0.23, "items": {"pickup_rapid": 5, "pickup_spiral": 2, "pickup_medkit": 2}},
    "enemy_bomber_elite": {"items": {"pickup_shield": 5, "pickup_medkit": 5, "pickup_spiral": 2}},
    "enemy_reunion_soldier": {"chance": 0.16, "items": {"pickup_speed": 4, "pickup_rapid": 3, "pickup_shield": 1}},
    "enemy_reunion_hound": {"chance": 0.10, "items": {"pickup_speed": 6, "pickup_shield": 2, "pickup_medkit": 1}},
    "enemy_reunion_scavenger": {"chance": 0.33, "items": {"pickup_medkit": 5, "pickup_shield": 3, "pickup_speed": 2}},
    "enemy_reunion_rioter": {"chance": 0.28, "items": {"pickup_shockwave": 5, "pickup_slowfield": 3, "pickup_medkit": 3}},
    "enemy_reunion_caster": {"chance": 0.23, "items": {"pickup_pierce": 5, "pickup_spiral": 3, "pickup_medkit": 2}},
    "enemy_reunion_rioter_elite": {"items": {"pickup_shockwave": 4, "pickup_slowfield": 4, "pickup_spiral": 3, "pickup_shield": 2}},
    "enemy_reunion_caster_elite": {"items": {"pickup_pierce": 4, "pickup_spiral": 4, "pickup_medkit": 3, "pickup_shield": 2}},
    "enemy_floor2_fast": {"chance": 0.28, "items": {"pickup_speed": 5, "pickup_slowfield": 3, "pickup_rapid": 2}},
    "enemy_sarkaz_blade": {"chance": 0.18, "items": {"pickup_speed": 5, "pickup_rapid": 3, "pickup_ally_shield": 2}},
    "enemy_sarkaz_caster": {"chance": 0.38, "items": {"pickup_silence_field": 3, "pickup_spiral": 2, "pickup_ally_heal": 4}},
    "enemy_sarkaz_caster_elite": {"chance": 0.38, "items": {"pickup_silence_field": 3, "pickup_spiral": 2, "pickup_ally_heal": 4}},
    "enemy_sarkaz_greatsword": {"chance": 0.48, "items": {"pickup_shockwave": 5, "pickup_pierce": 4, "pickup_medkit": 3}},
    "enemy_sarkaz_archer": {"chance": 0.28, "items": {"pickup_rapid": 5, "pickup_ally_shield": 4, "pickup_pierce": 3}},
    "enemy_sarkaz_mortar": {"chance": 0.43, "items": {"pickup_silence_field": 3, "pickup_slowfield": 4, "pickup_ally_heal": 4}},
    "enemy_sarkaz_shieldman": {"chance": 0.48, "items": {"pickup_pierce": 6, "pickup_shockwave": 4, "pickup_ally_shield": 3}},
    "enemy_drone_baoling": {"chance": 0.33, "items": {"pickup_shield": 4, "pickup_speed": 4, "pickup_medkit": 2}},
    "enemy_drone_weilong": {"chance": 0.68, "items": {"pickup_spiral": 5, "pickup_ally_heal": 5, "pickup_ally_shield": 4}},
    "enemy_drone_yaoguai": {"chance": 0.23, "items": {"pickup_speed": 5, "pickup_rapid": 4, "pickup_ally_heal": 2}},
}


def drop_profile(name: str, fallback_pool: list[str]) -> tuple[list[str], list[float], float | None]:
    """One canonical per-type profile, with old shared-weight fallback."""
    profile = DROP_PROFILES.get(name)
    if profile is None:
        return fallback_pool, [], None
    items = profile["items"]
    assert isinstance(items, dict) and items
    assert all(item in fallback_pool and float(weight) > 0 for item, weight in items.items())
    chance = float(profile["chance"]) if "chance" in profile else None
    assert chance is None or 0.0 <= chance <= 1.0
    return list(items), [float(value) for value in items.values()], chance

DROP_POOL = CH2_POOL  # 向后兼容的别名（默认池 = 第二层池）

RETIRED = ["pickup_battery", "pickup_damage"]

# 第一层敌人（含第一层的精英自爆虫与 Boss 庞贝）
DROP_POOL_TARGETS_CH1 = [
    "enemy_basic", "enemy_shelled", "enemy_fast", "enemy_bomber",
    "enemy_boss", "enemy_ranged", "enemy_reward", "enemy_bomber_elite",
]

# 第二层敌人（含碎骨与两个精英）
DROP_POOL_TARGETS_CH2 = [
    "enemy_reunion_soldier", "enemy_reunion_hound", "enemy_reunion_scavenger",
    "enemy_reunion_rioter", "enemy_reunion_caster",
    "enemy_reunion_rioter_elite", "enemy_reunion_caster_elite",
    "enemy_floor2_fast", "enemy_skullshatterer",
]

# Elite variants: cloned base stats with the elite multiplier fields switched on.
ELITES: dict[str, dict[str, object]] = {
    "enemy_bomber_elite": {
        "display_name": "精英自爆虫",
        "base": "enemy_bomber",
        "extra": [
            "is_elite = true",
            "elite_hp_multiplier = 2.5",
            "elite_damage_multiplier = 1.5",
            "elite_scale = 1.25",
            "explode_radius = 44.0",
        ],
        "drop_chance": "1.0",
    },
    "enemy_reunion_caster_elite": {
        "display_name": "精英术士",
        "base": "enemy_reunion_caster",
        "extra": [
            "is_elite = true",
            "elite_hp_multiplier = 2.5",
            "elite_damage_multiplier = 1.5",
            "elite_scale = 1.2",
            "elite_tint = Color(1.35, 0.85, 0.6, 1)",
        ],
        "drop_chance": "1.0",
    },
    "enemy_reunion_rioter_elite": {
        "display_name": "精英暴徒",
        "base": "enemy_reunion_rioter",
        "extra": [
            "is_elite = true",
            "elite_hp_multiplier = 2.5",
            "elite_damage_multiplier = 1.5",
            "elite_scale = 1.2",
            "elite_tint = Color(1.35, 0.85, 0.6, 1)",
        ],
        "drop_chance": "1.0",
    },
}

# Direct numeric retunes applied while rewriting (chapter-2 speed enemies are
# still too fast for a 96 px/s player: the first pass only got them to 85/100).
NUMERIC_TWEAKS: dict[str, dict[str, str]] = {
    "enemy_reunion_hound": {"move_speed": "72.0"},
    "enemy_floor2_fast": {"move_speed": "84.0"},
}

KEEP_FIELDS = ("enemy_type", "max_hp", "move_speed", "collision_radius", "touch_damage",
               "explode_on_death", "explode_damage", "explode_radius")


def pickup_text(name: str) -> str:
    body, icon = PICKUPS[name]
    lines = [
        '[gd_resource type="Resource" script_class="PickupConfig" format=3]',
        "",
        SCRIPT_LINE,
        '[ext_resource type="Texture2D" path="%s" id="2"]' % icon,
        "",
        "[resource]",
        'script = ExtResource("1")',
    ]
    lines.extend(body)
    lines.append('icon_texture = ExtResource("2")')
    return "\n".join(lines) + "\n"


def parse_config(text: str) -> dict[str, str]:
    """Collect the scalar assignments inside the [resource] block."""
    body = text.split("[resource]", 1)[-1]
    found: dict[str, str] = {}
    for line in body.splitlines():
        if " = " in line and not line.startswith("["):
            key, value = line.split(" = ", 1)
            found[key.strip()] = value.strip()
    return found


def elite_text(name: str) -> str:
    spec = ELITES[name]
    base_path = enemy_dir(spec["base"]) / ("%s.tres" % spec["base"])
    base_source = base_path.read_text(encoding="utf-8")
    base = parse_config(base_source)
    frames = re.search(r'\[ext_resource type="SpriteFrames"(?: uid="[^"]*")? path="([^"]+)"', base_source)
    # Fields listed in `extra` win, so drop the base copy to avoid duplicate keys.
    overridden = {line.split(" = ", 1)[0] for line in spec["extra"]}  # type: ignore[union-attr]
    overridden.add("pickup_drop_chance")
    lines = [
        '[gd_resource type="Resource" script_class="EnemyConfig" format=3]',
        "",
        '[ext_resource type="Script" path="res://resources/enemies/enemy_config.gd" id="1"]',
    ]
    if frames is not None:
        lines.append('[ext_resource type="SpriteFrames" path="%s" id="2"]' % frames.group(1))
    lines.append("")
    lines.append("[resource]")
    lines.append('script = ExtResource("1")')
    for field in KEEP_FIELDS:
        if field in base and field not in overridden:
            lines.append("%s = %s" % (field, base[field]))
    if frames is not None:
        lines.append('enemy_frames = ExtResource("2")')
    lines.append('display_name = "%s"' % spec["display_name"])
    lines.extend(spec["extra"])  # type: ignore[arg-type]
    lines.append("pickup_drop_chance = %s" % spec["drop_chance"])
    return "\n".join(lines) + "\n"


def rewrite_drop_pool(text: str, name: str, pool: list[str]) -> str:
    """Replace the pickup ext_resources and the pickup_drop_configs assignment."""
    pool, weights, chance = drop_profile(name, pool)
    kept: list[str] = []
    tweaks = NUMERIC_TWEAKS.get(name, {})
    for line in text.splitlines():
        if "resources/pickups/pickup_" in line and line.startswith("[ext_resource"):
            continue
        if line.startswith("pickup_drop_configs = "):
            continue
        if line.startswith("pickup_drop_weights = "):
            continue
        if chance is not None and line.startswith("pickup_drop_chance = "):
            continue
        if " = " in line:
            key = line.split(" = ", 1)[0]
            if key in tweaks:
                line = "%s = %s" % (key, tweaks[key])
        kept.append(line)
    block = [
        '[ext_resource type="Script" path="res://resources/pickups/pickup_config.gd" id="pc"]',
    ]
    for index, item in enumerate(pool):
        block.append('[ext_resource type="Resource" path="res://resources/pickups/%s.tres" id="drop_%d"]'
                     % (item, index))
    refs = ", ".join('ExtResource("drop_%d")' % index for index in range(len(pool)))
    insert_at = 0
    for index, line in enumerate(kept):
        if line.startswith("[ext_resource"):
            insert_at = index + 1
    kept = kept[:insert_at] + block + kept[insert_at:]
    # Collapse the blank runs left behind by the removed lines.
    cleaned: list[str] = []
    for line in kept:
        if line == "" and cleaned and cleaned[-1] == "":
            continue
        cleaned.append(line)
    while cleaned and cleaned[-1] == "":
        cleaned.pop()
    cleaned.append('pickup_drop_configs = Array[ExtResource("pc")]([%s])' % refs)
    if weights:
        cleaned.append('pickup_drop_weights = Array[float]([%s])' % ', '.join(str(weight) for weight in weights))
    if chance is not None:
        cleaned.append('pickup_drop_chance = %.2f' % chance)
    return "\n".join(cleaned) + "\n"


def main() -> int:
    apply = "--apply" in sys.argv
    chapter3_only = "--chapter3-only" in sys.argv
    profiles_only = "--drop-profiles-only" in sys.argv
    files: dict[Path, str] = {}
    for name in PICKUPS:
        if profiles_only:
            continue
        if chapter3_only and name not in CH3_POOL[8:]:
            continue
        files[config_path(name)] = pickup_text(name)
    elite_texts: dict[str, str] = {}
    for name in ELITES:
        if chapter3_only or profiles_only:
            continue
        elite_texts[name] = elite_text(name)
        files[config_path(name)] = elite_texts[name]
    targets = DROP_POOL_TARGETS_CH3 if chapter3_only else DROP_POOL_TARGETS_CH1 + DROP_POOL_TARGETS_CH2 + DROP_POOL_TARGETS_CH3
    for name in targets:
        path = config_path(name)
        pool = CH3_POOL if name in DROP_POOL_TARGETS_CH3 else CH1_POOL if name in DROP_POOL_TARGETS_CH1 else CH2_POOL
        # Elites are always regenerated from their base so stale duplicates on
        # disk can never leak back in.
        if name in elite_texts:
            source = elite_texts[name]
        elif path.exists():
            source = path.read_text(encoding="utf-8")
        else:
            print("!! missing config, skipped: %s" % name)
            continue
        files[path] = rewrite_drop_pool(source, name, pool)
    if not apply:
        print("would write %d configs" % len(files))
        for path in sorted(files):
            print("  %s" % path.name)
        return 0
    for path, text in files.items():
        if text == "":
            continue
        path.write_text(text, encoding="utf-8")
    for name in ([] if chapter3_only or profiles_only else RETIRED):
        stale = CONFIG / ("%s.tres" % name)
        if stale.exists():
            stale.unlink()
            print("retired %s" % stale.name)
    print("wrote %d configs" % len(files))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
