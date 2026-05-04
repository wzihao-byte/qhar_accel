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

`mac4_int8` is the four-lane packed Conv1 primitive. Each lane performs
signed INT8 x signed INT8 multiplication, masked lanes contribute zero, and
the lane products are summed into a signed INT32 result. The default
`PIPELINE=0` mode remains combinational for older engines. With `PIPELINE=1`,
`mac_sum`, `acc_out`, and `out_valid` are registered by one cycle so the
packed Conv1 engine can keep multiplication separate from accumulation.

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

## Complete Tiny INT8 Top-Level Datapath

`qhar_tiny_int8_top` is a second top-level module that better represents a
fully quantized inference path. It does not replace `qhar_top`; both modules
coexist so that the older INT32 integration test stays available.

The datapath is:

```text
input_int8
  -> Conv1 (INT8 x INT8 -> INT32 acc + bias_int32)
  -> requant (acc * M1) >>> S1 -> sat_int8
  -> ReLU on INT8
  -> Conv2 (INT8 x INT8 -> INT32 acc + bias_int32)
  -> requant (acc * M2) >>> S2 -> sat_int8
  -> ReLU on INT8
  -> GAP (sum over time)
  -> requant (gap_acc * Mg) >>> Sg -> sat_int8
  -> FC (INT8 x INT8 -> INT32 acc + bias_int32)
  -> output INT32 logits (optional FC requant via REQUANT_FC=1)
```

The first version uses small dimensions tuned for fast simulation:

```text
C_IN=2, T_IN=16, C1=4, K1=3, C2=5, K2=3, NUM_CLASSES=3
```

All intermediate activations are stored as signed INT8 in internal arrays so
that the testbench can verify each layer boundary independently
(`conv1_relu_mem`, `conv2_relu_mem`, `gap_int8_mem`, `logits_mem`). Conv1D
uses same-length zero padding, GAP is computed as a sum over time followed by
the same multiplier-shift requantization rule as Conv layers, and the FC
stage emits INT32 logits by default to match what a softmax classifier would
consume in software. Setting the `REQUANT_FC` parameter to `1` enables an
optional FC-to-INT8 stage for downstream INT8-only consumers.

The Python exporter
`python -m python.export_test_vectors --tiny_int8_top --out_dir tb/vectors/tiny_int8_top`
applies the same arithmetic policy as RTL (signed INT8 multiply, signed
INT64 product before shift, arithmetic right shift, INT8 saturation, ReLU
after requantization). It writes the input, weights, biases, M and S
constants, and expected per-layer INT8 tensors so the RTL test can be a
bit-exact comparison rather than a numerical tolerance test.

## Observable Synthesis Tops

`qhar_tiny_int8_top_synth` is a synthesis-only wrapper around
`qhar_tiny_int8_top`. It adds an external configuration write path for input
samples, weights, biases, and requantization constants, and it exposes
`done`, `output_valid`, `class_out`, and `logit0_out` through `logit2_out`.
These ports make the final inference result observable at the top level, so
Vivado cannot remove the internal datapath as dead logic.

The first synthesis run with this observable top proves that the datapath is
preserved, but it is not yet a deployable accelerator architecture. The tiny
top still expands a large amount of work into a single clocked transaction,
which produced 324,339 LUTs, 4,486 FFs, 90 DSPs, and WNS of -88.750 ns on
`xc7a35tcpg236-1` at a 10 ns target clock. The next microarchitecture step is
to convert this into a multi-cycle controller that reuses a bounded number of
MAC units before running implementation.

The multi-cycle replacement is described in
`docs/multicycle_tiny_int8_top.md`. It introduces `conv1d_engine_mc`,
`requantize_pipe`, `relu_vec`, `gap_engine_mc`, `qhar_tiny_int8_top_mc`, and
`qhar_tiny_int8_top_mc_synth`.

The pre-refactor full-size multi-cycle synthesis run confirmed that the new
observable top is not optimized away. `synth_design` completed for
`qhar_tiny_int8_top_mc_synth` with `0 errors`, `0 critical warnings`, and
`72 warnings`. The synthesis log reported 17 DSP48E1 cells, 723,646 FF
primitives, 711,248 LUT primitives, and 310,730 MUXF7/MUXF8 cells. This shows
that MAC reuse was present but the large packed memories still inferred FF/MUX
fabric.

The checked RTL now uses BRAM-style storage, a packed4 Conv1
line/window-buffer engine, and a serial configuration implementation wrapper
for routed evidence. `qhar_tiny_int8_top_mc_impl` completes route on
`xc7a35tcpg236-1` at a 10 ns clock with positive routed setup slack. Detailed
evidence is recorded in `docs/synthesis_evidence.md`.

## Pipelined Packed4 Conv1 Engine

`conv1d_engine_mc_pack4_lb` is the current Conv1 engine for the full-size
multi-cycle top. It keeps a line/window-buffer direction and generates the
current packed activation group directly from the window state rather than
materializing a full im2col activation matrix.

The timing-clean Conv1 pipeline is:

```text
1. Issue group/tap/channel/output indices and lane-valid mask.
2. Align the synchronous packed weight read from bram_sp_pack4_i8.
3. Register the activation pack generated from the window buffer.
4. Run mac4_int8 with PIPELINE=1.
5. Add the registered mac_sum into the Conv1 INT32 accumulator.
```

This cuts the old routed critical path:

```text
packed group/window select -> mac4_int8 -> acc_reg
```

into explicit pipeline stages. FSM completion is tied to pipeline drain, so
`done` is asserted only after the final output has consumed the last valid
MAC result.

`bram_sp_pack4_i8` stores Conv1 weights as packed groups of four INT8 values
for the read side while preserving scalar configuration writes. Scalar writes
are staged internally by one cycle and decoded with constant range checks so
address division and modulo do not sit on the BRAM write setup path.

## Performance Counters

`qhar_tiny_int8_top_mc` exposes optional simulation-visible performance
counters:

```text
total_cycle_count
conv1_cycle_count
conv2_cycle_count
gap_cycle_count
fc_cycle_count
```

The counters reset on `start`, count active FSM time by stage, and are checked
by the top-level testbench. The implementation wrapper currently keeps these
signals internal to avoid increasing package I/O; a board or IP wrapper should
map them into a CSR register file.

## Requantization Hook

The hardware boundary is:

```text
y_int8 = sat_int8((acc_int32 * M) >>> S)
```

`M` and `S` are exported by the Python PTQ script. The standalone
`requantize` module verifies this arithmetic independently before it is wired
into a larger HWTcnCSI top.
