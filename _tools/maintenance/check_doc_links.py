#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check_doc_links.py — 校验仓库内 markdown 链接是否都能解析（只读，可进 check.cmd）。

为什么需要（真实事故）：把 4 份文档移入 docs/archive/ 时，我的脚本先建了目标文件
再 `git mv`，`git mv` 因此拒绝执行，而辅助函数没有 `check=True` —— **失败被静默吞掉**。
结果 4 份文档同时存在于两处，索引列出两次且其中一次是**断链**。

那次是**靠核对计数"感觉不对"才发现的**，不是靠检查发现的 —— 这是运气，不是方法。
所以把这条变成常备检查：文档之间的链接必须全部可解析。

用法
----
    python _tools/maintenance/check_doc_links.py          # 只报错，退出码 1 表示有断链
    python _tools/maintenance/check_doc_links.py -v       # 顺便打印统计

范围：仓库内所有 .md 的 `](xxx.md)` 相对链接（含图片与非 md 文件）。
跳过：.godot/、art_source/（原画目录，非文档）、http(s)、纯锚点。
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKIP_DIRS = {".godot", "art_source", "node_modules", ".git", ".claude"}  # .claude holds local agent worktrees
LINK = re.compile(r"\]\(([^)]+)\)")
VERBOSE = "-v" in sys.argv


def main() -> int:
    checked = 0
    broken = []
    for p in ROOT.rglob("*.md"):
        if any(part in SKIP_DIRS for part in p.parts):
            continue
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for m in LINK.finditer(text):
            tgt = m.group(1).strip()
            if not tgt or tgt.startswith(("http://", "https://", "#", "mailto:", "data:")):
                continue
            target = tgt.split("#", 1)[0].strip()
            if not target:
                continue
            checked += 1
            if not (p.parent / target).exists():
                line = text[:m.start()].count("\n") + 1
                broken.append((str(p.relative_to(ROOT)).replace("\\", "/"), line, tgt))

    print("markdown links checked: %d" % checked)
    if broken:
        print("BROKEN: %d" % len(broken))
        for rel, line, tgt in broken:
            print("   %s:%d  -> %s" % (rel, line, tgt))
        print("CHECK_DOC_LINKS_FAIL")
        return 1
    print("CHECK_DOC_LINKS_PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
