#!/usr/bin/env bash
set -Eeuo pipefail

WORKSPACE_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
EDITOR_ROOT="$WORKSPACE_ROOT/plainroot-editor"
PROFILE_SCRIPT="$EDITOR_ROOT/scripts/profile-large-document-first-view.sh"

if (($# < 4)); then
  printf 'Usage: %s OUTPUT_DIR RUNS OPEN_MODE FIXTURE...\n' "${0##*/}" >&2
  exit 2
fi

OUTPUT_DIR=$1
RUNS=$2
OPEN_MODE=$3
shift 3

if [[ ! "$RUNS" =~ ^[1-9][0-9]*$ ]] || ((RUNS > 100)); then
  printf 'error: RUNS must be an integer from 1 to 100\n' >&2
  exit 2
fi
if [[ "$OPEN_MODE" != immediate && "$OPEN_MODE" != deferred ]]; then
  printf 'error: OPEN_MODE must be immediate or deferred\n' >&2
  exit 2
fi
if [[ -z "${PLAINROOT_STAGED_PREFIX:-}" || ! -d "$PLAINROOT_STAGED_PREFIX" ]]; then
  printf 'error: staged libraries are not active; run through the desktop rerun script\n' >&2
  exit 1
fi
if [[ ! -x "$PROFILE_SCRIPT" ]]; then
  printf 'error: first-view profile script is missing: %s\n' "$PROFILE_SCRIPT" >&2
  exit 1
fi

mkdir -p -- "$OUTPUT_DIR/profiles" "$OUTPUT_DIR/logs"
RESULTS="$OUTPUT_DIR/results.tsv"
printf 'fixture\tbytes\tstatus\texit_code\tprofile_dir\tlog\n' > "$RESULTS"
overall_status=0

for fixture in "$@"; do
  if [[ ! -f "$fixture" || ! -r "$fixture" || ! -w "$fixture" ]]; then
    printf 'error: fixture must be a readable and writable regular file: %s\n' \
      "$fixture" >&2
    exit 2
  fi

  name="${fixture##*/}"
  name="${name%.txt}"
  profile_dir="$OUTPUT_DIR/profiles/$name"
  log="$OUTPUT_DIR/logs/$name.log"
  fixture_bytes="$(stat -c '%s' -- "$fixture")"

  printf '\n==> Headless first-view profile: %s (%s bytes, %s runs, %s open)\n' \
    "$name" "$fixture_bytes" "$RUNS" "$OPEN_MODE"
  set +e
  PLAINROOT_FIRST_VIEW_OPEN_MODE="$OPEN_MODE" \
    "$PROFILE_SCRIPT" "$fixture" "$RUNS" "$profile_dir" 2>&1 | tee "$log"
  pipeline_status=("${PIPESTATUS[@]}")
  set -e
  case_status=${pipeline_status[0]}

  if ((case_status == 0)); then
    case_result=passed
  else
    case_result=failed
    overall_status=1
    printf 'error: profile failed for %s (exit %s); see %s\n' \
      "$name" "$case_status" "$log" >&2
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$name" "$fixture_bytes" "$case_result" "$case_status" \
    "$profile_dir" "$log" >> "$RESULTS"
done

printf '\nHeadless first-view results: %s\n' "$RESULTS"
exit "$overall_status"
