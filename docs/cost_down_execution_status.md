# Cost-Down Execution Status

This page tracks the concrete execution path for lowering platform and chip
cost while keeping the current INT8 behavior stable.

## Frozen Targets

| Item | Target |
| --- | --- |
| Primary cost-down part | `xc7s25csga225-1` |
| Baseline comparison part | `xc7a35tcpg236-1` |
| PERF profile | `PAR_MAC=4`, 10 ns clock target, current behavior baseline |
| COST profile | `PAR_MAC=2`, 12.5 ns clock target, <= 40 ms latency budget |
| Functional rule | Golden-vector bit-exact unless explicitly waived |
| Resource target | LUT <= 3500, FF <= 4000, DSP 8-10, BRAM <= 6 tile |

## Execution Order

| Step | Status | Output |
| --- | --- | --- |
| B0-B4 baseline | done | `docs/baseline_freeze_v_perf.md`, `docs/cost_profile.md` |
| Resource burn-down tooling | done | `scripts/run_vivado_burndown.ps1`, `reports/util_history.csv` |
| B4 activation bank right-size | done | Keep input bank at `INPUT_DEPTH`, Conv1-ReLU bank at `CONV1_RELU_DEPTH` |
| B5 weight streaming | first cut done | COST Conv1 now uses an external valid-ready scalar weight stream plus one-output-channel packed cache |
| B6 LUTRAM/SRL right-sizing | first cut done | Conv2 weight RAMB18 moved to LUTRAM; remaining BRAM is activation storage |
| B7 external input activation | first cut done | COST/COST_MIN read Conv1 input activations from an external synchronous read port instead of resident bank0 BRAM |
| IP wrapper | after B resource data | bare valid-ready first, AXI wrapper second |

## Burn-down Command

Run synthesis-only matrix data first:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vivado_burndown.ps1 -Stage B4-current
```

Run routed implementation after synthesis data is stable:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vivado_burndown.ps1 -Stage B4-current -RunImplementation
```

The generated history lives in `reports/util_history.csv` and
`reports/util_history.md`.

## Current B4-RightSize Synthesis

Latest synthesis-only matrix after the activation-bank right-size fix:

| Profile | Part | LUT | FF | DSP | BRAM | WNS | Fmax estimate |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PERF | `xc7a35tcpg236-1` | 4339 | 6461 | 15 | 25.5 | -7.425 ns | 57.389 MHz |
| PERF | `xc7s25csga225-1` | 4340 | 6461 | 15 | 25.5 | -7.592 ns | 56.844 MHz |
| COST | `xc7a35tcpg236-1` | 3822 | 5869 | 13 | 17.5 | -2.401 ns | 67.110 MHz |
| COST | `xc7s25csga225-1` | 3823 | 5869 | 13 | 17.5 | -2.399 ns | 67.119 MHz |

Interpretation:

- COST improves LUT/FF/DSP versus PERF, but it is still above the frozen
  resource targets.
- BRAM is the largest miss: 17.5 tile versus the <= 6 tile target.
- Timing is still dominated by the Conv1 window/MAC/accumulate path, with COST
  around 67 MHz versus the 80 MHz target.
- Routed implementation should wait until B5/B6 reduce BRAM and the Conv1
  pipeline cut is decided.

## B5 Entry Decision

The `B5-prep` hierarchical synthesis row for `COST/xc7s25csga225-1` identifies
the first target:

| Instance | Resource hit | Decision |
| --- | ---: | --- |
| `u_conv1_w_bram` | 16 RAMB18 | Replace full resident Conv1 packed-weight memory with a per-output-channel cache/streaming loader |
| `u_conv1_engine` | 2010 LUT / 4079 FF / 5 DSP | Add a pipeline cut after the B5 memory cut, not before |
| `u_requant_pipe` | 4 DSP | Later DSP trim candidate; do not mix with B5 |
| `u_fc_w_bram` | 48 LUTRAM | Not a BRAM blocker |

Start B5 with a narrow implementation:

