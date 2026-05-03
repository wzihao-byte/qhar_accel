# Synthesis Evidence

This note records Vivado evidence for the full-size multi-cycle Tiny INT8
synthesis top. It keeps the pre-BRAM-refactor baseline that diagnosed the
FF/MUX storage explosion, then records the May 1, 2026 post-refactor run that
validated BRAM inference, and the May 4, 2026 packed4/window-buffer Conv1 run.

## Pre-Refactor Run Summary

The pre-refactor run targeted:

```text
top  = qhar_tiny_int8_top_mc_synth
part = xc7a35tcpg236-1
clock target = 10 ns
Vivado = 2025.2
```

`synth_design` completed with:

```text
0 errors
0 critical warnings
72 warnings
elapsed time: 02:20:57
peak memory: 17052 MB
```

The run was stopped after synthesis completed because Vivado spent a long time
preparing the very large synthesized netlist for post-synthesis reporting. The
formal `report_utilization` and `report_timing_summary` files were not
generated for this run. That was acceptable for the diagnostic milestone
because the synthesis log already answered the key question: the datapath was
preserved, but the storage structure was not area-feasible on the selected
Artix-7 part.

## Resource Evidence From the Synthesis Log

The synthesis report from that run showed:

| Item | Count |
| --- | ---: |
| BUFG | 1 |
| CARRY4 | 1,715 |
| DSP48E1 | 17 |
| LUT1 | 344 |
| LUT2 | 60,391 |
| LUT3 | 42,095 |
| LUT4 | 9,599 |
| LUT5 | 30,139 |
| LUT6 | 568,680 |
| MUXF7 | 207,516 |
| MUXF8 | 103,214 |
| FDRE | 723,644 |
| FDSE | 2 |

The total LUT primitive count is:

```text
344 + 60391 + 42095 + 9599 + 30139 + 568680 = 711248
```

Approximate over-target ratios for an Artix-7 35T-scale device are:

```text
LUT pressure = 711248 / 20800  ~= 34.2x
FF pressure  = 723646 / 41600  ~= 17.4x
DSP pressure = 17 / 90         ~= 18.9%
```

The DSP count is reasonable for a MAC-reuse design. The LUT and FF counts are
not reasonable, which points directly at the memory and selection structure
rather than the arithmetic lane count.

## Instance Area Breakdown

Vivado reported the following instance area snapshot:

| Instance | Module | Cells |
| --- | --- | ---: |
| `top` | top wrapper | 1,747,513 |
| `top.core` | `qhar_tiny_int8_top_mc` | 1,747,356 |
| `top.core.conv1_engine` | `conv1d_engine_mc` | 644,634 |
| `top.core.conv2_engine` | `conv1d_engine_mc__parameterized0` | 474,095 |
| `top.core.gap_engine` | `gap_engine_mc` | 28,431 |
| `top.core.requant_pipe` | `requantize_pipe` | 25,859 |
| `top.core.fc_core` | `fc_engine` | 1,917 |

This confirms that the pre-refactor convolution storage and addressing
dominated area. The multi-cycle controller and small arithmetic blocks were not
the limiting issue.

## Post-Refactor BRAM Run

The BRAM-port RTL was rerun with the same target top, part, and 10 ns clock
constraint using Vivado 2025.2 on May 1, 2026. The flow completed
`synth_design`, `report_utilization`, and `report_timing_summary`.

```text
top  = qhar_tiny_int8_top_mc_synth
part = xc7a35tcpg236-1
clock target = 10 ns
Vivado = 2025.2
status = 0 errors, 0 critical warnings
```

The parsed summary from that run was:

| Item | Count | Device budget | Utilization |
| --- | ---: | ---: | ---: |
| LUT | 1,658 | 20,800 | 7.97% |
| FF | 1,557 | 41,600 | 3.74% |
| DSP48E1 | 13 | 90 | 14.44% |
| Block RAM tile | 25.5 | 50 | 51.00% |

