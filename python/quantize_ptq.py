from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import numpy as np
import torch

from .datasets import get_dataloaders
from .utils import (
    build_model_from_config,
    ensure_dir,
    load_yaml,
    resolve_device,
    resolve_project_path,
    save_json,
    seed_everything,
)


TINY_CSI_ACTIVATION_KEYS = {
    "input": "input",
    "conv1": "conv1_pre_relu",
    "relu1": "conv1_post_relu",
    "conv2": "conv2_pre_relu",
    "relu2": "conv2_post_relu",
    "gap": "gap",
    "logits": "fc_output",
}

HW_TCN_CSI_ACTIVATION_KEYS = {
    "input": "input",
    "stem": "stem",
    "block1_dw": "block1_dw",
    "block1_pw": "block1_pw",
    "block1_residual": "block1_residual",
    "block1_relu": "block1_relu",
    "block2_dw": "block2_dw",
    "block2_pw": "block2_pw",
    "block2_relu": "block2_relu",
    "block3_dw": "block3_dw",
    "block3_pw": "block3_pw",
    "block3_relu": "block3_relu",
    "gap": "gap",
    "logits": "logits",
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Post-training INT8 quantization.")
    parser.add_argument("--config", type=str, required=True, help="Path to YAML config.")
    parser.add_argument("--checkpoint", type=str, required=True, help="Path to FP32 checkpoint.")
    parser.add_argument(
        "--out_dir",
        type=str,
        default="reports/quantization/tiny_csi_cnn_int8",
        help="Directory for quantization outputs.",
    )
    parser.add_argument(
        "--num_calib_batches",
        type=int,
        default=8,
        help="Number of train batches used for activation calibration.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    config = load_yaml(resolve_project_path(args.config))
    _validate_supported_model(config)

    train_cfg = config.get("train", {})
    dataset_cfg = config.get("dataset", {})
    seed = int(train_cfg.get("seed", 42))
    seed_everything(seed)

    device = resolve_device(train_cfg.get("device", "auto"))
    dataloaders = get_dataloaders(
        dataset_name=dataset_cfg.get("name", "synthetic"),
        data_root=resolve_project_path(dataset_cfg.get("data_root", "data")),
        batch_size=int(train_cfg.get("batch_size", 64)),
        num_workers=int(train_cfg.get("num_workers", 0)),
        seed=seed,
    )

    model = build_model_from_config(config).to(device)
    checkpoint_path = resolve_project_path(args.checkpoint)
    checkpoint = torch.load(checkpoint_path, map_location=device)
    state_dict = checkpoint.get("model_state_dict", checkpoint)
    model.load_state_dict(state_dict)
    model.eval()

    out_dir = ensure_dir(resolve_project_path(args.out_dir))
    activation_stats = collect_activation_stats(
        config=config,
        model=model,
        dataloader=dataloaders["train"],
        device=device,
        num_calib_batches=int(args.num_calib_batches),
    )
    activation_scales = {
        name: symmetric_int8_scale(stats["min"], stats["max"])
        for name, stats in activation_stats.items()
    }

    weights_int8, weight_params = quantize_weights(model)
    biases_int32, bias_params = quantize_biases(
        config=config,
        model=model,
        activation_scales=activation_scales,
        weight_params=weight_params,
    )
    quant_params = build_quant_params(
        config=config,
        activation_scales=activation_scales,
        weight_params=weight_params,
        bias_params=bias_params,
        weights_int8=weights_int8,
        biases_int32=biases_int32,
    )

    np.savez(out_dir / "weights_int8.npz", **weights_int8)
    np.savez(out_dir / "biases_int32.npz", **biases_int32)
    save_json(activation_stats, out_dir / "activation_stats.json")
    save_json(quant_params, out_dir / "quant_params.json")
    with (out_dir / "quant_summary.md").open("w", encoding="utf-8", newline="\n") as f:
        f.write(
            quant_summary_markdown(
                checkpoint_path=checkpoint_path,
                out_dir=out_dir,
                activation_stats=activation_stats,
                quant_params=quant_params,
            )
        )

    print(f"Saved INT8 PTQ artifacts to {out_dir}")


def collect_activation_stats(
    config: dict[str, Any],
    model: torch.nn.Module,
    dataloader: torch.utils.data.DataLoader,
    device: torch.device,
    num_calib_batches: int,
) -> dict[str, dict[str, float | int | list[int]]]:
    if num_calib_batches <= 0:
        raise ValueError("num_calib_batches must be positive.")

    activation_keys = activation_keys_for_config(config)
    stats: dict[str, dict[str, Any]] = {
        out_name: {
            "min": float("inf"),
            "max": float("-inf"),
            "max_abs": 0.0,
            "num_batches": 0,
            "num_values": 0,
            "shape": [],
        }
        for out_name in activation_keys.values()
    }

    with torch.no_grad():
        for batch_idx, (x, _) in enumerate(dataloader):
            if batch_idx >= num_calib_batches:
                break
            x = x.to(device=device, dtype=torch.float32)
            features = model.forward_features(x)
            for feature_key, out_name in activation_keys.items():
                tensor = features[feature_key].detach()
                update_activation_stat(stats[out_name], tensor)

    for name, stat in stats.items():
        if int(stat["num_batches"]) == 0:
            raise RuntimeError(f"No calibration batches were collected for activation '{name}'.")
        stat["min"] = float(stat["min"])
        stat["max"] = float(stat["max"])
        stat["max_abs"] = float(max(abs(stat["min"]), abs(stat["max"])))
    return stats


def update_activation_stat(stat: dict[str, Any], tensor: torch.Tensor) -> None:
    tensor_min = float(tensor.min().item())
    tensor_max = float(tensor.max().item())
    stat["min"] = min(float(stat["min"]), tensor_min)
    stat["max"] = max(float(stat["max"]), tensor_max)
    stat["max_abs"] = max(float(stat["max_abs"]), abs(tensor_min), abs(tensor_max))
    stat["num_batches"] = int(stat["num_batches"]) + 1
    stat["num_values"] = int(stat["num_values"]) + int(tensor.numel())
    stat["shape"] = [int(dim) for dim in tensor.shape]


def quantize_weights(
    model: torch.nn.Module,
) -> tuple[dict[str, np.ndarray], dict[str, dict[str, Any]]]:
    layer_modules = quantized_layer_modules(model)
    weights_int8: dict[str, np.ndarray] = {}
    weight_params: dict[str, dict[str, Any]] = {}

    for layer_name, module in layer_modules.items():
        weight = module.weight.detach().cpu().numpy().astype(np.float32)
        scale = symmetric_int8_scale(float(weight.min()), float(weight.max()))
        quantized = quantize_to_int8(weight, scale)
        weights_int8[f"{layer_name}_weight"] = quantized
        weight_params[layer_name] = {
            "scale": scale,
            "granularity": "per_tensor",
            "dtype": "int8",
            "shape": list(quantized.shape),
        }

    return weights_int8, weight_params


def quantize_biases(
    config: dict[str, Any],
    model: torch.nn.Module,
    activation_scales: dict[str, float],
    weight_params: dict[str, dict[str, Any]],
) -> tuple[dict[str, np.ndarray], dict[str, dict[str, Any]]]:
    layer_inputs = layer_input_activations_for_config(config)
    layer_modules = quantized_layer_modules(model)
    biases_int32: dict[str, np.ndarray] = {}
    bias_params: dict[str, dict[str, Any]] = {}

    for layer_name, input_activation in layer_inputs.items():
        module = layer_modules[layer_name]
        bias = module.bias.detach().cpu().numpy().astype(np.float32)
        bias_scale = activation_scales[input_activation] * float(weight_params[layer_name]["scale"])
        quantized = np.round(bias / bias_scale).astype(np.int64)
        quantized = np.clip(quantized, np.iinfo(np.int32).min, np.iinfo(np.int32).max).astype(np.int32)
        biases_int32[f"{layer_name}_bias"] = quantized
        bias_params[layer_name] = {
            "scale": bias_scale,
            "dtype": "int32",
            "shape": list(quantized.shape),
            "formula": f"round({layer_name}.bias_fp32 / ({input_activation}_scale * {layer_name}_weight_scale))",
        }

    return biases_int32, bias_params


def build_quant_params(
    config: dict[str, Any],
    activation_scales: dict[str, float],
    weight_params: dict[str, dict[str, Any]],
    bias_params: dict[str, dict[str, Any]],
    weights_int8: dict[str, np.ndarray],
    biases_int32: dict[str, np.ndarray],
) -> dict[str, Any]:
    dataset_cfg = config.get("dataset", {})
    time_steps = int(dataset_cfg.get("time_steps", 250))
    model_name = model_name_from_config(config)
    layer_inputs = layer_input_activations_for_config(config)
    layer_outputs = layer_output_activations_for_config(config)
    requant_real = build_requant_real(
        config=config,
        activation_scales=activation_scales,
        weight_params=weight_params,
        time_steps=time_steps,
    )
    requant = {
        name: {
            "real_multiplier": float(real_multiplier),
            **requant_multiplier_fields(float(real_multiplier)),
        }
        for name, real_multiplier in requant_real.items()
    }

    return {
        "format_version": 1,
        "model": model_display_name(model_name),
        "model_name": model_name,
        "supported_scope": supported_scope_for_config(config),
        "quantization": {
            "weights": "symmetric_signed_int8",
            "activations": "symmetric_signed_int8",
            "accumulation": "int32",
            "zero_point": 0,
            "weight_granularity": "per_tensor",
        },
        "input_shape": [
            1,
            int(dataset_cfg.get("channels", 90)),
            time_steps,
        ],
        "activations": {
            name: {
                "scale": float(scale),
                "zero_point": 0,
                "dtype": "int8",
            }
            for name, scale in activation_scales.items()
        },
        "weights": weight_params,
        "biases": bias_params,
        "arrays": {
            "weights_int8": {
                key: {
                    "file": "weights_int8.npz",
                    "shape": list(value.shape),
                    "dtype": str(value.dtype),
                }
                for key, value in weights_int8.items()
            },
            "biases_int32": {
                key: {
                    "file": "biases_int32.npz",
                    "shape": list(value.shape),
                    "dtype": str(value.dtype),
                }
                for key, value in biases_int32.items()
            },
        },
        "layers": build_layer_metadata(
            config=config,
            layer_inputs=layer_inputs,
            layer_outputs=layer_outputs,
            time_steps=time_steps,
        ),
        "requantization": requant,
    }


def model_name_from_config(config: dict[str, Any]) -> str:
    return str(config.get("model", {}).get("name", "tiny_csi_cnn"))


def model_display_name(model_name: str) -> str:
    if model_name == "hw_tcn_csi":
        return "HWTcnCSI"
    return "TinyCSIConvNet"


def supported_scope_for_config(config: dict[str, Any]) -> str:
    model_name = model_name_from_config(config)
    if model_name == "hw_tcn_csi":
        return "hw_tcn_csi_reference_ptq"
    return "non_depthwise"


def activation_keys_for_config(config: dict[str, Any]) -> dict[str, str]:
    model_name = model_name_from_config(config)
    if model_name == "hw_tcn_csi":
        return HW_TCN_CSI_ACTIVATION_KEYS
    return TINY_CSI_ACTIVATION_KEYS


def quantized_layer_modules(model: torch.nn.Module) -> dict[str, torch.nn.Module]:
    return {
        name: module
        for name, module in model.named_modules()
        if isinstance(module, (torch.nn.Conv1d, torch.nn.Linear))
    }


def layer_input_activations_for_config(config: dict[str, Any]) -> dict[str, str]:
    model_name = model_name_from_config(config)
    if model_name == "hw_tcn_csi":
        return {
            "stem": "input",
            "block1_dw": "stem",
            "block1_pw": "block1_dw",
            "block2_dw": "block1_relu",
            "block2_pw": "block2_dw",
            "block3_dw": "block2_relu",
            "block3_pw": "block3_dw",
            "fc": "gap",
        }
    return {
        "conv1": "input",
        "conv2": "conv1_post_relu",
        "fc": "gap",
    }


def layer_output_activations_for_config(config: dict[str, Any]) -> dict[str, str]:
    model_name = model_name_from_config(config)
    if model_name == "hw_tcn_csi":
        return {
            "stem": "stem",
            "block1_dw": "block1_dw",
            "block1_pw": "block1_pw",
            "block2_dw": "block2_dw",
            "block2_pw": "block2_pw",
            "block3_dw": "block3_dw",
            "block3_pw": "block3_pw",
            "fc": "logits",
        }
    return {
        "conv1": "conv1_pre_relu",
        "conv2": "conv2_pre_relu",
        "fc": "fc_output",
    }


def build_requant_real(
    config: dict[str, Any],
    activation_scales: dict[str, float],
    weight_params: dict[str, dict[str, Any]],
    time_steps: int,
) -> dict[str, float]:
    model_name = model_name_from_config(config)
    layer_inputs = layer_input_activations_for_config(config)
    layer_outputs = layer_output_activations_for_config(config)
    requant_real = {
        f"{layer_name}_acc_to_{output_activation}": (
            activation_scales[input_activation] * float(weight_params[layer_name]["scale"])
        )
        / activation_scales[output_activation]
        for layer_name, input_activation in layer_inputs.items()
        for output_activation in [layer_outputs[layer_name]]
    }

    if model_name == "hw_tcn_csi":
        requant_real.update(
            {
                "block1_pw_to_block1_residual": activation_scales["block1_pw"]
                / activation_scales["block1_residual"],
                "stem_to_block1_residual": activation_scales["stem"]
                / activation_scales["block1_residual"],
                "block1_residual_to_block1_relu": activation_scales["block1_residual"]
                / activation_scales["block1_relu"],
                "block2_pw_to_block2_relu": activation_scales["block2_pw"]
                / activation_scales["block2_relu"],
                "block3_pw_to_block3_relu": activation_scales["block3_pw"]
                / activation_scales["block3_relu"],
                "gap_sum_to_gap": activation_scales["block3_relu"]
                / (float(time_steps) * activation_scales["gap"]),
            }
        )
    else:
        requant_real.update(
            {
                "conv1_pre_relu_to_post_relu": activation_scales["conv1_pre_relu"]
                / activation_scales["conv1_post_relu"],
                "conv2_pre_relu_to_post_relu": activation_scales["conv2_pre_relu"]
                / activation_scales["conv2_post_relu"],
                "gap_sum_to_gap": activation_scales["conv2_post_relu"]
                / (float(time_steps) * activation_scales["gap"]),
            }
        )

    return requant_real


def build_layer_metadata(
    config: dict[str, Any],
    layer_inputs: dict[str, str],
    layer_outputs: dict[str, str],
    time_steps: int,
) -> dict[str, dict[str, Any]]:
    model_name = model_name_from_config(config)
    if model_name == "hw_tcn_csi":
        layers = {
            "stem": conv_layer_metadata(layer_inputs, layer_outputs, "stem", 5, 2, 1, 1, 1),
            "block1_dw": conv_layer_metadata(layer_inputs, layer_outputs, "block1_dw", 3, 1, 1, 1, 32),
            "block1_pw": conv_layer_metadata(layer_inputs, layer_outputs, "block1_pw", 1, 0, 1, 1, 1),
            "block1_residual": {
                "op": "residual_add",
                "inputs": ["block1_pw", "stem"],
                "output_activation": "block1_residual",
                "post_relu_activation": "block1_relu",
            },
            "block2_dw": conv_layer_metadata(layer_inputs, layer_outputs, "block2_dw", 3, 2, 2, 1, 32),
            "block2_pw": conv_layer_metadata(layer_inputs, layer_outputs, "block2_pw", 1, 0, 1, 1, 1),
            "block3_dw": conv_layer_metadata(layer_inputs, layer_outputs, "block3_dw", 3, 4, 4, 1, 48),
            "block3_pw": conv_layer_metadata(layer_inputs, layer_outputs, "block3_pw", 1, 0, 1, 1, 1),
            "gap": {
                "op": "global_average_pool_time",
                "input_activation": "block3_relu",
                "output_activation": "gap",
                "time_steps": time_steps,
            },
            "fc": linear_layer_metadata(layer_inputs, layer_outputs, "fc"),
        }
        layers["stem"]["post_relu_activation"] = "stem"
        layers["block2_pw"]["post_relu_activation"] = "block2_relu"
        layers["block3_pw"]["post_relu_activation"] = "block3_relu"
        return layers

    return {
        "conv1": {
            **conv_layer_metadata(layer_inputs, layer_outputs, "conv1", 5, 2, 1, 1, 1),
            "pre_relu_activation": "conv1_pre_relu",
            "post_relu_activation": "conv1_post_relu",
        },
        "conv2": {
            **conv_layer_metadata(layer_inputs, layer_outputs, "conv2", 3, 1, 1, 1, 1),
            "pre_relu_activation": "conv2_pre_relu",
            "post_relu_activation": "conv2_post_relu",
        },
        "gap": {
            "op": "global_average_pool_time",
            "input_activation": "conv2_post_relu",
            "output_activation": "gap",
            "time_steps": time_steps,
        },
        "fc": linear_layer_metadata(layer_inputs, layer_outputs, "fc"),
    }


def conv_layer_metadata(
    layer_inputs: dict[str, str],
    layer_outputs: dict[str, str],
    layer_name: str,
    kernel_size: int,
    padding: int,
    dilation: int,
    stride: int,
    groups: int,
) -> dict[str, Any]:
    return {
        "op": "conv1d",
        "input_activation": layer_inputs[layer_name],
        "output_activation": layer_outputs[layer_name],
        "weight": f"{layer_name}_weight",
        "bias": f"{layer_name}_bias",
        "kernel_size": kernel_size,
        "padding": padding,
        "dilation": dilation,
        "stride": stride,
        "groups": groups,
    }


def linear_layer_metadata(
    layer_inputs: dict[str, str],
    layer_outputs: dict[str, str],
    layer_name: str,
) -> dict[str, Any]:
    return {
        "op": "linear",
        "input_activation": layer_inputs[layer_name],
        "output_activation": layer_outputs[layer_name],
        "weight": f"{layer_name}_weight",
        "bias": f"{layer_name}_bias",
    }


def quantize_to_int8(array: np.ndarray, scale: float) -> np.ndarray:
    quantized = np.round(array / scale)
    return np.clip(quantized, -128, 127).astype(np.int8)


def symmetric_int8_scale(min_value: float, max_value: float) -> float:
    max_abs = max(abs(float(min_value)), abs(float(max_value)))
    if max_abs == 0.0:
        return 1.0
    return max_abs / 127.0


def approximate_scale_to_multiplier_shift(real_scale: float, num_bits: int = 31) -> tuple[int, int]:
    """Approximate ``real_scale`` as ``M / 2**S`` for hardware requantization.

    The exported hardware truncation path is:

    ```text
    requantized = (acc_int32 * M) >> S
    ```

    ``M`` is constrained to a positive signed ``num_bits``-wide integer. The
    caller handles clipping/saturation after the shift.
    """

    if real_scale < 0.0:
        raise ValueError(f"real_scale must be non-negative, got {real_scale}.")
    if num_bits <= 0:
        raise ValueError(f"num_bits must be positive, got {num_bits}.")
    if real_scale == 0.0:
        return 0, 0

    max_multiplier = (1 << num_bits) - 1
    best: tuple[float, int, int] | None = None
    for right_shift in range(0, 32):
        integer_multiplier = int(round(real_scale * float(1 << right_shift)))
        if integer_multiplier <= 0 or integer_multiplier > max_multiplier:
            continue
        approx = integer_multiplier / float(1 << right_shift)
        error = abs(real_scale - approx)
        candidate = (error, integer_multiplier, right_shift)
        if best is None or candidate[0] < best[0]:
            best = candidate

    if best is None:
        return max(1, min(max_multiplier, int(round(real_scale)))), 0

    _, integer_multiplier, right_shift = best
    return integer_multiplier, right_shift


def requant_multiplier_fields(real_multiplier: float) -> dict[str, float | int]:
    integer_multiplier, right_shift = approximate_scale_to_multiplier_shift(real_multiplier)
    approx = integer_multiplier / float(1 << right_shift) if right_shift >= 0 else 0.0
    return {
        "integer_multiplier": integer_multiplier,
        "right_shift": right_shift,
        "M": integer_multiplier,
        "S": right_shift,
        "num_bits": 31,
        "hardware_formula": "(acc_int32 * M) >> S",
        "hardware_round_formula": "((acc_int32 * M) + (1 << (S - 1))) >> S for S > 0, else acc_int32 * M",
        "approx_multiplier": approx,
        "approx_error": abs(real_multiplier - approx),
    }


def integer_multiplier_approximation(real_multiplier: float) -> dict[str, float | int]:
    """Backward-compatible wrapper for older call sites."""

    if real_multiplier == 0.0:
        return {
            "integer_multiplier": 0,
            "right_shift": 0,
            "M": 0,
            "S": 0,
            "num_bits": 31,
            "hardware_formula": "(acc_int32 * M) >> S",
            "hardware_round_formula": "((acc_int32 * M) + (1 << (S - 1))) >> S for S > 0, else acc_int32 * M",
            "approx_multiplier": 0.0,
            "approx_error": 0.0,
        }

    return requant_multiplier_fields(real_multiplier)


def quant_summary_markdown(
    checkpoint_path: Path,
    out_dir: Path,
    activation_stats: dict[str, dict[str, Any]],
    quant_params: dict[str, Any],
) -> str:
    lines = [
        "# INT8 PTQ Summary",
        "",
        f"Checkpoint: `{checkpoint_path}`",
        f"Output directory: `{out_dir}`",
        "",
        "## Quantization",
        "",
        "- Weights: symmetric signed INT8, per tensor.",
        "- Activations: symmetric signed INT8, per tensor.",
        "- Biases: INT32 using `bias / (input_scale * weight_scale)`.",
        "- Accumulators: INT32.",
        "- Zero point: fixed at 0.",
        "",
        "## Activation Scales",
        "",
        "| Activation | Min | Max | Scale |",
        "| --- | ---: | ---: | ---: |",
    ]
    for name, stat in activation_stats.items():
        scale = quant_params["activations"][name]["scale"]
        lines.append(f"| `{name}` | {stat['min']:.6g} | {stat['max']:.6g} | {scale:.6g} |")

    lines.extend(
        [
            "",
            "## Weight Scales",
            "",
            "| Layer | Scale | Shape |",
            "| --- | ---: | --- |",
        ]
    )
    for layer_name, params in quant_params["weights"].items():
        lines.append(f"| `{layer_name}` | {params['scale']:.6g} | {params['shape']} |")

    lines.extend(
        [
            "",
            "## Requantization Multipliers",
            "",
            "| Step | Real multiplier | Integer multiplier | Right shift |",
            "| --- | ---: | ---: | ---: |",
        ]
    )
    for name, params in quant_params["requantization"].items():
        lines.append(
            f"| `{name}` | {params['real_multiplier']:.8g} | "
            f"{params['integer_multiplier']} | {params['right_shift']} |"
        )

    return "\n".join(lines) + "\n"


def _validate_supported_model(config: dict[str, Any]) -> None:
    model_name = model_name_from_config(config)
    if model_name == "tiny_csi_cnn" and bool(config.get("model", {}).get("use_depthwise", False)):
        raise ValueError(
            "INT8 PTQ v1 only supports the non-depthwise TinyCSIConvNet. "
            "Set model.use_depthwise: false."
        )
    if model_name not in {"tiny_csi_cnn", "hw_tcn_csi"}:
        raise ValueError(
            f"INT8 PTQ supports model.name 'tiny_csi_cnn' or 'hw_tcn_csi', got '{model_name}'."
        )


if __name__ == "__main__":
    main()
