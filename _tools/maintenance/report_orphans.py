#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""report_orphans.py — 列出 resources/ 下没有任何「运行时引用」的资产（只读）。

为什么需要它：assets 只增不减，删的时候又怕误删。development_guide.md 阶段 4 要求
把一次性扫描变成可重复运行的常备脚本 —— 就是本文件。

判据（刻意保守）
----------------
一个资产只要被下列任意一处按**完整路径**或**文件名**提到，就算活着：
    project.godot / scene/** / resources/** / _tools/**
**不算引用者**：
    * `docs/**`、`AGENTS.md`、`README.md`、`CHANGELOG.md`
      —— 文档描述出处，不加载任何东西；只被文档提到的资产仍是包袱。
    * 资产自己的 `.import`（它必然提到自己）。

用法
----
    python _tools/maintenance/report_orphans.py               # 全部候选
    python _tools/maintenance/report_orphans.py --min-kb 64   # 只看 >=64KB 的
    python _tools/maintenance/report_orphans.py --all         # 连文档里的提及也一起算作存活

⚠️ 已知盲区（务必人工确认后再删）
--------------------------------
按 `%s` 拼接的文件名抓不到：`"icons/%s.png" % name`、`ATLAS % stem`。
真实例子：`pickup_icons.py` / `floor3_icons.py` / `floor3_assets.py` 只写
`icon_speed` 而不写 `icon_speed.png`，于是 3 个**其实在用**的图标会被报成孤立。
所以本报告把「命中数」一并打出来，0 命中且体积可观的，删前请再 grep 一次文件名主干。
"""
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
REF_EXT = {".tres", ".tscn", ".gd", ".py", ".cs", ".godot", ".shader", ".gdshader"}
SKIP_DOC_PREFIXES = ("docs/", "AGENTS.md", "README.md", "README.md", "CHANGELOG.md",
                     "docs/development_guide.md")


def git(*args):
    # core.quotepath=false: 否则 git 会把非 ASCII 路径转义成 \345\212... 形式
    return subprocess.run(["git", "-c", "core.quotepath=false"] + list(args), cwd=ROOT,
                          capture_output=True, text=True, encoding="utf-8").stdout


def main() -> int:
    include_docs = "--all" in sys.argv
    min_kb = 0
    if "--min-kb" in sys.argv:
        min_kb = float(sys.argv[sys.argv.index("--min-kb") + 1])

    files = sorted({p for p in git("ls-files", "--cached", "--others", "--exclude-standard").splitlines()
                    if p.strip() and (ROOT / p).is_file()})

    referencers = {}
    for rel in files:
        if rel.endswith(".import"):
            continue
        if rel == "_tools/maintenance/report_orphans.py":
            # 报告工具自己会在文档里举例提到文件名（`icon_speed.png`），那不是"使用资产"。
            # 不排除自己的话，本文件记录的每一条示例都会把对应资产判成"活着"——
            # 实测就发生过：加上本工具后，孤立候选从 5 个变成 4 个，只因为它引用了 icon_speed.png。
            continue
        is_doc = rel.startswith(SKIP_DOC_PREFIXES)
        ext = Path(rel).suffix
        if is_doc:
            # 文档默认不算引用者；--all 时才把它们的文本也纳入语料
            if not include_docs or ext not in {".md", ".json", ".txt"}:
                continue
        elif ext not in REF_EXT:
            continue
        try:
            referencers[rel] = (ROOT / rel).read_text(encoding="utf-8", errors="replace")
        except OSError:
            pass

    # 资产 = resources/ 下除脚本与 .import 之外的被跟踪文件
    assets = [r for r in files
              if r.startswith("resources/") and not r.endswith(".import")
              and Path(r).suffix not in {".gd", ".uid", ".gd.uid"}]

    rows = []
    for rel in assets:
        name = Path(rel).name
        stem = Path(rel).stem
        hits = 0
        for other, text in referencers.items():
            if other == rel:
                continue
            if rel in text or name in text:
                hits += 1
        if hits == 0:
            p = ROOT / rel
            size = p.stat().st_size if p.exists() else 0
            if size / 1024.0 >= min_kb:
                rows.append((rel, size, stem))

    rows.sort(key=lambda t: -t[1])
    total = sum(s for _, s, _ in rows)
    print("referencer corpus: %d files%s"
          % (len(referencers), "" if include_docs else "  (docs/ 不计入)"))
    print("assets scanned: %d" % len(assets))
    print("\nORPHAN CANDIDATES: %d files, %.2f MB\n" % (len(rows), total / 1048576.0))

    by_dir = defaultdict(lambda: [0, 0])
    for rel, size, _ in rows:
        d = "/".join(rel.split("/")[:3])
        by_dir[d][0] += 1
        by_dir[d][1] += size
    for d, (n, s) in sorted(by_dir.items(), key=lambda kv: -kv[1][1]):
        print("   %-38s %3d files %8.2f MB" % (d, n, s / 1048576.0))

    print()
    for rel, size, stem in rows:
        print("   %9.1f KB  %-52s (grep -r %s 复核)" % (size / 1024.0, rel, stem))
    print("\n⚠️ 删前请对每个候选 grep 一次「文件名主干」，确认不是 %s 拼接出来的："
          "\n     git grep -n \"<stem>\" -- ':!docs'" % "%s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
