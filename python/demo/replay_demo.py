"""Replay demo: run INT8 golden inference over a sliding window on a CSI
stream and render the class-prediction time axis as a GIF / PNG.

Stream source:
- ``--csi_file path``: load a numeric CSV (rows are time steps, columns are
  CSI channels) -- this is the path real ESP32-captured data will take once
  Stage 12 lands.
- Otherwise: synthesize a stream by concatenating N test-set samples (one
  every ``--time_steps`` time steps) so the demo runs without real captures.

Output: a 3-panel figure with ground-truth labels (top), the per-channel
mean CSI magnitude trace (middle), and INT8-predicted class bands (bottom).
When ``--output`` ends in ``.gif`` the panels are rendered as a cumulative
left-to-right reveal; otherwise a static PNG is written.
"""

from __future__ import annotations

import argparse
import time
from pathlib import Path
from typing import Any

import matplotlib.animation as animation
import matplotlib.pyplot as plt
import numpy as np
import torch
from matplotlib.colors import ListedColormap

from ..datasets import get_dataloaders
from ..golden_int8 import build_int8_golden
from ..utils import (
    ensure_dir,
    load_yaml,
    resolve_device,
    resolve_project_path,
    seed_everything,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="INT8 golden replay demo for HWTcnCSI.")
    parser.add_argument("--config", type=str, required=True, help="Path to YAML config.")
    parser.add_argument("--checkpoint", type=str, required=False, default=None,
                        help="Optional FP32 checkpoint (kept for parity with golden_int8 CLI; not used here).")
    parser.add_argument("--quant_dir", type=str, required=True,
                        help="Directory with quant_params.json + INT8 weights / biases.")
    parser.add_argument("--csi_file", type=str, default=None,
                        help="CSV input stream. If omitted, a synthetic stream is built from the test set.")
    parser.add_argument("--num_samples", type=int, default=12,
                        help="Number of test samples to concatenate when --csi_file is not provided.")
    parser.add_argument("--stride", type=int, default=50,
                        help="Sliding-window stride in time steps.")
    parser.add_argument("--output", type=str, default=None,
                        help="Output path. Defaults to reports/demo/replay_<ts>.gif")
    parser.add_argument("--requant_mode", choices=["float", "hardware", "hardware_round"],
                        default="hardware_round",
                        help="INT8 golden requantization mode (matches RTL when 'hardware_round').")
    parser.add_argument("--seed", type=int, default=42, help="Seed for sample selection.")
    parser.add_argument("--animation_frames", type=int, default=40,
                        help="Number of frames when output is a GIF.")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    seed_everything(int(args.seed))

    config = load_yaml(resolve_project_path(args.config))
    dataset_cfg = config.get("dataset", {})
    num_classes = int(dataset_cfg.get("num_classes", 7))
    channels = int(dataset_cfg.get("channels", 90))
    time_steps = int(dataset_cfg.get("time_steps", 250))

    if args.csi_file:
        stream, true_labels = _load_csv_stream(args.csi_file, channels=channels)
    else:
        stream, true_labels = _build_test_stream(
            config, num_samples=int(args.num_samples), seed=int(args.seed)
        )

    quant_dir = resolve_project_path(args.quant_dir)
    golden = build_int8_golden(
        config=config, quant_dir=quant_dir, requant_mode=str(args.requant_mode)
    )

    starts, preds = _sliding_predictions(
        stream=stream,
        golden=golden,
        window=time_steps,
        stride=int(args.stride),
    )

    if args.output:
        out_path = Path(args.output)
    else:
        ensure_dir(Path("reports/demo"))
        out_path = Path("reports/demo") / f"replay_{int(time.time())}.gif"
    out_path.parent.mkdir(parents=True, exist_ok=True)

    if out_path.suffix.lower() == ".gif":
        _render_gif(
            stream=stream,
            true_labels=true_labels,
            starts=starts,
            preds=preds,
            window=time_steps,
            num_classes=num_classes,
            out_path=out_path,
            frames=int(args.animation_frames),
        )
    else:
        _render_static(
            stream=stream,
            true_labels=true_labels,
            starts=starts,
            preds=preds,
            window=time_steps,
            num_classes=num_classes,
            out_path=out_path,
        )

    print(f"Replay demo written to {out_path}")
    print(f"  stream length: {stream.shape[1]} time steps; windows: {len(starts)} (stride={args.stride})")
    if true_labels is not None:
        agree = int(sum(int(p) == int(true_labels[s]) for s, p in zip(starts, preds)))
        print(f"  window center agreement vs ground truth: {agree}/{len(preds)}")


