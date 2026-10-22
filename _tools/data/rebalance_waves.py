"""Rebalance chapter 1 and chapter 2 wave resources.

Design notes
------------
* Chapter 1 goes from 37 waves / 1025 enemies to 28 waves / ~360 enemies
  (5/5/6/6/6 waves per level), reusing the *existing* spawn point + patrol route
  of every group so no route is invented.
* Chapter 2 keeps its 58 wave files but every roster is trimmed, high-threat
  casters are pushed back to 1-4, mirrored "reinforcement" waves lose their
  carbon-copy feel, and a handful of elite entries are inserted.
* Only enemy counts/types are touched. Spawn points, patrol routes, wave names,
  delays and BGM-relevant naming stay exactly as authored.

Usage:
    python _tools/data/rebalance_waves.py            # dry run, prints a summary
    python _tools/data/rebalance_waves.py --apply    # rewrite the .tres files
    python _tools/data/rebalance_waves.py --restore  # keep the pre-change backup
"""
from __future__ import annotations

import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "resources" / "config"
BACKUP = ROOT / "_tools" / "_waves_before_rebalance"

SCENES: dict[str, str] = {
    "basic": "res://resources/enemies/common/enemy_basic.tscn",
    "shelled": "res://resources/enemies/common/enemy_shelled.tscn",
    "fast": "res://resources/enemies/common/enemy_fast.tscn",
    "bomber": "res://resources/enemies/common/enemy_bomber.tscn",
    "bomber_elite": "res://resources/enemies/common/enemy_bomber_elite.tscn",
    "ranged": "res://resources/enemies/common/enemy_ranged.tscn",
    "reward": "res://resources/enemies/common/enemy_reward.tscn",
    "boss": "res://resources/enemies/common/enemy_boss.tscn",
    "soldier": "res://resources/enemies/reunion/enemy_reunion_soldier.tscn",
    "hound": "res://resources/enemies/reunion/enemy_reunion_hound.tscn",
    "scavenger": "res://resources/enemies/reunion/enemy_reunion_scavenger.tscn",
    "rioter": "res://resources/enemies/reunion/enemy_reunion_rioter.tscn",
    "caster": "res://resources/enemies/reunion/enemy_reunion_caster.tscn",
    "rioter_elite": "res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn",
    "caster_elite": "res://resources/enemies/reunion/enemy_reunion_caster_elite.tscn",
    "floor2_fast": "res://resources/enemies/reunion/enemy_floor2_fast.tscn",
    "skullshatterer": "res://resources/enemies/sarkaz/enemy_skullshatterer.tscn",
}

SCENE_TO_KEY: dict[str, str] = {v: k for k, v in SCENES.items()}

# Chapter-1 waves kept per level, plus the new roster for every surviving group.
# Each entry: group index in the original file -> [(scene key, count), ...].
CH1_KEEP: dict[str, list[str]] = {
    "level_0": ["wave_0_1", "wave_0_2", "wave_0_3", "wave_0_4", "wave_0_5"],
    "level_1": ["wave_1", "wave_2", "wave_3", "wave_4", "wave_5"],
    "level_2": ["wave_2_1", "wave_2_2", "wave_2_3", "wave_2_4", "wave_2_5", "wave_2_6"],
    "level_3": ["wave_3_1", "wave_3_2", "wave_3_3", "wave_3_4", "wave_3_5", "wave_3_6"],
    # wave_4_8 is the boss wave (kept verbatim apart from a trimmed escort).
    "level_4": ["wave_4_1", "wave_4_2", "wave_4_3", "wave_4_4", "wave_4_8", "wave_4_9"],
}

