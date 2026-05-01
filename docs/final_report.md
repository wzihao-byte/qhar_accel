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
synthesis reporting.

## Current Status

The verified project milestone is:

```text
FP32 training -> INT8 PTQ -> golden vector export -> Verilog RTL simulation
-> observable Vivado synthesis
```

The workflow has been verified on a Windows machine with a conda environment
named `qhar`, Python `3.10.20`, and PyTorch CPU `2.11.0+cpu`
(`CUDA=False`). Icarus Verilog is installed and verified with `iverilog 12.0`
and `vvp 12.0`.

Vivado 2025.2 is installed under `D:\2025.2\Vivado\bin`. The synthesis script
has been run for `qhar_tiny_int8_top_mc_synth` before the BRAM-port storage
refactor. `synth_design` completed for the full-size multi-cycle top, proving
that the observable final logits and class output preserve the real INT8
datapath. Formal post-synthesis utilization and timing reports were
intentionally not generated for that run because the synthesis log already
showed an infeasible FF/LUT footprint. The checked RTL now contains the first
BRAM-friendly storage refactor; it still needs fresh simulation and synthesis
on a machine with the required tools installed.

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
simulation, text vector export, Verilog simulation, and Vivado synthesis
reporting.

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

## TinyCSIConvNet vs HWTcnCSI

### Motivation

`TinyCSIConvNet` uses two short Conv1D layers, so each learned feature only
sees a small temporal window before global average pooling. Many CSI activities
have temporal structure that spans dozens of time steps, so a longer receptive
field is expected to help. `HWTcnCSI` keeps the same hardware-friendly operator
set (Conv1D, ReLU, residual addition, GAP, Linear) but adds three dilated
depthwise-separable Conv1D blocks to enlarge that receptive field while
controlling parameter count and MACs. This is the proposed model. Reporting it
alongside `TinyCSIConvNet` lets us compare accuracy, macro-F1, parameter cost,
estimated MACs, and INT8 stability under exactly the same dataset and seed.

### Comparison Table

The table below is read directly from
`reports/comparison/ut_har_model_comparison.csv` after the comparison workflow
has been run. `MISSING` indicates that the corresponding artifact was not
present at the time this document was last generated.

| Model | Precision | Split | Accuracy | Macro-F1 | Params | Est. MACs | Pred. agr. | Mean abs logit err | Max abs logit err |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TinyCSIConvNet | FP32 | test | 0.5940 | 0.5078 | 9,015 | 2,184,224 | N/A | N/A | N/A |
| TinyCSIConvNet | INT8 PTQ | test | 0.6040 | 0.5186 | 9,015 | 2,184,224 | 0.9600 | 0.0377 | 0.3280 |
| HWTcnCSI | FP32 | test | 0.8800 | 0.8474 | 21,111 | 5,092,448 | N/A | N/A | N/A |
| HWTcnCSI | INT8 PTQ | test | 0.8820 | 0.8519 | 21,111 | 5,092,448 | 0.9820 | 0.3269 | 3.8619 |

The HWTcnCSI rows are produced by:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ut_har_hw_tcn_compare.ps1
```

This trains the FP32 HWTcnCSI checkpoint, selects the best epoch by validation
macro-F1 (the test split is never used for selection), evaluates the FP32
checkpoint on the test split, runs INT8 PTQ with eight calibration batches,
runs the Python INT8 golden model, and regenerates
`reports/comparison/ut_har_model_comparison.{csv,md}`.

### Interpretation

`HWTcnCSI` carries roughly 2.3x the parameters of `TinyCSIConvNet`
(21,111 vs 9,015) and roughly 2.3x the estimated MAC budget
(5.09 M vs 2.18 M). The architectural justification is the dilated
depthwise-separable stack, which broadens the temporal receptive field through
dilations 1, 2, and 4 while keeping the per-block MAC cost low through the
depthwise + pointwise factorization. In the current single-seed UT-HAR run,
that extra cost improves FP32 test accuracy from 0.5940 to 0.8800 and
macro-F1 from 0.5078 to 0.8474. INT8 PTQ preserves HWTcnCSI decisions with
0.9820 prediction agreement, mean absolute logit error 0.3269, and maximum
absolute logit error 3.8619.

### Multi-Seed Evaluation

The repository ships a multi-seed launcher and an aggregation script so that
the final report can be upgraded from single-seed to mean +/- std reporting
without manual per-seed bookkeeping. The launcher

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ut_har_multiseed_compare.ps1 -Seeds "42,52,62" -Models "tiny_csi_cnn,hw_tcn_csi"
```

