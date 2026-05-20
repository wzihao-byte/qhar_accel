# Q-HAR-Accel

INT8 RTL accelerator package for WiFi CSI human activity recognition.

```text
CSI tensor [C,T]
   -> HWTcnCSI Conv1D stem
   -> dilated depthwise/pointwise temporal blocks
   -> INT8 requantization + residual path
   -> global average pooling
   -> 7-class logits and argmax
```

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

- [Commercial summary](https://github.com/wzihao-byte/qhar_accel/blob/main/docs/commercial_summary.md)
- [IP interface specification](https://github.com/wzihao-byte/qhar_accel/blob/main/docs/ip_interface_spec.md)
- [Risk and limitations](https://github.com/wzihao-byte/qhar_accel/blob/main/docs/risk_and_limitations.md)
- [RTL architecture](https://github.com/wzihao-byte/qhar_accel/blob/main/docs/hw_tcn_csi_rtl_architecture.md)
- [Verification plan](https://github.com/wzihao-byte/qhar_accel/blob/main/docs/verification_plan.md)
- [Reference board decision](https://github.com/wzihao-byte/qhar_accel/blob/main/docs/reference_board_decision.md)
- [Vivado PPA matrix](https://github.com/wzihao-byte/qhar_accel/blob/main/reports/synthesis/ppa_matrix.md)
- [NTU-Fi cross-dataset evidence](https://github.com/wzihao-byte/qhar_accel/blob/main/reports/comparison/ntu_fi_hw_tcn.md)
- [PYNQ-Z2 reference firmware](https://github.com/wzihao-byte/qhar_accel/blob/main/firmware/qhar_pynq_z2/README.md)

## Demo Artifact

The current replay demo renders a sliding-window INT8 HWTcnCSI prediction over
a concatenated CSI stream:

![Replay demo](https://raw.githubusercontent.com/wzihao-byte/qhar_accel/main/reports/demo/replay_qat_seed42.gif)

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
