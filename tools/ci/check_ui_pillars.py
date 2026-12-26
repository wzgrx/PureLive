#!/usr/bin/env python3
"""Static 13-Pillar UI & interaction gate for PureLive (Python stdlib only)."""
from __future__ import annotations

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
PILLARS_DIR = ROOT / "packages/live_ui/lib/src/pillars"
APP_PILLARS_DIR = ROOT / "apps/pure_live/lib/shared/pillars"
LIVE_PLAY_DIR = ROOT / "apps/pure_live/lib/features/live_play"
LIVE_PLAY_BUTTONS_DIR = LIVE_PLAY_DIR / "buttons"
LIVE_PLAY_DANMAKU_DIR = LIVE_PLAY_DIR / "danmaku"
APP_ROOT_FILE = ROOT / "apps/pure_live/lib/app/app.dart"

MAX_PILLAR_LINES = 450

REQUIRED_PILLAR_FILES = (
    "live_spring_physics.dart",
    "live_motion_bar.dart",
    "live_fluid_sheet.dart",
    "live_sub_tray.dart",
    "live_island_host.dart",
    "live_frame_budget.dart",
    "live_viewport_safe.dart",
    "live_quick_slots.dart",
    "live_browse_density.dart",
)


def strip_comments(source: str) -> str:
    """Strips Dart line/block comments while preserving quoted string literals."""
    return re.sub(
        r"""("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|//[^\n]*|/\*.*?\*/""",
        lambda match: match.group(1) or " ",
        source,
        flags=re.S,
    )


def main() -> int:
    issues: list[str] = []

    if not PILLARS_DIR.is_dir():
        print(f"FAIL missing pillars directory: {PILLARS_DIR.relative_to(ROOT)}", file=sys.stderr)
        return 1

    # 1. Verify required core pillar modules exist.
    for filename in REQUIRED_PILLAR_FILES:
        if not (PILLARS_DIR / filename).is_file():
            issues.append(f"missing core pillar module: packages/live_ui/lib/src/pillars/{filename}")

    # 2. Enforce <= 450 lines on every file under pillars/ (live_ui + app shared pillars).
    pillar_files = sorted(PILLARS_DIR.glob("*.dart"))
    if APP_PILLARS_DIR.is_dir():
        pillar_files.extend(sorted(APP_PILLARS_DIR.glob("*.dart")))

    for path in pillar_files:
        line_count = len(path.read_text(encoding="utf-8").splitlines())
        if line_count > MAX_PILLAR_LINES:
            issues.append(
                f"{path.relative_to(ROOT)}: {line_count} lines exceeds limit <= {MAX_PILLAR_LINES}"
            )

    # 3. Forbid nested showModalBottomSheet and bare ScaffoldMessenger.showSnackBar
    #    in live_play/buttons, live_play/danmaku, and all pillar UI modules.
    strict_ui_dirs = (LIVE_PLAY_BUTTONS_DIR, LIVE_PLAY_DANMAKU_DIR, PILLARS_DIR, APP_PILLARS_DIR)
    checked_strict = 0
    for folder in strict_ui_dirs:
        if not folder.is_dir():
            continue
        for path in sorted(folder.rglob("*.dart")):
            checked_strict += 1
            rel = path.relative_to(ROOT)
            code = strip_comments(path.read_text(encoding="utf-8"))
            if re.search(r"\bshowModalBottomSheet\b", code):
                issues.append(f"{rel}: forbidden showModalBottomSheet (use showLiveFluidSheet / LiveSubTrayShell)")
            if re.search(r"ScaffoldMessenger\s*\.\s*(?:maybe)?[Oo]f\s*\([^)]*\)\s*\??\.\s*showSnackBar\b", code):
                issues.append(f"{rel}: forbidden bare ScaffoldMessenger.of(context).showSnackBar (use LiveIsland)")
            if re.search(r"\bshowSnackBar\b", code):
                issues.append(f"{rel}: forbidden showSnackBar (use LiveIsland.show / LiveIsland.showUndo)")

    # 4. Enforce LiveViewportSafe & kLiveTopBarSafeClearance contracts and root LiveIslandHost mount.
    viewport_file = PILLARS_DIR / "live_viewport_safe.dart"
    island_file = PILLARS_DIR / "live_island_host.dart"
    if viewport_file.is_file():
        vp_code = strip_comments(viewport_file.read_text(encoding="utf-8"))
        if "class LiveViewportSafe" not in vp_code:
            issues.append(f"{viewport_file.relative_to(ROOT)}: missing class LiveViewportSafe contract")
        if "kLiveTopBarSafeClearance" not in vp_code:
            issues.append(f"{viewport_file.relative_to(ROOT)}: missing kLiveTopBarSafeClearance constant")
    if island_file.is_file():
        island_code = strip_comments(island_file.read_text(encoding="utf-8"))
        if "kLiveTopBarSafeClearance" not in island_code:
            issues.append(f"{island_file.relative_to(ROOT)}: LiveIslandHost must reference kLiveTopBarSafeClearance")
        if "class LiveIslandHost" not in island_code:
            issues.append(f"{island_file.relative_to(ROOT)}: missing class LiveIslandHost")
    if APP_ROOT_FILE.is_file():
        app_code = strip_comments(APP_ROOT_FILE.read_text(encoding="utf-8"))
        if "LiveIslandHost" not in app_code:
            issues.append(f"{APP_ROOT_FILE.relative_to(ROOT)}: root app shell must mount LiveIslandHost")

    # 5. Forbid Matrix4.rotationY (3D flip) on live-room video layer and pillar modules.
    video_guard_dirs = (LIVE_PLAY_DIR, PILLARS_DIR, APP_PILLARS_DIR)
    checked_video = 0
    for folder in video_guard_dirs:
        if not folder.is_dir():
            continue
        for path in sorted(folder.rglob("*.dart")):
            checked_video += 1
            rel = path.relative_to(ROOT)
            code = strip_comments(path.read_text(encoding="utf-8"))
            if re.search(r"\bMatrix4\s*\.\s*rotationY\b|\.\.\s*rotateY\s*\(", code):
                issues.append(f"{rel}: forbidden Matrix4.rotationY / rotateY 3D flip on video/pillar UI")

    if issues:
        print("\n".join(issues), file=sys.stderr)
        return 1

    print(
        f"PASS PureLive 13-Pillar UI gate "
        f"({len(pillar_files)} pillar files <= {MAX_PILLAR_LINES} lines, "
        f"{checked_strict} strict UI files, {checked_video} video-safe files)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
