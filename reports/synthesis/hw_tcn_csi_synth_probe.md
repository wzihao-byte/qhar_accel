# HWTcnCSI Full-Top Synthesis Probe

Date: 2026-05-07

## Command

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_vivado_synth.ps1 `
  -Top hw_tcn_csi_top_mc_synth_smoke `
  -Part xc7s25csga225-1 `
  -ClockPeriodNs 20.0 `
  -Profile COST
```

## Result

Vivado reached synthesis optimization for the small-parameter smoke wrapper,
but the run was stopped after the command timeout while translating the
synthesized netlist.

Useful log facts:

| Item | Value |
| --- | ---: |
| Top | `hw_tcn_csi_top_mc_synth_smoke` |
| Part | `xc7s25csga225-1` |
| Synthesis errors | 0 |
| Critical warnings | 0 |
| Warnings | 549 |
| Estimated cell count | 1,049,624 |
| DSP48E1 | 80 |
| FDRE | 10,435 |
| CARRY4 | 142,781 |
| LUT6 | 379,465 |
| Peak memory | 3713 MB |
| Runtime before timeout | about 15 minutes |

## Interpretation

The functional `hw_tcn_csi_top_mc` is useful for end-to-end bit-exact
verification, but its task/loop based one-cycle layer execution is not a
practical synthesis architecture. Vivado expands the loops into a very large
parallel datapath even for the small smoke shape.

Do not use this result as commercial PPA. The next implementation cut must
replace the functional top internals with a sequenced BRAM-engine controller
that reuses:

- `conv1d_engine_mc` or packed Conv1D for the stem
- `depthwise_conv1d_engine_mc`
- `pointwise_conv1d_engine_mc`
- shared rounded requantization
- `residual_add_requant_int8`
- sequential GAP accumulation
- `fc_engine_bram`