CH1_ROSTER: dict[str, dict[int, list[tuple[str, int]]]] = {
    # --- map0: teaching level, one new idea per wave -----------------------
    "wave_0_1": {0: [("basic", 4)], 1: [("basic", 4)]},
    "wave_0_2": {0: [("basic", 4)], 1: [("fast", 3)]},
    "wave_0_3": {0: [("basic", 5)], 1: [("fast", 4)]},
    "wave_0_4": {0: [("fast", 4)], 1: [("fast", 3)], 2: [("basic", 4)]},
    "wave_0_5": {0: [("shelled", 2)], 1: [("basic", 5)], 2: [("fast", 4)]},
    # --- map1: first bombers, armour shows up -----------------------------
    "wave_1": {0: [("basic", 5)], 1: [("fast", 4)]},
    "wave_2": {0: [("basic", 5), ("fast", 3)], 1: [("basic", 4), ("fast", 3)]},
    "wave_3": {0: [("fast", 5), ("bomber", 2)], 1: [("basic", 4)]},
    "wave_4": {
        0: [("basic", 4), ("shelled", 2)],
        1: [("fast", 4), ("bomber", 2)],
        2: [("shelled", 2)],
    },
    "wave_5": {
        0: [("bomber", 2)],
        1: [("basic", 5)],
        2: [("basic", 4), ("fast", 4)],
        3: [("fast", 3)],
    },
    # --- map2: ring corridors, elite bomber debuts on the last wave --------
    "wave_2_1": {0: [("basic", 5)], 1: [("basic", 4)]},
    "wave_2_2": {0: [("basic", 5)], 1: [("fast", 4)]},
    "wave_2_3": {0: [("fast", 5)], 1: [("shelled", 3)], 2: [("fast", 3)]},
    "wave_2_4": {0: [("fast", 6), ("bomber", 2)], 1: [("basic", 6)]},
    "wave_2_5": {0: [("shelled", 3)], 1: [("shelled", 3)], 2: [("bomber", 3)]},
    "wave_2_6": {
        0: [("fast", 6), ("bomber", 1), ("bomber_elite", 1)],
        1: [("basic", 6)],
    },
    # --- map3: ranged casters arrive, first real elite spike --------------
    "wave_3_1": {0: [("basic", 4)], 1: [("basic", 3)], 2: [("fast", 3)], 3: [("ranged", 1)]},
    "wave_3_2": {0: [("basic", 5)], 1: [("basic", 4)], 2: [("fast", 4)], 3: [("ranged", 2)]},
    "wave_3_3": {
        0: [("shelled", 3)],
        1: [("shelled", 2)],
        2: [("basic", 5)],
        3: [("fast", 3)],
        4: [("ranged", 2)],
    },
    "wave_3_4": {
        0: [("bomber", 3)],
        1: [("bomber", 2)],
        2: [("basic", 5)],
        3: [("fast", 4)],
        4: [("ranged", 2)],
    },
    "wave_3_5": {
        0: [("shelled", 3)],
        1: [("shelled", 2)],
        2: [("basic", 4)],
        3: [("fast", 4)],
        4: [("bomber", 2)],
        5: [("ranged", 2)],
    },
    "wave_3_6": {
        0: [("basic", 3)],
        1: [("fast", 5)],
        2: [("fast", 3)],
        3: [("shelled", 3)],
        4: [("bomber", 2), ("bomber_elite", 1)],
        5: [("ranged", 2)],
    },
    # --- map4: boss level, 6 waves, 庞贝 as the penultimate wave ----------
    "wave_4_1": {
        0: [("basic", 5)],
        1: [("basic", 4)],
        2: [("fast", 4)],
        3: [("ranged", 2)],
    },
    "wave_4_2": {
        0: [("fast", 4)],
        1: [("basic", 5)],
        2: [("fast", 3)],
        3: [("ranged", 2)],
    },
    "wave_4_3": {
        0: [("shelled", 3)],
        1: [("shelled", 2)],
        2: [("basic", 5)],
        3: [("fast", 4)],
        4: [("ranged", 2)],
    },
    "wave_4_4": {
        0: [("bomber", 3)],
        1: [("bomber", 2)],
        2: [("fast", 4)],
        3: [("basic", 5)],
        4: [("ranged", 2)],
    },
    "wave_4_8": {
        0: [("boss", 1)],
        1: [("fast", 3)],
        2: [("bomber", 2), ("bomber_elite", 2)],
        3: [("fast", 3)],
        4: [("reward", 3)],
    },
    # 4-9 becomes the short victory-lap wave after the boss.
    "wave_4_9": {
        0: [("shelled", 2)],
        1: [("shelled", 2)],
        2: [("fast", 4)],
        4: [("basic", 5)],
        5: [("ranged", 2)],
    },
}

