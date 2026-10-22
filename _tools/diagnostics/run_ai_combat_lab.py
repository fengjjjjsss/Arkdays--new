"""Run actual Godot AI combat episodes and preserve reproducible metrics."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
GODOT = r'D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
AI_FILES = ['scene/squad/squad_ai.gd', 'scene/squad/kingslayer_ai.gd', 'scene/squad/squad_ai_base.gd', 'scene/squad/ai_controller.gd',
            'scene/actors/squad_actor.gd', 'resources/enemies/common/enemy.gd', 'resources/enemies/common/boss.gd', 'scene/actors/player.gd',
            'scene/combat/bullet.gd', 'scene/floor2/floor2_telegraph.gd', 'scene/effects/bomb_marker.gd',
            'scene/dev/ai_combat_lab.gd', '_tools/diagnostics/play_ai_combat_lab.gd']
TITLES = dict(zip(['bullet_storm', 'explosions', 'corner_cover', 'fast_enemies', 'high_threat', 'crowd',
                  'split_paths', 'enemies_and_pickups', 'partner_surrounded', 'rescue_under_fire', 'pompeii',
                  'narrow_gate', 'both_downed', 'elite_bombers', 'mixed_bombers'],
                 ['持续弹幕', '持续爆炸', '低血量墙角寻掩体', '快敌', '高威胁敌', '16人群怪', '两路合围',
                  '多敌与道具', '队友被包围', '敌人下救援', '联战庞贝', '窄口', '双倒失败检查', '精英自爆', '自爆混群']))

def fingerprints():
    return {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
            for name in AI_FILES if (ROOT / name).exists()}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cases', default='all')
    parser.add_argument('--rounds', type=int, default=2)
    parser.add_argument('--seconds', type=float, default=25)
    parser.add_argument('--speed', type=float, default=4)
    parser.add_argument('--seed', type=int, default=10301)
    parser.add_argument('--label', default='current')
    parser.add_argument('--modes', default='duet', help='duet,w,kingslayer')
    parser.add_argument('--timeout', type=float, default=600)
    parser.add_argument('--merge', help='Comma-separated prior result labels; write one combined report without running Godot.')
    args = parser.parse_args()
    if args.merge:
        inputs = [json.loads((ROOT / '.godot' / f'ai_combat_lab_{label}.json').read_text(encoding='utf-8'))
                  for label in args.merge.split(',')]
        versions = [d.get('ai_sha256_after') for d in inputs]
        same_version = bool(versions) and all(v is not None and v == versions[0] for v in versions)
        data = dict(label=args.label, episodes=[e for d in inputs for e in d['episodes']],
                    fixed_ai_version=all(d['fixed_ai_version'] for d in inputs) and same_version,
                    ai_sha256_before=versions[0], ai_sha256_after=versions[0],
                    input_reports=args.merge.split(','))
        target = ROOT / '.godot' / f'ai_combat_lab_{args.label}.json'
        target.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
        write_report(data, target)
        print(f"AI_LAB_REPORT_MERGED: {len(data['episodes'])} episodes")
        return 0
    before = fingerprints()
    startup = subprocess.STARTUPINFO() if sys.platform == 'win32' else None
    if startup:
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
    command = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://_tools/diagnostics/play_ai_combat_lab.gd', '--',
               '--cases=' + args.cases, '--rounds=' + str(args.rounds), '--seconds=' + str(args.seconds),
               '--speed=' + str(args.speed), '--seed=' + str(args.seed), '--modes=' + args.modes]
    result = subprocess.run(command, startupinfo=startup, capture_output=True,
                            encoding='utf-8', errors='replace', timeout=args.timeout)
    output = result.stdout + result.stderr
    log = ROOT / '.godot' / ('ai_combat_lab_' + args.label + '.log')
    log.parent.mkdir(exist_ok=True)
    log.write_text(output, encoding='utf-8')
    for line in output.splitlines():
        if not line.startswith('AI_EPISODE: '):
            print(line)
    source = ROOT / '.godot' / 'ai_combat_lab_results.json'
    failed = result.returncode != 0 or 'ERROR:' in output or 'AI_COMBAT_LAB_COMPLETE:' not in output
    if source.exists() and not failed:
        data = json.loads(source.read_text(encoding='utf-8'))
        data.update(label=args.label, ai_sha256_before=before, ai_sha256_after=fingerprints())
        data['fixed_ai_version'] = data['ai_sha256_before'] == data['ai_sha256_after']
        target = ROOT / '.godot' / ('ai_combat_lab_' + args.label + '.json')
        target.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
        write_report(data, target)
        for item in data['episodes']:
            w, k = item['members']['w'], item['members']['kingslayer']
            print(f"{item['case']} {item['mode']} seed={item['seed']} {item['reason']} "
                  f"t={item['seconds']:.2f} kills={item['kills']}/{item['spawned']} "
                  f"HP={w['hp']}/{k['hp']} damage={w['damage_taken']}/{k['damage_taken']} "
                  f"pickups={w['pickups']}/{k['pickups']} pressure={item['pressure_events']}")
    return int(failed)

def write_report(data, target):
    lines = ['# 双 AI 实际战斗试玩记录', '',
             'Godot 真实物理帧运行；没有模拟命中、关闭敌人伤害或补给作弊。双方全程 AI 控制。', '',
             f"本轮标签：{data['label']}；AI版本固定：{data['fixed_ai_version']}。原始逐角色事件与路径指标：`{target.relative_to(ROOT).as_posix()}`。", '',
             '团队击杀由真实敌人死亡记录；个人输出来自Enemy真实伤害威胁事件的source与实际扣血amount，不按距离猜击杀归因。个人指标另记录HP损失、倒地、复活、拾取、W实际子弹创建与弑君者挥刀次数。', '',
             '夹具：原地图灰色内室没有默认导航覆盖，实验室仅为庞贝补内室独立导航；墙碰撞、100HP与伤害不变。墙角案例初始受测角色1HP，属于明确低血量情境。救援两seed交替W/K初始倒地；双方同时倒地为预期失败检查。弹幕/爆炸至少持续12秒，阶段中无清房自动复活。庞贝上限100秒，超时不算通过。', '',
             '最长无进展仅在移动指令持续、实际位移不足1px且无伤害/攻击/拾取进展时累计；它是卡住候选，不代表所有停步都属于寻路失败。', '',
             '| 案例 | seed | 结果 | 秒 | 团队击杀 | W HP/受伤/倒地/拾取 | K HP/受伤/倒地/拾取 | 最长无进展 W/K 秒 |',
             '|---|---:|---|---:|---:|---|---|---|---|']
    for item in data['episodes']:
        w, k = item['members']['w'], item['members']['kingslayer']
        metrics = lambda role: '/'.join(str(role[key]) for key in ['hp', 'damage_taken', 'downs', 'pickups'])
        result = '预期双倒' if item.get('expected_match') else item['reason']
        lines.append(f"| {TITLES.get(item['case'], item['case'])} ({item['mode']}) | {item['seed']} | {result} | {item['seconds']:.1f} | {item['kills']}/{item['spawned']} | {metrics(w)} | {metrics(k)} | {w['max_stalled']:.2f}/{k['max_stalled']:.2f} |")
    failures = [e for e in data['episodes'] if e['reason'] != 'cleared' and not e.get('expected_match')]
    lines += ['', f"实战清场{sum(e['reason'] == 'cleared' for e in data['episodes'])}局，预期双倒{sum(bool(e.get('expected_match')) for e in data['episodes'])}局，倒地/超时等未完成{len(failures)}局。", '', '## 逐例观察', '']
    for item in data['episodes']:
        w, k = item['members']['w'], item['members']['kingslayer']
        lines.append(f"- {item['case']} ({item['mode']}) / {item['seed']}：{item['reason']}，存活成员{item['alive']}，剩余敌人{item['remaining_enemies']}；压力投射{item['pressure_events']}次，迫近威胁帧W/K={w.get('threat_frames', 0)}/{k.get('threat_frames', 0)}、闪避W/K={w.get('dodges', 0)}/{k.get('dodges', 0)}；W开火{w['shots']}次，K挥刀{k['slashes']}次；W/K复活{w['revives']}/{k['revives']}次。")
        lines.append(f"  实际输出W/K={w.get('damage_dealt', 0)}/{k.get('damage_dealt', 0)}；主动掩体选择/到达W={w.get('cover_seeks', 0)}/{w.get('cover_reached', 0)}、K={k.get('cover_seeks', 0)}/{k.get('cover_reached', 0)}；W射手LOS暴露={w.get('los_exposed_frames', 0)}/{w.get('los_observed_frames', 0)}帧，遮挡中实际命中事件={w.get('covered_damage_events', 0)}。")
        if item['case'] == 'pompeii':
            lines.append(f"  庞贝有效路径点{item.get('boss_valid_routes', 0)}/4、实际非瞬移移动{item.get('boss_walk_distance', 0):.1f}px、额外道具拦截{item.get('rejected_pickups', 0)}。")
        if item['case'] == 'split_paths':
            lines.append(f"  路径与碰撞有效检查点{item.get('patrol_valid_points', 0)}/16，完成两检查点敌人数{item.get('patrol_completed_enemies', 0)}/8。")
    report = ROOT.parent / '_artifacts' / 'ai_combat_lab' / 'report.md'
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text('\n'.join(lines) + '\n', encoding='utf-8')

if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    raise SystemExit(main())
