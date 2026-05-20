from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import numpy as np
import torch

from .datasets import get_dataloaders
from .utils import (
    accuracy,
    build_model_from_config,
    ensure_dir,
    evaluate_model,
    load_yaml,
    macro_f1,
    resolve_device,
    resolve_project_path,
    save_json,
    seed_everything,
    write_csv_rows,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Run INT8 golden model comparison.")
    parser.add_argument("--config", type=str, required=True, help="Path to YAML config.")
    parser.add_argument("--checkpoint", type=str, required=True, help="Path to FP32 checkpoint.")
    parser.add_argument(
        "--quant_dir",
        type=str,
        default="reports/quantization/tiny_csi_cnn_int8",
        help="Directory containing quant_params.json and NPZ arrays.",
    )
    parser.add_argument(
        "--out_dir",
        type=str,
        default=None,
        help="Output directory. Defaults to --quant_dir.",
    )
    parser.add_argument(
        "--max_layer_dump_samples",
        type=int,
        default=4,
        help="Number of samples whose layer-wise INT8 outputs are saved.",
    )
    parser.add_argument(
        "--requant_mode",
        choices=["float", "hardware", "hardware_round"],
        default="float",
        help=(
            "HWTcnCSI requantization mode. 'float' preserves the original PTQ "
            "reference; 'hardware' uses exported integer M/S arithmetic; "
            "'hardware_round' adds 2^(S-1) before the arithmetic right shift."
        ),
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

    checkpoint_path = resolve_project_path(args.checkpoint)
    model = build_model_from_config(config).to(device)
    checkpoint = torch.load(checkpoint_path, map_location=device)
    state_dict = checkpoint.get("model_state_dict", checkpoint)
    model.load_state_dict(state_dict)
    model.eval()

    quant_dir = resolve_project_path(args.quant_dir)
    out_dir = ensure_dir(resolve_project_path(args.out_dir) if args.out_dir else quant_dir)
    golden = build_int8_golden(config, quant_dir, requant_mode=str(args.requant_mode))

    num_classes = int(dataset_cfg.get("num_classes", 7))
    fp32_result = evaluate_model(
        model=model,
        dataloader=dataloaders["test"],
        device=device,
        num_classes=num_classes,
        criterion=torch.nn.CrossEntropyLoss(),
    )
    int8_result = evaluate_int8_golden(
        golden=golden,
        fp32_model=model,
        dataloader=dataloaders["test"],
        device=device,
        num_classes=num_classes,
        max_layer_dump_samples=int(args.max_layer_dump_samples),
        out_dir=out_dir,
    )

    fp32_pred = fp32_result["predictions"]
    int8_pred = int8_result["predictions"]
    labels = int8_result["labels"]
    fp32_logits = fp32_result["logits"]
    int8_logits = int8_result["logits_dequant"]

    save_json(int8_result["metrics"], out_dir / "int8_test_metrics.json")
    save_int8_predictions_csv(
        out_dir / "int8_predictions.csv",
        labels=labels,
        int8_predictions=int8_pred,
        fp32_predictions=fp32_pred,
        int8_logits=int8_logits,
        int8_logits_q=int8_result["logits_int8"],
    )
    save_json(
        {
            "fp32_metrics": fp32_result["metrics"],
            "int8_metrics": int8_result["metrics"],
            "prediction_agreement": float(np.mean(fp32_pred == int8_pred)) if len(labels) else 0.0,
            "mean_abs_logit_error": float(np.mean(np.abs(fp32_logits - int8_logits)))
            if len(labels)
            else 0.0,
            "max_abs_logit_error": float(np.max(np.abs(fp32_logits - int8_logits)))
            if len(labels)
            else 0.0,
            "checkpoint": str(checkpoint_path),
            "quant_dir": str(quant_dir),
            "requant_mode": str(args.requant_mode),
        },
        out_dir / "fp32_vs_int8_summary.json",
    )

    print(
        f"int8_acc={float(int8_result['metrics']['accuracy']):.4f} "
        f"int8_macro_f1={float(int8_result['metrics']['macro_f1']):.4f} "
        f"agreement={float(np.mean(fp32_pred == int8_pred)):.4f}"
    )


class Int8TinyCSIGolden:
    """Fixed-point-like INT8 forward pass for non-depthwise TinyCSIConvNet."""

    def __init__(self, quant_dir: str | Path) -> None:
        self.quant_dir = Path(quant_dir)
        self.quant_params = load_json(self.quant_dir / "quant_params.json")
        self.weights = load_npz_arrays(self.quant_dir / "weights_int8.npz")
        self.biases = load_npz_arrays(self.quant_dir / "biases_int32.npz")
        self.scales = {
            name: float(params["scale"])
            for name, params in self.quant_params["activations"].items()
        }
        self.time_steps = int(self.quant_params["layers"]["gap"]["time_steps"])

    def forward(self, x_fp32: torch.Tensor, save_layers: bool = False) -> dict[str, torch.Tensor]:
        x_q = quantize_tensor_to_int8(x_fp32.detach().cpu(), self.scales["input"]).to(torch.int32)

        conv1_acc = conv1d_int32(
            x=x_q,
            weight=torch.from_numpy(self.weights["conv1_weight"].astype(np.int32)),
            bias=torch.from_numpy(self.biases["conv1_bias"].astype(np.int32)),
            padding=2,
        )
        conv1_q = requantize_int32_to_int8(
            conv1_acc,
            (self.scales["input"] * float(self.quant_params["weights"]["conv1"]["scale"]))
            / self.scales["conv1_pre_relu"],
        )
        relu1_q = requantize_int8_to_int8(
            torch.clamp(conv1_q, min=0),
            self.scales["conv1_pre_relu"] / self.scales["conv1_post_relu"],
        ).to(torch.int32)

        conv2_acc = conv1d_int32(
            x=relu1_q,
            weight=torch.from_numpy(self.weights["conv2_weight"].astype(np.int32)),
            bias=torch.from_numpy(self.biases["conv2_bias"].astype(np.int32)),
            padding=1,
        )
        conv2_q = requantize_int32_to_int8(
            conv2_acc,
            (self.scales["conv1_post_relu"] * float(self.quant_params["weights"]["conv2"]["scale"]))
            / self.scales["conv2_pre_relu"],
        )
        relu2_q = requantize_int8_to_int8(
            torch.clamp(conv2_q, min=0),
            self.scales["conv2_pre_relu"] / self.scales["conv2_post_relu"],
        ).to(torch.int32)

        gap_sum = relu2_q.to(torch.int64).sum(dim=-1)
        gap_q = requantize_int32_to_int8(
            gap_sum,
            self.scales["conv2_post_relu"] / (float(self.time_steps) * self.scales["gap"]),
        ).to(torch.int32)

        logits_acc = linear_int32(
            x=gap_q,
            weight=torch.from_numpy(self.weights["fc_weight"].astype(np.int32)),
            bias=torch.from_numpy(self.biases["fc_bias"].astype(np.int32)),
        )
        logits_q = requantize_int32_to_int8(
            logits_acc,
            (self.scales["gap"] * float(self.quant_params["weights"]["fc"]["scale"]))
            / self.scales["fc_output"],
        )
        logits_dequant = logits_q.to(torch.float32) * self.scales["fc_output"]

        outputs = {
            "logits_int8": logits_q,
            "logits_dequant": logits_dequant,
        }
        if save_layers:
            outputs.update(
                {
                    "input_int8": x_q.to(torch.int8),
                    "conv1_acc_int32": conv1_acc.to(torch.int32),
                    "conv1_pre_relu_int8": conv1_q,
                    "conv1_post_relu_int8": relu1_q.to(torch.int8),
                    "conv2_acc_int32": conv2_acc.to(torch.int32),
                    "conv2_pre_relu_int8": conv2_q,
                    "conv2_post_relu_int8": relu2_q.to(torch.int8),
                    "gap_int8": gap_q.to(torch.int8),
                }
            )
        return outputs


class Int8HWTcnCSIGolden:
    """INT8 forward pass for HWTcnCSI.

    ``requant_mode='float'`` preserves the original PTQ reference policy.
    ``requant_mode='hardware'`` uses exported integer M/S values so RTL vectors
    are bit-exact against arithmetic-right-shift hardware. ``hardware_round``
    uses the same M/S values with a pre-shift rounding offset.
    """

    def __init__(self, quant_dir: str | Path, requant_mode: str = "float") -> None:
        self.quant_dir = Path(quant_dir)
        self.quant_params = load_json(self.quant_dir / "quant_params.json")
        self.weights = load_npz_arrays(self.quant_dir / "weights_int8.npz")
        self.biases = load_npz_arrays(self.quant_dir / "biases_int32.npz")
        self.scales = {
            name: float(params["scale"])
            for name, params in self.quant_params["activations"].items()
        }
        self.requant = self.quant_params["requantization"]
        self.time_steps = int(self.quant_params["layers"]["gap"]["time_steps"])
        if requant_mode not in {"float", "hardware", "hardware_round"}:
            raise ValueError(f"Unsupported HWTcnCSI requant_mode '{requant_mode}'.")
        self.requant_mode = requant_mode

    def forward(self, x_fp32: torch.Tensor, save_layers: bool = False) -> dict[str, torch.Tensor]:
        x_q = quantize_tensor_to_int8(x_fp32.detach().cpu(), self.scales["input"]).to(torch.int32)

        stem_q = self._conv_to_int8(
            "stem",
            x_q,
            input_activation="input",
            output_activation="stem",
            padding=2,
        )
        stem_relu_q = torch.clamp(stem_q, min=0).to(torch.int32)

        block1_dw_q = self._conv_to_int8(
            "block1_dw",
            stem_relu_q,
            input_activation="stem",
            output_activation="block1_dw",
            padding=1,
            groups=32,
        ).to(torch.int32)
        block1_pw_q = self._conv_to_int8(
            "block1_pw",
            block1_dw_q,
            input_activation="block1_dw",
            output_activation="block1_pw",
        ).to(torch.int32)
        if self.requant_mode in {"hardware", "hardware_round"}:
            block1_residual_q = residual_add_int8_with_multiplier_shift(
                block1_pw_q,
                int(self.requant["block1_pw_to_block1_residual"]["M"]),
                int(self.requant["block1_pw_to_block1_residual"]["S"]),
                stem_relu_q,
                int(self.requant["stem_to_block1_residual"]["M"]),
                int(self.requant["stem_to_block1_residual"]["S"]),
                rounding=self.requant_mode == "hardware_round",
            )
        else:
            block1_residual_q = residual_add_int8(
                block1_pw_q,
                self.scales["block1_pw"],
                stem_relu_q,
                self.scales["stem"],
                self.scales["block1_residual"],
            )
        block1_relu_q = self._requant_activation(
            torch.clamp(block1_residual_q, min=0).to(torch.int32),
            "block1_residual_to_block1_relu",
            self.scales["block1_residual"] / self.scales["block1_relu"],
        ).to(torch.int32)

        block2_dw_q = self._conv_to_int8(
            "block2_dw",
            block1_relu_q,
            input_activation="block1_relu",
            output_activation="block2_dw",
            padding=2,
            dilation=2,
            groups=32,
        ).to(torch.int32)
        block2_pw_q = self._conv_to_int8(
            "block2_pw",
            block2_dw_q,
            input_activation="block2_dw",
            output_activation="block2_pw",
        )
        block2_relu_q = self._requant_activation(
            torch.clamp(block2_pw_q, min=0).to(torch.int32),
            "block2_pw_to_block2_relu",
            self.scales["block2_pw"] / self.scales["block2_relu"],
        ).to(torch.int32)

        block3_dw_q = self._conv_to_int8(
            "block3_dw",
            block2_relu_q,
            input_activation="block2_relu",
            output_activation="block3_dw",
            padding=4,
            dilation=4,
            groups=48,
        ).to(torch.int32)
        block3_pw_q = self._conv_to_int8(
            "block3_pw",
            block3_dw_q,
            input_activation="block3_dw",
            output_activation="block3_pw",
        )
        block3_relu_q = self._requant_activation(
            torch.clamp(block3_pw_q, min=0).to(torch.int32),
            "block3_pw_to_block3_relu",
            self.scales["block3_pw"] / self.scales["block3_relu"],
        ).to(torch.int32)

        gap_sum = block3_relu_q.to(torch.int64).sum(dim=-1)
        gap_q = self._requant_activation(
            gap_sum,
            "gap_sum_to_gap",
            self.scales["block3_relu"] / (float(self.time_steps) * self.scales["gap"]),
        ).to(torch.int32)

        logits_acc = linear_int32(
            x=gap_q,
            weight=torch.from_numpy(self.weights["fc_weight"].astype(np.int32)),
            bias=torch.from_numpy(self.biases["fc_bias"].astype(np.int32)),
        )
        logits_q = self._requant_activation(
            logits_acc,
            "fc_acc_to_logits",
            (self.scales["gap"] * float(self.quant_params["weights"]["fc"]["scale"]))
            / self.scales["logits"],
        )
        logits_dequant = logits_q.to(torch.float32) * self.scales["logits"]

        outputs = {
            "logits_int8": logits_q,
            "logits_dequant": logits_dequant,
        }
        if save_layers:
            outputs.update(
                {
                    "input_int8": x_q.to(torch.int8),
                    "stem_int8": stem_relu_q.to(torch.int8),
                    "block1_dw_int8": block1_dw_q.to(torch.int8),
                    "block1_pw_int8": block1_pw_q.to(torch.int8),
                    "block1_residual_int8": block1_residual_q.to(torch.int8),
                    "block1_relu_int8": block1_relu_q.to(torch.int8),
                    "block2_dw_int8": block2_dw_q.to(torch.int8),
                    "block2_pw_int8": block2_pw_q.to(torch.int8),
                    "block2_relu_int8": block2_relu_q.to(torch.int8),
                    "block3_dw_int8": block3_dw_q.to(torch.int8),
                    "block3_pw_int8": block3_pw_q.to(torch.int8),
                    "block3_relu_int8": block3_relu_q.to(torch.int8),
                    "gap_int8": gap_q.to(torch.int8),
                }
            )
        return outputs

    def _conv_to_int8(
        self,
        layer_name: str,
        x: torch.Tensor,
        input_activation: str,
        output_activation: str,
        padding: int = 0,
        dilation: int = 1,
        groups: int = 1,
    ) -> torch.Tensor:
        acc = conv1d_int32(
            x=x,
            weight=torch.from_numpy(self.weights[f"{layer_name}_weight"].astype(np.int32)),
            bias=torch.from_numpy(self.biases[f"{layer_name}_bias"].astype(np.int32)),
            padding=padding,
            dilation=dilation,
            groups=groups,
        )
        return self._requant_activation(
            acc,
            f"{layer_name}_acc_to_{output_activation}",
            (
                self.scales[input_activation]
                * float(self.quant_params["weights"][layer_name]["scale"])
            )
            / self.scales[output_activation],
        )

    def _requant_activation(
        self,
        x: torch.Tensor,
        requant_key: str,
        real_multiplier: float,
    ) -> torch.Tensor:
        if self.requant_mode in {"hardware", "hardware_round"}:
            return self._requant_by_key(x, requant_key)
        return requantize_int32_to_int8(x, real_multiplier)

    def _requant_by_key(self, x: torch.Tensor, requant_key: str) -> torch.Tensor:
        params = self.requant[requant_key]
        return requantize_int32_to_int8_with_multiplier_shift(
            x,
            int(params["M"]),
            int(params["S"]),
            rounding=self.requant_mode == "hardware_round",
        )


def build_int8_golden(
    config: dict[str, Any],
    quant_dir: str | Path,
    requant_mode: str = "float",
) -> Any:
    model_name = str(config.get("model", {}).get("name", "tiny_csi_cnn"))
    if model_name == "hw_tcn_csi":
        return Int8HWTcnCSIGolden(quant_dir, requant_mode=requant_mode)
    return Int8TinyCSIGolden(quant_dir)


def evaluate_int8_golden(
    golden: Any,
    fp32_model: torch.nn.Module,
    dataloader: torch.utils.data.DataLoader,
    device: torch.device,
    num_classes: int,
    max_layer_dump_samples: int,
    out_dir: Path,
) -> dict[str, Any]:
    fp32_model.eval()
    labels_parts: list[np.ndarray] = []
    pred_parts: list[np.ndarray] = []
    logits_parts: list[np.ndarray] = []
    logits_q_parts: list[np.ndarray] = []
    dump_layers: dict[str, list[np.ndarray]] = {}
    dumped = 0

    with torch.no_grad():
        for x, y in dataloader:
            save_layers = dumped < max_layer_dump_samples
            result = golden.forward(x, save_layers=save_layers)
            logits = result["logits_dequant"]
            logits_q = result["logits_int8"]
            pred = torch.argmax(logits, dim=1)

            labels_parts.append(y.detach().cpu().numpy())
            pred_parts.append(pred.detach().cpu().numpy())
            logits_parts.append(logits.detach().cpu().numpy())
            logits_q_parts.append(logits_q.detach().cpu().numpy())

            if save_layers:
                take = min(max_layer_dump_samples - dumped, int(x.shape[0]))
                for name, tensor in result.items():
                    dump_layers.setdefault(name, []).append(tensor[:take].detach().cpu().numpy())
                dumped += take

    labels = np.concatenate(labels_parts, axis=0) if labels_parts else np.array([], dtype=np.int64)
    predictions = (
        np.concatenate(pred_parts, axis=0) if pred_parts else np.array([], dtype=np.int64)
    )
    logits_dequant = (
        np.concatenate(logits_parts, axis=0)
        if logits_parts
        else np.empty((0, num_classes), dtype=np.float32)
    )
    logits_int8 = (
        np.concatenate(logits_q_parts, axis=0)
        if logits_q_parts
        else np.empty((0, num_classes), dtype=np.int8)
    )

    if dump_layers:
        np.savez(
            out_dir / "layer_outputs_int8.npz",
            **{name: np.concatenate(parts, axis=0) for name, parts in dump_layers.items()},
        )

    return {
        "metrics": {
            "accuracy": accuracy(labels, predictions),
            "macro_f1": macro_f1(labels, predictions, num_classes=num_classes),
            "num_samples": int(labels.shape[0]),
        },
        "labels": labels,
        "predictions": predictions,
        "logits_dequant": logits_dequant,
        "logits_int8": logits_int8,
    }


def conv1d_int32(
    x: torch.Tensor,
    weight: torch.Tensor,
    bias: torch.Tensor,
    padding: int,
    dilation: int = 1,
    groups: int = 1,
    stride: int = 1,
) -> torch.Tensor:
    x = x.to(torch.int64)
    weight = weight.to(torch.int64)
    bias = bias.to(torch.int64)

    batch, in_channels, time_steps = x.shape
    out_channels, weight_channels, kernel_size = weight.shape
    if groups <= 0:
        raise ValueError(f"groups must be positive, got {groups}.")
    if in_channels % groups != 0 or out_channels % groups != 0:
        raise ValueError(
            f"Grouped conv mismatch: in_channels={in_channels}, out_channels={out_channels}, groups={groups}."
        )
    in_per_group = in_channels // groups
    out_per_group = out_channels // groups
    if weight_channels != in_per_group:
        raise ValueError(
            f"Conv channel mismatch: x has {in_channels} channels, weight expects "
            f"{weight_channels} per group with groups={groups}."
        )

    x_pad = torch.nn.functional.pad(x, (padding, padding))
    out_time = ((time_steps + 2 * padding - dilation * (kernel_size - 1) - 1) // stride) + 1
    out = bias.view(1, out_channels, 1).repeat(batch, 1, out_time)
    for out_ch in range(out_channels):
        group_idx = out_ch // out_per_group
        in_start = group_idx * in_per_group
        for weight_ch in range(weight_channels):
            in_ch = in_start + weight_ch
            for kernel_idx in range(kernel_size):
                start = kernel_idx * dilation
                stop = start + stride * out_time
                out[:, out_ch, :] += (
                    x_pad[:, in_ch, start:stop:stride]
                    * weight[out_ch, weight_ch, kernel_idx]
                )
    return out.clamp(torch.iinfo(torch.int32).min, torch.iinfo(torch.int32).max).to(torch.int32)


def linear_int32(x: torch.Tensor, weight: torch.Tensor, bias: torch.Tensor) -> torch.Tensor:
    out = x.to(torch.int64).matmul(weight.to(torch.int64).t()) + bias.to(torch.int64)
    return out.clamp(torch.iinfo(torch.int32).min, torch.iinfo(torch.int32).max).to(torch.int32)


def quantize_tensor_to_int8(x: torch.Tensor, scale: float) -> torch.Tensor:
    return torch.clamp(torch.round(x.to(torch.float32) / scale), -128, 127).to(torch.int8)


def requantize_int8_to_int8(x: torch.Tensor, multiplier: float) -> torch.Tensor:
    return requantize_int32_to_int8(x.to(torch.int32), multiplier)


def residual_add_int8(
    left: torch.Tensor,
    left_scale: float,
    right: torch.Tensor,
    right_scale: float,
    output_scale: float,
) -> torch.Tensor:
    left_q = torch.round(left.to(torch.float32) * float(left_scale) / float(output_scale))
    right_q = torch.round(right.to(torch.float32) * float(right_scale) / float(output_scale))
    return torch.clamp(left_q + right_q, -128, 127).to(torch.int8)


def residual_add_int8_with_multiplier_shift(
    left: torch.Tensor,
    left_multiplier: int,
    left_shift: int,
    right: torch.Tensor,
    right_multiplier: int,
    right_shift: int,
    rounding: bool = False,
) -> torch.Tensor:
    """Hardware-style residual add without per-branch saturation."""

    left_scaled = left.to(torch.int64) * int(left_multiplier)
    right_scaled = right.to(torch.int64) * int(right_multiplier)
    if int(left_shift) > 0:
        if rounding:
            left_scaled = left_scaled + (1 << (int(left_shift) - 1))
        left_scaled = left_scaled >> int(left_shift)
    if int(right_shift) > 0:
        if rounding:
            right_scaled = right_scaled + (1 << (int(right_shift) - 1))
        right_scaled = right_scaled >> int(right_shift)
    return torch.clamp(left_scaled + right_scaled, -128, 127).to(torch.int8)


def requantize_int32_to_int8(x: torch.Tensor, multiplier: float) -> torch.Tensor:
    q = torch.round(x.to(torch.float32) * float(multiplier))
    return torch.clamp(q, -128, 127).to(torch.int8)


def requantize_int32_to_int8_with_multiplier_shift(
    x: torch.Tensor,
    integer_multiplier: int,
    right_shift: int,
    rounding: bool = False,
) -> torch.Tensor:
    """Hardware-style requantization hook for later RTL alignment.

    The current Python golden path keeps floating-point requantization as the
    correctness reference. This helper mirrors the planned RTL path:
    ``clip((acc_int32 * M) >> S)``. With ``rounding=True`` it mirrors the
    rounded RTL option ``clip(((acc_int32 * M) + 2^(S-1)) >> S)``.
    """

    product = x.to(torch.int64) * int(integer_multiplier)
    if right_shift > 0:
        if rounding:
            product = product + (1 << (int(right_shift) - 1))
        shifted = product >> int(right_shift)
    else:
        shifted = product
    return torch.clamp(shifted, -128, 127).to(torch.int8)


def save_int8_predictions_csv(
    path: str | Path,
    labels: np.ndarray,
    int8_predictions: np.ndarray,
    fp32_predictions: np.ndarray,
    int8_logits: np.ndarray,
    int8_logits_q: np.ndarray,
) -> None:
    num_classes = int(int8_logits.shape[1]) if int8_logits.ndim == 2 else 0
    fieldnames = ["sample_index", "label", "int8_prediction", "fp32_prediction"]
    fieldnames += [f"int8_logit_{idx}" for idx in range(num_classes)]
    fieldnames += [f"int8_logit_q_{idx}" for idx in range(num_classes)]

    rows = []
    for idx, label in enumerate(labels):
        row = {
            "sample_index": idx,
            "label": int(label),
            "int8_prediction": int(int8_predictions[idx]),
            "fp32_prediction": int(fp32_predictions[idx]),
        }
        for class_idx in range(num_classes):
            row[f"int8_logit_{class_idx}"] = float(int8_logits[idx, class_idx])
            row[f"int8_logit_q_{class_idx}"] = int(int8_logits_q[idx, class_idx])
        rows.append(row)

    write_csv_rows(path, fieldnames, rows)


def load_json(path: str | Path) -> dict[str, Any]:
    import json

    with Path(path).open("r", encoding="utf-8") as f:
        return json.load(f)


def load_npz_arrays(path: str | Path) -> dict[str, np.ndarray]:
    data = np.load(path)
    try:
        return {name: data[name] for name in data.files}
    finally:
        data.close()


def _validate_supported_model(config: dict[str, Any]) -> None:
    model_cfg = config.get("model", {})
    model_name = str(model_cfg.get("name", "tiny_csi_cnn"))
    if model_name == "tiny_csi_cnn" and bool(model_cfg.get("use_depthwise", False)):
        raise ValueError("golden_int8.py supports non-depthwise TinyCSIConvNet and HWTcnCSI.")
    if model_name not in {"tiny_csi_cnn", "hw_tcn_csi"}:
        raise ValueError(
            f"golden_int8.py supports model.name 'tiny_csi_cnn' or 'hw_tcn_csi', got '{model_name}'."
        )


if __name__ == "__main__":
    main()