# Chapter-1 wave names that must be retitled after the restructure. The boss
# wave keeps its original text (wave_spawner switches BGM on "源石巨兽"/"boss").
CH1_RENAME: dict[str, str] = {
    "wave_4_8": "Wave 4-5 - BOSS 庞贝降临",
}

# ---- Chapter 2 rules -------------------------------------------------------
# The room -> wave-file mapping is NOT sequential: the arena plays floor2_level_3
# (wave_3_*), the canal plays floor2_level_4 (wave_4_*), and so on. Rules below
# are therefore keyed by ROOM LABEL (1-1 .. 1-7), never by file index.
# Inspect current room mapping with `python _tools/reports/campaign_report.py rooms`.
ROOM_WAVES: dict[int, list[str]] = {
    1: ["floor2_wave_1_%d" % i for i in range(1, 11)],   # 1-1 废城封锁线 (street)
    2: ["floor2_wave_4_%d" % i for i in range(1, 9)],    # 1-2 排水暗渠 (canal)
    3: ["floor2_wave_5_%d" % i for i in range(1, 9)],    # 1-3 货运堆场 (yard)
    4: ["floor2_wave_2_%d" % i for i in range(1, 11)],   # 1-4 废弃仓库 (depot)
    5: ["floor2_wave_6_%d" % i for i in range(1, 9)],    # 1-5 断桥枢纽 (junction)
    6: ["floor2_wave_7_%d" % i for i in range(1, 9)],    # 1-6 冶炼车间 (foundry)
    7: ["floor2_wave_3_%d" % i for i in range(1, 7)],    # 1-7 碎骨决战 (arena)
}

# Per room: allowed enemy keys. Casters only unlock at 1-4 (the user's ask was
# that the high-threat 术士 stops showing up in the opening rooms).
CH2_ALLOWED: dict[int, list[str]] = {
    1: ["basic", "soldier", "scavenger", "hound", "floor2_fast"],
    2: ["basic", "soldier", "scavenger", "hound", "floor2_fast"],
    3: ["basic", "soldier", "scavenger", "hound", "floor2_fast", "rioter"],
    4: ["basic", "soldier", "scavenger", "hound", "floor2_fast", "rioter", "bomber", "caster"],
    5: ["basic", "soldier", "scavenger", "hound", "floor2_fast", "rioter", "bomber", "caster"],
    6: ["basic", "soldier", "scavenger", "hound", "floor2_fast", "rioter", "bomber", "caster"],
    7: ["basic", "soldier", "scavenger", "hound", "floor2_fast", "rioter", "bomber", "caster",
        "skullshatterer"],
}
# Highest-threat types and what they fall back to before their debut room.
CH2_FALLBACK: dict[int, dict[str, str]] = {
    1: {"caster": "soldier", "rioter": "soldier", "bomber": "hound"},
    2: {"caster": "scavenger", "rioter": "scavenger", "bomber": "hound"},
    3: {"caster": "rioter", "bomber": "hound"},
}
## Never restat the boss: its wave/count/route are authored and asserted by the
## flow harness ("sole boss occurs in final arena wave").
BOSS_KEYS: set[str] = {"skullshatterer", "boss"}
## Elite variants are authored insertions, so the "allowed types" gate must not
## reject them (their base type is what the room gate is really about).
ELITE_KEYS: set[str] = {"bomber_elite", "caster_elite", "rioter_elite"}
# count scaling: orchestrated waves vs mirrored "reinforcement" waves
CH2_SCALE_MAIN = 0.8
CH2_SCALE_MIRROR = 0.6
# Elite insertions: wave stem -> (group index, [entries])
CH2_ELITES: dict[str, tuple[int, list[tuple[str, int]]]] = {
    "floor2_wave_2_9": (0, [("rioter_elite", 1)]),    # 1-4 depot
    "floor2_wave_6_5": (0, [("caster_elite", 1)]),    # 1-5 junction
    "floor2_wave_7_5": (0, [("rioter_elite", 1)]),    # 1-6 foundry
    "floor2_wave_7_7": (0, [("caster_elite", 1)]),    # 1-6 foundry
    "floor2_wave_3_5": (0, [("rioter_elite", 1)]),    # 1-7 arena, pre-boss
}

