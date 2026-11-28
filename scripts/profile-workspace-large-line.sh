#!/usr/bin/env bash
set -Eeuo pipefail

profile=$1
runs=$2
size_mib=$3
profile_dir=$4
profile_option=${5:-}
workspace_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$workspace_root/scripts/workspace-paths.sh"
source_bidi_during_index=0
pointer_drag=0
profile_settings=()

case "$profile" in
  unicode)
    profile_name=line-unicode
    profile_settings+=(PLAINROOT_LINE_WINDOW_PROFILE_WAIT_FOR_INDEX=1)
    ;;
  pointer)
    pointer_drag=$profile_option
    if [[ "$pointer_drag" != 0 && "$pointer_drag" != 1 ]]; then
      printf 'error: pointer_drag must be 0 or 1\n' >&2
      exit 2
    fi
    profile_name=line-compositor-pointer
    [[ "$pointer_drag" == 0 ]] || profile_name+=-drag
    profile_settings+=(
      PLAINROOT_LINE_WINDOW_PROFILE_WAIT_FOR_INDEX=1
      PLAINROOT_LINE_WINDOW_PROFILE_SEEK=1
      PLAINROOT_LINE_WINDOW_PROFILE_SEEK_INPUT=compositor
      PLAINROOT_LINE_WINDOW_PROFILE_SEEK_CARET_INPUT=compositor
      "PLAINROOT_LINE_WINDOW_PROFILE_POINTER_DRAG=$pointer_drag"
      "PLAINROOT_EDITOR_PROFILE_LAUNCHER=$workspace_root/plainroot-editor/scripts/profile-large-document-compositor-pointer-driver.sh"
    )
    ;;
  early-index)
    case "$profile_option" in
      false) ;;
      true) source_bidi_during_index=1 ;;
      *) printf 'error: source_bidi_during_index must be true or false\n' >&2; exit 2 ;;
    esac
    profile_name=line-early-index
    profile_settings+=(
      PLAINROOT_LINE_WINDOW_REQUIRE_EARLY_INDEX=1
      "PLAINROOT_LINE_WINDOW_PROFILE_SOURCE_BIDI_DURING_INDEX=$source_bidi_during_index"
    )
    ;;
  *) printf 'error: unknown long-line profile: %s\n' "$profile" >&2; exit 2 ;;
esac

require_source_bidi=1
if [[ "$profile" == early-index ]]; then
  require_source_bidi=$source_bidi_during_index
fi
if [[ -z "$profile_dir" ]]; then
  profile_dir="build/large-document-measurements/$profile_name-$(date -u +%Y%m%dT%H%M%SZ)"
fi
[[ "$profile_dir" == /* ]] || profile_dir="$PWD/$profile_dir"
state_home="$profile_dir/debug-session-state"
session_dir="$state_home/plainroot/desktop/debug-session"
consumer_log="$profile_dir/debug-consumer.log"
mkdir -p -- "$state_home"

profile_status=0
env "PLAINROOT_LINE_WINDOW_PROFILE_DIR=$profile_dir" \
  "PLAINROOT_LINE_WINDOW_PROFILE_RUNS=$runs" \
  "PLAINROOT_LINE_WINDOW_PROFILE_MIB=$size_mib" \
  "PLAINROOT_LINE_WINDOW_PROFILE_REQUIRE_SOURCE_BIDI=$require_source_bidi" \
  PLAINROOT_LINE_WINDOW_PROFILE_MIXED_SCRIPT=1 \
  PLAINROOT_LINE_WINDOW_PROFILE_UNICODE_STRESS=1 \
  PLAINROOT_LINE_WINDOW_PROFILE_REQUIRE_PRESENTATIONS=1 \
  PLAINROOT_LINE_WINDOW_PROFILE_MEMORY_BASELINE=1 \
  PLAINROOT_DEBUG_EXIT_SESSION_ON_APP_EXIT=1 \
  "XDG_STATE_HOME=$state_home" "${profile_settings[@]}" \
  "$DESKTOP_ROOT/scripts/debug-session.sh" -- \
  "$workspace_root/plainroot-editor/scripts/profile-large-line-windows.sh" || profile_status=$?

for log_name in consumer.log session.log hyprland.log wallpaperd.log; do
  if [[ -f "$session_dir/$log_name" ]]; then
    cp -- "$session_dir/$log_name" "$profile_dir/debug-$log_name"
  fi
done

profile_failed() {
  printf 'error: %s profile did not pass (status %s); inspect %s\n' \
    "$profile_name" "$profile_status" "$profile_dir" >&2
  exit 1
}

((profile_status == 0)) && [[ -f "$consumer_log" ]] &&
  grep -Fq "profile=large-line-window runs=$runs " "$consumer_log" || profile_failed

case "$profile" in
  unicode)
    grep -Fq 'mixed_script=1 unicode_stress=1' "$consumer_log" &&
      grep -Fq 'boundary_splits_combining_cluster=1' "$profile_dir/fixture-profile.txt" ||
      profile_failed
    ;;
  pointer)
    grep -Fq 'slider_seek_input=compositor' "$consumer_log" &&
      grep -Fq 'text_area_pointer_input=compositor' "$consumer_log" &&
      grep -Fq "compositor_slider_seek_to_presented_ms samples=$runs " "$consumer_log" &&
      grep -Fq "compositor_pointer_action_to_presented_ms samples=$runs " "$consumer_log" ||
      profile_failed
    if [[ "$pointer_drag" == 1 ]]; then
      grep -Fq 'pointer_drag=1' "$consumer_log" &&
        grep -Fq "compositor_pointer_drag_to_presented_ms samples=$runs " "$consumer_log" ||
        profile_failed
    fi
    ;;
  early-index)
    grep -Fq "first_window_requests_during_indexing=$runs/$runs" "$consumer_log" &&
      grep -Fq 'boundary_splits_combining_cluster=1' "$profile_dir/fixture-profile.txt" ||
      profile_failed
    if [[ "$source_bidi_during_index" == 1 ]]; then
      for ((run = 1; run <= runs; run++)); do
        run_log="$profile_dir/runs/run-$run.log"
        if ! rg -q 'step=input-during-bidi success=1 .*index_complete=0 .*source_bidi_pending=1' "$run_log"; then
          printf 'error: source-bidi refinement did not overlap line indexing in run %s; inspect %s\n' \
            "$run" "$run_log" >&2
          exit 1
        fi
      done
    fi
    ;;
esac
