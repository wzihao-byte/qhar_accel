# Stage 7 DV Gate Check

## Flow Additions

- `scripts/lint.tcl` opens an existing synth checkpoint (or runs `synth_design`
  from RTL when absent) and writes `report_methodology` + `report_drc` into
  `reports/lint/`.
- `scripts/cdc.tcl` uses the same checkpoint path and writes `report_cdc` +
  `report_clock_interaction` into `reports/cdc/`.
- `scripts/run_lint.ps1` prefers Verilator `--lint-only` and falls back to
  Vivado lint.tcl. Soft-skips with exit 0 when neither tool is available;
  pass `-StrictMissingTool` to convert that into a hard failure.
- `scripts/run_cdc.ps1` wraps cdc.tcl with the same Vivado discovery and
  soft-skip semantics as `run_vivado_synth.ps1`.
- `scripts/run_ci.ps1` chains `run_iverilog.ps1` -> `run_lint.ps1` ->
  `run_cdc.ps1`. By default it runs every stage and exits with the first
  non-zero stage exit code (so failures are visible end-to-end); pass
  `-FailFast` to stop at the first failure.
- `run_iverilog.ps1` already throws on any `FAIL` line in a simulation log
  under `$ErrorActionPreference = "Stop"`. A simulated `throw` from a child
  PowerShell process returned `$LASTEXITCODE=1`, confirming the throw maps
  to non-zero exit semantics that `run_ci.ps1` can pick up.

## Lint Gate Evidence

Vivado fallback was used (no Verilator on this host). The pass opened the
existing checkpoint `reports/synthesis/hw_tcn_csi_top_mc_seq_synth.dcp` and
wrote 451 methodology checks, all severity `Warning`:

| Rule       | Severity | Description                                | Checks |
| ---------- | -------- | ------------------------------------------ | -----: |
| SYNTH-6    | Warning  | Timing of a RAM block might be sub-optimal |     31 |
| SYNTH-10   | Warning  | Wide multiplier                            |     48 |
| TIMING-16  | Warning  | Large setup violation                      |    255 |
| TIMING-18  | Warning  | Missing input or output delay              |    117 |

No `ERROR: [` lines were emitted; the wrapper script reported `Vivado
methodology+DRC PASS` and exited 0. `lint_drc.rpt` (99 KB) carries the
companion DRC results.

## CDC Gate Evidence

`report_cdc` on the same checkpoint returned no inter-clock paths, which is
expected for this single-domain design. Vivado emits an informational note
that `report_cdc` only analyzes paths between defined source/destination
clocks. `report_clock_interaction` summarises the single domain:

| From Clock | To Clock | Clock Edges  | WNS (ns) | TNS (ns) | Failing Endpts | Total Endpts | Classification |
| ---------- | -------- | ------------ | -------: | -------: | -------------: | -----------: | -------------- |
| clk        | clk      | rise -> rise |   -10.97 |  -1653.06|            255 |         6791 | Clean          |

The "Clean" classification confirms the path is a single timed clock domain.
The negative WNS values are timing violations against the 10 ns checkpoint
constraint, not CDC issues; they are tracked by the timing flow, not by this
gate.

## Tool Availability Note

This host has Vivado 2025.2 (D:\2025.2\Vivado\bin\vivado.bat) but no
Verilator. The Verilator-preferred path in `run_lint.ps1` was therefore
exercised through its `Get-Command` miss only. Installing Verilator on a
CI host will activate the faster path automatically with no script changes.

## Tcl Lesson Recorded

Initial drafts used `puts "[lint] ..."` and `puts "[cdc] ..."` as log
prefixes. Tcl interpreted the brackets as command substitution, which
silently succeeded inside Vivado for `[lint]` (a real Vivado command exists)
and hard-failed inside `[cdc]` (no such command). Both scripts now use
`puts "\[lint\] ..."` / `puts "\[cdc\] ..."` to keep the literal prefix.