trains, evaluates, and quantizes each listed model for each listed seed,
writing the per-seed artifacts under

```text
reports/multiseed/ut_har_tiny_csi_cnn/seed_<seed>/{fp32,int8}/
reports/multiseed/ut_har_hw_tcn_csi/seed_<seed>/{fp32,int8}/
```

and then calls
`python -m python.aggregate_multiseed --seeds 42,52,62 --models tiny_csi_cnn,hw_tcn_csi`.
The aggregator writes

```text
reports/comparison/ut_har_multiseed_summary.csv
reports/comparison/ut_har_multiseed_summary.md
reports/comparison/ut_har_multiseed_summary.json
```

with columns `model, precision, seeds, accuracy_mean, accuracy_std,
macro_f1_mean, macro_f1_std, prediction_agreement_mean,
prediction_agreement_std, mean_abs_logit_error_mean,
mean_abs_logit_error_std, max_abs_logit_error_mean, max_abs_logit_error_std,
params, estimated_macs, notes`. The default seed list is `42, 52, 62`; the
launcher accepts `-Seeds "42,52,62,72,82"` and `-Models
"tiny_csi_cnn,hw_tcn_csi"` so the configuration is extensible without
editing the script. Best checkpoints are still selected by validation
macro-F1; the test split is only used for final evaluation. Per-seed
configs are materialized under `reports/multiseed/configs/` so the
original YAML files in `configs/` are never overwritten.

The current aggregated files exist, but no per-seed multi-run artifacts have
been generated yet. Therefore the summary table is a pending-status table, not
a performance claim:

| Model | Precision | Seeds | Accuracy mean +/- std | Macro-F1 mean +/- std | Pred. agreement mean +/- std | Mean abs logit error mean +/- std | Params | Est. MACs | Status |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| TinyCSIConvNet | FP32 | MISSING | N/A | N/A | N/A | N/A | 9,015 | 2,184,224 | missing seeds: 42,52,62 |
| TinyCSIConvNet | INT8 PTQ | MISSING | N/A | N/A | N/A | N/A | 9,015 | 2,184,224 | missing seeds: 42,52,62 |
| HWTcnCSI | FP32 | MISSING | N/A | N/A | N/A | N/A | 21,111 | 5,092,448 | missing seeds: 42,52,62 |
| HWTcnCSI | INT8 PTQ | MISSING | N/A | N/A | N/A | N/A | 21,111 | 5,092,448 | missing seeds: 42,52,62 |

### Limitation: Single Seed

Both models in this section are trained with a single deterministic seed
(`train.seed = 42`). UT-HAR is small enough that single-seed metrics show
real run-to-run variance, so any FP32 or INT8 difference between the two
models should be interpreted with caution. A multi-seed evaluation is
prepared under `scripts/run_ut_har_multiseed_compare.ps1` and
`python/aggregate_multiseed.py`; once those have been executed, the
multi-seed mean and standard deviation are summarized under
`reports/comparison/ut_har_multiseed_summary.{csv,md,json}`. Until then,
`TinyCSIConvNet vs HWTcnCSI` numbers should be treated as single-seed
indicators rather than confirmed regressions or improvements.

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

The repository includes a board-agnostic Vivado synthesis workflow so that the
RTL structure can be integrated into a standard FPGA tool flow. The current
default synthesis top is `qhar_tiny_int8_top_mc_synth`, a synthesis-only
observable wrapper around the full-size multi-cycle INT8 TinyCSIConvNet RTL.
The wrapper exposes `done`, `output_valid`, `class_out`, and three final logits
so Vivado must preserve the real datapath instead of reducing the design to an
unobservable smoke test.

On the current machine, Vivado 2025.2 is installed under
`D:\2025.2\Vivado\bin`. The latest full-size run before the BRAM-port storage
refactor targeted
`xc7a35tcpg236-1` with a 10 ns clock. `synth_design` completed with `0 errors`,
`0 critical warnings`, and `72 warnings`. Runtime was 2:20:57 elapsed with a
17.05 GB peak memory footprint.

