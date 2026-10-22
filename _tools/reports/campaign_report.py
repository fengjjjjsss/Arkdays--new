"""Unified authored campaign reports. Run --help for modes and scope limits."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from campaign_data import ROOT, campaign_rooms


def render(rooms: list[dict], mode: str, pacing: list[Path]) -> str:
    lines = ['Authored wave resources only; not a run route, dynamic enemies, HP scaling or balance acceptance.']
    if mode == 'hotspots':
        rows = {}
        for path in pacing:
            for row in json.loads(path.read_text(encoding='utf-8')).get('rooms', []):
                key = str(row.get('scene_path') or row.get('room'))
                if key not in rows or float(row.get('seconds', 0)) > float(rows[key].get('seconds', 0)):
                    rows[key] = row
        if not rows:
            raise ValueError('No pacing observations. Supply --pacing PATH (repeatable); no static peak estimate is substituted.')
        lines.append('Observed room | seconds | peak_enemies | peak_wave | damage_taken | downs | result')
        for row in sorted(rows.values(), key=lambda value: -int(value.get('peak_enemies', 0))):
            lines.append(' | '.join(str(row.get(key, '-')) for key in
                                   ('room', 'seconds', 'peak_enemies', 'peak_wave', 'damage_taken', 'downs', 'result')))
        lines.append('Wave structure is available via waves/rooms; observation labels are not guessed into scene identities.')
        return '\n'.join(lines) + '\n'
    for room in rooms:
        waves = room['waves']
        total = sum(wave['total'] for wave in waves)
        peak = max((wave['total'] for wave in waves), default=0)
        lines.append(f"{room['scene']} -> {room['level']} | waves={len(waves)} authored_enemies={total} largest_wave={peak}")
        if mode == 'waves':
            for index, wave in enumerate(waves, 1):
                lines.append(f"  {index}. {wave['name']} [{wave['path']}] total={wave['total']} initial_delay={wave['delay']} wait_clear={wave['wait']}")
                for group in wave['groups']:
                    entries = ', '.join(f"{entry['scene']} x{entry['count']}" for entry in group['entries'])
                    lines.append(f"    {group['point']} start_delay={group['delay']}: {entries}; patrol={group['patrol']}")
        elif mode == 'rooms':
            lines.extend('  ' + wave['path'] for wave in waves)
    unique = {room['level']: room['waves'] for room in rooms}
    lines.append(f"Distinct level configs={len(unique)}; authored waves={sum(len(waves) for waves in unique.values())}; authored enemies={sum(wave['total'] for waves in unique.values() for wave in waves)}")
    lines.append('Shared level configs counted once in totals; mutually exclusive routes are not added into a playable run.')
    return '\n'.join(lines) + '\n'


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('waves', 'rooms', 'difficulty', 'hotspots'))
    parser.add_argument('--filter', default='', help='Substring of room scene, level or wave path')
    parser.add_argument('--pacing', action='append', type=Path, default=[], help='Observed campaign pacing JSON; repeatable')
    parser.add_argument('--output', type=Path, help='Optional output outside project tree; otherwise stdout')
    args = parser.parse_args()
    try:
        if args.output and args.output.resolve().is_relative_to(ROOT.resolve()):
            raise ValueError('Reports must be written outside the project tree')
        rooms = campaign_rooms() if args.mode != 'hotspots' else []
        rooms = [room for room in rooms if args.filter in room['scene'] or args.filter in room['level']
                 or any(args.filter in wave['path'] for wave in room['waves'])]
        if not rooms and args.mode != 'hotspots':
            raise ValueError('No matching authored room configurations')
        output = render(rooms, args.mode, args.pacing)
        if args.output:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(output, encoding='utf-8')
            print(args.output)
        else:
            print(output, end='')
        return 0
    except (OSError, ValueError, KeyError, IndexError) as error:
        parser.exit(1, f'campaign report failed: {error}\n')


if __name__ == '__main__':
    raise SystemExit(main())
