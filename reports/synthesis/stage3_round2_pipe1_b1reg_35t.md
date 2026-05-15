# Stage 3 round 2 — b1_res_int8 register insert (pp + dist + pipe1 + b1reg)

Synthesised on 2026-05-15 (Vivado 2025.2). Second timing-closure iteration
on top of Stage 3 round 1. Single RTL change in the seq top:

1. `hw_tcn_csi_top_mc_seq.v` — register `b1_res_int8` into a new
   `b1_res_int8_r` between the residual `add+saturate` output and the
   ReLU + second-stage `requantize` (`u_b1_relu_req`). The b1 walker
   FSM grows a `BW_WAIT2` state, so the per-element sequence becomes
   `BW_ISSUE → BW_WAIT → BW_WAIT2 → BW_WRITE` (4 cycles instead of 3).
   The `b1_walk_addr` and `b1_walk_wr_addr` registers are unchanged,
   so the address held during write still matches the registered
   residual sample.

```
Top:     hw_tcn_csi_top_mc_seq_synth
Part:    xc7a35tcpg236-1
Clock:   10 ns (100 MHz target)
Profile: COST  (QHAR_PROFILE_COST=1)
```

## Headline

| Metric | Round 1 (pp+dist+pipe1) | Round 2 (+ b1reg) | Δ |
| --- | ---: | ---: | ---: |
| Slice LUTs | 8 130 (39.1 %) | **8 135 (39.11 %)** | +5 |
| Slice Registers | 2 115 | **2 121** | +6 |
| Block RAM Tiles | 30 (60.0 %) | **30 (60.0 %)** | 0 |
| DSP48E1 | 84 (93.3 %) | **84 (93.3 %)** | 0 |
| **WNS @ 10 ns** | −13.918 ns | **−10.973 ns** | **+2.945 ns** |
| Setup failing endpoints | 255 | 255 | 0 |
| Total violation | n/a | −1 653.1 ns | n/a |
| Logic levels (worst path) | 47 | **28** | −19 |
| TB cycles / sample | 5 753 477 | **5 761 477** | +8 000 (+0.14 %) |
| `tb_hw_tcn_csi_top_mc_seq` | PASS | **PASS** | bit-exact |

The b1 path was cut as expected — logic levels on the worst path dropped
from 47 to 28, CARRY4 count from 36 to 18, and the b1 residual chain is
no longer the binding path. WNS improved by 2.945 ns; the remaining gap
to 0 ns is bounded by a structurally similar b2 walker path that did
not have the register insert (round 3 candidate).

## New worst path

```
Slack (VIOLATED): -10.973 ns
  Source:        core/u_pp_b/mem_reg_3/CLKBWRCLK     (b2 pointwise act BRAM)
  Destination:   core/b2_walk_wd_r_reg[0]/D
  Data path:     20.822 ns (logic 13.547 ns (65 %) + route 7.275 ns (35 %))
  Logic Levels:  28 (CARRY4=18, DSP48E1=2, LUT2=2, LUT3=1, LUT5=1, LUT6=4)
```

The path is now the b2 walker's ReLU + second-stage requantize tail:

```
  u_pp_b (b2_pw_act) BRAM read
    → u_b2_relu_req DSP (M[?] multiply, A+P cascade)
    → CARRY4 rounded[63] shift+add
    → CARRY4 saturate
    → b2_walk_wd_r_reg / D
```

