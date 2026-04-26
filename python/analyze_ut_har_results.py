from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path
from typing import Any

import numpy as np


DEFAULT_FP32_PREDICTIONS = (
    "reports/accuracy/ut_har_tiny_csi_cnn_fp32/predictions.csv"
)
DEFAULT_INT8_PREDICTIONS = (
    "reports/quantization/ut_har_tiny_csi_cnn_int8/int8_predictions.csv"
)
DEFAULT_FP32_CONFUSION = (
    "reports/accuracy/ut_har_tiny_csi_cnn_fp32/confusion_matrix.csv"
)
DEFAULT_FP32_METRICS_OUT = (
    "reports/accuracy/ut_har_tiny_csi_cnn_fp32/per_class_metrics.csv"
)
DEFAULT_INT8_METRICS_OUT = (
    "reports/quantization/ut_har_tiny_csi_cnn_int8/per_class_metrics.csv"
)
DEFAULT_CHANGED_SUMMARY_OUT = (
    "reports/quantization/ut_har_tiny_csi_cnn_int8/changed_predictions_summary.json"
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Analyze UT-HAR FP32 and INT8 predictions.")
    parser.add_argument("--fp32_predictions", type=str, default=DEFAULT_FP32_PREDICTIONS)
    parser.add_argument("--int8_predictions", type=str, default=DEFAULT_INT8_PREDICTIONS)
    parser.add_argument("--fp32_confusion", type=str, default=DEFAULT_FP32_CONFUSION)
    parser.add_argument("--fp32_metrics_out", type=str, default=DEFAULT_FP32_METRICS_OUT)
    parser.add_argument("--int8_metrics_out", type=str, default=DEFAULT_INT8_METRICS_OUT)
    parser.add_argument("--changed_summary_out", type=str, default=DEFAULT_CHANGED_SUMMARY_OUT)
    return parser.parse_args()


def main() -> None:
    args = parse_args()

    fp32_predictions_path = resolve_project_path(args.fp32_predictions)
    int8_predictions_path = resolve_project_path(args.int8_predictions)
    fp32_confusion_path = resolve_project_path(args.fp32_confusion)
    fp32_metrics_out = resolve_project_path(args.fp32_metrics_out)
    int8_metrics_out = resolve_project_path(args.int8_metrics_out)
    changed_summary_out = resolve_project_path(args.changed_summary_out)

    fp32_rows = read_prediction_rows(fp32_predictions_path)
    int8_rows = read_prediction_rows(int8_predictions_path)
    fp32_confusion = read_confusion_matrix(fp32_confusion_path)

    sample_indices = column_as_int(fp32_rows, "sample_index")
    labels = column_as_int(fp32_rows, "label")
    fp32_pred = column_as_int(fp32_rows, "prediction")
    int8_sample_indices = column_as_int(int8_rows, "sample_index")
    int8_labels = column_as_int(int8_rows, "label")
    int8_pred = column_as_int(int8_rows, "int8_prediction")

    require_same_shape("sample_index", sample_indices, int8_sample_indices)
    require_same_shape("label", labels, int8_labels)
    require_array_equal("sample_index", sample_indices, int8_sample_indices)
    require_array_equal("label", labels, int8_labels)

    if "fp32_prediction" in int8_rows[0]:
        int8_fp32_pred = column_as_int(int8_rows, "fp32_prediction")
        require_array_equal("FP32 prediction copied into INT8 CSV", fp32_pred, int8_fp32_pred)

    num_classes = int(
        max(
            fp32_confusion.shape[0],
            labels.max(initial=0) + 1,
            fp32_pred.max(initial=0) + 1,
            int8_pred.max(initial=0) + 1,
        )
    )

    computed_fp32_confusion = confusion_matrix(labels, fp32_pred, num_classes)
    if fp32_confusion.shape != computed_fp32_confusion.shape or not np.array_equal(
        fp32_confusion,
        computed_fp32_confusion,
    ):
        raise ValueError(
            "FP32 confusion matrix does not match reports/accuracy predictions.csv."
        )

    int8_confusion = confusion_matrix(labels, int8_pred, num_classes)
    fp32_metrics = per_class_metrics(computed_fp32_confusion)
    int8_metrics = per_class_metrics(int8_confusion)
    write_metrics_csv(fp32_metrics_out, fp32_metrics)
    write_metrics_csv(int8_metrics_out, int8_metrics)

    changed_summary = changed_predictions_summary(
        sample_indices=sample_indices,
        labels=labels,
        fp32_pred=fp32_pred,
        int8_pred=int8_pred,
    )
    write_json(changed_summary_out, changed_summary)

    print_summary(
        fp32_metrics=fp32_metrics,
        int8_metrics=int8_metrics,
        changed_summary=changed_summary,
        fp32_metrics_out=fp32_metrics_out,
        int8_metrics_out=int8_metrics_out,
        changed_summary_out=changed_summary_out,
    )


def project_root() -> Path:
    return Path(__file__).resolve().parents[1]


def resolve_project_path(path: str | Path) -> Path:
    path = Path(path).expanduser()
    if path.is_absolute():
        return path
    return project_root() / path


def ensure_dir(path: str | Path) -> Path:
    path = Path(path)
    path.mkdir(parents=True, exist_ok=True)
    return path


def read_prediction_rows(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    if not rows:
        raise ValueError(f"No prediction rows found in {path}.")
    return rows


def read_confusion_matrix(path: Path) -> np.ndarray:
    with path.open("r", encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        rows = list(reader)

    if not rows:
        raise ValueError(f"No confusion matrix rows found in {path}.")

    pred_fields = [field for field in reader.fieldnames or [] if field.startswith("pred_")]
    if not pred_fields:
        raise ValueError(f"No pred_* columns found in {path}.")

    pred_fields = sorted(pred_fields, key=lambda name: int(name.split("_", maxsplit=1)[1]))
    matrix = np.zeros((len(rows), len(pred_fields)), dtype=np.int64)
    for row_idx, row in enumerate(rows):
        for col_idx, field in enumerate(pred_fields):
            matrix[row_idx, col_idx] = int(row[field])
    return matrix


def column_as_int(rows: list[dict[str, str]], column_name: str) -> np.ndarray:
    if column_name not in rows[0]:
        raise ValueError(f"Column '{column_name}' not found.")
    return np.array([int(row[column_name]) for row in rows], dtype=np.int64)


def require_same_shape(name: str, left: np.ndarray, right: np.ndarray) -> None:
    if left.shape != right.shape:
        raise ValueError(f"Mismatched {name} shape: {left.shape} vs {right.shape}.")


def require_array_equal(name: str, left: np.ndarray, right: np.ndarray) -> None:
    if not np.array_equal(left, right):
        mismatch_idx = int(np.flatnonzero(left != right)[0])
        raise ValueError(
            f"Mismatched {name} at row {mismatch_idx}: {left[mismatch_idx]} vs {right[mismatch_idx]}."
        )


def confusion_matrix(labels: np.ndarray, predictions: np.ndarray, num_classes: int) -> np.ndarray:
    matrix = np.zeros((num_classes, num_classes), dtype=np.int64)
    for label, prediction in zip(labels, predictions):
        if label < 0 or label >= num_classes:
            raise ValueError(f"Label {label} outside class range 0..{num_classes - 1}.")
        if prediction < 0 or prediction >= num_classes:
            raise ValueError(
                f"Prediction {prediction} outside class range 0..{num_classes - 1}."
            )
        matrix[int(label), int(prediction)] += 1
    return matrix


def per_class_metrics(matrix: np.ndarray) -> list[dict[str, Any]]:
    metrics: list[dict[str, Any]] = []
    for class_label in range(matrix.shape[0]):
        true_positive = int(matrix[class_label, class_label])
        support = int(matrix[class_label, :].sum())
        predicted = int(matrix[:, class_label].sum())
        false_positive = predicted - true_positive
        false_negative = support - true_positive

        precision = safe_divide(true_positive, true_positive + false_positive)
        recall = safe_divide(true_positive, true_positive + false_negative)
        f1 = safe_divide(2.0 * precision * recall, precision + recall)
        class_accuracy = safe_divide(true_positive, support)

        metrics.append(
            {
                "class_label": class_label,
                "support": support,
                "predicted": predicted,
                "correct": true_positive,
                "precision": precision,
                "recall": recall,
                "f1": f1,
                "class_accuracy": class_accuracy,
            }
        )
    return metrics


def safe_divide(numerator: float, denominator: float) -> float:
    return float(numerator / denominator) if denominator else 0.0


def write_metrics_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    ensure_dir(path.parent)
    fieldnames = [
        "class_label",
        "support",
        "predicted",
        "correct",
        "precision",
        "recall",
        "f1",
        "class_accuracy",
    ]
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        for row in rows:
            writer.writerow(
                {
                    key: format_metric_value(row[key])
                    for key in fieldnames
                }
            )


def format_metric_value(value: Any) -> Any:
    if isinstance(value, float):
        return f"{value:.6f}"
    return value


def changed_predictions_summary(
    sample_indices: np.ndarray,
    labels: np.ndarray,
    fp32_pred: np.ndarray,
    int8_pred: np.ndarray,
) -> dict[str, Any]:
    changed_mask = fp32_pred != int8_pred
    changed_indices = np.flatnonzero(changed_mask)
    total_samples = int(labels.shape[0])

    fp32_correct = fp32_pred == labels
    int8_correct = int8_pred == labels

    fp32_wrong_int8_correct = changed_mask & (~fp32_correct) & int8_correct
    fp32_correct_int8_wrong = changed_mask & fp32_correct & (~int8_correct)
    both_wrong_different_class = changed_mask & (~fp32_correct) & (~int8_correct)

    transitions: dict[str, int] = {}
    for old_pred, new_pred in zip(fp32_pred[changed_mask], int8_pred[changed_mask]):
        key = f"{int(old_pred)}->{int(new_pred)}"
        transitions[key] = transitions.get(key, 0) + 1

    changed_examples = [
        {
            "sample_index": int(sample_indices[row_idx]),
            "label": int(labels[row_idx]),
            "fp32_prediction": int(fp32_pred[row_idx]),
            "int8_prediction": int(int8_pred[row_idx]),
        }
        for row_idx in changed_indices
    ]

    return {
        "total_samples": total_samples,
        "changed_predictions": int(changed_indices.size),
        "unchanged_predictions": int(total_samples - changed_indices.size),
        "prediction_agreement": safe_divide(total_samples - changed_indices.size, total_samples),
        "fp32_accuracy": safe_divide(int(fp32_correct.sum()), total_samples),
        "int8_accuracy": safe_divide(int(int8_correct.sum()), total_samples),
        "fp32_wrong_int8_correct": int(fp32_wrong_int8_correct.sum()),
        "fp32_correct_int8_wrong": int(fp32_correct_int8_wrong.sum()),
        "both_wrong_but_different_class": int(both_wrong_different_class.sum()),
        "changed_transitions": dict(sorted(transitions.items())),
        "changed_examples": changed_examples,
    }


def write_json(path: Path, data: dict[str, Any]) -> None:
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


def macro_average(rows: list[dict[str, Any]], key: str) -> float:
    return float(np.mean([float(row[key]) for row in rows])) if rows else 0.0


def print_summary(
    fp32_metrics: list[dict[str, Any]],
    int8_metrics: list[dict[str, Any]],
    changed_summary: dict[str, Any],
    fp32_metrics_out: Path,
    int8_metrics_out: Path,
    changed_summary_out: Path,
) -> None:
    print("UT-HAR error analysis")
    print(
        "FP32: "
        f"macro_precision={macro_average(fp32_metrics, 'precision'):.4f} "
        f"macro_recall={macro_average(fp32_metrics, 'recall'):.4f} "
        f"macro_f1={macro_average(fp32_metrics, 'f1'):.4f}"
    )
    print(
        "INT8: "
        f"macro_precision={macro_average(int8_metrics, 'precision'):.4f} "
        f"macro_recall={macro_average(int8_metrics, 'recall'):.4f} "
        f"macro_f1={macro_average(int8_metrics, 'f1'):.4f}"
    )
    print(
        "Changed predictions: "
        f"{changed_summary['changed_predictions']}/{changed_summary['total_samples']} "
        f"(agreement={changed_summary['prediction_agreement']:.4f})"
    )
    print(
        "Changed outcomes: "
        f"FP32 wrong -> INT8 correct={changed_summary['fp32_wrong_int8_correct']}, "
        f"FP32 correct -> INT8 wrong={changed_summary['fp32_correct_int8_wrong']}, "
        f"both wrong but different class={changed_summary['both_wrong_but_different_class']}"
    )
    print(f"Saved FP32 per-class metrics: {fp32_metrics_out}")
    print(f"Saved INT8 per-class metrics: {int8_metrics_out}")
    print(f"Saved changed prediction summary: {changed_summary_out}")


if __name__ == "__main__":
    main()
