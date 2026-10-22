"""Run the full original 0-4 map with W and Kingslayer AI, preserving evidence."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from run_ai_combat_lab import GODOT, ROOT, AI_FILES

def sources():
    paths = set(AI_FILES + ['scene/floor1/floor1_4.tscn', 'scene/dev/map4_squad_test.gd', '_tools/diagnostics/play_map4_dual_ai.gd',
                            'scene/combat/wave_spawner.gd', 'resources/config/level_4.tres'])
    paths.update(str(p.relative_to(ROOT)).replace('\\', '/') for p in (ROOT / 'resources/config').glob('wave_4_*.tres'))
    return {p: hashlib.sha256((ROOT / p).read_bytes()).hexdigest() for p in sorted(paths)}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--rounds', type=int, default=3)
    parser.add_argument('--seconds', type=float, default=600)
    parser.add_argument('--speed', type=float, default=6)
    parser.add_argument('--seed', type=int, default=10301)
    parser.add_argument('--label', default='current')
    args = parser.parse_args()
    before = sources()
    command = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://_tools/diagnostics/play_map4_dual_ai.gd', '--',
               f'--rounds={args.rounds}', f'--seconds={args.seconds}', f'--speed={args.speed}', f'--seed={args.seed}']
    log_path = ROOT / '.godot' / f'map4_dual_ai_{args.label}.log'
    with log_path.open('w', encoding='utf-8') as log:
        run = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT,
                             timeout=max(90, args.rounds * args.seconds / max(args.speed, 1) * 2 + 60))
    output = log_path.read_text(encoding='utf-8')
    if run.returncode or 'ERROR:' in output or 'MAP4_TEST_COMPLETE:' not in output:
        print(f'Run failed; inspect {log_path}')
        return 1
    data = json.loads((ROOT / '.godot/map4_dual_ai_results.json').read_text(encoding='utf-8'))
    data.update(source_sha256_before=before, source_sha256_after=sources())
    data['fixed_version'] = before == data['source_sha256_after']
    (ROOT / '.godot' / f'map4_dual_ai_{args.label}.json').write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
    for episode in data['episodes']:
        print(f"seed={episode['seed']} {episode['reason']} waves={episode['wave_reached']}/6 kills={episode['kills']}/{episode['spawned']} seconds={episode['seconds']:.2f}")
    return 0

if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    raise SystemExit(main())
