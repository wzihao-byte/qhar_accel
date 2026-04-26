from __future__ import annotations

from typing import Literal

import numpy as np
import torch
from torch.utils.data import Dataset


SplitName = Literal["train", "val", "test"]


class SyntheticCSIDataset(Dataset):
    """Deterministic CSI-like tensors for no-hardware debugging.

    Samples are generated with class-dependent temporal frequencies, channel
    profiles, and pulses so the tiny CNN can learn a signal above chance.
    Each item is returned as ``(x, y)`` where ``x`` has shape ``[C, T]``.
    """

    DEFAULT_SPLIT_SIZES = {
        "train": 512,
        "val": 128,
        "test": 128,
    }

    SPLIT_SEED_OFFSETS = {
        "train": 0,
        "val": 10_000,
        "test": 20_000,
    }

    def __init__(
        self,
        split: SplitName = "train",
        num_classes: int = 7,
        channels: int = 90,
        time_steps: int = 250,
        num_samples: int | None = None,
        seed: int = 1234,
        noise_std: float = 0.08,
    ) -> None:
        if split not in self.DEFAULT_SPLIT_SIZES:
            raise ValueError(f"Unsupported split '{split}'. Expected one of: train, val, test.")
        if num_classes <= 1:
            raise ValueError("num_classes must be greater than 1.")
        if channels <= 0 or time_steps <= 0:
            raise ValueError("channels and time_steps must be positive.")

        self.split = split
        self.num_classes = num_classes
        self.channels = channels
        self.time_steps = time_steps
        self.num_samples = num_samples or self.DEFAULT_SPLIT_SIZES[split]
        self.seed = seed
        self.noise_std = noise_std

        data, labels = self._generate()
        self.data = torch.from_numpy(data).to(torch.float32)
        self.labels = torch.from_numpy(labels).to(torch.long)

    def _generate(self) -> tuple[np.ndarray, np.ndarray]:
        rng = np.random.default_rng(self.seed + self.SPLIT_SEED_OFFSETS[self.split])
        labels = np.arange(self.num_samples, dtype=np.int64) % self.num_classes
        rng.shuffle(labels)

        t = np.linspace(0.0, 1.0, self.time_steps, dtype=np.float32)
        ch = np.linspace(0.0, 1.0, self.channels, dtype=np.float32)
        data = np.empty((self.num_samples, self.channels, self.time_steps), dtype=np.float32)

        for sample_idx, cls in enumerate(labels):
            cls_f = float(cls)
            freq = 1.0 + 0.45 * cls_f
            phase = 0.35 * cls_f + rng.normal(0.0, 0.04)
            amp = 0.75 + 0.05 * (cls % 3) + rng.normal(0.0, 0.03)

            base_wave = amp * np.sin(2.0 * np.pi * freq * t + phase)
            harmonic = 0.22 * np.cos(2.0 * np.pi * (freq + 0.7) * t + 0.5 * phase)

            pulse_center = 0.14 + 0.72 * (cls_f / max(1.0, float(self.num_classes - 1)))
            pulse_width = 0.035 + 0.008 * (cls % 3)
            pulse = np.exp(-0.5 * ((t - pulse_center) / pulse_width) ** 2)

            channel_center = (cls_f + 0.5) / float(self.num_classes)
            channel_width = 0.10 + 0.02 * (cls % 2)
            channel_profile = np.exp(-0.5 * ((ch - channel_center) / channel_width) ** 2)
            channel_profile += 0.20 * np.sin(2.0 * np.pi * (cls + 1) * ch) ** 2
            channel_profile = channel_profile.astype(np.float32)

            group_mask = ((np.arange(self.channels) + cls) % self.num_classes == 0).astype(np.float32)
            group_mask = 0.65 + 0.35 * group_mask

            sample = channel_profile[:, None] * (base_wave + 0.55 * pulse)[None, :]
            sample += 0.18 * group_mask[:, None] * harmonic[None, :]

            drift = rng.normal(0.0, 0.03, size=(self.channels, 1)).astype(np.float32)
            noise = rng.normal(
                0.0,
                self.noise_std,
                size=(self.channels, self.time_steps),
            ).astype(np.float32)
            data[sample_idx] = sample.astype(np.float32) + drift + noise

        return data, labels

    def __len__(self) -> int:
        return self.num_samples

    def __getitem__(self, index: int) -> tuple[torch.Tensor, torch.Tensor]:
        return self.data[index], self.labels[index]
