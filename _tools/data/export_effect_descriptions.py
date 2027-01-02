#!/usr/bin/env python3
"""Export every player-facing effect description to a flat editable text file.

只读导出：不写 docs/effects.md，也不写运行时 JSON。输出落在项目树外的
_artifacts 目录，供人工逐条改写描述。

用法：
    python _tools/data/export_effect_descriptions.py [输出路径]
"""
import datetime
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "_tools", "data"))

import build_effects_json as table  # noqa: E402

DEFAULT_OUT = os.path.join(os.path.dirname(ROOT), "_artifacts", "effects_desc", "effects_descriptions.txt")

# 硬伤：docs/development_guide.md 文案规则明确不写进玩家描述的写法
HARD_FLAGS = [
    (re.compile(r"\d+(?:\.\d+)?\s*像素|\d+\s*px"), "含像素距离"),
    (re.compile(r"基础的?\s*\d+(?:\.\d+)?\s*%|基础值|系数"), "含相对基准"),
    (re.compile(r"结算顺序|结算|筛选|算法|遍历|阈值|帧|投放层数"), "含实现细节"),
]

# 提示：多半是玩家需要的关键数值，只提醒作者确认写法是否得体
SOFT_FLAGS = [
    (re.compile(r"\d+(?:\.\d+)?\s*倍"), "含倍数"),
    (re.compile(r"附近|短暂|一段时间"), "含模糊表述"),
]


def flag_reasons(description):
    hard = [label for pattern, label in HARD_FLAGS if pattern.search(description)]
    soft = [label for pattern, label in SOFT_FLAGS if pattern.search(description)]
    return hard, soft


def source_lines(text):
    """返回 {(series_id, level): docs/effects.md 行号}。"""
    spots = {}
    heading = "## 效果表"
    block_start = text.split(heading + "\n", 1)[0].count("\n") + heading.count("\n") + 2
    block = text.split(heading + "\n", 1)[1].split("\n## ", 1)[0].splitlines()
    for offset, line in enumerate(block):
        if not line.startswith("|"):
            continue
        cells = [part.strip() for part in line.strip().strip("|").split("|")]
        if len(cells) != 8 or not cells[1].isdigit():
            continue
        spots[(cells[0], int(cells[1]))] = block_start + offset
    return spots


def build_text(document, spots):
    characters = document.get("characters", [])
    names = document.get("character_names", {})
    series = document.get("series", [])
    total = sum(len(item.get("levels", [])) for item in series)
    hard_rows = []
    soft_rows = []

    out = []
    out.append("# ============================================================")
    out.append("# 效果描述导出（只读清单，供修改文字）")
    out.append("# 源：docs/effects.md → 「效果表」第 5 列，即玩家在游戏里看到的描述")
    out.append("# 导出时间：" + datetime.date.today().isoformat())
    out.append("# 规模：%d 条描述 / %d 个系列 / %d 名角色" % (total, len(series), len(characters)))
    out.append("#")
    out.append("# 修改说明")
    out.append("# 1. 每条效果固定两行：")
    out.append("#      [L] 效果ID —— 内部锚点，请勿修改、勿删除")
    out.append("#      [D] 描述正文 —— 要改的就是这一行")
    out.append("# 2. 描述只能占一行，需要停顿就用中文标点；不要真的敲回车，也不要写半角竖线 |。")
    out.append("# 3. 以 # 开头的都是注释行，改不改都不影响回写。")
    out.append("# 4. 「! 硬伤」按 docs/development_guide.md 的文案规则判定：玩家描述不写像素距离、"
              "相对基准（如「为基础的117%」）、结算顺序等实现细节，建议都改。")
    out.append("# 5. 「? 提示」多半是玩家需要的关键数值或常见口语，只是提醒确认写法，可以保留。")
    out.append("# 6. 改完告诉我，我按 [L] 定位回写 docs/effects.md，再跑生成器与校验。")
    out.append("# ============================================================")
    out.append("")

    for role in characters:
        role_series = [item for item in series if item.get("character") == role]
        if not role_series:
            continue
        out.append("# ============================================================")
        out.append("# 角色：" + names.get(role, role) + "（%s）" % role)
        out.append("# ============================================================")
        for item in role_series:
            out.append("")
            out.append("# --- %s · %s（%s，%d 级）---" % (
                names.get(role, role), item.get("name"), item["series_id"], len(item.get("levels", []))))
            for level in item.get("levels", []):
                key = (item["series_id"], level["level"])
                description = level["description"]
                hard, soft = flag_reasons(description)
                level_id = "%s_%d" % (item["series_id"], level["level"])
                if hard:
                    hard_rows.append((level_id, level["display"], hard, description))
                if soft:
                    soft_rows.append((level_id, level["display"], soft, description))
                out.append("# docs/effects.md:%d ｜ 稀有度%d ｜ %s" % (
                    spots.get(key, 0), level["rarity"], level["display"]))
                out.append("[L] " + level_id)
                out.append("[D] " + description.replace("&#124;", "|"))
                if hard:
                    out.append("# ! 硬伤：" + "、".join(hard))
                if soft:
                    out.append("# ? 提示：" + "、".join(soft))
    out.append("")
    out.append("")
    out.append("# ============================================================")
    out.append("# 附：硬伤索引（%d 条，回写时忽略本节）" % len(hard_rows))
    out.append("# ============================================================")
    for level_id, display, hard, description in hard_rows:
        out.append("# [%s] %s —— %s" % (level_id, display, "、".join(hard)))
        out.append("#     " + description.replace("&#124;", "|"))
    out.append("")
    return "\n".join(out), total, len(hard_rows), len(soft_rows)


def main(argv):
    out_path = argv[0] if argv else DEFAULT_OUT
    with open(table.DOC_PATH, encoding="utf-8") as handle:
        raw = handle.read()
    document = table.compile_table(raw)
    text, total, hard_count, soft_count = build_text(document, source_lines(raw))
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)
    print("[OK] %d descriptions, hard %d, soft %d -> %s" % (total, hard_count, soft_count, out_path))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
