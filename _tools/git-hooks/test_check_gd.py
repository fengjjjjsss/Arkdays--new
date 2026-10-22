#!/usr/bin/env python3
"""Regression test for check_gd.py's MERGED ("##" merged with a declaration) rule.

Why this exists: the rule is a heuristic over comment PROSE, so it has two
opposite failure modes, and both are silent:

  * too loose  -> it blocks commits over harmless comments. Real case that
                  motivated the current shape:
                    ## 为什么不用给脚本加 `@export`：... 由代码 `SCRIPT.new()` 创建
                  (a keyword and a '(' on the same line, nothing merged)
  * too tight  -> it stops catching real merged lines, and the hook quietly
                  becomes decoration.

Both directions are pinned here as a table of (line, should_flag) pairs.

Usage: python _tools/git-hooks/test_check_gd.py
Exit 0 = all cases agree, 1 = a case regressed.
"""

import importlib.util
import sys
from pathlib import Path

HOOK = Path(__file__).resolve().parent / "check_gd.py"

_spec = importlib.util.spec_from_file_location("check_gd", HOOK)
check_gd = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_gd)


def flags(line):
    """Mirror exactly what check() does for one line."""
    m = check_gd.MERGED.search(line)
    return m is not None and not check_gd.is_quoted(line, m.start("decl"))


# (line, should_flag)
CASES = [
    # --- genuine merges: a real declaration swallowed by a '##' line ---
    ("## 护盾值 var shield: int = 3", True),
    ("## 初始化 func _ready() -> void:", True),
    ("## 常量 const SPEED := 100", True),
    ("## 常量 const SPEED = 100", True),
    ("## 信号 signal died(who)", True),
    ("## @export var hp: int = 3", True),
    ("## 速度 var speed: float = 96.0", True),
    ("## 血量var hp=3", True),                      # no space before the keyword
    ("## 血量 @export var hp: int = 3 是合并行", True),

    # --- prose that merely NAMES a keyword (loose-regex false positives) ---
    ("## 为什么不用给脚本加 `@export`：特效节点全部由代码 `SCRIPT.new()` 创建、", False),
    ("## 设置 var hp：用 get_hp() 读", False),       # Chinese colon, not ':'
    ("## 这里 preload(...) 一个脚本", False),
    ("## 见 shockwave_fx.gd 顶部说明", False),
    ("## 每个函数上方有 `##` 文档注释说明用途", False),
    ("## 由 Player 按 PickupConfig.shockwave_radius 传入", False),
    ("## @export 只对「场景里的实例」有意义", False),
    ("## 走 base64 + Python 管道（utf-8 无BOM）", False),
    ("## 2. No 'var x := expr' type inference inside functions", False),

    # --- prose QUOTING a declaration inside inline code ---
    ("## 铁律：函数体内禁止 `var x := expr` 推断", False),
    ('## 错误示范 "var hp = 3" 会合并行', False),
    ("## `@export var config: FxConfig`：非空时以它为准", False),
    ("## `func _ready()` 在每个节点进树时调用", False),
    ("## 未闭合的 ` 反引号 var hp=3", False),

    # --- plain code lines are not comments and are never this rule's business ---
    ("var hp: int = 3", False),
    ("func _ready() -> void:", False),
]


def main():
    failures = 0
    for line, want in CASES:
        got = flags(line)
        if got != want:
            failures += 1
        print("%s want=%-5s got=%-5s  %s" % ("OK  " if got == want else "FAIL", want, got, line))
    print("CHECK_GD_%s: %d cases, %d failures"
          % ("PASS" if failures == 0 else "FAIL", len(CASES), failures))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
