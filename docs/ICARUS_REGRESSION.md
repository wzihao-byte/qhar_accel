# Icarus Regression

The customer-facing RTL regression entry point is:

```powershell
.\scripts\run_icarus_regression.ps1
```

The default command runs a fast smoke suite. The existing full runner remains
available with:

```powershell
.\scripts\run_icarus_regression.ps1 -Full
```

`-Full` wraps:

```text
scripts/run_iverilog.ps1
```

## Default Smoke Suite

The default smoke suite:

1. Checks that `iverilog` and `vvp` are available.
2. Compiles/runs `tb_qhar_axis_tid_injector`.
3. Compiles/runs `tb_sat_int8`.
4. Compiles/runs `tb_requantize`.
5. Compiles/runs `tb_residual_add_requant_int8`.
6. Compiles/runs one HWTcnCSI block-level golden-vector test.
7. Fails if any command exits non-zero or any stage log contains hard `FAIL`.

Expected high-level output:

```text
[Q-HAR-Accel] Running Icarus regression...
[OK] Compiled RTL smoke testbenches
[OK] Loaded golden vectors for HWTcnCSI block smoke
[OK] No FAIL markers found in smoke logs
[PASS] Icarus smoke regression completed
```

## Full Suite

The full suite:

1. Creates/uses `reports/rtl_compare/` and `reports/rtl_compare/iverilog/`.
2. Regenerates tiny reference vectors used by legacy RTL benches.
3. Runs the baseline golden check.
4. Compiles and runs arithmetic, block, HWTcnCSI top, AXI shell, packed4, GAP,
   TinyCSIConvNet, and golden-vector testbenches.
5. Saves logs under `reports/rtl_compare/`.
6. Fails if the process exits non-zero or any log contains a hard `FAIL`.

The full suite can take substantially longer than the smoke suite because the
sequenced HWTcnCSI core simulation runs full-size exported samples.

The latest local RC1 full run completed successfully in 1498 seconds. See
`reports/ci_pass_summary.md`.

## Important Logs

| Log | Meaning |
| --- | --- |
| `reports/rtl_compare/tb_hw_tcn_csi_top_mc_seq_sim.log` | Sequenced HWTcnCSI core vector test. |
| `reports/rtl_compare/tb_hw_tcn_csi_top_axi_sim.log` | AXI shell integration test. |
| `reports/rtl_compare/tb_qhar_tiny_int8_top_mc_golden_sim.log` | Frozen TinyCSIConvNet golden corpus test. |
| `reports/rtl_compare/icarus_regression_<timestamp>.log` | Wrapper-level combined log. |

The regression is bit-exact for the compared boundaries. It is not a formal
coverage claim and does not replace customer protocol stress testing.
