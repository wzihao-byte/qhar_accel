# Q-HAR-Accel: INT8 Hardware-Friendly WiFi CSI HAR Accelerator

Q-HAR-Accel builds a no-hardware workflow from WiFi CSI human activity
recognition model training to INT8 quantization, fixed-point golden inference,
Verilog RTL implementation, simulation verification, and Vivado synthesis.

## Why WiFi CSI

WiFi Channel State Information (CSI) is a useful signal source for indoor human
activity recognition because it captures how human motion perturbs wireless
multipath propagation. Compared with cameras, CSI sensing is more
privacy-friendly because it does not directly record visual identity. It also
has a regular tensor shape, typically `[C, T]`, where `C` is the CSI channel or
subcarrier dimension and `T` is time. That regular layout makes CSI suitable for
Conv1D hardware acceleration with predictable memory access and MAC-based
datapaths.

## Why TinyCSIConvNet

The baseline model, `TinyCSIConvNet`, is intentionally hardware-friendly. It
uses only Conv1D, ReLU, global average pooling, and fully connected layers.
There is no recurrent state, no softmax attention, and no irregular memory
access pattern. This keeps the first accelerator version small enough for
Windows laptop development while preserving the full path from PyTorch training
to INT8 fixed-point verification and RTL simulation.

## Workflow

```text
Dataset -> FP32 training -> INT8 PTQ -> golden model -> test vectors -> RTL -> simulation -> synthesis
```

The default dataset is deterministic synthetic CSI, so the workflow runs even
without UT-HAR files. Real UT-HAR files can be placed under `data/UT_HAR/` as
described in `data/README.md`.

## Next Dataset Stage

The project now has two explicit dataset stages:

- Synthetic CSI debug dataset: validates that the full software and RTL
  verification workflow runs end-to-end on any Windows laptop.
- UT-HAR real dataset: intended for real FP32 and INT8 accuracy comparison once
  UT-HAR files are placed under `data/UT_HAR/`.

Use `configs/tiny_csi_cnn.yaml` for synthetic debugging and
`configs/ut_har_tiny_csi_cnn.yaml` for UT-HAR experiments. Do not compare
synthetic accuracy against UT-HAR accuracy; they answer different questions.

The current UT-HAR archive was loaded from `D:\archive.zip` and extracted to
`data/UT_HAR/`. It contains NumPy-backed files with `.csv` names and split
shapes:

| Split | Samples | Raw shape | Model input shape |
| --- | ---: | --- | --- |
| Train | 3977 | `[3977, 250, 90]` | `[B, 90, 250]` |
| Validation | 496 | `[496, 250, 90]` | `[B, 90, 250]` |
| Test | 500 | `[500, 250, 90]` | `[B, 90, 250]` |

## Current Status

The current verified milestone is:

```text
FP32 training -> INT8 PTQ -> golden vector export -> Verilog RTL simulation
```

This status was verified on a Windows machine using the synthetic CSI debug
dataset. The synthetic result validates the workflow and code path; it is not a
claim of real UT-HAR performance.

- Conda environment: `qhar`
- Python: `3.10.20`
- PyTorch: `2.11.0+cpu`
- CUDA: `False`
- Icarus Verilog: `iverilog 12.0`, `vvp 12.0`
- Vivado: not installed on the current machine; synthesis is prepared but pending

## Commands

Install requirements:

```powershell
conda activate qhar
pip install -r requirements.txt
pip install torch torchvision torchaudio
```

Train FP32 model:

```powershell
python -m python.train --config configs/tiny_csi_cnn.yaml
```

Evaluate FP32 checkpoint:

```powershell
python -m python.evaluate --config configs/tiny_csi_cnn.yaml --checkpoint reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt
```

Run INT8 post-training quantization:

```powershell
.\scripts\run_quant.ps1
```

Export RTL weights and test vectors:

```powershell
.\scripts\run_export_vectors.ps1
```

Run the UT-HAR FP32 and INT8 comparison workflow after placing real UT-HAR files
under `data/UT_HAR/`:

```powershell
.\scripts\run_ut_har_compare.ps1
```

Run the proposed HWTcnCSI UT-HAR FP32/INT8 workflow and refresh the model
comparison summary:

```powershell
.\scripts\run_ut_har_hw_tcn_compare.ps1
```

Analyze UT-HAR per-class FP32/INT8 errors:

```powershell
python -m python.analyze_ut_har_results
```

Run Icarus Verilog simulations:

```powershell
.\scripts\run_iverilog.ps1
```

Run Vivado synthesis script:

```powershell
vivado -mode batch -source scripts/run_vivado_synth.tcl
```

