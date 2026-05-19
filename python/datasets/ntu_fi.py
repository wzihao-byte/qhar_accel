"""NTU-Fi HAR loader (CSI amplitude) for HWTcnCSI cross-dataset evidence.

The dataset is described in "EfficientFi: Towards Large-Scale Lightweight Wifi
Sensing via CSI Compression" and packaged for download via the
xyanchen/WiFi-CSI-Sensing-Benchmark distribution. On disk the expected layout
is::

    data/NTU-Fi_HAR/
        train_amp/
            <class_name>/*.mat   # one .mat per CSI sample
        test_amp/
            <class_name>/*.mat

Each .mat carries a single 3 x 114 x 2000 amplitude array. We mirror the
benchmark's preprocessing:

- downsample time axis by 4 (``x[:, ::4]`` -> 500 time steps),
- normalize ``(x - 42.3199) / 4.9802``,
- flatten the 3 antennas onto the channel axis -> shape ``[342, 500]``.

NTU-Fi only ships a train and a test split. We deterministically carve a 10%
validation slice off the train split (per-class stratified, seeded by the
``seed`` argument) so the pipeline matches the train/val/test triple the rest
of the code expects.

Classes (label order matches sorted directory names so loaders stay stable
across hosts): box, circle, clean, fall, run, walk.
"""

from __future__ import annotations

from pathlib import Path
from typing import Literal

import numpy as np
import torch
from scipy.io import loadmat
from torch.utils.data import Dataset


SplitName = Literal["train", "val", "test"]

NTU_FI_HAR_CLASSES: tuple[str, ...] = ("box", "circle", "clean", "fall", "run", "walk")

NTU_FI_HAR_NORM_MEAN = 42.3199
NTU_FI_HAR_NORM_STD = 4.9802


class NTUFiHARDataset(Dataset):
    """NTU-Fi HAR with 6 activity classes and shape ``[342, 500]`` per sample.

    Parameters
    ----------
    data_root :
        Directory containing ``NTU-Fi_HAR/`` (or the ``NTU-Fi_HAR`` directory
        itself). Resolved with the same precedence rules as
        :class:`UTHARDataset`.
    split :
        ``train``, ``val``, or ``test``. ``val`` is a 10% stratified carve-out
        of the train split, deterministic given ``seed``.
    channels :
        Defaults to 342 (3 antennas times 114 subcarriers). Pass 114 to use a
        single antenna -- the loader will still raise if the configured value
        does not match the loaded array shape.
    time_steps :
        Number of time samples after downsample-by-4 (default 500).
    seed :
        Used only for the deterministic train/val carve.
    val_fraction :
        Fraction of the train split set aside as validation (default 0.10).
    """

    def __init__(
        self,
        data_root: str | Path,
        split: SplitName = "train",
        channels: int = 342,
        time_steps: int = 500,
        seed: int = 1234,
        val_fraction: float = 0.10,
    ) -> None:
        if split not in {"train", "val", "test"}:
            raise ValueError(f"Unsupported split '{split}'.")
        if not 0.0 < val_fraction < 1.0:
            raise ValueError(f"val_fraction must be in (0, 1), got {val_fraction}.")

        self.data_root = Path(data_root).expanduser()
        self.split = split
        self.channels = int(channels)
        self.time_steps = int(time_steps)
        self.seed = int(seed)

        root = _resolve_ntu_fi_root(self.data_root)
        if root is None:
            raise FileNotFoundError(_missing_ntu_fi_message(self.data_root))
        self.ntu_fi_root = root

        if split == "test":
            data, labels = _load_ntu_fi_split_dir(
                root / "test_amp",
                channels=self.channels,
                time_steps=self.time_steps,
            )
        else:
            data, labels = _load_ntu_fi_split_dir(
                root / "train_amp",
                channels=self.channels,
                time_steps=self.time_steps,
            )
            keep = _train_val_indices(
                labels=labels,
                split="train" if split == "train" else "val",
                val_fraction=val_fraction,
                seed=self.seed,
            )
            data = data[keep]
            labels = labels[keep]

        self.data = torch.from_numpy(np.ascontiguousarray(data))
        self.labels = torch.from_numpy(np.ascontiguousarray(labels))

    def __len__(self) -> int:
        return int(self.labels.shape[0])

    def __getitem__(self, index: int) -> tuple[torch.Tensor, torch.Tensor]:
        return self.data[index], self.labels[index]


def _resolve_ntu_fi_root(data_root: Path) -> Path | None:
    candidates = [
        data_root,
        data_root / "NTU-Fi_HAR",
        data_root / "NTU_Fi_HAR",
        data_root / "data" / "NTU-Fi_HAR",
    ]
    for candidate in candidates:
        if (candidate / "train_amp").is_dir() and (candidate / "test_amp").is_dir():
            return candidate
    return None


