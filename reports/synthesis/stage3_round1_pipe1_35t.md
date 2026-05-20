# Stage 3 round 1 — pipeline insert (pp + dist + pipe1)

Synthesised on 2026-05-15 (Vivado 2025.2). First timing-closure iteration
on top of the Stage 2 closure (ping-pong + distributed RAM). Inserts one
pipeline stage in three places per the W5 plan:

1. `depthwise_conv1d_engine_mc.v` — `MAC product_ext → accumulator` cut
   with a new s2 register stage (`mac_valid_s2`, `mac_prod_reg`,
   `mac_in_t_valid_s2`). +1 cycle per element.
2. `conv1d_engine_mc.v` (pointwise wrapper engine) — same s2 split.
3. `residual_add_requant_int8.v` — opt-in `PIPELINE` parameter inserts
   a register between the two scale-and-shift paths and the final
   `add → saturate`. The seq top `u_b1_res` is instantiated with
   `.PIPELINE(1)`. The b1 walker FSM `BW_ISSUE → BW_WAIT → BW_WRITE`
   has a free BW_WAIT cycle that absorbs the 1-cycle latency, so no
   walker FSM change was needed.

```
Top:    hw_tcn_csi_top_mc_seq_synth
Part:   xc7a35tcpg236-1
Clock:  10 ns (100 MHz target)
Profile: COST  (QHAR_PROFILE_COST=1)
```

## Headline

| Metric | Stage 2 close (pp+dist) | Round 1 (pp+dist+pipe1) | Δ |
| --- | ---: | ---: | ---: |
| Slack LUTs | 8 105 (39.0 %) | **8 130 (39.1 %)** | +25 |
| Slice Registers | 1 975 (4.7 %) | **2 115 (7.2 %)** | +140 |
| Block RAM Tiles | 30 (60.0 %) | **30 (60.0 %)** | 0 |
| DSP48E1 | 77 (85.6 %) | **84 (93.3 %)** | +7 |
| **WNS** | −28.029 ns | **−13.918 ns** | **+14.111 ns** |
| Failing setup endpoints | 932 | 255 | −677 |
| Logic levels (worst path) | 64 | 47 | −17 |
| Estimated Fmax | 26 MHz | **41.81 MHz** | +15.8 |
| TB cycles / sample | 5 681 477 | 5 753 477 | +72 000 (+1.27 %) |
| `tb_hw_tcn_csi_top_mc_seq` | PASS | **PASS** | bit-exact |

The W4 70 % budget criteria (LUT, FF, BRAM) still pass with margin. DSP
moved from 85.6 % to 93.3 %; this is outside the W4 spec but is the
binding constraint for any PERF profile work and merits attention in
round 2 onward.

## New worst path

```
Slack (VIOLATED): -13.918 ns
  Source:        core/u_b1_res/g_pipe.left_shifted_r_reg[1]/C   (new pipeline reg)
  Destination:   core/b1_walk_wd_r_reg[0]/D
  Data path:     23.918 ns (logic ~18 ns + route ~6 ns)
  Logic Levels:  47 (CARRY4=36, DSP48E1=2, LUT2..6=9)
```

The path is now stage 2 of the residual chain plus the relu / second
requantize tail:

```
  left_shifted_r register
    → sum_shifted CARRY4 chain (add + sat in residual_add_requant_int8)
    → b1_res_int8
    → relu mux (b1_res_relu_int8)
    → u_b1_relu_req DSP (sign-extended INT8 * M[5])
    → u_b1_relu_req CARRY4 sat
    → b1_walk_wd_r_reg / D
```

The Stage 2 critical path source `u_b1_pw_act_mem` is no longer in the
worst path — stage 1 (BRAM → scale DSP → shift CARRY4) closes inside
10 ns now. The residual register did its job.

## Resources

- **LUT:** essentially unchanged (+25 absolute). The new MAC product
  registers in dwconv/pwconv synthesise into FFs, not LUTs.
