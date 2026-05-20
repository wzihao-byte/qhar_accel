"""Map an ESP32-CSI-Tool capture to UT-HAR's 90-channel layout.

UT-HAR samples have shape ``[90, 250]`` (90 subcarriers across 3 RX antennas of
the Intel 5300 NIC, 250 time steps per window). The ESP32-S3 ESP32-CSI-Tool
firmware emits ``len/2`` subcarriers per frame depending on bandwidth (64 for
HT20, 128 for HT40). To feed UT-HAR-trained checkpoints with a self-recorded
ESP32 stream we linearly resample the subcarrier axis to 90 dims; the time
axis is left untouched here so callers can pick their own sliding window at
inference time (the replay demo already does ``T=250`` cropping).

CLI::

    python -m python.data_prep.csi_to_uthar \\
        --capture data/captured/esp32_csi_20260518_120000.csv \\
        --out data/captured/esp32_csi_20260518_120000_uthar.npy \\
        --target_channels 90
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from ..datasets.esp32_csi import ESP32CSIRecording, load_esp32_csi_csv


def resample_subcarriers(
    amplitude_ct: np.ndarray,
    target_channels: int = 90,
) -> np.ndarray:
    """Linearly resample the channel axis of ``[C, T]`` → ``[target_channels, T]``.

    Linear interpolation is the cheapest reasonable choice — the subcarrier
    axis is dense and bandlimited, and we are matching layouts (Intel 5300
    aggregated 90 vs ESP32 raw 64/128) rather than upsampling a signal. Time
    axis is preserved verbatim.
    """

    if amplitude_ct.ndim != 2:
        raise ValueError(
            f"Expected 2D [C, T] amplitude array, got shape {amplitude_ct.shape}."
        )
    if target_channels <= 0:
        raise ValueError(f"target_channels must be positive, got {target_channels}.")

    src_channels, time_steps = amplitude_ct.shape
    if src_channels == target_channels:
        return np.ascontiguousarray(amplitude_ct, dtype=np.float32)
    if src_channels < 2:
        raise ValueError(
            f"Need at least 2 source subcarriers to interpolate, got {src_channels}."
        )

    src_axis = np.linspace(0.0, 1.0, num=src_channels, dtype=np.float64)
    dst_axis = np.linspace(0.0, 1.0, num=target_channels, dtype=np.float64)
    out = np.empty((target_channels, time_steps), dtype=np.float32)
    for t in range(time_steps):
        out[:, t] = np.interp(dst_axis, src_axis, amplitude_ct[:, t]).astype(np.float32)
    return out


def normalize_per_channel(amplitude_ct: np.ndarray, eps: float = 1e-6) -> np.ndarray:
    """Per-channel zero-mean / unit-std along the time axis.

    UT-HAR distributions vary on whether they ship pre-normalized arrays, so
    we do an in-recording normalization (per channel, across the capture)
    rather than baking in fixed mean/std constants that may not match the
    checkpoint's training scaling. Callers can skip this when the downstream
    pipeline does its own scaling.
    """

    mean = amplitude_ct.mean(axis=1, keepdims=True)
    std = amplitude_ct.std(axis=1, keepdims=True)
    return ((amplitude_ct - mean) / np.maximum(std, eps)).astype(np.float32)


def recording_to_uthar(
    recording: ESP32CSIRecording,
    target_channels: int = 90,
    normalize: bool = True,
) -> np.ndarray:
    """End-to-end ``[C_target, T]`` amplitude tensor in UT-HAR layout."""

    resampled = resample_subcarriers(recording.amplitude, target_channels=target_channels)
    if normalize:
        resampled = normalize_per_channel(resampled)
    return resampled


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Map ESP32-CSI capture to UT-HAR 90-channel layout.")
    parser.add_argument("--capture", type=str, required=True, help="Path to esp32_csi_*.csv.")
    parser.add_argument("--out", type=str, required=True, help="Output .npy path for the [C_target, T] array.")
    parser.add_argument(
        "--target_channels",
        type=int,
        default=90,
        help="Number of channels after subcarrier resampling (UT-HAR uses 90).",
    )
    parser.add_argument(
        "--no_normalize",
        action="store_true",
        help="Skip per-channel zero-mean / unit-std normalization.",
    )
    parser.add_argument(
        "--meta_out",
        type=str,
        default=None,
        help="Optional .json path for a small metadata sidecar (frame count, "
        "duration, RSSI mean).",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    capture_path = Path(args.capture).expanduser()
    out_path = Path(args.out).expanduser()
    out_path.parent.mkdir(parents=True, exist_ok=True)

    recording = load_esp32_csi_csv(capture_path)
    array = recording_to_uthar(
        recording,
        target_channels=args.target_channels,
        normalize=not args.no_normalize,
    )
    np.save(out_path, array)

    print(
        f"[csi_to_uthar] {capture_path.name}: "
        f"{recording.num_subcarriers} -> {args.target_channels} subcarriers, "
        f"{array.shape[1]} frames, normalized={not args.no_normalize}."
    )
    print(f"[csi_to_uthar] saved {out_path}")

    if args.meta_out:
        meta_path = Path(args.meta_out).expanduser()
        meta_path.parent.mkdir(parents=True, exist_ok=True)
        duration_ms = 0
        if recording.host_unix_ms.size >= 2:
            duration_ms = int(recording.host_unix_ms[-1] - recording.host_unix_ms[0])
        meta = {
            "source_csv": str(capture_path),
            "output_npy": str(out_path),
            "source_subcarriers": recording.num_subcarriers,
            "target_channels": int(args.target_channels),
            "num_frames": int(array.shape[1]),
            "duration_ms": duration_ms,
            "rssi_mean": float(recording.rssi.mean()) if recording.rssi.size else 0.0,
            "normalized": not args.no_normalize,
        }
        meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
        print(f"[csi_to_uthar] meta {meta_path}")


if __name__ == "__main__":
    main()
