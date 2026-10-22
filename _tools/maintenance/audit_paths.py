"""Read-only path-reference audit for the ARKdays! project.

Purpose: before any resource-classification / directory-move / rename work,
produce the complete path-reference picture - especially the
[dynamic path constructions] that a plain `grep res://` cannot see.

A "dynamic" reference is one where the final path is assembled at run time:
    "res://a/%s.tres" % name      (printf style)
    f"res://a/{name}.tres"        (f-string)
    "res://a/" + name             (concatenation)
Static text search finds the prefix but never the whole path, so moving the
target silently breaks it.

Usage:
    python _tools/maintenance/audit_paths.py                          # full report
    python _tools/maintenance/audit_paths.py --dynamic                # only dynamic builds
    python _tools/maintenance/audit_paths.py --broken                 # only missing read-dependencies
    python _tools/maintenance/audit_paths.py --dir resources/config   # who references this prefix
    python _tools/maintenance/audit_paths.py --uid                    # ext_resource uid coverage only

Classification of a reference:
    ok        static literal whose target exists
    pattern   regex fragment (metacharacters), not a real path
    dynamic   assembled at run time - cannot be verified statically
    output    a file this code produces, not depends on
    generated res://.godot/... written at run time
    prefix    a path prefix used in startswith() checks
    pointer   a JSON pointer into a file (file.json:key)
    prose     a mention inside a comment / usage text
    broken    a real read-dependency whose target is missing

Notes:
    * Only breaks inside scene/ (the shipped game) make this fail. Breaks in
      _tools/ are dev tooling and are reported as informational.
    * _tools/_waves_before_rebalance/ is a frozen snapshot and is skipped.
    * Read-only; never writes to the project.
Exit code 0 = no broken read-dependency in scene/, 1 = there is one.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SELF_NAME = Path(__file__).name

TEXT_EXTS = {".gd", ".tscn", ".tres", ".godot", ".cfg", ".py"}
SKIP_DIRS = {".git", ".godot", "_build", "__pycache__", ".agents", "_waves_before_rebalance"}
# Stop at the closing quote so paths containing spaces survive intact.
RES_RE = re.compile(r"res://[^\"'\r\n]*")
CONCAT_RE = re.compile(r"^[\"']?\s*\+")
# Regex / prefix fragments rather than a literal path.
PATTERN_RE = re.compile(r"[\(\)\[\]\{\}\|\?\*\\]")
# Lines that write/produce a file rather than depend on one.
OUT_RE = re.compile(
    r"(?i)save_png|make_dir|_output_dir|render_dir|destination|\bwrite\w*\s*\(|OUT_PATH|export_path"
)


def iter_text_files() -> list[Path]:
    out: list[Path] = []
    for p in ROOT.rglob("*"):
        if not p.is_file() or p.suffix not in TEXT_EXTS:
            continue
        if p.name == SELF_NAME or SKIP_DIRS & set(p.relative_to(ROOT).parts):
            continue
        out.append(p)
    return sorted(out)


def classify(target: str, tail: str, line: str) -> str:
    body = target[len("res://"):]
    # Existence first: this is what lets paths containing spaces (the audio
    # files) be recognised before the whitespace/heuristic rules below.
    if (ROOT / body).exists():
        return "ok"
    if PATTERN_RE.search(target):
        return "pattern"
    if "%" in target or "{" in target or CONCAT_RE.match(tail):
        return "dynamic"
    if target.startswith("res://.godot/"):
        return "generated"
    if OUT_RE.search(line):
        return "output"
    if body.endswith("_") or body.endswith("/"):
        return "prefix"
    if "startswith" in line or "endswith" in line:
        return "prefix"
    if ":" in body:
        return "pointer"
    if " " in body or any(ord(c) > 127 for c in target):
        return "prose"
    return "broken"


def scan_file(path: Path) -> list[dict]:
    rel = path.relative_to(ROOT).as_posix()
    rows: list[dict] = []
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return rows
    for lineno, line in enumerate(text.splitlines(), 1):
        for m in RES_RE.finditer(line):
            target = m.group(0).rstrip().rstrip(",;")
            if not target or target == "res://":
                continue
            kind = classify(target, line[m.end():], line)
            if kind == "ok":
                continue
            rows.append(
                {"file": rel, "line": lineno, "target": target, "kind": kind, "src": line.strip()}
            )
    return rows


def check_uid_coverage() -> tuple[int, int]:
    with_uid = 0
    without_uid = 0
    for p in iter_text_files():
        if p.suffix not in {".tscn", ".tres"}:
            continue
        text = p.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r"(?m)^\[ext_resource [^\]]+\]", text):
            if 'uid="' in m.group(0):
                with_uid += 1
            else:
                without_uid += 1
    return with_uid, without_uid


def main() -> int:
    argv = sys.argv[1:]
    want_dynamic = "--dynamic" in argv
    want_broken = "--broken" in argv
    want_uid = "--uid" in argv
    dir_filter = None
    if "--dir" in argv:
        dir_filter = argv[argv.index("--dir") + 1].replace("\\", "/").strip("/")
    show_all = not (want_dynamic or want_broken or want_uid or dir_filter)

    files = iter_text_files()
    rows: list[dict] = []
    for p in files:
        rows.extend(scan_file(p))

    by_kind: dict[str, list[dict]] = {}
    for r in rows:
        by_kind.setdefault(r["kind"], []).append(r)

    broken = by_kind.get("broken", [])
    broken_game = [r for r in broken if r["file"].startswith("scene/")]
    broken_tools = [r for r in broken if not r["file"].startswith("scene/")]

    print("=" * 72)
    print("ARKdays! path reference audit (read-only)")
    print("=" * 72)
    print(f"scanned files            : {len(files)}")
    print(f"non-trivial references   : {len(rows)}")
    labels = {
        "dynamic": "dynamic builds (hand-update on move)",
        "pattern": "regex fragments (not paths)",
        "prefix": "path prefixes in startswith() checks",
        "prose": "prose/doc mentions (comments, usage text)",
        "pointer": "JSON pointers (file.json:key)",
        "output": "output targets (produced, not read)",
        "generated": "res://.godot/ run-time files",
        "broken": "BROKEN read-dependencies",
    }
    for kind in ("dynamic", "pattern", "prefix", "prose", "output", "generated", "broken"):
        print(f"  {labels[kind]:<38}: {len(by_kind.get(kind, []))}")
    print(f"    of which inside scene/ (the game)   : {len(broken_game)}")
    print(f"    of which inside _tools/ (dev tooling): {len(broken_tools)}")

    if want_uid or show_all:
        with_uid, without_uid = check_uid_coverage()
        total = with_uid + without_uid
        pct = (100.0 * with_uid / total) if total else 0.0
        print()
        print("-- ext_resource uid coverage (move-safety) --")
        print(f"  with uid    (Godot can auto-fix): {with_uid}")
        print(f"  without uid (breaks on move)    : {without_uid}")
        print(f"  uid coverage                    : {pct:.1f}%")

    if dir_filter:
        hits = [r for r in rows if r["target"].startswith("res://" + dir_filter)]
        print()
        print(f"-- references into res://{dir_filter}/ : {len(hits)} --")
        seen: set[tuple[str, str, str]] = set()
        for r in sorted(hits, key=lambda x: (x["kind"], x["file"], x["line"])):
            key = (r["file"], r["target"], r["kind"])
            if key in seen:
                continue
            seen.add(key)
            print(f"  {r['kind']:<9} {r['file']}:{r['line']}  {r['target']}")

    if want_dynamic or show_all:
        print()
        print("-- dynamic path builds (must be updated by hand on any move) --")
        dyn = by_kind.get("dynamic", [])
        if not dyn:
            print("  (none)")
        for r in dyn:
            print(f"  {r['file']}:{r['line']}")
            print(f"      {r['src'][:106]}")

    if want_broken or show_all:
        print()
        print("-- broken read-dependencies --")
        if not broken:
            print("  (none)")
        for r in broken_game:
            print(f"  [GAME]  {r['file']}:{r['line']}  {r['target']}")
        for r in broken_tools:
            print(f"  [tools] {r['file']}:{r['line']}  {r['target']}")

    print()
    if broken_game:
        print(f"[FAIL] {len(broken_game)} broken read-dependency(ies) inside scene/")
        return 1
    print("[OK] no broken read-dependencies inside scene/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
