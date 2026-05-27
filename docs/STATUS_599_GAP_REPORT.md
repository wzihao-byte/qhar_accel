# 599 Pro RC1 Gap Report

| Module | Current file / directory | Status | Blocks $599 RC1? | Needed after RC1 |
| --- | --- | --- | --- | --- |
| PyTorch / INT8 entry | `python/`, `scripts/run_int8_eval.ps1`, `docs/REPRODUCE_INT8.md` | Present | No | Customer-domain adapters and paid pilot retraining flow. |
| Golden vectors | `tb/vectors/hw_tcn_csi/`, `docs/GOLDEN_VECTOR_FORMAT.md` | Present | No | More customer-domain samples and mismatch debug guide. |
| RTL core | `rtl/hw_tcn_csi_top_mc_seq.v` | Present | No | Production packaging and additional timing optimization. |
| AXI wrapper | `rtl/hw_tcn_csi_top_axi.v`, `docs/RTL_INTERFACE.md`, `docs/AXI_REGISTER_MAP.md`, `docs/AXIS_DATA_FORMAT.md` | Present | No | IP-XACT packaged IP and example block design export for customers. |
| Icarus regression | `scripts/run_iverilog.ps1`, `scripts/run_icarus_regression.ps1`, `docs/ICARUS_REGRESSION.md` | Present | No | Randomized AXI protocol stress and coverage reporting. |
| Vivado TCL / reports | `scripts/run_ppa_matrix.ps1`, `scripts/run_vivado_synth.tcl`, `reports/synthesis/ppa_matrix.md` | Present | No | Fresh customer-machine reproduction and report signing. |
| PPA interpretation | `docs/PPA_REPORT.md`, `docs/VIVADO_REPRODUCE.md` | Present | No | Power methodology and board-measured power if required. |
| PYNQ reference | `firmware/qhar_pynq_z2/`, `docs/PYNQ_REFERENCE.md` | Reference | No | Production driver and DMA API are separate work. |
| ESP32 capture | `firmware/esp32_csi_raw/`, `docs/ESP32_CAPTURE_REFERENCE.md` | Reference | No | Robust live demo and customer data SOP. |
| Recorded replay | `python/demo/replay_demo.py`, `scripts/run_recorded_replay.py`, `docs/RECORDED_REPLAY_DEMO.md` | Present | No | Real permitted recorded demo corpus. |
| Docs / reports | `README.md`, `QUICKSTART.md`, `PACKAGE_MANIFEST.md`, `docs/` | Present | No | NDA deck, pricing page, and outreach material. |
| License / notice / third-party | `LICENSE`, `LICENSE_MATRIX.md`, `NOTICE.md`, `COMMERCIAL_EVALUATION_LICENSE.md` | Draft boundary present | No for RC1; legal review required before selling | Qualified legal review and final sales terms. |
| 100 MHz HWTcnCSI | `reports/synthesis/ppa_matrix.md` | Not timing-clean | No, because excluded from RC1 | Timing closure project or highest-stable-Fmax report. |
| Production SDK / DMA driver | `firmware/qhar_pynq_z2/` reference only | Not included | No, because excluded from RC1 | Paid pilot/custom integration work. |
| Cross-device generalization | `docs/risk_and_limitations.md`, `KNOWN_LIMITATIONS.md` | Not guaranteed | No, because explicitly excluded | Customer-domain data and false-positive budget flow. |

RC1 is safe to evaluate only as a self-service RTL/IP evidence package. It
should not be sold as a production SDK, certified sensing product, 100 MHz IP,
or cross-device pretrained model.
