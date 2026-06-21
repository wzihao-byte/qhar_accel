<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Q-HAR-Accel Evaluation v0.1 Reproduction Commands

Run from the repository root on Windows PowerShell unless otherwise noted.

## Environment

```powershell
python scripts/check_env.py
```

## Smoke

```powershell
python scripts/run_qhar_pro_smoke.py
```

## INT8 Evaluation

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_int8_eval.ps1
```

## RTL Regression

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_icarus_regression.ps1
```

Full regression:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_icarus_regression.ps1 -Full
```

## 50 MHz FPGA PPA Reproduction

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vivado_artix7_50mhz.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vivado_spartan7_50mhz.ps1
```

## Recorded Replay

```powershell
python scripts/run_recorded_replay.py --output reports/demo/recorded_replay_rc1_smoke.gif
```

These commands support evaluation claims only. They do not establish production
readiness, 100 MHz production timing closure, medical/security certification,
or customer-domain generalization.
