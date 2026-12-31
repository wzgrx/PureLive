#!/usr/bin/env bash
# Unified PureLive Quality Gate (root entrypoint).
# Auto-discovers Flutter 3.50.4 / Dart 3.14.4 from toolchain.env and local SDK paths.
#
# Usage:
#   bash scripts/gate.sh              Check changed workspace members + repo checks
#   bash scripts/gate.sh --all        Run full workspace checks & all unit/widget tests
#   bash scripts/gate.sh --quick      Repo hygiene, deps, fixtures, UI structure, format & analyze (no tests)
#   bash scripts/gate.sh --member <p> Run checks + tests for a single workspace member (e.g. packages/live_core)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

MODE="changed"
TARGET_MEMBER=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --all) MODE="all"; shift ;;
    --quick) MODE="quick"; shift ;;
    --member)
      MODE="member"
      TARGET_MEMBER="${2:-}"
      [[ -n "$TARGET_MEMBER" ]] || { echo "gate: --member requires a workspace path" >&2; exit 64; }
      shift 2
      ;;
    -h|--help)
      sed -n '2,10p' "$0"
      exit 0
      ;;
    *)
      echo "usage: bash scripts/gate.sh [--all|--quick|--member <path>]" >&2
      exit 64
      ;;
  esac
done

# 1. Auto-locate pinned Flutter / Dart toolchain (default 3.50.4 / 3.14.4 from toolchain.env)
PINNED_FLUTTER="$(sed -n 's/^FLUTTER_VERSION=//p' "$ROOT/toolchain.env" 2>/dev/null | tr -d '\r')"
PINNED_FLUTTER="${PINNED_FLUTTER:-3.50.4}"

if [[ -f "$HOME/tools/dev-env.sh" ]]; then
  # shellcheck disable=SC1090
  source "$HOME/tools/dev-env.sh" >/dev/null 2>&1 || true
fi

# Prefer the unified local Flutter SDK version matching toolchain.env.
for candidate in \
  "${PURELIVE_FLUTTER_ROOT:-}/bin" \
  "$HOME/tools/flutter-sdk/current/bin" \
  "$HOME/tools/flutter-sdk/${PINNED_FLUTTER}/bin" \
  "${FLUTTER_ROOT:-}/bin" \
  "$HOME/flutter/bin"; do
  if [[ -n "$candidate" && -x "$candidate/flutter" && -x "$candidate/dart" ]]; then
    export FLUTTER_ROOT="$(cd "$candidate/.." && pwd)"
    export PATH="$candidate:$PATH"
    break
  fi
done

if ! command -v dart >/dev/null 2>&1; then
  echo "gate: dart not found on PATH (expected Flutter $PINNED_FLUTTER)" >&2
  exit 1
fi

echo "gate: flutter=$(command -v flutter 2>/dev/null || echo missing) dart=$(dart --version 2>&1)"

# 2. Read workspace members from root pubspec.yaml
MEMBERS=()
while IFS= read -r m; do
  [[ -n "$m" ]] && MEMBERS+=("$m")
done < <(
  awk '/^workspace:/{on=1; next} on && /^[^ #]/{exit} on && /^[[:space:]]+-[[:space:]]/{sub(/^[[:space:]]+-[[:space:]]+/, ""); sub(/\/$/, ""); print}' pubspec.yaml
)

SELECTED=()
case "$MODE" in
  all|quick)
    SELECTED=("${MEMBERS[@]}")
    ;;
  member)
    TARGET_MEMBER="${TARGET_MEMBER%/}"
    SELECTED=("$TARGET_MEMBER")
    ;;
  changed)
    BASE="HEAD"
    git rev-parse -q --verify origin/master >/dev/null 2>&1 && BASE="$(git merge-base HEAD origin/master)"
    CHANGED="$( { git diff --name-only "$BASE"; git ls-files --others --exclude-standard; } | sort -u )"
    if grep -qxE 'pubspec\.(yaml|lock)|toolchain\.env|scripts/gate\.sh|tools/gate/check_deps\.py' <<<"$CHANGED"; then
      SELECTED=("${MEMBERS[@]}")
    else
      for m in "${MEMBERS[@]}"; do
        grep -q "^$m/" <<<"$CHANGED" && SELECTED+=("$m")
      done
    fi
    ;;
esac

LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT
FAILURES=()

step() {
  local name="$1"; shift
  if "$@" >"$LOG" 2>&1; then
    echo "gate: ok   $name"
  else
    echo "gate: FAIL $name" >&2
    tail -n 100 "$LOG" >&2
    FAILURES+=("$name")
  fi
}

in_dir() {
  local dir="$1"; shift
  (cd "$dir" && "$@")
}

is_flutter_pkg() {
  grep -qE '^[[:space:]]+sdk:[[:space:]]*flutter' "$1/pubspec.yaml" 2>/dev/null
}

# 3. Repository-wide structural & hygiene gates (always fast)
step "repo hygiene" python3 tools/ci/check_repo_hygiene.py --strict-size
step "issue & pr governance" python3 tools/ci/check_pr_governance.py --check-templates
step "dependency direction" python3 tools/gate/check_deps.py
step "fixture privacy" python3 tools/gate/check_fixtures.py
step "ui structure" python3 tools/gate/check_ui_structure.py
if [[ -f tools/ci/check_ui_pillars.py ]]; then
  step "ui pillars" python3 tools/ci/check_ui_pillars.py
fi

# 4. Format, analyze & tests per selected workspace member
if [[ ${#SELECTED[@]} -gt 0 ]]; then
  # Ensure package_config.json is fresh without mutating pubspec.lock
  if [[ ! -f .dart_tool/package_config.json || pubspec.lock -nt .dart_tool/package_config.json ]]; then
    if command -v flutter >/dev/null 2>&1; then
      step "pub get" flutter pub get --enforce-lockfile
    else
      step "pub get" dart pub get --enforce-lockfile
    fi
  fi

  for m in "${SELECTED[@]}"; do
    [[ -d "$m" ]] || { echo "gate: unknown workspace member: $m" >&2; FAILURES+=("$m"); continue; }
    step "format $m" dart format --output=none --set-exit-if-changed "$m"
    if is_flutter_pkg "$m"; then
      step "analyze $m" in_dir "$m" flutter analyze --no-pub
    else
      step "analyze $m" in_dir "$m" dart analyze --fatal-infos
    fi
  done

  if [[ "$MODE" != "quick" ]]; then
    if [[ " ${SELECTED[*]} " == *" apps/pure_live "* && -f tools/ffmpeg_kit/fetch.sh ]]; then
      step "ffmpeg bundles (linux)" bash tools/ffmpeg_kit/fetch.sh linux
    fi
    for m in "${SELECTED[@]}"; do
      [[ -d "$m/test" ]] || continue
      if is_flutter_pkg "$m"; then
        step "test $m" in_dir "$m" flutter test
      else
        step "test $m" in_dir "$m" dart test
      fi
    done
  fi
fi

if [[ ${#FAILURES[@]} -gt 0 ]]; then
  echo "gate: FAILED (${#FAILURES[@]} steps): ${FAILURES[*]}" >&2
  exit 1
fi

echo "gate: passed"
