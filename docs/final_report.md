# Q-HAR-Accel Final Report

## Motivation

Human activity recognition using WiFi Channel State Information (CSI) offers a
privacy-conscious alternative to camera-based indoor sensing. CSI captures
motion-induced perturbations in wireless multipath propagation while avoiding
direct visual recording of people and environments. From a hardware
acceleration perspective, CSI is also attractive because it can be represented
as a regular two-dimensional tensor `[C, T]`, where `C` denotes channel,
subcarrier, or antenna-derived features and `T` denotes time. This regular
structure enables deterministic memory access and Conv1D-oriented computation.

Q-HAR-Accel was developed to demonstrate an end-to-end no-hardware accelerator
workflow: model training, INT8 post-training quantization, fixed-point golden
inference, Verilog RTL implementation, simulation verification, and Vivado
synthesis preparation.

## Current Status

The verified project milestone is:

```text
FP32 training -> INT8 PTQ -> golden vector export -> Verilog RTL simulation
```

The workflow has been verified on a Windows machine with a conda environment
named `qhar`, Python `3.10.20`, and PyTorch CPU `2.11.0+cpu`
(`CUDA=False`). Icarus Verilog is installed and verified with `iverilog 12.0`
and `vvp 12.0`.

Vivado is not installed on the current machine. The command `vivado` is not
recognized in PowerShell, so Vivado synthesis reports are not available yet.
The synthesis script has been prepared, and the synthesis milestone should be
treated as prepared but pending Vivado installation.

## Related Model Choice

Many sequence models can be applied to activity recognition, including GRU,
LSTM, Transformer, Mamba-style state-space models, and graph-based point-cloud
networks. These models can be accurate, but they introduce recurrent state,
attention softmax, dynamic memory access, or irregular graph traversal. Those
features increase the complexity of a first RTL implementation.

This project instead uses TinyCSIConvNet, a compact Conv1D network composed of
Conv1D, ReLU, global average pooling, and a fully connected classifier. This
choice is intentionally conservative: it preserves a meaningful HAR workflow
while keeping the hardware mapping transparent and verifiable.

## Method

The software workflow begins with deterministic dataset loading. The repository
supports UT-HAR-style data layouts and also includes a synthetic CSI dataset so
that the full pipeline can run without external hardware or data collection.

The training stage uses PyTorch FP32 inference and optimization. The model is
trained with cross-entropy loss and Adam. The best checkpoint is selected by
validation macro-F1 rather than test accuracy, preserving the test split for
final evaluation.

After training, the workflow proceeds through INT8 PTQ, fixed-point golden
simulation, text vector export, Verilog simulation, and synthesis script
preparation.

## Method Comparison Plan

The baseline limitation is temporal context. `TinyCSIConvNet` uses two small
Conv1D layers before global average pooling, so each learned feature sees only a
short local window before the sequence is summarized. The existing UT-HAR result
is therefore treated as a compact hardware-friendly baseline, not as the final
accuracy target.

The proposed model is `HWTcnCSI`, a hardware-aware temporal convolutional
network that uses dilated depthwise-separable Conv1D blocks. Dilations enlarge
the temporal receptive field, while depthwise-separable layers reduce the cost
of temporal filtering plus channel mixing compared with full Conv1D blocks.

The comparison uses the same UT-HAR split and the same single-seed workflow.
Metrics include FP32 test accuracy, FP32 macro-F1, INT8 PTQ test accuracy, INT8
PTQ macro-F1, trainable parameter count, and estimated MACs. Macro-F1 is kept as
a primary metric because the UT-HAR classes are not guaranteed to have identical
difficulty or support.

INT8 preservation is evaluated by comparing FP32 and INT8 test predictions from
the same checkpoint. The reported stability metrics are prediction agreement,
mean absolute logit error, and maximum absolute logit error. These metrics show
whether PTQ preserves the FP32 decision behavior, even when accuracy changes by
a small amount.

This is a hardware-aware comparison because both models avoid recurrent layers,
attention, Transformers, Mamba-style sequence layers, BatchNorm, and dropout.
The compared operations remain Conv1D, depthwise Conv1D, pointwise Conv1D, ReLU,
residual addition, global average pooling, and Linear layers. These operations
have predictable loop bounds, static tensor shapes, and MAC-oriented dataflow.
No result should claim HWTcnCSI is better until its UT-HAR FP32 and INT8
experiments have been run and summarized.

## Verified Workflow

The first verified run used the deterministic synthetic CSI debug dataset. This
dataset is included to make the repository runnable without UT-HAR files, WiFi
hardware, or live CSI capture. Synthetic accuracy validates the software and
hardware-verification workflow only.

