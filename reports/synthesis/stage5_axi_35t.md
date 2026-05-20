# Stage 5 AXI Wrapper 35T Check

## Functional Verification

| testbench | simulator | samples | result | cycles/sample |
| --- | --- | --- | --- | --- |
| tb_hw_tcn_csi_top_axi | xsim 2025.2 | 1 | PASS | 5,789,477 |

The AXI test streams static weights/requant parameters over the TID-routed
weight AXIS port, streams one input sample over the input AXIS port, starts the
core through AXI-Lite CTRL[0], waits for IRQ, then reads STATUS, CLASS_OUT, and
LOGIT0..LOGIT6 through AXI-Lite.

## Synthesis Check

Command:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_vivado_synth.ps1 `
  -Top hw_tcn_csi_top_axi -Part xc7a35tcpg236-1 -ClockPeriodNs 20 `
  -Profile COST -Model hw_tcn_csi_axi
```

| top | part | clock | LUT | FF | DSP | BRAM | synth WNS |
| --- | --- | --- | --- | --- | --- | --- | --- |
| hw_tcn_csi_top_axi | xc7a35tcpg236-1 | 20 ns | 8,274 | 2,327 | 84 | 30 | +1.183 ns |

Stage 3 35T COST baseline: 8,003 LUT, 2,203 FF, 84 DSP, 30 BRAM.

| resource | stage 5 delta | overhead |
| --- | --- | --- |
| LUT | +271 | +3.39% |
| FF | +124 | +5.63% |
| DSP | +0 | +0.00% |
| BRAM | +0 | +0.00% |

Result: AXI wrapper resource overhead is within the Stage 5 <= +10% budget.

Note: standalone synthesis reports 119 bonded IOB against 106 available on the
xc7a35tcpg236 package. The AXI wrapper is intended to be integrated as an
internal IP behind AXI interconnect; a board-level top should not expose every
AXI signal as a package pin.
