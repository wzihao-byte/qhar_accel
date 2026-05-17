"""Synthesize an 8th "noactivity" class for UT-HAR.

Picks the temporally quietest fraction of the UT-HAR training samples to
derive per-channel CSI statistics, then samples new tensors of shape
``[C, T]`` from a per-channel Gaussian. The synthetic samples are written to
``data/UT_HAR_unknown/{split}_data.npy`` and ``{split}_label.npy`` with label
value ``7`` (the 8th class), one set per train/val/test split.

This deliberately does *not* re-label any original UT-HAR sample: the
synthetic unknowns live in a separate file tree so the loader in
:mod:`python.datasets.ut_har_unknown` can keep the 7 original classes intact
and append the new class on top.

Why "quietest training samples":
- Temporal variance ``var(sample, axis=-1).mean(axis=-1)`` is a cheap proxy
  for how stationary the CSI signature is.
- Empirically, low-variance samples represent intervals where the channel
  state is closer to no-motion behaviour.
- The per-channel mean and std of this quiet subset gives a reasonable
  parametric model of "static CSI", which we then perturb with Gaussian
  noise scaled by per-channel std.

Usage::

    python -m python.data_prep.synthesize_noactivity \\
        --ut_har_root data/UT_HAR \\
        --out_root data/UT_HAR_unknown \\
        --quiet_fraction 0.10 \\
        --noise_scale 1.0 \\
        --unknown_ratio 0.10 \\
        --seed 42
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np

from ..datasets.ut_har import UTHARDataset


UNKNOWN_LABEL = 7


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Synthesize an 8th UT-HAR noactivity class.")
    parser.add_argument("--ut_har_root", type=str, default="data", help="data/ root or data/UT_HAR/ directly.")
    parser.add_argument("--out_root", type=str, default="data/UT_HAR_unknown", help="Output directory.")
    parser.add_argument(
        "--quiet_fraction",
        type=float,
        default=0.10,
        help="Fraction of training samples treated as the quiet basis for CSI statistics.",
    )
    parser.add_argument(
        "--noise_scale",
        type=float,
        default=1.0,
        help="Multiplier on per-channel std when sampling synthetic noactivity tensors.",
    )
    parser.add_argument(
        "--unknown_ratio",
        type=float,
        default=0.10,
        help="Per-split: number of synthetic samples = round(split_size * unknown_ratio).",
    )
    parser.add_argument("--seed", type=int, default=42, help="Seed for reproducible synthesis.")
    parser.add_argument("--channels", type=int, default=90)
    parser.add_argument("--time_steps", type=int, default=250)
    parser.add_argument(
        "--force",
        action="store_true",
        help="Overwrite existing output files.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()

    out_root = Path(args.out_root)
    out_root.mkdir(parents=True, exist_ok=True)

    rng = np.random.default_rng(args.seed)

    train_ds = UTHARDataset(
        data_root=args.ut_har_root,
        split="train",
        channels=args.channels,
        time_steps=args.time_steps,
        seed=args.seed,
    )
    train_data = train_ds.data.numpy()
    channel_mean, channel_std = _quiet_channel_stats(
        train_data,
        quiet_fraction=float(args.quiet_fraction),
    )

    summary_lines: list[str] = []
    for split in ("train", "val", "test"):
        out_data_path = out_root / f"{split}_data.npy"
        out_label_path = out_root / f"{split}_label.npy"
        if not args.force and out_data_path.exists() and out_label_path.exists():
            existing = np.load(out_data_path)
            summary_lines.append(
                f"  {split}: skipped ({len(existing)} samples already at {out_data_path})"
            )
            continue

        split_ds = UTHARDataset(
            data_root=args.ut_har_root,
            split=split,
            channels=args.channels,
            time_steps=args.time_steps,
            seed=args.seed,
        )
        split_count = len(split_ds)
        target_count = max(1, int(round(split_count * float(args.unknown_ratio))))
        synthetic = _synthesize_split(
            rng=rng,
            target_count=target_count,
            channel_mean=channel_mean,
            channel_std=channel_std,
            noise_scale=float(args.noise_scale),
            time_steps=int(args.time_steps),
        )
        labels = np.full(target_count, UNKNOWN_LABEL, dtype=np.int64)
        np.save(out_data_path, synthetic)
        np.save(out_label_path, labels)
        summary_lines.append(
            f"  {split}: wrote {target_count} synthetic samples to {out_data_path}"
        )

    print(f"Synthesized noactivity class (label={UNKNOWN_LABEL}) into {out_root}:")
    print(f"  source train samples: {len(train_data)} (quiet fraction={args.quiet_fraction})")
    print(f"  per-channel mean span: {channel_mean.min():.4f} .. {channel_mean.max():.4f}")
    print(f"  per-channel std  span: {channel_std.min():.4f} .. {channel_std.max():.4f}")
    for line in summary_lines:
        print(line)


def _quiet_channel_stats(
    train_data: np.ndarray,
    quiet_fraction: float,
) -> tuple[np.ndarray, np.ndarray]:
    if train_data.ndim != 3:
        raise ValueError(f"Expected train data shape [N, C, T], got {train_data.shape}.")
    if not 0.0 < quiet_fraction <= 1.0:
        raise ValueError(f"quiet_fraction must be in (0, 1], got {quiet_fraction}.")

    # Per-sample mean temporal variance; lower = stationary-er CSI.
    temporal_variance = train_data.var(axis=-1).mean(axis=-1)
    order = np.argsort(temporal_variance)
    quiet_count = max(1, int(round(quiet_fraction * len(train_data))))
    quiet_samples = train_data[order[:quiet_count]]
    channel_mean = quiet_samples.mean(axis=(0, 2)).astype(np.float32)
    channel_std = quiet_samples.std(axis=(0, 2)).astype(np.float32)
    # Avoid zero std collapsing all draws to the channel mean.
    channel_std = np.maximum(channel_std, 1e-3)
    return channel_mean, channel_std


def _synthesize_split(
    rng: np.random.Generator,
    target_count: int,
    channel_mean: np.ndarray,
    channel_std: np.ndarray,
    noise_scale: float,
    time_steps: int,
) -> np.ndarray:
    channels = int(channel_mean.shape[0])
    noise = rng.standard_normal(size=(target_count, channels, time_steps)).astype(np.float32)
    return (
        channel_mean[None, :, None]
        + noise * (channel_std[None, :, None] * float(noise_scale))
    ).astype(np.float32)


if __name__ == "__main__":
    main()