This is the intended architectural result. The pre-refactor design used
711,248 LUT primitives and 723,646 FF primitives; the post-refactor design uses
1,658 LUTs and 1,557 FFs because large activation, weight, and intermediate
storage now maps into RAMB36/RAMB18 blocks.

An initial post-refactor timing run exposed a long GAP `acc / T_LEN` constant
divider path with `WNS = -11.224 ns`. The current RTL replaces that
combinational divide with a sequential restoring divider in `gap_engine_mc`.
The updated post-synthesis timing now meets the 10 ns target:

```text
WNS = +0.769 ns
TNS = 0.000 ns
estimated Fmax ~= 108.3 MHz
```

The current worst max-delay path is from `u_input_bram` to a Conv1 DSP input,
not through the GAP divider. The timing report still notes that several BRAM
instances have no optional output register merged into the RAM block; that is
a routed-timing risk to revisit during implementation.

## BRAM-Port Routed Implementation Evidence

The parallel synthesis wrapper exposes 156 top-level I/O ports, which is too
many for `xc7a35tcpg236-1` package placement. For implementation evidence,
`rtl/qhar_tiny_int8_top_mc_impl.v` keeps the same core and runtime-loadable
weights, but replaces the parallel configuration bus with a serial shift path
and folds the observable logits into an 8-bit result hash.

The routed implementation wrapper completed `opt_design`, `place_design`, and
`route_design` at the same 10 ns clock constraint:

| Item | Count | Device budget | Utilization |
| --- | ---: | ---: | ---: |
| LUT | 1,586 | 20,800 | 7.63% |
| FF | 1,538 | 41,600 | 3.70% |
| DSP48E1 | 13 | 90 | 14.44% |
| Block RAM tile | 25.5 | 50 | 51.00% |

Routed timing:

```text
WNS = +0.686 ns
TNS = 0.000 ns
WHS = +0.020 ns
THS = 0.000 ns
```

The routed worst setup path is still from input BRAM into the Conv1 DSP path.
That confirms the sequential GAP divider fixed the previous dominant timing
problem.

## Packed4 Window-Buffer Conv1 Run

The May 4, 2026 run changes Conv1 from scalar BRAM-port MACs to a packed4
line/window-buffer engine:

```text
top  = qhar_tiny_int8_top_mc_impl
part = xc7a35tcpg236-1
clock target = 10 ns
Vivado = 2025.2
status = synth/place/route completed
```

`conv1d_engine_mc_pack4_lb` generates the current four-lane activation pack at
time `t` and reads packed Conv1 weights through `bram_sp_pack4_i8`. It does not
store a complete im2col activation expansion.

Post-synthesis evidence:

| Item | Count | Device budget | Utilization |
| --- | ---: | ---: | ---: |
| LUT | 4,224 | 20,800 | 20.31% |
| FF | 6,461 | 41,600 | 15.53% |
| DSP48E1 | 15 | 90 | 16.67% |
| Block RAM tile | 11.5 | 50 | 23.00% |

Post-synthesis timing:

```text
WNS = -5.727 ns
estimated Fmax ~= 63.6 MHz
```

Routed implementation evidence:

| Item | Count | Device budget | Utilization |
| --- | ---: | ---: | ---: |
| LUT | 4,093 | 20,800 | 19.68% |
| FF | 6,495 | 41,600 | 15.61% |
| DSP48E1 | 15 | 90 | 16.67% |
| Block RAM tile | 11.5 | 50 | 23.00% |
| IOB | 22 | 106 | 20.75% |

Routed timing:

```text
WNS = -6.375 ns
TNS = -569.100 ns
WHS = +0.060 ns
THS = 0.000 ns
estimated Fmax ~= 61 MHz
```

The routed worst setup path is inside `core/u_conv1_engine`, from a packed
group/window pipeline register into `acc_reg`. The packed4 design is therefore
area-feasible and much faster in cycles, but not yet timing-clean at 100 MHz.

## Latency Estimate

The pre-refactor `PAR_MAC=4` latency estimate was:

