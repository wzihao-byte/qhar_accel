# Q-HAR-Accel: An INT8 Hardware-Friendly Accelerator for WiFi CSI Human Activity Recognition

## Abstract

Q-HAR-Accel is an end-to-end, no-hardware-required workflow that takes a WiFi
Channel State Information (CSI) human activity recognition (HAR) model from
FP32 PyTorch training, through INT8 post-training quantization (PTQ) and a
fixed-point golden model, to Verilog RTL implementation, simulation
verification, and Vivado synthesis evidence. The baseline model,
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
Concretely, the network maps 90 CSI input channels to 16 channels with a
same-length `k=5` Conv1D, maps 16 channels to 32 channels with a same-length
`k=3` Conv1D, applies global average pooling along the time axis, and projects
the 32 pooled features to seven activity classes. This keeps the first
accelerator small enough that the full PyTorch-to-RTL path remains tractable,
while preserving the operations that dominate larger CSI models.

HWTcnCSI keeps the same regular operation set but introduces dilated
depthwise-separable Conv1D blocks to increase the temporal receptive field
while controlling parameter and MAC counts. It is the proposed model in this
repository, and the UT-HAR FP32/INT8 workflow has now been completed for both
TinyCSIConvNet and HWTcnCSI.

The HWTcnCSI RTL/IP direction is captured in
`docs/hw_tcn_csi_rtl_architecture.md`. That plan keeps the core board-agnostic
and focuses the evidence package on fixed-point golden matching, RTL
simulation, Vivado synthesis reports, and clear customer integration
boundaries.

The commercial-readiness roadmap is tracked in
`docs/commercial_ip_roadmap.md`. Treat that file as the persistent plan for
closing the gap from research RTL evidence to a company-evaluable edge-AI IP
package.

## 3. Workflow

The pipeline is linear: dataset preparation, FP32 training, INT8
post-training quantization, fixed-point golden inference, test vector export,
Verilog RTL implementation, simulation verification with Icarus Verilog, and
Vivado synthesis reporting. The default dataset is a deterministic synthetic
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

The original integration top, `qhar_top.v`, instantiates a Conv1D engine, a
fully connected engine, and a controller around a shared signed 8x8 MAC unit
that produces an INT32 partial sum. The first observable synthesis top,
`qhar_tiny_int8_top_synth`, proved that the final logits and class output must
be externally visible; otherwise Vivado can optimize the datapath into a
trivial smoke-test netlist.

The current hardware path adds a synthesis-friendlier multi-cycle top:
`qhar_tiny_int8_top_mc_synth`. Its core sequences Conv1, requant/ReLU, Conv2,
requant/ReLU, GAP, FC, and argmax with explicit FSM states and bounded MAC
reuse. The arithmetic contract remains unchanged: INT8 activations and weights,
INT32 bias and accumulation, and signed multiplier-shift requantization of the
form `sat_int8((acc_int32 * M) >>> S)`. This top is still a research RTL
milestone rather than a deployable FPGA accelerator, but it now gives real
synthesis evidence for the full TinyCSIConvNet tensor shape.

The multi-cycle path has also been refactored into a BRAM-friendly storage
style. Large activation, weight, and intermediate buffers are no longer passed
across module boundaries as whole unpacked arrays. Instead,
`conv1d_engine_mc`, `gap_engine_mc`, and `fc_engine_bram` expose narrow
address/data read ports and write ports, while `qhar_tiny_int8_top_mc`
instantiates `bram_sp` storage banks with Vivado RAM-style attributes. The
external `cfg_we/cfg_target/cfg_addr/cfg_wdata` loading interface is preserved,
so weights remain runtime-loadable rather than fixed `$readmemh` ROMs. This is
the L1/L2 storage refactor intended to let Vivado infer block RAM instead of
large FF/MUX fabrics.

