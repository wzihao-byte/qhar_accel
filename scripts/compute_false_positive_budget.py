#!/usr/bin/env python3
"""Compute a customer-domain false-positive budget from prediction CSV files."""

from __future__ import annotations

import argparse
import csv
import json
import math
from pathlib import Path


def _parse_int_set(raw: str) -> set[int]:
    if not raw.strip():
        return set()
    return {int(part.strip()) for part in raw.split(",") if part.strip()}


def _parse_float_list(raw: str) -> list[float]:
    values = [float(part.strip()) for part in raw.split(",") if part.strip()]
    if not values:
        raise ValueError("at least one threshold is required")
    return values


def _softmax_confidence(logits: list[float]) -> float:
    if not logits:
        return 1.0
    max_logit = max(logits)
    exps = [math.exp(value - max_logit) for value in logits]
    denom = sum(exps)
    return max(exps) / denom if denom else 0.0


def _logit_columns(fieldnames: list[str]) -> list[str]:
    plain = [name for name in fieldnames if name.startswith("logit_")]
    int8 = [name for name in fieldnames if name.startswith("int8_logit_") and not name.startswith("int8_logit_q_")]
    return plain or int8


def _prediction_column(fieldnames: list[str]) -> str:
    for candidate in ("prediction", "int8_prediction", "fp32_prediction"):
        if candidate in fieldnames:
            return candidate
    raise ValueError("CSV must contain prediction, int8_prediction, or fp32_prediction")


def _read_rows(path: Path) -> tuple[list[dict[str, str]], list[str], str, list[str]]:
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        fieldnames = reader.fieldnames or []
        if "label" not in fieldnames:
            raise ValueError("CSV must contain a label column")
        pred_col = _prediction_column(fieldnames)
        logit_cols = _logit_columns(fieldnames)
        rows = list(reader)
    return rows, fieldnames, pred_col, logit_cols


def _segments(flags: list[bool]) -> int:
    count = 0
    active = False
    for flag in flags:
        if flag and not active:
            count += 1
            active = True
        elif not flag:
            active = False
    return count


def _debounce(flags: list[bool], debounce_windows: int) -> list[bool]:
    if debounce_windows <= 1:
        return flags[:]
    out: list[bool] = []
    run = 0
    for flag in flags:
        run = run + 1 if flag else 0
        out.append(run >= debounce_windows)
    return out


def _evaluate_threshold(
    rows: list[dict[str, str]],
    pred_col: str,
    logit_cols: list[str],
    negative_labels: set[int],
    threshold: float,
    window_sec: float,
    debounce_windows: int,
) -> dict[str, float | int]:
    neg_flags: list[bool] = []
    fp_flags: list[bool] = []

    total = 0
    negative_windows = 0
    positive_windows = 0
    suppressed_low_conf = 0

    for row in rows:
        total += 1
        label = int(row["label"])
        prediction = int(row[pred_col])
        logits = [float(row[name]) for name in logit_cols if row.get(name, "") != ""]
        confidence = _softmax_confidence(logits)
        is_negative = label in negative_labels
        predicts_event = prediction not in negative_labels and confidence >= threshold
        if confidence < threshold:
            suppressed_low_conf += 1
        if is_negative:
            negative_windows += 1
        else:
            positive_windows += 1
        neg_flags.append(is_negative)
        fp_flags.append(is_negative and predicts_event)

    debounced_fp_flags = _debounce(fp_flags, debounce_windows)
    neg_minutes = (negative_windows * window_sec) / 60.0 if window_sec > 0 else 0.0
    fp_windows = sum(fp_flags)
    debounced_fp_windows = sum(debounced_fp_flags)

    return {
        "threshold": threshold,
        "total_windows": total,
        "negative_windows": negative_windows,
        "positive_windows": positive_windows,
        "false_positive_windows": fp_windows,
        "false_positive_segments": _segments(fp_flags),
        "debounced_false_positive_windows": debounced_fp_windows,
        "debounced_false_positive_segments": _segments(debounced_fp_flags),
        "fp_per_min": fp_windows / neg_minutes if neg_minutes else 0.0,
        "fp_per_hour": (fp_windows / neg_minutes * 60.0) if neg_minutes else 0.0,
        "debounced_fp_per_hour": (debounced_fp_windows / neg_minutes * 60.0) if neg_minutes else 0.0,
        "suppressed_low_conf_windows": suppressed_low_conf,
    }


