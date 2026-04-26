from __future__ import annotations

from pathlib import Path
from typing import Iterable, Literal

import numpy as np
import torch
from torch.utils.data import Dataset


SplitName = Literal["train", "val", "test"]

SPLIT_ALIASES: dict[str, tuple[str, ...]] = {
    "train": ("train", "training"),
    "val": ("val", "valid", "validation"),
    "test": ("test", "testing"),
}


class UTHARDataset(Dataset):
    """UT-HAR loader with numpy and CSV-folder support.

    Real UT-HAR distributions vary a little in naming. This loader first
    searches for split numpy arrays, then falls back to ``data/*.csv`` paired
    with ``label/*.csv`` under the resolved ``UT_HAR`` root.
    """

    def __init__(
        self,
        data_root: str | Path,
        split: SplitName = "train",
        channels: int = 90,
        time_steps: int = 250,
        seed: int = 1234,
    ) -> None:
        if split not in SPLIT_ALIASES:
            raise ValueError(f"Unsupported split '{split}'. Expected one of: train, val, test.")

        self.data_root = Path(data_root).expanduser()
        self.ut_har_root = resolve_ut_har_root(self.data_root)
        self.split = split
        self.channels = channels
        self.time_steps = time_steps
        self.seed = seed

        if self.ut_har_root is None:
            raise FileNotFoundError(_missing_ut_har_message(self.data_root))

        npy_paths = _find_numpy_split(self.ut_har_root, split)
        if npy_paths is not None:
            data, labels = _load_numpy_split(npy_paths, channels, time_steps)
        elif _has_csv_layout(self.ut_har_root):
            data, labels = _load_csv_split(
                self.ut_har_root,
                split=split,
                channels=channels,
                time_steps=time_steps,
                seed=seed,
            )
        else:
            raise FileNotFoundError(_missing_ut_har_message(self.data_root, self.ut_har_root))

        if len(data) != len(labels):
            raise ValueError(
                f"Loaded UT-HAR split '{split}' with {len(data)} samples but {len(labels)} labels."
            )

        self.data = torch.from_numpy(data).to(torch.float32)
        self.labels = torch.from_numpy(labels).to(torch.long)

    def __len__(self) -> int:
        return int(self.labels.shape[0])

    def __getitem__(self, index: int) -> tuple[torch.Tensor, torch.Tensor]:
        return self.data[index], self.labels[index]


def resolve_ut_har_root(data_root: str | Path) -> Path | None:
    """Resolve ``data_root`` to the directory that contains UT-HAR files."""

    root = Path(data_root).expanduser()
    candidates = [
        root,
        root / "UT_HAR",
        root / "data" / "UT_HAR",
    ]

    for candidate in candidates:
        if candidate.exists() and (_has_any_numpy_split(candidate) or _has_csv_layout(candidate)):
            return candidate
    return None


def _find_numpy_split(root: Path, split: SplitName) -> tuple[Path, Path] | None:
    for alias in SPLIT_ALIASES[split]:
        name_pairs = (
            (f"{alias}_data.npy", f"{alias}_label.npy"),
            (f"data_{alias}.npy", f"label_{alias}.npy"),
            (f"x_{alias}.npy", f"y_{alias}.npy"),
            (f"X_{alias}.npy", f"y_{alias}.npy"),
            (f"X_{alias}.npy", f"Y_{alias}.npy"),
        )
        for data_name, label_name in name_pairs:
            data_path = root / data_name
            label_path = root / label_name
            if data_path.exists() and label_path.exists():
                return data_path, label_path
    return None


def _has_any_numpy_split(root: Path) -> bool:
    return any(_find_numpy_split(root, split) is not None for split in SPLIT_ALIASES)


def _load_numpy_split(
    paths: tuple[Path, Path],
    channels: int,
    time_steps: int,
) -> tuple[np.ndarray, np.ndarray]:
    data_path, label_path = paths
    data = np.load(data_path)
    labels = np.load(label_path)
    data_bct = normalize_to_bct(data, channels=channels, time_steps=time_steps, source=data_path)
    labels_1d = normalize_labels(labels, source=label_path)
    return data_bct, labels_1d


def _has_csv_layout(root: Path) -> bool:
    data_dir = root / "data"
    label_dir = root / "label"
    return (
        data_dir.is_dir()
        and label_dir.is_dir()
        and any(data_dir.glob("*.csv"))
        and any(label_dir.glob("*.csv"))
    )


def _load_csv_split(
    root: Path,
    split: SplitName,
    channels: int,
    time_steps: int,
    seed: int,
) -> tuple[np.ndarray, np.ndarray]:
    pairs = _pair_csv_files(root / "data", root / "label")
    tagged_pairs = _filter_split_pairs(pairs, split)

    if tagged_pairs:
        return _load_csv_pairs(tagged_pairs, channels, time_steps)

    if _any_pair_has_known_split(pairs):
        aliases = ", ".join(SPLIT_ALIASES[split])
        raise FileNotFoundError(
            f"Found split-tagged UT-HAR CSV files under {root}, but none matched "
            f"split '{split}' aliases: {aliases}."
        )

    data, labels = _load_csv_pairs(pairs, channels, time_steps)
    indices = _split_indices(len(labels), split=split, seed=seed)
    return data[indices], labels[indices]


