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

## Matrix Status

`reports/synthesis/ppa_matrix.md` now includes power columns. The available
reports populate the 35T COST routed row and the S25 COST synth row. The
remaining rows are marked with missing power report status until Vivado can
regenerate the full matrix with the Stage 6 flow.

Vivado batch was unstable during this run: a full `run_ppa_matrix.ps1` restart
stalled in the first synthesis, and a later checkpoint-only power run stalled
while opening the S25 routed checkpoint. The generated 35T COST power reports
are valid and parser-covered; no DCP/log artifacts are part of this checkpoint.