The current Conv1 path goes one step further for throughput without returning
to a full im2col buffer. `conv1d_engine_mc_pack4_lb` keeps a small current-time
line/window buffer, forms the active four-lane INT8 activation pack only when a
MAC group is issued, and feeds `mac4_int8` with packed Conv1 weights from
`bram_sp_pack4_i8`. `PAR_MAC=4` is now wired through the main multi-cycle top,
but complete activation im2col packs are not materialized into BRAM.

![MAC budget per layer](reports/figures/14_mac_breakdown.png)

*Figure 2. Multiply-accumulate budget per layer for TinyCSIConvNet. The first
Conv1D layer dominates the MAC count at roughly 1.8 M of 2.18 M total, which
is consistent with its larger temporal extent and motivates pipelining the
shared MAC unit.*

For the proposed HWTcnCSI path, the project adds standalone RTL arithmetic
blocks before a full optimized accelerator is attempted: `sat_int8` for
combinational signed INT32 to INT8 saturation, `requantize` for combinational
signed INT32 multiplier-shift requantization with saturation,
`residual_add_requant_int8` for scale-aligned INT8 residual addition,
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
| UT-HAR | HWTcnCSI | FP32 | Validation | 0.9133 | 0.9041 |
| UT-HAR | HWTcnCSI | FP32 | Test | 0.8800 | 0.8474 |
| UT-HAR | HWTcnCSI | INT8 PTQ | Test | 0.8820 | 0.8519 |

The HWTcnCSI rows above were produced by:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ut_har_hw_tcn_compare.ps1
```

The script trains FP32, evaluates on the test split, runs INT8 PTQ, runs the
INT8 golden model, and refreshes
`reports/comparison/ut_har_model_comparison.csv` and
`reports/comparison/ut_har_model_comparison.md`. For HWTcnCSI, INT8 PTQ
preserves the FP32 prediction almost exactly: prediction agreement is 0.9820,
mean absolute logit error is 0.3269, and maximum absolute logit error is
3.8619 over 500 UT-HAR test samples.

For RTL work, HWTcnCSI vectors are exported with hardware-style integer M/S
requantization:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_export_hw_tcn_vectors.ps1
```

This writes `tb/vectors/hw_tcn_csi/manifest.json`, input samples, all
HWTcnCSI layer-boundary INT8 tensors, weights, biases, and requantization
constants. The export defaults to the `hardware_round` requantization
contract, which adds `2^(S-1)` before each arithmetic right shift on every
HWTcnCSI layer boundary and on both branches of `residual_add_requant_int8`.
Under this contract the current UT-HAR hardware-mode check reproduces the
float-reference PTQ accuracy and macro-F1 exactly (0.8820 / 0.8519, FP32/INT8
prediction agreement 0.9820 across the 500-sample test split). The legacy
unrounded `hardware` mode (0.7980 / 0.7602) is retained only as a historical
reference; the RTL implements the rounded contract by default.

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
engine, integrated `qhar_top`, HWTcnCSI arithmetic blocks, and
`qhar_tiny_int8_top` all match the Python golden model bit-for-bit on their
deterministic test vectors.*