def _pair_csv_files(data_dir: Path, label_dir: Path) -> list[tuple[Path, Path]]:
    data_files = sorted(data_dir.glob("*.csv"))
    label_files = sorted(label_dir.glob("*.csv"))

    if not data_files:
        raise FileNotFoundError(f"No CSV files found in {data_dir}.")
    if not label_files:
        raise FileNotFoundError(f"No CSV files found in {label_dir}.")

    label_by_key = {_csv_pair_key(path): path for path in label_files}
    pairs: list[tuple[Path, Path]] = []
    unmatched_data: list[Path] = []

    for data_path in data_files:
        key = _csv_pair_key(data_path)
        label_path = label_by_key.get(key)
        if label_path is None:
            unmatched_data.append(data_path)
        else:
            pairs.append((data_path, label_path))

    if unmatched_data:
        if len(data_files) == len(label_files):
            pairs = list(zip(data_files, label_files))
        else:
            unmatched_names = ", ".join(path.name for path in unmatched_data[:5])
            raise FileNotFoundError(
                "Could not pair UT-HAR CSV data files with label files. "
                f"Unmatched data files include: {unmatched_names}. "
                "Use matching stems, for example data/train.csv and label/train.csv."
            )

    return pairs


def _csv_pair_key(path: Path) -> str:
    stem = path.stem.lower()
    for token in ("data", "label", "labels", "x", "y", "input", "target"):
        stem = stem.replace(token, "")
    return stem.replace("_", "").replace("-", "").replace(" ", "")


def _filter_split_pairs(
    pairs: Iterable[tuple[Path, Path]],
    split: SplitName,
) -> list[tuple[Path, Path]]:
    aliases = SPLIT_ALIASES[split]
    return [
        pair
        for pair in pairs
        if _path_has_split_alias(pair[0], aliases) or _path_has_split_alias(pair[1], aliases)
    ]


def _any_pair_has_known_split(pairs: Iterable[tuple[Path, Path]]) -> bool:
    aliases = tuple(alias for split_aliases in SPLIT_ALIASES.values() for alias in split_aliases)
    return any(
        _path_has_split_alias(data_path, aliases) or _path_has_split_alias(label_path, aliases)
        for data_path, label_path in pairs
    )


def _path_has_split_alias(path: Path, aliases: tuple[str, ...]) -> bool:
    stem = path.stem.lower()
    tokens = stem.replace("-", "_").replace(" ", "_").split("_")
    return any(alias in tokens or stem == alias for alias in aliases)


def _load_csv_pairs(
    pairs: Iterable[tuple[Path, Path]],
    channels: int,
    time_steps: int,
) -> tuple[np.ndarray, np.ndarray]:
    data_parts: list[np.ndarray] = []
    label_parts: list[np.ndarray] = []

    for data_path, label_path in pairs:
        labels = normalize_labels(_read_csv(label_path), source=label_path)
        data = _csv_array_to_bct(
            _read_csv(data_path),
            label_count=len(labels),
            channels=channels,
            time_steps=time_steps,
            source=data_path,
        )
        if len(data) != len(labels):
            raise ValueError(
                f"CSV pair {data_path.name}/{label_path.name} produced {len(data)} samples "
                f"but {len(labels)} labels."
            )
        data_parts.append(data)
        label_parts.append(labels)

    if not data_parts:
        raise FileNotFoundError("No UT-HAR CSV data/label pairs were loaded.")

    return np.concatenate(data_parts, axis=0), np.concatenate(label_parts, axis=0)


def _read_csv(path: Path) -> np.ndarray:
    if _is_numpy_binary(path):
        return np.load(path)

    array = np.genfromtxt(path, delimiter=",", dtype=np.float32)
    array = np.asarray(array)

    if array.ndim == 0:
        array = array.reshape(1)

    if array.ndim == 1:
        return array[~np.isnan(array)]

    all_nan_rows = np.all(np.isnan(array), axis=1)
    all_nan_cols = np.all(np.isnan(array), axis=0)
    array = array[~all_nan_rows]
    array = array[:, ~all_nan_cols]

    if np.isnan(array).any():
        raise ValueError(
            f"CSV file {path} contains non-numeric values inside the data region. "
            "Headers are allowed, but mixed text/numeric cells are not supported."
        )
    return array


def _is_numpy_binary(path: Path) -> bool:
    with path.open("rb") as f:
        return f.read(6) == b"\x93NUMPY"


