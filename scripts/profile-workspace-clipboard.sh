#!/usr/bin/env bash
set -Eeuo pipefail

workspace_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$workspace_root/scripts/workspace-paths.sh"
build_root="$(workspace_build_root "$workspace_root")"

copy_profile() {
  mode=$1
  fixture=$2
  profile_dir=$3

  expected_result=exact-match
  if [[ "$mode" == cut-failure ]]; then
    expected_result=cut-failure-preserved
  fi
  if [[ -z "$profile_dir" ]]; then
    profile_dir="$build_root/large-document-measurements/clipboard-$mode-$(date -u +%Y%m%dT%H%M%SZ)"
  fi
  XDG_STATE_HOME="$build_root/large-document-measurements/clipboard-debug-session-state" \
    "$DESKTOP_ROOT/scripts/debug-session.sh" -- \
    "$workspace_root/plainroot-editor/scripts/profile-large-document-clipboard.sh" \
    "$mode" "$fixture" "$profile_dir"
  if [[ ! -f "$profile_dir/summary.txt" ]] || \
    ! grep -Fxq "result=$expected_result" "$profile_dir/summary.txt"; then
    echo "error: clipboard profile did not complete successfully; inspect $profile_dir and the isolated session log" >&2
    exit 1
  fi
}

paste_profile() {
  fixture=$1
  paste_bytes=$2
  profile_dir=$3
  mode=$4

  if [[ -z "$profile_dir" ]]; then
    profile_dir="$build_root/large-document-measurements/clipboard-paste-$(date -u +%Y%m%dT%H%M%SZ)"
  fi
  if [[ "$profile_dir" != /* ]]; then
    profile_dir="$PWD/$profile_dir"
  fi
  state_home="${profile_dir%/}.session-state"
  mkdir -p -- "$state_home"
  PLAINROOT_DEBUG_SKIP_WALLPAPERD=1 XDG_STATE_HOME="$state_home" \
    "$DESKTOP_ROOT/scripts/debug-session.sh" -- \
    "$workspace_root/plainroot-editor/scripts/profile-large-document-paste.sh" \
    "$fixture" "$paste_bytes" "$profile_dir" "$mode"
  if [[ ! -f "$profile_dir/summary.txt" ]] || \
    ! grep -Fxq 'result=exact-clipboard-paste' "$profile_dir/summary.txt"; then
    echo "error: clipboard paste profile did not complete; inspect $profile_dir and the isolated session log" >&2
    exit 1
  fi
}

case "${1:-}" in
  copy) shift; copy_profile "$@" ;;
  paste) shift; paste_profile "$@" ;;
  *) printf 'error: expected copy or paste profile\n' >&2; exit 2 ;;
esac