This is structurally the same shape as the round-1 b1 worst path,
minus the residual add: BRAM → DSP+shift → CARRY4 sat → walker write
reg. Round 1 predicted exactly this transition ("dwconv b2/b3 and the
pwconv chains become the binding paths"), although the actual binding
sub-block ended up being the b2 walker ReLU+requant rather than a
dwconv/pwconv engine.

## Bit-exactness

The b1 walker now takes 4 cycles per element instead of 3. With
`BLOCK1_C × T_LEN = 32 × 250 = 8 000` element writes, total cycles
per sample increase by exactly +8 000 (5 753 477 → 5 761 477,
+0.14 %). The address registers `b1_walk_addr` and `b1_walk_wr_addr`
remain stable through `ISSUE → WAIT → WAIT2 → WRITE`, so the data
sampled into `b1_walk_wd_r` at BW_WRITE matches the residual computed
from the BRAM read issued at BW_ISSUE. All four TB samples logged
identical classes and logits to the round-1 baseline.

```
tb_hw_tcn_csi_top_mc_seq sample=0 checked class=0 cycles=5761477
tb_hw_tcn_csi_top_mc_seq sample=1 checked class=3 cycles=5761477
tb_hw_tcn_csi_top_mc_seq sample=2 checked class=0 cycles=5761477
tb_hw_tcn_csi_top_mc_seq sample=3 checked class=0 cycles=5761477
tb_hw_tcn_csi_top_mc_seq PASS samples=4
```

## Resources

- **LUT / FF**: +5 LUTs and +6 FFs net. The new 8-bit `b1_res_int8_r`
  contributes <=8 FFs; Vivado appears to have absorbed the rest.
- **BRAM / DSP**: unchanged from round 1. No DSP regression this time
  (round 1 unexpectedly added +7 DSPs when the residual `g_pipe` regs
  broke the DSP cascade; round 2's fabric register between
  saturate and the next DSP keeps the existing P-register chain
  intact).

## W4 / W7 status

- **W4 (LUT/FF/BRAM ≤ 70 % on xc7a35t)**: pass (39.1 / 5.1 / 60.0 %).
  DSP at 93.3 % is unchanged and remains outside the W4 utilisation
  spec — same constraint to revisit in PERF profile work.
- **W7 (routed WNS ≥ 0 @ 50 MHz)**: at 20 ns clock the synth WNS
  becomes ≈ +9 ns (synth slack), which gives substantial headroom.
  Routed verification is **not** included in this round — the
  current `hw_tcn_csi_top_mc_seq_synth` exposes 117 ports
  (cfg_addr 16 b + cfg_wdata 32 b + 7 logits + ctrl), which exceeds
  the xc7a35tcpg236-1 IO budget; `place_design` fails with
  `[Place 30-415] IO Placement failed due to overutilization`. A
  serial-cfg `hw_tcn_csi_top_mc_seq_impl` wrapper (mirroring
  `qhar_tiny_int8_top_mc_impl`) is needed before W7 can close on a
  real part.

## Round 3 candidates

If the routed close at 50 MHz requires more slack than the +9 ns synth
estimate suggests, the natural next steps are:

1. **Apply the same `b?_act_int8_r` register insert to the b2 and b3
   walkers.** Each gains +1 cycle per element (8 000 × 1 +
   16 000 × 1 = +24 000 cycles total ≈ +0.42 % per sample). Expected
   WNS gain: ~+3 to +6 ns (matching round 2's b1 gain), landing in
   the −5 to −7 ns range at 10 ns clock.
2. **Pipe `requantize.v`** into a 2-stage module so all six instances
   benefit at once. Wider change (six users, including stem/dw/pw
   requant), but is purely data-path and should preserve bit-exact
   semantics with an extra latency cycle on every consumer.

## Artifacts

Live (round 2 wins):

- `reports/synthesis/utilization.rpt`
- `reports/synthesis/utilization_hierarchical.rpt`
- `reports/synthesis/timing_summary.rpt`
- `reports/synthesis/hw_tcn_csi_top_mc_seq_synth.dcp`
- `reports/synthesis/hw_tcn_csi_seq_cost_35t.{md,csv,json}`
- `reports/synthesis/synthesis_summary.{md,csv,json}`

Archived:

- `reports/synthesis/_archive/35t_cost_seq_pp_dist_pipe1/` (round 1)
- `reports/synthesis/_archive/35t_cost_seq_pp_dist_pipe1_b1reg/` (round 2)