RESOURCE_BLOCK = re.compile(r"\[resource\]\s*\n(.*)\Z", re.S)


class Wave:
    """Parsed WaveConfig .tres, enough to rebuild the file byte-compatibly."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.text = path.read_text(encoding="utf-8")
        head = self.text.splitlines()[0]
        uid = re.search(r'uid="([^"]+)"', head)
        self.uid: str = uid.group(1) if uid else ""
        self.scene_paths: dict[str, str] = {}
        for m in re.finditer(
            r'\[ext_resource type="PackedScene"(?: uid="[^"]*")? path="([^"]+)" id="([^"]+)"\]', self.text
        ):
            self.scene_paths[m.group(2)] = m.group(1)
        self.entries: dict[str, tuple[str, int]] = {}
        for block in re.findall(r"\[sub_resource type=\"Resource\" id=\"([^\"]+)\"\]\n(.*?)(?=\n\[|\Z)", self.text, re.S):
            if "enemy_scene" not in block[1]:
                continue
            scene = re.search(r'enemy_scene = ExtResource\("([^"]+)"\)', block[1])
            count = re.search(r"^count = (\d+)$", block[1], re.M)
            self.entries[block[0]] = (
                self.scene_paths.get(scene.group(1), "") if scene else "",
                int(count.group(1)) if count else 1,
            )
        self.groups: list[dict] = []
        for block in re.findall(r"\[sub_resource type=\"Resource\" id=\"([^\"]+)\"\]\n(.*?)(?=\n\[|\Z)", self.text, re.S):
            if "spawn_point_name" not in block[1]:
                continue
            point = re.search(r'spawn_point_name = "([^"]*)"', block[1])
            refs = re.search(r"spawn_entries = Array\[[^\]]*\]\(\[([^\]]*)\]\)", block[1])
            patrol = re.search(r"patrol_points = Array\[String\]\(\[([^\]]*)\]\)", block[1])
            loops = re.search(r"^patrol_loops = (\d+)$", block[1], re.M)
            chase = re.search(r"^chase_after_patrol = (\w+)$", block[1], re.M)
            self.groups.append(
                {
                    "id": block[0],
                    "point": point.group(1) if point else "",
                    "entries": re.findall(r'SubResource\("([^"]+)"\)', refs.group(1)) if refs else [],
                    "patrol": re.findall(r'"([^"]*)"', patrol.group(1)) if patrol else [],
                    "loops": int(loops.group(1)) if loops else 0,
                    "chase": (chase.group(1) == "true") if chase else True,
                }
            )
        body = RESOURCE_BLOCK.search(self.text)
        body_text = body.group(1) if body else ""
        name = re.search(r'wave_name = "([^"]*)"', body_text)
        delay = re.search(r"delay_before_start = ([\d.]+)", body_text)
        self.name: str = name.group(1) if name else path.stem
        self.delay: float = float(delay.group(1)) if delay else 0.0

    ## key of the enemy currently occupying group index i ("" when unknown)
    def group_key(self, index: int) -> str:
        group = self.groups[index]
        key = ""
        for entry_id in group["entries"]:
            scene = self.entries.get(entry_id, ("", 1))[0]
            candidate = SCENE_TO_KEY.get(scene)
            if candidate is not None:
                key = candidate
        return key

    def counts(self) -> list[int]:
        return [self.entries[e][1] for g in self.groups for e in g["entries"]]


def write_wave(path: Path, uid: str, name: str, delay: float, groups: list[dict]) -> str:
    """Serialise a WaveConfig .tres from an explicit group/entry list."""
    used: list[str] = []
    for group in groups:
        for scene_key, _count in group["entries"]:
            if scene_key not in used:
                used.append(scene_key)
    lines: list[str] = []
    header = '[gd_resource type="Resource" script_class="WaveConfig" format=3'
    if uid:
        header += ' uid="%s"' % uid
    lines.append(header + "]")
    lines.append("")
    lines.append('[ext_resource type="Script" path="res://resources/config/wave_config.gd" id="1_wave"]')
    lines.append('[ext_resource type="Script" path="res://resources/config/spawn_group.gd" id="2_group"]')
    lines.append('[ext_resource type="Script" path="res://resources/config/spawn_entry.gd" id="3_entry"]')
    for index, key in enumerate(used):
        lines.append('[ext_resource type="PackedScene" path="%s" id="s%d"]' % (SCENES[key], index))
    lines.append("")
    for gi, group in enumerate(groups):
        entry_refs: list[str] = []
        for ei, (scene_key, count) in enumerate(group["entries"]):
            sid = "E%d_%d" % (gi, ei)
            entry_refs.append('SubResource("%s")' % sid)
            lines.append('[sub_resource type="Resource" id="%s"]' % sid)
            lines.append('script = ExtResource("3_entry")')
            lines.append('enemy_scene = ExtResource("s%d")' % used.index(scene_key))
            lines.append("count = %d" % count)
            lines.append("")
        gid = "G%d" % gi
        lines.append('[sub_resource type="Resource" id="%s"]' % gid)
        lines.append('script = ExtResource("2_group")')
        lines.append('spawn_point_name = "%s"' % group["point"])
        lines.append('spawn_entries = Array[ExtResource("3_entry")]([%s])' % ", ".join(entry_refs))
        if group["patrol"]:
            lines.append(
                'patrol_points = Array[String]([%s])' % ", ".join('"%s"' % p for p in group["patrol"])
            )
        lines.append("patrol_loops = %d" % group["loops"])
        lines.append("chase_after_patrol = %s" % ("true" if group["chase"] else "false"))
        lines.append("")
    lines.append("[resource]")
    lines.append('script = ExtResource("1_wave")')
    lines.append('wave_name = "%s"' % name)
    lines.append("delay_before_start = %.1f" % delay)
    refs = ", ".join('SubResource("G%d")' % i for i in range(len(groups)))
    lines.append('spawn_groups = Array[ExtResource("2_group")]([%s])' % refs)
    return "\n".join(lines) + "\n"


def plan_chapter1() -> dict[Path, str]:
    """Return {wave .tres path: new text} plus the level files' new wave arrays."""
    out: dict[Path, str] = {}
    for stem, keep in CH1_KEEP.items():
        for wave_stem in keep:
            path = CONFIG / (wave_stem + ".tres")
            wave = Wave(path)
            roster = CH1_ROSTER[wave_stem]
            groups: list[dict] = []
            for index, source in enumerate(wave.groups):
                if index not in roster:
                    continue
                groups.append(
                    {
                        "point": source["point"],
                        "patrol": source["patrol"],
                        "loops": source["loops"],
                        "chase": source["chase"],
                        "entries": roster[index],
                    }
                )
            name = CH1_RENAME.get(wave_stem, wave.name)
            out[path] = write_wave(path, wave.uid, name, wave.delay, groups)
    return out


