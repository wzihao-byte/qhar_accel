from __future__ import annotations

import argparse
import csv
import hashlib
import json
from pathlib import Path
from typing import Any

import numpy as np


TINY_CSI_VECTOR_EXPORTS = {
    "input_int8": "input_int8_sample_{idx}.hex",
    "conv1_post_relu_int8": "golden_conv1_int8_sample_{idx}.hex",
    "conv2_post_relu_int8": "golden_conv2_int8_sample_{idx}.hex",
    "gap_int8": "golden_gap_int8_sample_{idx}.hex",
    "logits_int8": "golden_logits_int8_sample_{idx}.hex",
}

HW_TCN_CSI_VECTOR_EXPORTS = {
    "input_int8": "input_int8_sample_{idx}.hex",
    "stem_int8": "stem_int8_sample_{idx}.hex",
    "block1_dw_int8": "block1_dw_int8_sample_{idx}.hex",
    "block1_pw_int8": "block1_pw_int8_sample_{idx}.hex",
    "block1_residual_int8": "block1_residual_int8_sample_{idx}.hex",
    "block1_relu_int8": "block1_relu_int8_sample_{idx}.hex",
    "block2_dw_int8": "block2_dw_int8_sample_{idx}.hex",
    "block2_pw_int8": "block2_pw_int8_sample_{idx}.hex",
    "block2_relu_int8": "block2_relu_int8_sample_{idx}.hex",
    "block3_dw_int8": "block3_dw_int8_sample_{idx}.hex",
    "block3_pw_int8": "block3_pw_int8_sample_{idx}.hex",
    "block3_relu_int8": "block3_relu_int8_sample_{idx}.hex",
    "gap_int8": "gap_int8_sample_{idx}.hex",
    "logits_int8": "logits_int8_sample_{idx}.hex",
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
        "--requant_mode",
        choices=["float", "hardware", "hardware_round"],
        default=None,
        help=(
            "Golden requantization mode for exported vectors. Defaults to 'hardware' "
            "for HWTcnCSI and 'float' for TinyCSIConvNet."
        ),
    )
    parser.add_argument(
        "--tiny_rtl_demo",
        action="store_true",
        help="Export a tiny deterministic Conv1D/GAP/FC vector set for RTL simulation.",
    )
    parser.add_argument(
        "--tiny_int8_top",
        action="store_true",
        help=(
            "Export a tiny deterministic INT8 vector set for the qhar_tiny_int8_top "
            "Verilog module, including layer-boundary requantization parameters and "
            "expected intermediate INT8 tensors."
        ),
    )
    parser.add_argument(
        "--baseline_golden",
        action="store_true",
        help=(
            "Export the PERF baseline golden-vector corpus required by Track B/B0: "
            "at least 200 INT8 inputs, layer-boundary intermediates, logits, and "
            "classification outputs. This mode is deterministic and does not need "
            "a checkpoint."
        ),
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    if args.baseline_golden:
        export_baseline_golden(resolve_project_path(args.out_dir), int(args.num_samples))
        return
    if args.tiny_int8_top:
        export_tiny_int8_top(resolve_project_path(args.out_dir))
        return
    if args.tiny_rtl_demo:
        export_tiny_rtl_demo(resolve_project_path(args.out_dir))
        return

    if args.config is None or args.checkpoint is None:
        raise ValueError("--config and --checkpoint are required unless --tiny_rtl_demo is used.")

    import torch

    from .datasets import get_dataloaders
    from .golden_int8 import build_int8_golden
    from .utils import load_yaml, seed_everything

    config_path = resolve_project_path(args.config)
    config = load_yaml(config_path)
    model_name = model_name_from_config(config)
    if model_name == "tiny_csi_cnn" and bool(config.get("model", {}).get("use_depthwise", False)):
        raise ValueError("export_test_vectors.py supports non-depthwise TinyCSIConvNet and HWTcnCSI.")
    if model_name not in {"tiny_csi_cnn", "hw_tcn_csi"}:
        raise ValueError(
            f"export_test_vectors.py supports model.name 'tiny_csi_cnn' or 'hw_tcn_csi', got '{model_name}'."
        )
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

    quant_params = load_json(quant_dir / "quant_params.json")
    default_requant_mode = "hardware" if model_name == "hw_tcn_csi" else "float"
    requant_mode = str(args.requant_mode) if args.requant_mode else default_requant_mode
    if model_name != "hw_tcn_csi" and requant_mode != "float":
        raise ValueError("--requant_mode hardware/hardware_round is only supported for HWTcnCSI exports.")
    golden = build_int8_golden(config, quant_dir, requant_mode=requant_mode)
    vector_exports = vector_exports_for_config(config)
    model_array_files = export_quant_text_files(
        quant_dir=quant_dir,
        out_dir=out_dir,
        quant_params=quant_params,
    )
    labels_rows: list[dict[str, Any]] = []
    samples: list[dict[str, Any]] = []

    for sample_idx, (x, y) in enumerate(dataloaders["test"]):
        if sample_idx >= int(args.num_samples):
            break
        result = golden.forward(x, save_layers=True)
        prediction = int(torch.argmax(result["logits_dequant"], dim=1).item())
        label = int(y.item())

        file_records: dict[str, str] = {}
        for tensor_name, pattern in vector_exports.items():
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
            quant_params=quant_params,
            vector_exports=vector_exports,
            model_array_files=model_array_files,
            requant_mode=requant_mode,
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


def export_tiny_int8_top(out_dir: Path) -> None:
    """Export bit-exact INT8 vectors for ``qhar_tiny_int8_top``.

    The arithmetic policy mirrors ``rtl/requantize.v``:

    - signed INT8 multiply, signed INT32 accumulation, signed bias add
    - requantization is ``saturate_int8((acc_int32 * M) >>> S)``
    - ReLU on signed INT8 (clamp negatives to zero)
    - GAP is ``sum(int8)`` followed by the same requantization rule
    - the final FC stage produces signed INT32 logits (no requant by default)
    """

    out_dir = ensure_dir(out_dir)
    rng = np.random.default_rng(20260428)

    c_in = 2
    t_in = 16
    c1 = 4
    k1 = 3
    c2 = 5
    k2 = 3
    num_classes = 3
    pad1 = k1 // 2
    pad2 = k2 // 2

    input_int8 = rng.integers(-32, 33, size=(c_in, t_in), dtype=np.int16).astype(np.int8)
    conv1_w_int8 = rng.integers(-4, 5, size=(c1, c_in, k1), dtype=np.int16).astype(np.int8)
    conv1_b_int32 = rng.integers(-64, 65, size=(c1,), dtype=np.int32)
    conv2_w_int8 = rng.integers(-4, 5, size=(c2, c1, k2), dtype=np.int16).astype(np.int8)
    conv2_b_int32 = rng.integers(-64, 65, size=(c2,), dtype=np.int32)
    fc_w_int8 = rng.integers(-4, 5, size=(num_classes, c2), dtype=np.int16).astype(np.int8)
    fc_b_int32 = rng.integers(-128, 129, size=(num_classes,), dtype=np.int32)

    # Multiplier-shift values chosen to land the INT32 accumulator back in INT8
    # range with a non-trivial shift. M is signed INT32, S is unsigned 8-bit.
    conv1_m, conv1_s = 1024, 13
    conv2_m, conv2_s = 1024, 13
    gap_m, gap_s = 1024, 13
    fc_m, fc_s = 1, 0  # FC requantization is disabled by default in RTL

    # ---- Conv1 ----
    conv1_acc = np.zeros((c1, t_in), dtype=np.int64)
    for out_ch in range(c1):
        for t in range(t_in):
            acc = int(conv1_b_int32[out_ch])
            for ic in range(c_in):
                for k in range(k1):
                    in_t = t + k - pad1
                    if 0 <= in_t < t_in:
                        acc += int(input_int8[ic, in_t]) * int(conv1_w_int8[out_ch, ic, k])
            conv1_acc[out_ch, t] = acc

    conv1_post_requant = _requantize_int8(conv1_acc, conv1_m, conv1_s)
    conv1_relu = np.maximum(conv1_post_requant, 0).astype(np.int8)

    # ---- Conv2 ----
    conv2_acc = np.zeros((c2, t_in), dtype=np.int64)
    for out_ch in range(c2):
        for t in range(t_in):
            acc = int(conv2_b_int32[out_ch])
            for ic in range(c1):
                for k in range(k2):
                    in_t = t + k - pad2
                    if 0 <= in_t < t_in:
                        acc += int(conv1_relu[ic, in_t]) * int(conv2_w_int8[out_ch, ic, k])
            conv2_acc[out_ch, t] = acc

    conv2_post_requant = _requantize_int8(conv2_acc, conv2_m, conv2_s)
    conv2_relu = np.maximum(conv2_post_requant, 0).astype(np.int8)

    # ---- GAP ----
    gap_acc = conv2_relu.astype(np.int64).sum(axis=1)
    gap_int8 = _requantize_int8(gap_acc, gap_m, gap_s).astype(np.int8)

    # ---- FC ----
    fc_acc = (fc_w_int8.astype(np.int64) @ gap_int8.astype(np.int64)) + fc_b_int32.astype(np.int64)
    logits_int32 = np.clip(
        fc_acc, np.iinfo(np.int32).min, np.iinfo(np.int32).max
    ).astype(np.int32)

    write_signed_decimal_lines(out_dir / "input_int8.hex", input_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "conv1_weight_int8.hex", conv1_w_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "conv1_bias_int32.hex", conv1_b_int32.reshape(-1))
    write_signed_decimal_lines(out_dir / "conv2_weight_int8.hex", conv2_w_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "conv2_bias_int32.hex", conv2_b_int32.reshape(-1))
    write_signed_decimal_lines(out_dir / "fc_weight_int8.hex", fc_w_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "fc_bias_int32.hex", fc_b_int32.reshape(-1))

    write_signed_decimal_lines(
        out_dir / "conv1_acc_int32_expected.hex", conv1_acc.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "conv1_requant_int8_expected.hex", conv1_post_requant.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "conv1_relu_int8_expected.hex", conv1_relu.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "conv2_acc_int32_expected.hex", conv2_acc.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "conv2_requant_int8_expected.hex", conv2_post_requant.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "conv2_relu_int8_expected.hex", conv2_relu.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "gap_sum_int32_expected.hex", gap_acc.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "gap_int8_expected.hex", gap_int8.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "fc_acc_int32_expected.hex", fc_acc.reshape(-1)
    )
    write_signed_decimal_lines(
        out_dir / "logits_expected.hex", logits_int32.reshape(-1)
    )
    # Backward-compatible names used by earlier versions of the testbench.
    write_signed_decimal_lines(out_dir / "expected_conv1_relu_int8.hex", conv1_relu.reshape(-1))
    write_signed_decimal_lines(out_dir / "expected_conv2_relu_int8.hex", conv2_relu.reshape(-1))
    write_signed_decimal_lines(out_dir / "expected_gap_int8.hex", gap_int8.reshape(-1))
    write_signed_decimal_lines(out_dir / "expected_logits_int32.hex", logits_int32.reshape(-1))

    # M and S parameter files (one decimal integer per line)
    write_signed_decimal_lines(
        out_dir / "requant_params.hex",
        np.array(
            [
                conv1_m, conv1_s,
                conv2_m, conv2_s,
                gap_m,   gap_s,
                fc_m,    fc_s,
            ],
            dtype=np.int64,
        ),
    )

    save_json(
        {
            "format_version": 1,
            "mode": "tiny_int8_top",
            "seed": 20260428,
            "shapes": {
                "input": [c_in, t_in],
                "conv1_weight": [c1, c_in, k1],
                "conv1_bias": [c1],
                "conv2_weight": [c2, c1, k2],
                "conv2_bias": [c2],
                "fc_weight": [num_classes, c2],
                "fc_bias": [num_classes],
                "conv1_acc_int32_expected": [c1, t_in],
                "conv1_requant_int8_expected": [c1, t_in],
                "conv1_relu_int8_expected": [c1, t_in],
                "conv2_acc_int32_expected": [c2, t_in],
                "conv2_requant_int8_expected": [c2, t_in],
                "conv2_relu_int8_expected": [c2, t_in],
                "gap_sum_int32_expected": [c2],
                "gap_int8_expected": [c2],
                "fc_acc_int32_expected": [num_classes],
                "logits_expected": [num_classes],
            },
            "requantization": {
                "policy": "saturate_int8((acc_int32 * M) >>> S)",
                "fc_requant_enabled": False,
                "conv1": {"M": conv1_m, "S": conv1_s},
                "conv2": {"M": conv2_m, "S": conv2_s},
                "gap":   {"M": gap_m,   "S": gap_s},
                "fc":    {"M": fc_m,    "S": fc_s, "applied": False},
            },
            "files": {
                "input": "input_int8.hex",
                "conv1_weight": "conv1_weight_int8.hex",
                "conv1_bias": "conv1_bias_int32.hex",
                "conv2_weight": "conv2_weight_int8.hex",
                "conv2_bias": "conv2_bias_int32.hex",
                "fc_weight": "fc_weight_int8.hex",
                "fc_bias": "fc_bias_int32.hex",
                "conv1_acc_int32_expected": "conv1_acc_int32_expected.hex",
                "conv1_requant_int8_expected": "conv1_requant_int8_expected.hex",
                "conv1_relu_int8_expected": "conv1_relu_int8_expected.hex",
                "conv2_acc_int32_expected": "conv2_acc_int32_expected.hex",
                "conv2_requant_int8_expected": "conv2_requant_int8_expected.hex",
                "conv2_relu_int8_expected": "conv2_relu_int8_expected.hex",
                "gap_sum_int32_expected": "gap_sum_int32_expected.hex",
                "gap_int8_expected": "gap_int8_expected.hex",
                "fc_acc_int32_expected": "fc_acc_int32_expected.hex",
                "logits_expected": "logits_expected.hex",
                "requant_params": "requant_params.hex",
            },
        },
        out_dir / "tiny_int8_top_manifest.json",
    )
    print(f"Exported tiny INT8 top vectors to {out_dir}")


def export_baseline_golden(out_dir: Path, num_samples: int) -> None:
    """Export the B0 PERF baseline golden corpus.

    This corpus mirrors the qhar_tiny_int8_top_mc PERF regression shape and
    arithmetic policy so it can run without training checkpoints or Vivado.
    Tensors are flattened sample-major, then in the same local order used by
    the Verilog testbenches.
    """

    if num_samples < 200:
        raise ValueError("--baseline_golden requires --num_samples >= 200.")

    out_dir = ensure_dir(out_dir)
    weights_dir = ensure_dir(out_dir / "weights")
    tensors_dir = ensure_dir(out_dir / "tensors")

    seed = 20260504
    rng = np.random.default_rng(seed)

    c_in = 2
    t_in = 16
    c1 = 4
    k1 = 3
    c2 = 5
    k2 = 3
    num_classes = 3

    conv1_m, conv1_s = 1024, 13
    conv2_m, conv2_s = 1024, 13
    gap_m, gap_s = 1024, 13
    fc_m, fc_s = 1, 0

    input_int8 = rng.integers(
        -32, 33, size=(num_samples, c_in, t_in), dtype=np.int16
    ).astype(np.int8)
    conv1_w_int8 = rng.integers(
        -4, 5, size=(c1, c_in, k1), dtype=np.int16
    ).astype(np.int8)
    conv1_b_int32 = rng.integers(-64, 65, size=(c1,), dtype=np.int32)
    conv2_w_int8 = rng.integers(
        -4, 5, size=(c2, c1, k2), dtype=np.int16
    ).astype(np.int8)
    conv2_b_int32 = rng.integers(-64, 65, size=(c2,), dtype=np.int32)
    fc_w_int8 = rng.integers(
        -4, 5, size=(num_classes, c2), dtype=np.int16
    ).astype(np.int8)
    fc_b_int32 = rng.integers(-128, 129, size=(num_classes,), dtype=np.int32)

    conv1_acc = _conv1d_same_int64(input_int8, conv1_w_int8, conv1_b_int32)
    conv1_requant = _requantize_int8(conv1_acc, conv1_m, conv1_s)
    conv1_relu = np.maximum(conv1_requant, 0).astype(np.int8)

    conv2_acc = _conv1d_same_int64(conv1_relu, conv2_w_int8, conv2_b_int32)
    conv2_requant = _requantize_int8(conv2_acc, conv2_m, conv2_s)
    conv2_relu = np.maximum(conv2_requant, 0).astype(np.int8)

    gap_sum = conv2_relu.astype(np.int64).sum(axis=2)
    gap_avg = (gap_sum // t_in).astype(np.int64)
    gap_int8 = _saturate_int8(gap_avg)

    fc_acc = (
        np.einsum(
            "oc,nc->no",
            fc_w_int8.astype(np.int64),
            gap_int8.astype(np.int64),
        )
        + fc_b_int32.astype(np.int64)
    )
    logits_int32 = np.clip(
        fc_acc, np.iinfo(np.int32).min, np.iinfo(np.int32).max
    ).astype(np.int32)
    class_out = np.argmax(logits_int32, axis=1).astype(np.int32)

    output_files: dict[str, Path] = {}

    def write_named(name: str, path: Path, values: np.ndarray) -> None:
        write_signed_decimal_lines(path, values.reshape(-1))
        output_files[name] = path

    write_named("conv1_weight", weights_dir / "conv1_weight_int8.hex", conv1_w_int8)
    write_named("conv1_bias", weights_dir / "conv1_bias_int32.hex", conv1_b_int32)
    write_named("conv2_weight", weights_dir / "conv2_weight_int8.hex", conv2_w_int8)
    write_named("conv2_bias", weights_dir / "conv2_bias_int32.hex", conv2_b_int32)
    write_named("fc_weight", weights_dir / "fc_weight_int8.hex", fc_w_int8)
    write_named("fc_bias", weights_dir / "fc_bias_int32.hex", fc_b_int32)
    write_named(
        "requant_params",
        weights_dir / "requant_params.hex",
        np.array(
            [
                conv1_m, conv1_s,
                conv2_m, conv2_s,
                gap_m, gap_s,
                fc_m, fc_s,
            ],
            dtype=np.int64,
        ),
    )

    write_named("input", tensors_dir / "input_int8_samples.hex", input_int8)
    write_named("conv1_acc", tensors_dir / "conv1_acc_int32_expected.hex", conv1_acc)
    write_named("conv1_requant", tensors_dir / "conv1_requant_int8_expected.hex", conv1_requant)
    write_named("conv1_relu", tensors_dir / "conv1_relu_int8_expected.hex", conv1_relu)
    write_named("conv2_acc", tensors_dir / "conv2_acc_int32_expected.hex", conv2_acc)
    write_named("conv2_requant", tensors_dir / "conv2_requant_int8_expected.hex", conv2_requant)
    write_named("conv2_relu", tensors_dir / "conv2_relu_int8_expected.hex", conv2_relu)
    write_named("gap_sum", tensors_dir / "gap_sum_int32_expected.hex", gap_sum)
    write_named("gap_int8", tensors_dir / "gap_int8_expected.hex", gap_int8)
    write_named("fc_acc", tensors_dir / "fc_acc_int32_expected.hex", fc_acc)
    write_named("logits", tensors_dir / "logits_expected.hex", logits_int32)
    write_named("class_out", tensors_dir / "class_out_expected.hex", class_out)

    label_rows = [
        {
            "sample_index": sample_idx,
            "class_out": int(class_out[sample_idx]),
            "logit0": int(logits_int32[sample_idx, 0]),
            "logit1": int(logits_int32[sample_idx, 1]),
            "logit2": int(logits_int32[sample_idx, 2]),
        }
        for sample_idx in range(num_samples)
    ]
    labels_path = out_dir / "labels.csv"
    write_csv_rows(
        labels_path,
        ["sample_index", "class_out", "logit0", "logit1", "logit2"],
        label_rows,
    )
    output_files["labels"] = labels_path

    relative_files = {
        name: path.relative_to(out_dir).as_posix()
        for name, path in sorted(output_files.items())
    }
    file_hashes = {
        relative_path: sha256_file(out_dir / relative_path)
        for relative_path in sorted(relative_files.values())
    }

    save_json(
        {
            "format_version": 1,
            "mode": "perf_baseline_golden",
            "baseline_tag": "v_perf_baseline",
            "baseline_commit": "3e0a1e0242d66ca8b9f9b0b1804b4a4369fc1893",
            "seed": seed,
            "num_samples": num_samples,
            "profile": {
                "name": "PERF",
                "par_mac": 4,
                "conv1_pack": 4,
                "acc_widths": {
                    "conv1": 32,
                    "conv2": 32,
                    "fc": 32,
                    "gap": 32,
                },
            },
            "integer_text_format": "one signed decimal integer per line",
            "flatten_order": {
                "aggregate": "sample-major; each sample is flattened in tensor-local order",
                "activation_[N,C,T]": "for n in range(N): for c in range(C): for t in range(T): write x[n,c,t]",
                "conv_weight_[O,I,K]": "for o in range(O): for i in range(I): for k in range(K): write w[o,i,k]",
                "fc_weight_[O,I]": "for o in range(O): for i in range(I): write w[o,i]",
                "matrix_[N,C]": "for n in range(N): for c in range(C): write x[n,c]",
                "vector_[N]": "for n in range(N): write x[n]",
            },
            "shapes": {
                "input_int8_samples": [num_samples, c_in, t_in],
                "conv1_weight_int8": [c1, c_in, k1],
                "conv1_bias_int32": [c1],
                "conv1_acc_int32_expected": [num_samples, c1, t_in],
                "conv1_requant_int8_expected": [num_samples, c1, t_in],
                "conv1_relu_int8_expected": [num_samples, c1, t_in],
                "conv2_weight_int8": [c2, c1, k2],
                "conv2_bias_int32": [c2],
                "conv2_acc_int32_expected": [num_samples, c2, t_in],
                "conv2_requant_int8_expected": [num_samples, c2, t_in],
                "conv2_relu_int8_expected": [num_samples, c2, t_in],
                "gap_sum_int32_expected": [num_samples, c2],
                "gap_int8_expected": [num_samples, c2],
                "fc_weight_int8": [num_classes, c2],
                "fc_bias_int32": [num_classes],
                "fc_acc_int32_expected": [num_samples, num_classes],
                "logits_expected": [num_samples, num_classes],
                "class_out_expected": [num_samples],
            },
            "requantization": {
                "policy": "saturate_int8((acc_int32 * M) >>> S)",
                "conv1": {"M": conv1_m, "S": conv1_s},
                "conv2": {"M": conv2_m, "S": conv2_s},
                "gap": {
                    "policy": "saturate_int8(sum(conv2_relu_int8) / T_IN)",
                    "requant_params_retained_for_cfg_compatibility": {"M": gap_m, "S": gap_s},
                },
                "fc": {"M": fc_m, "S": fc_s, "applied": False},
            },
            "files": relative_files,
            "file_hashes_sha256": file_hashes,
        },
        out_dir / "manifest.json",
    )
    print(f"Exported {num_samples} PERF baseline golden samples to {out_dir}")


def _conv1d_same_int64(
    input_int8: np.ndarray,
    weight_int8: np.ndarray,
    bias_int32: np.ndarray,
) -> np.ndarray:
    num_samples, c_in, t_in = input_int8.shape
    c_out, weight_c_in, kernel_size = weight_int8.shape
    if weight_c_in != c_in:
        raise ValueError("weight input-channel dimension does not match input.")
    pad = kernel_size // 2
    acc = np.zeros((num_samples, c_out, t_in), dtype=np.int64)
    for sample_idx in range(num_samples):
        for out_ch in range(c_out):
            for t_idx in range(t_in):
                value = int(bias_int32[out_ch])
                for in_ch in range(c_in):
                    for k_idx in range(kernel_size):
                        in_t = t_idx + k_idx - pad
                        if 0 <= in_t < t_in:
                            value += int(input_int8[sample_idx, in_ch, in_t]) * int(
                                weight_int8[out_ch, in_ch, k_idx]
                            )
                acc[sample_idx, out_ch, t_idx] = value
    return acc


def _requantize_int8(acc: np.ndarray, multiplier: int, shift: int) -> np.ndarray:
    """Saturated arithmetic-right-shift requantization, identical to RTL."""

    multiplier = int(multiplier)
    shift = int(shift)
    scaled = acc.astype(np.int64) * np.int64(multiplier)
    if shift > 0:
        # Arithmetic right shift on numpy signed integers behaves as expected
        shifted = scaled >> shift
    else:
        shifted = scaled
    return np.clip(shifted, -128, 127).astype(np.int8)


def _saturate_int8(values: np.ndarray) -> np.ndarray:
    return np.clip(values, -128, 127).astype(np.int8)


def build_manifest(
    config_path: Path,
    checkpoint_path: Path,
    quant_dir: Path,
    out_dir: Path,
    config: dict[str, Any],
    samples: list[dict[str, Any]],
    quant_params: dict[str, Any],
    vector_exports: dict[str, str],
    model_array_files: dict[str, dict[str, str]],
    requant_mode: str,
) -> dict[str, Any]:
    dataset_cfg = config.get("dataset", {})
    model_name = model_name_from_config(config)
    return {
        "format_version": 1,
        "description": f"RTL test vectors for {model_display_name(model_name)} INT8 golden model.",
        "model_name": model_name,
        "model": model_display_name(model_name),
        "requant_mode": requant_mode,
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
            "weight_[O,I,K]": "for o in range(O): for i in range(I): for k in range(K): write w[o,i,k]",
            "weight_[O,I]": "for o in range(O): for i in range(I): write w[o,i]",
            "vector_[N]": "for n in range(N): write x[n]",
        },
        "tensor_shapes": tensor_shapes_for_config(config),
        "quant_params_file": "quant_params.json",
        "activation_scales": quant_params.get("activations", {}),
        "vector_exports": vector_exports,
        "model_arrays": model_array_files,
        "samples": samples,
    }


def model_name_from_config(config: dict[str, Any]) -> str:
    return str(config.get("model", {}).get("name", "tiny_csi_cnn"))


def model_display_name(model_name: str) -> str:
    if model_name == "hw_tcn_csi":
        return "HWTcnCSI"
    return "TinyCSIConvNet"


def vector_exports_for_config(config: dict[str, Any]) -> dict[str, str]:
    if model_name_from_config(config) == "hw_tcn_csi":
        return HW_TCN_CSI_VECTOR_EXPORTS
    return TINY_CSI_VECTOR_EXPORTS


def tensor_shapes_for_config(config: dict[str, Any]) -> dict[str, list[int]]:
    dataset_cfg = config.get("dataset", {})
    channels = int(dataset_cfg.get("channels", 90))
    time_steps = int(dataset_cfg.get("time_steps", 250))
    num_classes = int(dataset_cfg.get("num_classes", 7))
    if model_name_from_config(config) == "hw_tcn_csi":
        return {
            "input_int8": [channels, time_steps],
            "stem_int8": [32, time_steps],
            "block1_dw_int8": [32, time_steps],
            "block1_pw_int8": [32, time_steps],
            "block1_residual_int8": [32, time_steps],
            "block1_relu_int8": [32, time_steps],
            "block2_dw_int8": [32, time_steps],
            "block2_pw_int8": [48, time_steps],
            "block2_relu_int8": [48, time_steps],
            "block3_dw_int8": [48, time_steps],
            "block3_pw_int8": [64, time_steps],
            "block3_relu_int8": [64, time_steps],
            "gap_int8": [64],
            "logits_int8": [num_classes],
        }
    return {
        "input_int8": [channels, time_steps],
        "conv1_post_relu_int8": [16, time_steps],
        "conv2_post_relu_int8": [32, time_steps],
        "gap_int8": [32],
        "logits_int8": [num_classes],
    }


def export_quant_text_files(
    quant_dir: Path,
    out_dir: Path,
    quant_params: dict[str, Any],
) -> dict[str, dict[str, str]]:
    weights = np.load(quant_dir / "weights_int8.npz")
    biases = np.load(quant_dir / "biases_int32.npz")
    model_arrays: dict[str, dict[str, str]] = {
        "weights_int8": {},
        "biases_int32": {},
        "requantization": {},
    }

    try:
        for array_name in sorted(weights.files):
            filename = f"weights/{array_name}_int8.hex"
            write_signed_decimal_lines(out_dir / filename, weights[array_name].reshape(-1))
            model_arrays["weights_int8"][array_name] = filename
        for array_name in sorted(biases.files):
            filename = f"biases/{array_name}_int32.hex"
            write_signed_decimal_lines(out_dir / filename, biases[array_name].reshape(-1))
            model_arrays["biases_int32"][array_name] = filename
    finally:
        weights.close()
        biases.close()

    for step_name, params in sorted(quant_params.get("requantization", {}).items()):
        filename = f"requant/{step_name}_m_s.hex"
        write_signed_decimal_lines(
            out_dir / filename,
            np.array([int(params["M"]), int(params["S"])], dtype=np.int64),
        )
        model_arrays["requantization"][step_name] = filename

    save_json(quant_params, out_dir / "quant_params.json")
    return model_arrays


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


def sha256_file(path: str | Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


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
