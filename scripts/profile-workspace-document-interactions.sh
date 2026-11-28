#!/usr/bin/env bash
set -euo pipefail

output_dir=$1
fixture=$2
actions=$3
edit_bytes=$4

source ./scripts/workspace-paths.sh
build_root="$(workspace_build_root "$PWD")"
desktop_root="$DESKTOP_ROOT"

PLAINROOT_DEBUG_SKIP_WALLPAPERD=1 "$desktop_root/scripts/debug-session.sh" -- \
  "$ROOT_DIR/plainroot-editor/scripts/profile-large-document-interactions.sh" \
  "$output_dir" \
  "$build_root/plainroot-editor/plainroot-editor" \
  "$fixture" "$actions" "$edit_bytes"
profile_status="$output_dir"/profile-status.txt
if [[ ! -f "$profile_status" ]] || ! grep -Fxq 'status=passed' "$profile_status"; then
  echo "error: large-document interaction profile did not complete successfully" >&2
  exit 1
fi