## Verified Workflow

The following steps have been run successfully on the local Windows setup:

- FP32 training on the deterministic synthetic CSI debug dataset.
- FP32 evaluation using the best validation macro-F1 checkpoint.
- INT8 post-training quantization for `TinyCSIConvNet`.
- Tiny RTL demo vector export to `tb/vectors/`.
- Icarus Verilog simulation for MAC, FC, Conv1D, and integrated tiny top.

## Software Results

The synthetic CSI results show that the training and evaluation pipeline is
functioning. The UT-HAR rows are measured on the extracted real UT-HAR archive,
not on the synthetic debug dataset.

| Dataset | Model | Precision | Split | Accuracy | Macro-F1 | Status |
| --- | --- | --- | --- | ---: | ---: | --- |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Validation | N/A | 1.0000 | Best checkpoint selected |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Test | 1.0000 | 1.0000 | Passed |
| Synthetic CSI debug | TinyCSIConvNet | INT8 PTQ | Quantization | N/A | N/A | Completed |
| UT-HAR real dataset | TinyCSIConvNet | FP32 | Validation | 0.6149 | 0.5614 | Best checkpoint, epoch 17 |
| UT-HAR real dataset | TinyCSIConvNet | FP32 | Test | 0.5940 | 0.5078 | Passed |
| UT-HAR real dataset | TinyCSIConvNet | INT8 PTQ | Test | 0.6040 | 0.5186 | Passed |

INT8 PTQ artifacts are saved under:

```text
reports/quantization/tiny_csi_cnn_int8/
```

For UT-HAR comparison runs, expected outputs are:

```text
reports/accuracy/ut_har_tiny_csi_cnn_fp32/test_metrics.json
reports/quantization/ut_har_tiny_csi_cnn_int8/int8_test_metrics.json
reports/quantization/ut_har_tiny_csi_cnn_int8/fp32_vs_int8_summary.json
reports/accuracy/ut_har_tiny_csi_cnn_fp32/per_class_metrics.csv
reports/quantization/ut_har_tiny_csi_cnn_int8/per_class_metrics.csv
reports/quantization/ut_har_tiny_csi_cnn_int8/changed_predictions_summary.json
```

The current FP32/INT8 comparison summary reports prediction agreement `0.9600`,
mean absolute logit error `0.0377`, and maximum absolute logit error `0.3280`.
The UT-HAR error analysis shows that INT8 changed `20` of `500` predictions:
`9` changed from FP32 wrong to INT8 correct, `4` changed from FP32 correct to
INT8 wrong, and `7` stayed wrong while changing to a different class. Per-class
metrics are saved in the `per_class_metrics.csv` files above. Class-wise
accuracy is reported as `correct / class support`.

| Class | FP32 precision | FP32 recall | FP32 F1 | INT8 precision | INT8 recall | INT8 F1 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0.3590 | 0.4242 | 0.3889 | 0.3765 | 0.4848 | 0.4238 |
| 1 | 0.5435 | 0.5556 | 0.5495 | 0.5370 | 0.6444 | 0.5859 |
| 2 | 0.6974 | 0.7211 | 0.7090 | 0.7086 | 0.7279 | 0.7181 |
| 3 | 0.5435 | 0.5000 | 0.5208 | 0.5455 | 0.4800 | 0.5106 |
| 4 | 0.6667 | 0.7769 | 0.7176 | 0.6866 | 0.7603 | 0.7216 |
| 5 | 0.6364 | 0.3500 | 0.4516 | 0.7222 | 0.3250 | 0.4483 |
| 6 | 0.3333 | 0.1613 | 0.2174 | 0.3571 | 0.1613 | 0.2222 |

## Baseline vs Proposed HWTcnCSI

`TinyCSIConvNet` is the hardware-friendly baseline. `HWTcnCSI` is the proposed
method using dilated depthwise-separable Conv1D blocks to increase temporal
context while keeping the operation set regular.

Accuracy is not the only goal. The comparison should consider accuracy,
macro-F1, parameter count, estimated MACs, and INT8 stability metrics such as
prediction agreement and logit error. HWTcnCSI should not be claimed better
until its UT-HAR FP32 and INT8 experiments are actually run.

The comparison workflow writes:

```text
reports/comparison/ut_har_model_comparison.csv
reports/comparison/ut_har_model_comparison.md
```

