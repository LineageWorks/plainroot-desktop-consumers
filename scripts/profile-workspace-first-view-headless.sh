#!/usr/bin/env bash
set -euo pipefail

fixture=$1
runs=$2
open_mode=$3
profile_dir=$4
workspace_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
desktop_root="${PLAINROOT_DESKTOP_ROOT:-$workspace_root/../plainroot-desktop}"
[[ "$desktop_root" == /* ]] || desktop_root="$workspace_root/$desktop_root"
desktop_root="$(realpath -m -- "$desktop_root")"

output_dir="$profile_dir"
if [[ -z "$output_dir" ]]; then
  output_dir="$HOME/plainroot-debug-data/large-document-first-view-headless-$(date -u +%Y%m%dT%H%M%SZ)"
fi
PLAINROOT_FIRST_VIEW_OPEN_MODE="$open_mode" \
  "$desktop_root/scripts/run-staged.sh" "$desktop_root/scripts/headless-session.sh" -- \
  "$workspace_root/plainroot-editor/scripts/profile-large-document-first-view.sh" \
  "$fixture" "$runs" "$output_dir"
