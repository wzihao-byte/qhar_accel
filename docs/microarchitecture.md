# Microarchitecture

The RTL microarchitecture is built around signed INT8 data, signed INT32
accumulation, and simple module-level handshakes. The first version favors
readability and exact simulation over high-throughput memory scheduling.

## Fixed-Point Convention

Weights and activations are signed two's-complement INT8 values. Biases,
partial sums, Conv1D outputs before requantization, GAP outputs, and FC logits
are signed INT32 values. The INT8 saturation range is `[-128, 127]`, matching
the Python quantization clipping convention.

`fixed_point_pkg.vh` defines width constants and saturation constants.

## INT8 Inference Datapath

The proposed INT8 datapath follows the same convention as the Python PTQ
golden model:

```text
activation_int8 x weight_int8 -> product_int16
product_int16 + bias_int32 -> accumulator_int32
accumulator_int32 -> requantize -> activation_int8
```

The first full `qhar_top` still compares INT32 layer outputs for the tiny
baseline path, but the added `sat_int8` and `requantize` modules define the
boundary needed between quantized HWTcnCSI layers.

## Why INT8 x INT8 Uses INT32 Accumulation

An INT8 multiply produces a signed 16-bit product. A convolution or fully
connected layer sums many of these products and adds an INT32 bias. Accumulating
directly in INT8 would overflow almost immediately and would not match the
Python fixed-point reference. INT32 accumulation preserves enough range for the
sum:

```text
acc_int32 = bias_int32 + sum(x_int8 * w_int8)
```

Saturation is applied only when converting the accumulated result back to INT8.

## Requantization and Saturation

`sat_int8` clamps a signed INT32 value into the signed INT8 range:

```text
if x > 127:   y = 127
if x < -128:  y = -128
else:         y = x[7:0]
```

`requantize` applies the multiplier-shift approximation exported by PTQ:

```text
scaled  = acc_int32 * multiplier
shifted = scaled >>> shift
y_int8  = saturate_to_int8(shifted)
```

The first version is combinational and uses a signed 64-bit intermediate for
the product. Rounding can be added later once the Python reference and RTL
policy are fixed to the same rule.

## MAC Unit

`mac_unit` is a combinational signed multiply-add block:

```text
product = signed_int8(a) * signed_int8(b)
acc_out = acc_in + sign_extend(product)
```

It is the arithmetic primitive for Conv1D and FC datapaths.

## ReLU

`relu` clamps signed INT8 values:

```text
out = 0 if in < 0 else in
```

The current `qhar_top` uses INT32 ReLU internally before GAP because the tiny
integration test compares raw INT32 arithmetic before requantization.

## Global Average Pooling

`global_avg_pool` sums over time and divides by `T`:

```text
for c in range(C):
  sum = 0
  for t in range(T):
    sum += input[c, t]
  output[c] = sum / T
```

Version 1 uses integer division for clarity. A later synthesis-oriented version
can replace division with a fixed multiplier and shift.

## FC Engine

`fc_engine` stores input, weight, bias, and output memories internally. The
testbench can initialize these arrays directly or through exported vector
files. Its dataflow is:

```text
for o in range(OUT_FEATURES):
  acc = bias[o]
  for i in range(IN_FEATURES):
    acc += input[i] * weight[o, i]
  output[o] = acc
```

The module computes one multiply-accumulate per cycle in the sequential version.

## Depthwise Conv1D Datapath

`depthwise_conv1d` computes one temporal convolution per channel:

```text
for c in range(C):
  for t in range(T):
    acc = bias[c]
    for k in range(K):
      tt = t + (k - K//2) * DILATION
      if 0 <= tt < T:
        acc += x[c, tt] * w[c, k]
    y[c, t] = acc
```

The module assumes stride 1 and same-length zero padding implied by
`DILATION * (K / 2)`. It stores `x[C, T]`, `w[C, K]`, `bias[C]`, and `y[C, T]`
in internal arrays so the testbench can load deterministic data directly.

## Pointwise Conv1D Datapath

`pointwise_conv1d` implements the 1x1 channel-mixing stage used after a
depthwise temporal filter:

```text
for t in range(T):
  for o in range(C_OUT):
    acc = bias[o]
    for i in range(C_IN):
      acc += x[i, t] * w[o, i]
    y[o, t] = acc
```

This layer has no temporal kernel. It is a regular matrix-vector multiply at
each time index, with static loop bounds and contiguous flattened memory
ordering.

## Why Depthwise Separable Conv1D Is Hardware-Friendly

Depthwise separable Conv1D splits temporal filtering from channel mixing. The
depthwise layer uses one small temporal filter per channel, and the pointwise
layer mixes channels with 1x1 convolutions. Compared with a full Conv1D block,
this reduces MAC count while preserving predictable nested loops, fixed tensor
shapes, and simple signed multiply-accumulate arithmetic.

This matches the HWTcnCSI goal: increase temporal receptive field through
dilation without adding recurrent state, attention, dynamic indexing, AXI, DDR,
or board-specific control logic.

## First qhar_top

`qhar_top` integrates:

```text
Conv1D -> ReLU -> Global Average Pooling -> FC
```

It exposes internal memories so vector-driven testbenches can load data:

```text
input_mem
conv_weight_mem
conv_bias_mem
conv_out_mem
conv_relu_mem
gap_mem
fc_weight_mem
fc_bias_mem
output_mem
```

The tiny RTL demo uses `C_IN=2`, `T_IN=16`, `C_MID=4`, `K=3`, and
`NUM_CLASSES=3`. This is intentionally smaller than the full CSI model so that
simulation stays fast while proving arithmetic correctness and flatten order.

## Requantization Hook

The hardware boundary is:

```text
y_int8 = sat_int8((acc_int32 * M) >>> S)
```

`M` and `S` are exported by the Python PTQ script. The standalone
`requantize` module verifies this arithmetic independently before it is wired
into a larger HWTcnCSI top.