def _load_ntu_fi_split_dir(
    split_root: Path,
    channels: int,
    time_steps: int,
) -> tuple[np.ndarray, np.ndarray]:
    class_dirs = sorted(
        path for path in split_root.iterdir() if path.is_dir()
    )
    if not class_dirs:
        raise FileNotFoundError(f"No class subdirectories under {split_root}.")

    samples: list[np.ndarray] = []
    labels: list[int] = []
    class_to_idx = {name: idx for idx, name in enumerate(NTU_FI_HAR_CLASSES)}

    for class_dir in class_dirs:
        class_name = class_dir.name
        if class_name not in class_to_idx:
            raise ValueError(
                f"Unexpected NTU-Fi class directory {class_dir.name!r} under "
                f"{split_root}; expected one of {NTU_FI_HAR_CLASSES}."
            )
        label_idx = class_to_idx[class_name]
        mat_files = sorted(class_dir.glob("*.mat"))
        if not mat_files:
            raise FileNotFoundError(f"No .mat files under {class_dir}.")
        for mat_path in mat_files:
            sample = _load_one_sample(mat_path, channels=channels, time_steps=time_steps)
            samples.append(sample)
            labels.append(label_idx)

    data = np.stack(samples, axis=0).astype(np.float32)
    labels_arr = np.asarray(labels, dtype=np.int64)
    return data, labels_arr


def _load_one_sample(
    mat_path: Path,
    channels: int,
    time_steps: int,
) -> np.ndarray:
    raw = loadmat(str(mat_path))
    # The .mat files in the SenseFi NTU-Fi distribution use a single non-meta
    # array; pick the largest numeric ndarray to stay robust to the field name.
    candidate: np.ndarray | None = None
    for key, value in raw.items():
        if key.startswith("__"):
            continue
        if isinstance(value, np.ndarray) and value.dtype.kind in {"f", "i", "u"}:
            if candidate is None or value.size > candidate.size:
                candidate = value
    if candidate is None:
        raise ValueError(f"No numeric array found inside {mat_path}.")

    arr = np.asarray(candidate, dtype=np.float32)
    # The SenseFi NTU-Fi distribution ships two on-disk layouts: the raw
    # (3, 114, 2000) cube, or a pre-flattened (342, 2000) matrix. Accept both.
    if arr.ndim == 3:
        flat_channels = int(arr.shape[0]) * int(arr.shape[1])
        if flat_channels != channels:
            raise ValueError(
                f"{mat_path}: expected channels={channels} after flattening "
                f"antennas x subcarriers, got {flat_channels} (shape {arr.shape})."
            )
        arr = arr.reshape(flat_channels, arr.shape[-1])
    elif arr.ndim == 2:
        if arr.shape[0] != channels:
            raise ValueError(
                f"{mat_path}: expected pre-flattened shape ({channels}, time), "
                f"got {arr.shape}."
            )
    else:
        raise ValueError(
            f"{mat_path}: expected 2D ({channels}, time) or 3D "
            f"(antennas, subcarriers, time) array, got {arr.shape}."
        )

    # Downsample time axis if longer than time_steps and divisible.
    if arr.shape[-1] > time_steps and arr.shape[-1] % time_steps == 0:
        stride = arr.shape[-1] // time_steps
        arr = arr[..., ::stride]
    if arr.shape[-1] != time_steps:
        raise ValueError(
            f"{mat_path}: time axis length {arr.shape[-1]} did not reduce to "
            f"time_steps={time_steps} via integer stride."
        )

    # Mirror SenseFi normalization on amplitudes.
    arr = (arr - NTU_FI_HAR_NORM_MEAN) / NTU_FI_HAR_NORM_STD
    return arr


def _train_val_indices(
    labels: np.ndarray,
    split: SplitName,
    val_fraction: float,
    seed: int,
) -> np.ndarray:
    """Per-class stratified val carve, deterministic on ``seed``."""

    rng = np.random.default_rng(seed)
    val_indices: list[int] = []
    train_indices: list[int] = []
    for class_idx in range(len(NTU_FI_HAR_CLASSES)):
        cls_positions = np.where(labels == class_idx)[0]
        if cls_positions.size == 0:
            continue
        permuted = cls_positions.copy()
        rng.shuffle(permuted)
        val_count = max(1, int(round(val_fraction * permuted.size)))
        if val_count >= permuted.size:
            val_count = max(1, permuted.size - 1)
        val_indices.extend(permuted[:val_count].tolist())
        train_indices.extend(permuted[val_count:].tolist())

    picked = val_indices if split == "val" else train_indices
    return np.sort(np.asarray(picked, dtype=np.int64))


def _missing_ntu_fi_message(data_root: Path) -> str:
    return (
        "NTU-Fi_HAR files not found. Expected layout under "
        f"{data_root}/NTU-Fi_HAR/:\n"
        "    train_amp/<class_name>/*.mat\n"
        "    test_amp/<class_name>/*.mat\n"
        "Classes (sorted): " + ", ".join(NTU_FI_HAR_CLASSES) + "\n"
        "Download from the SenseFi benchmark Google Drive:\n"
        "    https://drive.google.com/drive/folders/1R0R8SlVbLI1iUFQCzh_mH90H_4CW2iwt"
    )
