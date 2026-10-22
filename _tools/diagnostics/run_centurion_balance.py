"""跑 2-8 平衡实测：四档成长 × 每档两局，满状态进场，真实 AI 自动作战。

用法：
    python _tools/diagnostics/run_centurion_balance.py                 # 默认两局/档、240 秒超时、5 倍速
    python _tools/diagnostics/run_centurion_balance.py --runs 2 --speed 5 --timeout 240 --label v1

产物：
    .godot/centurion_balance.json     原始逐局数据（由 Godot 侧写入）
    docs/validation.md         可读报告（表格 + 口径说明）
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
GODOT = r"D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
RESULT = ROOT / ".godot" / "centurion_balance.json"
REPORT = ROOT.parent / "_artifacts" / "centurion_balance" / "report.md"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--runs", type=int, default=2, help="每档局数")
    parser.add_argument("--timeout", type=float, default=240.0, help="单局上限（模拟秒）")
    parser.add_argument("--speed", type=float, default=5.0, help="时间倍速（物理步长保持 1/60 秒）")
    parser.add_argument("--label", default="current")
    parser.add_argument("--from-json", action="store_true", help="不重跑 Godot，直接用已有 .godot/centurion_balance.json 出报告")
    parser.add_argument("--timeout-wall", type=float, default=3600)
    args = parser.parse_args()
    REPORT.parent.mkdir(parents=True, exist_ok=True)

    if args.from_json:
        if not RESULT.exists():
            print("CENTURION_BALANCE_FAIL: no JSON result")
            return 1
        data = json.loads(RESULT.read_text(encoding="utf-8"))
        REPORT.write_text(render(data, args), encoding="utf-8")
        print("CENTURION_BALANCE_REPORT: %s" % REPORT)
        return 0

    startup = subprocess.STARTUPINFO() if sys.platform == "win32" else None
    if startup:
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
    command = [GODOT, "--headless", "--path", str(ROOT), "--script", "res://_tools/diagnostics/play_centurion_balance.gd", "--",
               "--runs=%d" % args.runs, "--timeout=%g" % args.timeout, "--speed=%g" % args.speed]
    result = subprocess.run(command, startupinfo=startup, capture_output=True, encoding="utf-8",
                            errors="replace", timeout=args.timeout_wall)
    lines = [line for line in result.stdout.splitlines() if line.startswith("CENTURION_")]
    for line in lines:
        print(line if line.startswith("CENTURION_EPISODE") else line)
    (ROOT / ".godot" / ("centurion_balance_%s.log" % args.label)).write_text(result.stdout + result.stderr,
                                                                            encoding="utf-8")
    if not RESULT.exists():
        print("CENTURION_BALANCE_FAIL: no JSON result")
        return 1
    data = json.loads(RESULT.read_text(encoding="utf-8"))
    report = render(data, args)
    REPORT.write_text(report, encoding="utf-8")
    print("CENTURION_BALANCE_REPORT: %s" % REPORT)
    return 0 if result.returncode == 0 else 1


def render(data: dict, args) -> str:
    episodes = data["episodes"]
    lines = ["# 2-8 黄沙之心平衡实测（%s）" % args.label, "",
             "每档 %d 局、满状态进场（满血 + 满盾）、真实 AI 托管自然作战，单局上限 %.0f 模拟秒；"
             "物理步长固定 1/60 秒，时间倍速 %.1f。**不强行清波、不加无敌**，只做观察记录。" % (
                 args.runs, args.timeout, data.get("time_scale", args.speed)), "",
             "成长口径（等价奖励房选择）：无成长 0；半成长 伤害+2/移速+15%/射速+20%/技能容量+1；"
             "全成长队1(火力) 伤害+3/移速+15%/射速+20%/容量+1/盾上限+1；"
             "全成长队2(生存) 伤害+2/移速+15%/射速+20%/防爆+1/容量+1/盾上限+1。", "",
             "| 档位 | 局 | 结果 | 时长(秒) | 掉血合计 | 倒地 | 波次 | Boss阶段 | Boss剩余HP | 结束HP(W/K/碎骨) | 结束盾 |",
             "|---|---|---|---|---|---|---|---|---|---|---|"]
    for episode in episodes:
        members = episode["members"]
        hp = "/".join("%.1f" % float(m["hp"]) for m in members)
        shield = "/".join("%d" % int(m["shield"]) for m in members)
        lines.append("| %s | %d | %s | %.1f | %.1f | %d | %d/%d | %d | %.1f | %s | %s |" % (
            episode["profile"], episode["run"], episode["result"], episode["seconds"], episode["damage_taken"],
            episode["downs"], episode["waves_cleared"], episode["waves_total"], episode["boss_phase"],
            episode["boss_hp"], hp, shield))
    lines += ["", "## 逐局说明", ""]
    for episode in episodes:
        downed = [m["role"] for m in episode["members"] if m["downed"]]
        tail = ("，结束时仍倒地：" + "/".join(downed)) if downed else ""
        lines.append("- %s 第 %d 局（seed %d）：%s，%.1f 秒，清 %d/%d 波，Boss 阶段 %d 剩 %.1f HP，倒地 %d 次%s。" % (
            episode["profile"], episode["run"], episode["seed"], episode["result"], episode["seconds"],
            episode["waves_cleared"], episode["waves_total"], episode["boss_phase"], episode["boss_hp"],
            episode["downs"], tail))
    lines += ["", "口径与边界：① 这是 AI 托管样本，不代表人类操作水平；② 每档只有 %d 局，不构成统计结论；"
                  "③ 成长档位是『等价奖励房选择』的人工设定，不是真实推关路线。" % args.runs, ""]
    return "\n".join(lines)


if __name__ == "__main__":
    raise SystemExit(main())
