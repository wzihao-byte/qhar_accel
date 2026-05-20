from __future__ import annotations

from collections import OrderedDict
from math import prod
from typing import Any, Iterable

import torch
from torch import nn
from torch.nn import functional as F

from ..qat_fake_quant import SymmetricInt8FakeQuant


class TinyCSIConvNet(nn.Module):
    """Small hardware-friendly Conv1D network for WiFi CSI HAR."""

    def __init__(self, in_channels: int = 90, num_classes: int = 7) -> None:
        super().__init__()
        self.in_channels = in_channels
        self.num_classes = num_classes

        self.conv1 = nn.Conv1d(
            in_channels=in_channels,
            out_channels=16,
            kernel_size=5,
            padding=2,
            bias=True,
        )
        self.relu1 = nn.ReLU()
        self.conv2 = nn.Conv1d(
            in_channels=16,
            out_channels=32,
            kernel_size=3,
            padding=1,
            bias=True,
        )
        self.relu2 = nn.ReLU()
        self.fc = nn.Linear(32, num_classes, bias=True)

    def forward_features(self, x: torch.Tensor) -> dict[str, torch.Tensor]:
        """Return layer outputs for quantization and golden-model debugging."""

        _check_bct_input(x, expected_channels=self.in_channels)
        features: dict[str, torch.Tensor] = {"input": x}

        x = self.conv1(x)
        features["conv1"] = x
        x = self.relu1(x)
        features["relu1"] = x

        x = self.conv2(x)
        features["conv2"] = x
        x = self.relu2(x)
        features["relu2"] = x

        x = x.mean(dim=-1)
        features["gap"] = x

        x = self.fc(x)
        features["logits"] = x
        return features

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.forward_features(x)["logits"]


class TinyCSIDSConvNet(nn.Module):
    """Depthwise-separable variant with fewer Conv1D MACs."""

    def __init__(self, in_channels: int = 90, num_classes: int = 7) -> None:
        super().__init__()
        self.in_channels = in_channels
        self.num_classes = num_classes

        self.conv1 = nn.Conv1d(
            in_channels=in_channels,
            out_channels=16,
            kernel_size=5,
            padding=2,
            bias=True,
        )
        self.relu1 = nn.ReLU()
        self.depthwise_conv = nn.Conv1d(
            in_channels=16,
            out_channels=16,
            kernel_size=3,
            padding=1,
            groups=16,
            bias=True,
        )
        self.pointwise_conv = nn.Conv1d(
            in_channels=16,
            out_channels=32,
            kernel_size=1,
            padding=0,
            bias=True,
        )
        self.relu2 = nn.ReLU()
        self.fc = nn.Linear(32, num_classes, bias=True)

    def forward_features(self, x: torch.Tensor) -> dict[str, torch.Tensor]:
        """Return layer outputs for quantization and golden-model debugging."""

        _check_bct_input(x, expected_channels=self.in_channels)
        features: dict[str, torch.Tensor] = {"input": x}

        x = self.conv1(x)
        features["conv1"] = x
        x = self.relu1(x)
        features["relu1"] = x

        x = self.depthwise_conv(x)
        features["depthwise_conv"] = x
        x = self.pointwise_conv(x)
        features["pointwise_conv"] = x
        x = self.relu2(x)
        features["relu2"] = x

        x = x.mean(dim=-1)
        features["gap"] = x

        x = self.fc(x)
        features["logits"] = x
        return features

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.forward_features(x)["logits"]