The run was stopped after `synth_design` because Vivado spent a long time
preparing the very large synthesized netlist for post-synthesis logic
optimization and reporting. Formal `report_utilization` and
`report_timing_summary` files were therefore not generated for this run. This
does not weaken the current architectural conclusion, because the synthesis log
already shows that the datapath is preserved and that the old storage
structure is far beyond the Artix-7 35T resource scale.

| Evidence item | Value | Interpretation |
| --- | ---: | --- |
| Top-level cell area | 1,747,513 cells | Full datapath preserved |
| LUT primitives | 711,248 | About 34.2x a 20,800-LUT 35T budget |
| FF primitives | 723,646 | About 17.4x a 41,600-FF 35T budget |
| DSP48E1 | 17 | About 18.9% of the 90-DSP 35T budget |
| MUXF7 + MUXF8 | 310,730 | Large register-array selection fabric |

This should be interpreted as real synthesis evidence, not as a final
accelerator implementation. The previous expanded observable top proved that
observability was required, but it still performed too much combinational work.
The pre-refactor multi-cycle top proved bounded MAC reuse and exposed the next
bottleneck: large activation, weight, and intermediate arrays were inferred as
FF/MUX fabric instead of BRAM/ROM-style storage. The checked RTL now includes
that first storage refactor through `bram_sp`, addr/data MC engines, and a
BRAM-backed `qhar_tiny_int8_top_mc`. The next RTL milestone is rerunning
Icarus/Vivado on this refactor, not place-and-route.

The synthesis workflow is

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_synth.ps1
```

The wrapper checks for `vivado` on `PATH`, runs
`vivado -mode batch -source scripts/run_vivado_synth.tcl`, captures the
console log to `reports/synthesis/vivado_synth.log`, and invokes
`python -m python.parse_vivado_reports --top qhar_tiny_int8_top_mc_synth` to
write `reports/synthesis/synthesis_summary.{csv,md,json}` when formal
utilization and timing reports exist. When those reports are missing or
malformed, the parser emits `N/A` and a descriptive `status` field instead of
fabricating numbers.

## Limitations

The first project version uses a tiny model and a research RTL demonstration.
It does not include physical FPGA deployment, live CSI capture, or board-level
I/O. The RTL does not implement GRU, Transformer, Mamba, attention softmax, or
point-cloud graph operations. Requantization is documented, exported, and
verified in the INT8 TinyCSIConvNet path, but the full-size synthesis result is
still a pre-refactor diagnostic milestone rather than a timing-closed FPGA
accelerator.

The reported synthetic `1.0000` validation macro-F1, `1.0000` test accuracy,
and `1.0000` test macro-F1 are from the synthetic CSI debug dataset only. The
measured UT-HAR results are lower and should be treated as the real-data
baseline for this tiny model. Vivado synthesis has run on an observable top
before the storage refactor, but this report still does not claim timing
closure, board deployment, or an area-feasible accelerator clock frequency.
The current synthesis result is a diagnostic milestone showing that the
datapath is preserved; the new BRAM-port RTL must still be verified and
synthesized.

## Next Milestones

Next milestones include improving UT-HAR accuracy beyond the first tiny
baseline and adding repeated runs or cross-validation for more robust reporting.
The current UT-HAR comparison flow produces FP32 metrics under
`reports/accuracy/ut_har_tiny_csi_cnn_fp32/` and INT8 comparison artifacts under
`reports/quantization/ut_har_tiny_csi_cnn_int8/`.

The hardware-tool milestone of proving a non-empty observable full-size
synthesis top has been completed. The next hardware milestone is validating
the new BRAM/ROM-friendly memories and explicit read ports with Icarus and
Vivado, then rerunning synthesis before attempting implementation.

Future engineering work includes adding depthwise separable Conv1D
acceleration, quantization-aware training, INT4 and mixed-precision exploration,
and possible FPGA board deployment with live or replayed CSI streams. A later
RTL version should replace simulation-oriented internal memories with streaming
interfaces and add fully integrated multiplier-shift requantization between
layers. The same workflow could also be extended to mmWave micro-Doppler
spectrogram acceleration.
