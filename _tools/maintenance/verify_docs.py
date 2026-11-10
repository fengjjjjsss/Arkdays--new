#!/usr/bin/env python3
"""Read-only checks for the compact documentation and single-source content tables."""
from pathlib import Path
import json
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
DOCUMENTS = [
    "README.md", "AGENTS.md", "CHANGELOG.md",
    "docs/README.md", "docs/development_guide.md", "docs/gameplay.md",
    "docs/story_mode.md", "docs/battle_layers_1_2.md", "docs/battle_layers_3_4.md", "docs/floor5.md",
    "docs/effects.md", "docs/collectibles.md", "docs/assets.md", "docs/validation.md",
]
SKIP = {".git", ".godot", "node_modules", "__pycache__", ".claude"}  # .claude holds local agent worktrees (full checkouts)
failures = []
checks = 0


def check(condition, message):
    global checks
    checks += 1
    if not condition:
        failures.append(message)


def main():
    texts = {}
    for name in DOCUMENTS:
        path = ROOT / name
        check(path.is_file(), "required document exists: " + name)
        if not path.is_file():
            continue
        raw = path.read_bytes()
        check(not raw.startswith(b"\xef\xbb\xbf"), "UTF-8 without BOM: " + name)
        check(len(raw) < 60 * 1024, "document under 60 KiB: " + name)
        try:
            texts[name] = raw.decode("utf-8")
        except UnicodeDecodeError:
            check(False, "UTF-8 decode: " + name)
    all_texts = [p for p in ROOT.rglob("*") if p.is_file() and p.suffix.lower() in {".md", ".txt"}
                 and not any(part in SKIP for part in p.relative_to(ROOT).parts)]
    check(len(all_texts) < 25, "project Markdown/text budget below 25 (including licenses)")
    print("documentation files: %d formal; %d total Markdown/text" % (len(DOCUMENTS), len(all_texts)))
    index = texts.get("docs/README.md", "")
    for name in DOCUMENTS[4:]:
        check(Path(name).name in index, "index points to canonical document: " + name)
    for name in ["effects", "collectibles"]:
        result = subprocess.run([sys.executable, str(ROOT / "_tools" / "data" / ("build_%s_json.py" % name)), "--check"],
                                cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace")
        check(result.returncode == 0, "editable table matches runtime JSON: " + name)
        if result.returncode:
            print(result.stdout)
            print(result.stderr)
    effects = json.loads((ROOT / "resources/config/effects/effects.json").read_text(encoding="utf-8"))
    collectibles = json.loads((ROOT / "resources/config/collectibles.json").read_text(encoding="utf-8"))
    series = effects.get("series", [])
    identities = [s["series_id"] for s in series]
    check(len(identities) == len(set(identities)), "effect series identities are unique")
    ids = [row["collectible_id"] for row in collectibles.get("collectibles", [])]
    check(len(ids) == len(set(ids)), "collectible identities are unique")
    for row in collectibles.get("collectibles", []):
        icon = row.get("icon_path", "")
        if icon.startswith("res://"):
            check((ROOT / icon[6:]).is_file(), "collectible icon exists: " + row["collectible_id"])
    for name in ["chapter3_design.json", "floor2_design.json", "chapter3_asset_manifest.json",
                 "centurion_asset_manifest.json", "floor2_asset_manifest.json", "squad_asset_manifest.json"]:
        check((ROOT / "docs" / name).is_file(), "required tool input retained: " + name)
    print("content: %d effect series / %d levels; %d collectible definitions" %
          (len(series), sum(len(s["levels"]) for s in series), len(ids)))
    if failures:
        print("DOC_CONSISTENCY_FAIL: checks=%d failures=%d" % (checks, len(failures)))
        for message in failures:
            print("  FAIL: " + message)
        return 1
    print("DOC_CONSISTENCY_PASS: checks=%d failures=0" % checks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