class HWTcnCSI(nn.Module):
    """Hardware-aware dilated depthwise-separable TCN for WiFi CSI HAR.

    The model has an optional QAT-aware forward path enabled via
    :meth:`enable_qat`. When QAT is off (the default) the forward behaviour is
    bit-identical to the original FP32 graph: layer order, ``features`` keys,
    and tensor values all match. When QAT is on, symmetric per-tensor INT8
    fake-quant is inserted on each conv/linear weight and on each tracked
    activation boundary, matching the PTQ contract in :mod:`python.quantize_ptq`.
    """

    _ACTIVATION_FQ_KEYS: tuple[str, ...] = (
        "input",
        "stem",
        "block1_dw",
        "block1_pw",
        "block1_residual",
        "block1_relu",
        "block2_dw",
        "block2_pw",
        "block2_relu",
        "block3_dw",
        "block3_pw",
        "block3_relu",
        "gap",
    )
    _WEIGHT_FQ_KEYS: tuple[str, ...] = (
        "stem",
        "block1_dw",
        "block1_pw",
        "block2_dw",
        "block2_pw",
        "block3_dw",
        "block3_pw",
        "fc",
    )

    def __init__(self, in_channels: int = 90, num_classes: int = 7) -> None:
        super().__init__()
        self.in_channels = in_channels
        self.num_classes = num_classes

        self.stem = nn.Conv1d(
            in_channels=in_channels,
            out_channels=32,
            kernel_size=5,
            padding=2,
            bias=True,
        )
        self.stem_relu = nn.ReLU()

        self.block1_dw = nn.Conv1d(
            in_channels=32,
            out_channels=32,
            kernel_size=3,
            padding=1,
            dilation=1,
            groups=32,
            bias=True,
        )
        self.block1_pw = nn.Conv1d(
            in_channels=32,
            out_channels=32,
            kernel_size=1,
            bias=True,
        )
        self.block1_relu = nn.ReLU()

        self.block2_dw = nn.Conv1d(
            in_channels=32,
            out_channels=32,
            kernel_size=3,
            padding=2,
            dilation=2,
            groups=32,
            bias=True,
        )
        self.block2_pw = nn.Conv1d(
            in_channels=32,
            out_channels=48,
            kernel_size=1,
            bias=True,
        )
        self.block2_relu = nn.ReLU()

        self.block3_dw = nn.Conv1d(
            in_channels=48,
            out_channels=48,
            kernel_size=3,
            padding=4,
            dilation=4,
            groups=48,
            bias=True,
        )
        self.block3_pw = nn.Conv1d(
            in_channels=48,
            out_channels=64,
            kernel_size=1,
            bias=True,
        )
        self.block3_relu = nn.ReLU()

        self.fc = nn.Linear(64, num_classes, bias=True)

        # QAT scaffolding is inactive until enable_qat() is called. The empty
        # ModuleDicts keep state_dict() shape stable so a checkpoint saved in
        # FP32 mode loads cleanly into either a fresh FP32 or QAT-enabled model.
        self.qat_mode: bool = False
        self._qat_act_fq = nn.ModuleDict()
        self._qat_weight_fq = nn.ModuleDict()

    def enable_qat(self, momentum: float = 0.9) -> None:
        """Install symmetric INT8 fake-quant modules for QAT fine-tuning."""

        self._qat_act_fq = nn.ModuleDict(
            {
                name: SymmetricInt8FakeQuant(kind="activation", momentum=momentum)
                for name in self._ACTIVATION_FQ_KEYS
            }
        )
        self._qat_weight_fq = nn.ModuleDict(
            {
                name: SymmetricInt8FakeQuant(kind="weight", momentum=momentum)
                for name in self._WEIGHT_FQ_KEYS
            }
        )
        self.qat_mode = True

    def disable_qat(self) -> None:
        """Turn QAT off without discarding fake-quant state."""

        self.qat_mode = False

    def _fq_act(self, x: torch.Tensor, name: str) -> torch.Tensor:
        if self.qat_mode:
            return self._qat_act_fq[name](x)
        return x

    def _conv_q(self, module: nn.Conv1d, x: torch.Tensor, name: str) -> torch.Tensor:
        if self.qat_mode:
            w = self._qat_weight_fq[name](module.weight)
            return F.conv1d(
                x,
                w,
                module.bias,
                stride=module.stride,
                padding=module.padding,
                dilation=module.dilation,
                groups=module.groups,
            )
        return module(x)

    def _linear_q(self, module: nn.Linear, x: torch.Tensor, name: str) -> torch.Tensor:
        if self.qat_mode:
            w = self._qat_weight_fq[name](module.weight)
            return F.linear(x, w, module.bias)
        return module(x)

    def forward_features(self, x: torch.Tensor) -> OrderedDict[str, torch.Tensor]:
        """Return ordered layer outputs for debugging and profiling.

        ``features`` always stores the pre-fake-quant tensor at each boundary so
        downstream PTQ calibration sees the same values it saw before QAT
        scaffolding was added. When ``qat_mode`` is True, the downstream
        computation uses the fake-quanted tensor.
        """

        _check_bct_input(x, expected_channels=self.in_channels)
        features: OrderedDict[str, torch.Tensor] = OrderedDict()
        features["input"] = x
        x = self._fq_act(x, "input")

        x = self._conv_q(self.stem, x, "stem")
        x = self.stem_relu(x)
        features["stem"] = x
        x = self._fq_act(x, "stem")

        residual = x
        x = self._conv_q(self.block1_dw, x, "block1_dw")
        features["block1_dw"] = x
        x = self._fq_act(x, "block1_dw")

        x = self._conv_q(self.block1_pw, x, "block1_pw")
        features["block1_pw"] = x
        x = self._fq_act(x, "block1_pw")

        x = x + residual
        features["block1_residual"] = x
        x = self._fq_act(x, "block1_residual")
        x = self.block1_relu(x)
        features["block1_relu"] = x
        x = self._fq_act(x, "block1_relu")

        x = self._conv_q(self.block2_dw, x, "block2_dw")
        features["block2_dw"] = x
        x = self._fq_act(x, "block2_dw")

        x = self._conv_q(self.block2_pw, x, "block2_pw")
        features["block2_pw"] = x
        x = self._fq_act(x, "block2_pw")

        x = self.block2_relu(x)
        features["block2_relu"] = x
        x = self._fq_act(x, "block2_relu")

        x = self._conv_q(self.block3_dw, x, "block3_dw")
        features["block3_dw"] = x
        x = self._fq_act(x, "block3_dw")

        x = self._conv_q(self.block3_pw, x, "block3_pw")
        features["block3_pw"] = x
        x = self._fq_act(x, "block3_pw")

        x = self.block3_relu(x)
        features["block3_relu"] = x
        x = self._fq_act(x, "block3_relu")

        x = x.mean(dim=-1)
        features["gap"] = x
        x = self._fq_act(x, "gap")

        x = self._linear_q(self.fc, x, "fc")
        features["logits"] = x
        return features

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.forward_features(x)["logits"]


