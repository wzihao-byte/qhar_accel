# Quantization

The quantization flow converts a trained FP32 TinyCSIConvNet checkpoint into an
INT8 inference package for fixed-point golden modeling and RTL verification.
Version 1 uses post-training quantization (PTQ) rather than quantization-aware
training so that the workflow remains lightweight and easy to run on a laptop.

## FP32 Baseline

The FP32 model is trained in PyTorch with cross-entropy loss and evaluated on a
validation and test split. The saved checkpoint is the source of truth for PTQ.
Accuracy, macro-F1, predictions, and confusion matrices are written under
`reports/accuracy/`.

## INT8 Scheme

The supported model path is:

```text
Conv1D -> ReLU -> Conv1D -> ReLU -> Global Average Pooling -> FC
```

Weights and activations use symmetric signed INT8 quantization. The zero point
is fixed to `0`, so dequantization is:

```text
x_fp32 ~= x_int8 * scale
```

Scales are per tensor in the first version:

```text
scale = max(abs(min_value), abs(max_value)) / 127
```

The exported INT8 tensors are clipped to the signed 8-bit range `[-128, 127]`.
The scale denominator remains `127`, which maps the calibrated maximum absolute
value to the positive INT8 endpoint and preserves the standard signed INT8
storage range.

## Bias And Accumulation

Conv1D and FC layers accumulate INT8 products into INT32:

```text
acc_int32 = sum(x_int8 * w_int8) + bias_int32
```

Bias is quantized into the same accumulator domain:

```text
bias_int32 = round(bias_fp32 / (scale_x * scale_w))
```

This makes bias addition a plain INT32 addition in both the Python golden model
and RTL.

## Requantization

The real-valued path after a MAC layer is:

```text
y_fp32 = scale_x * scale_w * acc_int32
y_int8 = round(y_fp32 / scale_y)
```

Equivalently:

```text
y_int8 = round(acc_int32 * real_scale)
real_scale = (scale_x * scale_w) / scale_y
```

For hardware, `quantize_ptq.py` exports multiplier and shift constants:

```text
M, S = approximate_scale_to_multiplier_shift(real_scale, num_bits=31)
y_int8 = clip((acc_int32 * M) >> S, -128, 127)
```

The first Python golden model uses floating-point requantization multipliers
for clarity. A hardware-style helper is present in `golden_int8.py` so later RTL
checks can move to the exact `(acc_int32 * M) >> S` approximation.

## RTL Bring-Up Strategy

Initial RTL tests compare INT32 intermediate outputs before requantization.
This is deliberate. Conv1D INT32 matching proves signed multiplication,
padding, flatten order, bias addition, and accumulation. FC INT32 matching
proves dot-product arithmetic and bias handling. Only after these arithmetic
layers match Python should requantization be added at layer boundaries.

## Exported Artifacts

PTQ writes:

- `quant_params.json`: scales, bias scales, layer metadata, `M`, and `S`.
- `weights_int8.npz`: INT8 Conv1D and FC weights.
- `biases_int32.npz`: INT32 biases.
- `activation_stats.json`: calibration min/max statistics.
- `quant_summary.md`: human-readable summary.

The RTL vector exporters convert selected artifacts into signed decimal text
files under `tb/vectors/`.
