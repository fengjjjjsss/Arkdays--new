"""极端效果组合压测：一个组合一个 Godot 进程（= 一个隔离房间），汇总计数器与运行期错误。

用法：
    python _tools/testing/run_effect_combos.py                 # 全部组合
    python _tools/testing/run_effect_combos.py trio_full       # 只跑名字里含该关键字的组合
    python _tools/testing/run_effect_combos.py --list          # 只列出组合表

每个组合的真打结果是 `_tools/tests/items/test_effect_combos.gd` 打印的 `COMBO_RESULT ...` 一行；
本脚本额外扫进程 stdout/stderr 里的运行期错误（SCRIPT ERROR / Invalid call / Nonexistent ...），
两者合并后判定通过与否，并把完整日志写进 `.godot/effect-combos.log`。
"""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
GODOT = r'D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
sys.stdout.reconfigure(encoding='utf-8', errors='replace')

STREET = 'res://scene/floor2/floor2_street.tscn'
YARD = 'res://scene/floor2/floor2_yard.tscn'
CANAL = 'res://scene/floor2/floor2_canal.tscn'
ARENA = 'res://scene/floor2/floor2_arena.tscn'
PASS = 'res://scene/chapter3/chapter3_pass.tscn'
REWARD = 'res://scene/floor2/floor2_reward1.tscn'

# 极端组合表：(id, 场景, 帧数, 组合描述, 附加期望)
# 组合描述里 `角色:full` = 该角色全系列全等级；`系列id:等级` = 逐级授予到该等级。
W_BLAST = ('w_surprise:4,w_shock:3,w_aftermath:1,w_jackpot:1,w_decoy:1,w_recycle:1,'
           'w_fuse:1,w_sneak_shot:2,w_bounty:3,w_expert:3,w_smoke:1,w_support_alpha:1,'
           'w_support_beta:1,w_attack:5,w_defense:5,w_capacity:2,w_recharge:2,w_shield:2,'
           'w_lightfoot:1,w_guardian:1')
KS_EXECUTE = ('ks_wolf_fang:4,ks_raid:3,ks_assassin:2,ks_exploit_alpha:1,ks_exploit_beta:1,'
              'ks_last_stand:1,ks_provoke:1,ks_tread:1,ks_blood_shield:1,ks_sheath:1,'
              'ks_momentum:1,ks_grace:1,ks_counter:3,ks_hunt:3,ks_attack:5,ks_defense:5,'
              'ks_capacity:2,ks_recharge:2,ks_shield:2,ks_guardian:1')
SK_PLATFORM = ('sk_bone_slash:4,sk_ambush:3,sk_mobility_alpha:2,sk_mobility_beta:1,'
               'sk_mobility_gamma:1,sk_wide:3,sk_hunting_ground:2,sk_high_ground:2,'
               'sk_scavenge:1,sk_landing:1,sk_ricochet:1,sk_pilfer:1,sk_attack:5,'
               'sk_defense:5,sk_capacity:2,sk_recharge:2,sk_shield:2,sk_guardian:1')
SURVIVE = ('w_expert:3,w_guardian:1,w_shield:2,w_defense:5,ks_last_stand:1,ks_guardian:1,'
           'ks_shield:2,ks_defense:5,sk_mobility_alpha:2,sk_guardian:1,sk_shield:2,sk_defense:5')

SCENARIOS = [
    # id, 场景, 帧数, 组合, 备注
    ('w_full_street', STREET, 1500, 'w:full', 'W 全满（41 条）——爆炸/大奖/诱饵/引信全开'),
    ('ks_full_street', STREET, 1500, 'kingslayer:full', '弑君者全满（41 条）——破防处决/防反/追猎全开'),
    ('sk_full_street', STREET, 1500, 'skull:full', '碎骨全满（39 条）——骨斩/机动/猎场/制高全开'),
    ('trio_full_street', STREET, 2400, 'w:full,kingslayer:full,skull:full', '三人全满（121 条）'),
    ('blast_combo_yard', YARD, 1800, W_BLAST, 'W 爆炸链拉满（惊喜IV+震荡III+余波+大奖+诱饵+奇袭）'),
    ('execute_combo_yard', YARD, 1800, KS_EXECUTE, '弑君者破防处决链拉满（狼牙IV+绕袭+防反III）'),
    ('platform_combo_canal', CANAL, 1800, SK_PLATFORM, '碎骨高台资源链拉满（骨斩IV+钩爪+猎场+制高）'),
    ('trio_full_arena', ARENA, 2400, 'w:full,kingslayer:full,skull:full', '三人全满 + 竞技场 Boss 战'),
    ('trio_full_pass', PASS, 1800, 'w:full,kingslayer:full,skull:full', '三人全满 + 第三章高台关'),
    ('trio_full_reward', REWARD, 1200, 'w:full,kingslayer:full,skull:full',
     '三人全满进奖励房（池子在"几乎全拥有"时的边界）'),
]

