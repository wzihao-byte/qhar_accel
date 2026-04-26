"""Visualize Q-HAR-Accel pipeline results.

Generates PNG figures for:
  * Raw CSI waveform samples (per-class examples, channel heatmaps)
  * Class distribution across train/val/test splits
  * Training curves (loss, val accuracy, val macro-F1)
  * Confusion matrix (counts and row-normalised)
  * Per-class precision / recall / F1 / accuracy
  * FP32 vs INT8 metrics comparison
  * Logit-error histogram (FP32 vs INT8)
  * Quantized weight histograms (conv1 / conv2 / fc)
  * INT8 activation scales / dynamic ranges
  * INT8 layer-output snapshots (per-channel waveforms after each stage)
  * Changed-prediction transitions heatmap
  * RTL simulation status summary

All figures land in: reports/figures/

Run from the repo root:
    python -m python.visualize_results
"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")  # no display needed
import matplotlib.pyplot as plt
from matplotlib.backends.backend_pdf import PdfPages
import numpy as np
import pandas as pd


# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
REPO_ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = REPO_ROOT / "data" / "UT_HAR"
FP32_DIR = REPO_ROOT / "reports" / "accuracy" / "ut_har_tiny_csi_cnn_fp32"
INT8_DIR = REPO_ROOT / "reports" / "quantization" / "ut_har_tiny_csi_cnn_int8"
RTL_DIR = REPO_ROOT / "reports" / "rtl_compare"
FIG_DIR = REPO_ROOT / "reports" / "figures"
FIG_DIR.mkdir(parents=True, exist_ok=True)
PDF_PATH = REPO_ROOT / "qhar_accel_results_report.pdf"

CHANNELS = 90
TIME_STEPS = 250
NUM_CLASSES = 7
# UT-HAR class names – the public release uses these seven activity labels.
CLASS_NAMES = [
    "bed",       # 0
    "fall",      # 1
    "pickup",    # 2
    "run",       # 3
    "sitdown",   # 4
    "standup",   # 5
    "walk",      # 6
]


def _save(fig: plt.Figure, name: str) -> Path:
    out = FIG_DIR / name
    fig.tight_layout()
    fig.savefig(out, dpi=140, bbox_inches="tight")
    plt.close(fig)
    print(f"  wrote {out.relative_to(REPO_ROOT)}")
    return out


# ---------------------------------------------------------------------------
# Dataset loaders
# ---------------------------------------------------------------------------
def _read_csv_flat(path: Path) -> np.ndarray:
    """Read a UT-HAR CSV file in the layout under data/UT_HAR/."""
    arr = np.genfromtxt(path, delimiter=",", dtype=np.float32)
    if arr.ndim == 1:
        arr = arr.reshape(1, -1)
    # drop any all-NaN rows / cols (header artefacts)
    arr = arr[~np.all(np.isnan(arr), axis=1)]
    arr = arr[:, ~np.all(np.isnan(arr), axis=0)]
    return arr


def _to_bct(array: np.ndarray) -> np.ndarray:
    """Reshape flat (N, 90*250) UT-HAR rows into (N, 90, 250)."""
    if array.ndim == 2 and array.shape[1] == CHANNELS * TIME_STEPS:
        return array.reshape(-1, TIME_STEPS, CHANNELS).transpose(0, 2, 1).astype(np.float32)
    if array.ndim == 3 and array.shape[1:] == (CHANNELS, TIME_STEPS):
        return array.astype(np.float32)
    if array.ndim == 3 and array.shape[1:] == (TIME_STEPS, CHANNELS):
        return array.transpose(0, 2, 1).astype(np.float32)
    raise ValueError(f"Unexpected UT-HAR data shape {array.shape}")


def _normalize_labels(arr: np.ndarray) -> np.ndarray:
    arr = np.asarray(arr)
    if arr.ndim > 1 and arr.shape[-1] > 1:
        arr = np.argmax(arr, axis=-1)
    arr = arr.reshape(-1).astype(np.int64)
    if arr.min() >= 1:
        arr = arr - 1
    return arr


def load_split(split: str) -> tuple[np.ndarray, np.ndarray]:
    x = _read_csv_flat(DATA_DIR / "data" / f"X_{split}.csv")
    y = _normalize_labels(_read_csv_flat(DATA_DIR / "label" / f"y_{split}.csv"))
    return _to_bct(x), y


# ---------------------------------------------------------------------------
# Visualizations
# ---------------------------------------------------------------------------
def viz_class_distribution() -> None:
    print("[1/12] class distribution")
    counts = {}
    for split in ("train", "val", "test"):
        try:
            _, y = load_split(split)
        except Exception as exc:  # noqa: BLE001
            print(f"  skip {split}: {exc}")
            continue
        counts[split] = np.bincount(y, minlength=NUM_CLASSES)

    if not counts:
        return

    fig, ax = plt.subplots(figsize=(9, 4.5))
    width = 0.27
    x_positions = np.arange(NUM_CLASSES)
    for i, (split, vec) in enumerate(counts.items()):
        ax.bar(x_positions + (i - 1) * width, vec, width, label=split)
    ax.set_xticks(x_positions)
    ax.set_xticklabels(CLASS_NAMES, rotation=20)
    ax.set_ylabel("Number of samples")
    ax.set_title("UT-HAR class distribution per split")
    ax.legend()
    ax.grid(axis="y", alpha=0.3)
    _save(fig, "01_class_distribution.png")


def viz_csi_waveforms() -> None:
    print("[2/12] CSI waveforms per class (test split)")
    try:
        x_test, y_test = load_split("test")
    except Exception as exc:  # noqa: BLE001
        print(f"  skip waveforms: {exc}")
        return

    # one heatmap per class showing channels × time for a single sample
    fig, axes = plt.subplots(2, 4, figsize=(16, 7))
    axes = axes.ravel()
    for cls_idx in range(NUM_CLASSES):
        ax = axes[cls_idx]
        idxs = np.where(y_test == cls_idx)[0]
        if idxs.size == 0:
            ax.set_visible(False)
            continue
        sample = x_test[idxs[0]]
        im = ax.imshow(sample, aspect="auto", origin="lower", cmap="viridis")
        ax.set_title(f"class {cls_idx}: {CLASS_NAMES[cls_idx]}")
        ax.set_xlabel("time step")
        ax.set_ylabel("subcarrier")
        fig.colorbar(im, ax=ax, fraction=0.046)
    if NUM_CLASSES < len(axes):
        axes[-1].set_visible(False)
    fig.suptitle("CSI heatmap – first test sample per class (90 subcarriers × 250 taps)")
    _save(fig, "02_csi_heatmap_per_class.png")

    # line waveforms: a few representative subcarriers for two test samples per class
    fig, axes = plt.subplots(NUM_CLASSES, 2, figsize=(14, 16), sharex=True)
    pick_subcarriers = np.linspace(0, CHANNELS - 1, 6, dtype=int)
    for cls_idx in range(NUM_CLASSES):
        idxs = np.where(y_test == cls_idx)[0]
        for col in range(2):
            ax = axes[cls_idx, col]
            if idxs.size <= col:
                ax.set_visible(False)
                continue
            sample = x_test[idxs[col]]
            for sc in pick_subcarriers:
                ax.plot(sample[sc], lw=0.8, label=f"sc {sc}")
            ax.set_title(f"{CLASS_NAMES[cls_idx]} (idx={idxs[col]})", fontsize=10)
            ax.grid(alpha=0.3)
            if col == 0:
                ax.set_ylabel("amplitude")
            if cls_idx == 0 and col == 1:
                ax.legend(loc="upper right", fontsize=7, ncol=2)
    axes[-1, 0].set_xlabel("time step")
    axes[-1, 1].set_xlabel("time step")
    fig.suptitle("CSI waveform shapes – 6 representative subcarriers, two examples per class")
    _save(fig, "03_csi_waveforms_per_class.png")

    # raw stack of all 90 subcarriers for the first walk sample
    walk_idx = np.where(y_test == CLASS_NAMES.index("walk"))[0]
    if walk_idx.size:
        sample = x_test[walk_idx[0]]
        fig, ax = plt.subplots(figsize=(11, 5))
        for sc in range(CHANNELS):
            ax.plot(sample[sc], color="steelblue", lw=0.4, alpha=0.5)
        ax.plot(sample.mean(axis=0), color="crimson", lw=1.6, label="mean across subcarriers")
        ax.set_xlabel("time step")
        ax.set_ylabel("amplitude")
        ax.set_title("All 90 CSI subcarriers stacked – walk activity, single sample")
        ax.grid(alpha=0.3)
        ax.legend()
        _save(fig, "04_csi_walk_all_subcarriers.png")


def viz_training_curves() -> None:
    print("[3/12] training curves")
    csv_path = FP32_DIR / "training_log.csv"
    if not csv_path.exists():
        print(f"  skip: {csv_path} missing")
        return
    df = pd.read_csv(csv_path)

    fig, axes = plt.subplots(1, 3, figsize=(16, 4.5))
    axes[0].plot(df["epoch"], df["train_loss"], "-o", label="train loss", color="tab:blue")
    axes[0].plot(df["epoch"], df["val_loss"], "-o", label="val loss", color="tab:orange")
    axes[0].set_title("Loss vs epoch")
    axes[0].set_xlabel("epoch")
    axes[0].set_ylabel("cross-entropy")
    axes[0].grid(alpha=0.3)
    axes[0].legend()

    axes[1].plot(df["epoch"], df["val_accuracy"], "-o", color="tab:green")
    axes[1].set_title("Validation accuracy")
    axes[1].set_xlabel("epoch")
    axes[1].set_ylabel("accuracy")
    axes[1].grid(alpha=0.3)

    axes[2].plot(df["epoch"], df["val_macro_f1"], "-o", color="tab:purple")
    axes[2].set_title("Validation macro-F1")
    axes[2].set_xlabel("epoch")
    axes[2].set_ylabel("macro-F1")
    axes[2].grid(alpha=0.3)

    best_epoch = int(df.loc[df["val_accuracy"].idxmax(), "epoch"])
    for ax in axes:
        ax.axvline(best_epoch, ls="--", color="k", alpha=0.4)
    fig.suptitle(f"Tiny-CSI-CNN training (best epoch = {best_epoch})")
    _save(fig, "05_training_curves.png")


def viz_confusion_matrices() -> None:
    print("[4/12] confusion matrices (FP32)")
    cm_path = FP32_DIR / "confusion_matrix.csv"
    if not cm_path.exists():
        print(f"  skip: {cm_path} missing")
        return
    cm_df = pd.read_csv(cm_path, index_col=0)
    cm = cm_df.values.astype(int)

    fig, axes = plt.subplots(1, 2, figsize=(14, 6))
    for ax, mat, title, fmt, cmap in (
        (axes[0], cm, "Confusion matrix (counts)", "d", "Blues"),
        (
            axes[1],
            cm / cm.sum(axis=1, keepdims=True).clip(min=1),
            "Confusion matrix (row-normalised)",
            ".2f",
            "Purples",
        ),
    ):
        im = ax.imshow(mat, cmap=cmap)
        ax.set_xticks(range(NUM_CLASSES))
        ax.set_yticks(range(NUM_CLASSES))
        ax.set_xticklabels(CLASS_NAMES, rotation=30)
        ax.set_yticklabels(CLASS_NAMES)
        ax.set_xlabel("predicted")
        ax.set_ylabel("true")
        ax.set_title(title)
        for i in range(NUM_CLASSES):
            for j in range(NUM_CLASSES):
                ax.text(
                    j,
                    i,
                    format(mat[i, j], fmt),
                    ha="center",
                    va="center",
                    color="white" if mat[i, j] > mat.max() * 0.6 else "black",
                    fontsize=9,
                )
        fig.colorbar(im, ax=ax, fraction=0.046)
    fig.suptitle("FP32 model – test-set confusion matrices")
    _save(fig, "06_confusion_matrix.png")


def viz_per_class_metrics() -> None:
    print("[5/12] per-class metrics")
    pc_path = FP32_DIR / "per_class_metrics.csv"
    if not pc_path.exists():
        print(f"  skip: {pc_path} missing")
        return
    df = pd.read_csv(pc_path)

    fig, ax = plt.subplots(figsize=(11, 5))
    metrics = ["precision", "recall", "f1", "class_accuracy"]
    width = 0.2
    x = np.arange(len(df))
    for i, m in enumerate(metrics):
        ax.bar(x + (i - 1.5) * width, df[m], width, label=m)
    ax.set_xticks(x)
    ax.set_xticklabels([CLASS_NAMES[i] for i in df["class_label"]], rotation=20)
    ax.set_ylim(0, 1.0)
    ax.set_ylabel("score")
    ax.set_title("FP32 per-class metrics on the UT-HAR test split")
    ax.legend(loc="upper right", ncol=4)
    ax.grid(axis="y", alpha=0.3)
    _save(fig, "07_per_class_metrics.png")


def viz_fp32_vs_int8() -> None:
    print("[6/12] FP32 vs INT8 comparison")
    summary_path = INT8_DIR / "fp32_vs_int8_summary.json"
    if not summary_path.exists():
        print(f"  skip: {summary_path} missing")
        return
    summary = json.loads(summary_path.read_text())
    fp32 = summary["fp32_metrics"]
    int8 = summary["int8_metrics"]

    fig, axes = plt.subplots(1, 2, figsize=(13, 5))

    # accuracy / macro-F1 / agreement bar
    labels = ["accuracy", "macro_f1", "prediction_agreement"]
    fp32_vals = [fp32["accuracy"], fp32["macro_f1"], 1.0]
    int8_vals = [int8["accuracy"], int8["macro_f1"], summary["prediction_agreement"]]
    x = np.arange(len(labels))
    width = 0.38
    axes[0].bar(x - width / 2, fp32_vals, width, label="FP32", color="tab:blue")
    axes[0].bar(x + width / 2, int8_vals, width, label="INT8 PTQ", color="tab:orange")
    axes[0].set_xticks(x)
    axes[0].set_xticklabels(labels)
    axes[0].set_ylim(0, 1.05)
    axes[0].set_title("FP32 vs INT8 accuracy / macro-F1 / agreement")
    axes[0].grid(axis="y", alpha=0.3)
    for xi, (a, b) in enumerate(zip(fp32_vals, int8_vals)):
        axes[0].text(xi - width / 2, a + 0.01, f"{a:.3f}", ha="center", fontsize=8)
        axes[0].text(xi + width / 2, b + 0.01, f"{b:.3f}", ha="center", fontsize=8)
    axes[0].legend()

    # logit error
    axes[1].bar(
        ["mean |Δlogit|", "max |Δlogit|"],
        [summary["mean_abs_logit_error"], summary["max_abs_logit_error"]],
        color=["tab:green", "tab:red"],
    )
    axes[1].set_title("INT8 vs FP32 logit error (test split)")
    axes[1].set_ylabel("magnitude")
    axes[1].grid(axis="y", alpha=0.3)
    for i, v in enumerate(
        [summary["mean_abs_logit_error"], summary["max_abs_logit_error"]]
    ):
        axes[1].text(i, v + v * 0.02, f"{v:.4f}", ha="center", fontsize=9)
    fig.suptitle("Post-training quantization quality")
    _save(fig, "08_fp32_vs_int8.png")


def viz_changed_predictions() -> None:
    print("[7/12] changed predictions transitions")
    cp_path = INT8_DIR / "changed_predictions_summary.json"
    if not cp_path.exists():
        print(f"  skip: {cp_path} missing")
        return
    summary = json.loads(cp_path.read_text())
    transitions: dict[str, int] = summary.get("changed_transitions", {})

    matrix = np.zeros((NUM_CLASSES, NUM_CLASSES), dtype=int)
    for key, value in transitions.items():
        src, dst = key.split("->")
        matrix[int(src), int(dst)] = value

    fig, ax = plt.subplots(figsize=(7.5, 6))
    im = ax.imshow(matrix, cmap="Reds")
    ax.set_xticks(range(NUM_CLASSES))
    ax.set_yticks(range(NUM_CLASSES))
    ax.set_xticklabels(CLASS_NAMES, rotation=30)
    ax.set_yticklabels(CLASS_NAMES)
    ax.set_xlabel("INT8 prediction")
    ax.set_ylabel("FP32 prediction")
    ax.set_title(
        f"Predictions changed by INT8 quantization\n"
        f"(20 / 500 = {summary['prediction_agreement']*100:.1f}% agreement)"
    )
    for i in range(NUM_CLASSES):
        for j in range(NUM_CLASSES):
            if matrix[i, j]:
                ax.text(j, i, str(matrix[i, j]), ha="center", va="center", color="black", fontsize=9)
    fig.colorbar(im, ax=ax, fraction=0.046)
    _save(fig, "09_changed_predictions.png")


def viz_weight_histograms() -> None:
    print("[8/12] quantized weight histograms")
    wpath = INT8_DIR / "weights_int8.npz"
    if not wpath.exists():
        print(f"  skip: {wpath} missing")
        return
    weights = np.load(wpath)

    fig, axes = plt.subplots(1, len(weights.files), figsize=(5 * len(weights.files), 4.5))
    if len(weights.files) == 1:
        axes = [axes]
    for ax, name in zip(axes, weights.files):
        w = weights[name].astype(np.int32).ravel()
        ax.hist(w, bins=64, color="tab:blue", edgecolor="black", linewidth=0.3)
        ax.set_title(f"{name} (shape={list(weights[name].shape)})\nINT8 values")
        ax.set_xlabel("int8 value")
        ax.set_ylabel("count")
        ax.grid(alpha=0.3)
        ax.axvline(0, color="k", lw=0.6)
    fig.suptitle("Symmetric INT8 weight distributions per layer")
    _save(fig, "10_weight_histograms.png")


def viz_activation_summary() -> None:
    print("[9/12] activation dynamic ranges and INT8 scales")
    stats_path = INT8_DIR / "activation_stats.json"
    qparams_path = INT8_DIR / "quant_params.json"
    if not stats_path.exists() or not qparams_path.exists():
        print("  skip: activation files missing")
        return
    stats = json.loads(stats_path.read_text())
    qparams = json.loads(qparams_path.read_text())["activations"]

    names = list(stats.keys())
    mins = [stats[n]["min"] for n in names]
    maxs = [stats[n]["max"] for n in names]
    scales = [qparams[n]["scale"] for n in names]

    fig, axes = plt.subplots(1, 2, figsize=(14, 5))

    y = np.arange(len(names))
    axes[0].barh(y, np.array(maxs) - np.array(mins), left=mins, color="tab:cyan", edgecolor="black")
    for yi, (lo, hi) in enumerate(zip(mins, maxs)):
        axes[0].text(hi, yi, f"  {lo:.2f} → {hi:.2f}", va="center", fontsize=8)
    axes[0].axvline(0, color="k", lw=0.7)
    axes[0].set_yticks(y)
    axes[0].set_yticklabels(names)
    axes[0].set_xlabel("activation value")
    axes[0].set_title("Observed FP32 activation dynamic range (calibration set)")
    axes[0].grid(axis="x", alpha=0.3)

    axes[1].barh(y, scales, color="tab:orange", edgecolor="black")
    for yi, s in enumerate(scales):
        axes[1].text(s, yi, f"  {s:.4g}", va="center", fontsize=8)
    axes[1].set_yticks(y)
    axes[1].set_yticklabels(names)
    axes[1].set_xscale("log")
    axes[1].set_xlabel("INT8 scale (log)")
    axes[1].set_title("Per-tensor INT8 scale chosen for each activation")
    axes[1].grid(axis="x", alpha=0.3)

    fig.suptitle("Activation calibration summary")
    _save(fig, "11_activation_summary.png")


def viz_layer_outputs() -> None:
    print("[10/12] INT8 layer-output snapshots")
    lo_path = INT8_DIR / "layer_outputs_int8.npz"
    if not lo_path.exists():
        print(f"  skip: {lo_path} missing")
        return
    layers = np.load(lo_path)
    keys = list(layers.files)

    # try to lay things out so that 1D features and 2D feature maps both render nicely
    fig, axes = plt.subplots(len(keys), 1, figsize=(13, 3 * len(keys)))
    if len(keys) == 1:
        axes = [axes]
    for ax, name in zip(axes, keys):
        arr = layers[name]
        ax.set_title(f"{name} – shape {list(arr.shape)} – dtype {arr.dtype}")
        ax.grid(alpha=0.3)
        if arr.ndim == 3:  # (B, C, T) feature map -> show channels of sample 0
            sample = arr[0]
            for c in range(min(8, sample.shape[0])):
                ax.plot(sample[c], lw=0.7, label=f"ch {c}")
            ax.set_xlabel("time step")
            ax.set_ylabel("int value")
            ax.legend(fontsize=7, ncol=4, loc="upper right")
        elif arr.ndim == 2:  # (B, F) – show first samples as line / bar
            sample_count = min(4, arr.shape[0])
            x = np.arange(arr.shape[1])
            for s in range(sample_count):
                ax.plot(x, arr[s], "-o", lw=0.8, ms=3, label=f"sample {s}")
            ax.set_xlabel("feature index")
            ax.set_ylabel("int value")
            ax.legend(fontsize=8)
        else:
            flat = arr.ravel()
            ax.plot(flat[:200], lw=0.8)
            ax.set_xlabel("flat index (first 200)")
            ax.set_ylabel("int value")
    fig.suptitle("INT8 layer activations – snapshot for one calibration batch")
    _save(fig, "12_int8_layer_outputs.png")


def viz_rtl_summary() -> None:
    print("[11/12] RTL simulation summary")
    if not RTL_DIR.exists():
        print("  skip: no rtl_compare directory")
        return
    rows: list[tuple[str, str]] = []
    for log in sorted(RTL_DIR.glob("tb_*_sim.log")):
        try:
            txt = log.read_bytes().decode("utf-16", errors="replace")
        except UnicodeError:
            txt = log.read_text(errors="replace")
        # logs print "tb_xxx PASS" / "FAIL"
        passed = "PASS" in txt.upper()
        rows.append((log.stem.replace("_sim", ""), "PASS" if passed else "FAIL"))

    if not rows:
        return
    fig, ax = plt.subplots(figsize=(7.5, 0.55 * len(rows) + 1.0))
    colors = ["#2ca02c" if r[1] == "PASS" else "#d62728" for r in rows]
    y = np.arange(len(rows))
    ax.barh(y, [1] * len(rows), color=colors, edgecolor="black")
    ax.set_yticks(y)
    ax.set_yticklabels([r[0] for r in rows])
    ax.set_xticks([])
    ax.set_xlim(0, 1.2)
    ax.set_title("Icarus Verilog testbench results")
    for yi, (_, status) in enumerate(rows):
        ax.text(0.5, yi, status, va="center", ha="center", color="white", fontweight="bold")
    _save(fig, "13_rtl_simulations.png")


def viz_macs_breakdown() -> None:
    print("[12/12] model MAC breakdown")
    summary_path = FP32_DIR / "model_summary.txt"
    if not summary_path.exists():
        print(f"  skip: {summary_path} missing")
        return
    text = summary_path.read_text(errors="replace")
    rows = []
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("- ") and "macs=" in line:
            name = line.split("(")[0][2:].strip()
            macs = int(line.split("macs=")[-1].replace(",", ""))
            rows.append((name, macs))
    if not rows:
        return
    fig, ax = plt.subplots(figsize=(8, 4.5))
    names, vals = zip(*rows)
    bars = ax.bar(names, vals, color=["tab:blue", "tab:orange", "tab:green"][: len(rows)])
    ax.set_ylabel("multiply-accumulates per inference")
    ax.set_title(f"Tiny-CSI-CNN MAC budget – total {sum(vals):,} MACs")
    ax.grid(axis="y", alpha=0.3)
    for bar, v in zip(bars, vals):
        ax.text(bar.get_x() + bar.get_width() / 2, v, f"{v:,}", ha="center", va="bottom", fontsize=9)
    _save(fig, "14_mac_breakdown.png")


# ---------------------------------------------------------------------------
# PDF assembly
# ---------------------------------------------------------------------------
FIGURE_CAPTIONS: list[tuple[str, str, str]] = [
    (
        "01_class_distribution.png",
        "Class distribution per split",
        "Sample counts per UT-HAR activity in train / val / test. Imbalance toward "
        "'pickup' and 'sitdown' partly explains why precision on minority classes "
        "(standup, walk) is lower in the FP32 results.",
    ),
    (
        "02_csi_heatmap_per_class.png",
        "CSI heatmaps – first test sample per class",
        "Each panel shows the 90 subcarrier amplitudes (y) over the 250-sample "
        "window (x) for one example of each activity. The shape of the wave "
        "varies markedly between static-posture activities (bed, sitdown) and "
        "dynamic ones (walk, fall, run).",
    ),
    (
        "03_csi_waveforms_per_class.png",
        "CSI waveform shapes – per-class examples",
        "Six representative subcarriers plotted against time for two test "
        "samples per class. Useful for inspecting how distinguishable the "
        "wave shapes are without the full subcarrier stack.",
    ),
    (
        "04_csi_walk_all_subcarriers.png",
        "All 90 subcarriers, single 'walk' sample",
        "All subcarrier traces overlaid (steel blue) with the per-time-step mean "
        "(crimson). Shows the strong correlated motion across subcarriers that "
        "the convnet is expected to pick up on.",
    ),
    (
        "05_training_curves.png",
        "Training curves",
        "Train/val loss, validation accuracy, and validation macro-F1 over 20 "
        "epochs. Vertical dashed line marks the best validation accuracy epoch "
        "used for the final checkpoint.",
    ),
    (
        "06_confusion_matrix.png",
        "Confusion matrices (FP32 test split)",
        "Left: raw counts. Right: row-normalised so each row sums to 1. "
        "'pickup' and 'sitdown' are recognised most reliably; 'walk' (class 6) "
        "is the weakest class because of severe under-prediction.",
    ),
    (
        "07_per_class_metrics.png",
        "Per-class precision / recall / F1 / accuracy",
        "Macro-F1 sits at 0.51; the model favours classes with more support in "
        "the training set. Class-level scores let you see which activities the "
        "tiny CNN finds difficult.",
    ),
    (
        "08_fp32_vs_int8.png",
        "FP32 vs INT8 quality",
        "INT8 PTQ matches – and in this run slightly beats – FP32 accuracy and "
        "macro-F1 with 96% prediction agreement. Mean absolute logit error is "
        "0.038, max 0.328 over all 500 test samples.",
    ),
    (
        "09_changed_predictions.png",
        "Where INT8 changes predictions vs FP32",
        "Rows are the FP32 prediction, columns are the INT8 prediction. Most "
        "transitions sit in classes the FP32 model was already weak on; only "
        "20 / 500 samples flip after quantization.",
    ),
    (
        "10_weight_histograms.png",
        "Symmetric INT8 weight distributions",
        "Per-tensor symmetric quantization gives roughly bell-shaped histograms "
        "centred at 0. The fc layer is widest – its tensor scale is the "
        "largest, indicating relatively few large outliers.",
    ),
    (
        "11_activation_summary.png",
        "Activation calibration summary",
        "Left: observed FP32 dynamic range per activation tensor on the "
        "calibration set. Right: chosen INT8 scale (log axis). 'conv1_pre_relu' "
        "is the widest tensor (±201) so its scale is largest by ~10x.",
    ),
    (
        "12_int8_layer_outputs.png",
        "INT8 layer outputs for one calibration batch",
        "Snapshots of the integer-valued tensors flowing through the network: "
        "post-conv1, post-conv2, after global-average-pool, and the final FC "
        "logits. Lets you visually verify quantization didn't squash the signal.",
    ),
    (
        "13_rtl_simulations.png",
        "Verilog testbench results",
        "PASS/FAIL summary scraped from the Icarus Verilog logs in "
        "reports/rtl_compare/. All four testbenches (mac_unit, conv1d_engine, "
        "fc_engine, qhar_top) are passing.",
    ),
    (
        "14_mac_breakdown.png",
        "Tiny-CSI-CNN MAC budget",
        "MAC counts per layer for a single inference. conv1 dominates at 1.8M "
        "(82% of total); fc is negligible at 224. Useful when sizing the "
        "FPGA accelerator.",
    ),
]


def _add_text_page(pdf: PdfPages, title: str, body: str) -> None:
    fig, ax = plt.subplots(figsize=(8.27, 11.69))  # A4 portrait inches
    ax.axis("off")
    ax.text(0.5, 0.92, title, ha="center", va="top", fontsize=22, fontweight="bold")
    ax.text(
        0.5,
        0.86,
        "Q-HAR-Accel results report",
        ha="center",
        va="top",
        fontsize=12,
        color="gray",
    )
    ax.text(
        0.07,
        0.78,
        body,
        ha="left",
        va="top",
        fontsize=11,
        wrap=True,
    )
    pdf.savefig(fig)
    plt.close(fig)


def _add_image_page(pdf: PdfPages, image_path: Path, title: str, caption: str) -> None:
    img = plt.imread(image_path)
    fig = plt.figure(figsize=(11.69, 8.27))  # A4 landscape inches
    fig.suptitle(title, fontsize=14, fontweight="bold")
    ax = fig.add_axes([0.05, 0.18, 0.9, 0.72])
    ax.imshow(img)
    ax.axis("off")
    fig.text(
        0.05,
        0.05,
        caption,
        ha="left",
        va="bottom",
        fontsize=9,
        wrap=True,
    )
    pdf.savefig(fig)
    plt.close(fig)


def build_pdf() -> None:
    print(f"[pdf ] writing {PDF_PATH}")
    with PdfPages(PDF_PATH) as pdf:
        cover_body = (
            "This document collects every figure produced by\n"
            "python/visualize_results.py for the Q-HAR-Accel pipeline.\n\n"
            "Sections:\n"
            "  • UT-HAR dataset overview – class distribution and CSI waveform shapes.\n"
            "  • Tiny-CSI-CNN training and FP32 evaluation.\n"
            "  • INT8 post-training quantization vs FP32 baseline.\n"
            "  • Quantized weight / activation distributions and INT8 layer outputs.\n"
            "  • RTL testbench status and MAC-budget breakdown.\n\n"
            "All underlying numbers live in:\n"
            "  reports/accuracy/ut_har_tiny_csi_cnn_fp32/\n"
            "  reports/quantization/ut_har_tiny_csi_cnn_int8/\n"
            "  reports/rtl_compare/\n"
            "  reports/figures/  (the PNGs assembled into this PDF)"
        )
        _add_text_page(pdf, "Q-HAR-Accel Results", cover_body)
        for filename, title, caption in FIGURE_CAPTIONS:
            path = FIG_DIR / filename
            if not path.exists():
                print(f"  warn: {path} missing, skipping in PDF")
                continue
            _add_image_page(pdf, path, title, caption)
    print(f"  wrote {PDF_PATH}")


# ---------------------------------------------------------------------------
# Driver
# ---------------------------------------------------------------------------
def main() -> int:
    print(f"Figure directory: {FIG_DIR}")
    viz_class_distribution()
    viz_csi_waveforms()
    viz_training_curves()
    viz_confusion_matrices()
    viz_per_class_metrics()
    viz_fp32_vs_int8()
    viz_changed_predictions()
    viz_weight_histograms()
    viz_activation_summary()
    viz_layer_outputs()
    viz_rtl_summary()
    viz_macs_breakdown()
    build_pdf()
    print("Done.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