| Module | Test | Max error | Mismatches | Status |
| --- | --- | ---: | ---: | --- |
| `mac_unit` | signed multiply-add unit | 0 | 0 | PASS |
| `mac4_int8` | four-lane signed INT8 packed multiply-add unit | 0 | 0 | PASS |
| `bram_sp_pack4_i8` | scalar-write and packed-read 4xINT8 memory | 0 | 0 | PASS |
| `sat_int8` | signed INT32 to INT8 saturation | 0 | 0 | PASS |
| `requantize` | signed multiplier-shift requantization | 0 | 0 | PASS |
| `fc_engine` | tiny FC vector | 0 | 0 | PASS |
| `conv1d_engine` | tiny Python-exported Conv1D vector | 0 | 0 | PASS |
| `depthwise_conv1d` | same-length depthwise Conv1D vector | 0 | 0 | PASS |
| `pointwise_conv1d` | 1x1 channel-mixing Conv1D vector | 0 | 0 | PASS |
| `requantize_pipe` | 4-stage signed requantization pipeline | 0 | 0 | PASS |
| `conv1d_engine_mc` | BRAM-port multi-cycle Conv1D engine | 0 | 0 | PASS |
| `conv1d_engine_mc_pack4` | packed4 Conv1D engine with prepacked activations | 0 | 0 | PASS |
| `conv1d_engine_mc_pack4_lb` | packed4 Conv1D engine with line/window buffer | 0 | 0 | PASS |
| `gap_engine_mc` | BRAM-port average-over-time GAP engine | 0 | 0 | PASS |
| `qhar_top` | Conv1D/ReLU/GAP/FC integration vector | 0 | 0 | PASS |
| `qhar_tiny_int8_top` | full tiny INT8 Conv/ReLU/Conv/ReLU/GAP/FC datapath | 0 | 0 | PASS |
| `qhar_tiny_int8_top_mc` | BRAM-friendly multi-cycle INT8 TinyCSIConvNet datapath | 0 | 0 | PASS |

The Icarus workflow additionally exercises `tb_sat_int8`, `tb_requantize`,
`tb_depthwise_conv1d`, and `tb_pointwise_conv1d` for the HWTcnCSI arithmetic
blocks, and `tb_qhar_tiny_int8_top` for the new fully INT8 tiny top-level
datapath. The script exports deterministic vectors via
`python -m python.export_test_vectors --tiny_int8_top --out_dir tb/vectors/tiny_int8_top`
and then compiles and runs the matching testbench. The tiny INT8 top testbench
now compares every layer boundary, not only final logits:
`conv1_acc_int32`, `conv1_requant_int8`, `conv1_relu_int8`,
`conv2_acc_int32`, `conv2_requant_int8`, `conv2_relu_int8`,
`gap_sum_int32`, `gap_int8`, `fc_acc_int32`, and `logits`.

The BRAM-port refactor updates `tb_conv1d_engine_mc`,
`tb_gap_engine_mc`, `tb_qhar_tiny_int8_top_mc`, and the packed4 Conv1 benches
to instantiate BRAM-style memories around the engines. A May 4, 2026 rerun
with Icarus Verilog 12.0 passes all rows above. The BRAM-port module benches
now drive configuration, start, and scan signals away from the sampling edge to
avoid simulator races, and `scripts/run_iverilog.ps1` treats any logged `FAIL`
as a hard script failure.

### RTL Debug and Fix Log

An early `tb_qhar_tiny_int8_top` run failed even though all standalone
arithmetic blocks and old integration tests passed. The failing output started
at `conv1_relu` and ended with incorrect logits:

```text
FAIL tb_qhar_tiny_int8_top logits idx=0 expected=-120 actual=582
FAIL tb_qhar_tiny_int8_top logits idx=1 expected=76 actual=-55
FAIL tb_qhar_tiny_int8_top logits idx=2 expected=-156 actual=158
tb_qhar_tiny_int8_top conv1_relu mismatches=62 max_err=127
tb_qhar_tiny_int8_top conv2_relu mismatches=57 max_err=127
tb_qhar_tiny_int8_top gap_int8   mismatches=5 max_err=138
tb_qhar_tiny_int8_top logits     mismatches=3 max_err=702
tb_qhar_tiny_int8_top FAIL total_mismatches=127
```

The fix was instrumented rather than guessed. Python now exports the full tiny
INT8 top boundary set, and `qhar_tiny_int8_top.v` exposes debug memories for
the same boundaries. The first bad boundary was `conv1_requant`: `conv1_acc`
matched exactly, but `conv1_requant[0]` expected `-3` and RTL produced `127`.
With `acc=-23`, `M=1024`, and `S=13`, the correct arithmetic is
`(-23 * 1024) >>> 13 = -3`.

