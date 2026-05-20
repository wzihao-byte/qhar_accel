from __future__ import annotations

import csv
import json
import os
import random
from pathlib import Path
from typing import Any, Iterable

import numpy as np
import torch
import yaml

from .models import (
    HWTcnCSI,
    TinyCSIConvNet,
    TinyCSIDSConvNet,
    count_parameters,
    estimate_conv1d_macs,
)


def project_root() -> Path:
    return Path(__file__).resolve().parents[1]


def resolve_project_path(path: str | Path, base_dir: str | Path | None = None) -> Path:
    path = Path(path).expanduser()
    if path.is_absolute():
        return path
    base = Path(base_dir).expanduser() if base_dir is not None else project_root()
    return base / path


def seed_everything(seed: int, deterministic: bool = True) -> None:
    """Seed Python, NumPy, and PyTorch for reproducible laptop runs."""

    random.seed(seed)
    np.random.seed(seed)
    os.environ["PYTHONHASHSEED"] = str(seed)

    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)

    if deterministic:
        torch.backends.cudnn.benchmark = False
        torch.backends.cudnn.deterministic = True
        try:
            torch.use_deterministic_algorithms(True, warn_only=True)
        except TypeError:
            torch.use_deterministic_algorithms(True)


def accuracy(y_true: Any, y_pred: Any) -> float:
    true = _labels_to_numpy(y_true)
    pred = _predictions_to_numpy(y_pred)
    if true.size == 0:
        return 0.0
    return float(np.mean(true == pred))


def macro_f1(y_true: Any, y_pred: Any, num_classes: int | None = None) -> float:
    matrix = confusion_matrix(y_true, y_pred, num_classes=num_classes)
    f1_scores: list[float] = []

    for cls in range(matrix.shape[0]):
        tp = float(matrix[cls, cls])
        fp = float(matrix[:, cls].sum() - matrix[cls, cls])
        fn = float(matrix[cls, :].sum() - matrix[cls, cls])
        precision = tp / (tp + fp) if (tp + fp) > 0.0 else 0.0
        recall = tp / (tp + fn) if (tp + fn) > 0.0 else 0.0
        f1 = (
            2.0 * precision * recall / (precision + recall)
            if (precision + recall) > 0.0
            else 0.0
        )
        f1_scores.append(f1)

    return float(np.mean(f1_scores)) if f1_scores else 0.0


def confusion_matrix(
    y_true: Any,
    y_pred: Any,
    num_classes: int | None = None,
) -> np.ndarray:
    true = _labels_to_numpy(y_true)
    pred = _predictions_to_numpy(y_pred)

    if true.shape != pred.shape:
        raise ValueError(f"Shape mismatch: y_true {true.shape}, y_pred {pred.shape}.")

    if num_classes is None:
        max_label = int(max(true.max(initial=0), pred.max(initial=0)))
        num_classes = max_label + 1

    matrix = np.zeros((num_classes, num_classes), dtype=np.int64)
    for true_label, pred_label in zip(true, pred):
        if 0 <= true_label < num_classes and 0 <= pred_label < num_classes:
            matrix[int(true_label), int(pred_label)] += 1
    return matrix


def per_class_fpr_fnr(matrix: np.ndarray) -> dict[int, dict[str, float | int]]:
    """Compute per-class false positive and false negative rates.

    For class ``c``:

    - ``FPR_c = FP_c / (Total - Positives_c)`` -- of all samples whose true
      label is *not* ``c``, the fraction that the model predicted as ``c``.
    - ``FNR_c = FN_c / Positives_c`` -- of all samples whose true label *is*
      ``c``, the fraction that the model predicted as something else.

    Returns a dict keyed by class index, each value carrying ``fpr``, ``fnr``,
    ``tp``, ``fp``, ``fn``, and the support counts so callers can sanity-check
    the denominators.
    """

    matrix = np.asarray(matrix, dtype=np.int64)
    if matrix.ndim != 2 or matrix.shape[0] != matrix.shape[1]:
        raise ValueError(f"confusion matrix must be square 2D, got shape {matrix.shape}.")

    total = int(matrix.sum())
    out: dict[int, dict[str, float | int]] = {}
    for c in range(matrix.shape[0]):
        tp = int(matrix[c, c])
        fn = int(matrix[c, :].sum() - tp)
        fp = int(matrix[:, c].sum() - tp)
        positives = tp + fn
        negatives = total - positives
        fpr = float(fp / negatives) if negatives > 0 else 0.0
        fnr = float(fn / positives) if positives > 0 else 0.0
        out[c] = {
            "fpr": fpr,
            "fnr": fnr,
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "support_positive": positives,
            "support_negative": negatives,
        }
    return out


