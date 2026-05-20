"""Per-tensor symmetric INT8 fake-quant for QAT-aware fine-tuning.

This intentionally mirrors the PTQ contract in :mod:`python.quantize_ptq`:

- scale derived from ``max_abs / 127`` (no zero point),
- signed INT8 range ``[-128, 127]`` with explicit clamping,
- straight-through gradient for backward pass.

QAT here is *training-time noise injection only*. The final scales used by the
hardware and the test-vector pipeline are still recomputed by
:mod:`python.quantize_ptq` from the trained FP32 weights, so the bit-exact RTL
contract is preserved automatically.
"""

from __future__ import annotations

import torch
from torch import nn


_VALID_KINDS = ("activation", "weight")


class SymmetricInt8FakeQuant(nn.Module):
    """Symmetric per-tensor INT8 fake-quant with straight-through estimator.

    For ``kind='activation'`` the scale is tracked across batches via an EMA of
    the per-batch ``max_abs``. For ``kind='weight'`` the scale is recomputed
    from the current tensor on every forward (weights evolve through training
    so any running stat would lag).
    """

    def __init__(self, kind: str = "activation", momentum: float = 0.9) -> None:
        super().__init__()
        if kind not in _VALID_KINDS:
            raise ValueError(f"kind must be one of {_VALID_KINDS}, got {kind!r}.")
        if not 0.0 < momentum < 1.0:
            raise ValueError(f"momentum must be in (0, 1), got {momentum}.")
        self.kind = kind
        self.momentum = momentum
        self.register_buffer("running_max_abs", torch.tensor(0.0))
        self.register_buffer("initialized", torch.tensor(False))
        # Cached on self so callers can toggle without re-instantiating.
        self.enabled: bool = True

    @staticmethod
    def _scale_from_max_abs(max_abs: torch.Tensor) -> torch.Tensor:
        # Match PTQ: scale = max_abs / 127, with a floor so zero tensors don't
        # divide by zero. The floor is well below any meaningful scale.
        return torch.clamp(max_abs / 127.0, min=1e-8)

    def _update_running(self, batch_max_abs: torch.Tensor) -> None:
        if not bool(self.initialized):
            self.running_max_abs.copy_(batch_max_abs)
            self.initialized.fill_(True)
            return
        self.running_max_abs.mul_(self.momentum).add_(
            batch_max_abs, alpha=1.0 - self.momentum
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        if not self.enabled:
            return x

        if self.kind == "weight":
            max_abs = x.detach().abs().max()
        else:
            batch_max_abs = x.detach().abs().max()
            if self.training:
                self._update_running(batch_max_abs)
            max_abs = (
                self.running_max_abs if bool(self.initialized) else batch_max_abs
            )

        scale = self._scale_from_max_abs(max_abs)
        q = torch.round(x / scale).clamp(-128.0, 127.0)
        x_dq = q * scale
        # Straight-through estimator: forward is x_dq, backward is grad of x.
        return x + (x_dq - x).detach()

    def extra_repr(self) -> str:
        return (
            f"kind={self.kind}, momentum={self.momentum}, "
            f"running_max_abs={float(self.running_max_abs):.6g}, "
            f"initialized={bool(self.initialized)}"
        )