Root cause: the top-level local requantization function used an unsigned
concatenation expression for the INT8 saturation thresholds. Negative
`shifted_local` values could be compared as unsigned large positive values and
therefore incorrectly saturated to `127`. The standalone `rtl/requantize.v`
module was already correct; the bug was local to the new top-level integration
function. The fix replaced those expressions with signed 64-bit-equivalent
threshold constants. After the fix, every `tb_qhar_tiny_int8_top` boundary
reports `mismatches=0 max_err=0` and the test prints PASS.

## 8. Model Comparison

The full comparison considers accuracy, macro-F1, parameter count, estimated
MACs, and INT8 stability metrics. HWTcnCSI improves the single-seed UT-HAR
test accuracy and macro-F1 over TinyCSIConvNet while using about 2.33x more
estimated MACs.

| Model | Precision | Accuracy | Macro-F1 | Params | Est. MACs | Pred. agr. | Mean abs logit err |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| TinyCSIConvNet | FP32 | 0.5940 | 0.5078 | 9,015 | 2.18M | N/A | N/A |
| TinyCSIConvNet | INT8 | 0.6040 | 0.5186 | 9,015 | 2.18M | 0.9600 | 0.0377 |
| HWTcnCSI | FP32 | 0.8800 | 0.8474 | 21,111 | 5.09M | N/A | N/A |
| HWTcnCSI | INT8 | 0.8820 | 0.8519 | 21,111 | 5.09M | 0.9820 | 0.3269 |

## 9. Multi-seed UT-HAR Evaluation

The repository includes a multi-seed runner for publication-grade mean/std
reporting across both UT-HAR models:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ut_har_multiseed_compare.ps1 -Seeds "42,52,62" -Models "tiny_csi_cnn,hw_tcn_csi"
```

For each requested model and seed, the runner trains FP32, evaluates the best
checkpoint on the test split, runs INT8 PTQ, runs INT8 golden evaluation, and
writes FP32-vs-INT8 summaries under:

```text
reports/multiseed/ut_har_tiny_csi_cnn/seed_<seed>/fp32/
reports/multiseed/ut_har_tiny_csi_cnn/seed_<seed>/int8/
reports/multiseed/ut_har_hw_tcn_csi/seed_<seed>/fp32/
reports/multiseed/ut_har_hw_tcn_csi/seed_<seed>/int8/
```

Seed-specific YAML files are generated under `reports/multiseed/configs/`;
the base configs in `configs/` are not permanently edited. Existing complete
seed runs are skipped unless `-Force` is supplied.

The aggregation outputs are:

```text
reports/comparison/ut_har_multiseed_summary.csv
reports/comparison/ut_har_multiseed_summary.md
reports/comparison/ut_har_multiseed_summary.json
```

The current checked summary exists but contains no completed per-seed rows yet:

| Model | Precision | Seeds | Accuracy mean | Macro-F1 mean | Params | Est. MACs | Status |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| TinyCSIConvNet | FP32 | MISSING | N/A | N/A | 9,015 | 2,184,224 | missing seeds: 42,52,62 |
| TinyCSIConvNet | INT8 PTQ | MISSING | N/A | N/A | 9,015 | 2,184,224 | missing seeds: 42,52,62 |
| HWTcnCSI | FP32 | MISSING | N/A | N/A | 21,111 | 5,092,448 | missing seeds: 42,52,62 |
| HWTcnCSI | INT8 PTQ | MISSING | N/A | N/A | 21,111 | 5,092,448 | missing seeds: 42,52,62 |

## 10. Synthesis Status

Vivado 2025.2 is installed under `D:\2025.2\Vivado\bin` on the current
machine. Run synthesis with:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_synth.ps1
```

