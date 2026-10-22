"""Run actual chapter flow and fresh-party 60-second live AI observations."""
from pathlib import Path
import argparse
import json
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
GODOT = r"D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default=GODOT)
    parser.add_argument("--timeout", type=float, default=240)
    parser.add_argument("--seconds", type=float, default=60)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--flow-only", action="store_true")
    group.add_argument("--live-only", action="store_true")
    parser.add_argument("--room", help="Limit live observation to one room ID")
    args = parser.parse_args()
    if args.seconds <= 0:
        parser.error("--seconds must be positive")
    startup = subprocess.STARTUPINFO() if sys.platform == "win32" else None
    if startup:
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
    command = [args.godot, "--headless", "--path", str(ROOT), "--script", "res://_tools/tests/chapter3/test_chapter3_flow.gd"]
    if args.room:
        if args.flow_only:
            parser.error("--room is a live observation option")
        command += ["--", "live-only", "room=" + args.room]
    elif args.flow_only or args.live_only:
        command += ["--", "flow-only" if args.flow_only else "live-only"]
    if "--" not in command:
        command.append("--")
    command.append("seconds=" + str(args.seconds))
    try:
        result = subprocess.run(command, startupinfo=startup, capture_output=True,
                                encoding="utf-8", errors="replace", timeout=args.timeout)
        output = result.stdout + result.stderr
        failed = result.returncode != 0 or "ERROR:" in output or "CHAPTER3_TEST_DONE:" not in output
    except subprocess.TimeoutExpired as error:
        def decoded(value):
            return value.decode("utf-8", errors="replace") if isinstance(value, bytes) else (value or "")
        output = decoded(error.stdout) + decoded(error.stderr) + "\nCHAPTER3_TEST_TIMEOUT\n"
        failed = True
    mode = "live_" + args.room if args.room else "flow" if args.flow_only else "live" if args.live_only else "full"
    log = ROOT / ".godot" / ("chapter3_%s_test.log" % mode)
    log.parent.mkdir(exist_ok=True)
    log.write_text(output, encoding="utf-8")
    results = [json.loads(line.split(": ", 1)[1]) for line in output.splitlines() if line.startswith("CHAPTER3_LIVE_RESULT: ")]
    if results:
        result_name = "chapter3_live_%s_results.json" % args.room if args.room else "chapter3_live_results.json"
        (ROOT / ".godot" / result_name).write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")
    for line in output.splitlines():
        if "CHAPTER3_" in line or "ERROR:" in line or " at:" in line:
            print(line)
    print("Full engine output:", log)
    return int(failed)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    raise SystemExit(main())
