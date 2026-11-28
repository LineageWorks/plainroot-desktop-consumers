#!/usr/bin/env python3
"""Summarize paired editor memory samples and retained capacities."""

from __future__ import annotations

import csv
import math
import pathlib
import sys


FLOAT_FIELDS = {
    "index_ms",
    "first_view_ms",
    "lifetime_interval_ms",
    "lifetime_duration_ms",
}
LIFETIME_PEAK_FIELDS = (
    "lifetime_rss_peak_kib",
    "lifetime_pss_peak_kib",
    "lifetime_private_peak_kib",
    "lifetime_vmhwm_peak_kib",
)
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


def percentile(items: list[int | float], percent: int) -> int | float:
    rank = max(1, math.ceil(len(items) * percent / 100))
    return items[rank - 1]


def profile(items: list[int | float]) -> str:
    return (
        f"p50={percentile(items, 50)} p95={percentile(items, 95)} "
        f"p99={percentile(items, 99)} max={max(items)}"
    )


def main() -> int:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} SAMPLES_TSV SUMMARY_TXT", file=sys.stderr)
        return 2

    source = pathlib.Path(sys.argv[1])
    target = pathlib.Path(sys.argv[2])
    with source.open(newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    if not rows:
        print(f"error: no memory samples in {source}", file=sys.stderr)
        return 1

    def values(kind: str, fixture: str, key: str) -> list[int | float]:
        convert = float if key in FLOAT_FIELDS else int
        return sorted(
            convert(row[key]) for row in rows
            if row["kind"] == kind and row["fixture"] == fixture
        )

    baseline_rows = [row for row in rows if row["kind"] == "baseline"]
    baseline_private = sorted(int(row["private_kib"]) for row in baseline_rows)
    baseline_pss = sorted(int(row["pss_kib"]) for row in baseline_rows)
    baseline_by_sample = {
        int(row["sample"]): int(row["private_kib"]) for row in baseline_rows
    }
    baseline_pss_by_sample = {
        int(row["sample"]): int(row["pss_kib"]) for row in baseline_rows
    }
    baseline_hwm = values("baseline", "empty-document", "vmhwm_kib")
    baseline_lifetime_by_sample = {
        int(row["sample"]): {
            key: int(row[key]) for key in LIFETIME_PEAK_FIELDS
        }
        for row in baseline_rows
    }
    lines = [
        f"empty_document_baseline samples={len(baseline_private)} "
        f"private_kib {profile(baseline_private)} "
        f"pss_kib {profile(baseline_pss)} "
        f"vmhwm_kib {profile(baseline_hwm)}"
    ]
    for field in LIFETIME_PEAK_FIELDS:
        baseline_peaks = values("baseline", "empty-document", field)
        lines.append(f"empty_document_{field} sampled {profile(baseline_peaks)}")
    baseline_lifetime_samples = values(
        "baseline", "empty-document", "lifetime_samples"
    )
    baseline_lifetime_interval = values(
        "baseline", "empty-document", "lifetime_interval_ms"
    )
    baseline_lifetime_duration = values(
        "baseline", "empty-document", "lifetime_duration_ms"
    )
    lines.append(
        "empty_document_lifetime_sampling "
        f"samples {profile(baseline_lifetime_samples)} "
        f"interval_ms {profile(baseline_lifetime_interval)} "
        f"duration_ms {profile(baseline_lifetime_duration)}"
    )

    fixtures = sorted(
        {row["fixture"] for row in rows if row["kind"] == "document"}
    )
    for fixture in fixtures:
        document_rows = [
            row for row in rows
            if row["kind"] == "document" and row["fixture"] == fixture
        ]
        private = values("document", fixture, "private_kib")
        private_delta = sorted(
            int(row["private_kib"]) - baseline_by_sample[int(row["sample"])]
            for row in document_rows
        )
        pss = values("document", fixture, "pss_kib")
        pss_delta = sorted(
            int(row["pss_kib"]) - baseline_pss_by_sample[int(row["sample"])]
            for row in document_rows
        )
        hwm = values("document", fixture, "vmhwm_kib")
        index_ms = values("document", fixture, "index_ms")
        first_view_ms = values("document", fixture, "first_view_ms")
        lines.append(
            f"{fixture} samples={len(private)} "
            f"paired_private_delta_kib {profile(private_delta)} "
            f"paired_pss_delta_kib {profile(pss_delta)} "
            f"private_kib {profile(private)} pss_kib {profile(pss)} "
            f"vmhwm_kib {profile(hwm)} index_ms {profile(index_ms)} "
            f"first_view_ms {profile(first_view_ms)}"
        )
        for field in LIFETIME_PEAK_FIELDS:
            peaks = values("document", fixture, field)
            paired_delta = sorted(
                int(row[field]) - baseline_lifetime_by_sample[int(row["sample"])][field]
                for row in document_rows
            )
            lines.append(
                f"{fixture} paired_{field}_delta sampled {profile(paired_delta)}"
            )
            lines.append(f"{fixture} {field} sampled {profile(peaks)}")
        lines.append(
            f"{fixture} lifetime_sampling "
            f"samples {profile(values('document', fixture, 'lifetime_samples'))} "
            f"interval_ms {profile(values('document', fixture, 'lifetime_interval_ms'))} "
            f"duration_ms {profile(values('document', fixture, 'lifetime_duration_ms'))}"
        )
        lines.append(
            f"{fixture} retained-capacities " + " ".join(
                f"{key} {profile(values('document', fixture, key))}"
                for key in CAPACITY_FIELDS
            )
        )

    target.write_text("\n".join(lines) + "\n")
    print(target.read_text(), end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
