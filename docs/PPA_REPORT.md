# PPA Report

This summary mirrors `reports/synthesis/ppa_matrix.md` and states the current
customer-facing PPA boundary.

| Device | Part | Clock | Timing | LUT | FF | BRAM | DSP | Routed WNS | Notes |
| --- | --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | --- |
| Artix-7 35T | `xc7a35tcpg236-1` | 50 MHz | routed clean | 8003 | 2203 | 30 | 84 | +0.261 ns | COST profile |
| Spartan-7 S25 | `xc7s25csga225-1` | 50 MHz | routed clean | 7942 | 2232 | 30 | 74 | +0.106 ns | COST profile |
| Artix-7 35T | `xc7a35tcpg236-1` | 100 MHz | not clean | 8286 | 2203 | 30 | 84 | -9.826 ns | PERF comparison only |
| Spartan-7 S25 | `xc7s25csga225-1` | 100 MHz | not clean | 8263 | 2232 | 30 | 74 | -9.537 ns | PERF comparison only |

Current committed power estimates:

| Run | Routed dynamic | Routed static |
| --- | ---: | ---: |
| `stage4_cost_35t` | 120 mW | 72 mW |
| `stage4_cost_s25` | 122 mW | 62 mW |
| `stage4_perf_35t` | 246 mW | 72 mW |
| `stage4_perf_s25` | 248 mW | 62 mW |

Boundary statements:

- 50 MHz COST profile is the current trusted FPGA baseline.
- 100 MHz HWTcnCSI is not timing-clean in RC1.
- Power is a Vivado FPGA estimate, not board-measured power.
- ASIC/SoC power and timing require customer-flow re-estimation.
- PPA numbers are tied to the current HWTcnCSI RTL, synthesis top, device,
  constraints, Vivado version, and profile.
