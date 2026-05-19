from __future__ import annotations

import random
from pathlib import Path
from typing import Literal

import numpy as np
import torch
from torch.utils.data import DataLoader

from .esp32_csi import ESP32CSIFrame, ESP32CSIRecording, load_esp32_csi_csv
from .ntu_fi import NTUFiHARDataset
from .synthetic_csi import SyntheticCSIDataset
from .ut_har import UTHARDataset
from .ut_har_unknown import UTHARUnknownDataset


DatasetName = Literal["ut_har", "ut_har_unknown", "ntu_fi_har", "synthetic"]


def get_dataloaders(
    dataset_name: DatasetName | str,
    data_root: str | Path = "data",
    batch_size: int = 32,
    num_workers: int = 0,
    seed: int = 1234,
) -> dict[str, DataLoader]:
    """Build deterministic train/val/test dataloaders.

    Returns a dictionary with ``train``, ``val``, and ``test`` keys. All samples
    are shaped as ``[B, C, T]`` once batched by PyTorch.
    """

    if batch_size <= 0:
        raise ValueError("batch_size must be positive.")
    if num_workers < 0:
        raise ValueError("num_workers must be zero or greater.")

    normalized_name = dataset_name.lower().strip()
    if normalized_name == "synthetic":
        datasets = {
            split: SyntheticCSIDataset(split=split, seed=seed)
            for split in ("train", "val", "test")
        }
    elif normalized_name == "ut_har":
        datasets = {
            split: UTHARDataset(data_root=data_root, split=split, seed=seed)
            for split in ("train", "val", "test")
        }
    elif normalized_name == "ut_har_unknown":
        datasets = {
            split: UTHARUnknownDataset(data_root=data_root, split=split, seed=seed)
            for split in ("train", "val", "test")
        }
    elif normalized_name == "ntu_fi_har":
        datasets = {
            split: NTUFiHARDataset(data_root=data_root, split=split, seed=seed)
            for split in ("train", "val", "test")
        }
    else:
        raise ValueError(
            f"Unsupported dataset_name '{dataset_name}'. Expected 'ut_har', "
            "'ut_har_unknown', 'ntu_fi_har', or 'synthetic'."
        )

    generator = torch.Generator()
    generator.manual_seed(seed)

    return {
        "train": DataLoader(
            datasets["train"],
            batch_size=batch_size,
            shuffle=True,
            num_workers=num_workers,
            worker_init_fn=_seed_worker,
            generator=generator,
        ),
        "val": DataLoader(
            datasets["val"],
            batch_size=batch_size,
            shuffle=False,
            num_workers=num_workers,
            worker_init_fn=_seed_worker,
        ),
        "test": DataLoader(
            datasets["test"],
            batch_size=batch_size,
            shuffle=False,
            num_workers=num_workers,
            worker_init_fn=_seed_worker,
        ),
    }


def _seed_worker(worker_id: int) -> None:
    worker_seed = torch.initial_seed() % 2**32
    np.random.seed(worker_seed)
    random.seed(worker_seed)


__all__ = [
    "ESP32CSIFrame",
    "ESP32CSIRecording",
    "NTUFiHARDataset",
    "SyntheticCSIDataset",
    "UTHARDataset",
    "UTHARUnknownDataset",
    "get_dataloaders",
    "load_esp32_csi_csv",
]
