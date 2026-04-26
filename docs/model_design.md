# Model Design

Q-HAR-Accel uses a compact Conv1D model because WiFi CSI is naturally arranged
as a regular `[C, T]` tensor. The channel dimension stores CSI features, such as
subcarrier or antenna-derived values, while the time dimension stores the
activity sequence. This structure maps cleanly to sliding-window convolution
and avoids the irregular memory access patterns that would complicate a first
RTL implementation.

## Baseline: TinyCSIConvNet

`TinyCSIConvNet` is the primary model for the first accelerator milestone:

```text
Input [B, 90, 250]
Conv1d(90 -> 16, kernel=5, padding=2, bias=True)
ReLU
Conv1d(16 -> 32, kernel=3, padding=1, bias=True)
ReLU
Global average pooling over time
Linear(32 -> num_classes, bias=True)
Output logits
```

The model returns logits. Softmax is intentionally omitted because PyTorch
cross-entropy can train directly on logits and hardware inference can select
the maximum logit without computing exponentials.

## Optional Variant: TinyCSIDSConvNet

The repository also includes `TinyCSIDSConvNet` as a future optimization path:

```text
Conv1d(90 -> 16, kernel=5, padding=2)
ReLU
Depthwise Conv1d(16 -> 16, kernel=3, padding=1, groups=16)
Pointwise Conv1d(16 -> 32, kernel=1)
ReLU
Global average pooling
Linear(32 -> num_classes)
```

The depthwise separable variant reduces second-stage convolution MACs, but the
initial INT8 PTQ and RTL path focus on the non-depthwise baseline to keep the
verification surface small.

## Proposed Method: HWTcnCSI

`HWTcnCSI` is a proposed hardware-aware temporal convolutional network for the
UT-HAR CSI setting. It keeps the same regular `[B, C, T]` tensor layout as
TinyCSIConvNet, but increases temporal context with dilated depthwise-separable
Conv1D blocks:

```text
Input [B, 90, 250]
Conv1d(90 -> 32, kernel=5, padding=2, bias=True)
ReLU

Depthwise Conv1d(32 -> 32, kernel=3, padding=1, dilation=1, groups=32)
Pointwise Conv1d(32 -> 32, kernel=1)
Residual add
ReLU

Depthwise Conv1d(32 -> 32, kernel=3, padding=2, dilation=2, groups=32)
Pointwise Conv1d(32 -> 48, kernel=1)
ReLU

Depthwise Conv1d(48 -> 48, kernel=3, padding=4, dilation=4, groups=48)
Pointwise Conv1d(48 -> 64, kernel=1)
ReLU

Global average pooling over time
Linear(64 -> num_classes, bias=True)
Output logits
```

TinyCSIConvNet has a limited temporal receptive field because it uses only two
small Conv1D layers before global average pooling. With kernel sizes 5 and 3,
each final time position can directly mix only a short local neighborhood of the
250-sample CSI sequence. Global average pooling summarizes the sequence, but it
does not add learned long-range temporal interactions before the summary.

Dilated Conv1D helps CSI-HAR by spacing kernel taps across time. The dilation
schedule 1, 2, and 4 expands the effective temporal receptive field while
keeping each convolution as a regular sliding-window operation. This gives the
model a better chance to capture activity patterns that unfold over multiple CSI
frames without introducing recurrent state or sequence-wide attention.

Depthwise-separable Conv1D reduces MACs by splitting temporal filtering and
channel mixing. A standard Conv1D mixes every input channel into every output
channel at every kernel tap. A depthwise Conv1D applies one temporal filter per
channel, and a 1x1 pointwise Conv1D then mixes channels. This preserves a simple
dataflow while avoiding the full `C_in * C_out * K` cost for every temporal
block.

The model remains hardware-friendly because it uses only Conv1D, ReLU, one
residual add, global average pooling, and Linear layers. These operations map to
deterministic multiply-accumulate loops, comparisons, additions, and reductions.
The dilated depthwise layers still have static loop bounds and predictable
memory access patterns.

Attention, recurrent layers, Transformers, BatchNorm, dropout, Mamba-style
state-space layers, and softmax are intentionally omitted. The goal is to
improve temporal modeling without adding irregular control flow, dynamic
sequence dependencies, training-only behavior, or operations that complicate
fixed-point inference and RTL matching.

## Hardware Rationale

TinyCSIConvNet is selected for Verilog because every operation has a simple
fixed-point interpretation:

- Conv1D and FC layers are nested multiply-accumulate loops.
- ReLU is a signed comparison against zero.
- Global average pooling is a sum over time followed by division or a later multiplier-shift approximation.
- The model has no recurrent state.
- The model has no softmax attention.
- The model has no irregular graph or point-cloud memory access.
- Version 1 avoids BatchNorm and dropout to simplify deterministic inference and RTL matching.

The `forward_features(x)` method exposes named intermediate tensors so the
quantizer, fixed-point golden model, and RTL vector exporter can compare layers
one boundary at a time.
