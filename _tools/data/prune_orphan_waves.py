"""Drop wave resources that no level references any more.

Chapter 1 was restructured from 37 to 28 waves, so `wave_6`, `wave_7`,
`wave_2_7/2_8`, `wave_3_7`, `wave_4_5/4_6/4_7/4_10` are no longer in any
`waves` array. They still sit in resources/config with their *old* large
rosters, and every `level_*.tres` still declares them as `[ext_resource]`
(Godot loads every declared ext_resource eagerly, so they are dead weight that
also makes any "count the .tres files" audit read 750 instead of 362).

This script:
  1. removes unreferenced `[ext_resource]` wave lines from the level files
  2. moves the now-unreferenced wave .tres into _tools/_waves_before_rebalance/
     (a `.gdignore` keeps that folder out of Godot's import)

Usage:
    python _tools/data/prune_orphan_waves.py            # dry run
    python _tools/data/prune_orphan_waves.py --apply
"""
from __future__ import annotations

import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "resources" / "config"
KEEP_DIR = ROOT / "_tools" / "_waves_before_rebalance"

LEVELS = ["level_0", "level_1", "level_2", "level_3", "level_4",
          "floor2_level_1", "floor2_level_2", "floor2_level_3", "floor2_level_4",
          "floor2_level_5", "floor2_level_6", "floor2_level_7"]


def main() -> int:
    apply = "--apply" in sys.argv
    KEEP_DIR.mkdir(parents=True, exist_ok=True)
    moved: list[str] = []
    edited: list[str] = []
    for level in LEVELS:
        path = CONFIG / (level + ".tres")
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        array = re.search(r"waves = Array\[[^\]]*\]\(\[([^\]]*)\]\)", text)
        if array is None:
            continue
        used = set(re.findall(r'ExtResource\("([^"]+)"\)', array.group(1)))
        lines: list[str] = []
        dropped: list[str] = []
        for line in text.splitlines():
            match = re.match(
                r'\[ext_resource type="Resource"(?: uid="[^"]*")? '
                r'path="res://resources/config/((?:floor2_)?wave_[^"]+\.tres)" id="([^"]+)"\]',
                line,
            )
            if match is not None and match.group(2) not in used:
                dropped.append(match.group(1))
                continue
            lines.append(line)
        if not dropped:
            continue
        edited.append("%s (dropped %d declaration(s): %s)"
                      % (level, len(dropped), ", ".join(sorted(dropped))))
        if apply:
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        for name in dropped:
            source = CONFIG / name
            if not source.exists():
                continue
            moved.append(name)
            if apply:
                shutil.move(str(source), str(KEEP_DIR / name))
                meta = source.with_suffix(".tres.uid")
                if meta.exists():
                    meta.unlink()
    for item in edited:
        print("edited " + item)
    print("\norphan wave files: %d -> %s" % (len(moved), ", ".join(sorted(moved)) or "none"))
    if not apply:
        print("re-run with --apply")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