def count_parameters(model: nn.Module, trainable_only: bool = True) -> int:
    """Count model parameters.

    The default counts trainable parameters only, which matches the hardware
    weight storage estimate for this version because all weights are trainable.
    """

    parameters = model.parameters()
    if trainable_only:
        parameters = (param for param in parameters if param.requires_grad)
    return sum(param.numel() for param in parameters)


def estimate_conv1d_macs(
    model: nn.Module,
    input_shape: Iterable[int],
) -> dict[str, Any]:
    """Estimate Conv1D and Linear multiply-accumulates for one forward pass.

    ``input_shape`` may be ``[B, C, T]`` or ``[C, T]``. The returned dictionary
    includes per-layer details plus conv-only, linear-only, and total MACs.
    """

    shape = _normalize_input_shape(input_shape)
    layer_details: list[dict[str, int | str | tuple[int, ...]]] = []

    conv1d_macs = 0
    linear_macs = 0
    hooks: list[Any] = []

    def conv_hook(name: str):
        def _hook(module: nn.Conv1d, inputs: tuple[torch.Tensor, ...], output: torch.Tensor) -> None:
            nonlocal conv1d_macs
            output_tensor = _first_tensor(output)
            batch = int(output_tensor.shape[0])
            out_channels = int(output_tensor.shape[1])
            out_time = int(output_tensor.shape[2])
            kernel_size = int(module.kernel_size[0])
            in_per_group = int(module.in_channels // module.groups)
            macs = batch * out_channels * out_time * in_per_group * kernel_size
            conv1d_macs += macs
            layer_type = _conv1d_layer_type(module)
            layer_details.append(
                {
                    "name": name,
                    "type": layer_type,
                    "output_shape": tuple(int(dim) for dim in output_tensor.shape),
                    "kernel_size": kernel_size,
                    "dilation": int(module.dilation[0]),
                    "padding": int(module.padding[0]),
                    "groups": int(module.groups),
                    "macs": macs,
                }
            )

        return _hook

    def linear_hook(name: str):
        def _hook(module: nn.Linear, inputs: tuple[torch.Tensor, ...], output: torch.Tensor) -> None:
            nonlocal linear_macs
            output_tensor = _first_tensor(output)
            batch_items = int(prod(int(dim) for dim in output_tensor.shape[:-1]))
            macs = batch_items * int(module.in_features) * int(module.out_features)
            linear_macs += macs
            layer_details.append(
                {
                    "name": name,
                    "type": "Linear",
                    "output_shape": tuple(int(dim) for dim in output_tensor.shape),
                    "macs": macs,
                }
            )

        return _hook

    for name, module in model.named_modules():
        if isinstance(module, nn.Conv1d):
            hooks.append(module.register_forward_hook(conv_hook(name)))
        elif isinstance(module, nn.Linear):
            hooks.append(module.register_forward_hook(linear_hook(name)))

    param = next(model.parameters(), None)
    device = param.device if param is not None else torch.device("cpu")
    was_training = model.training

    try:
        model.eval()
        with torch.no_grad():
            dummy = torch.zeros(shape, dtype=torch.float32, device=device)
            model(dummy)
    finally:
        for hook in hooks:
            hook.remove()
        model.train(was_training)

    return {
        "input_shape": shape,
        "conv1d_macs": conv1d_macs,
        "linear_macs": linear_macs,
        "total_macs": conv1d_macs + linear_macs,
        "layers": layer_details,
    }


def _check_bct_input(x: torch.Tensor, expected_channels: int) -> None:
    if x.dim() != 3:
        raise ValueError(f"Expected input shape [B, C, T], got {tuple(x.shape)}.")
    if int(x.shape[1]) != expected_channels:
        raise ValueError(
            f"Expected {expected_channels} CSI channels at dimension 1, got {int(x.shape[1])}."
        )


def _normalize_input_shape(input_shape: Iterable[int]) -> tuple[int, int, int]:
    shape = tuple(int(dim) for dim in input_shape)
    if len(shape) == 2:
        shape = (1, shape[0], shape[1])
    if len(shape) != 3:
        raise ValueError(f"Expected input_shape [B, C, T] or [C, T], got {shape}.")
    if any(dim <= 0 for dim in shape):
        raise ValueError(f"input_shape dimensions must be positive, got {shape}.")
    return shape


def _conv1d_layer_type(module: nn.Conv1d) -> str:
    if module.groups == module.in_channels == module.out_channels:
        return "DepthwiseConv1d"
    if module.kernel_size == (1,) and module.groups == 1:
        return "PointwiseConv1d"
    if module.groups != 1:
        return "GroupedConv1d"
    return "Conv1d"


def _first_tensor(output: torch.Tensor | tuple[torch.Tensor, ...] | list[torch.Tensor]) -> torch.Tensor:
    if isinstance(output, (tuple, list)):
        return output[0]
    return output
