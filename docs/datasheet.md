<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Q-HAR-Accel Evaluation Datasheet

Last updated: 2026-05-27 JST

## Product Scope

Q-HAR-Accel is a WiFi CSI HAR INT8 RTL/IP evaluation package. It provides a
reproducible path from PyTorch evaluation through INT8 golden vectors, Verilog
RTL simulation, AXI integration documentation, and FPGA PPA evidence.

It is not a universal WiFi sensing product, production SDK, certified medical
or security system, ASIC signoff package, or cross-device pretrained model.

## Active Model Target

| Item | Current scope |
| --- | --- |
| Model | HWTcnCSI |
| Input shape | `[90, 250]` CSI window |
| Quantization | INT8 post-training quantization reference flow |
| Benchmark claim | UT-HAR benchmark evidence only |
| Customer-domain claim | Requires paid pilot data collection and validation |

## Current INT8 Evidence

| Metric | Current RC1 value |
| --- | ---: |
| INT8 accuracy | 0.8820 |
| INT8 macro-F1 | 0.8519 |
| Float/INT8 agreement | 0.9820 |

These are benchmark results, not field-performance guarantees.

## RTL / Interface Scope

- Verilog RTL evaluation core
- AXI4-Lite register/control documentation
- AXI4-Stream data-format documentation
- Golden-vector comparison path
- Icarus simulation regression entry points

Production-ready packaged IP, IP-XACT metadata, encrypted netlists, and
customer-ready integration packages are separate commercial deliverables.

## FPGA PPA Evidence

| Config | Part | Frequency | Routed status | Routed WNS |
| --- | --- | ---: | --- | ---: |
| `stage4_cost_35t` | `xc7a35tcpg236-1` | 50 MHz | clean | +0.261 ns |
| `stage4_cost_s25` | `xc7s25csga225-1` | 50 MHz | clean | +0.106 ns |

100 MHz HWTcnCSI is an optimization track and is not a production commitment.

## Evaluation Commands

```powershell
python scripts/check_env.py
python scripts/run_qhar_pro_smoke.py
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_int8_eval.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_icarus_regression.ps1
```

Vivado reproduction requires a local Vivado installation and the target device
support package.

## License Boundary

See `LICENSE`, `LICENSE.md`, `LICENSE_BOUNDARY.md`, `LICENSE_MATRIX.md`, and
the applicable release manifest. MIT applies only where files are explicitly
marked. Commercial RTL/IP, customer-specific adapters, optimized weights,
private reports, production SDK/integration deliverables, and paid evaluation
artifacts are not covered by MIT unless explicitly stated.

## Non-Claims

Q-HAR-Accel does not currently claim:

- universal pretrained WiFi sensing
- operation across arbitrary routers, homes, and users without customer data
- medical, eldercare, safety, security, or emergency-response certification
- ASIC signoff readiness
- patent clearance, FTO, or 802.11bf certification
- production SDK or driver support in RC1
