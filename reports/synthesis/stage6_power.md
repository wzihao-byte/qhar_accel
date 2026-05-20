# Stage 6 Vivado Power Flow Check

## Flow Updates

- `scripts/run_vivado_synth.tcl` writes `reports/synthesis/power.rpt`.
- `scripts/run_vivado_impl.tcl` writes `reports/implementation/power_routed.rpt`.
- `scripts/run_ppa_matrix.ps1` archives synth/routed power reports into each matrix run directory.
- `python.parse_vivado_power` extracts total, dynamic, static, I/O, and clock power in mW.
- `python.aggregate_ppa_matrix` adds synth/routed power columns to `reports/synthesis/ppa_matrix.*`.

## Parser Smoke

The parser was checked against real Vivado `report_power` output generated from
existing Stage 4 checkpoints.

| run | report | total_mw | dynamic_mw | static_mw | io_mw | clock_mw |
| --- | --- | --- | --- | --- | --- | --- |
| stage4_cost_35t | power.rpt | 198.0 | 126.0 | 72.0 | 1.0 | 9.0 |
| stage4_cost_35t | power_routed.rpt | 192.0 | 120.0 | 72.0 | 1.0 | 6.0 |
| stage4_cost_s25 | power.rpt | 187.0 | 125.0 | 62.0 | 1.0 | 8.0 |

## Matrix Status (complete)

`reports/synthesis/ppa_matrix.{md,csv}` is now populated for all four runs
({COST, PERF} x {35T, S25}) with both synth and routed power columns.
Two runs are routed-clean (both COST profiles at 20 ns); the PERF runs at
10 ns do not meet timing (-8.x WNS) and so their routed power figures
reflect an unfeasible operating point retained for portfolio context
rather than as a production target.

| tag | profile | LUT | routed_WNS (ns) | routed_dyn (mW) | routed_static (mW) | routed_clean |
| --- | --- | ---: | ---: | ---: | ---: | :---: |
| stage4_cost_35t | COST | 8003 | 0.261 | 120 | 72 | yes |
| stage4_cost_s25 | COST | 7942 | 0.106 | 122 | 62 | yes |
| stage4_perf_35t | PERF | 8286 | -8.817 | 246 | 72 | no |
| stage4_perf_s25 | PERF | 8263 | -8.632 | 248 | 62 | no |

The earlier Vivado batch instability that prevented a full matrix at
initial Stage 6 landing has been resolved: this run completed all four
synth + impl + power passes sequentially without a stall.

All per-run dynamic / static / IO / clock numbers are in
`reports/synthesis/ppa_matrix.{md,csv}` (synth_* and routed_* columns).
Raw Vivado `power.rpt` and `power_routed.rpt` are archived under each
`reports/ppa_matrix/stage4_*/` directory if cross-referencing the totals
or signal-class breakdown is needed.

## Observations

- COST profile (20 ns clock): both parts routed-clean. Routed dynamic
  power lands in the 120-122 mW band; static 62 mW (S25) vs 72 mW (35T).
- PERF profile (10 ns clock): not feasible on either part (WNS ~ -8.x ns).
  Dynamic power roughly doubles vs COST (246-248 mW routed) and clock
  power roughly doubles as well, which matches the doubled clock rate.
- Across both profiles, S25 saves ~10 mW static vs 35T at near-equal
  dynamic power; the trade-off is the marginally tighter routed WNS on
  COST (0.106 ns vs 0.261 ns).
