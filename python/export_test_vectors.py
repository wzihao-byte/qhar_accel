from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path
from typing import Any

import numpy as np


VECTOR_EXPORTS = {
    "input_int8": "input_int8_sample_{idx}.hex",
    "conv1_post_relu_int8": "golden_conv1_int8_sample_{idx}.hex",
    "conv2_post_relu_int8": "golden_conv2_int8_sample_{idx}.hex",
    "gap_int8": "golden_gap_int8_sample_{idx}.hex",
    "logits_int8": "golden_logits_int8_sample_{idx}.hex",
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Export RTL test vectors from INT8 golden model.")
    parser.add_argument("--config", type=str, default=None, help="Path to YAML config.")
    parser.add_argument(
        "--checkpoint",
        type=str,
        default=None,
        help="Path to FP32 checkpoint. Used to match the trained workflow metadata.",
    )
    parser.add_argument(
        "--quant_dir",
        type=str,
        default="reports/quantization/tiny_csi_cnn_int8",
        help="Directory containing quantized weights and quant_params.json.",
    )
    parser.add_argument(
        "--out_dir",
        type=str,
        default="tb/vectors",
        help="Output directory for RTL vectors.",
    )
    parser.add_argument("--num_samples", type=int, default=8, help="Number of test samples.")
    parser.add_argument(
        "--tiny_rtl_demo",
        action="store_true",
        help="Export a tiny deterministic Conv1D/GAP/FC vector set for RTL simulation.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    if args.tiny_rtl_demo:
        export_tiny_rtl_demo(resolve_project_path(args.out_dir))
        return

    if args.config is None or args.checkpoint is None:
        raise ValueError("--config and --checkpoint are required unless --tiny_rtl_demo is used.")

    import torch

    from .datasets import get_dataloaders
    from .golden_int8 import Int8TinyCSIGolden
    from .utils import load_yaml, seed_everything

    config_path = resolve_project_path(args.config)
    config = load_yaml(config_path)
    if bool(config.get("model", {}).get("use_depthwise", False)):
        raise ValueError("export_test_vectors.py v1 only supports model.use_depthwise: false.")
    if int(args.num_samples) <= 0:
        raise ValueError("--num_samples must be positive.")

    train_cfg = config.get("train", {})
    dataset_cfg = config.get("dataset", {})
    seed = int(train_cfg.get("seed", 42))
    seed_everything(seed)

    dataloaders = get_dataloaders(
        dataset_name=dataset_cfg.get("name", "synthetic"),
        data_root=resolve_project_path(dataset_cfg.get("data_root", "data")),
        batch_size=1,
        num_workers=0,
        seed=seed,
    )

    out_dir = ensure_dir(resolve_project_path(args.out_dir))
    quant_dir = resolve_project_path(args.quant_dir)
    checkpoint_path = resolve_project_path(args.checkpoint)
    if not checkpoint_path.exists():
        raise FileNotFoundError(
            f"Checkpoint was not found at {checkpoint_path}. "
            "Run training first so vector metadata points at a real checkpoint."
        )

    golden = Int8TinyCSIGolden(quant_dir)
    labels_rows: list[dict[str, Any]] = []
    samples: list[dict[str, Any]] = []

    for sample_idx, (x, y) in enumerate(dataloaders["test"]):
        if sample_idx >= int(args.num_samples):
            break
        result = golden.forward(x, save_layers=True)
        prediction = int(torch.argmax(result["logits_dequant"], dim=1).item())
        label = int(y.item())

        file_records: dict[str, str] = {}
        for tensor_name, pattern in VECTOR_EXPORTS.items():
            filename = pattern.format(idx=sample_idx)
            values = result[tensor_name][0].detach().cpu().numpy()
            write_signed_decimal_lines(out_dir / filename, values.reshape(-1))
            file_records[tensor_name] = filename

        labels_rows.append(
            {
                "sample_index": sample_idx,
                "label": label,
                "int8_prediction": prediction,
            }
        )
        samples.append(
            {
                "sample_index": sample_idx,
                "label": label,
                "int8_prediction": prediction,
                "files": file_records,
            }
        )

    if len(samples) < int(args.num_samples):
        raise RuntimeError(
            f"Requested {args.num_samples} samples but only exported {len(samples)} from test loader."
        )

    write_csv_rows(out_dir / "labels.csv", ["sample_index", "label", "int8_prediction"], labels_rows)
    save_json(
        build_manifest(
            config_path=config_path,
            checkpoint_path=checkpoint_path,
            quant_dir=quant_dir,
            out_dir=out_dir,
            config=config,
            samples=samples,
            quant_params=load_json(quant_dir / "quant_params.json"),
        ),
        out_dir / "manifest.json",
    )
    print(f"Exported {len(samples)} INT8 RTL test samples to {out_dir}")


def export_tiny_rtl_demo(out_dir: Path) -> None:
    out_dir = ensure_dir(out_dir)
    rng = np.random.default_rng(20260425)

    c_in = 2
    t_in = 16
    c_out = 4
    kernel_size = 3
    num_classes = 3
    pad = kernel_size // 2

    input_int8 = rng.integers(-5, 6, size=(c_in, t_in), dtype=np.int16).astype(np.int8)
    conv_weight_int8 = rng.integers(
        -3,
        4,
        size=(c_out, c_in, kernel_size),
        dtype=np.int16,
    ).astype(np.int8)
    conv_bias_int32 = rng.integers(-12, 13, size=(c_out,), dtype=np.int32)
    fc_weight_int8 = rng.integers(
        -3,
        4,
        size=(num_classes, c_out),
        dtype=np.int16,
    ).astype(np.int8)
    fc_bias_int32 = rng.integers(-20, 21, size=(num_classes,), dtype=np.int32)

    conv_output_int32 = np.zeros((c_out, t_in), dtype=np.int32)
    for out_ch in range(c_out):
        for t_idx in range(t_in):
            acc = int(conv_bias_int32[out_ch])
            for in_ch in range(c_in):
                for k_idx in range(kernel_size):
                    in_t = t_idx + k_idx - pad
                    if 0 <= in_t < t_in:
                        acc += int(input_int8[in_ch, in_t]) * int(conv_weight_int8[out_ch, in_ch, k_idx])
            conv_output_int32[out_ch, t_idx] = acc

    conv_relu_int32 = np.maximum(conv_output_int32, 0).astype(np.int32)
    gap_int32 = (conv_relu_int32.sum(axis=1) // t_in).astype(np.int32)
    logits_int32 = (fc_weight_int8.astype(np.int32) @ gap_int32) + fc_bias_int32
    logits_int32 = logits_int32.astype(np.int32)

    write_signed_decimal_lines(out_dir / "tiny_input_int8.hex", input_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "tiny_conv_weight_int8.hex", conv_weight_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "tiny_conv_bias_int32.hex", conv_bias_int32.reshape(-1))
    write_signed_decimal_lines(out_dir / "tiny_conv_output_int32.hex", conv_output_int32.reshape(-1))
    write_signed_decimal_lines(out_dir / "tiny_fc_weight_int8.hex", fc_weight_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "tiny_fc_bias_int32.hex", fc_bias_int32.reshape(-1))
    write_signed_decimal_lines(out_dir / "tiny_logits_int32.hex", logits_int32.reshape(-1))

    save_json(
        {
            "format_version": 1,
            "mode": "tiny_rtl_demo",
            "seed": 20260425,
            "integer_text_format": "one signed decimal integer per line",
            "shapes": {
                "input": [c_in, t_in],
                "conv_weight": [c_out, c_in, kernel_size],
                "conv_bias": [c_out],
                "conv_output": [c_out, t_in],
                "fc_weight": [num_classes, c_out],
                "fc_bias": [num_classes],
                "logits": [num_classes],
            },
            "flatten_order": {
                "activation_[C,T]": "for c in range(C): for t in range(T): write x[c,t]",
                "conv_weight_[O,I,K]": "for o in range(O): for i in range(I): for k in range(K): write w[o,i,k]",
                "fc_weight_[O,I]": "for o in range(O): for i in range(I): write w[o,i]",
                "vector_[N]": "for n in range(N): write x[n]",
            },
            "files": {
                "input": "tiny_input_int8.hex",
                "conv_weight": "tiny_conv_weight_int8.hex",
                "conv_bias": "tiny_conv_bias_int32.hex",
                "conv_output": "tiny_conv_output_int32.hex",
                "fc_weight": "tiny_fc_weight_int8.hex",
                "fc_bias": "tiny_fc_bias_int32.hex",
                "logits": "tiny_logits_int32.hex",
            },
        },
        out_dir / "tiny_manifest.json",
    )
    print(f"Exported tiny RTL demo vectors to {out_dir}")


def build_manifest(
    config_path: Path,
    checkpoint_path: Path,
    quant_dir: Path,
    out_dir: Path,
    config: dict[str, Any],
    samples: list[dict[str, Any]],
    quant_params: dict[str, Any],
) -> dict[str, Any]:
    dataset_cfg = config.get("dataset", {})
    return {
        "format_version": 1,
        "description": "RTL test vectors for non-depthwise TinyCSIConvNet INT8 golden model.",
        "paths": {
            "config": str(config_path),
            "checkpoint": str(checkpoint_path),
            "quant_dir": str(quant_dir),
            "out_dir": str(out_dir),
        },
        "num_samples": len(samples),
        "dataset": {
            "name": dataset_cfg.get("name", "synthetic"),
            "channels": int(dataset_cfg.get("channels", 90)),
            "time_steps": int(dataset_cfg.get("time_steps", 250)),
            "num_classes": int(dataset_cfg.get("num_classes", 7)),
        },
        "integer_text_format": "one signed decimal integer per line",
        "flatten_order": {
            "activation_[C,T]": "for c in range(C): for t in range(T): write x[c,t]",
            "vector_[N]": "for n in range(N): write x[n]",
        },
        "tensor_shapes": {
            "input_int8": [int(dataset_cfg.get("channels", 90)), int(dataset_cfg.get("time_steps", 250))],
            "golden_conv1_int8": [16, int(dataset_cfg.get("time_steps", 250))],
            "golden_conv2_int8": [32, int(dataset_cfg.get("time_steps", 250))],
            "golden_gap_int8": [32],
            "golden_logits_int8": [int(dataset_cfg.get("num_classes", 7))],
        },
        "quant_params_file": "quant_params.json",
        "activation_scales": quant_params.get("activations", {}),
        "samples": samples,
    }


def load_json(path: str | Path) -> dict[str, Any]:
    with Path(path).open("r", encoding="utf-8") as f:
        return json.load(f)


def project_root() -> Path:
    return Path(__file__).resolve().parents[1]


def resolve_project_path(path: str | Path) -> Path:
    path = Path(path).expanduser()
    if path.is_absolute():
        return path
    return project_root() / path


def ensure_dir(path: str | Path) -> Path:
    path = Path(path)
    path.mkdir(parents=True, exist_ok=True)
    return path


def save_json(data: dict[str, Any], path: str | Path) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


def write_csv_rows(path: str | Path, fieldnames: list[str], rows: list[dict[str, Any]]) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def write_signed_decimal_lines(path: str | Path, values: np.ndarray) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        for value in values:
            f.write(f"{int(value)}\n")


if __name__ == "__main__":
    main()