def _write_markdown(
    path: Path,
    *,
    input_csv: Path,
    negative_labels: set[int],
    window_sec: float,
    debounce_windows: int,
    rows: list[dict[str, float | int]],
) -> None:
    lines = [
        "<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->",
        "",
        "# False-Positive Budget Report",
        "",
        "This report is generated from prediction CSV output and is intended as a",
        "customer-domain evaluation template. Existing benchmark output may be used",
        "as a dry run, but it does not establish field performance.",
        "",
        "## Inputs",
        "",
        f"- Input CSV: `{input_csv.as_posix()}`",
        f"- Negative / no-activity labels: `{','.join(str(x) for x in sorted(negative_labels))}`",
        f"- Window duration assumption: `{window_sec:g}` seconds",
        f"- Debounce requirement: `{debounce_windows}` consecutive false-positive windows",
        "",
        "## Threshold Sweep",
        "",
        "| Threshold | Total windows | Negative windows | FP windows | FP segments | FP/hour | Debounced FP windows | Debounced FP segments | Debounced FP/hour |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for row in rows:
        lines.append(
            "| {threshold:.3f} | {total_windows} | {negative_windows} | "
            "{false_positive_windows} | {false_positive_segments} | {fp_per_hour:.3f} | "
            "{debounced_false_positive_windows} | {debounced_false_positive_segments} | "
            "{debounced_fp_per_hour:.3f} |".format(**row)
        )
    lines.extend(
        [
            "",
            "## Interpretation Boundary",
            "",
            "- This is a window-level budget unless the customer provides event IDs or",
            "  timestamped activity intervals.",
            "- FP/hour is computed only over windows whose true label is in the configured",
            "  negative/no-activity label set.",
            "- Detection latency is not reported here because benchmark prediction CSVs do",
            "  not encode event start/stop times.",
            "- Customer-domain claims require customer CSI collection, documented splits,",
            "  unknown/no-activity cases, and a signed data/SOW boundary.",
            "",
            "## Required Customer Pilot Additions",
            "",
            "- timestamp or window start time",
            "- event ID and event start/end annotations",
            "- room/device/user/session split columns",
            "- no-activity and unknown labels from the customer environment",
            "- agreed FP/hour and debounce acceptance thresholds",
            "",
        ]
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--predictions", required=True, type=Path)
    parser.add_argument("--negative-labels", default="7", help="comma-separated labels treated as no-activity/unknown")
    parser.add_argument("--thresholds", default="0.0,0.5,0.7,0.9")
    parser.add_argument("--window-sec", type=float, default=1.0)
    parser.add_argument("--debounce-windows", type=int, default=3)
    parser.add_argument("--markdown-out", type=Path, default=Path("reports/false_positive_budget.md"))
    parser.add_argument("--json-out", type=Path, default=Path("reports/false_positive_budget.json"))
    args = parser.parse_args()

    rows, _fieldnames, pred_col, logit_cols = _read_rows(args.predictions)
    negative_labels = _parse_int_set(args.negative_labels)
    thresholds = _parse_float_list(args.thresholds)
    results = [
        _evaluate_threshold(
            rows,
            pred_col,
            logit_cols,
            negative_labels,
            threshold,
            args.window_sec,
            args.debounce_windows,
        )
        for threshold in thresholds
    ]

    args.json_out.parent.mkdir(parents=True, exist_ok=True)
    args.json_out.write_text(json.dumps(results, indent=2), encoding="utf-8")
    _write_markdown(
        args.markdown_out,
        input_csv=args.predictions,
        negative_labels=negative_labels,
        window_sec=args.window_sec,
        debounce_windows=args.debounce_windows,
        rows=results,
    )
    print(f"[OK] wrote {args.markdown_out}")
    print(f"[OK] wrote {args.json_out}")


if __name__ == "__main__":
    main()
