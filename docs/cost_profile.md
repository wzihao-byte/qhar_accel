# Cost-Down Profile (`cost_profile_pkg.vh`)

This document covers the compile-time selection mechanism that lets the
qhar_accel RTL switch between performance and cost-down operating points
without forking the source tree.

## Profiles

| Profile | Macro | PAR_MAC | Conv1 pack | Fmax target | Latency budget | Intended target |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| PERF (default) | `QHAR_PROFILE_PERF` | 4 | 4 | 100 MHz | 10 ms | Artix-7 35T baseline |
| COST | `QHAR_PROFILE_COST` | 2 | 2 | 80 MHz | 40 ms | Spartan-7 25 cost-down |
| COST_MIN | `QHAR_PROFILE_COST_MIN` | 1 | 1 | 60 MHz | 100 ms | Reserved for future low-end fits |

If no profile macro is set, `cost_profile_pkg.vh` falls back to `PERF`. All
existing regressions therefore remain bit-exact when nothing on the build
command line changes.

## Macros emitted by the package

After `cost_profile_pkg.vh` resolves a profile, downstream RTL can read:

```verilog
`QHAR_PROFILE_NAME       // string,  e.g. "COST"
`QHAR_PROFILE_ID         // integer, 0=PERF, 1=COST, 2=COST_MIN
`QHAR_DEFAULT_PAR_MAC    // integer, 1, 2, or 4
`QHAR_DEFAULT_CONV1_PACK // integer, currently coupled with PAR_MAC
`QHAR_DEFAULT_CONV1_ACC_WIDTH // integer, profile default Conv1 accumulator width
`QHAR_DEFAULT_CONV2_ACC_WIDTH // integer, profile default Conv2 accumulator width
`QHAR_DEFAULT_FC_ACC_WIDTH    // integer, profile default FC accumulator width
`QHAR_DEFAULT_GAP_ACC_WIDTH   // integer, profile default GAP sum/divider width
`QHAR_DEFAULT_FMAX_MHZ   // integer, target Fmax in MHz
`QHAR_LATENCY_BUDGET_NS  // integer, latency budget in nanoseconds
```

## Selecting a profile

### Icarus Verilog

```powershell
iverilog -g2012 -I rtl `
    +define+QHAR_PROFILE_COST `
    -o build\tb.vvp `
    tb\verilog\tb_cost_profile_pkg.v
vvp build\tb.vvp
```

### Vivado

```tcl
set_property verilog_define [list QHAR_PROFILE_COST=1] [current_fileset]
```

For cost-down P&R experiments, generate two project variants from the same
sources by toggling this property between runs.

## Smoke test

`scripts\run_cost_profile_check.ps1` compiles and runs
`tb\verilog\tb_cost_profile_pkg.v` four times (no define, `PERF`, `COST`,
`COST_MIN`) and asserts the expected `PROFILE_NAME` and `PAR_MAC` values
for each. The script fails hard on any mismatch so it can be wired into the
existing `run_iverilog.ps1`-style CI when convenient.

## Scope and non-goals for B1

B1 only introduces the package, the smoke test, and this documentation. No
existing RTL module is rewritten yet:

- `qhar_tiny_int8_top_mc.v` keeps its current `parameter PAR_MAC = 4` default.
- `conv1d_engine_mc_pack4_lb` and `mac4_int8` are unchanged.

Wiring the top-level parameter defaults onto `` `QHAR_DEFAULT_PAR_MAC `` and
the actual PAR_MAC=4 -> 2 serialization (B2) are deferred to follow-up
commits, where the bit-exact regression suite will be re-run for each profile.
This keeps B1 risk-free while giving B2/B3/B4 a stable handle to point at.

## B2 integration status

The B2 branch consumes the B1 macros in the multi-cycle top path:

- `qhar_tiny_int8_top_mc`, `qhar_tiny_int8_top_mc_synth`, and
  `qhar_tiny_int8_top_mc_impl` now default `PAR_MAC` to
  `` `QHAR_DEFAULT_PAR_MAC ``.
- `mac4_int8` keeps its historical name but supports a parameterized lane
  count.
- `bram_sp_pack4_i8` keeps scalar cfg-loading addresses stable while packing
  `PACK_LANES` INT8 values per compute read.
- `scripts\run_iverilog.ps1` runs both the default PERF top regression and a
  `QHAR_PROFILE_COST` regression, so the same golden vectors check
  `PAR_MAC=4` and `PAR_MAC=2`.

The actual architecture remains the same line/window-buffer Conv1 schedule.
B2 serializes the packed Conv1 inner loop by reducing the lane count; it does
not yet change accumulator width, ping-pong activation buffering, or weight
streaming.

## B3 integration status

The B3 branch adds profile-driven accumulator widths without changing external
configuration or logit widths:

| Profile | Conv1 acc | Conv2 acc | FC acc | GAP acc |
| --- | ---: | ---: | ---: | ---: |
| PERF | 32 | 32 | 32 | 32 |
| COST | 25 | 22 | 22 | 18 |
| COST_MIN | 25 | 22 | 22 | 18 |

The narrowed widths are used inside the Conv1 packed-lane engine, Conv2 scalar
engine, FC engine, bias memories, and GAP sum/divider path. Values are sign
extended back to the existing 32-bit requantization and output boundaries, so
the current golden-vector testbench format remains unchanged. The MAC, scalar
Conv, and FC accumulators now use saturating addition at their configured
widths to avoid silent wraparound when a cost profile is undersized.

## B4 integration status

The B4 branch replaces the separate input activation BRAM and Conv1 ReLU BRAM
with `act_buf_pingpong`, a two-bank activation buffer sized to the maximum
participating layer activation depth:

- Bank0 is seeded through the existing cfg input path before inference.
- Conv1 reads bank0 and writes requantized/ReLU activations into bank1.
- Conv2 reads bank1, and its post-ReLU output remains evicted into streaming
  GAP sums instead of materializing another full activation map.

For the current two-convolution top, Conv2 activation eviction was already
present before B4; this change makes the remaining input/Conv1 activation
ownership explicit and gives later layers a single ping-pong abstraction
instead of ad hoc per-layer activation memories.

## Relationship to the cost-down plan

This file is the first concrete deliverable of Track B / B1 in
`cost_down_rtl_profile_plan.md`. The downstream B2-B6 steps each consume one
or more of the macros above:

| Plan step | Macros consumed |
| --- | --- |
| B2 PAR_MAC 4 -> 2 serialization | `QHAR_DEFAULT_PAR_MAC`, `QHAR_DEFAULT_CONV1_PACK` |
| B3 Per-layer accumulator bitwidth | (separate per-layer table file, not in this package) |
| B4 Activation buffer ping-pong | none directly |
| B5 Weight streaming | none directly |
| B6 LUTRAM/SRL right-sizing | `QHAR_PROFILE_ID` may gate vendor-specific attributes |