| Model | Precision | Split | Accuracy | Macro-F1 | Params | Estimated MACs | Prediction agreement | Mean abs logit error | Max abs logit error | Notes |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| TinyCSIConvNet | FP32 | Validation | N/A | 0.5614 | 9,015 | 2,184,224 | N/A | N/A | N/A | Best validation macro-F1 |
| TinyCSIConvNet | FP32 | Test | 0.5940 | 0.5078 | 9,015 | 2,184,224 | N/A | N/A | N/A | Existing UT-HAR result |
| TinyCSIConvNet | INT8 PTQ | Test | 0.6040 | 0.5186 | 9,015 | 2,184,224 | 0.9600 | 0.0377 | 0.3280 | Existing UT-HAR result |
| HWTcnCSI | FP32 | Test | MISSING | MISSING | 21,111 | 5,092,448 | N/A | N/A | N/A | Pending experiment |
| HWTcnCSI | INT8 PTQ | Test | MISSING | MISSING | 21,111 | 5,092,448 | MISSING | MISSING | MISSING | Pending experiment |

## RTL Verification Results

RTL comparison logs are written under `reports/rtl_compare/`. Tiny exported
vectors are stored under `tb/vectors/`.

| Module | Test | Max error | Mismatch count | Status |
| --- | --- | ---: | ---: | --- |
| `mac_unit` | signed multiply-add unit test | 0 | 0 | PASS |
| `fc_engine` | tiny FC vector | 0 | 0 | PASS |
| `conv1d_engine` | tiny Python-exported Conv1D vector | 0 | 0 | PASS |
| `qhar_top` | tiny Conv1D/ReLU/GAP/FC integration vector | 0 | 0 | PASS |

## RTL Extensions for Proposed HWTcnCSI

The proposed HWTcnCSI path adds standalone RTL arithmetic blocks before a full
optimized accelerator is attempted:

- `sat_int8`: combinational signed INT32 to signed INT8 saturation.
- `requantize`: combinational signed INT32 multiplier-shift requantization with INT8 saturation.
- `depthwise_conv1d`: same-length dilated depthwise Conv1D with INT8 inputs and weights, INT32 bias, and INT32 output.
- `pointwise_conv1d`: 1x1 channel-mixing Conv1D with INT8 inputs and weights, INT32 bias, and INT32 output.

These modules are correctness-first and use internal arrays so Verilog
testbenches can load deterministic values directly. They do not add AXI, DDR,
FPGA board-specific interfaces, or a full HWTcnCSI top-level accelerator yet.

The Icarus workflow now includes:

```text
tb_sat_int8
tb_requantize
tb_depthwise_conv1d
tb_pointwise_conv1d
```

## Synthesis Status

Vivado is not installed on the current machine, and `vivado` is not recognized
in PowerShell. The synthesis script is prepared at
`scripts/run_vivado_synth.tcl`, but synthesis reports are not available yet. Do
not interpret the table below as FPGA implementation results.

| Top | LUT | FF | DSP | BRAM | Timing WNS | Estimated Fmax | Status |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `qhar_top` | N/A | N/A | N/A | N/A | N/A | N/A | Prepared, pending Vivado installation |

Expected future report paths:

```text
reports/synthesis/utilization.rpt
reports/synthesis/timing_summary.rpt
```

## Limitations

- The first version uses a tiny model and a small RTL demonstration path.
- No physical FPGA board is used in the current workflow.
- No live CSI capture pipeline is implemented.
- The reported `1.0000` accuracy and macro-F1 are from the synthetic CSI debug dataset only.
- UT-HAR has been verified on the local archive, but the first model is still a tiny baseline.
- Vivado synthesis has not been run on the current machine because Vivado is not installed.
- GRU, LSTM, Transformer, Mamba, attention, and point-cloud graph RTL are out of scope.
- RTL simulation checks selected vectors; full accuracy is checked in the Python INT8 golden model.

## Next Milestones

- Install Vivado and run `scripts/run_vivado_synth.tcl`.
- Extract LUT, FF, DSP, BRAM, WNS, and estimated Fmax from Vivado reports.
- Improve UT-HAR accuracy beyond the first tiny baseline.
- Add repeated UT-HAR runs or cross-validation for more robust reporting.
- Add depthwise separable Conv1D acceleration.
- Add quantization-aware training (QAT).
- Explore INT4 and mixed-precision quantization.
- Prepare for possible FPGA board deployment with live or replayed CSI streams.
- Extend the same workflow to mmWave micro-Doppler spectrogram acceleration.

## Documentation

- `docs/model_design.md`: model architecture and hardware rationale.
- `docs/quantization.md`: FP32, INT8 PTQ, bias scaling, and requantization.
- `docs/microarchitecture.md`: RTL datapath and module-level dataflow.
- `docs/verification_plan.md`: unit, integration, and golden-vector verification.
- `docs/final_report.md`: formal project report.
