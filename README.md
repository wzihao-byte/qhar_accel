# Q-HAR-Accel: An INT8 Hardware-Friendly Accelerator for WiFi CSI Human Activity Recognition

## Abstract

Q-HAR-Accel is an end-to-end, no-hardware-required workflow that takes a WiFi
Channel State Information (CSI) human activity recognition (HAR) model from
FP32 PyTorch training, through INT8 post-training quantization (PTQ) and a
fixed-point golden model, to Verilog RTL implementation, simulation
verification, and Vivado synthesis preparation. The baseline model,
TinyCSIConvNet, is intentionally small and regular so that the full path from
software to bit-accurate hardware can be reproduced on a Windows laptop without
an FPGA board. A second model, HWTcnCSI, extends the same workflow with dilated
depthwise-separable Conv1D blocks for longer temporal context.

## 1. Motivation

WiFi CSI captures how human motion perturbs wireless multipath propagation,
which makes it a useful sensing modality for indoor activity recognition. It is
more privacy-friendly than cameras because it does not directly record visual
identity, and its tensor shape `[C, T]`, where `C` is the subcarrier dimension
and `T` is time, is regular enough to map cleanly onto Conv1D hardware with
predictable memory access and MAC-based datapaths. These properties make CSI a
natural target for a small, fully verified INT8 accelerator.

## 2. Model Design

TinyCSIConvNet is the hardware-friendly baseline. It uses only Conv1D, ReLU,
global average pooling, and a fully connected output layer; there is no
recurrent state, no softmax attention, and no irregular memory access pattern.
Concretely, the network applies a 32-channel Conv1D, ReLU, a 64-channel Conv1D,
ReLU, global average pooling along the time axis, and a fully connected
projection to seven activity classes. This keeps the first accelerator small
enough that the full PyTorch-to-RTL path remains tractable, while preserving
the operations that dominate larger CSI models.

HWTcnCSI keeps the same regular operation set but introduces dilated
depthwise-separable Conv1D blocks to increase the temporal receptive field
while controlling parameter and MAC counts. It is the proposed model; its
results should not be claimed superior until UT-HAR FP32 and INT8 experiments
are actually completed.

## 3. Workflow

The pipeline is linear: dataset preparation, FP32 training, INT8
post-training quantization, fixed-point golden inference, test vector export,
Verilog RTL implementation, simulation verification with Icarus Verilog, and
Vivado synthesis preparation. The default dataset is a deterministic synthetic
CSI debug set, which lets the entire workflow run end-to-end on any Windows
laptop. Real UT-HAR files are placed under `data/UT_HAR/` for accuracy-relevant
experiments. Synthetic and UT-HAR results answer different questions and
should not be compared directly.

## 4. Quantization

Post-training quantization uses symmetric per-tensor scales with zero-point
zero, which simplifies the hardware datapath. During calibration, the model
performs forward passes over a small calibration set to collect per-layer
activation statistics. Each tensor is then assigned a scale of
`max(|min|, |max|) / 127`, weights are normalized, rounded, clipped to
`[-128, 127]`, and stored as INT8, and biases are quantized to INT32. At
inference time, each layer computes an INT32 accumulator from INT8 inputs and
weights, applies a multiplier-shift requantization derived from the input,
weight, and output scales, and saturates back to INT8. This places all
arithmetic in fixed point and removes the need for floating-point support in
hardware.

![INT8 weight distributions per layer](reports/figures/10_weight_histograms.png)

*Figure 1. Symmetric INT8 weight distributions for the two Conv1D layers and
the fully connected output layer. Distributions are centered around zero, as
expected for symmetric per-tensor quantization, and cleanly fit the
`[-128, 127]` INT8 range.*

## 5. Hardware Architecture

The accelerator top, `qhar_top.v`, instantiates a Conv1D engine, a fully
connected engine, and a controller around a shared signed 8x8 MAC unit that
produces an INT32 partial sum. Multi-cycle accumulation with bias addition
feeds either a ReLU stage or the global average pooling stage, and the
fully connected engine produces INT32 logits as the final output.
All arithmetic is fixed point, scaling is symmetric per tensor, and the model
is roughly four times smaller than the FP32 reference.

![MAC budget per layer](reports/figures/14_mac_breakdown.png)

*Figure 2. Multiply-accumulate budget per layer for TinyCSIConvNet. The first
Conv1D layer dominates the MAC count at roughly 1.8 M of 2.18 M total, which
is consistent with its larger temporal extent and motivates pipelining the
shared MAC unit.*

