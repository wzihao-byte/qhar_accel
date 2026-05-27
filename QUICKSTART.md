# Q-HAR-Accel Pro RC1 Quickstart

Q-HAR-Accel Pro RC1 is a self-service RTL/IP evaluation package for WiFi CSI
human activity recognition. It demonstrates a reproducible path from PyTorch
HWTcnCSI training and INT8 quantization to golden vectors, Icarus RTL
regression, AXI integration documentation, and 50 MHz FPGA PPA evidence.

It is not a production SDK, not a universal pretrained WiFi sensing product,
not a medical or security-certified system, and not a 100 MHz timing-closed
production IP release.

## What Is Included

- HWTcnCSI PyTorch model, UT-HAR/NTU-Fi evaluation configs, PTQ/QAT-aware flow.
- INT8 golden model and HWTcnCSI vector export under `tb/vectors/hw_tcn_csi/`.
- Verilog RTL core and AXI shell under `rtl/`.
- Icarus regression runner and AXI testbench coverage for the current shell.
- Vivado 50 MHz Artix-7 35T and Spartan-7 S25 COST-profile PPA evidence.
- PYNQ-Z2 and ESP32 reference material for evaluation and capture bring-up.
- Package scope, license boundary, known limitations, and FAQ documents.

## Fastest Path

From the repository root:

```powershell
python scripts/check_env.py
python scripts/run_qhar_pro_smoke.py
```

Then choose the layer you want to evaluate:

```powershell
.\scripts\run_int8_eval.ps1
.\scripts\run_icarus_regression.ps1
.\scripts\run_vivado_artix7_50mhz.ps1
.\scripts\run_vivado_spartan7_50mhz.ps1
python scripts/run_recorded_replay.py
```

Vivado and Icarus are optional for Python-only review. The Vivado wrappers
soft-skip when Vivado is not installed; the Icarus wrapper fails if `iverilog`
or `vvp` is missing because it cannot run the RTL regression without them.

## Windows Setup

Recommended baseline:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
python scripts/check_env.py
```

If PowerShell blocks scripts:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_int8_eval.ps1
```

See `docs/INSTALL_WINDOWS.md` for details.

## INT8 Evaluation

The default quick command reuses the existing checkpoint and PTQ artifacts:

```powershell
.\scripts\run_int8_eval.ps1
```

Expected outputs:

```text
[PASS] INT8 golden evaluation completed.
reports/quantization/ut_har_hw_tcn_csi_int8/int8_test_metrics.json
reports/quantization/ut_har_hw_tcn_csi_int8/fp32_vs_int8_summary.json
```

To regenerate training, evaluation, PTQ, and INT8 golden outputs:

```powershell
.\scripts\run_int8_eval.ps1 -FullPipeline
```

This is intentionally slower and requires the UT-HAR data path configured in
`configs/ut_har_hw_tcn_csi.yaml`.

## Golden Vectors

Refresh the current HWTcnCSI vector set:

```powershell
.\scripts\run_export_hw_tcn_vectors.ps1
```

The main manifest is:

```text
tb/vectors/hw_tcn_csi/manifest.json
```

Vector files are signed decimal text, one integer per line. See
`docs/GOLDEN_VECTOR_FORMAT.md`.

## Icarus Regression

```powershell
.\scripts\run_icarus_regression.ps1
```

The default is a fast smoke suite covering interface glue, quantization
primitives, residual arithmetic, and one HWTcnCSI block-level golden-vector
test. For the existing full regression, use:

```powershell
.\scripts\run_icarus_regression.ps1 -Full
```

Expected smoke summary:

```text
[Q-HAR-Accel] Running Icarus regression...
[OK] Compiled RTL smoke testbenches
[OK] Loaded golden vectors for HWTcnCSI block smoke
[OK] No FAIL markers found in smoke logs
[PASS] Icarus smoke regression completed
```

Detailed logs are written under `reports/rtl_compare/`.

## Vivado 50 MHz Builds

Artix-7 35T COST profile:

```powershell
.\scripts\run_vivado_artix7_50mhz.ps1
```

Spartan-7 S25 COST profile:

```powershell
.\scripts\run_vivado_spartan7_50mhz.ps1
```

The current committed evidence is summarized in
`reports/synthesis/ppa_matrix.md` and `docs/PPA_REPORT.md`. The trusted
baseline is 50 MHz COST profile. The 100 MHz PERF profile is retained as
optimization evidence and is not timing-clean in the current mainline RTL.

## Common Failures

- `torch` import fails: install dependencies with `pip install -r requirements.txt`.
- `checkpoint_best.pt` missing: run `.\scripts\run_int8_eval.ps1 -FullPipeline`
  or pass `-Checkpoint` and `-QuantDir`.
- `iverilog` missing: install Icarus Verilog and ensure `iverilog` and `vvp`
  are on `PATH`.
- Vivado missing: install Vivado with Artix-7/Spartan-7 device support or
  review the committed PPA reports instead.
- UT-HAR path missing: use existing artifacts for quick evaluation or place
  the dataset where the config expects it.

## Not Included

- Production SDK, DMA driver, lifecycle tooling, or customer BSP.
- 100 MHz timing closure for HWTcnCSI.
- Customer-domain data adaptation in the $599 self-service package.
- ESP32 live demo success guarantee at a customer site.
- Cross-device or cross-room generalization guarantee.
- FTO, patent, medical, safety, or security certification.
