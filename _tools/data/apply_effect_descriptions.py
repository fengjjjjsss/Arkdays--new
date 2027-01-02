#!/usr/bin/env python3
"""Write edited effect descriptions from a [L]/[D] list back into docs/effects.md.

只改「效果表」第 5 列（描述）；名称、稀有度、参数、系列表一律不动。
用法：
    python _tools/data/apply_effect_descriptions.py <更新文件> [--check]

更新文件格式（# 开头为注释，空行忽略）：
    [L] 系列ID_等级
    [D] 新描述正文
遇到未知 ID、重复 ID、空描述或多行描述时整批拒绝，不写文件。
"""
import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "_tools", "data"))

import build_effects_json as table  # noqa: E402

HEADING = "## 效果表"
COLUMN_COUNT = 8
DESCRIPTION_COLUMN = 4


def parse_updates(path):
    """读取 [L]/[D] 清单，返回 (更新字典, 问题列表)。"""
    updates, problems = {}, []
    current = None
    with open(path, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            line = raw.rstrip("\n").rstrip("\r")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            if line.startswith("[L] "):
                if current is not None:
                    problems.append("第%d行：%s 缺少 [D] 描述" % (number, current))
                current = line[4:].strip()
                if current in updates:
                    problems.append("第%d行：重复 ID %s" % (number, current))
                continue
            if line.startswith("[D] "):
                if current is None:
                    problems.append("第%d行：[D] 出现在 [L] 之前" % number)
                    continue
                description = line[4:]
                if description != description.strip():
                    problems.append("第%d行：%s 描述首尾有空白" % (number, current))
                if not description.strip():
                    problems.append("第%d行：%s 描述为空" % (number, current))
                updates[current] = description.strip()
                current = None
                continue
            problems.append("第%d行：无法识别的行 %r" % (number, line[:40]))
        if current is not None:
            problems.append("%s 缺少 [D] 描述" % current)
    return updates, problems


def split_row(line):
    return [cell.strip() for cell in line.strip().strip("|").split("|")]


def rewrite(text, updates):
    """返回 (新文本, 已改ID列表, 问题列表)。"""
    head, rest = text.split(HEADING + "\n", 1)
    marker = "\n## "
    if marker in rest:
        block, remainder = rest.split(marker, 1)
        tail = marker + remainder
    else:
        block, tail = rest, ""
    applied, problems = [], []
    lines = block.split("\n")
    for index, line in enumerate(lines):
        if not line.startswith("|"):
            continue
        cells = split_row(line)
        if len(cells) != COLUMN_COUNT or not cells[1].isdigit():
            continue
        key = "%s_%s" % (cells[0], cells[1])
        if key not in updates:
            continue
        description = updates[key]
        if "|" in description:
            problems.append("%s 描述含半角竖线，请改用中文标点" % key)
            continue
        cells[DESCRIPTION_COLUMN] = description
        lines[index] = "|" + "|".join(cells) + "|"
        applied.append(key)
    missing = sorted(set(updates) - set(applied))
    for key in missing:
        if not any(problem.startswith(key) for problem in problems):
            problems.append("未在效果表中找到 ID：%s" % key)
    if problems:
        return None, applied, problems
    return head + HEADING + "\n" + "\n".join(lines) + tail, applied, problems


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("updates")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)
    try:
        updates, problems = parse_updates(args.updates)
        if not updates:
            problems.append("清单里没有任何 [L]/[D] 条目")
        if problems:
            raise ValueError("; ".join(problems))
        with open(table.DOC_PATH, encoding="utf-8", newline="") as handle:
            text = handle.read()
        if "\r\n" in text:
            raise ValueError("docs/effects.md 含 CRLF，请先统一为 LF")
        new_text, applied, problems = rewrite(text, updates)
        if problems:
            raise ValueError("; ".join(problems))
        table.compile_table(new_text)
        if not args.check:
            with open(table.DOC_PATH, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(new_text)
        print("[OK] %d/%d 条描述已%s" % (len(applied), len(updates), "校验通过（未写入）" if args.check else "写入 docs/effects.md"))
    except (ValueError, OSError, KeyError, TypeError, IndexError) as error:
        print("[FAIL] " + str(error))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
