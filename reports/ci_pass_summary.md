# Q-HAR-Accel RC1 Validation Summary

Generated on 2026-05-27 from local Windows/Vivado/Icarus runs.

## Commands Run

| Command | Result | Elapsed | Evidence |
| --- | --- | ---: | --- |
| `python scripts/check_env.py` | PASS | < 1 min | Tool and package checks passed. |
| `python scripts/run_qhar_pro_smoke.py` | PASS | < 1 min | Package structure, vectors, and PPA matrix checks passed. |
| `.\scripts\run_int8_eval.ps1` | PASS | 58 s | `int8_acc=0.8820`, `int8_macro_f1=0.8519`, agreement `0.9820`. |
| `.\scripts\run_icarus_regression.ps1` | PASS | 29 s | Fast smoke: AXI TID helper, INT8 arithmetic, residual, HWTcnCSI block1. |
| `.\scripts\run_icarus_regression.ps1 -Full` | PASS | 1498 s | Full `scripts/run_iverilog.ps1` suite completed. |
| `.\scripts\run_vivado_artix7_50mhz.ps1` | PASS | 420 s | Artix-7 35T COST 50 MHz synth+implementation+PPA aggregation. |
| `.\scripts\run_vivado_spartan7_50mhz.ps1` | PASS | 364 s | Spartan-7 S25 COST 50 MHz synth+implementation+PPA aggregation. |
| `python scripts/run_recorded_replay.py --output reports\demo\recorded_replay_rc1_smoke.gif` | PASS | 84 s | Replay GIF generated; window agreement `44/56`. |

## Full Icarus Notes

The full Icarus suite is intentionally much heavier than the default smoke
path. The longest sections are the full-size HWTcnCSI sequenced-core and AXI
top simulations:

| Testbench | Result | Detail |
| --- | --- | --- |
| `tb_hw_tcn_csi_top_mc_seq` | PASS | 4 samples, `5789477` cycles per sample. |
| `tb_hw_tcn_csi_top_axi` | PASS | 1 AXI-loaded sample, `5789477` cycles. |
| `tb_qhar_tiny_int8_top_mc_golden` | PASS | 200 frozen golden samples. |

Primary full-run log:

```text
reports/rtl_compare/icarus_regression_20260527_193358.log
```

## Vivado 50 MHz PPA

The local Vivado 2025.2 rerun preserved the committed 50 MHz COST-profile
baseline:

| Run | Part | Clock | LUT | FF | DSP | BRAM | Routed WNS | Routed clean |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `stage4_cost_35t` | `xc7a35tcpg236-1` | 50 MHz | 8003 | 2203 | 84 | 30 | +0.261 ns | yes |
| `stage4_cost_s25` | `xc7s25csga225-1` | 50 MHz | 7942 | 2232 | 74 | 30 | +0.106 ns | yes |

The 100 MHz PERF rows remain not timing-clean and were not part of the RC1
50 MHz reproduction run.

## Boundary

These results validate the RC1 evaluation package path. They do not make the
package production-ready, do not add a production SDK/driver, do not close
100 MHz timing, and do not prove customer-domain or cross-device deployment
performance.
