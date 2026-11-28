#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
DESKTOP_ROOT="${PLAINROOT_DESKTOP_ROOT:-$ROOT_DIR/../plainroot-desktop}"
[[ "$DESKTOP_ROOT" == /* ]] || DESKTOP_ROOT="$ROOT_DIR/$DESKTOP_ROOT"
DESKTOP_ROOT="$(realpath -m -- "$DESKTOP_ROOT")"

staged=0
if [[ "${1:-}" == --staged ]]; then
  staged=1
  shift
fi
if (($# == 0)); then
  printf 'Usage: %s [--staged] PROGRAM [ARGS...]\n' "${0##*/}" >&2
  exit 2
fi
if [[ ! -x "$DESKTOP_ROOT/scripts/debug-session.sh" ]]; then
  printf 'error: Desktop debug-session script is missing: %s\n' "$DESKTOP_ROOT/scripts/debug-session.sh" >&2
  exit 1
fi

program=$1
shift
if [[ "$program" != /* && "$program" == */* ]]; then
  program="$ROOT_DIR/$program"
fi
[[ -x "$program" ]] || {
  printf 'error: consumer profile executable is missing: %s\n' "$program" >&2
  exit 1
}

if ((staged)); then
  exec "$DESKTOP_ROOT/scripts/run-staged.sh" \
    "$DESKTOP_ROOT/scripts/debug-session.sh" -- "$program" "$@"
fi
exec "$DESKTOP_ROOT/scripts/debug-session.sh" -- "$program" "$@"
