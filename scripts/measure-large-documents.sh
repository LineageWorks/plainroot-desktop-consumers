#!/usr/bin/env bash
set -euo pipefail

workspace_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$workspace_root/scripts/workspace-paths.sh"
build_root="$(workspace_build_root "$workspace_root")"
api_build_root=$API_BUILD_ROOT
data_root=${1:-"$build_root/large-document-measurements"}
large_mib=${2:-256}
dense_mib=${3:-16}
fixture_dir="$data_root/fixtures"
save_output="$data_root/save-output-$$.bin"
save_output_owned=0

if [[ ! -f "$api_build_root/plainroot-render/build.ninja" ||
      ! -f "$build_root/plainroot-editor/build.ninja" ||
      ! -f "$api_build_root/plainroot-ui/build.ninja" ]]; then
    echo "Configure the workspace build first (just build)." >&2
    exit 2
fi

option_value() {
    meson configure "$1" | awk -v key="$2" '$1 == key { print $2; exit }'
}

old_render_benchmark=$(option_value "$api_build_root/plainroot-render" build_text_benchmark)
old_editor_prototype=$(option_value "$build_root/plainroot-editor" build_large_document_prototype)
old_ui_benchmark=$(option_value "$api_build_root/plainroot-ui" build_text_interaction_benchmark)
restore_options() {
    if [[ "$save_output_owned" == 1 ]]; then
        rm -f -- "$save_output"
    fi
    meson configure "$api_build_root/plainroot-render" \
        -Dbuild_text_benchmark="$old_render_benchmark" >/dev/null
    meson configure "$build_root/plainroot-editor" \
        -Dbuild_large_document_prototype="$old_editor_prototype" >/dev/null
    meson configure "$api_build_root/plainroot-ui" \
        -Dbuild_text_interaction_benchmark="$old_ui_benchmark" >/dev/null
}
trap restore_options EXIT

mkdir -p "$data_root"
meson configure "$api_build_root/plainroot-render" -Dbuild_text_benchmark=true
meson configure "$build_root/plainroot-editor" -Dbuild_large_document_prototype=true
meson configure "$api_build_root/plainroot-ui" -Dbuild_text_interaction_benchmark=true
ninja -C "$api_build_root/plainroot-render" plainroot-render-text-benchmark
ninja -C "$api_build_root/plainroot-render" plainroot-render-text-window-benchmark
ninja -C "$api_build_root/plainroot-render" plainroot-render-text-window-compare-benchmark
ninja -C "$build_root/plainroot-editor" plainroot-editor-large-document-probe
ninja -C "$api_build_root/plainroot-ui" plainroot-ui-text-area-interaction-benchmark
python3 "$workspace_root/plainroot-editor/scripts/generate-large-document-workloads.py" \
    --output-dir "$fixture_dir" --large-mib "$large_mib" --dense-mib "$dense_mib"

render_benchmark="$api_build_root/plainroot-render/plainroot-render-text-benchmark"
render_window_benchmark="$api_build_root/plainroot-render/plainroot-render-text-window-benchmark"
render_window_compare_benchmark="$api_build_root/plainroot-render/plainroot-render-text-window-compare-benchmark"
editor_probe="$build_root/plainroot-editor/plainroot-editor-large-document-probe"
ui_benchmark="$api_build_root/plainroot-ui/plainroot-ui-text-area-interaction-benchmark"
render_library_path="$api_build_root/plainroot-render${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
editor_library_path="$api_build_root/plainroot-core${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
ui_library_path="$api_build_root/plainroot-ui:$api_build_root/plainroot-render:$api_build_root/plainroot-core:$api_build_root/plainroot-i18n${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if ! env LD_LIBRARY_PATH="$render_library_path" ldd "$render_benchmark" | \
    rg -F "$api_build_root/plainroot-render/libplainroot-render.so.0" >/dev/null; then
    echo "renderer benchmark would not load the workspace-built render library." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$render_library_path" ldd "$render_window_benchmark" | \
    rg -F "$api_build_root/plainroot-render/libplainroot-render.so.0" >/dev/null; then
    echo "renderer window benchmark would not load the workspace-built render library." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$render_library_path" ldd "$render_window_compare_benchmark" | \
    rg -F "$api_build_root/plainroot-render/libplainroot-render.so.0" >/dev/null; then
    echo "renderer window comparison would not load the workspace-built render library." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$editor_library_path" ldd "$editor_probe" | \
    rg -F "$api_build_root/plainroot-core/libplainroot-core.so.0" >/dev/null; then
    echo "editor benchmark would not load the workspace-built plainroot-core." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$ui_library_path" ldd "$ui_benchmark" | \
    rg -F "$api_build_root/plainroot-ui/libplainroot-ui.so.0" >/dev/null; then
    echo "UI benchmark would not load the workspace-built plainroot-ui." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$ui_library_path" ldd "$ui_benchmark" | \
    rg -F "$api_build_root/plainroot-render/libplainroot-render.so.0" >/dev/null; then
    echo "UI benchmark would not load the workspace-built plainroot-render." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$ui_library_path" ldd "$ui_benchmark" | \
    rg -F "$api_build_root/plainroot-core/libplainroot-core.so.0" >/dev/null; then
    echo "UI benchmark would not load the workspace-built plainroot-core." >&2
    exit 1
