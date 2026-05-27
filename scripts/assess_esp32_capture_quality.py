#!/usr/bin/env python3
"""Assess whether an ESP32-S3 CSI capture is good enough for model work."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from python.datasets.esp32_csi import load_esp32_csi_csv


def _safe_float(value: float) -> float:
    if np.isfinite(value):
        return float(value)
    return 0.0


def _percentile(values: np.ndarray, q: float) -> float:
    if values.size == 0:
        return 0.0
    return _safe_float(float(np.percentile(values, q)))


def assess_capture(
    path: Path,
    *,
    window_frames: int,
    min_fps: float,
    max_gap_multiplier: float,
    max_rssi_std: float,
    min_temporal_std: float,
) -> dict[str, object]:
    recording = load_esp32_csi_csv(path)
    frames = len(recording)
    duration_sec = 0.0
    intervals_ms = np.diff(recording.host_unix_ms.astype(np.float64))
    positive_intervals = intervals_ms[intervals_ms > 0]
    if frames > 1 and positive_intervals.size:
        duration_sec = float((recording.host_unix_ms[-1] - recording.host_unix_ms[0]) / 1000.0)
    fps = frames / duration_sec if duration_sec > 0 else 0.0

    amp = recording.amplitude.astype(np.float32)
    temporal_std_per_subcarrier = np.std(amp, axis=1) if amp.size else np.array([], dtype=np.float32)
    frame_energy = np.mean(amp, axis=0) if amp.size else np.array([], dtype=np.float32)

    median_gap_ms = _percentile(positive_intervals, 50)
    p95_gap_ms = _percentile(positive_intervals, 95)
    max_gap_ms = _percentile(positive_intervals, 100)
    gap_ok = True
    if median_gap_ms > 0:
        gap_ok = p95_gap_ms <= median_gap_ms * max_gap_multiplier

    rssi_std = _safe_float(float(np.std(recording.rssi.astype(np.float32)))) if frames else 0.0
    temporal_std_median = _percentile(temporal_std_per_subcarrier, 50)

    checks = {
        "enough_frames": frames >= window_frames,
        "fps_ok": fps >= min_fps,
        "gap_ok": bool(gap_ok),
        "rssi_stable": rssi_std <= max_rssi_std,
        "nonflat_signal": temporal_std_median >= min_temporal_std,
    }
    decision = "PASS" if all(checks.values()) else "FAIL"

    return {
        "input_csv": str(path),
        "decision": decision,
        "checks": checks,
        "thresholds": {
            "window_frames": window_frames,
            "min_fps": min_fps,
            "max_gap_multiplier": max_gap_multiplier,
            "max_rssi_std": max_rssi_std,
            "min_temporal_std": min_temporal_std,
        },
        "metrics": {
            "frames": frames,
            "duration_sec": _safe_float(duration_sec),
            "fps": _safe_float(fps),
            "num_subcarriers": int(recording.num_subcarriers),
            "rssi_mean": _safe_float(float(np.mean(recording.rssi.astype(np.float32)))) if frames else 0.0,
            "rssi_std": rssi_std,
            "gap_median_ms": median_gap_ms,
            "gap_p95_ms": p95_gap_ms,
            "gap_max_ms": max_gap_ms,
            "amplitude_mean": _safe_float(float(np.mean(amp))) if amp.size else 0.0,
            "amplitude_std": _safe_float(float(np.std(amp))) if amp.size else 0.0,
            "temporal_std_median": temporal_std_median,
            "temporal_std_p10": _percentile(temporal_std_per_subcarrier, 10),
            "temporal_std_p90": _percentile(temporal_std_per_subcarrier, 90),
            "frame_energy_std": _safe_float(float(np.std(frame_energy))) if frame_energy.size else 0.0,
        },
    }


def write_markdown(report: dict[str, object], path: Path) -> None:
    metrics = report["metrics"]
    checks = report["checks"]
    thresholds = report["thresholds"]
    lines = [
        "<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->",
        "",
        "# ESP32-S3 Capture Quality Report",
        "",
        "This report checks whether an ESP32-S3 CSI capture is usable for model",
        "training, replay, or false-positive evaluation. A failed capture-quality",
        "gate means downstream model accuracy is not meaningful yet.",
        "",
        f"- Input CSV: `{report['input_csv']}`",
        f"- Decision: **{report['decision']}**",
        "",
        "## Metrics",
        "",
        "| Metric | Value |",
        "| --- | ---: |",
    ]
    for key, value in metrics.items():
        if isinstance(value, float):
            lines.append(f"| `{key}` | {value:.4f} |")
        else:
            lines.append(f"| `{key}` | {value} |")
    lines.extend(
        [
            "",
            "## Checks",
            "",
            "| Check | Threshold | Result |",
            "| --- | --- | --- |",
            f"| Enough frames | `frames >= {thresholds['window_frames']}` | {'PASS' if checks['enough_frames'] else 'FAIL'} |",
            f"| Sampling rate | `fps >= {thresholds['min_fps']}` | {'PASS' if checks['fps_ok'] else 'FAIL'} |",
            f"| Timestamp gaps | `p95_gap <= median_gap * {thresholds['max_gap_multiplier']}` | {'PASS' if checks['gap_ok'] else 'FAIL'} |",
            f"| RSSI stability | `rssi_std <= {thresholds['max_rssi_std']}` | {'PASS' if checks['rssi_stable'] else 'FAIL'} |",
            f"| Non-flat CSI signal | `temporal_std_median >= {thresholds['min_temporal_std']}` | {'PASS' if checks['nonflat_signal'] else 'FAIL'} |",
            "",
            "## Interpretation",
            "",
            "- PASS does not prove activity-recognition accuracy; it only says the",
            "  recording is worth feeding into adapter/training/evaluation work.",
            "- FAIL means debug capture setup first: traffic, channel, antenna placement,",
            "  distance, board role, timestamp continuity, and label discipline.",
            "- Do not use a failed capture to make customer-domain, false-positive, or",
            "  live-demo claims.",
            "",
        ]
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--markdown-out", type=Path, default=Path("reports/capture/esp32s3_capture_quality.md"))
    parser.add_argument("--json-out", type=Path, default=Path("reports/capture/esp32s3_capture_quality.json"))
    parser.add_argument("--window-frames", type=int, default=250)
    parser.add_argument("--min-fps", type=float, default=20.0)
    parser.add_argument("--max-gap-multiplier", type=float, default=5.0)
    parser.add_argument("--max-rssi-std", type=float, default=12.0)
    parser.add_argument("--min-temporal-std", type=float, default=1.0)
    args = parser.parse_args()

    report = assess_capture(
        args.input,
        window_frames=args.window_frames,
        min_fps=args.min_fps,
        max_gap_multiplier=args.max_gap_multiplier,
        max_rssi_std=args.max_rssi_std,
        min_temporal_std=args.min_temporal_std,
    )
    args.json_out.parent.mkdir(parents=True, exist_ok=True)
    args.json_out.write_text(json.dumps(report, indent=2), encoding="utf-8")
    write_markdown(report, args.markdown_out)
    print(f"[OK] wrote {args.markdown_out}")
    print(f"[OK] wrote {args.json_out}")
    if report["decision"] != "PASS":
        raise SystemExit(2)


if __name__ == "__main__":
    main()
