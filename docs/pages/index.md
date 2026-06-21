# Q-HAR-Accel

INT8 RTL accelerator package for WiFi CSI human activity recognition.

![HWTcnCSI INT8 RTL pipeline](../assets/qhar_pipeline.svg)

## Evaluation Numbers

| Signal | Current value |
| --- | ---: |
| UT-HAR INT8 accuracy | 0.8820 |
| UT-HAR INT8 macro-F1 | 0.8519 |
| FP32/INT8 agreement | 0.9820 |
| Model size | 21,111 parameters |
| Compute | 5,092,448 MACs/inference |
| Timing-clean evidence | 50 MHz COST profile |

## Evidence Trail

- [How to evaluate](../how_to_evaluate.md)
- [Commercial summary](../commercial_summary.md)
- [Competitive comparison](../competitive_comparison.md)
- [IP interface specification](../ip_interface_spec.md)
- [Risk and limitations](../risk_and_limitations.md)
- [RTL architecture](../hw_tcn_csi_rtl_architecture.md)
- [Verification plan](../verification_plan.md)
- [Reference board decision](../reference_board_decision.md)
- [Vivado PPA matrix](../../reports/synthesis/ppa_matrix.md)
- [NTU-Fi cross-dataset evidence](../../reports/comparison/ntu_fi_hw_tcn.md)
- [PYNQ-Z2 reference firmware](../../firmware/qhar_pynq_z2/README.md)

## How to evaluate

| Step | Command / action | Output to inspect |
| --- | --- | --- |
| clone | `git clone https://github.com/wzihao-byte/qhar_accel.git`<br>`cd qhar_accel` | Local checkout with docs, RTL, scripts, vectors, and firmware. |
| build_bitstream | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_bitstream.ps1 -Stamp eval_pynq_z2 -Jobs 4` | `reports/synthesis/example_design/eval_pynq_z2/bitstream.bit` plus Vivado reports. |
| run firmware | Generate `qhar_weights.c`, build the Vitis baremetal app, then run the XSDB sequence in `firmware/qhar_pynq_z2/README.md`. | UART `[qhar]` boot, weight-load, class, and logit lines checked against exported vectors. |

See [How to evaluate](../how_to_evaluate.md) for prerequisites and the complete
three-step path.

## Competitive Position

Q-HAR-Accel is positioned against general NPU/module approaches, MCU/DSP
software inference, CPU/cloud inference, and research-only WiFi-CSI HAR models.
The claim is qualitative and evidence-scoped: Q-HAR-Accel is strongest when an
evaluator needs a small, CSI-specialized, inspectable RTL/INT8 package rather
than a universal pretrained model or a broad AI accelerator.

See [competitive comparison](../competitive_comparison.md).

## Demo Artifact

The current replay demo renders a sliding-window INT8 HWTcnCSI prediction over
a concatenated CSI stream:

![Replay demo](../../reports/demo/replay_qat_seed42.gif)

The replay demo is useful for reviewing the inference flow and output timeline.
It is not cross-device ESP32 deployment evidence.

## What This Package Is

- Synthesizable HWTcnCSI RTL and AXI integration shell.
- PyTorch training, PTQ, golden-model, and vector-export pipeline.
- Icarus Verilog regression flow for primitives, blocks, full top, and AXI shell.
- Vivado synthesis/implementation/power evidence for named profiles and parts.

## What It Is Not

- A universal pretrained WiFi sensing product.
- A production SDK or board support package.
- A claim of zero-shot transfer across WiFi chipsets.
- A 100 MHz timing-closed implementation.