fi
if ! env LD_LIBRARY_PATH="$ui_library_path" ldd "$ui_benchmark" | \
    rg -F "$api_build_root/plainroot-i18n/libplainroot-i18n.so.0" >/dev/null; then
    echo "UI benchmark would not load the workspace-built plainroot-i18n." >&2
    exit 1
fi

cpu_load_snapshot() {
    local phase=$1
    if [[ -r /proc/loadavg ]]; then
        awk -v phase="$phase" \
            '{ printf "cpu_loadavg_%s_1m=%s 5m=%s 15m=%s\n", phase, $1, $2, $3 }' \
            /proc/loadavg
    fi
    if [[ -r /proc/pressure/cpu ]]; then
        awk -v phase="$phase" '
            $1 == "some" {
                printf "cpu_pressure_some_%s avg10=%s avg60=%s avg300=%s\n", \
                    phase, substr($2, 7), substr($3, 7), substr($4, 8)
            }
            $1 == "full" {
                printf "cpu_pressure_full_%s avg10=%s avg60=%s avg300=%s\n", \
                    phase, substr($2, 7), substr($3, 7), substr($4, 8)
            }
        ' /proc/pressure/cpu
    fi
}

run_case() {
    local name=$1
    shift
    local stdout_log="$data_root/$name.log"
    echo "==> $name"
    (
        cpu_load_snapshot before
        status=0
        "$@" || status=$?
        cpu_load_snapshot after
        exit "$status"
    ) >"$stdout_log" 2>&1
    cat "$stdout_log"
}

run_render_case() {
    local name=$1
    shift
    run_case "$name" env LD_LIBRARY_PATH="$render_library_path" \
        "$render_benchmark" "$@"
}

run_render_window_case() {
    local name=$1
    shift
    run_case "$name" env LD_LIBRARY_PATH="$render_library_path" \
        "$render_window_benchmark" "$@"
}

run_render_window_compare_case() {
    local name=$1
    shift
    run_case "$name" env LD_LIBRARY_PATH="$render_library_path" \
        "$render_window_compare_benchmark" "$@"
}

run_editor_case() {
    local name=$1
    shift
    run_case "$name" env LD_LIBRARY_PATH="$editor_library_path" \
        "$editor_probe" "$@"
}

run_ui_rows_case() {
    local name=$1
    local row_count=$2
    local bytes_per_line=$3
    local sample
    for sample in 1 2 3 4 5; do
        run_case "${name}-sample-${sample}" \
            env LD_LIBRARY_PATH="$ui_library_path" \
            "$ui_benchmark" --lines "$row_count" "$bytes_per_line"
    done
}

run_editor_case source-ordinary "$fixture_dir/ordinary-many-lines.txt" --benchmark
run_editor_case "source-search-${large_mib}mib" \
    "$fixture_dir/ordinary-many-lines.txt" --search-benchmark 30
if [[ -e "$save_output" || -L "$save_output" ]]; then
    echo "Refusing to overwrite save benchmark output: $save_output" >&2
    exit 1
