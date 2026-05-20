# Stage 2 — HWTcnCSI seq COST on Artix-7 35T

Synthesised on 2026-05-15 with Vivado 2025.2. **Updated** with two follow-up
refactor rounds (A / A2) that landed the design under the W4 70 % budget.

```
Top:    hw_tcn_csi_top_mc_seq_synth
Part:   xc7a35tcpg236-1
Clock:  10 ns (100 MHz target)
Profile: COST  (QHAR_PROFILE_COST=1)
```

Run command (reproducible):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vivado_synth.ps1 `
  -Top hw_tcn_csi_top_mc_seq_synth `
  -Part xc7a35tcpg236-1 `
  -ClockPeriodNs 10 `
  -Profile COST `
  -Model hw_tcn_csi
```

## Resource result vs plan W4 budget

35T budget per plan: each of LUT / FF / BRAM must be ≤ 70 % of the
device-wide pool. Three rounds were run:

- **Baseline** — the seq top as committed in `9c76350 Record hardware_round
  accuracy and close Phase 1` (11 dedicated activation banks + 13 small
  bias/weight banks each in BRAM).
- **A (ping-pong)** — b2/b3 chain collapsed onto two ping-pong banks
  `u_pp_a` + `u_pp_b` (each `BLOCK3_C × T_LEN = 16 000` INT8). The b1
  chain stays unchanged because the b1 residual walker concurrently
  reads `stem_act` and `b1_pw_act`.
- **A2 (distributed)** — the 13 small bias/weight banks (≤ 2 KB each)
  carry `STYLE = "distributed"` so Vivado infers LUT RAM instead of
  spending one BRAM tile per bank.

Cross-part check on the same RTL: a baseline rerun on
`xc7s25csga225-1` also tops out at 100 % BRAM (45 / 45) and 96 % DSP —
the S25 part has *less* BRAM headroom than 35T, so part-swapping alone
cannot solve the problem; the refactor was required regardless.

| Resource | Baseline | A (pp) | A2 (pp + dist) | 35T pool | 70 % cap | A2 Pass? |
| --- | ---: | ---: | ---: | ---: | ---: | :---: |
| Slice LUTs | 7 543 | 7 617 | **8 105** | 20 800 | 14 560 | **PASS (39.0 %)** |
| Slice Registers | 1 751 | 1 719 | **1 975** | 41 600 | 29 120 | **PASS (4.7 %)** |
| Block RAM Tiles | 50 (100.0 %) | 36.5 (73.0 %) | **30 (60.0 %)** | 50 | 35 | **PASS** |
| DSP48E1 | 77 (85.6 %) | 77 | 77 | 90 | 63 | FAIL (outside W4 spec) |
| Bonded IOB | 117 (110 %) | 117 | 117 | 106 | n/a | FAIL (synth wrapper, see below) |

All three plan-W4 criteria (LUT / FF / BRAM) now pass with margin. Bit
exactness is preserved across both refactor rounds — `tb_hw_tcn_csi_top_mc_seq`
reports `PASS samples=4` with identical cycle counts (5 681 477 per sample)
on both rounds.

## Timing

| Item | Baseline | A (pp) | A2 (pp + dist) |
| ---: | ---: | ---: | ---: |
| Target period | 10 ns | 10 ns | 10 ns |
| Achieved WNS | −28.420 ns | −28.277 ns | −28.029 ns |
| Failing endpoints | 1 063 / 6 482 (16.4 %) | similar | similar |
| WHS (hold) | +0.134 ns | OK | OK |
| Estimated Fmax | 26 MHz | 26 MHz | 26 MHz |

Timing closure is the Stage 3 (W5–W7) objective — Stage 2 only requires
the reports to exist, which they do. The −28 ns slack means the critical
path is roughly 38 ns, dominated by the depthwise/pointwise MAC →
requantize → residual cascade. Distributed RAM did not affect the
critical path (WNS essentially unchanged), confirming the bottleneck is
in DSP arithmetic, not memory access.

## Refactor mechanics

### A — ping-pong banks for b2/b3 (commit pending)

Edited [rtl/hw_tcn_csi_top_mc_seq.v](../../rtl/hw_tcn_csi_top_mc_seq.v),
section `7.b`. The six original banks `u_b2_dw_act_mem`, `u_b2_pw_act_mem`,
`u_b2_relu_act_mem`, `u_b3_dw_act_mem`, `u_b3_pw_act_mem`,
`u_b3_relu_act_mem` were replaced by two ping-pong banks `u_pp_a` and
`u_pp_b`, each sized to `BLOCK3_C × T_LEN = 16 000` INT8 (= `B3_PW_ACT_DEPTH`).
State-decoded write/read muxes route the existing per-stage signal nets
into the appropriate physical bank per FSM state:

