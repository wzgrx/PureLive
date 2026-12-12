"""Run tests for affected boards and the behavior cases in their suites.

Never writes the Studio delivery ledger. For a shared component affecting all
views, run flutter test from native/astra_ui instead.
"""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess

studio = Path(__file__).resolve().parent
ui = studio.parents[1] / "native/astra_ui"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("key", nargs="+", help="Exact board key from board-code.csv")
    parser.add_argument("--list", action="store_true", help="Show affected tests without invoking Flutter")
    args = parser.parse_args()
    cases = json.loads((studio / "component-checks.json").read_text("utf8"))["testFiles"]
    selected = sorted(set(args.key))
    missing = set(selected) - cases.keys()
    if missing:
        parser.error("Unknown or unregistered board: " + ", ".join(sorted(missing)))
    files = set()
    for key in selected:
        path = (studio.parents[1] / cases[key]).resolve()
        if not path.is_relative_to(ui / "test") or not path.is_file() or not path.name.endswith("_test.dart"):
            parser.error("Invalid test path for " + key)
        files.add(path.relative_to(ui).as_posix())
    print(f"{len(selected)} board(s) + behavior tests in {', '.join(sorted(files))}", flush=True)
    if args.list:
        return
    flutter = shutil.which("flutter")
    if not flutter:
        parser.error("Set up Flutter on PATH first")
    # Board names have a --profile suffix. Keep every other test, including new interactions.
    pattern = "^(?:(?!.*--).*|" + "|".join(map(re.escape, selected)) + ")$"
    command = [flutter, "--no-version-check", "test", "--no-pub", "--reporter", "expanded",
               "--name", pattern, *sorted(files)]
    run = subprocess.Popen(command, cwd=ui, stdout=subprocess.PIPE, text=True, encoding="utf8", errors="replace")
    pending = set(selected)
    for line in run.stdout:
        print(line, end="")
        match = re.match(r"^(?:\d+:)+\d+\s+\+\d+: (?:.*?_test\.dart: )?(.+)$", line.rstrip())
        if match:
            pending.discard(match[1])
    if run.wait():
        raise SystemExit(run.returncode)
    if pending:
        raise SystemExit("Missing test output for " + ", ".join(sorted(pending)))


if __name__ == "__main__":
    main()