The wrapper checks for `vivado` on `PATH`, then falls back to the local
Vivado 2025.2 install path if needed. It creates `reports/synthesis/`, runs
`vivado -mode batch -source scripts/run_vivado_synth.tcl`, captures the full
console log to `reports/synthesis/vivado_synth.log`, and invokes the parser
when formal reports are available. The Tcl flow is board-agnostic by default
and now targets `qhar_tiny_int8_top_mc_synth`; use `-Top`, `-Part`, and
`-ClockPeriodNs` on the PowerShell wrapper to override those values.

The latest full-size run before the BRAM-port storage refactor targeted
`qhar_tiny_int8_top_mc_synth` on
`xc7a35tcpg236-1` with a 10 ns clock. `synth_design` completed successfully
with `0 errors`, `0 critical warnings`, and `72 warnings`. The run was stopped
after `synth_design` finished and Vivado spent a long time preparing the very
large synthesized netlist for post-synthesis reporting. Therefore the formal
`report_utilization` and `report_timing_summary` files are intentionally not
present for this run. The synthesis log itself is still enough to support the
main engineering conclusion.

![Full-size multi-cycle synthesis evidence](reports/figures/15_fullsize_mc_synthesis_evidence.svg)

*Figure 8. Pre-refactor full-size multi-cycle synthesis evidence from the
Vivado synthesis log. The datapath is preserved, but the old internal-memory
style maps large activation and weight storage into FF/MUX fabric, making the
design far larger than the Artix-7 35T target.*

| Evidence item | Value | Interpretation |
| --- | ---: | --- |
| `synth_design` elapsed time | 2:20:57 | Full synthesis completed before reporting was stopped |
| Peak Vivado memory | 17.05 GB | Large synthesized netlist and heavy optimization |
| Top-level cell area | 1,747,513 cells | Full datapath preserved, not a smoke test |
| LUT primitives | 711,248 | About 34.2x a 20,800-LUT 35T budget |
| FF primitives | 723,646 | About 17.4x a 41,600-FF 35T budget |
| DSP48E1 | 17 | About 18.9% of the 90-DSP 35T budget |
| MUXF7 + MUXF8 | 310,730 | Symptom of large register-array selection networks |

The result is persuasive for a personal research project because it proves the
important milestone: an observable, full-size, multi-cycle INT8 top can be
elaborated and synthesized without being optimized away. It also gives a
quantitative pre-refactor diagnosis: the problem was no longer missing
observability, but storage architecture. Large packed activation, weight, and
intermediate arrays were inferred as registers and muxes instead of BRAM-style
read-port memories.

The checked RTL now contains the storage fix plus the first packed4 throughput
step:

| Change | Files | Purpose |
| --- | --- | --- |
| Shared synchronous memory template | `rtl/bram_sp.v` | Give Vivado a compact RAM inference pattern with one read and one write port. |
| Packed4 synchronous memory template | `rtl/bram_sp_pack4_i8.v` | Allow scalar runtime loading while reading four INT8 lanes per Conv1 MAC group, with per-output-channel padding. |
| Conv/GAP addr-data ports | `rtl/conv1d_engine_mc.v`, `rtl/gap_engine_mc.v` | Remove whole-array module ports and schedule one memory read per tap/element. |
| Conv1 packed4 line/window engine | `rtl/conv1d_engine_mc_pack4_lb.v`, `rtl/mac4_int8.v` | Generate the current four-lane activation pack at time `t` and avoid storing a full activation im2col expansion. |
| BRAM-port FC engine | `rtl/fc_engine_bram.v` | Let the top-level FC stage read pooled features, weights, and biases through the same storage style. |
| DSP inference hints | `rtl/conv1d_engine_mc.v`, `rtl/fc_engine_bram.v` | Mark signed INT8 multiply products with Vivado `use_dsp` attributes. |
| BRAM-backed top integration | `rtl/qhar_tiny_int8_top_mc.v` | Store inputs, weights, activations, accumulators, GAP buffers, and FC outputs in explicit RAM banks, with Conv1 using `PAR_MAC=4`. |
| Script/testbench updates | `scripts/run_iverilog.ps1`, `scripts/run_vivado_synth.tcl`, `tb/verilog/*_mc.v` | Compile the new storage modules and verify the new addr/data interfaces. |

