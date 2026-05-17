"""UT-HAR + synthesized 8th unknown class.

Wraps :class:`UTHARDataset` and concatenates synthetic noactivity samples
produced by :mod:`python.data_prep.synthesize_noactivity` (written under
``data/UT_HAR_unknown/``). The unknown samples carry label ``7`` so the
combined dataset has class indices ``0..7`` with 8 total classes.

The loader is deterministic: the unknown samples are appended after the
original UT-HAR samples in a fixed order, so train/val/test splits remain
reproducible across runs.
"""

from __future__ import annotations

from pathlib import Path
from typing import Literal

import numpy as np
import torch
from torch.utils.data import Dataset

from .ut_har import UTHARDataset


SplitName = Literal["train", "val", "test"]

UNKNOWN_LABEL = 7


class UTHARUnknownDataset(Dataset):
    """UT-HAR (7 classes) plus a synthesized 8th noactivity class.

    Looks for ``data/UT_HAR_unknown/{split}_data.npy`` and
    ``{split}_label.npy``. If either file is missing, a clear error is raised
    pointing to ``python -m python.data_prep.synthesize_noactivity``.
    """

    def __init__(
        self,
        data_root: str | Path,
        split: SplitName = "train",
        channels: int = 90,
        time_steps: int = 250,
        seed: int = 1234,
    ) -> None:
        self.base = UTHARDataset(
            data_root=data_root,
            split=split,
            channels=channels,
            time_steps=time_steps,
            seed=seed,
        )

        unknown_root = _resolve_unknown_root(data_root)
        data_path = unknown_root / f"{split}_data.npy"
        label_path = unknown_root / f"{split}_label.npy"
        if not data_path.exists() or not label_path.exists():
            raise FileNotFoundError(
                f"Missing synthetic noactivity files for split={split} under {unknown_root}.\n"
                "Run: python -m python.data_prep.synthesize_noactivity --out_root "
                f"{unknown_root}"
            )

        unknown_data = np.load(data_path).astype(np.float32)
        unknown_labels = np.load(label_path).astype(np.int64)
        if unknown_data.ndim != 3:
            raise ValueError(
                f"{data_path} expected shape [N, {channels}, {time_steps}], got {unknown_data.shape}."
            )
        if unknown_data.shape[1] != channels or unknown_data.shape[2] != time_steps:
            raise ValueError(
                f"{data_path} shape {unknown_data.shape} disagrees with channels={channels}, "
                f"time_steps={time_steps}."
            )
        if unknown_labels.shape[0] != unknown_data.shape[0]:
            raise ValueError(
                f"{label_path} has {unknown_labels.shape[0]} labels but {unknown_data.shape[0]} samples."
            )
        if not np.all(unknown_labels == UNKNOWN_LABEL):
            raise ValueError(
                f"{label_path} contains labels other than {UNKNOWN_LABEL}; expected all to be {UNKNOWN_LABEL}."
            )

        unknown_data_t = torch.from_numpy(np.ascontiguousarray(unknown_data))
        unknown_labels_t = torch.from_numpy(np.ascontiguousarray(unknown_labels))

        self.data = torch.cat([self.base.data, unknown_data_t], dim=0)
        self.labels = torch.cat([self.base.labels, unknown_labels_t], dim=0)
        self.channels = channels
        self.time_steps = time_steps
        self.split = split
        self.num_unknown = int(unknown_data_t.shape[0])
        self.num_known = int(self.base.data.shape[0])

    def __len__(self) -> int:
        return int(self.labels.shape[0])

    def __getitem__(self, index: int) -> tuple[torch.Tensor, torch.Tensor]:
        return self.data[index], self.labels[index]


def _resolve_unknown_root(data_root: str | Path) -> Path:
    root = Path(data_root).expanduser()
    # Match the conventions used by python.data_prep.synthesize_noactivity:
    # the default output is data/UT_HAR_unknown, but callers may pass a deeper
    # data_root that already points inside the data tree.
    candidates = [
        root / "UT_HAR_unknown",
        root.parent / "UT_HAR_unknown" if root.name.lower() == "ut_har" else None,
        root,
    ]
    for candidate in candidates:
        if candidate is None:
            continue
        if (candidate / "train_data.npy").exists() or (candidate / "test_data.npy").exists():
            return candidate
    # Fall back to the default location so the error message is concrete.
    return root / "UT_HAR_unknown"