- Keep PERF behavior resident by default.
- For COST, cache one Conv1 output-channel worth of packed weights at a time.
- Feed that cache from an abstract valid-ready layer loader before each Conv1
  output-channel run.
- Leave Conv2 and FC weights resident for the first B5 cut; they are not the
  primary BRAM miss.
- Preserve existing cfg-loading behavior for PERF.
- Gate the change with PERF and COST golden regressions before running Vivado.

## Current B5 Conv1-Stream Synthesis

First B5 synthesis-only result after replacing the full resident Conv1 packed
weight BRAM with a streamed per-output-channel cache:

| Profile | Part | LUT | FF | DSP | BRAM | WNS | Fmax estimate |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| COST | `xc7s25csga225-1` | 4034 | 6010 | 12 | 9.5 | -2.399 ns | 67.119 MHz |

Interpretation:

- `u_conv1_w_bram` is gone from the COST hierarchy.
- Replacement cache is `g_conv1_w_cache.u_conv1_w_stream_cache`, at 216 LUT /
  110 FF / 88 LUTRAM / 0 BRAM.
- BRAM improves by 8.0 tiles versus `B5-prep` (17.5 -> 9.5), so the Conv1
  packed-weight BRAM issue is cut down.
- LUT/FF/timing are still above target. The next BRAM cut should inspect the
  remaining RAMB36/RAMB18 users before touching Conv2/FC arithmetic.

## Current B6 Conv2-LUTRAM Synthesis

Direct RAMB primitive inspection of the B5 synthesized DCP showed the remaining
BRAM ownership:

| Owner | Primitive use |
| --- | ---: |
| `core/u_act_buf/u_bank0` | 8 RAMB36 |
| `core/u_act_buf/u_bank1` | 1 RAMB36 |
| `core/u_conv2_w_bram` | 1 RAMB18 |

A packed scalar input-bank experiment was rejected: `B6-act-pack` mapped the
input bank to 32 RAMB18 plus 1 RAMB36, increasing BRAM to 17 tiles. That path
is not kept in the default RTL.

The narrow kept B6 cut moves only Conv2 weights to LUTRAM for COST/COST_MIN:

| Profile | Part | LUT | FF | DSP | BRAM | WNS | Fmax estimate |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| COST | `xc7s25csga225-1` | 4403 | 6022 | 12 | 9.0 | -2.399 ns | 67.119 MHz |

Interpretation:

- `u_conv2_w_bram` no longer consumes RAMB18; it maps to 370 LUT / 288 LUTRAM.
- Remaining BRAM is only activation storage: bank0 input buffer at 8 RAMB36 and
  bank1 Conv1-ReLU buffer at 1 RAMB36.
- This is a valid but expensive 0.5-tile BRAM cut. The next meaningful BRAM
  reduction must change the activation strategy, not small weight memories.

## Current B7 External-Input Synthesis

B7 keeps PERF behavior resident, but changes COST/COST_MIN so Conv1 input
activations are supplied through an external synchronous read port. The local
input bank0 BRAM is not instantiated for COST; only the Conv1-ReLU activation
bank remains on chip for Conv2.

Validation:

- `scripts/run_cost_profile_check.ps1`: PASS
- `scripts/run_iverilog.ps1`: PASS
- `scripts/run_vivado_burndown.ps1 -Stage B7-input-external -Profiles COST -Parts xc7s25csga225-1`: PASS

Synthesis result:

| Profile | Part | LUT | FF | DSP | BRAM | WNS | Fmax estimate |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| COST | `xc7s25csga225-1` | 4350 | 6021 | 12 | 1.0 | -2.399 ns | 67.119 MHz |

Interpretation:

- BRAM drops from 9.0 to 1.0 tile versus B6, meeting the frozen `<= 6` BRAM
  target with margin.
- Vivado maps the only remaining block RAM to
  `g_act_external.u_conv1_relu_bram/mem_reg` at 3K x 8, using 1 RAMB36.
- The former `u_act_buf/u_bank0` input storage is gone from the COST netlist.
- LUT, FF, DSP, and timing are still above target. The next cuts should focus
  on the Conv1 engine register footprint and DSP count/timing, not BRAM.