```
              pp_a                       pp_b
S_B2_DW      write b2_dw_act              —
S_B2_PW      read  b2_dw_act_rd          write b2_pw_act
S_B2_WALK    write b2_relu_act           read  b2_pw_act_rd
S_B3_DW      read  b2_relu_act_rd        write b3_dw_act
S_B3_PW      write b3_pw_act             read  b3_dw_act_rd
S_B3_WALK    read  b3_pw_act_rd          write b3_relu_act
S_GAP         —                          read  b3_relu_act_rd
```

The b1 chain (`stem_act`, `b1_dw_act`, `b1_pw_act`, `b1_relu_act`) stays
untouched because the b1 residual walker concurrently reads `stem_act`
and `b1_pw_act`, blocking unification.

### A2 — STYLE("distributed") on small banks

The 13 instances below carry data ≤ 2 KB each, far too small to justify
a full RAMB18 tile. Adding `STYLE("distributed")` to the `bram_sp`
parameter list pushes them into SLICEM LUT RAM:

- `u_stem_b_mem`, `u_fc_b_mem`, `u_fc_w_mem`, `u_gap_act_mem`
- `u_b{1,2,3}_dw_w_mem`, `u_b{1,2,3}_dw_b_mem`
- `u_b{1,2,3}_pw_b_mem`

Distributed inference summary (from synth log):

```
RAM32M   25 instances (RAMD32×6 + RAMS32×2 each)
RAM32X1D 10 instances
RAM64M   78 instances (RAMD64E×4 each)
```

Total LUT-as-Memory used: 432 of 9 600 available (4.5 %). LUT-as-Logic
moved from 7 519 → 7 673 (essentially unchanged). The net LUT cost of
the conversion is ~ 500 (8 105 − 7 617), well under the budget.

## Why BRAM tops out (baseline analysis, kept for reference)

`hw_tcn_csi_top_mc_seq` allocates one `bram_sp` activation bank per
inter-stage boundary plus dedicated weight / bias / M-S BRAMs per layer:

```
12 activation banks (input, stem_act, b1_dw_act, b1_pw_act, b1_relu_act,
                     b2_dw_act, b2_pw_act, b2_relu_act,
                     b3_dw_act, b3_pw_act, b3_relu_act, gap_act)
 7 stages × (weight + bias + M/S) BRAMs ≈ 21+ smaller BRAMs
```

Vivado packs these as 43 RAMB36 + 14 RAMB18, filling all 50 Block RAM
tiles (RAMB18 pairs share a tile). There is no headroom on 35T — adding
even one more BRAM-shaped buffer fails.

## DSP at 86 %

77 / 90 DSP48E1 is also tight. The hierarchy report shows the cost is
concentrated in `requantize` blocks (4 DSP each × 8 instances = 32) plus
the MAC arrays. DSP wasn't in the W4 pass criterion but it constrains
future width experiments (PERF profile will push DSP further).

## IOB 110 % is expected

The synth wrapper exposes every internal port (`cfg_*`, all 7 logits,
control). The AXI4-Lite / AXI4-Stream wrapper from Stage 5 (W9) will
fold those into a memory-mapped register file, dropping IOB to a small
fraction. This is not a real implementation blocker — synth-only `_synth`
wrappers always over-spend IOB on this codebase.

## W3 decision-point status

Resolved — option 1 (ping-pong share-buffer refactor, no model change)
plus distributed RAM on small banks landed under the 70 % cap on the
35T part. No SKU-A' / SKU-B split needed for W4 closure.

The DSP utilisation (86 %) remains tight and will be the binding
constraint for any PERF profile run; that is a Stage 3 / Stage 4 issue,
not a Stage 2 blocker.

## Artifacts written

Latest (A2 — pp + distributed) live at:

- `reports/synthesis/utilization.rpt`
- `reports/synthesis/utilization_hierarchical.rpt`
- `reports/synthesis/timing_summary.rpt`
- `reports/synthesis/hw_tcn_csi_top_mc_seq_synth.dcp`
- `reports/synthesis/hw_tcn_csi_seq_cost_35t.{md,csv,json}` (parser)
- `reports/synthesis/synthesis_summary.{md,csv,json}` (legacy parser path)

Per-round snapshots are preserved under
`reports/synthesis/_archive/`:

| Folder | Round |
| --- | --- |
| `_archive/35t_cost_seq/` | Baseline 35T (50/50 BRAM) |
| `_archive/s25_cost_seq/` | Same RTL on xc7s25csga225-1 (45/45 BRAM) |
| `_archive/35t_cost_seq_pp/` | After A (ping-pong) — 36.5 BRAM |
| `_archive/35t_cost_seq_pp_dist/` | After A2 (pp + distributed) — 30 BRAM ✅ |