Post-refactor synthesis was rerun on May 1, 2026 with Vivado 2025.2 for
`qhar_tiny_int8_top_mc_synth`, `xc7a35tcpg236-1`, and a 10 ns target clock.
`synth_design`, `report_utilization`, and `report_timing_summary` all
completed with `0 errors` and `0 critical warnings`. The result confirms the
resource goal: Vivado now infers block RAM for the large stage buffers instead
of exploding them into FF/MUX fabrics.

| Evidence item | Post-refactor value | Interpretation |
| --- | ---: | --- |
| `synth_design` elapsed time | 0:00:41 | Down from 2:20:57 pre-refactor |
| Peak Vivado memory | about 1.78 GB | Down from 17.05 GB pre-refactor |
| LUT | 1,658 / 20,800 | 7.97% of Artix-7 35T LUT budget |
| FF | 1,557 / 41,600 | 3.74% of FF budget |
| DSP48E1 | 13 / 90 | 14.44% of DSP budget |
| Block RAM tile | 25.5 / 50 | 51.00% of BRAM budget |
| WNS at 10 ns | +0.769 ns | Post-synthesis timing meets the 100 MHz target |
| Estimated Fmax | about 108.3 MHz | Based on parsed post-synthesis timing |

The full observable synthesis wrapper has too many package I/O pins for
implementation because it exposes the parallel configuration bus and three
32-bit logits. For place-and-route evidence, `qhar_tiny_int8_top_mc_impl`
keeps runtime loading through a serial 48-bit `{cfg_addr, cfg_wdata}` shift
path and exposes an 8-bit result hash. With that implementation wrapper,
`opt_design`, `place_design`, and `route_design` complete on
`xc7a35tcpg236-1` at the same 10 ns constraint:

| Routed evidence item | Value | Interpretation |
| --- | ---: | --- |
| LUT | 1,586 / 20,800 | 7.63% of Artix-7 35T LUT budget |
| FF | 1,538 / 41,600 | 3.70% of FF budget |
| DSP48E1 | 13 / 90 | 14.44% of DSP budget |
| Block RAM tile | 25.5 / 50 | 51.00% of BRAM budget |
| Routed WNS at 10 ns | +0.686 ns | Routed timing meets the 100 MHz target |
| Routed WHS | +0.020 ns | No hold violations |

For the May 1 BRAM-port baseline, the expected compute latency is explicit.
That first refactor favors clean BRAM inference over throughput: each Conv/FC
MAC tap uses an issue/wait/consume schedule for synchronous memories. With
`T=250`, `C_IN=90`, `C1=16`, `C2=32`, `K1=5`, `K2=3`, and `NUM_CLASSES=7`,
the baseline inference work is approximately:

| Stage | Approximate cycles |
| --- | ---: |
| Conv1 BRAM-port MACs: `16 * 250 * (3 * 90 * 5 + small FSM overhead)` | about 5.4M |
| Conv1 requant/ReLU stream | about 20k-25k |
| Conv2 BRAM-port MACs: `32 * 250 * (3 * 16 * 3 + small FSM overhead)` | about 1.2M |
| Conv2 requant/ReLU stream | about 40k-50k |
| GAP BRAM-port average plus sequential divide | about 241k |
| FC BRAM-port MACs | about 700 |
| Total, excluding configuration writes | about 6.9M |

### Packed4 Window-Buffer Conv1 Log (May 4, 2026)

The latest run replaces the scalar Conv1 inner loop with a four-lane packed
MAC while keeping the light-resource direction: the engine creates the current
activation window at time `t` and does not store a full im2col activation
expansion. Vivado 2025.2 synthesis was rerun for
`qhar_tiny_int8_top_mc_impl`, `xc7a35tcpg236-1`, and a 10 ns target clock.

