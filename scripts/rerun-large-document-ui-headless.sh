#!/usr/bin/env bash
set -Eeuo pipefail

WORKSPACE_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$WORKSPACE_ROOT/scripts/workspace-paths.sh"
CONSUMERS_BUILD_ROOT="$(workspace_build_root "$WORKSPACE_ROOT")"
DESKTOP_ROOT="${PLAINROOT_DESKTOP_ROOT:-$WORKSPACE_ROOT/../plainroot-desktop}"
[[ "$DESKTOP_ROOT" == /* ]] || DESKTOP_ROOT="$WORKSPACE_ROOT/$DESKTOP_ROOT"
DESKTOP_ROOT="$(realpath -m -- "$DESKTOP_ROOT")"
LARGE_MIB=256
DENSE_MIB=16
RUNS=30
OPEN_MODE=deferred

if (($# == 1)) && [[ "$1" == --help || "$1" == -h ]]; then
  cat <<EOF
Usage: ${0##*/} [OUTPUT_DIR [RUNS [OPEN_MODE [LARGE_MIB [DENSE_MIB]]]]]

Preflight isolated headless Hyprland, then profile first-view startup for
ordinary, dense, single-line, and oversized-line document workloads.
Defaults: RUNS=30, OPEN_MODE=deferred, LARGE_MIB=256, DENSE_MIB=16.
Artifacts default to \$HOME/plainroot-debug-data/large-document-headless/.
EOF
  exit 0
fi

if (($# > 5)); then
  printf 'Usage: %s [OUTPUT_DIR [RUNS [OPEN_MODE [LARGE_MIB [DENSE_MIB]]]]]\n' \
    "${0##*/}" >&2
  exit 2
fi

OUTPUT_ARG=${1:-}
RUNS=${2:-$RUNS}
OPEN_MODE=${3:-$OPEN_MODE}
LARGE_MIB=${4:-$LARGE_MIB}
DENSE_MIB=${5:-$DENSE_MIB}

if [[ ! "$RUNS" =~ ^[1-9][0-9]*$ ]] || ((RUNS > 100)); then
  printf 'error: RUNS must be an integer from 1 to 100\n' >&2
  exit 2
fi
if [[ "$OPEN_MODE" != immediate && "$OPEN_MODE" != deferred ]]; then
  printf 'error: OPEN_MODE must be immediate or deferred\n' >&2
  exit 2
fi
for size in "$LARGE_MIB" "$DENSE_MIB"; do
  if [[ ! "$size" =~ ^[1-9][0-9]*$ ]] || ((size > 4096)); then
    printf 'error: workload sizes must be integers from 1 to 4096 MiB\n' >&2
    exit 2
  fi
done

if [[ -z "$OUTPUT_ARG" ]]; then
  output_parent="$HOME/plainroot-debug-data/large-document-headless"
  mkdir -p -- "$output_parent"
  OUTPUT_DIR="$(mktemp -d "$output_parent/rerun-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")"
else
  OUTPUT_DIR="$OUTPUT_ARG"
  if [[ "$OUTPUT_DIR" != /* ]]; then
    OUTPUT_DIR="$WORKSPACE_ROOT/$OUTPUT_DIR"
  fi
  if [[ -e "$OUTPUT_DIR" ]] &&
      [[ ! -d "$OUTPUT_DIR" || -n "$(find "$OUTPUT_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    printf 'error: output directory must be new or empty: %s\n' "$OUTPUT_DIR" >&2
    exit 2
  fi
  mkdir -p -- "$OUTPUT_DIR"
fi

if ! command -v fincore >/dev/null 2>&1; then
  printf 'error: fincore is required by the first-view profile\n' >&2
  printf 'status=preflight-failed\nreason=fincore-not-found\n' > "$OUTPUT_DIR/status.txt"
  exit 1
fi

cat > "$OUTPUT_DIR/plan.txt" <<EOF
profile=large-document-first-view
backend=isolated-headless-hyprland
runs_per_fixture=$RUNS
open_mode=$OPEN_MODE
large_fixture_mib=$LARGE_MIB
dense_fixture_mib=$DENSE_MIB
cache_mode=${PLAINROOT_FIRST_VIEW_CACHE_MODE:-warm}
monitor_count=${PLAINROOT_HEADLESS_MONITOR_COUNT:-1}
monitor_mode=${PLAINROOT_HEADLESS_MONITOR_MODE:-1920x1080@60}
EOF

printf 'Rerun artifacts: %s\n' "$OUTPUT_DIR"
printf 'Checking headless compositor availability before generating fixtures.\n'
set +e
"$DESKTOP_ROOT/scripts/run-staged.sh" \
  "$DESKTOP_ROOT/scripts/headless-session.sh" -- /usr/bin/true \
  2>&1 | tee "$OUTPUT_DIR/headless-preflight.log"
pipeline_status=("${PIPESTATUS[@]}")
set -e
preflight_status=${pipeline_status[0]}
if ((preflight_status != 0)); then
  if grep -F -q 'The crash report shows that this Hyprland/Aquamarine build' \
      "$OUTPUT_DIR/headless-preflight.log"; then
    preflight_result=headless-backend-unavailable
    printf '\nHeadless backend is unavailable; no large fixtures were generated.\n'
  else
    preflight_result=preflight-failed
    printf '\nHeadless preflight failed; no large fixtures were generated.\n'
  fi
  printf 'status=%s\nexit_code=%s\n' \
    "$preflight_result" "$preflight_status" > "$OUTPUT_DIR/status.txt"
  printf 'Diagnostic log: %s/headless-preflight.log\n' "$OUTPUT_DIR"
  exit "$preflight_status"
fi

if [[ ! -x "$CONSUMERS_BUILD_ROOT/plainroot-editor/plainroot-editor" ]]; then
  printf 'error: workspace editor was not produced by the staged build: %s\n' \
    "$CONSUMERS_BUILD_ROOT/plainroot-editor/plainroot-editor" >&2
  printf 'status=preflight-passed-editor-missing\nexit_code=1\n' \
    > "$OUTPUT_DIR/status.txt"
  exit 1
fi

required_mib=$((3 * LARGE_MIB + DENSE_MIB + 64))
available_bytes="$(df --output=avail -B1 -- "$OUTPUT_DIR" | tail -n 1 | tr -d '[:space:]')"
if [[ ! "$available_bytes" =~ ^[0-9]+$ ]] ||
    ((available_bytes < required_mib * 1024 * 1024)); then
  printf 'error: not enough free space under %s (need about %s MiB)\n' \
    "$OUTPUT_DIR" "$required_mib" >&2
  printf 'status=preflight-passed-insufficient-space\nrequired_mib=%s\n' \
    "$required_mib" > "$OUTPUT_DIR/status.txt"
  exit 1
fi

FIXTURE_DIR="$OUTPUT_DIR/fixtures"
python3 "$WORKSPACE_ROOT/plainroot-editor/scripts/generate-large-document-workloads.py" \
  --output-dir "$FIXTURE_DIR" --large-mib "$LARGE_MIB" --dense-mib "$DENSE_MIB"

fixtures=(
  "$FIXTURE_DIR/ordinary-many-lines.txt"
  "$FIXTURE_DIR/dense-short-lines.txt"
  "$FIXTURE_DIR/oversized-single-line.txt"
  "$FIXTURE_DIR/oversized-many-lines.txt"
)

printf 'Running %s fixtures with %s runs each.\n' "${#fixtures[@]}" "$RUNS"
set +e
PLAINROOT_REBUILD=0 PLAINROOT_STAGE=0 \
  "$DESKTOP_ROOT/scripts/run-staged.sh" \
  "$DESKTOP_ROOT/scripts/headless-session.sh" \
  --monitors "${PLAINROOT_HEADLESS_MONITOR_COUNT:-1}" \
  --mode "${PLAINROOT_HEADLESS_MONITOR_MODE:-1920x1080@60}" \
  -- "$WORKSPACE_ROOT/scripts/headless-large-document-first-view-suite.sh" \
  "$OUTPUT_DIR" "$RUNS" "$OPEN_MODE" "${fixtures[@]}" \
  2>&1 | tee "$OUTPUT_DIR/headless-suite.log"
pipeline_status=("${PIPESTATUS[@]}")
set -e
suite_status=${pipeline_status[0]}
if ((suite_status == 0)); then
  printf 'status=complete\nexit_code=0\n' > "$OUTPUT_DIR/status.txt"
else
  printf 'status=failed\nexit_code=%s\n' "$suite_status" > "$OUTPUT_DIR/status.txt"
fi

printf '\nHeadless rerun status: %s\n' "$OUTPUT_DIR/status.txt"
printf 'Session and profile logs: %s\n' "$OUTPUT_DIR"
exit "$suite_status"