The next verified stage uses a local UT-HAR archive from `D:\archive.zip`,
extracted to `data/UT_HAR/`. The files use `.csv` names but contain NumPy binary
arrays. The loader detects this format automatically. The loaded split shapes
are train `[3977, 250, 90]`, validation `[496, 250, 90]`, and test
`[500, 250, 90]`, which are normalized to model input shape `[B, 90, 250]`.

The completed workflow stages are:

- FP32 PyTorch training on synthetic CSI debug data.
- FP32 PyTorch training on the extracted UT-HAR archive.
- FP32 test evaluation from the best validation macro-F1 checkpoint.
- INT8 post-training quantization for the non-depthwise `TinyCSIConvNet`.
- INT8 golden evaluation and FP32/INT8 comparison on UT-HAR test data.
- Tiny deterministic RTL vector export to `tb/vectors/`.
- Icarus Verilog simulation of unit and integration testbenches.

## Software Results

The FP32 model was trained successfully on both the synthetic CSI debug dataset
and the extracted UT-HAR archive. The best checkpoint was selected by validation
macro-F1. UT-HAR INT8 PTQ completed and saved quantization artifacts under:

```text
reports/quantization/ut_har_tiny_csi_cnn_int8/
```

| Dataset | Model | Precision | Split | Accuracy | Macro-F1 | Status |
| --- | --- | --- | --- | ---: | ---: | --- |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Validation | N/A | 1.0000 | Best checkpoint selected |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Test | 1.0000 | 1.0000 | Passed |
| Synthetic CSI debug | TinyCSIConvNet | INT8 PTQ | Quantization | N/A | N/A | Completed |
| UT-HAR real dataset | TinyCSIConvNet | FP32 | Validation | 0.6149 | 0.5614 | Best checkpoint, epoch 17 |
| UT-HAR real dataset | TinyCSIConvNet | FP32 | Test | 0.5940 | 0.5078 | Passed |
| UT-HAR real dataset | TinyCSIConvNet | INT8 PTQ | Test | 0.6040 | 0.5186 | Passed |

The UT-HAR FP32/INT8 comparison reports prediction agreement `0.9600`, mean
absolute logit error `0.0377`, and maximum absolute logit error `0.3280`.

### UT-HAR Error Analysis

The UT-HAR error-analysis script compares the saved FP32 and INT8 prediction
CSVs and writes per-class metrics for both precisions:

```text
reports/accuracy/ut_har_tiny_csi_cnn_fp32/per_class_metrics.csv
reports/quantization/ut_har_tiny_csi_cnn_int8/per_class_metrics.csv
reports/quantization/ut_har_tiny_csi_cnn_int8/changed_predictions_summary.json
```

Class-wise accuracy is computed as `correct / class support`, matching recall
for this single-label classifier. INT8 changed `20` of `500` predictions. Of
those changed predictions, `9` moved from FP32 wrong to INT8 correct, `4` moved
from FP32 correct to INT8 wrong, and `7` were wrong under both precisions but
changed to a different predicted class.

| Class | FP32 precision | FP32 recall | FP32 F1 | INT8 precision | INT8 recall | INT8 F1 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0.3590 | 0.4242 | 0.3889 | 0.3765 | 0.4848 | 0.4238 |
| 1 | 0.5435 | 0.5556 | 0.5495 | 0.5370 | 0.6444 | 0.5859 |
| 2 | 0.6974 | 0.7211 | 0.7090 | 0.7086 | 0.7279 | 0.7181 |
| 3 | 0.5435 | 0.5000 | 0.5208 | 0.5455 | 0.4800 | 0.5106 |
| 4 | 0.6667 | 0.7769 | 0.7176 | 0.6866 | 0.7603 | 0.7216 |
| 5 | 0.6364 | 0.3500 | 0.4516 | 0.7222 | 0.3250 | 0.4483 |
| 6 | 0.3333 | 0.1613 | 0.2174 | 0.3571 | 0.1613 | 0.2222 |

## Quantization

The quantization method is symmetric signed INT8 for weights and activations
with INT32 accumulation. Weight and activation zero points are fixed to zero.
Biases are stored as INT32 values using:

```text
bias_int32 = round(bias_fp32 / (scale_x * scale_w))
```

Each MAC layer computes:

```text
acc_int32 = sum(x_int8 * w_int8) + bias_int32
```

The real-valued requantization path is:

```text
y_fp32 = scale_x * scale_w * acc_int32
y_int8 = round(y_fp32 / scale_y)
```

For hardware, the PTQ script exports multiplier and shift constants:

```text
y_int8 = clip((acc_int32 * M) >> S, -128, 127)
```

