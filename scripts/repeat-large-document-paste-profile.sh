#!/usr/bin/env bash
set -Eeuo pipefail

workspace_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$workspace_root/scripts/workspace-paths.sh"
build_root="$(workspace_build_root "$workspace_root")"

if (($# < 1 || $# > 5)); then
  printf 'Usage: %s FIXTURE [PASTE_BYTES [RUNS [PROFILE_DIR [MODE]]]]\n' \
    "${0##*/}" >&2
  exit 2
fi

fixture="$1"
paste_bytes="${2:-1048576}"
run_count="${3:-30}"
profile_root="${4:-$build_root/large-document-measurements/clipboard-paste-repeat-$(date -u +%Y%m%dT%H%M%SZ)}"
paste_mode="${5:-append-eof}"
maximum_paste_bytes=$((1024 * 1024))

if [[ ! "$paste_bytes" =~ ^[1-9][0-9]*$ ]] ||
    ((${#paste_bytes} > ${#maximum_paste_bytes})) ||
    ((10#$paste_bytes > maximum_paste_bytes)); then
  printf 'error: paste payload must be between 1 byte and 1 MiB (%u bytes)\n' \
    "$maximum_paste_bytes" >&2
  exit 2
fi
if [[ ! "$run_count" =~ ^[1-9][0-9]{0,2}$ ]] ||
    ((10#$run_count > 100)); then
  printf 'error: run count must be between 1 and 100\n' >&2
  exit 2
fi
if [[ "$paste_mode" != replace-all && "$paste_mode" != append-eof ]]; then
  printf 'error: paste mode must be replace-all or append-eof\n' >&2
  exit 2
fi
if [[ "$fixture" != /* ]]; then fixture="$workspace_root/$fixture"; fi
if [[ "$profile_root" != /* ]]; then
  profile_root="$workspace_root/$profile_root"
fi
if [[ ! -r "$fixture" || ! -f "$fixture" ]]; then
  printf 'error: readable fixture required: %s\n' "$fixture" >&2
  exit 2
fi
if [[ -e "$profile_root" && ! -d "$profile_root" ]]; then
  printf 'error: profile output is not a directory: %s\n' "$profile_root" >&2
  exit 2
fi
if [[ -d "$profile_root" ]] &&
    [[ -n "$(find "$profile_root" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
  printf 'error: profile output must be new or empty: %s\n' "$profile_root" >&2
  exit 2
fi
mkdir -p -- "$profile_root"

editor_profile="$workspace_root/plainroot-editor/scripts/profile-large-document-paste.sh"
for ((run = 1; run <= 10#$run_count; ++run)); do
  label="$(printf '%02d' "$run")"
  run_dir="$profile_root/run-$label"
  runner_log="$profile_root/run-$label.runner.log"
  state_home="$profile_root/run-$label.session-state"
  mkdir -p -- "$state_home"
  printf 'Starting clipboard paste run %s/%s\n' "$label" "$run_count"
  if ! PLAINROOT_DEBUG_SKIP_WALLPAPERD=1 XDG_STATE_HOME="$state_home" \
      "$DESKTOP_ROOT/scripts/debug-session.sh" -- \
      "$editor_profile" "$fixture" "$paste_bytes" "$run_dir" \
      "$paste_mode" >"$runner_log" 2>&1; then
    printf 'error: run %s failed; see %s\n' "$label" "$runner_log" >&2
    tail -n 60 "$runner_log" >&2
    exit 1
  fi
  if [[ ! -f "$run_dir/summary.txt" ]] ||
      ! grep -Fxq 'result=exact-clipboard-paste' "$run_dir/summary.txt" ||
      ! grep -Fxq 'saved_document_matches_expected=1' "$run_dir/summary.txt" ||
      ! grep -Fxq 'clipboard_readback_matches_payload=1' "$run_dir/summary.txt"; then
    printf 'error: run %s did not pass exact-byte checks; see %s\n' \
      "$label" "$runner_log" >&2
    exit 1
  fi
  rm -f -- "$run_dir/working-document.txt"
  awk -F= -v n="$label" '
    /^paste_input_to_viewport_sync_ms=/ { latency=substr($0,index($0,"=")+1) }
    /^additional_sampled_private_peak_kib=/ { memory=substr($0,index($0,"=")+1) }
    END { printf "PASS run %s latency_ms=%s additional_private_kib=%s\n", n, latency, memory }
  ' "$run_dir/summary.txt"
done

python3 - "$profile_root" "$run_count" "$paste_bytes" "$paste_mode" <<'PY'
from pathlib import Path
import math
import statistics
import sys

root = Path(sys.argv[1])
count = int(sys.argv[2])
payload_bytes = int(sys.argv[3])
mode = sys.argv[4]
rows = []
for index in range(1, count + 1):
    summary = root / f"run-{index:02d}" / "summary.txt"
    values = dict(line.split("=", 1) for line in summary.read_text().splitlines()
                 if "=" in line)
    assert values.get("result") == "exact-clipboard-paste"
    assert int(values["payload_bytes"]) == payload_bytes
    assert values.get("saved_document_matches_expected") == "1"
    assert values.get("clipboard_readback_matches_payload") == "1"
    rows.append(values)

def nearest_rank(items, quantile):
    ordered = sorted(items)
    return ordered[math.ceil(quantile * len(ordered)) - 1]

latency = [float(row["paste_input_to_viewport_sync_ms"]) for row in rows]
memory = [int(row["additional_sampled_private_peak_kib"]) for row in rows]
with (root / "aggregate.tsv").open("w") as output:
    output.write("run\tlatency_ms\tadditional_private_peak_kib\n")
    for index, row in enumerate(rows, 1):
        output.write(f"{index:02d}\t{row['paste_input_to_viewport_sync_ms']}\t"
                     f"{row['additional_sampled_private_peak_kib']}\n")
with (root / "aggregate.txt").open("w") as output:
    output.write(f"runs={count}\nmode={mode}\npayload_bytes={payload_bytes}\n")
    output.write("all_clipboard_readbacks_exact=1\nall_saved_documents_exact=1\n")
    for name, samples in (("paste_to_viewport_sync_ms", latency),
                          ("additional_sampled_private_peak_kib", memory)):
        output.write(f"{name}_median={statistics.median(samples)}\n")
        output.write(f"{name}_p95_nearest_rank={nearest_rank(samples, .95)}\n")
        output.write(f"{name}_p99_nearest_rank={nearest_rank(samples, .99)}\n")
        output.write(f"{name}_min={min(samples)}\n{name}_max={max(samples)}\n")
    output.write("percentiles=nearest-rank\n")
print((root / "aggregate.txt").read_text(), end="")
PY
