# Q-HAR-Accel Risk And Limitations

This page states the engineering and product boundaries for an early company
evaluation of Q-HAR-Accel. It is intended to prevent a reviewer from mistaking
the current IP package for a productized sensing system.

## Cross-Device Transfer

Zero-shot transfer across WiFi CSI devices is a known hard problem. Published
WiFi-CSI HAR work commonly reports strong intra-device results around the
85-95% range, while cross-device zero-shot results can fall below 30% because
the CSI amplitude/phase distribution changes with radio chipset, antenna,
firmware, channel bandwidth, placement, and environment.

The current IP should therefore be evaluated as a retrainable CSI inference
accelerator and toolchain, not as a universal pretrained model. A customer
should expect to collect target-hardware data and run the provided training,
PTQ, golden-vector, and RTL verification flow for each deployed hardware
family. The existing ESP32 capture loader and converter are Phase 6
infrastructure, but ESP32 cross-device inference is not part of the Phase 5
acceptance path.

## Dataset Limits

The main accuracy evidence is from lab datasets:

| Dataset | Hardware context | Use in this repo | Limitation |
| --- | --- | --- | --- |
| UT-HAR | Intel 5300 CSI, 5 GHz lab setup | Primary HWTcnCSI training and INT8 evidence | Does not represent production rooms, people, routers, or device positions. |
| NTU-Fi | Atheros 9580 CSI lab setup | Cross-dataset evidence package | Confirms pipeline portability, not zero-shot device generalization. |

Reported UT-HAR HWTcnCSI reference numbers are:

| Metric | Value |
| --- | ---: |
| FP32 test accuracy | 0.8800 |
| FP32 test macro-F1 | 0.8474 |
| INT8 `hardware_round` accuracy | 0.8820 |
| INT8 `hardware_round` macro-F1 | 0.8519 |
| FP32/INT8 prediction agreement | 0.9820 |

Production accuracy must be measured on the customer's target devices and
deployment conditions. No claim is made here for homes, offices, multi-person
scenes, non-target movement, router relocation, day-to-day drift, or
regulatory RF variants.

## Performance And Timing Envelope

The Phase 4 PPA package supports a conservative 50 MHz operating point for
the COST profile. The 100 MHz PERF profile is retained as a comparison point
but is not timing-clean in the current RTL.

| Run | Profile | Part | Clock target | Routed WNS | Status |
| --- | --- | --- | ---: | ---: | --- |
| `stage4_cost_35t` | COST | `xc7a35tcpg236-1` | 20 ns / 50 MHz | 0.261 ns | timing-clean |
| `stage4_cost_s25` | COST | `xc7s25csga225-1` | 20 ns / 50 MHz | 0.106 ns | timing-clean |
| `stage4_perf_35t` | PERF | `xc7a35tcpg236-1` | 10 ns / 100 MHz | -9.826 ns | not timing-clean |
| `stage4_perf_s25` | PERF | `xc7s25csga225-1` | 10 ns / 100 MHz | -9.537 ns | not timing-clean |

Moving the design to 100 MHz requires another RTL timing pass, most likely
additional pipeline cuts around the stem/pointwise datapaths and residual
requantization. That work is explicitly outside the W1 Phase 5 package.

## Resource Envelope

The current HWTcnCSI model and RTL are small compared with a general-purpose
NPU, but they are not a microcontroller firmware-only solution.

| Item | Current value |
| --- | ---: |
| Trainable parameters | 21,111 |
| Estimated MACs per inference | 5,092,448 |
| COST 35T routed LUT / FF / DSP / BRAM | 8003 / 2203 / 84 / 30 |
| COST S25 routed LUT / FF / DSP / BRAM | 7942 / 2232 / 74 / 30 |
| COST 35T routed dynamic / static power | 120 mW / 72 mW |
| COST S25 routed dynamic / static power | 122 mW / 62 mW |

The reported power values are Vivado estimates from the current switching
assumptions and should be treated as comparative evidence, not final board
power. Board-level power depends on clocking, DMA traffic, memory subsystem,
I/O, activity factors, and the customer's implementation flow.

## Integration Boundary

The current deliverable is an IP evaluation package:

- synthesizable HWTcnCSI RTL core and AXI shell
- training, PTQ, INT8 golden, vector export, and simulation flow
- reproducible PPA, lint, CDC, and regression evidence
- documentation for the current AXI-Lite and AXI4-Stream interface

It does not include:

- a product SDK
- a production device driver
- a DMA engine or DDR controller
- RF capture firmware for every customer chipset
- multi-device domain adaptation automation
- ASIC DFT, scan, STA signoff, or physical implementation collateral

A PYNQ-Z2 reference block design and a polled Cortex-A9 baremetal hello-world
firmware are provided (`scripts/build_block_design.tcl`,
`scripts/build_bitstream.ps1`, `firmware/qhar_pynq_z2/`). They are intended as
auditable reference material, not a productized SDK; the host build still
requires a Vivado installation with Zynq-7000 (`xc7z020clg400-1`) device
support installed.

## Customer Responsibilities

An evaluation customer should plan to provide:

- target CSI capture hardware and firmware access
- target-domain labeled data for the intended activity set
- a calibration split for PTQ or QAT
- SoC/FPGA integration around AXI-Lite, AXI4-Stream, DMA, memory, clocking, and reset
- bitstream generation, board bring-up, and host software
- deployment validation for false positives, false negatives, environment drift, and privacy requirements

The repository reduces this work to a known training and verification pipeline,
but it cannot remove the need for target-hardware data.

## Phase 5 Acceptance Boundary

For Phase 5, success means an outside company can understand the architecture,
accuracy, resource cost, performance ceiling, interface, and limitations
within roughly 30 minutes. It does not mean the IP is ready for direct
production deployment.

The following are deferred to Phase 6 or later:

- ESP32 cross-device inference closure
- product-grade unknown/no-activity policy across environments
- 100 MHz timing closure
- production SDK, monitoring, and lifecycle tooling
- recorded board-level demo video (reference design and firmware exist in
  `firmware/qhar_pynq_z2/`; live capture requires a Vivado install with
  Zynq-7000 device support)