The first RTL tests compare INT32 intermediate outputs before requantization.
This isolates convolution, bias addition, flatten order, and FC arithmetic from
rounding and saturation behavior.

## RTL Microarchitecture

The RTL is written in plain Verilog. The initial module set includes:

- `mac_unit`: signed INT8 multiply-add into INT32.
- `relu`: signed INT8 ReLU.
- `global_avg_pool`: signed accumulation over time with integer division.
- `fc_engine`: sequential fully connected layer.
- `qhar_top`: tiny integrated Conv1D, ReLU, GAP, and FC path.

The first `qhar_top` is simulation-oriented and exposes internal memories for
testbench loading. This design is not presented as a final high-throughput
accelerator; it is a correctness-first stepping stone that establishes the data
ordering and arithmetic required for later streaming RTL.

## Verification

Verification is layered. Unit tests check MAC and FC arithmetic. Vector-driven
RTL tests use a tiny deterministic model exported from Python with dimensions
small enough for rapid simulation. The Conv1D test compares raw INT32
convolution outputs. The integrated top test compares final INT32 logits.

Full model accuracy is verified in Python through the FP32 evaluator and INT8
golden model. RTL simulation focuses on selected vectors because full UT-HAR
tensor shapes are large and inefficient for early bring-up.

## RTL Verification Results

Tiny RTL vectors were exported successfully to:

```text
tb/vectors/
```

All currently implemented Icarus Verilog simulations passed. These tests
validate arithmetic correctness and tensor flatten order for selected tiny
vectors; they are not full-dataset RTL accuracy tests.

| Module | Test | Max error | Mismatch count | Status |
| --- | --- | ---: | ---: | --- |
| `mac_unit` | signed multiply-add unit test | 0 | 0 | PASS |
| `fc_engine` | tiny FC vector | 0 | 0 | PASS |
| `conv1d_engine` | tiny Python-exported Conv1D vector | 0 | 0 | PASS |
| `qhar_top` | tiny Conv1D/ReLU/GAP/FC integration vector | 0 | 0 | PASS |

## Synthesis

The repository includes a Vivado synthesis script placeholder so that the RTL
structure can be integrated into a standard FPGA tool flow. The current RTL is
intended to be synthesis-aware but not yet optimized for area, throughput, or
timing closure. Future synthesis reports should populate LUT, FF, DSP, BRAM,
timing WNS, and estimated Fmax tables.

On the current machine, Vivado is not installed and `vivado` is not recognized
in PowerShell. Therefore, no LUT, FF, DSP, BRAM, WNS, or estimated Fmax values
are reported. The expected report paths after a successful future Vivado run
are:

```text
reports/synthesis/utilization.rpt
reports/synthesis/timing_summary.rpt
```

| Top | LUT | FF | DSP | BRAM | Timing WNS | Estimated Fmax | Status |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `qhar_top` | N/A | N/A | N/A | N/A | N/A | N/A | Prepared, pending Vivado installation |

## Limitations

The first project version uses a tiny model and a tiny integrated RTL
demonstration. It does not include physical FPGA deployment, live CSI capture,
or board-level I/O. The RTL does not implement GRU, Transformer, Mamba,
attention softmax, or point-cloud graph operations. Requantization is documented
and exported but only partially hooked into RTL because the initial priority is
INT32 layer-wise arithmetic correctness.

The reported synthetic `1.0000` validation macro-F1, `1.0000` test accuracy,
and `1.0000` test macro-F1 are from the synthetic CSI debug dataset only. The
measured UT-HAR results are lower and should be treated as the real-data
baseline for this tiny model. Vivado synthesis has not been run, so this report
does not claim FPGA utilization, timing, board deployment, or achieved clock
frequency.

## Next Milestones

Next milestones include improving UT-HAR accuracy beyond the first tiny
baseline and adding repeated runs or cross-validation for more robust reporting.
The current UT-HAR comparison flow produces FP32 metrics under
`reports/accuracy/ut_har_tiny_csi_cnn_fp32/` and INT8 comparison artifacts under
`reports/quantization/ut_har_tiny_csi_cnn_int8/`.

The hardware-tool milestone is installing Vivado, running the prepared
synthesis script, and extracting LUT, FF, DSP, BRAM, WNS, and estimated Fmax
from the generated reports.

Future engineering work includes adding depthwise separable Conv1D
acceleration, quantization-aware training, INT4 and mixed-precision exploration,
and possible FPGA board deployment with live or replayed CSI streams. A later
RTL version should replace simulation-oriented internal memories with streaming
interfaces and add fully integrated multiplier-shift requantization between
layers. The same workflow could also be extended to mmWave micro-Doppler
spectrogram acceleration.
