#!/usr/bin/env bash
set -Eeuo pipefail

if (($# < 4)); then
  printf 'Usage: %s OUTPUT_DIR SAMPLES EDITOR FIXTURE...\n' "${0##*/}" >&2
  exit 2
fi

output_dir=$1
samples=$2
editor=$3
shift 3
fixtures=("$@")
settle_seconds=${PLAINROOT_MEMORY_SETTLE_SECONDS:-2}
memory_sample_interval_ms=${PLAINROOT_MEMORY_SAMPLE_INTERVAL_MS:-25}
history_edits=${PLAINROOT_EDITOR_LARGE_DOCUMENT_PROFILE_HISTORY_EDITS:-0}
history_edit_bytes=${PLAINROOT_EDITOR_LARGE_DOCUMENT_PROFILE_EDIT_BYTES:-1}
history_pattern=${PLAINROOT_EDITOR_LARGE_DOCUMENT_PROFILE_HISTORY_PATTERN:-append}
workspace_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
process_memory_sampler="$workspace_root/plainroot-editor/scripts/sample-large-document-process-memory.py"
memory_summary_script="$workspace_root/scripts/summarize-large-document-memory.py"
capacity_keys=(
  total_capacity_bytes
  path_string_capacity_bytes
  sparse_index_capacity_bytes
  bidi_analysis_capacity_bytes
  bidi_visual_index_capacity_bytes
  inserted_text_capacity_bytes
  piece_descriptor_capacity_bytes
  history_capacity_bytes
  viewport_line_storage_capacity_bytes
  viewport_bidi_run_capacity_bytes
  viewport_bidi_navigation_capacity_bytes
  viewport_line_text_capacity_bytes
  viewport_shaping_context_capacity_bytes
  viewport_text_capacity_bytes
  pending_edit_text_capacity_bytes
)

if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" || -z "${WAYLAND_DISPLAY:-}" ]]; then
  printf 'error: run this measurement inside the isolated nested debug session\n' >&2
  exit 2
fi
if [[ ! "$samples" =~ ^[1-9][0-9]*$ ]]; then
  printf 'error: sample count must be a positive integer\n' >&2
  exit 2
fi
if [[ ! "$settle_seconds" =~ ^[0-9]+([.][0-9]+)?$ ||
      ! "$memory_sample_interval_ms" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  printf 'error: settle and memory sampling intervals must be numeric\n' >&2
  exit 2
fi
if ! awk -v interval="$memory_sample_interval_ms" \
    'BEGIN { exit (interval > 0 ? 0 : 1) }'; then
  printf 'error: memory sampling interval must be positive\n' >&2
  exit 2
fi
if [[ ! "$history_edits" =~ ^[0-9]+$ ]]; then
  printf 'error: history edit count must be between 0 and 5000\n' >&2
  exit 2
fi
# Bash arithmetic treats leading-zero integers as octal. The input is already
# restricted to decimal digits, so normalize it before the range check/use.
history_edits=$((10#$history_edits))
if ((history_edits > 5000)); then
  printf 'error: history edit count must be between 0 and 5000\n' >&2
  exit 2
fi
if ((history_edits > 0)); then
  if [[ "$history_pattern" != append && "$history_pattern" != mixed ]]; then
    printf 'error: history pattern must be append or mixed\n' >&2
    exit 2
  fi
  if [[ "$history_pattern" == mixed ]] && ((history_edits % 3 != 0)); then
    printf 'error: mixed history edit count must be a multiple of 3\n' >&2
    exit 2
  fi
  if [[ ! "$history_edit_bytes" =~ ^[0-9]+$ ]]; then
    printf 'error: history edit payload must be between 1 and 4096 bytes\n' >&2
    exit 2
  fi
  history_edit_bytes=$((10#$history_edit_bytes))
  if ((history_edit_bytes < 1 || history_edit_bytes > 4096)); then
    printf 'error: history edit payload must be between 1 and 4096 bytes\n' >&2
    exit 2
  fi
  if [[ "$history_pattern" == mixed ]] && ((history_edit_bytes != 1)); then
    printf 'error: mixed history edits always use one-byte changes\n' >&2
    exit 2
  fi
fi
if [[ ! -x "$editor" ]]; then
  printf 'error: editor executable not found: %s\n' "$editor" >&2
  exit 2
fi
for fixture in "${fixtures[@]}"; do
  if [[ ! -f "$fixture" ]]; then
    printf 'error: fixture not found: %s\n' "$fixture" >&2
    exit 2
  fi
done

mkdir -p "$output_dir"
if [[ -e "$output_dir/samples.tsv" ]]; then
  printf 'error: refusing to overwrite existing measurements: %s/samples.tsv\n' \
    "$output_dir" >&2
  exit 2
fi
if [[ -e "$output_dir/profile-notes.txt" || -e "$output_dir/summary.txt" ||
      -e "$output_dir/history-summary.txt" ]]; then
  printf 'error: refusing to overwrite existing measurement metadata in %s\n' \
    "$output_dir" >&2
  exit 2
fi
if ((history_edits > 0)) && [[ -e "$output_dir/history-samples.tsv" ]]; then
  printf 'error: refusing to overwrite history measurements: %s/history-samples.tsv\n' \
    "$output_dir" >&2
  exit 2
fi

export PLAINROOT_EDITOR_LARGE_DOCUMENTS=1
export PLAINROOT_EDITOR_LARGE_DOCUMENT_PROFILE=1
printf '%s\n' \
  $'kind\tfixture\tsample\trss_kib\tpss_kib\tprivate_kib\tvmhwm_kib\tindex_ms\tfirst_view_ms\tsource_bytes\ttracked_total_bytes\tpath_string_capacity_bytes\tsparse_index_capacity_bytes\tbidi_analysis_capacity_bytes\tbidi_visual_index_capacity_bytes\tinserted_text_capacity_bytes\tpiece_descriptor_capacity_bytes\thistory_capacity_bytes\tviewport_line_storage_capacity_bytes\tviewport_bidi_run_capacity_bytes\tviewport_bidi_navigation_capacity_bytes\tviewport_line_text_capacity_bytes\tviewport_shaping_context_capacity_bytes\tviewport_text_capacity_bytes\tpending_edit_text_capacity_bytes\tlifetime_samples\tlifetime_interval_ms\tlifetime_duration_ms\tlifetime_rss_peak_kib\tlifetime_pss_peak_kib\tlifetime_private_peak_kib\tlifetime_vmhwm_peak_kib' \
  > "$output_dir/samples.tsv"
if ((history_edits > 0)); then
  printf '%s\n' \
    $'fixture\tsample\tstage\trss_kib\tpss_kib\tprivate_kib\tvmhwm_kib\ttracked_total_bytes\tpath_string_capacity_bytes\tsparse_index_capacity_bytes\tbidi_analysis_capacity_bytes\tbidi_visual_index_capacity_bytes\tinserted_text_capacity_bytes\tpiece_descriptor_capacity_bytes\thistory_capacity_bytes\tviewport_line_storage_capacity_bytes\tviewport_bidi_run_capacity_bytes\tviewport_bidi_navigation_capacity_bytes\tviewport_line_text_capacity_bytes\tviewport_shaping_context_capacity_bytes\tviewport_text_capacity_bytes\tpending_edit_text_capacity_bytes' \
    > "$output_dir/history-samples.tsv"
fi
active_pid=''
active_sampler_pid=''
baseline_fixture=''

cleanup() {
  if [[ -n "$active_pid" ]]; then
    kill -TERM "$active_pid" 2>/dev/null || true
    wait "$active_pid" 2>/dev/null || true
  fi
  if [[ -n "$active_sampler_pid" ]]; then
    wait "$active_sampler_pid" 2>/dev/null || true
  fi
  if [[ -n "$baseline_fixture" ]]; then
    rm -f -- "$baseline_fixture"
  fi
}
trap cleanup EXIT

capture_memory() {
  local pid=$1
  local status_file="/proc/$pid/status"
  local rollup_file="/proc/$pid/smaps_rollup"
  local rss pss private_clean private_dirty vmhwm
  if [[ ! -r "$status_file" || ! -r "$rollup_file" ]]; then
    printf 'error: process memory snapshot unavailable for PID %s\n' "$pid" >&2
    return 1
  fi
  rss=$(awk '$1 == "Rss:" { print $2; exit }' "$rollup_file")
  pss=$(awk '$1 == "Pss:" { print $2; exit }' "$rollup_file")
  private_clean=$(awk '$1 == "Private_Clean:" { print $2; exit }' "$rollup_file")
  private_dirty=$(awk '$1 == "Private_Dirty:" { print $2; exit }' "$rollup_file")
  vmhwm=$(awk '$1 == "VmHWM:" { print $2; exit }' "$status_file")
  if [[ ! "$rss" =~ ^[0-9]+$ || ! "$pss" =~ ^[0-9]+$ ||
        ! "$private_clean" =~ ^[0-9]+$ || ! "$private_dirty" =~ ^[0-9]+$ ||
        ! "$vmhwm" =~ ^[0-9]+$ ]]; then
    printf 'error: incomplete smaps_rollup/status snapshot for PID %s\n' "$pid" >&2
    return 1
  fi
  printf '%s\t%s\t%s\t%s' "$rss" "$pss" \
    "$((private_clean + private_dirty))" "$vmhwm"
}

profile_value() {
  local key=$1
  local line=$2
  sed -n "s/.*${key}=\\([0-9][0-9]*\\).*/\\1/p" <<<"$line"
}

start_memory_sampler() {
  local pid=$1
  local output=$2
  python3 "$process_memory_sampler" "$pid" "$output" \
    --interval-ms "$memory_sample_interval_ms" \
    >"${output%.tsv}.sampler.log" 2>&1 &
  active_sampler_pid=$!
}

read_memory_sampler_summary() {
  local output=$1
  local summary="${output%.tsv}.summary.tsv"
  local line
  if [[ ! -r "$summary" ]]; then
    printf 'error: lifetime memory summary not found: %s\n' "$summary" >&2
    return 1
  fi
  line=$(tail -n 1 "$summary")
  local samples interval duration rss pss private vmhwm
  IFS=$'\t' read -r samples interval duration rss pss private vmhwm <<< "$line"
  if [[ ! "$samples" =~ ^[1-9][0-9]*$ ||
        ! "$interval" =~ ^[0-9]+([.][0-9]+)?$ ||
        ! "$duration" =~ ^[0-9]+([.][0-9]+)?$ ||
        ! "$rss" =~ ^[0-9]+$ || ! "$pss" =~ ^[0-9]+$ ||
        ! "$private" =~ ^[0-9]+$ || ! "$vmhwm" =~ ^[0-9]+$ ]]; then
    printf 'error: malformed lifetime memory summary: %s\n' "$line" >&2
    return 1
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' \
    "$samples" "$interval" "$duration" "$rss" "$pss" "$private" "$vmhwm"
}

stop_editor() {
  local pid=$1
  kill -TERM "$pid" 2>/dev/null || true
  local status=0
  wait "$pid" || status=$?
  if [[ -n "$active_sampler_pid" ]]; then
    local sampler_status=0
    wait "$active_sampler_pid" || sampler_status=$?
    active_sampler_pid=''
    if ((sampler_status != 0)); then
      printf 'error: process memory sampler exited with status %s\n' \
        "$sampler_status" >&2
      return 1
    fi
  fi
  if ((status != 0 && status != 143 && status != 137)); then
    printf 'error: editor exited unexpectedly (PID %s, status %s)\n' \
      "$pid" "$status" >&2
    return 1
  fi
}

measure_empty_document() {
  local sample=$1
  local log="$output_dir/empty-document-$sample.log"
  local process_memory="$output_dir/empty-document-$sample.process-memory.tsv"
  local pid
  "$editor" "$baseline_fixture" >"$log" 2>&1 &
  pid=$!
  active_pid=$pid
  start_memory_sampler "$pid" "$process_memory"
  sleep "$settle_seconds"
  if ! kill -0 "$pid" 2>/dev/null; then
    cat "$log" >&2
    printf 'error: editor exited before empty-document memory capture\n' >&2
    return 1
  fi
  local memory
  memory=$(capture_memory "$pid")
  stop_editor "$pid"
  active_pid=''
  local lifetime_memory
  lifetime_memory=$(read_memory_sampler_summary "$process_memory")
  printf 'baseline\tempty-document\t%s\t%s' "$sample" "$memory" \
    >> "$output_dir/samples.tsv"
  for _ in index_ms first_view_ms source_bytes "${capacity_keys[@]}"; do
    printf '\t0' >> "$output_dir/samples.tsv"
  done
  printf '\t%s\n' "$lifetime_memory" >> "$output_dir/samples.tsv"
}

measure_fixture() {
  local fixture=$1
  local sample=$2
  local name=${fixture##*/}
  local log="$output_dir/${name}-${sample}.log"
  local process_memory="$output_dir/${name}-${sample}.process-memory.tsv"
  local pid profile_line first_view_line memory_line attempt memory elapsed
  local first_view_elapsed source_bytes success
  local capacity_fields=() history_complete_line history_tracked_line
  local history_stage process_line tracked_line key value

  "$editor" "$fixture" >"$log" 2>&1 &
  pid=$!
  active_pid=$pid
  start_memory_sampler "$pid" "$process_memory"
  profile_line=''
  for attempt in {1..6000}; do
    profile_line=$(rg -m 1 'op=open-to-index-complete' "$log" || true)
    if [[ -n "$profile_line" ]]; then
      break
    fi
    if ! kill -0 "$pid" 2>/dev/null ||
       [[ "$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true)" == Z ]]; then
      cat "$log" >&2
      wait "$pid" 2>/dev/null || true
      active_pid=''
      printf 'error: editor exited before indexing completed for %s sample %s\n' \
        "$name" "$sample" >&2
      return 1
    fi
    sleep 0.025
  done
  if [[ -z "$profile_line" ]]; then
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    active_pid=''
    cat "$log" >&2
    printf 'error: indexing did not complete for %s sample %s\n' \
      "$name" "$sample" >&2
    return 1
  fi

  success=$(sed -n 's/.* success=\([01]\).*/\1/p' <<<"$profile_line")
  if [[ "$success" != 1 ]]; then
    cat "$log" >&2
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    active_pid=''
    printf 'error: indexing failed for %s sample %s\n' "$name" "$sample" >&2
    return 1
  fi
  elapsed=$(sed -n 's/.* elapsed_ms=\([0-9.]*\).*/\1/p' <<<"$profile_line")
  first_view_line=$(rg -m 1 'op=open-to-first-viewport-sync' "$log" || true)
  first_view_elapsed=$(sed -n 's/.* elapsed_ms=\([0-9.]*\).*/\1/p' \
    <<<"$first_view_line")
  source_bytes=$(sed -n 's/.* source_bytes=\([0-9]*\).*/\1/p' <<<"$profile_line")
  memory_line=''
  for attempt in {1..100}; do
    memory_line=$(rg -m 1 'op=retained-memory' "$log" || true)
    if [[ -n "$memory_line" ]]; then
      break
    fi
    sleep 0.01
  done
  if [[ ! "$elapsed" =~ ^[0-9]+([.][0-9]+)?$ ||
        ! "$first_view_elapsed" =~ ^[0-9]+([.][0-9]+)?$ ||
        ! "$source_bytes" =~ ^[0-9]+$ || -z "$memory_line" ]]; then
    printf 'error: incomplete open profile: index=%s viewport=%s memory=%s\n' \
      "$profile_line" "$first_view_line" "$memory_line" >&2
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    active_pid=''
    return 1
  fi
  for key in "${capacity_keys[@]}"; do
    value=$(profile_value "$key" "$memory_line")
    if [[ ! "$value" =~ ^[0-9]+$ ]]; then
      printf 'error: malformed retained-memory profile field %s: %s\n' \
        "$key" "$memory_line" >&2
      kill -TERM "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      active_pid=''
      return 1
    fi
    capacity_fields+=("$value")
  done

  if ((history_edits > 0)); then
    history_complete_line=''
    for attempt in {1..6000}; do
      history_complete_line=$(rg -m 1 'op=history-profile-complete' "$log" || true)
      if [[ -n "$history_complete_line" ]]; then
        break
      fi
      local history_abort_line
      history_abort_line=$(rg -m 1 'op=history-aborted' "$log" || true)
      if [[ -n "$history_abort_line" ]]; then
        cat "$log" >&2
        kill -TERM "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        active_pid=''
        printf 'error: history profile failed for %s sample %s: %s\n' \
          "$name" "$sample" "$history_abort_line" >&2
        return 1
      fi
      if ! kill -0 "$pid" 2>/dev/null ||
         [[ "$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true)" == Z ]]; then
        cat "$log" >&2
        wait "$pid" 2>/dev/null || true
        active_pid=''
        printf 'error: editor exited before history profile completed for %s sample %s\n' \
          "$name" "$sample" >&2
        return 1
      fi
      sleep 0.025
    done
    if [[ -z "$history_complete_line" ]]; then
      cat "$log" >&2
      kill -TERM "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      active_pid=''
      printf 'error: history profile timed out for %s sample %s\n' \
        "$name" "$sample" >&2
      return 1
    fi
    local completed_edits completed_pattern
    completed_edits=$(profile_value edits "$history_complete_line")
    completed_pattern=$(sed -n 's/.* pattern=\([^ ]*\).*/\1/p' \
      <<<"$history_complete_line")
    if [[ "$completed_edits" != "$history_edits" ||
          "$completed_pattern" != "$history_pattern" ]]; then
      cat "$log" >&2
      kill -TERM "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      active_pid=''
      printf 'error: history profile completion did not match request: %s\n' \
        "$history_complete_line" >&2
      return 1
    fi

    for history_stage in before-edits after-edits after-undo after-redo; do
      process_line=$(rg -m 1 \
        "op=process-memory stage=history-$history_stage " "$log" || true)
      tracked_line=$(rg -m 1 \
        "op=retained-memory stage=history-$history_stage " "$log" || true)
      if [[ -z "$process_line" || -z "$tracked_line" ]]; then
        cat "$log" >&2
        kill -TERM "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        active_pid=''
        printf 'error: incomplete history memory snapshot for %s sample %s stage %s\n' \
          "$name" "$sample" "$history_stage" >&2
        return 1
      fi
      local stage_fields=()
      for key in rss_kib pss_kib private_kib vmhwm_kib; do
        value=$(profile_value "$key" "$process_line")
        if [[ ! "$value" =~ ^[0-9]+$ ]]; then
          printf 'error: malformed process memory field %s: %s\n' \
            "$key" "$process_line" >&2
          kill -TERM "$pid" 2>/dev/null || true
          wait "$pid" 2>/dev/null || true
          active_pid=''
          return 1
        fi
        stage_fields+=("$value")
      done
      if [[ $(profile_value success "$process_line") != 1 ]]; then
        printf 'error: process memory snapshot failed for %s sample %s stage %s: %s\n' \
          "$name" "$sample" "$history_stage" "$process_line" >&2
        kill -TERM "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        active_pid=''
        return 1
      fi
      for key in total_capacity_bytes path_string_capacity_bytes \
                 sparse_index_capacity_bytes bidi_analysis_capacity_bytes \
                 bidi_visual_index_capacity_bytes \
                 inserted_text_capacity_bytes piece_descriptor_capacity_bytes \
                 history_capacity_bytes viewport_line_storage_capacity_bytes \
                 viewport_bidi_run_capacity_bytes \
                 viewport_bidi_navigation_capacity_bytes \
                 viewport_line_text_capacity_bytes \
                 viewport_shaping_context_capacity_bytes \
                 viewport_text_capacity_bytes pending_edit_text_capacity_bytes; do
        value=$(profile_value "$key" "$tracked_line")
        if [[ ! "$value" =~ ^[0-9]+$ ]]; then
          printf 'error: malformed retained-memory field %s: %s\n' \
            "$key" "$tracked_line" >&2
          kill -TERM "$pid" 2>/dev/null || true
          wait "$pid" 2>/dev/null || true
          active_pid=''
          return 1
        fi
        stage_fields+=("$value")
      done
      printf '%s\t%s\thistory-%s' "$name" "$sample" "$history_stage" \
        >> "$output_dir/history-samples.tsv"
      for value in "${stage_fields[@]}"; do
        printf '\t%s' "$value" >> "$output_dir/history-samples.tsv"
      done
      printf '\n' >> "$output_dir/history-samples.tsv"
    done
    history_tracked_line=$(rg -m 1 \
      'op=retained-memory stage=history-after-redo ' "$log")
    capacity_fields=()
    for key in "${capacity_keys[@]}"; do
      value=$(profile_value "$key" "$history_tracked_line")
      if [[ ! "$value" =~ ^[0-9]+$ ]]; then
        printf 'error: malformed final history memory field %s: %s\n' \
          "$key" "$history_tracked_line" >&2
        kill -TERM "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        active_pid=''
        return 1
      fi
      capacity_fields+=("$value")
    done
  fi

  sleep "$settle_seconds"
  memory=$(capture_memory "$pid")
  stop_editor "$pid"
  active_pid=''
  local lifetime_memory
  lifetime_memory=$(read_memory_sampler_summary "$process_memory")
  printf 'document\t%s\t%s\t%s\t%s\t%s\t%s' \
    "$name" "$sample" "$memory" "$elapsed" "$first_view_elapsed" \
    "$source_bytes" >> "$output_dir/samples.tsv"
  for value in "${capacity_fields[@]}"; do
    printf '\t%s' "$value" >> "$output_dir/samples.tsv"
  done
  printf '\t%s\n' "$lifetime_memory" >> "$output_dir/samples.tsv"
  if ((history_edits > 0)); then
    local -a settled_memory_fields=()
    IFS=$'\t' read -r -a settled_memory_fields <<< "$memory"
    printf '%s\t%s\thistory-after-redo-settled' "$name" "$sample" \
      >> "$output_dir/history-samples.tsv"
    for value in "${settled_memory_fields[@]}"; do
      printf '\t%s' "$value" >> "$output_dir/history-samples.tsv"
    done
    for key in total_capacity_bytes path_string_capacity_bytes \
               sparse_index_capacity_bytes bidi_analysis_capacity_bytes \
               bidi_visual_index_capacity_bytes \
               inserted_text_capacity_bytes piece_descriptor_capacity_bytes \
               history_capacity_bytes viewport_line_storage_capacity_bytes \
               viewport_bidi_run_capacity_bytes \
               viewport_bidi_navigation_capacity_bytes \
               viewport_line_text_capacity_bytes \
               viewport_shaping_context_capacity_bytes \
               viewport_text_capacity_bytes pending_edit_text_capacity_bytes; do
      value=$(profile_value "$key" "$history_tracked_line")
      printf '\t%s' "$value" >> "$output_dir/history-samples.tsv"
    done
    printf '\n' >> "$output_dir/history-samples.tsv"
  fi
  printf 'sample %s %s: %s\n' "$name" "$sample" "$profile_line"
}

baseline_fixture=$(mktemp "$output_dir/.empty-document.XXXXXX")
printf 'baseline=opened empty regular file\nsettle_seconds=%s\n' \
  "$settle_seconds" > "$output_dir/profile-notes.txt"
printf 'memory_sample_interval_ms=%s\n' "$memory_sample_interval_ms" \
  >> "$output_dir/profile-notes.txt"
printf 'memory_sample_scope=periodic process-lifetime samples; RSS/PSS/private peaks may miss short transients\n' \
  >> "$output_dir/profile-notes.txt"
printf 'sample_order=alternates empty-document-first and fixture-first per sample\n' \
  >> "$output_dir/profile-notes.txt"
if ((history_edits > 0)); then
  printf 'history_edits=%s; each profile edits, undoes, and redoes this many operations\n' \
    "$history_edits" >> "$output_dir/profile-notes.txt"
  printf 'history_edit_bytes=%s; bytes inserted per edit operation\n' \
    "$history_edit_bytes" >> "$output_dir/profile-notes.txt"
  printf 'history_pattern=%s; mixed cycles insert, replace, and delete one byte at the active viewport caret\n' \
    "$history_pattern" >> "$output_dir/profile-notes.txt"
fi
printf 'Measuring %s empty-document baselines (settle %s s)\n' \
  "$samples" "$settle_seconds"
for ((sample = 1; sample <= samples; ++sample)); do
  if ((sample % 2 == 1)); then
    measure_empty_document "$sample"
    for fixture in "${fixtures[@]}"; do
      measure_fixture "$fixture" "$sample"
    done
  else
    for fixture in "${fixtures[@]}"; do
      measure_fixture "$fixture" "$sample"
    done
    measure_empty_document "$sample"
  fi
done

python3 "$memory_summary_script" \
  "$output_dir/samples.tsv" "$output_dir/summary.txt"

if ((history_edits > 0)); then
  "$workspace_root/scripts/summarize-large-document-history-memory.py" \
    "$output_dir/history-samples.tsv" "$output_dir/samples.tsv" \
    "$output_dir/history-summary.txt" "$history_edits" "$history_edit_bytes" \
    "$history_pattern"
fi
