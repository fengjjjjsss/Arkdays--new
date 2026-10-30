#!/usr/bin/env python3
"""ARKdays! pre-commit layout guard - enforces the 落盘规则 in AGENTS.md.

Only ADDED files are checked, so renaming/deleting legacy offenders stays
possible (e.g. the Chinese-named textures or the space-containing audio).

Rules:
  1. No build artifacts in the project tree      (*.exe / *.pck / *.zip)
  2. No new root-level .md                       (docs go under docs/)
  3. Filenames must be ASCII [A-Za-z0-9._-]       (no spaces, (), &, CJK)
  4. No .import under docs/                      (docs/ is not a resource dir)
  5. New text files must stay under 60 KB         (split or justify)

Usage: python check_layout.py
Exit 0 = all good, 1 = violations found.
"""
import re
import subprocess
import sys

# Windows consoles default to GBK; keep output printable regardless of content
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

ROOT_LEVEL = re.compile(r"^[^/]+\.md$")
ROOT_DOCS = {"AGENTS.md", "README.md", "CHANGELOG.md"}  # 根目录允许保留的三份文档
SAFE_NAME = re.compile(r"^[A-Za-z0-9._-]+$")
ARTIFACT_EXT = (".exe", ".pck", ".zip")
TEXT_EXT = (".md", ".txt", ".json", ".gd", ".py", ".tres", ".tscn")
MAX_TEXT_BYTES = 60 * 1024


def added_files() -> list[str]:
    out = subprocess.run(
        ["git", "diff", "--cached", "--name-only", "--diff-filter=A"],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    return [line.strip() for line in out.stdout.splitlines() if line.strip()]


def main() -> int:
    problems: list[str] = []
    for path in added_files():
        name = path.rsplit("/", 1)[-1]

        if path.lower().endswith(ARTIFACT_EXT):
            problems.append(
                f"[artifact] {path}\n"
                f"    构建产物不进项目树。放到 D:\\myproject\\_artifacts\\ 下，或让 .gitignore 覆盖它。"
            )
            continue

        if ROOT_LEVEL.match(path) and path not in ROOT_DOCS:
            problems.append(
                f"[root-md]  {path}\n"
                f"    根目录只保留 AGENTS/README/CHANGELOG。其它文档放 docs/ 并在 docs/README.md 登记。"
            )

        if not SAFE_NAME.match(name):
            problems.append(
                f"[name]     {path}\n"
                f"    文件名只能含 A-Z a-z 0-9 . _ -（不能有空格、括号、& 、中文）。"
            )

        if path.startswith("docs/") and path.endswith(".import"):
            problems.append(
                f"[docs-imp] {path}\n"
                f"    docs/ 已被 docs/.gdignore 排除，不应产生 .import。请删除该文件。"
            )

        if path.endswith(TEXT_EXT):
            try:
                with open(path, "rb") as handle:
                    size = len(handle.read())
            except OSError:
                size = 0
            if size > MAX_TEXT_BYTES:
                problems.append(
                    f"[bigtext]  {path}  ({size // 1024} KB)\n"
                    f"    新增长文本请控制在 60 KB 以内；超出请拆分并加目录。"
                )

    if problems:
        print("check_layout FAILED - 落盘规则违规（AGENTS.md「文件落盘规则」）：")
        for p in problems:
            print("  " + p)
        return 1
    print("[OK] layout check passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
