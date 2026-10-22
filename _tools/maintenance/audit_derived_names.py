#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""audit_derived_names.py — 找出「运行时才知道名字」的引用（只读）。

为什么需要它（真实事故）：#9 把第一层 5 张图改名为 floor1_0..4 之后，
`python _tools/maintenance/audit_paths.py` 全程报「scene/ 内 0 断链」—— 因为**没有任何路径写错**。
真正坏掉的是这些：

    scene/squad/mainline_squad.gd  _map_name = room.scene_file_path.get_file().get_basename()
                             然后与字面量 "map4" 比较（8 处）
                             -> 庞贝房间的队伍节点与剧情完全不激活（真实游玩回归）
    scene/ui/ui.gd              关卡标题字典同样按 basename 取键（5 处）
                             -> 第一层 5 关的白色关卡名全部消失
    _tools/test_floor2_flow  裸房间名列表 ["map0".."map4"] 拼路径 -> 10 项失败
    _tools/test_mainline_squad  path.ends_with("map4.tscn")      -> 1 项失败

这四处**都是测试抓出来的**，路径审计一个都看不见。本工具补的就是这个盲区：
搬动/改名场景之前，先把「派生名 + 名字比较」的站点列出来，逐个确认。

判据
----
1. **派生站点**：行里出现 `scene_file_path` / `.get_file()` / `get_basename()`
   —— 这些是把"文件名/路径"变成"值"的地方。
2. **名字比较**：行里出现 `== "xxx"` / `!= "xxx"` / `ends_with("xxx")` /
   `begins_with("xxx")` / `in ["xxx", ...]`，且该字面量像场景名（不含 `/`、不以 `.gd` 结尾，
   或直接以 `.tscn` 结尾）。

输出按文件分组，并把两类站点都标出来，方便逐个判断"搬了它会不会失配"。

用法
----
    python _tools/maintenance/audit_derived_names.py            # 全部
    python _tools/maintenance/audit_derived_names.py --names map4 floor2_yard
                                                    # 只看与这些名字有关的站点
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
DERIVE = re.compile(r'scene_file_path|\.get_file\(\)|get_basename\(\)')
COMPARE = re.compile(r'(?:==|!=)\s*"([^"]+)"|(?:ends_with|begins_with)\("([^"]+)"\)|in\s*\[([^\]]+)\]')
TEXT_EXT = {".gd", ".py"}


def git(*a):
    return subprocess.run(["git", "-c", "core.quotepath=false"] + list(a), cwd=ROOT,
                          capture_output=True, text=True, encoding="utf-8").stdout


def main() -> int:
    names = []
    if "--names" in sys.argv:
        names = sys.argv[sys.argv.index("--names") + 1:]

    files = sorted({p for p in git("ls-files", "--cached", "--others", "--exclude-standard", "*.gd", "*.py").splitlines()
                    if p.strip() and (ROOT / p).is_file()})
    derive_hits, compare_hits = {}, {}
    tscn_hits = {}

    # 第一遍：谁在"派生名字"（scene_file_path / get_file / get_basename）
    for rel in files:
        try:
            lines = (ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for i, line in enumerate(lines, 1):
            s = line.strip()
            if s.startswith("#") or s.startswith("##"):
                continue
            if names and not any(n in line for n in names):
                continue
            if DERIVE.search(line):
                derive_hits.setdefault(rel, []).append((i, s))

    # 第二遍：名字比较。**只在两类情况下才算信号**，否则 == "xxx" 满仓都是噪音：
    #   (a) 该文件本身就有派生站点（派生出来的值被拿去比）—— 这正是 #9 踩的坑；
    #   (b) 字面量明确带 .tscn（不管在哪个文件，都是场景名比较）。
    for rel in files:
        try:
            lines = (ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        derives = rel in derive_hits
        for i, line in enumerate(lines, 1):
            s = line.strip()
            if s.startswith("#") or s.startswith("##"):
                continue
            m = COMPARE.search(line)
            if not m:
                continue
            lits = [g for g in m.groups() if g]
            if not lits:
                continue
            joined = " ".join(lits)
            has_tscn = ".tscn" in joined
            if names and not any(n in line for n in names):
                continue
            if has_tscn:
                tscn_hits.setdefault(rel, []).append((i, s))
            elif derives:
                compare_hits.setdefault(rel, []).append((i, s))

    print("=" * 78)
    print("派生名站点（scene_file_path / get_file / get_basename）")
    print("=" * 78)
    for rel in sorted(derive_hits):
        for i, s in derive_hits[rel]:
            print("  %-40s:%-5d %s" % (rel, i, s[:110]))

    print()
    print("=" * 78)
    print("名字比较站点 A：在『会派生名字』的文件里比较字面量")
    print("=" * 78)
    for rel in sorted(compare_hits):
        for i, s in compare_hits[rel]:
            print("  %s:%d" % (rel, i))
            print("      %s" % s[:110])

    print()
    print("=" * 78)
    print("名字比较站点 B：字面量明确带 .tscn（任何文件都算信号）")
    print("=" * 78)
    for rel in sorted(tscn_hits):
        for i, s in tscn_hits[rel]:
            print("  %s:%d" % (rel, i))
            print("      %s" % s[:110])

    print()
    print("⚠️ 搬动/改名场景前，逐个确认上面两类站点：")
    print("   派生出来的名字一旦拿去比较，路径审计看不见，只能靠这里 + 房间级测试。")
    print("   已知历史案例：scene/squad/mainline_squad.gd（8 处）、scene/ui/ui.gd（5 处）、")
    print("   _tools/tests/floor2/test_floor2_flow.gd（裸名列表）、_tools/tests/squad/test_mainline_squad.gd（ends_with）。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