def _build_test_stream(
    config: dict[str, Any],
    num_samples: int,
    seed: int,
) -> tuple[np.ndarray, np.ndarray | None]:
    """Concatenate ``num_samples`` test-set samples along the time axis.

    Returns the stream and a 1-D ground-truth label per time step.
    """

    dataset_cfg = config.get("dataset", {})
    train_cfg = config.get("train", {})
    dataloaders = get_dataloaders(
        dataset_name=dataset_cfg.get("name", "synthetic"),
        data_root=resolve_project_path(dataset_cfg.get("data_root", "data")),
        batch_size=1,
        num_workers=0,
        seed=int(train_cfg.get("seed", 42)),
    )
    test_ds = dataloaders["test"].dataset
    total = len(test_ds)
    rng = np.random.default_rng(int(seed))
    pick_count = min(int(num_samples), total)
    indices = rng.choice(total, size=pick_count, replace=False)
    indices = np.sort(indices)

    chunks: list[np.ndarray] = []
    labels: list[np.ndarray] = []
    for idx in indices:
        x, y = test_ds[int(idx)]
        x_np = x.detach().cpu().numpy().astype(np.float32)  # [C, T]
        chunks.append(x_np)
        labels.append(np.full(x_np.shape[-1], int(y), dtype=np.int64))

    stream = np.concatenate(chunks, axis=-1).astype(np.float32)
    label_stream = np.concatenate(labels, axis=-1)
    return stream, label_stream


def _load_csv_stream(
    csi_file: str | Path,
    channels: int,
) -> tuple[np.ndarray, None]:
    """Load a 2-D CSV stream. Expects rows = time steps, columns = channels.

    The caller-supplied file path will eventually point to a real ESP32-CSI
    capture. For now this helper only does the bare-minimum reshape so the
    pipeline runs end-to-end once that capture exists.
    """

    array = np.genfromtxt(csi_file, delimiter=",", dtype=np.float32)
    if array.ndim != 2:
        raise ValueError(
            f"Expected 2D CSV at {csi_file} (rows=time steps, cols=channels); got shape {array.shape}."
        )
    if array.shape[1] == channels:
        stream = array.T  # [C, T]
    elif array.shape[0] == channels:
        stream = array  # already [C, T]
    else:
        raise ValueError(
            f"CSV at {csi_file} has shape {array.shape}; expected one axis to equal channels={channels}."
        )
    return stream.astype(np.float32), None


def _sliding_predictions(
    stream: np.ndarray,
    golden: Any,
    window: int,
    stride: int,
) -> tuple[list[int], list[int]]:
    if stream.shape[1] < window:
        raise ValueError(
            f"Stream length {stream.shape[1]} is shorter than the model window {window}."
        )
    starts: list[int] = []
    preds: list[int] = []
    last_start = stream.shape[1] - window
    for start in range(0, last_start + 1, stride):
        chunk = stream[:, start : start + window]
        x = torch.from_numpy(np.ascontiguousarray(chunk[None, :, :])).to(torch.float32)
        out = golden.forward(x)
        logits = out["logits_int8"]
        pred = int(torch.argmax(logits, dim=-1).item())
        starts.append(int(start))
        preds.append(pred)
    return starts, preds


def _class_cmap(num_classes: int) -> ListedColormap:
    base = plt.get_cmap("tab10", 10).colors
    if num_classes <= 10:
        return ListedColormap(base[:num_classes])
    extras = plt.get_cmap("tab20", 20).colors
    return ListedColormap(extras[:num_classes])


