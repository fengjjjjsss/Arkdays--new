#!/usr/bin/env python3
"""ARKdays! pre-commit checker for .gd files.

Enforces the project rules from AGENTS.md:
  1. No UTF-8 BOM (PowerShell Out-File writes BOM -> Godot parse crash)
  2. No 'var x := expr' type inference inside functions (warnings_as_errors)
  3. No '##' comments merged onto the same line as func/var/const/signal
  4. File must be valid UTF-8 (comment text may be Chinese - that is intended)

Usage: python check_gd.py <file.gd> [more.gd ...]
Exit 0 = all good, 1 = violations found.
"""

import re
import sys

# Windows consoles default to GBK; keep output printable regardless of content
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

BOM = b"\xef\xbb\xbf"

# Indented 'var x :=' -> inside a function body (class-level vars are not indented)
VAR_INFER = re.compile(r"^\s+var\s+[A-Za-z_]\w*\s*:=")

# '##' comment physically merged with a declaration on the same line.
#
# Shape required: the keyword must be followed by an ACTUAL declaration
# (an identifier, then the declaration's "shape" - ( for func/signal,
# := / : / = for var/const). Uses ASCII char class lookarounds (not \b) so
# Chinese comment text does not create a false word boundary.
#
# Why not the looser "keyword ... then any ( or = later on the line":
# that fires on perfectly good prose. Real example caught in the wild --
#   ## 为什么不用给脚本加 `@export`：特效节点全部由代码 `SCRIPT.new()` 创建
# has both a keyword (@export) and a '(' (from SCRIPT.new()), yet nothing
# is merged. Prose that names a keyword and calls a function in the same
# sentence must not fail the hook. Merged lines still match, e.g.
#   ## 护盾值 var shield: int = 3      -> var + ident + ':'
#   ## 初始化 func _ready() -> void:   -> func + ident + '('
#   ## 常量 const SPEED := 100         -> const + ident + ':='
#
# The lookbehind also excludes the three quote characters, so a comment that
# QUOTES an example is not mistaken for one:
#   ## 2. No 'var x := expr' type inference   -> not a merge
# Use \x27 / \x22 / \x60 so the pattern itself needs no awkward escaping.
#
# The keyword is captured as 'decl' because check() needs its column: a
# declaration wrapped in Markdown inline code is being QUOTED by the prose,
# not merged into it, e.g.
#   ## `@export var config: FxConfig`：非空时以它为准
# Those are skipped by counting backticks (see check()).
NOT_QUOTED = r"(?<![A-Za-z0-9_\x27\x22\x60])"
MERGED = re.compile(
    r"^##[^\n]*?" + NOT_QUOTED + r"(?P<decl>"
    r"func\s+[A-Za-z_]\w*\s*\("
    r"|var\s+[A-Za-z_]\w*\s*(?::=|:|=)"
    r"|const\s+[A-Za-z_]\w*\s*(?::=|:|=)"
    r"|signal\s+[A-Za-z_]\w*\s*\("
    r"|@export[^\n]*?" + NOT_QUOTED + r"var\s+[A-Za-z_]\w*"
    r")"
)


def is_quoted(line, column):
    """True if `column` sits inside a `...` inline-code span (odd backticks)."""
    return line.count("`", 0, column) % 2 == 1


def check(path):
    problems = []
    with open(path, "rb") as f:
        raw = f.read()
    if raw.startswith(BOM):
        problems.append("BOM detected - file must be UTF-8 without BOM")
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as e:
        problems.append("not valid UTF-8: %s" % e)
        return problems
    for i, line in enumerate(text.splitlines(), 1):
        if VAR_INFER.search(line):
            problems.append("line %d: 'var x :=' inference inside function: %s" % (i, line.strip()))
        merged = MERGED.search(line)
        if merged is not None and not is_quoted(line, merged.start("decl")):
            problems.append("line %d: '##' merged with declaration: %s" % (i, line.strip()))
    return problems


def main(argv):
    bad = False
    for path in argv:
        problems = check(path)
        if problems:
            bad = True
            print("[FAIL] %s" % path)
            for p in problems:
                print("       %s" % p)
    if bad:
        print("Pre-commit check FAILED - fix the .gd files above.")
        return 1
    print("[OK] %d .gd file(s) pass all checks" % len(argv))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