def _csv_array_to_bct(
    array: np.ndarray,
    label_count: int,
    channels: int,
    time_steps: int,
    source: Path,
) -> np.ndarray:
    array = np.asarray(array, dtype=np.float32)
    if array.ndim == 1:
        array = array.reshape(1, -1)

    if array.ndim == 2:
        rows, cols = array.shape
        flat_size = channels * time_steps

        if label_count > 1 and rows == label_count and cols == flat_size:
            array = array.reshape(label_count, time_steps, channels)
        elif label_count > 1 and rows == label_count * time_steps and cols == channels:
            array = array.reshape(label_count, time_steps, channels)
        elif label_count > 1 and rows == label_count * channels and cols == time_steps:
            array = array.reshape(label_count, channels, time_steps)
        elif label_count == 1:
            pass
        else:
            raise ValueError(
                f"Could not infer sample shape for {source}. Got CSV array shape {array.shape} "
                f"with {label_count} labels. Expected one sample shaped [{time_steps}, {channels}] "
                f"or [{channels}, {time_steps}], rows of flattened samples with "
                f"{flat_size} columns, or stacked samples."
            )

    return normalize_to_bct(array, channels=channels, time_steps=time_steps, source=source)


def normalize_to_bct(
    array: np.ndarray,
    channels: int = 90,
    time_steps: int = 250,
    source: str | Path = "array",
) -> np.ndarray:
    """Normalize CSI samples to ``[B, C, T]`` float32 tensors."""

    data = np.asarray(array, dtype=np.float32)

    if data.ndim == 2:
        data = data[None, :, :]

    if data.ndim != 3:
        raise ValueError(
            f"Expected UT-HAR data from {source} to be 2D or 3D, got shape {data.shape}."
        )

    if data.shape[1] == channels and data.shape[2] == time_steps:
        return np.ascontiguousarray(data, dtype=np.float32)

    if data.shape[1] == time_steps and data.shape[2] == channels:
        return np.ascontiguousarray(np.transpose(data, (0, 2, 1)), dtype=np.float32)

    if data.shape[1] < data.shape[2]:
        return np.ascontiguousarray(data, dtype=np.float32)

    if data.shape[1] > data.shape[2]:
        return np.ascontiguousarray(np.transpose(data, (0, 2, 1)), dtype=np.float32)

    raise ValueError(
        f"Could not infer [B, C, T] layout for data from {source}; got shape {data.shape}. "
        f"Expected [B, {channels}, {time_steps}] or [B, {time_steps}, {channels}]."
    )


def normalize_labels(array: np.ndarray, source: str | Path = "labels") -> np.ndarray:
    labels = np.asarray(array)

    if labels.ndim == 0:
        labels = labels.reshape(1)
    elif labels.ndim > 1 and labels.shape[-1] > 1:
        labels = np.argmax(labels, axis=-1)

    labels = labels.reshape(-1)
    labels = labels[~np.isnan(labels.astype(np.float32, copy=False))]
    labels = labels.astype(np.int64, copy=False)

    if labels.size == 0:
        raise ValueError(f"No labels found in {source}.")

    if labels.min() >= 1:
        labels = labels - 1

    return np.ascontiguousarray(labels, dtype=np.int64)


def _split_indices(total: int, split: SplitName, seed: int) -> np.ndarray:
    if total < 3:
        raise ValueError(
            "CSV UT-HAR layout did not provide explicit train/val/test files and has fewer "
            "than three samples, so deterministic splitting is not possible."
        )

    rng = np.random.default_rng(seed)
    indices = np.arange(total)
    rng.shuffle(indices)

    train_count = max(1, int(round(0.70 * total)))
    val_count = max(1, int(round(0.15 * total)))
    if train_count + val_count >= total:
        train_count = max(1, total - 2)
        val_count = 1

    train_end = train_count
    val_end = train_count + val_count

    split_map = {
        "train": indices[:train_end],
        "val": indices[train_end:val_end],
        "test": indices[val_end:],
    }
    return np.sort(split_map[split])


def _missing_ut_har_message(data_root: Path, resolved_root: Path | None = None) -> str:
    searched = [data_root, data_root / "UT_HAR", data_root / "data" / "UT_HAR"]
    if resolved_root is not None:
        searched.insert(0, resolved_root)

    searched_text = "\n".join(f"  - {path}" for path in searched)
    return (
        "UT-HAR files were not found or the directory layout is incomplete.\n\n"
        "Expected one of these layouts:\n"
        "  Numpy format under data/UT_HAR/:\n"
        "    train_data.npy, train_label.npy\n"
        "    val_data.npy, val_label.npy\n"
        "    test_data.npy, test_label.npy\n\n"
        "  CSV folder format under data/UT_HAR/:\n"
        "    data/*.csv\n"
        "    label/*.csv\n\n"
        "Searched:\n"
        f"{searched_text}\n\n"
        'For debugging without real CSI files, use dataset_name="synthetic".'
    )
