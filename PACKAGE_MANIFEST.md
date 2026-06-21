# Q-HAR-Accel Pro RC1 Package Manifest

This manifest describes the repository as a $599 Pro RTL Evaluation Package
release candidate. Paths are the current repository paths; no separate
`pytorch/`, `sim/`, or `vivado/` tree is required to evaluate RC1.

| Path | Purpose | RC1 status | Notes |
| --- | --- | --- | --- |
| `README.md` | Main project narrative and evidence summary | Included | Long-form technical overview. |
| `QUICKSTART.md` | Self-service entry point | Included | Start here for commands. |
| `LICENSE`, `LICENSE.md`, `LICENSE_BOUNDARY.md` | Split licensing overview and authoritative boundary | Included | MIT applies only where explicitly marked; commercial/private materials remain outside MIT. |
| `licenses/` | MIT text and commercial evaluation placeholder | Included | Legal review required before customer use. |
| `configs/` | Dataset, model, QAT, unknown/no-activity, synthesis configs | Included | Customer configs require separate adaptation. |
| `python/` | Training, evaluation, PTQ, QAT-aware training, golden model, export tools | Included | The active package uses HWTcnCSI. |
| `rtl/` | Verilog RTL core, AXI shell, stream bridges, arithmetic primitives | Included | Evaluation RTL, not production signoff IP. |
| `tb/` | Verilog testbenches and golden vectors | Included | `tb/vectors/hw_tcn_csi/` is the active vector set. |
| `tests/golden/` | Frozen TinyCSIConvNet baseline vectors | Included | Historical/performance baseline. |
| `scripts/` | PowerShell/Python/Tcl runners | Included | RC1 wrappers are `check_env`, `run_qhar_pro_smoke`, `run_int8_eval`, `run_icarus_regression`, and Vivado wrappers. |
| `reports/comparison/` | Accuracy and cross-dataset comparison summaries | Included | Benchmark evidence only. |
| `reports/quantization/` | INT8 metric outputs and predictions | Included when artifacts are present | Some generated files may be local-only. |
| `reports/synthesis/` | PPA matrix and synthesis summaries | Included | 50 MHz COST profile is the current trusted baseline. |
| `reports/ppa_matrix/` | Vivado run artifacts for stage4 matrix | Included | DCPs and heavy logs may be untracked by policy. |
| `firmware/qhar_pynq_z2/` | PYNQ-Z2 Cortex-A9 reference firmware | Reference | Not a production SDK. |
| `firmware/esp32_csi_raw/` | ESP32 raw CSI capture firmware | Reference | Live capture is environment-sensitive. |
| `docs/` | Integration, reproduction, limitation, and commercial boundary docs | Included | RC1 adds customer-facing entry docs. |
| `docs/pitch/`, `reports/pitch/` | Pitch materials | Included if present | Marketing support, not technical acceptance criteria. |
| `demo_data/` | Placeholder for permitted recorded replay samples | Empty/reference | Do not commit customer data without permission. |
| `sim/expected_logs/` | Human-readable expected log snippets | Included | Actual regression logs remain under `reports/rtl_compare/`. |
| `vivado/` | RC1 Vivado convenience wrappers and report placeholder | Included | Canonical flow remains `scripts/run_ppa_matrix.ps1`. |

## Excluded From RC1

- Production SDK, customer BSP, production driver, DMA ownership layer.
- ASIC signoff collateral: STA, DFT, scan, physical implementation, formal signoff.
- Production license, resale rights, sublicensing rights, or redistribution rights.
- Customer dataset collection, retraining, false-positive budget, or platform integration.
- FTO, patent clearance, 802.11bf certification, medical certification, or security certification.

## License Boundary

RC1 uses the repository split licensing model. A file is not MIT-licensed
merely because it is included in this package. Use the file-level SPDX
identifier, directory license notice, `LICENSE_BOUNDARY.md`, this manifest, or
a signed agreement to determine the applicable terms.
