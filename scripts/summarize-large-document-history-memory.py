#!/usr/bin/env python3
"""Summarize paired process-memory snapshots from editor history profiles."""

import csv
import math
import pathlib
import sys

CAPACITY_FIELDS = (
    "tracked_total_bytes",
    "path_string_capacity_bytes",
    "sparse_index_capacity_bytes",
    "bidi_analysis_capacity_bytes",
    "bidi_visual_index_capacity_bytes",
    "inserted_text_capacity_bytes",
    "piece_descriptor_capacity_bytes",
    "history_capacity_bytes",
    "viewport_line_storage_capacity_bytes",
    "viewport_bidi_run_capacity_bytes",
    "viewport_bidi_navigation_capacity_bytes",
    "viewport_line_text_capacity_bytes",
    "viewport_shaping_context_capacity_bytes",
    "viewport_text_capacity_bytes",
    "pending_edit_text_capacity_bytes",
)


def percentile(values, percent):
    ordered = sorted(values)
    rank = max(1, math.ceil(len(ordered) * percent / 100))
    return ordered[rank - 1]


def profile(values):
    return (f"p50={percentile(values, 50)} p95={percentile(values, 95)} "
            f"p99={percentile(values, 99)} max={max(values)}")


def main():
    if len(sys.argv) != 7:
        print("usage: summarize-large-document-history-memory.py "
              "HISTORY_TSV SAMPLES_TSV OUTPUT EDITS EDIT_BYTES PATTERN",
              file=sys.stderr)
        return 2

    history_path, samples_path, output_path = map(pathlib.Path, sys.argv[1:4])
    edits, edit_bytes, pattern = sys.argv[4:7]
    with history_path.open(newline="") as stream:
        history = list(csv.DictReader(stream, delimiter="\t"))
    with samples_path.open(newline="") as stream:
        samples = list(csv.DictReader(stream, delimiter="\t"))

    baselines = {int(row["sample"]): row for row in samples
                 if row["kind"] == "baseline"}
    stages = ("history-before-edits", "history-after-edits",
              "history-after-undo", "history-after-redo",
              "history-after-redo-settled")
    fixtures = sorted({row["fixture"] for row in history})
    lines = [f"history_profile edits={edits} edit_bytes={edit_bytes} "
             f"pattern={pattern}"]

    for fixture in fixtures:
        fixture_rows = [row for row in history if row["fixture"] == fixture]
        by_sample_stage = {(int(row["sample"]), row["stage"]): row
                           for row in fixture_rows}
        sample_count = len({row["sample"] for row in fixture_rows})
        lines.append(f"{fixture} samples={sample_count}")

        for stage in stages:
            stage_rows = [row for row in fixture_rows if row["stage"] == stage]
            if not stage_rows:
                continue

            for field in ("rss_kib", "pss_kib", "private_kib", "vmhwm_kib",
                          *CAPACITY_FIELDS):
                values = [int(row[field]) for row in stage_rows]
                lines.append(f"  {stage} {field} {profile(values)}")

            paired_private = []
            paired_pss = []
            within_private = []
            within_hwm = []
            for row in stage_rows:
                sample = int(row["sample"])
                baseline = baselines.get(sample)
                before = by_sample_stage.get((sample, "history-before-edits"))
                if baseline is not None:
                    paired_private.append(
                        int(row["private_kib"]) - int(baseline["private_kib"]))
                    paired_pss.append(
                        int(row["pss_kib"]) - int(baseline["pss_kib"]))
                if before is not None:
                    within_private.append(
                        int(row["private_kib"]) - int(before["private_kib"]))
                    within_hwm.append(
                        int(row["vmhwm_kib"]) - int(before["vmhwm_kib"]))

            if paired_private:
                lines.append(f"  {stage} paired_empty_private_delta_kib "
                             f"{profile(paired_private)}")
                lines.append(f"  {stage} paired_empty_pss_delta_kib "
                             f"{profile(paired_pss)}")
            if within_private:
                lines.append(f"  {stage} delta_from_before_edits_private_kib "
                             f"{profile(within_private)}")
                lines.append(f"  {stage} delta_from_before_edits_vmhwm_kib "
                             f"{profile(within_hwm)}")

    output_path.write_text("\n".join(lines) + "\n")
    print(output_path.read_text(), end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
