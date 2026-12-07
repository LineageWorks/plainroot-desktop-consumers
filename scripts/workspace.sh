#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$ROOT_DIR/scripts/workspace-paths.sh"
BUILD_ROOT="$(workspace_build_root "$ROOT_DIR")"
STAGE_ROOT="${PLAINROOT_STAGE_ROOT:-$ROOT_DIR/.stage}"
TERMINAL_BACKEND_PREFIX="$(realpath -m -- "${PLAINROOT_TERMINAL_BACKEND_PREFIX:-$BUILD_ROOT/terminal-deps}")"
PREFIX="${PLAINROOT_PREFIX:-/usr}"
BUILD_TYPE="${PLAINROOT_BUILD_TYPE:-debugoptimized}"
BUILD_TESTS="${PLAINROOT_BUILD_TESTS:-false}"
JOBS="${PLAINROOT_BUILD_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '2')}"
PLAINROOT_REBUILD="${PLAINROOT_REBUILD:-1}"

usage() {
  printf 'Usage: %s {build|build-if-needed|build-project PROJECT|test|stage}\n' "${0##*/}"
}

if (($# < 1 || $# > 2)); then usage >&2; exit 2; fi
ACTION=$1
PROJECT_ARG=${2:-}
case "$ACTION" in
  build|build-if-needed|test|stage) (($# == 1)) || { usage >&2; exit 2; } ;;
  build-project) (($# == 2)) || { usage >&2; exit 2; } ;;
  *) usage >&2; exit 2 ;;
esac
[[ "$PLAINROOT_REBUILD" == 0 || "$PLAINROOT_REBUILD" == 1 ]] || {
  printf 'error: PLAINROOT_REBUILD must be 0 or 1\n' >&2; exit 2;
}
[[ "$BUILD_TESTS" == true || "$BUILD_TESTS" == false ]] || {
  printf 'error: PLAINROOT_BUILD_TESTS must be true or false\n' >&2; exit 2;
}
[[ "$ACTION" != test ]] || BUILD_TESTS=true
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || {
  printf 'error: PLAINROOT_BUILD_JOBS must be a positive integer\n' >&2; exit 2;
}
[[ "$STAGE_ROOT" == /* ]] || STAGE_ROOT="$ROOT_DIR/$STAGE_ROOT"
[[ "$STAGE_ROOT" != / && -n "$STAGE_ROOT" ]] || {
  printf 'error: refusing unsafe stage root: %s\n' "$STAGE_ROOT" >&2; exit 2;
}

if [[ "$ACTION" == build-project ]]; then
  case " ${PROJECTS[*]} " in *" $PROJECT_ARG "*) ;; *) printf 'error: unknown consumer project: %s\n' "$PROJECT_ARG" >&2; exit 2 ;; esac
fi

LOCAL_PKGCONFIG_PATH="$(workspace_pkgconfig_path "$BUILD_ROOT")"
export PKG_CONFIG_PATH="$LOCAL_PKGCONFIG_PATH"

ensure_api_build() {
  [[ -x "$API_ROOT/scripts/workspace.sh" ]] || {
    printf 'error: plainroot-api workspace is missing: %s\n' "$API_ROOT" >&2; exit 1;
  }
  PLAINROOT_BUILD_ROOT="$API_BUILD_ROOT" \
    PLAINROOT_BUILD_TESTS=false \
    "$API_ROOT/scripts/workspace.sh" build-if-needed
}

ensure_notifications_build() {
  [[ -x "$DESKTOP_ROOT/scripts/workspace.sh" ]] || {
    printf 'error: plainroot-desktop workspace is missing: %s\n' "$DESKTOP_ROOT" >&2; exit 1;
  }
  PLAINROOT_API_ROOT="$API_ROOT" \
    PLAINROOT_API_BUILD_ROOT="$API_BUILD_ROOT" \
    PLAINROOT_BUILD_ROOT="$DESKTOP_BUILD_ROOT" \
    "$DESKTOP_ROOT/scripts/workspace.sh" build-project plainroot-notifications
  LOCAL_PKGCONFIG_PATH="$(workspace_pkgconfig_path "$BUILD_ROOT")"
  export PKG_CONFIG_PATH="$LOCAL_PKGCONFIG_PATH"
}

has_notifications_dependency() {
  [[ "$1" == plainroot-rss ]]
}

has_build_tests_option() {
  local options_file=$1/meson.options
  [[ -f "$options_file" ]] || options_file=$1/meson_options.txt
  [[ -f "$options_file" ]] && grep -q "^option('build_tests'," "$options_file"
}

configure_and_build() {
  local project=$1 project_dir="$ROOT_DIR/$1" build_dir="$BUILD_ROOT/$1"
  local dependency workspace_project package_path expected_build_dir dependency_info
  local -a dependencies=() meson_args=(--prefix "$PREFIX" --buildtype "$BUILD_TYPE" --pkg-config-path "$LOCAL_PKGCONFIG_PATH")
  [[ -f "$project_dir/meson.build" ]] || {
    printf 'error: missing Meson project: %s\n' "$project_dir" >&2; exit 1;
  }
  mapfile -t dependencies < <(sed -nE "s/.*dependency\\(['\"](plainroot-[[:alnum:]-]+)['\"].*/\\1/p" "$project_dir/meson.build" | sort -u)
  for dependency in "${dependencies[@]}"; do
    workspace_project="$(workspace_dependency_project "$dependency")"
    if [[ "$workspace_project" == plainroot-notifications ]]; then
      package_path="$DESKTOP_BUILD_ROOT/$workspace_project/meson-uninstalled/$dependency-uninstalled.pc"
    else
      package_path="$API_BUILD_ROOT/$workspace_project/meson-uninstalled/$dependency-uninstalled.pc"
    fi
    [[ -f "$package_path" ]] || {
      printf 'error: %s requires %s, but its workspace package is missing: %s\n' "$project" "$dependency" "$package_path" >&2
      exit 1
    }
  done
  if [[ "$project" == plainroot-terminal ]]; then
    if [[ -f "$TERMINAL_BACKEND_PREFIX/lib/pkgconfig/libghostty-vt.pc" ||
          -f "$TERMINAL_BACKEND_PREFIX/lib/pkgconfig/libghostty-vt-static.pc" ]]; then
      meson_args+=("--pkg-config-path=$LOCAL_PKGCONFIG_PATH:$TERMINAL_BACKEND_PREFIX/lib/pkgconfig")
    fi
  fi
  if has_build_tests_option "$project_dir"; then meson_args+=("-Dbuild_tests=$BUILD_TESTS"); fi
  printf '\n==> Configure and build %s\n' "$project"
  plainroot_meson_configure "$project_dir" "$build_dir" "${meson_args[@]}"
  meson compile -C "$build_dir" -j "$JOBS"

  if ((${#dependencies[@]})); then
    dependency_info="$(meson introspect --dependencies "$build_dir")"
    for dependency in "${dependencies[@]}"; do
      workspace_project="$(workspace_dependency_project "$dependency")"
      if [[ "$workspace_project" == plainroot-notifications ]]; then
        expected_build_dir="$DESKTOP_BUILD_ROOT/$workspace_project"
      else
        expected_build_dir="$API_BUILD_ROOT/$workspace_project"
      fi
      expected_build_dir="$(cd -- "$expected_build_dir" && pwd -P)"
      grep -Fq "$expected_build_dir/" <<<"$dependency_info" || {
        printf 'error: %s did not resolve %s from the expected workspace build %s\n' "$project" "$dependency" "$expected_build_dir" >&2
        exit 1
      }
    done
  fi
}

build_project() {
  local project=$1
  ensure_api_build
  if has_notifications_dependency "$project"; then ensure_notifications_build; fi
  configure_and_build "$project"
}

build_all() {
  ensure_api_build
  for project in "${PROJECTS[@]}"; do
    if has_notifications_dependency "$project"; then ensure_notifications_build; fi
    configure_and_build "$project"
  done
}

build_tree_exists() {
  local project
  if ! project="$(plainroot_meson_first_unconfigured_project "$BUILD_ROOT" "${PROJECTS[@]}")"; then
    printf '==> Build tree is incomplete: %s needs Meson setup\n' "$project"
    return 1
  fi
}

prepare_build() {
  if [[ "$PLAINROOT_REBUILD" == 1 ]] || ! build_tree_exists; then
    build_all
  else
    ensure_api_build
    if [[ -f "$BUILD_ROOT/plainroot-rss/meson-private/coredata.dat" ]]; then
      ensure_notifications_build
    fi
    printf '==> Reusing existing consumer build (PLAINROOT_REBUILD=0)\n'
  fi
}

test_all() {
  prepare_build
  local library_path project status=0
  library_path="$(workspace_library_path "$BUILD_ROOT")"
  for project in "${PROJECTS[@]}"; do
    printf '\n==> Test %s\n' "$project"
    if ! env LD_LIBRARY_PATH="$library_path" meson test --no-rebuild -C "$BUILD_ROOT/$project" --print-errorlogs; then
      status=1
    fi
  done
  return "$status"
}

stage_terminal_backend() {
  [[ -x "$STAGE_ROOT$PREFIX/bin/plainroot-terminal" ]] || return 0
  local backend_info backend backend_prefix soname license
  backend_info="$(python3 - "$BUILD_ROOT/plainroot-terminal/meson-info" <<'PY'
import json
import os
from pathlib import Path
import sys

metadata = Path(sys.argv[1])
options = json.loads((metadata / 'intro-buildoptions.json').read_text())
dependencies = json.loads((metadata / 'intro-dependencies.json').read_text())
search_paths = next(option['value'] for option in options if option['name'] == 'pkg_config_path')
pkg_config_dirs = [Path(directory).resolve() for entry in search_paths
                   for directory in entry.split(os.pathsep) if directory]
for dependency in dependencies:
    if dependency['name'] != 'libghostty-vt':
        continue
    for argument in dependency['link_args']:
        path = Path(argument)
        if not (path.is_absolute() and path.name.startswith('libghostty-vt.so')):
            continue
        path = path.resolve()
        for pkg_config in pkg_config_dirs:
            if pkg_config.name == 'pkgconfig' and path.is_relative_to(pkg_config.parent):
                print(f'{path}\t{pkg_config.parent.parent}')
                sys.exit(0)
PY
)"
  [[ -n "$backend_info" ]] || return 0
  IFS=$'\t' read -r backend backend_prefix <<<"$backend_info"

  soname="$(readelf -d "$backend" | sed -n 's/.*(SONAME).*\[\([^]]*\)\].*/\1/p')"
  if [[ ! "$soname" =~ ^libghostty-vt\.so(\.[0-9]+)*$ ]]; then
    printf 'error: invalid runtime SONAME for %s: %s\n' "$backend" "$soname" >&2
    return 1
  fi
  printf '\n==> Stage workspace Terminal backend %s\n' "$soname"
  install -Dm755 -- "$backend" "$STAGE_ROOT$PREFIX/lib/$soname"
  license="$backend_prefix/share/licenses/libghostty-vt/LICENSE"
  if [[ -f "$license" ]]; then
    install -Dm644 -- "$license" "$STAGE_ROOT$PREFIX/share/licenses/libghostty-vt/LICENSE"
  fi
}

stage_all() {
  prepare_build
  mkdir -p -- "$STAGE_ROOT"
  local project
  for project in "${API_PROJECTS[@]}"; do
    meson install -C "$API_BUILD_ROOT/$project" --no-rebuild --destdir "$STAGE_ROOT"
  done
  if [[ -f "$DESKTOP_BUILD_ROOT/plainroot-notifications/meson-private/coredata.dat" ]]; then
    meson install -C "$DESKTOP_BUILD_ROOT/plainroot-notifications" --no-rebuild --destdir "$STAGE_ROOT"
  fi
  for project in "${PROJECTS[@]}"; do
    meson install -C "$BUILD_ROOT/$project" --no-rebuild --destdir "$STAGE_ROOT"
  done
  stage_terminal_backend
  local art_root art_build_root art_stage_script
  art_root="${PLAINROOT_ART_ROOT:-$ROOT_DIR/../plainroot-art}"
  [[ "$art_root" == /* ]] || art_root="$ROOT_DIR/$art_root"
  art_root="$(realpath -m -- "$art_root")"
  if [[ -f "$art_root/meson.build" ]]; then
    art_stage_script="$(plainroot_shared_script "$ROOT_DIR" bin/stage-plainroot-art-icons)"
    art_build_root="${PLAINROOT_ART_BUILD_ROOT:-$BUILD_ROOT/plainroot-art}"
    [[ "$art_build_root" == /* ]] || art_build_root="$ROOT_DIR/$art_build_root"
    art_build_root="$(realpath -m -- "$art_build_root")"
    "$art_stage_script" "$art_root" "$art_build_root" "$STAGE_ROOT" "$PREFIX" "$BUILD_TYPE"
  else
    printf '==> plainroot-art checkout not found; skipping optional staged icon themes (%s)\n' "$art_root"
  fi
}

printf 'Consumers root: %s\nBuild tree: %s\nAPI root: %s\nDesktop dependency root: %s\n' \
  "$ROOT_DIR" "$BUILD_ROOT" "$API_ROOT" "$DESKTOP_ROOT"
case "$ACTION" in
  build) build_all ;;
  build-if-needed) prepare_build ;;
  build-project) build_project "$PROJECT_ARG" ;;
  test) test_all ;;
  stage) stage_all ;;
esac