For the proposed HWTcnCSI path, the project adds standalone RTL arithmetic
blocks before a full optimized accelerator is attempted: `sat_int8` for
combinational signed INT32 to INT8 saturation, `requantize` for combinational
signed INT32 multiplier-shift requantization with saturation,
`depthwise_conv1d` for same-length dilated depthwise Conv1D with INT8 inputs
and weights and INT32 bias and output, and `pointwise_conv1d` for 1x1
channel-mixing convolution with the same precision contract. These blocks are
correctness-first and use internal arrays so testbenches can load deterministic
values directly; AXI, DDR, board-specific interfaces, and a full HWTcnCSI
top-level accelerator are deferred.

## 6. Software Results

Synthetic CSI results confirm that the training, evaluation, and quantization
pipeline functions end-to-end. UT-HAR rows are measured on the extracted real
UT-HAR archive.

![Training curves](reports/figures/05_training_curves.png)

*Figure 3. TinyCSIConvNet training curves on UT-HAR. Train and validation
cross-entropy decrease together for the first 15 epochs; the best validation
macro-F1 is reached around epoch 15, after which mild overfitting appears.*

| Dataset | Model | Precision | Split | Accuracy | Macro-F1 |
| --- | --- | --- | --- | ---: | ---: |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Test | 1.0000 | 1.0000 |
| Synthetic CSI debug | TinyCSIConvNet | INT8 PTQ | Test | 1.0000 | 1.0000 |
| UT-HAR | TinyCSIConvNet | FP32 | Validation | 0.6149 | 0.5614 |
| UT-HAR | TinyCSIConvNet | FP32 | Test | 0.5940 | 0.5078 |
| UT-HAR | TinyCSIConvNet | INT8 PTQ | Test | 0.6040 | 0.5186 |

![FP32 vs INT8 comparison](reports/figures/08_fp32_vs_int8.png)

*Figure 4. FP32 vs INT8 quantization quality on the UT-HAR test split. INT8
PTQ matches and slightly exceeds FP32 in accuracy and macro-F1; prediction
agreement is 96.0%, with a mean absolute logit error of 0.038 and a maximum
of 0.328.*

On UT-HAR, INT8 PTQ produces a slightly higher accuracy and macro-F1 than the
FP32 baseline, with prediction agreement 0.9600, mean absolute logit error
0.0377, and maximum absolute logit error 0.3280. INT8 changed 20 of 500
predictions, with 9 changing from FP32-wrong to INT8-correct, 4 from
FP32-correct to INT8-wrong, and 7 staying wrong but switching class. The small
positive shift is consistent with quantization acting as a mild regularizer on
a small model and dataset; it should not be interpreted as a general claim
that INT8 is more accurate than FP32.

Per-class metrics on the UT-HAR test set are shown below. Sitting (class 2)
and falling (class 4) have the most distinguishable CSI signatures and the
highest F1; walking (class 0) and the unknown class (class 6) are the most
challenging.

![Per-class metrics](reports/figures/07_per_class_metrics.png)

*Figure 5. FP32 per-class precision, recall, F1, and class accuracy on the
UT-HAR test split.*

![Confusion matrix](reports/figures/06_confusion_matrix.png)

*Figure 6. FP32 confusion matrix on the UT-HAR test split, in raw counts (left)
and row-normalized form (right). Sitdown and pickup form the strongest
diagonals; standup and walk are most often confused with bed.*

| Class | FP32 P | FP32 R | FP32 F1 | INT8 P | INT8 R | INT8 F1 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0.359 | 0.424 | 0.389 | 0.377 | 0.485 | 0.424 |
| 1 | 0.544 | 0.556 | 0.549 | 0.537 | 0.644 | 0.586 |
| 2 | 0.697 | 0.721 | 0.709 | 0.709 | 0.728 | 0.718 |
| 3 | 0.544 | 0.500 | 0.521 | 0.546 | 0.480 | 0.511 |
| 4 | 0.667 | 0.777 | 0.718 | 0.687 | 0.760 | 0.722 |
| 5 | 0.636 | 0.350 | 0.452 | 0.722 | 0.325 | 0.448 |
| 6 | 0.333 | 0.161 | 0.217 | 0.357 | 0.161 | 0.222 |

## 7. RTL Verification Results

Verification compares Python INT32 golden activations against Icarus Verilog
simulation output, layer by layer, on exported test vectors. Logs are written
to `reports/rtl_compare/`, and tiny exported vectors are stored under
`tb/vectors/`.

![RTL simulation results](reports/figures/13_rtl_simulations.png)

