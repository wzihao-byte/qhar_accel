"""Aggregate multi-seed UT-HAR results for TinyCSIConvNet and HWTcnCSI.

The multi-seed launcher (``scripts/run_ut_har_multiseed_compare.ps1``) writes
per-seed FP32 and INT8 artifacts under::

    reports/multiseed/<model_dir>/seed_<seed>/fp32/
    reports/multiseed/<model_dir>/seed_<seed>/int8/

This script reads the per-seed JSON files and writes mean/std summaries to
``reports/comparison/ut_har_multiseed_summary.{csv,md,json}``. Missing per-seed
files are reported instead of crashing so the aggregator can be re-run as more
seeds become available.
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import re
from pathlib import Path
from typing import Any, Iterable


COLUMNS = [
    "model",
    "precision",
    "seeds",
    "accuracy_mean",
    "accuracy_std",
    "macro_f1_mean",
    "macro_f1_std",
    "prediction_agreement_mean",
    "prediction_agreement_std",
    "mean_abs_logit_error_mean",
    "mean_abs_logit_error_std",
    "max_abs_logit_error_mean",
    "max_abs_logit_error_std",
    "params",
    "estimated_macs",
    "notes",
]


MODEL_SPECS = [
    {
        "key": "tiny_csi_cnn",
        "model": "TinyCSIConvNet",
        "config": "configs/ut_har_tiny_csi_cnn.yaml",
        "model_dir": "ut_har_tiny_csi_cnn",
    },
    {
        "key": "hw_tcn_csi",
        "model": "HWTcnCSI",
        "config": "configs/ut_har_hw_tcn_csi.yaml",
        "model_dir": "ut_har_hw_tcn_csi",
    },
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Aggregate multi-seed UT-HAR results.")
    parser.add_argument(
        "--seeds",
        type=str,
        default="42,52,62",
        help="Comma-separated list of seeds to aggregate.",
    )
    parser.add_argument(
        "--multiseed_root",
        type=str,
        default="reports/multiseed",
        help="Root directory holding per-model and per-seed result folders.",
    )
    parser.add_argument(
        "--out_dir",
        type=str,
        default="reports/comparison",
        help="Directory for the aggregated summary files.",
    )
    parser.add_argument(
        "--models",
        type=str,
        default="tiny_csi_cnn,hw_tcn_csi",
        help="Comma-separated model keys to aggregate: tiny_csi_cnn, hw_tcn_csi.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    seeds = [int(token.strip()) for token in str(args.seeds).split(",") if token.strip()]
    if not seeds:
        raise ValueError("--seeds must contain at least one integer seed.")
    requested_models = {
        token.strip()
        for token in str(args.models).split(",")
        if token.strip()
    }
    known_models = {spec["key"] for spec in MODEL_SPECS}
    unknown_models = sorted(requested_models - known_models)
    if unknown_models:
        raise ValueError(
            f"Unknown --models entries: {', '.join(unknown_models)}. "
            f"Supported: {', '.join(sorted(known_models))}."
        )

    project = project_root()
    multiseed_root = (project / args.multiseed_root).resolve()
    out_dir = (project / args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    rows: list[dict[str, Any]] = []
    json_summary: dict[str, Any] = {
        "seeds_requested": seeds,
        "models_requested": sorted(requested_models),
        "multiseed_root": str(multiseed_root),
        "models": {},
    }

    for spec in MODEL_SPECS:
        if spec["key"] not in requested_models:
            continue
        model_stats = model_complexity(project / spec["config"])

        fp32_per_seed: list[dict[str, Any]] = []
        int8_per_seed: list[dict[str, Any]] = []
        agreement_per_seed: list[dict[str, Any]] = []

        for seed in seeds:
            seed_dir = multiseed_root / spec["model_dir"] / f"seed_{seed}"
            fp32_test_path = seed_dir / "fp32" / "test_metrics.json"
            int8_test_path = seed_dir / "int8" / "int8_test_metrics.json"
            agreement_path = seed_dir / "int8" / "fp32_vs_int8_summary.json"

            fp32_metrics = read_json_or_none(fp32_test_path)
            int8_metrics = read_json_or_none(int8_test_path)
            agreement = read_json_or_none(agreement_path)

            fp32_per_seed.append(
                {
                    "seed": seed,
                    "path": str(fp32_test_path),
                    "available": fp32_metrics is not None,
                    "accuracy": _safe_float(fp32_metrics, "accuracy") if fp32_metrics else None,
                    "macro_f1": _safe_float(fp32_metrics, "macro_f1") if fp32_metrics else None,
                }
            )
            int8_per_seed.append(
                {
                    "seed": seed,
                    "path": str(int8_test_path),
                    "available": int8_metrics is not None,
                    "accuracy": _safe_float(int8_metrics, "accuracy") if int8_metrics else None,
                    "macro_f1": _safe_float(int8_metrics, "macro_f1") if int8_metrics else None,
                }
            )
            agreement_per_seed.append(
                {
                    "seed": seed,
                    "path": str(agreement_path),
                    "available": agreement is not None,
                    "prediction_agreement": _safe_float(agreement, "prediction_agreement")
                    if agreement
                    else None,
                    "mean_abs_logit_error": _safe_float(agreement, "mean_abs_logit_error")
                    if agreement
                    else None,
                    "max_abs_logit_error": _safe_float(agreement, "max_abs_logit_error")
                    if agreement
                    else None,
                }
            )

        fp32_row = build_row(
            model_name=spec["model"],
            precision="FP32",
            per_seed_metrics=fp32_per_seed,
            agreement_per_seed=None,
            model_stats=model_stats,
        )
        int8_row = build_row(
            model_name=spec["model"],
            precision="INT8 PTQ",
            per_seed_metrics=int8_per_seed,
            agreement_per_seed=agreement_per_seed,
            model_stats=model_stats,
        )
        rows.extend([fp32_row, int8_row])

        json_summary["models"][spec["model"]] = {
            "config": spec["config"],
            "params": model_stats["params"],
            "estimated_macs": model_stats["estimated_macs"],
            "fp32_per_seed": fp32_per_seed,
            "int8_per_seed": int8_per_seed,
            "agreement_per_seed": agreement_per_seed,
            "fp32_summary": fp32_row,
            "int8_summary": int8_row,
        }

    write_csv(out_dir / "ut_har_multiseed_summary.csv", rows)
    write_markdown(out_dir / "ut_har_multiseed_summary.md", rows, seeds)
    json_summary["rows"] = rows
    write_json(out_dir / "ut_har_multiseed_summary.json", json_summary)

    print(f"Wrote {out_dir / 'ut_har_multiseed_summary.csv'}")
    print(f"Wrote {out_dir / 'ut_har_multiseed_summary.md'}")
    print(f"Wrote {out_dir / 'ut_har_multiseed_summary.json'}")


def build_row(
    model_name: str,
    precision: str,
    per_seed_metrics: list[dict[str, Any]],
    agreement_per_seed: list[dict[str, Any]] | None,
    model_stats: dict[str, str],
) -> dict[str, Any]:
    available_seeds = [
        int(item["seed"]) for item in per_seed_metrics if item.get("available")
    ]
    accuracies = [
        float(item["accuracy"])
        for item in per_seed_metrics
        if item.get("available") and item.get("accuracy") is not None
    ]
    macro_f1s = [
        float(item["macro_f1"])
        for item in per_seed_metrics
        if item.get("available") and item.get("macro_f1") is not None
    ]

    accuracy_mean, accuracy_std = mean_std(accuracies)
    macro_f1_mean, macro_f1_std = mean_std(macro_f1s)

    prediction_agreement_mean = ""
    prediction_agreement_std = ""
    mean_abs_logit_error_mean = ""
    mean_abs_logit_error_std = ""
    max_abs_logit_error_mean = ""
    max_abs_logit_error_std = ""

    notes_parts: list[str] = []
    missing = [str(item["seed"]) for item in per_seed_metrics if not item.get("available")]
    if missing:
        notes_parts.append("missing seeds: " + ",".join(missing))

    if agreement_per_seed is not None:
        agreements = [
            float(item["prediction_agreement"])
            for item in agreement_per_seed
            if item.get("available") and item.get("prediction_agreement") is not None
        ]
        mean_abs = [
            float(item["mean_abs_logit_error"])
            for item in agreement_per_seed
            if item.get("available") and item.get("mean_abs_logit_error") is not None
        ]
        max_abs = [
            float(item["max_abs_logit_error"])
            for item in agreement_per_seed
            if item.get("available") and item.get("max_abs_logit_error") is not None
        ]
        if agreements:
            prediction_agreement_mean, prediction_agreement_std = format_mean_std(*mean_std(agreements))
        if mean_abs:
            mean_abs_logit_error_mean, mean_abs_logit_error_std = format_mean_std(*mean_std(mean_abs))
        if max_abs:
            max_abs_logit_error_mean, max_abs_logit_error_std = format_mean_std(*mean_std(max_abs))

        missing_agreements = [
            str(item["seed"])
            for item in agreement_per_seed
            if not item.get("available")
        ]
        if missing_agreements:
            notes_parts.append("missing summaries: " + ",".join(missing_agreements))

    accuracy_mean_str, accuracy_std_str = format_mean_std(accuracy_mean, accuracy_std)
    macro_f1_mean_str, macro_f1_std_str = format_mean_std(macro_f1_mean, macro_f1_std)

    if not available_seeds:
        notes_parts.append("no available seeds")
    if model_stats["notes"]:
        notes_parts.append(model_stats["notes"])

    return {
        "model": model_name,
        "precision": precision,
        "seeds": ",".join(str(seed) for seed in sorted(available_seeds)) if available_seeds else "MISSING",
        "accuracy_mean": accuracy_mean_str,
        "accuracy_std": accuracy_std_str,
        "macro_f1_mean": macro_f1_mean_str,
        "macro_f1_std": macro_f1_std_str,
        "prediction_agreement_mean": prediction_agreement_mean,
        "prediction_agreement_std": prediction_agreement_std,
        "mean_abs_logit_error_mean": mean_abs_logit_error_mean,
        "mean_abs_logit_error_std": mean_abs_logit_error_std,
        "max_abs_logit_error_mean": max_abs_logit_error_mean,
        "max_abs_logit_error_std": max_abs_logit_error_std,
        "params": model_stats["params"],
        "estimated_macs": model_stats["estimated_macs"],
        "notes": "; ".join(notes_parts) if notes_parts else "available",
    }


def model_complexity(config_path: Path) -> dict[str, str]:
    """Compute parameter and MAC estimates without crashing if Torch is missing."""

    try:
        from .utils import build_model_from_config, load_yaml  # type: ignore
        from .models import count_parameters, estimate_conv1d_macs  # type: ignore

        config = load_yaml(config_path)
        dataset_cfg = config.get("dataset", {})
        model = build_model_from_config(config)
        input_shape = (
            1,
            int(dataset_cfg.get("channels", 90)),
            int(dataset_cfg.get("time_steps", 250)),
        )
        macs = estimate_conv1d_macs(model, input_shape)
        return {
            "params": str(count_parameters(model)),
            "estimated_macs": str(int(macs["total_macs"])),
            "notes": "",
        }
    except Exception as exc:  # pragma: no cover - environmental failure path
        fallback = model_complexity_from_comparison(config_path)
        if fallback is not None:
            fallback["notes"] = (
                "complexity loaded from reports/comparison/ut_har_model_comparison.csv "
                f"after {exc.__class__.__name__}: {exc}"
            )
            return fallback
        return {
            "params": "MISSING",
            "estimated_macs": "MISSING",
            "notes": f"complexity unavailable: {exc.__class__.__name__}: {exc}",
        }


def model_complexity_from_comparison(config_path: Path) -> dict[str, str] | None:
    project = project_root()
    comparison_path = project / "reports" / "comparison" / "ut_har_model_comparison.csv"
    if not comparison_path.exists():
        return None

    model_key = model_key_from_config_text(config_path)
    model_name = {
        "tiny_csi_cnn": "TinyCSIConvNet",
        "hw_tcn_csi": "HWTcnCSI",
    }.get(str(model_key), "")
    if not model_name:
        return None

    with comparison_path.open("r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            if row.get("model") == model_name and row.get("params") and row.get("estimated_macs"):
                return {
                    "params": str(row["params"]),
                    "estimated_macs": str(row["estimated_macs"]),
                    "notes": "",
                }
    return None


def model_key_from_config_text(config_path: Path) -> str:
    try:
        text = config_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""
    model_block = re.search(r"(?ms)^model:\s*\n(?P<body>(?:^[ \t]+.+\n?)*)", text)
    if not model_block:
        return ""
    name_match = re.search(r"(?m)^[ \t]+name:\s*([A-Za-z0-9_]+)\s*$", model_block.group("body"))
    return name_match.group(1) if name_match else ""


def mean_std(values: Iterable[float]) -> tuple[float | None, float | None]:
    items = list(values)
    if not items:
        return None, None
    mean = sum(items) / float(len(items))
    if len(items) <= 1:
        return mean, 0.0
    variance = sum((value - mean) ** 2 for value in items) / float(len(items) - 1)
    return mean, math.sqrt(variance)


def format_mean_std(mean: float | None, std: float | None) -> tuple[str, str]:
    mean_str = "" if mean is None else f"{mean:.4f}"
    std_str = "" if std is None else f"{std:.4f}"
    return mean_str, std_str


def read_json_or_none(path: Path) -> dict[str, Any] | None:
    if not path.exists():
        return None
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS)
        writer.writeheader()
        for row in rows:
            writer.writerow({column: row.get(column, "") for column in COLUMNS})


def write_markdown(path: Path, rows: list[dict[str, Any]], seeds: list[int]) -> None:
    lines = [
        "# UT-HAR Multi-Seed Summary",
        "",
        f"Seeds requested: `{', '.join(str(seed) for seed in seeds)}`.",
        "",
        "Each metric is reported as the mean and sample standard deviation across",
        "the available seeds. Cells marked `MISSING` mean no per-seed result file",
        "was found yet; rerun the launcher with `-Force` to recompute.",
        "",
        "| " + " | ".join(COLUMNS) + " |",
        "| " + " | ".join("---" for _ in COLUMNS) + " |",
    ]
    for row in rows:
        lines.append(
            "| "
            + " | ".join(_markdown_cell(row.get(column, "")) for column in COLUMNS)
            + " |"
        )
    lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def write_json(path: Path, payload: dict[str, Any]) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as f:
        json.dump(payload, f, indent=2, sort_keys=True)
        f.write("\n")


def _markdown_cell(value: Any) -> str:
    text = str(value) if value is not None else ""
    return text.replace("|", "\\|")


def _safe_float(payload: dict[str, Any] | None, key: str) -> float | None:
    if payload is None:
        return None
    raw = payload.get(key)
    if raw is None:
        return None
    try:
        return float(raw)
    except (TypeError, ValueError):
        return None


def project_root() -> Path:
    return Path(__file__).resolve().parents[1]


if __name__ == "__main__":
    main()