- **FF:** +140. New regs: 32 bits × (dwconv prod) × 3 instances + 32
  bits × (pwconv prod) × 4 instances + 64 bits × 2 (residual
  left_shifted_r/right_shifted_r) + assorted valid bits ≈ 350 bits, of
  which most are consumed inside DSP P registers.
- **BRAM:** unchanged at 30 tiles.
- **DSP:** +7. Plausibly because the pipeline register inside the
  residual block broke the DSP cascade that had previously absorbed
  the shift+add into the M and P registers of two DSPs; with the
  explicit fabric register between, Vivado now allocates separate DSPs
  for the second requantize multiplier. Worth a closer look in round 2.

## TB

```
tb_hw_tcn_csi_top_mc_seq sample=0 checked class=0 cycles=5753477
tb_hw_tcn_csi_top_mc_seq sample=1 checked class=3 cycles=5753477
tb_hw_tcn_csi_top_mc_seq sample=2 checked class=0 cycles=5753477
tb_hw_tcn_csi_top_mc_seq sample=3 checked class=0 cycles=5753477
tb_hw_tcn_csi_top_mc_seq PASS samples=4
```

All four samples bit-exact identical to baseline logits. Other affected
TBs (`tb_hw_tcn_csi_block` block 1/2/3, `tb_depthwise_conv1d_engine_mc`,
`tb_pointwise_conv1d_engine_mc`, `tb_conv1d_engine_mc`,
`tb_qhar_tiny_int8_top_mc_*` 200 samples) also remain PASS.

## Why bit-exactness held

- dwconv / pwconv: the new s2 stage is a strict register between
  `product_ext` (DSP M output) and `acc`. Accumulation order and
  values are preserved; only latency changes.
- residual `PIPELINE(1)`: the b1 walker holds `b1_walk_addr` stable
  through `BW_ISSUE → BW_WAIT → BW_WRITE` (3 cycles). The pre-existing
  BW_WAIT cycle absorbs the new 1-cycle latency, so `b1_walk_wd_r`
  still samples the residual computed from the matching BRAM addr.

## Round 2 candidates

The remaining slack is concentrated in the b1 residual relu+second-
requantize tail. Options, in order of expected payoff vs disruption:

1. **Register `b1_res_int8` between residual output and `u_b1_relu_req`.**
   Lives in the seq top, not the residual module. Splits stage 2 into
   "add+sat" and "relu+2nd-requantize+sat". This adds another cycle to
   the b1 walker, which still has slack — BW_WRITE can sample one cycle
   later, or we add a BW_WAIT2 state. Estimated WNS gain: +6 to +9 ns,
   landing in the −5 to −8 ns range.
2. **Split the existing `requantize` block** (which is the second-half
   DSP+CARRY4 cluster in the worst path) into a 2-stage pipeline of its
   own. More invasive — affects all six `requantize` instances — but
   each one is a pure data-path module so it should not change FSM
   behaviour.
3. **Look at DSP cascade choices.** The +7 DSP regression suggests
   Vivado is using fabric instead of DSP P-register chains. A bit more
   careful attribute control on `product_ext` / the residual `g_pipe`
   regs might recover both timing and DSP count.

Once `b1` path closes, dwconv b2/b3 and the pwconv chains become the
binding paths; round 3 is likely to live inside those engines.

## Artifacts

Live (round 1 wins):

- `reports/synthesis/utilization.rpt`
- `reports/synthesis/utilization_hierarchical.rpt`
- `reports/synthesis/timing_summary.rpt`
- `reports/synthesis/hw_tcn_csi_top_mc_seq_synth.dcp`
- `reports/synthesis/hw_tcn_csi_seq_cost_35t.{md,csv,json}`
- `reports/synthesis/synthesis_summary.{md,csv,json}`

Archived under `reports/synthesis/_archive/35t_cost_seq_pp_dist_pipe1/`.
