"""Bounded, evidence-based Godot validation. Use --list before selecting a suite."""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
GODOT = r'D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'


@dataclass(frozen=True)
class Case:
    name: str
    script: str
    timeout: float = 180
    marker: str = ''
    render: bool = False
    engine_args: tuple[str, ...] = ()
    user_args: tuple[str, ...] = ()


ERRORS = re.compile(r'SCRIPT ERROR|\bERROR:|(?:^|\s)\w*_FAIL(?=[:\s])|Invalid call|Nonexistent function', re.I)
COUNTS = re.compile(r'checks\s*(?:[=:]\s*|\s+)(\d+).*?failures\s*[=:]\s*(\d+)', re.I)
LEGACY_COUNTS = re.compile(r'(\d+)\s+checks\s*,\s*(\d+)\s+failures', re.I)


def assess(output, code, marker=''):
    """Require an explicit completion marker or assertion summary, never exit 0 alone."""
    counts = COUNTS.findall(output) + LEGACY_COUNTS.findall(output)
    evidence = marker in output if marker else bool(counts) and any(int(c) > 0 for c, _ in counts)
    return code == 0 and evidence and not ERRORS.search(output) and all(int(f) == 0 for _, f in counts)


def decoded(value):
    return value.decode('utf-8', errors='replace') if isinstance(value, bytes) else value or ''


def run_case(case, godot, output_dir, timeout=None):
    command = [str(godot), '--path', str(ROOT)]
    command += ['--rendering-method', 'gl_compatibility'] if case.render else ['--headless']
    command += ['--script', 'res://_tools/' + case.script, *case.engine_args]
    if case.user_args:
        command += ['--', *case.user_args]
    startup = subprocess.STARTUPINFO() if sys.platform == 'win32' else None
    if startup:
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
    try:
        result = subprocess.run(command, cwd=ROOT, capture_output=True, encoding='utf-8',
                                errors='replace', timeout=timeout or case.timeout, startupinfo=startup)
        output = decoded(result.stdout) + decoded(result.stderr)
        passed = assess(output, result.returncode, case.marker)
    except subprocess.TimeoutExpired as error:
        output = decoded(error.stdout) + decoded(error.stderr) + '\nVALIDATION_TIMEOUT\n'
        passed = False
    except OSError as error:
        output = 'VALIDATION_LAUNCH_ERROR: ' + str(error)
        passed = False
    output_dir.mkdir(parents=True, exist_ok=True)
    (output_dir / (case.name + '.log')).write_text(output, encoding='utf-8')
    print(('PASS ' if passed else 'FAIL ') + case.name)
    if not passed:
        print(output[-4000:])
    return passed


def main(argv=None):
    from validation_suites import SUITES
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('suite', nargs='?', choices=sorted(SUITES))
    parser.add_argument('filters', nargs='*', help='Case name substrings (OR)')
    parser.add_argument('--list', action='store_true')
    parser.add_argument('--godot', default=GODOT)
    parser.add_argument('--timeout', type=float, help='Override per-process wall timeout')
    parser.add_argument('--output-dir', type=Path, default=ROOT.parent / '_artifacts' / 'validation')
    options = parser.parse_args(argv)
    if options.timeout is not None and options.timeout <= 0:
        parser.error('--timeout must be positive')
    if not options.suite:
        if options.list:
            print('\n'.join(f'{name}: {len(cases)} cases' for name, cases in SUITES.items()))
            return 0
        parser.error('select a suite, or use --list')
    selected = [c for c in SUITES[options.suite] if not options.filters or
                any(f.lower() in c.name.lower() for f in options.filters)]
    if not selected:
        print('VALIDATION_FAIL: filters select no cases')
        return 2
    if options.list:
        for case in selected:
            print(f'{case.name}: {case.script} timeout={case.timeout:g}s render={case.render}')
        return 0
    failed = 0
    for case in selected:
        if not (ROOT / '_tools' / case.script).is_file():
            print('FAIL missing script: ' + case.script)
            failed += 1
            continue
        failed += not run_case(case, options.godot, options.output_dir, options.timeout)
    print(f'VALIDATION_SUMMARY planned={len(selected)} failed={failed}')
    return int(failed != 0)


if __name__ == '__main__':
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    raise SystemExit(main())