| Evidence item | Latest value | Interpretation |
| --- | ---: | --- |
| `synth_design` elapsed time | about 0:01:10 | Still fast enough for architecture iteration |
| Peak Vivado memory | about 1.83 GB | Storage remains controlled after packed4 Conv1 |
| LUT | 4,224 / 20,800 | 20.31% of Artix-7 35T LUT budget |
| FF | 6,461 / 41,600 | 15.53% of FF budget |
| DSP48E1 | 15 / 90 | 16.67% of DSP budget |
| Block RAM tile | 11.5 / 50 | 23.00% of BRAM budget |
| WNS at 10 ns | -5.727 ns | New Conv1 packed MAC path needs another pipeline cut |
| Estimated Fmax | about 63.6 MHz | Parsed post-synthesis estimate |

The same implementation wrapper completed `opt_design`, `place_design`, and
`route_design`. The package I/O issue is avoided by the serial configuration
shift path and 8-bit result hash.

| Routed evidence item | Latest value | Interpretation |
| --- | ---: | --- |
| LUT | 4,093 / 20,800 | 19.68% of Artix-7 35T LUT budget |
| FF | 6,495 / 41,600 | 15.61% of FF budget |
| DSP48E1 | 15 / 90 | 16.67% of DSP budget |
| Block RAM tile | 11.5 / 50 | 23.00% of BRAM budget |
| IOB | 22 / 106 | 20.75% of package I/O budget |
| Routed WNS at 10 ns | -6.375 ns | Routed timing is not 100 MHz clean yet |
| Routed WHS | +0.060 ns | No hold violations |
| Estimated routed Fmax | about 61 MHz | Equivalent clock from 10 ns plus 6.375 ns WNS |

The estimated inference work after the packed4 Conv1 change is:

| Stage | Approximate cycles |
| --- | ---: |
| Conv1 window-buffer fill plus packed4 MAC groups | about 589k |
| Conv1 requant/ReLU stream | overlapped, final drain only |
| Conv2 scalar BRAM-port MACs | about 432k |
| Conv2 requant/ReLU stream plus GAP accumulation | overlapped, final drain only |
| GAP sequential divide and writes | about 1.1k |
| FC BRAM-port MACs | about 700 |
| Total, excluding configuration writes | about 1.02M |

The packed4/window-buffer direction is therefore doing the intended job:
estimated latency falls from about 6.9M cycles to about 1.02M cycles, and BRAM
tile use falls from 25.5 to 11.5 because full activation packs are not stored.
The cost is a wider Conv1 timing path. The current routed worst path is inside
`core/u_conv1_engine`, from a packed group/window pipeline register into
`acc_reg`; the next RTL milestone is to pipeline group selection, `mac4_int8`,
and accumulation so the design can recover the 100 MHz target.

### Difficulty Log From This Run

This synthesis experiment exposed several practical issues worth recording:

| Issue | What happened | Engineering takeaway |
| --- | --- | --- |
| Unobservable top risk | Earlier top-level synthesis could collapse into a near-empty smoke test when final logits were not externally observable. | Always synthesize an observable wrapper with `done`, `output_valid`, `class_out`, and final logits. |
| Full-size memory explosion | The MC top preserved computation, but packed internal arrays mapped to hundreds of thousands of FFs and muxes. | Replace large internal arrays with BRAM/ROM-style memories and narrow read/write ports. |
| BRAM refactor tradeoff | The new addr/data design schedules synchronous reads conservatively, so latency rises relative to the previous PAR_MAC estimate. | First make storage fit; recover throughput later with dual-port banking, ping-pong buffers, and wider scheduled read lanes. |
| Packed4 Conv1 timing | The line/window-buffer Conv1 path reduces cycles and BRAM, but the routed worst path now crosses packed lane selection, MAC, and accumulation logic. | Add another pipeline stage before treating the packed4 design as 100 MHz clean. |
| Vivado runtime opacity | Vivado spawned worker processes and spent a long time inside cross-boundary optimization and post-synth netlist preparation. | Treat `synth_design` logs as first-class evidence; do not wait indefinitely for reporting when the netlist is already clearly infeasible. |
| Formal timing report had low marginal value | Because LUT/FF pressure was already tens of times above the target budget, WNS/Fmax would not change the architectural conclusion. | Stop before more heavy reporting when the synthesis log already answers the experiment question. |