def load_yaml(path: str | Path) -> dict[str, Any]:
    with Path(path).open("r", encoding="utf-8") as f:
        data = yaml.safe_load(f)
    return data or {}


def save_yaml(data: dict[str, Any], path: str | Path) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        yaml.safe_dump(data, f, sort_keys=False)


def save_json(data: dict[str, Any], path: str | Path) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        json.dump(_jsonable(data), f, indent=2, sort_keys=True)
        f.write("\n")


def write_csv_rows(path: str | Path, fieldnames: list[str], rows: Iterable[dict[str, Any]]) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        for row in rows:
            writer.writerow({key: _csv_value(row.get(key, "")) for key in fieldnames})


def ensure_dir(path: str | Path) -> Path:
    path = Path(path)
    path.mkdir(parents=True, exist_ok=True)
    return path


def resolve_device(device_name: str | None) -> torch.device:
    requested = (device_name or "auto").lower()
    if requested == "auto":
        return torch.device("cuda" if torch.cuda.is_available() else "cpu")
    if requested == "cuda" and not torch.cuda.is_available():
        raise RuntimeError("Config requested CUDA, but torch.cuda.is_available() is False.")
    return torch.device(requested)


def build_model_from_config(config: dict[str, Any]) -> torch.nn.Module:
    dataset_cfg = config.get("dataset", {})
    model_cfg = config.get("model", {})

    model_name = model_cfg.get("name", "tiny_csi_cnn")
    in_channels = int(dataset_cfg.get("channels", 90))
    num_classes = int(dataset_cfg.get("num_classes", 7))

    if model_name == "tiny_csi_cnn":
        use_depthwise = bool(model_cfg.get("use_depthwise", False))
        model_cls = TinyCSIDSConvNet if use_depthwise else TinyCSIConvNet
        return model_cls(in_channels=in_channels, num_classes=num_classes)
    if model_name == "hw_tcn_csi":
        return HWTcnCSI(in_channels=in_channels, num_classes=num_classes)

    raise ValueError(
        f"Unsupported model.name '{model_name}'. Expected 'tiny_csi_cnn' or 'hw_tcn_csi'."
    )


def evaluate_model(
    model: torch.nn.Module,
    dataloader: torch.utils.data.DataLoader,
    device: torch.device,
    num_classes: int,
    criterion: torch.nn.Module | None = None,
) -> dict[str, Any]:
    model.eval()
    total_loss = 0.0
    total_samples = 0
    labels: list[np.ndarray] = []
    predictions: list[np.ndarray] = []
    logits_parts: list[np.ndarray] = []

    with torch.no_grad():
        for x, y in dataloader:
            x = x.to(device=device, dtype=torch.float32)
            y = y.to(device=device, dtype=torch.long)
            logits = model(x)
            pred = torch.argmax(logits, dim=1)

            batch_size = int(y.shape[0])
            if criterion is not None:
                total_loss += float(criterion(logits, y).item()) * batch_size
            total_samples += batch_size

            labels.append(y.detach().cpu().numpy())
            predictions.append(pred.detach().cpu().numpy())
            logits_parts.append(logits.detach().cpu().numpy())

    y_true = np.concatenate(labels, axis=0) if labels else np.array([], dtype=np.int64)
    y_pred = np.concatenate(predictions, axis=0) if predictions else np.array([], dtype=np.int64)
    logits_np = (
        np.concatenate(logits_parts, axis=0)
        if logits_parts
        else np.empty((0, num_classes), dtype=np.float32)
    )

    matrix = confusion_matrix(y_true, y_pred, num_classes=num_classes)
    metrics = {
        "loss": total_loss / max(1, total_samples) if criterion is not None else None,
        "accuracy": accuracy(y_true, y_pred),
        "macro_f1": macro_f1(y_true, y_pred, num_classes=num_classes),
        "num_samples": int(total_samples),
        "per_class": per_class_fpr_fnr(matrix),
    }
    return {
        "metrics": metrics,
        "labels": y_true,
        "predictions": y_pred,
        "logits": logits_np,
        "confusion_matrix": matrix,
    }


