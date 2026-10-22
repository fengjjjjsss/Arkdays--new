"""把多次"从头到尾"AI 托管通关的观察结果汇成可读报告。

读 .godot/campaign_pacing_*.json（每次完整通关一份），输出：
  1) 逐次总览：通关/团灭/僵局/超时的房间数、战斗总时长、总掉血、总倒地；
  2) 逐房汇总：多局的胜负分布、时长、掉血、倒地、同屏峰值、打到第几波。

默认写到 .godot/（缓存目录、不进仓库），需要落盘到别处用 --out。
用法：python _tools/reports/report_campaign_runs.py [--tags run1,run2,...] [--out <path>]
"""
import argparse
import glob
import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

## 房间顺序（与 _tools/diagnostics/play_campaign_pacing.gd 的 CHAIN 一致）。
CHAIN = ["0-0", "0-1", "0-2", "0-3", "0-4", "R1",
         "1-1", "1-2", "1-3", "R2", "1-4", "1-5", "1-6", "R3", "1-7", "R4",
         "2-1", "2-2", "2-3", "R5", "2-4", "2-5", "2-6", "R6", "2-7", "2-8"]

## 结果标记：清场、团灭、僵局（长时间无掉血无击杀无推进）、超时（观察窗到点）。
RESULT_ORDER = ["cleared", "defeat", "stalled", "timeout"]


def load_runs(tags):
    runs = []
    for tag in tags:
        path = ROOT / ".godot" / ("campaign_pacing_%s.json" % tag)
        if not path.exists():
            print("missing run file:", path.name)
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        runs.append((tag, data))
    return runs


def combat_rows(runs):
    """按房间合并所有局的记录（跳过奖励房）。"""
    merged = {}
    for tag, data in runs:
        for row in data.get("rooms", []):
            if row.get("kind") != "combat":
                continue
            merged.setdefault(row["room"], []).append(row)
    return merged


def fmt(value, digits=1):
    return ("%%.%df" % digits) % value


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--tags", default="")
    parser.add_argument("--out", default=".godot/campaign_playthrough.md")
    args = parser.parse_args()
    tags = [t for t in args.tags.split(",") if t] or sorted(
        Path(p).stem.replace("campaign_pacing_", "")
        for p in glob.glob(str(ROOT / ".godot" / "campaign_pacing_run*.json")))
    runs = load_runs(tags)
    if not runs:
        print("no run data found")
        return 1
    merged = combat_rows(runs)

    lines = []
    print("== 逐次总览（%d 次完整通关，AI 托管，时间倍速 %g，单房上限 %g 秒）==" % (
        len(runs), runs[0][1].get("time_scale", 0), runs[0][1].get("timeout", 0)))
    lines.append("# 全流程 AI 托管通关观察（%d 次）" % len(runs))
    lines.append("")
    lines.append("口径：正式链 26 个节点（5 战斗房第一章 + 3 奖励 + 7 战斗房第二章 + 3 奖励 + 8 战斗房第三章），")
    lines.append("AI 托管自然作战、奖励房按固定顺序领取成长、团灭后按满状态继续下一房；")
    lines.append("`stalled` = 连续 60 秒既不掉血也没有击杀也没有波次推进（AI 卡住/够不着），`timeout` = 单房观察窗到点。")
    lines.append("")
    lines.append("| 局 | 清场 | 团灭 | 僵局 | 超时 | 战斗总时长(s) | 总掉血 | 总倒地 |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|")
    header = "%-6s %6s %6s %6s %6s %12s %8s %8s"
    print(header % ("局", "清场", "团灭", "僵局", "超时", "战斗总时长", "总掉血", "总倒地"))
    for tag, data in runs:
        rows = [r for r in data.get("rooms", []) if r.get("kind") == "combat"]
        counts = {key: sum(1 for r in rows if r.get("result") == key) for key in RESULT_ORDER}
        total_seconds = sum(float(r.get("seconds", 0.0)) for r in rows)
        total_damage = sum(float(r.get("damage_taken", 0.0)) for r in rows)
        total_downs = sum(int(r.get("downs", 0)) for r in rows)
        cells = "%-6s %6d %6d %6d %6d %12.1f %8.1f %8d" % (
            tag, counts["cleared"], counts["defeat"], counts["stalled"], counts["timeout"],
            total_seconds, total_damage, total_downs)
        print(cells)
        lines.append("| %s | %d | %d | %d | %d | %.1f | %.1f | %d |" % (
            tag, counts["cleared"], counts["defeat"], counts["stalled"], counts["timeout"],
            total_seconds, total_damage, total_downs))
    lines.append("")

    print()
    print("== 逐房汇总 ==")
    lines.append("## 逐房汇总")
    lines.append("")
    lines.append("| 房间 | 结果分布 | 时长中位/最短/最长(s) | 掉血均值(最大) | 倒地合计 | 同屏峰值(最大) | 打到波次 |")
    lines.append("|---|---|---|---:|---:|---:|---|")
    print("%-6s %-24s %-20s %-14s %6s %-12s %s" % ("房间", "结果分布", "时长中/短/长", "掉血均值(最大)", "倒地", "峰值(最大)", "波次"))
    for room in CHAIN:
        rows = merged.get(room)
        if not rows:
            continue
        if rows[0].get("kind") != "combat":
            lines.append("| %s | 奖励房 | - | - | - | - | - |" % room)
            continue
        seconds = [float(r.get("seconds", 0.0)) for r in rows]
        damages = [float(r.get("damage_taken", 0.0)) for r in rows]
        peaks = [int(r.get("peak_enemies", 0)) for r in rows]
        downs = sum(int(r.get("downs", 0)) for r in rows)
        distribution = " ".join("%s×%d" % (key, sum(1 for r in rows if r.get("result") == key))
                                for key in RESULT_ORDER if any(r.get("result") == key for r in rows))
        waves = " ".join("%d/%d" % (int(r.get("waves_reached", 0)), int(r.get("waves_total", 0))) for r in rows)
        print("%-6s %-24s %5.0f/%5.0f/%5.0f %8.1f(%5.1f) %6d %6d(%-3d) %s" % (
            room, distribution, statistics.median(seconds), min(seconds), max(seconds),
            statistics.mean(damages), max(damages), downs, statistics.mean(peaks), max(peaks), waves))
        lines.append("| %s | %s | %.0f / %.0f / %.0f | %.1f (%.1f) | %d | %.1f (%d) | %s |" % (
            room, distribution, statistics.median(seconds), min(seconds), max(seconds),
            statistics.mean(damages), max(damages), downs, statistics.mean(peaks), max(peaks), waves))
    lines.append("")

    ## 只看"没有一次清场"的房间：这类才是真正卡住的地方。
    stuck = [room for room in CHAIN
             if merged.get(room) and merged[room][0].get("kind") == "combat"
             and not any(r.get("result") == "cleared" for r in merged[room])]
    lines.append("## 从未清场的房间")
    lines.append("")
    if stuck:
        for room in stuck:
            rows = merged[room]
            detail = " ".join("%s(%d/%d波,%d秒,%d掉血)" % (r.get("result"), int(r.get("waves_reached", 0)),
                                                          int(r.get("waves_total", 0)), int(float(r.get("seconds", 0))),
                                                          int(float(r.get("damage_taken", 0)))) for r in rows)
            lines.append("- **%s**：%s" % (room, detail))
            print("STUCK %s: %s" % (room, detail))
    else:
        lines.append("- 无：所有战斗房至少有一次清场。")
        print("STUCK: none")
    lines.append("")

    out_path = ROOT / args.out
    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("report written:", out_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