| Stage | Formula | Approx. cycles |
| --- | --- | ---: |
| Conv1 | `16 * 250 * ceil((90 * 5) / 4)` | 452,000 |
| Conv1 post | `16 * 250 + 4` | 4,004 |
| Conv2 | `32 * 250 * ceil((16 * 3) / 4)` | 96,000 |
| Conv2 post | `32 * 250 + 4` | 8,004 |
| GAP | `32 * 250` | 8,000 |
| FC | `7 * 32` | 224 |
| Total | excluding config writes and small FSM overhead | about 568k |

At an ideal 100 MHz clock this would have been about 5.7 ms per inference,
excluding configuration writes. The actual Fmax is unknown for this run because
the formal timing report was intentionally not generated after the area
diagnosis was already clear.

The May 1 BRAM-port RTL used a conservative issue/wait/consume schedule for
synchronous memories. Its first-order full-size estimate was about 6.9 M cycles
per inference before configuration writes. The May 4 packed4/window-buffer run
reduces the estimate to about 1.02 M cycles:

| Stage | Approx. cycles |
| --- | ---: |
| Conv1 window-buffer fill plus packed4 MAC groups | about 589k |
| Conv1 requant/ReLU stream | overlapped, final drain only |
| Conv2 scalar BRAM-port MACs | about 432k |
| Conv2 requant/ReLU stream plus GAP accumulation | overlapped, final drain only |
| GAP sequential divide and writes | about 1.1k |
| FC BRAM-port MACs | about 700 |
| Total | about 1.02M |

## Difficulties Encountered

The first problem was observability. A top-level that does not expose the final
classification result lets synthesis remove most of the datapath. The fix was
to use a synthesis-only observable wrapper with `done`, `output_valid`,
`class_out`, and final logits.

The second problem was memory inference. The full-size MC top made computation
multi-cycle, but it still represented large activation, weight, and
intermediate tensors as internal packed arrays. Vivado inferred very large
register and mux structures instead of compact BRAM/ROM storage.

The third problem was tool runtime. Vivado legitimately spawned synthesis
worker processes and later spent a long time preparing the synthesized netlist
for logic optimization and reporting. Once the synthesis log already showed an
area footprint tens of times above the target device, waiting for formal
utilization and timing files had low engineering value.

The fourth problem is the packed4 critical path. Removing the full activation
pack buffer is the right resource direction, but group/window selection plus
`mac4_int8` plus accumulation is currently too much logic for a single 10 ns
routed cycle.

## Current Packed4 Refactor

The checked RTL now includes the storage fix and first packed4 throughput step:

```text
rtl/bram_sp.v               -> shared synchronous RAM inference template
rtl/bram_sp_pack4_i8.v      -> scalar-write, packed-read Conv1 weight memory
rtl/conv1d_engine_mc.v      -> external activation/weight/bias/output ports
rtl/conv1d_engine_mc_pack4_lb.v -> Conv1 line/window-buffer packed4 engine
rtl/mac4_int8.v             -> four-lane signed INT8 MAC
rtl/gap_engine_mc.v         -> external activation/output ports
rtl/fc_engine_bram.v        -> external input/weight/bias/output ports
rtl/qhar_tiny_int8_top_mc.v -> BRAM-backed buffers, stream fusion, PAR_MAC=4 Conv1
Conv/FC product wires       -> Vivado use_dsp hints
```

Weights remain runtime-loadable through `cfg_*`, so this implementation uses
loadable BRAM-style banks rather than fixed `$readmemh` ROMs.

## Next Hardware Step

The packed4/window-buffer refactor is validated at RTL simulation and routed
area, but the latest routed timing misses the 10 ns target. The next step is
timing closure, then interface work:

```text
1. Pipeline Conv1 group/window selection, mac4_int8, and accumulation.
2. Replace the serial implementation wrapper with a board-appropriate control
   interface such as AXI-lite/stream or a replay-loader bridge.
3. Rebalance throughput against BRAM/DSP budget after routed timing is stable.
```
