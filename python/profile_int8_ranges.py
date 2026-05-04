from __future__ import annotations

import argparse
from typing import Any

import torch

from .datasets import get_dataloaders
from .golden_int8 import build_int8_golden
from .utils import ensure_dir, load_yaml, resolve_project_path, save_json, seed_everything, write_csv_rows


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Profile INT8 golden-model tensor ranges for RTL bitwidth reduction."
    )
    parser.add_argument("--config", type=str, required=True, help="Path to YAML config.")
    parser.add_argument("--quant_dir", type=str, required=True, help="Directory with quant_params/NPZ files.")
    parser.add_argument("--split", type=str, default="test", choices=("train", "val", "test"))
    parser.add_argument("--max_batches", type=int, default=0, help="0 means all batches in the split.")
    parser.add_argument("--out_dir", type=str, default="reports/quantization/range_profile")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    config = load_yaml(resolve_project_path(args.config))
    train_cfg = config.get("train", {})
    dataset_cfg = config.get("dataset", {})
    seed = int(train_cfg.get("seed", 42))
    seed_everything(seed)

    dataloaders = get_dataloaders(
        dataset_name=dataset_cfg.get("name", "synthetic"),
        data_root=resolve_project_path(dataset_cfg.get("data_root", "data")),
        batch_size=int(train_cfg.get("batch_size", 64)),
        num_workers=int(train_cfg.get("num_workers", 0)),
        seed=seed,
    )
    golden = build_int8_golden(config, resolve_project_path(args.quant_dir))
    out_dir = ensure_dir(resolve_project_path(args.out_dir))

    stats: dict[str, dict[str, Any]] = {}
    batches_seen = 0
    samples_seen = 0

    with torch.no_grad():
        for x, _ in dataloaders[args.split]:
            result = golden.forward(x, save_layers=True)
            for name, tensor in result.items():
                if not torch.is_tensor(tensor):
                    continue
                update_stats(stats, name, tensor.detach().cpu())
            batches_seen += 1
            samples_seen += int(x.shape[0])
            if args.max_batches > 0 and batches_seen >= args.max_batches:
                break

    rows = []
    for name in sorted(stats):
        item = stats[name]
        min_value = int(item["min"])
        max_value = int(item["max"])
        abs_max = max(abs(min_value), abs(max_value))
        rows.append(
            {
                "tensor": name,
                "dtype": item["dtype"],
                "min": min_value,
                "max": max_value,
                "abs_max": abs_max,
                "signed_bits_required": signed_bits_required(min_value, max_value),
                "num_values": int(item["num_values"]),
            }
        )

    fieldnames = [
        "tensor",
        "dtype",
        "min",
        "max",
        "abs_max",
        "signed_bits_required",
        "num_values",
    ]
    write_csv_rows(out_dir / "int8_range_profile.csv", fieldnames, rows)
    save_json(
        {
            "config": str(resolve_project_path(args.config)),
            "quant_dir": str(resolve_project_path(args.quant_dir)),
            "split": args.split,
            "batches_seen": batches_seen,
            "samples_seen": samples_seen,
            "rows": rows,
        },
        out_dir / "int8_range_profile.json",
    )
    for row in rows:
        print(
            f"{row['tensor']}: min={row['min']} max={row['max']} "
            f"bits={row['signed_bits_required']}"
        )


def update_stats(stats: dict[str, dict[str, Any]], name: str, tensor: torch.Tensor) -> None:
    if tensor.numel() == 0:
        return
    tensor_i64 = tensor.to(torch.int64)
    t_min = int(tensor_i64.min().item())
    t_max = int(tensor_i64.max().item())
    item = stats.setdefault(
        name,
        {
            "min": t_min,
            "max": t_max,
            "dtype": str(tensor.dtype),
            "num_values": 0,
        },
    )
    item["min"] = min(int(item["min"]), t_min)
    item["max"] = max(int(item["max"]), t_max)
    item["num_values"] = int(item["num_values"]) + int(tensor.numel())


def signed_bits_required(min_value: int, max_value: int) -> int:
    for bits in range(1, 65):
        if min_value >= -(1 << (bits - 1)) and max_value <= (1 << (bits - 1)) - 1:
            return bits
    return 65


if __name__ == "__main__":
    main()