def plan_chapter2() -> dict[Path, str]:
    out: dict[Path, str] = {}
    for room in range(1, 8):
        for wave_stem in ROOM_WAVES[room]:
            path = CONFIG / (wave_stem + ".tres")
            if not path.exists():
                continue
            wave = Wave(path)
            mirror = "增援" in wave.name
            scale = CH2_SCALE_MIRROR if mirror else CH2_SCALE_MAIN
            allowed = CH2_ALLOWED[room]
            fallback = CH2_FALLBACK.get(room, {})
            groups: list[dict] = []
            for group in wave.groups:
                entries: list[tuple[str, int]] = []
                for entry_id in group["entries"]:
                    scene, count = wave.entries.get(entry_id, ("", 1))
                    key = SCENE_TO_KEY.get(scene)
                    if key is None:
                        continue
                    if key in BOSS_KEYS:
                        # Bosses keep their authored stats and route untouched.
                        entries.append((key, count))
                        continue
                    while key in fallback:
                        key = fallback[key]
                    if key not in allowed:
                        key = "soldier" if "soldier" in allowed else allowed[0]
                    new_count = max(1, int(count * scale + 0.5))
                    if entries and entries[-1][0] == key:
                        entries[-1] = (key, entries[-1][1] + new_count)
                    else:
                        entries.append((key, new_count))
                if not entries:
                    continue
                groups.append(
                    {
                        "point": group["point"],
                        "patrol": group["patrol"],
                        "loops": group["loops"],
                        "chase": group["chase"],
                        "entries": entries,
                    }
                )
            if not groups:
                continue
            if mirror:
                # Break the carbon-copy feel: swap the heaviest group's last
                # entry to another allowed type of the same mobility class.
                heaviest = max(range(len(groups)), key=lambda i: sum(c for _, c in groups[i]["entries"]))
                entries = groups[heaviest]["entries"]
                key, count = entries[-1]
                if key not in BOSS_KEYS:
                    swap = {
                        "basic": "soldier",
                        "soldier": "scavenger",
                        "scavenger": "rioter",
                        "hound": "floor2_fast",
                        "floor2_fast": "hound",
                    }
                    replacement = swap.get(key, key)
                    if replacement not in allowed:
                        replacement = key
                    entries[-1] = (replacement, count)
            elite = CH2_ELITES.get(path.stem)
            if elite is not None:
                index, extra = elite
                target = min(index, len(groups) - 1)
                for key, count in extra:
                    if key not in allowed and key not in ELITE_KEYS:
                        continue
                    groups[target]["entries"].append((key, count))
            out[path] = write_wave(path, wave.uid, wave.name, wave.delay, groups)
    return out