## 11. Reproducing the Workflow

The project targets Conda environment `qhar` with Python 3.10.20 and
PyTorch 2.11.0+cpu, using `iverilog 12.0` for simulation. After installing
requirements with `pip install -r requirements.txt`, the typical sequence is to
train with `python -m python.train --config configs/ut_har_tiny_csi_cnn.yaml`,
evaluate the best validation checkpoint with `python -m python.evaluate`, run
INT8 quantization via `scripts/run_quant.ps1`, export RTL test vectors via
`scripts/run_export_vectors.ps1`, run the UT-HAR FP32 vs INT8 comparison via
`scripts/run_ut_har_compare.ps1`, run the HWTcnCSI comparison via
`scripts/run_ut_har_hw_tcn_compare.ps1`, and run RTL simulation via
`scripts/run_iverilog.ps1`. Multi-seed UT-HAR evaluation is invoked with
`scripts/run_ut_har_multiseed_compare.ps1`. Vivado synthesis, when available,
is invoked with `scripts/run_vivado_synth.ps1`, and the implementation wrapper
can be routed with `scripts/run_vivado_impl.ps1` after synthesis writes a DCP.

## 12. Limitations

The first version uses a tiny model and a research RTL demonstration path.
There is no physical FPGA board or live CSI capture pipeline. Vivado synthesis
has run through `synth_design` on an observable full-size multi-cycle top
before and after the BRAM-port refactor, and the packed4 implementation
wrapper has completed place-and-route. The latest packed4/window-buffer design
is area-feasible on the selected Artix-7 35T-scale part, but does not yet meet
the 10 ns timing target after route; it is closer to a 60 MHz implementation
until the Conv1 packed MAC path is pipelined further. The reported
synthetic-dataset accuracy of 1.0000 reflects only the synthetic debug split
and is not a real-world claim. RTL simulation checks selected vectors; full
accuracy is checked in the Python INT8 golden model. GRU, LSTM, Transformer,
Mamba, attention, and point-cloud graph models are out of scope for this first
accelerator.

## 13. Next Milestones

The next hardware step is to pipeline the Conv1 packed4 accumulation path so
the design can recover the 100 MHz timing target. After that, continue
throughput and board-integration work with dual-port/banked memories,
ping-pong activation buffers, and scheduled multi-lane reads while auditing
that Vivado honors the DSP hints on the MAC products. The implementation
wrapper should also be evolved into a real board or AXI-facing load/control
interface before bitstream-oriented work. Software next steps are to improve
UT-HAR robustness through repeated runs or cross-validation, add
quantization-aware training, explore INT4 and mixed-precision quantization,
and prepare a path toward FPGA deployment with live or replayed CSI streams.

## 14. Documentation

Detailed design notes are split across `docs/model_design.md` (architecture
and hardware rationale), `docs/quantization.md` (FP32, INT8 PTQ, bias scaling,
and requantization), `docs/microarchitecture.md` (RTL datapath and
module-level dataflow), `docs/multicycle_tiny_int8_top.md` (the new
multi-cycle MAC-reuse synthesis top), `docs/synthesis_evidence.md` (latest
Vivado synthesis evidence and resource diagnosis), `docs/verification_plan.md`
(unit, integration, and golden-vector verification), and
`docs/final_report.md` (formal project report).