fi
save_output_owned=1
run_editor_case "source-save-${large_mib}mib" \
    "$fixture_dir/ordinary-many-lines.txt" --save-benchmark "$save_output"
run_editor_case source-dense "$fixture_dir/dense-short-lines.txt" --benchmark
run_editor_case source-oversized "$fixture_dir/oversized-single-line.txt" --benchmark
run_editor_case source-many-oversized "$fixture_dir/oversized-many-lines.txt" --benchmark
run_case ui-text-area-interactions env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark"
run_case ui-visible-1x16k env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark" --lines 1 16384
run_case ui-visible-1x8k env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark" --lines 1 8192
run_case ui-visible-16x512 env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark" --lines 16 512
run_case ui-visible-16x1k env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark" --lines 16 1024
run_case ui-visible-16x4k env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark" --lines 16 4096
run_ui_rows_case ui-visible-8x8k 8 8192
run_ui_rows_case ui-visible-12x8k 12 8192
run_ui_rows_case ui-visible-16x8k 16 8192
run_case ui-visible-16x16k env LD_LIBRARY_PATH="$ui_library_path" \
    "$ui_benchmark" --lines 16 16384

run_render_case render-latin-16-lines latin 96 16
run_render_case render-dense-arabic-16-lines arabic-dense 512 16
run_render_case render-mixed-rtl-16-lines mixed-rtl 512 16
run_render_case render-dense-arabic-4k-16-lines arabic-dense 4096 16
run_render_case render-dense-arabic-16k-16-lines arabic-dense 16384 16
run_render_case render-dense-arabic-64k arabic-dense 65536 1
run_render_case render-dense-arabic-256k arabic-dense 262144 1
run_render_case render-dense-arabic-1m arabic-dense 1048576 1

run_render_window_case render-window-arabic-middle-no-context \
    arabic-dense 1048572 1536 0 16 middle
run_render_window_case render-window-arabic-middle-context-256 \
    arabic-dense 1048572 1536 256 16 middle
run_render_window_case render-window-arabic-head-context-256 \
    arabic-dense 1048572 1536 256 16 head
run_render_window_case render-window-arabic-tail-context-256 \
    arabic-dense 1048572 1536 256 16 tail
run_render_window_case render-window-mixed-rtl-middle-no-context \
    mixed-rtl 1048572 1536 0 16 middle
run_render_window_case render-window-mixed-rtl-middle-context-256 \
    mixed-rtl 1048572 1536 256 16 middle

run_render_window_compare_case render-window-compare-latin-middle \
    latin 92160 360 middle
run_render_window_compare_case render-window-compare-latin-ligature-middle \
    latin-ligature 65527 1540 middle
run_render_window_compare_case render-window-compare-arabic-head \
    arabic-dense 65532 1536 head
run_render_window_compare_case render-window-compare-arabic-middle \
    arabic-dense 65532 1536 middle
run_render_window_compare_case render-window-compare-arabic-tail \
    arabic-dense 65532 1536 tail
run_render_window_compare_case render-window-compare-arabic-1m-middle \
    arabic-dense 1048572 1536 middle
run_render_window_compare_case render-window-compare-arabic-ligature-head \
    arabic-ligature 65512 1520 head
run_render_window_compare_case render-window-compare-arabic-ligature-middle \
    arabic-ligature 65512 1520 middle
run_render_window_compare_case render-window-compare-arabic-ligature-tail \
    arabic-ligature 65512 1520 tail
run_render_window_compare_case render-window-compare-mixed-rtl-head \
    mixed-rtl 65511 1537 head
run_render_window_compare_case render-window-compare-mixed-rtl-middle \
    mixed-rtl 65511 1537 middle
run_render_window_compare_case render-window-compare-mixed-rtl-tail \
    mixed-rtl 65511 1537 tail
run_render_window_compare_case render-window-compare-mixed-brackets-middle \
    mixed-brackets 65520 1536 middle
run_render_window_compare_case render-window-compare-bidi-isolates-middle \
    bidi-isolates 65504 1472 middle
run_render_window_compare_case render-window-compare-emoji-zwj-middle \
    emoji-zwj 65536 1536 middle

echo "Results and generated fixtures are under: $data_root"