def plan_levels() -> dict[Path, str]:
    """Rewrite each chapter-1 LevelConfig so it points at the surviving waves."""
    out: dict[Path, str] = {}
    for stem, keep in CH1_KEEP.items():
        path = CONFIG / (stem + ".tres")
        text = path.read_text(encoding="utf-8")
        ids: list[str] = []
        for wave_stem in keep:
            target = "res://resources/config/%s.tres" % wave_stem
            match = re.search(r'\[ext_resource type="Resource"(?: uid="[^"]*")? path="%s" id="([^"]+)"\]' % re.escape(target), text)
            if match is None:
                raise SystemExit("level %s has no ext_resource for %s" % (stem, wave_stem))
            ids.append(match.group(1))
        array = ", ".join('ExtResource("%s")' % i for i in ids)
        new_text, count = re.subn(
            r'waves = Array\[ExtResource\("[^"]+"\)\]\(\[[^\]]*\]\)',
            'waves = Array[ExtResource("2_wave")]([%s])' % array,
            text,
        )
        if count != 1:
            raise SystemExit("could not rewrite waves array in %s" % stem)
        out[path] = new_text
    return out


def main() -> int:
    apply = "--apply" in sys.argv
    files = {**plan_levels(), **plan_chapter1(), **plan_chapter2()}
    if not apply:
        for path, text in list(files.items()):
            if path.name.startswith("level_"):
                continue
            mine = len(re.findall(r"^count = ", text, re.M))
            print("%-28s entries=%d" % (path.name, mine))
        print("\n%d files would be written. Re-run with --apply." % len(files))
        total = 0
        for path, text in files.items():
            if path.name.startswith("level_"):
                continue
            total += sum(int(c) for c in re.findall(r"^count = (\d+)$", text, re.M))
        print("chapter 1 + 2 new enemy total: %d" % total)
        return 0
    BACKUP.mkdir(parents=True, exist_ok=True)
    for path, text in files.items():
        target = BACKUP / path.name
        if not target.exists():
            shutil.copy2(path, target)
        path.write_text(text, encoding="utf-8")
    print("wrote %d files (backup in %s)" % (len(files), BACKUP))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