def model_summary_text(
    model: torch.nn.Module,
    input_shape: Iterable[int],
) -> str:
    macs = estimate_conv1d_macs(model, input_shape)
    lines = [
        "Model Summary",
        "=============",
        "",
        repr(model),
        "",
        f"Trainable parameters: {count_parameters(model):,}",
        f"Input shape for MAC estimate: {macs['input_shape']}",
        f"Conv1D MACs: {macs['conv1d_macs']:,}",
        f"Linear MACs: {macs['linear_macs']:,}",
        f"Total MACs: {macs['total_macs']:,}",
        "",
        "Layer MACs:",
    ]
    for layer in macs["layers"]:
        lines.append(
            f"- {layer['name']} ({layer['type']}), output={layer['output_shape']}, "
            f"macs={layer['macs']:,}"
        )
    return "\n".join(lines) + "\n"


def save_confusion_matrix_csv(path: str | Path, matrix: np.ndarray) -> None:
    fieldnames = ["true_label"] + [f"pred_{idx}" for idx in range(matrix.shape[1])]
    rows = []
    for true_label, row in enumerate(matrix):
        rows.append(
            {"true_label": true_label}
            | {f"pred_{idx}": int(value) for idx, value in enumerate(row)}
        )
    write_csv_rows(path, fieldnames, rows)


def save_predictions_csv(
    path: str | Path,
    labels: np.ndarray,
    predictions: np.ndarray,
    logits: np.ndarray,
) -> None:
    num_classes = int(logits.shape[1]) if logits.ndim == 2 else 0
    fieldnames = ["sample_index", "label", "prediction"] + [
        f"logit_{idx}" for idx in range(num_classes)
    ]
    rows = []
    for idx, (label, pred) in enumerate(zip(labels, predictions)):
        row = {
            "sample_index": idx,
            "label": int(label),
            "prediction": int(pred),
        }
        for class_idx in range(num_classes):
            row[f"logit_{class_idx}"] = float(logits[idx, class_idx])
        rows.append(row)
    write_csv_rows(path, fieldnames, rows)


def _labels_to_numpy(values: Any) -> np.ndarray:
    array = _to_numpy(values)
    if array.ndim > 1 and array.shape[-1] > 1:
        array = np.argmax(array, axis=-1)
    return array.reshape(-1).astype(np.int64, copy=False)


def _predictions_to_numpy(values: Any) -> np.ndarray:
    array = _to_numpy(values)
    if array.ndim > 1 and array.shape[-1] > 1:
        array = np.argmax(array, axis=-1)
    return array.reshape(-1).astype(np.int64, copy=False)


def _to_numpy(values: Any) -> np.ndarray:
    if torch.is_tensor(values):
        return values.detach().cpu().numpy()
    return np.asarray(values)


def _jsonable(value: Any) -> Any:
    if isinstance(value, dict):
        return {str(k): _jsonable(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_jsonable(v) for v in value]
    if isinstance(value, np.ndarray):
        return value.tolist()
    if isinstance(value, np.generic):
        return value.item()
    if isinstance(value, Path):
        return str(value)
    return value


def _csv_value(value: Any) -> Any:
    if isinstance(value, np.generic):
        return value.item()
    return value
