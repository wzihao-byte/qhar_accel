# Stage 3 round 3 - b2/b3 walker read-data registers

Synthesised and implemented on 2026-05-15 with Vivado 2025.2. This round
extends the round-2 b1 walker timing cut to the routed W7 limiting walkers:

1. `hw_tcn_csi_top_mc_seq.v`
   - Add `b2_pw_act_rd_data_r` before b2 ReLU + requant.
   - Add `b3_pw_act_rd_data_r` before b3 ReLU + requant.
   - Route b2/b3 walker `BW_WAIT` through the existing `BW_WAIT2` state
     before `BW_WRITE`.

The intent is to cut the routed BRAM-read -> DSP/CARRY -> walker write-data
path seen after the serial implementation wrapper was introduced.

```
Top:     hw_tcn_csi_top_mc_seq_impl
Part:    xc7a35tcpg236-1
Clock:   20 ns (50 MHz W7 target)
Profile: COST (QHAR_PROFILE_COST=1)
```

## Headline

| Metric | Round 2 + A1 routed | Round 3 B2 | Delta |
| --- | ---: | ---: | ---: |
| Synth WNS @ 20 ns | -0.973 ns | +1.183 ns | +2.156 ns |
| Routed WNS @ 20 ns | -1.202 ns | +0.261 ns | +1.463 ns |
| Routed TNS | -27.0 ns | 0.000 ns | +27.0 ns |
| Routed failing endpoints | 36 | 0 | -36 |
| Routed LUTs | n/a | 8,003 (38.48 %) | n/a |
| Routed FFs | n/a | 2,203 (5.30 %) | n/a |
| Routed BRAM | n/a | 30 (60.00 %) | n/a |
| Routed DSP | n/a | 84 (93.33 %) | n/a |
| TB cycles / sample | 5,761,477 | 5,789,477 | +28,000 |
| `tb_hw_tcn_csi_top_mc_seq` | PASS | PASS | bit-exact |

W7 is closed on the xc7a35t implementation wrapper:

```
WNS(ns)  TNS(ns)  TNS Failing Endpoints
 0.261    0.000                      0
```

## Routed worst path after B2

The walker BRAM-read -> requant -> write-data path is no longer the routed
worst path. The new setup worst path is a b3 pointwise requant output feeding
the ping-pong activation RAM write data:

```
Slack:       +0.261 ns
Source:      core/u_b3_pw_req/scaled__1/CLK
Destination: core/u_pp_a/mem_reg_1/DIADI[1]
Delay:       19.317 ns (logic 11.759 ns, route 7.558 ns)
Levels:      30 (CARRY4=21 DSP48E1=1 LUT2=1 LUT3=1 LUT6=6)
```

## Bit-exactness and cycle cost

Vivado xsim full end-to-end RTL simulation passed all four exported samples:

```
tb_hw_tcn_csi_top_mc_seq sample=0 checked class=0 cycles=5789477
tb_hw_tcn_csi_top_mc_seq sample=1 checked class=3 cycles=5789477
tb_hw_tcn_csi_top_mc_seq sample=2 checked class=0 cycles=5789477
tb_hw_tcn_csi_top_mc_seq sample=3 checked class=0 cycles=5789477
tb_hw_tcn_csi_top_mc_seq PASS samples=4
```

The measured cycle increase is +28,000 cycles/sample versus round 2:

- b2 walker: `BLOCK2_C * T_LEN = 48 * 250 = 12,000`
- b3 walker: `BLOCK3_C * T_LEN = 64 * 250 = 16,000`

That is slightly higher than the earlier +24,000 estimate because b2 walks
48 channels in this RTL, not 32.

## Artifacts

- `reports/synthesis/timing_summary.rpt`
- `reports/synthesis/utilization.rpt`
- `reports/synthesis/utilization_hierarchical.rpt`
- `reports/synthesis/hw_tcn_csi_top_mc_seq_impl_synth.dcp`
- `reports/implementation/timing_summary_routed.rpt`
- `reports/implementation/utilization_routed.rpt`
- `reports/implementation/hw_tcn_csi_top_mc_seq_impl_routed.dcp`
- `reports/rtl_compare/xsim_seq_round3.log`
