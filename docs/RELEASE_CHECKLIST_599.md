# 599 Pro RC1 Release Checklist

| Item | Status | Evidence |
| --- | --- | --- |
| README points to RC1 self-service path | Done | `README.md`, `QUICKSTART.md` |
| Quickstart exists | Done | `QUICKSTART.md` |
| Package manifest exists | Done | `PACKAGE_MANIFEST.md` |
| Known limitations documented | Done | `KNOWN_LIMITATIONS.md`, `docs/risk_and_limitations.md` |
| License matrix exists | Done | `LICENSE_MATRIX.md` |
| Draft commercial evaluation license exists | Done | `COMMERCIAL_EVALUATION_LICENSE.md` |
| Notice file exists | Done | `NOTICE.md` |
| Windows install instructions exist | Done | `docs/INSTALL_WINDOWS.md` |
| Environment checker exists | Done | `scripts/check_env.py` |
| Smoke test exists | Done | `scripts/run_qhar_pro_smoke.py` |
| INT8 reproduction doc exists | Done | `docs/REPRODUCE_INT8.md` |
| INT8 wrapper exists | Done | `scripts/run_int8_eval.ps1` |
| Golden vector format documented | Done | `docs/GOLDEN_VECTOR_FORMAT.md` |
| Icarus regression documented | Done | `docs/ICARUS_REGRESSION.md` |
| Icarus wrapper exists | Done | `scripts/run_icarus_regression.ps1` defaults to smoke; `-Full` calls existing full suite. |
| RTL interface documented | Done | `docs/RTL_INTERFACE.md` |
| AXI register map documented | Done | `docs/AXI_REGISTER_MAP.md` |
| AXIS format documented | Done | `docs/AXIS_DATA_FORMAT.md` |
| RTL coverage matrix exists | Done | `docs/RTL_VERIFICATION_COVERAGE.md` |
| Vivado reproduction doc exists | Done | `docs/VIVADO_REPRODUCE.md` |
| PPA report doc exists | Done | `docs/PPA_REPORT.md` |
| Vivado 50 MHz wrappers exist | Done | `scripts/run_vivado_artix7_50mhz.ps1`, `scripts/run_vivado_spartan7_50mhz.ps1` |
| PYNQ reference boundary documented | Done | `docs/PYNQ_REFERENCE.md` |
| ESP32 reference boundary documented | Done | `docs/ESP32_CAPTURE_REFERENCE.md` |
| Recorded replay fallback documented | Done | `docs/RECORDED_REPLAY_DEMO.md` |
| Recorded replay wrapper exists | Done | `scripts/run_recorded_replay.py` |
| FAQ exists | Done | `docs/FAQ.md` |
| Local RC1 validation summary exists | Done | `reports/ci_pass_summary.md` |
| Full Icarus run completed locally | Done | `.\scripts\run_icarus_regression.ps1 -Full`, 1498 s PASS |
| Artix-7 50 MHz rerun completed locally | Done | `.\scripts\run_vivado_artix7_50mhz.ps1`, 420 s PASS |
| Spartan-7 50 MHz rerun completed locally | Done | `.\scripts\run_vivado_spartan7_50mhz.ps1`, 364 s PASS |

## Manual Confirmation Still Required

- Confirm legal language before commercial use.
- Confirm any historical MIT/open-source release boundary.
- Re-run Vivado on the exact sales machine if fresh PPA evidence is needed.
- Re-run Icarus on the recipient environment if toolchain reproducibility is part of acceptance.
- Confirm no private customer data is present before distribution.