ERROR_PATTERNS = re.compile(
    r'SCRIPT ERROR|Parse Error|Invalid call|Nonexistent function|Cannot convert|'
    r'Attempt to call|Invalid assignment|Invalid type in function|Invalid access to property',
    re.IGNORECASE)


def run_scenario(name, scene, frames, effects, note, timeout):
    args = [GODOT, '--headless', '--path', str(ROOT), '--script',
            'res://_tools/tests/items/test_effect_combos.gd', '--',
            'scenario=%s' % name, 'scene=%s' % scene,
            'frames=%d' % frames, 'effects=%s' % effects]
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = 0
    output = ''
    code = 1
    try:
        result = subprocess.run(args, capture_output=True, text=True, encoding='utf-8',
                                errors='replace', startupinfo=startup, timeout=timeout)
        output = (result.stdout or '') + (result.stderr or '')
        code = result.returncode
    except subprocess.TimeoutExpired as error:
        def decoded(value):
            return value.decode('utf-8', errors='replace') if isinstance(value, bytes) else (value or '')
        output = decoded(error.stdout) + decoded(error.stderr) + '\nEFFECT_COMBO_TIMEOUT: %d seconds\n' % timeout
        code = 1
    error_lines = sorted({line.strip()[:150] for line in output.splitlines() if ERROR_PATTERNS.search(line)})
    match = re.search(r'COMBO_RESULT (.*)', output)
    fields = {}
    if match:
        for token in match.group(1).split():
            key, _, value = token.partition('=')
            fields[key] = value
    return {
        'name': name, 'scene': Path(scene).name, 'frames': frames, 'note': note,
        'code': code, 'fields': fields, 'errors': error_lines, 'output': output,
    }


def main():
    argv = sys.argv[1:]
    if '--list' in argv:
        for name, scene, frames, effects, note in SCENARIOS:
            print('%-22s %-26s %5d 帧  %s' % (name, Path(scene).name, frames, note))
        return 0
    filters = [value.lower() for value in argv if not value.startswith('--')]
    selected = [item for item in SCENARIOS if not filters or any(key in item[0] for key in filters)]
    if not selected:
        print('没有匹配的组合')
        return 2
    results = []
    logs = []
    failed = 0
    for name, scene, frames, effects, note in selected:
        timeout = max(240, int(frames / 60.0 * 6))
        outcome = run_scenario(name, scene, frames, effects, note, timeout)
        results.append(outcome)
        logs.append('===== %s (%s, %d frames) =====\n%s' % (name, outcome['scene'], frames, outcome['output']))
        fields = outcome['fields']
        combo_ok = (outcome['code'] == 0 and fields.get('failures') == '0'
                    and not outcome['errors'] and bool(fields))
        failed += 0 if combo_ok else 1
        print('%-22s %s  %s' % (
            name, 'PASS' if combo_ok else 'FAIL',
            ' '.join('%s=%s' % (key, fields[key]) for key in
                     ('owner_effects', 'kills', 'spawns', 'crit_kills', 'boxes', 'sneak',
                      'grenades', 'hunt', 'prey', 'reflected', 'pickups', 'slows',
                      'maxbreak', 'stun', 'weaken', 'elevated', 'pools_resolved', 'pool_stall',
                      'reward_finished', 'downed_max', 'wiped', 'pressure', 'ms') if key in fields)))
        if not combo_ok:
            if not fields:
                print('    !! 没有 COMBO_RESULT（进程退出码 %d）' % outcome['code'])
            if outcome['errors']:
                for line in outcome['errors'][:4]:
                    print('    !! %s' % line)
    (ROOT / '.godot' / 'effect-combos.log').write_text('\n'.join(logs), encoding='utf-8')
    print('EFFECT_COMBOS_%s: %d/%d 通过（失败 %d）｜明细 .godot/effect-combos.log'
          % ('PASS' if failed == 0 else 'FAIL', len(selected) - failed, len(selected), failed))
    return 0 if failed == 0 else 1


if __name__ == '__main__':
    raise SystemExit(main())
