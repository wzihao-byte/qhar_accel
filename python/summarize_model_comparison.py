from __future__ import annotations

import csv
import json
from pathlib import Path
from typing import Any

from .models import count_parameters, estimate_conv1d_macs
from .utils import build_model_from_config, ensure_dir, load_yaml, project_root


COLUMNS = [
    "model",
    "precision",
    "split",
    "accuracy",
    "macro_f1",
    "params",
    "estimated_macs",
    "prediction_agreement",
    "mean_abs_logit_error",
    "max_abs_logit_error",
    "notes",
]


MODEL_SPECS = [
    {
        "model": "TinyCSIConvNet",
        "config": "configs/ut_har_tiny_csi_cnn.yaml",
        "fp32_metrics": "reports/accuracy/ut_har_tiny_csi_cnn_fp32/test_metrics.json",
        "int8_metrics": "reports/quantization/ut_har_tiny_csi_cnn_int8/int8_test_metrics.json",
        "int8_summary": "reports/quantization/ut_har_tiny_csi_cnn_int8/fp32_vs_int8_summary.json",
    },
    {
        "model": "HWTcnCSI",
        "config": "configs/ut_har_hw_tcn_csi.yaml",
        "fp32_metrics": "reports/accuracy/ut_har_hw_tcn_csi_fp32/test_metrics.json",
        "int8_metrics": "reports/quantization/ut_har_hw_tcn_csi_int8/int8_test_metrics.json",
        "int8_summary": "reports/quantization/ut_har_hw_tcn_csi_int8/fp32_vs_int8_summary.json",
    },
]


def main() -> None:
    root = project_root()
    rows: list[dict[str, Any]] = []

    for spec in MODEL_SPECS:
        model_stats = model_complexity(root / spec["config"])
        rows.append(
            build_metric_row(
                root=root,
                spec=spec,
                precision="FP32",
                metrics_path=root / spec["fp32_metrics"],
                summary_path=None,
                model_stats=model_stats,
            )
        )
        rows.append(
            build_metric_row(
                root=root,
                spec=spec,
                precision="INT8 PTQ",
                metrics_path=root / spec["int8_metrics"],
                summary_path=root / spec["int8_summary"],
                model_stats=model_stats,
            )
        )

    out_dir = ensure_dir(root / "reports" / "comparison")
    write_csv(out_dir / "ut_har_model_comparison.csv", rows)
    write_markdown(out_dir / "ut_har_model_comparison.md", rows)
    print(f"Wrote {out_dir / 'ut_har_model_comparison.csv'}")
    print(f"Wrote {out_dir / 'ut_har_model_comparison.md'}")


def build_metric_row(
    root: Path,
    spec: dict[str, str],
    precision: str,
    metrics_path: Path,
    summary_path: Path | None,
    model_stats: dict[str, str],
) -> dict[str, Any]:
    row = {
        "model": spec["model"],
        "precision": precision,
        "split": "test",
        "accuracy": "",
        "macro_f1": "",
        "params": model_stats["params"],
        "estimated_macs": model_stats["estimated_macs"],
        "prediction_agreement": "",
        "mean_abs_logit_error": "",
        "max_abs_logit_error": "",
        "notes": "",
    }

    metrics = read_json_or_none(metrics_path)
    if metrics is None:
        row["accuracy"] = "MISSING"
        row["macro_f1"] = "MISSING"
        row["notes"] = f"MISSING: {relative_to_root(metrics_path, root)}"
    else:
        row["split"] = str(metrics.get("split", "test"))
        row["accuracy"] = format_metric(metrics.get("accuracy"))
        row["macro_f1"] = format_metric(metrics.get("macro_f1"))
        row["notes"] = "available"

    if summary_path is not None:
        summary = read_json_or_none(summary_path)
        if summary is None:
            extra = f"MISSING: {relative_to_root(summary_path, root)}"
            row["notes"] = f"{row['notes']}; {extra}" if row["notes"] else extra
        else:
            row["prediction_agreement"] = format_metric(summary.get("prediction_agreement"))
            row["mean_abs_logit_error"] = format_metric(summary.get("mean_abs_logit_error"))
            row["max_abs_logit_error"] = format_metric(summary.get("max_abs_logit_error"))

    if model_stats["notes"]:
        row["notes"] = f"{row['notes']}; {model_stats['notes']}" if row["notes"] else model_stats["notes"]

    return row


def model_complexity(config_path: Path) -> dict[str, str]:
    try:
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
    except Exception as exc:
        return {
            "params": "MISSING",
            "estimated_macs": "MISSING",
            "notes": f"complexity unavailable: {exc}",
        }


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


def write_markdown(path: Path, rows: list[dict[str, Any]]) -> None:
    lines = [
        "# UT-HAR Model Comparison",
        "",
        "| " + " | ".join(COLUMNS) + " |",
        "| " + " | ".join("---" for _ in COLUMNS) + " |",
    ]
    for row in rows:
        lines.append("| " + " | ".join(markdown_cell(row.get(column, "")) for column in COLUMNS) + " |")
    lines.extend(
        [
            "",
            "Missing result files are reported as `MISSING`. HWTcnCSI rows should be interpreted",
            "as placeholders until the comparison workflow has been run.",
            "",
        ]
    )
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def format_metric(value: Any) -> str:
    if value is None:
        return ""
    try:
        return f"{float(value):.4f}"
    except (TypeError, ValueError):
        return str(value)


def markdown_cell(value: Any) -> str:
    text = str(value)
    return text.replace("|", "\\|")


def relative_to_root(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root)).replace("\\", "/")
    except ValueError:
        return str(path)


if __name__ == "__main__":
    main()