def _band_array(
    starts: list[int],
    values: list[int],
    window: int,
    total: int,
) -> np.ndarray:
    """Build a 1-D color-index array of length ``total`` from sliding windows.

    Each window's value is written to its center half so overlapping windows
    don't smear classes across the entire stream. Missing positions stay at -1.
    """

    band = np.full(total, -1, dtype=np.int64)
    if not starts:
        return band
    half = window // 2
    for start, value in zip(starts, values):
        center = start + half
        lo = max(0, center - max(1, window // 4))
        hi = min(total, center + max(1, window // 4))
        band[lo:hi] = int(value)
    # Fill any gaps with nearest valid neighbour for a continuous look.
    valid = band >= 0
    if valid.any():
        idx = np.where(valid, np.arange(total), -1)
        # Forward fill.
        for i in range(1, total):
            if idx[i] == -1:
                idx[i] = idx[i - 1]
        # Backward fill leading gap.
        for i in range(total - 2, -1, -1):
            if idx[i] == -1:
                idx[i] = idx[i + 1]
        band = band[idx]
    return band


def _render_panels(
    fig: plt.Figure,
    stream: np.ndarray,
    true_labels: np.ndarray | None,
    pred_band: np.ndarray,
    num_classes: int,
    reveal_to: int | None = None,
) -> None:
    fig.clf()
    cmap = _class_cmap(num_classes)
    total = stream.shape[1]
    reveal = total if reveal_to is None else max(1, min(total, reveal_to))

    axes = fig.subplots(3, 1, sharex=True, gridspec_kw={"height_ratios": [1, 3, 1]})

    if true_labels is not None:
        gt = true_labels.copy()
        gt[reveal:] = -1
        axes[0].imshow(
            gt[None, :], aspect="auto", cmap=cmap, vmin=0, vmax=max(1, num_classes - 1),
            extent=(0, total, 0, 1),
        )
        axes[0].set_yticks([])
        axes[0].set_title("Ground truth class (time -->)")
    else:
        axes[0].set_visible(False)

    magnitude = np.abs(stream).mean(axis=0)
    visible = magnitude.copy()
    visible[reveal:] = np.nan
    axes[1].plot(np.arange(total), visible, color="#222", linewidth=0.6)
    axes[1].set_ylabel("|CSI| mean over channels")
    axes[1].set_xlim(0, total)

    pred = pred_band.copy()
    pred[reveal:] = -1
    axes[2].imshow(
        pred[None, :], aspect="auto", cmap=cmap, vmin=0, vmax=max(1, num_classes - 1),
        extent=(0, total, 0, 1),
    )
    axes[2].set_yticks([])
    axes[2].set_title("INT8 golden predicted class")
    axes[2].set_xlabel("Time step")


def _render_static(
    stream: np.ndarray,
    true_labels: np.ndarray | None,
    starts: list[int],
    preds: list[int],
    window: int,
    num_classes: int,
    out_path: Path,
) -> None:
    pred_band = _band_array(starts, preds, window, stream.shape[1])
    fig = plt.figure(figsize=(10, 4.5))
    _render_panels(fig, stream, true_labels, pred_band, num_classes, reveal_to=None)
    fig.tight_layout()
    fig.savefig(out_path, dpi=110)
    plt.close(fig)


def _render_gif(
    stream: np.ndarray,
    true_labels: np.ndarray | None,
    starts: list[int],
    preds: list[int],
    window: int,
    num_classes: int,
    out_path: Path,
    frames: int,
) -> None:
    pred_band = _band_array(starts, preds, window, stream.shape[1])
    fig = plt.figure(figsize=(10, 4.5))
    total = stream.shape[1]
    reveal_points = np.linspace(window, total, num=max(2, frames)).astype(np.int64)

    def _update(frame_idx: int) -> list:
        _render_panels(fig, stream, true_labels, pred_band, num_classes, reveal_to=int(reveal_points[frame_idx]))
        fig.tight_layout()
        return []

    anim = animation.FuncAnimation(
        fig, _update, frames=len(reveal_points), interval=100, blit=False
    )
    writer = animation.PillowWriter(fps=10)
    anim.save(out_path, writer=writer)
    plt.close(fig)


if __name__ == "__main__":
    main()
