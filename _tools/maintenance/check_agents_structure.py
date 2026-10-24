#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check_agents_structure.py — 校验开发指南「项目结构速查」与实际是否一致。

为什么需要：那是 AI 读者的第一张地图，但**它会漂移**。本次整理中我手工修了至少三处
（`scene/enemy.gd` 在 #6 后搬走却没跟着改、`resources/config/` 的说明、总述里
「所有脚本在 scene/ 下」）。手工修的代价是**只有碰巧读到才会发现**。

判据（保守）
-----------
* **先按 `—` 切开**：`—` 之后是说明文字，里面会出现 `.gd`/`.tres`/`*` 等词，**必须丢弃**。
  （上一版先按 `*`/`...` 整行跳过，结果把 `_tools/`、`scene/` 这类主行也一起跳过了，
  只检查到 10 个条目 —— 那一版因此被撤回、没有提交。）
* **`...` 之前的部分才是条目**：`player.gd bullet.gd ...` 解析前几个，而不是整行跳过。
* 一行可以有多个目录（`audio/ font/ ui/`），按同级兄弟处理。
* 只认「以字母数字下划线开头」的文件名；纯扩展名（`.gd`）是散文词，不是条目。
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AGENTS = ROOT / "AGENTS.md"
GUIDE = ROOT / "docs" / "development_guide.md"
EXT = ("gd", "tscn", "tres", "py", "json", "cfg", "ttf", "wav", "mp3", "png",
       "cs", "md", "txt", "cmd", "godot", "import")
FILE_TOK = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.-]*\.(%s)$" % "|".join(EXT))


def main() -> int:
    # AGENTS.md 是本机工作约定、不入库；克隆中缺失时只校验开发指南
    if AGENTS.is_file() and "docs/development_guide.md" not in AGENTS.read_text(encoding="utf-8"):
        print("FAIL: AGENTS.md 未提供开发指南入口")
        return 1
    text = GUIDE.read_text(encoding="utf-8")
    m = re.search(r"## 项目结构速查\s*```(?:text)?\s*\n(.*?)```", text, re.S)
    if not m:
        print("FAIL: 开发指南中找不到「项目结构速查」代码块")
        return 1

    checked, missing = 0, []
    stack = []          # [(indent, path)]

    for raw in m.group(1).splitlines():
        if not raw.strip():
            continue
        entry = raw.split("—")[0]          # 说明丢弃（关键：必须在其它判断之前）
        entry = entry.split("...")[0]      # 省略号之后不是条目
        if not entry.strip():
            continue
        indent = len(raw) - len(raw.lstrip())
        tokens = entry.split()

        for tok in tokens:
            tok = tok.strip(",;()")
            if tok.endswith("/"):                       # 目录
                while stack and stack[-1][0] >= indent:
                    stack.pop()
                parent = stack[-1][1] if stack else ""
                name = tok.rstrip("/")
                cur = (parent + "/" + name) if parent else name
                stack.append((indent, cur))
                checked += 1
                if not (ROOT / cur).is_dir():
                    missing.append((cur + "/", "目录不存在"))
            elif FILE_TOK.match(tok):                   # 文件
                cur = stack[-1][1] if stack else ""
                cands = ([cur + "/" + tok] if cur else []) + [tok, "resources/" + tok]
                checked += 1
                if not any((ROOT / c).exists() for c in cands):
                    missing.append((tok, "在 " + (cur or "根") + "/ 下不存在"))

    print("structure entries checked: %d" % checked)
    if missing:
        print("DRIFT: %d" % len(missing))
        for what, why in missing:
            print("   %-56s %s" % (what[:56], why))
        print("CHECK_AGENTS_STRUCTURE_FAIL")
        return 1
    print("CHECK_AGENTS_STRUCTURE_PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