*Figure 7. Icarus Verilog testbench results. The MAC unit, FC engine, Conv1D
engine, and the integrated `qhar_top` all match the Python golden model
bit-for-bit on their tiny test vectors.*

| Module | Test | Max error | Mismatches | Status |
| --- | --- | ---: | ---: | --- |
| `mac_unit` | signed multiply-add unit | 0 | 0 | PASS |
| `fc_engine` | tiny FC vector | 0 | 0 | PASS |
| `conv1d_engine` | tiny Python-exported Conv1D vector | 0 | 0 | PASS |
| `qhar_top` | Conv1D/ReLU/GAP/FC integration vector | 0 | 0 | PASS |

The Icarus workflow additionally exercises `tb_sat_int8`, `tb_requantize`,
`tb_depthwise_conv1d`, and `tb_pointwise_conv1d` for the HWTcnCSI arithmetic
blocks.

## 8. Model Comparison

The full comparison considers accuracy, macro-F1, parameter count, estimated
MACs, and INT8 stability metrics. HWTcnCSI rows are placeholders until its
UT-HAR FP32 and INT8 experiments are run.

| Model | Precision | Accuracy | Macro-F1 | Params | Est. MACs | Pred. agr. | Mean abs logit err |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| TinyCSIConvNet | FP32 | 0.5940 | 0.5078 | 9,015 | 2.18M | N/A | N/A |
| TinyCSIConvNet | INT8 | 0.6040 | 0.5186 | 9,015 | 2.18M | 0.9600 | 0.0377 |
| HWTcnCSI | FP32 | pending | pending | 21,111 | 5.09M | N/A | N/A |
| HWTcnCSI | INT8 | pending | pending | 21,111 | 5.09M | pending | pending |

## 9. Synthesis Status

Vivado is not installed on the current machine, so synthesis reports are not
available. The script `scripts/run_vivado_synth.tcl` is prepared, and expected
output paths are `reports/synthesis/utilization.rpt` and
`reports/synthesis/timing_summary.rpt`. The table below is intentionally empty;
do not interpret it as FPGA implementation results.

| Top | LUT | FF | DSP | BRAM | WNS | Fmax | Status |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `qhar_top` | N/A | N/A | N/A | N/A | N/A | N/A | Pending Vivado installation |

## 10. Reproducing the Workflow

The project targets Conda environment `qhar` with Python 3.10.20 and
PyTorch 2.11.0+cpu, using `iverilog 12.0` for simulation. After installing
requirements with `pip install -r requirements.txt`, the typical sequence is to
train with `python -m python.train --config configs/ut_har_tiny_csi_cnn.yaml`,
evaluate the best validation checkpoint with `python -m python.evaluate`, run
INT8 quantization via `scripts/run_quant.ps1`, export RTL test vectors via
`scripts/run_export_vectors.ps1`, run the UT-HAR FP32 vs INT8 comparison via
`scripts/run_ut_har_compare.ps1`, run the HWTcnCSI comparison via
`scripts/run_ut_har_hw_tcn_compare.ps1`, and run RTL simulation via
`scripts/run_iverilog.ps1`. Vivado synthesis, when available, is invoked with
`vivado -mode batch -source scripts/run_vivado_synth.tcl`.

## 11. Limitations

The first version uses a tiny model and a small RTL demonstration path. There
is no physical FPGA board, no live CSI capture pipeline, and no Vivado
synthesis on the current machine. The reported synthetic-dataset accuracy of
1.0000 reflects only the synthetic debug split and is not a real-world claim.
RTL simulation checks selected vectors; full accuracy is checked in the
Python INT8 golden model. GRU, LSTM, Transformer, Mamba, attention, and
point-cloud graph models are out of scope for this first accelerator.

## 12. Next Milestones

The next steps are to install Vivado and run the prepared synthesis script,
extract utilization and timing numbers, complete the HWTcnCSI UT-HAR FP32 and
INT8 experiments, improve UT-HAR accuracy beyond the tiny baseline through
repeated runs or cross-validation, add quantization-aware training, explore
INT4 and mixed-precision quantization, and prepare a path toward FPGA
deployment with live or replayed CSI streams. The same workflow is also a
candidate template for mmWave micro-Doppler spectrogram acceleration.

## 13. Documentation

Detailed design notes are split across `docs/model_design.md` (architecture
and hardware rationale), `docs/quantization.md` (FP32, INT8 PTQ, bias scaling,
and requantization), `docs/microarchitecture.md` (RTL datapath and
module-level dataflow), `docs/verification_plan.md` (unit, integration, and
golden-vector verification), and `docs/final_report.md` (formal project
report).
