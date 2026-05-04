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

## Pipelined Packed4 Window-Buffer Conv1 Closure

The May 4, 2026 run changes Conv1 from scalar BRAM-port MACs to a packed4
line/window-buffer engine and then pipelines the new critical path:

```text
top  = qhar_tiny_int8_top_mc_impl
part = xc7a35tcpg236-1
clock target = 10 ns
Vivado = 2025.2
status = synth/place/route completed and timing met
```

The first packed4 routed attempt completed implementation but missed timing
with `WNS = -6.375 ns`. The worst setup path was inside
`core/u_conv1_engine`, from packed group/window selection through the four-lane
MAC into `acc_reg`.

The current RTL keeps the no-im2col line/window-buffer direction and cuts that
path into shorter stages:

```text
group/tap issue and lane mask
-> synchronous packed weight read alignment
-> activation pack register from the window buffer
-> mac4_int8 with PIPELINE=1
-> registered accumulation into acc
```

`bram_sp_pack4_i8` also stages scalar configuration writes by one cycle and
uses constant range mapping for scalar-address to packed-lane decode. That
removed the next routed timing limiter after the Conv1 MAC path was cut.

Post-synthesis evidence:

| Item | Count | Device budget | Utilization |
| --- | ---: | ---: | ---: |
| LUT | 4,537 | 20,800 | 21.81% |
| FF | 6,458 | 41,600 | 15.52% |
| DSP48E1 | 15 | 90 | 16.67% |
| Block RAM tile | 11.5 | 50 | 23.00% |
| IOB | 22 | 106 | 20.75% |

Post-synthesis timing:

```text
WNS = +0.769 ns
TNS = 0.000 ns
WHS = +0.043 ns
THS = 0.000 ns
estimated Fmax ~= 108.3 MHz
```

The post-synthesis worst setup path is from
`core/u_conv1_relu_bram/mem_reg/CLKBWRCLK` to
`core/u_conv2_engine/acc0/C[0]`, with 8.818 ns data path delay and two logic
levels (`DSP48E1=1`, `LUT4=1`).

Routed implementation evidence:

| Item | Count | Device budget | Utilization |
| --- | ---: | ---: | ---: |
| LUT | 4,376 | 20,800 | 21.04% |
| FF | 6,491 | 41,600 | 15.60% |
| DSP48E1 | 15 | 90 | 16.67% |
| Block RAM tile | 11.5 | 50 | 23.00% |
| IOB | 22 | 106 | 20.75% |

Routed timing:

```text
WNS = +0.780 ns
TNS = 0.000 ns
WHS = +0.013 ns
THS = 0.000 ns
estimated Fmax ~= 108.5 MHz
```

The routed worst setup path is from
`core/u_conv1_relu_bram/mem_reg/CLKBWRCLK` to
`core/u_conv2_engine/acc_reg[26]/D`, with 9.002 ns data path delay and two
logic levels (`DSP48E1=1`, `LUT4=1`). The Conv1 packed MAC path is therefore
no longer the design limiter.

## Verification and Counter Evidence

The Icarus flow passes with the updated datapath and tests:

```text
scripts/run_iverilog.ps1
tb_mac4_int8 PASS
tb_bram_sp_pack4_i8 PASS
tb_conv1d_engine_mc_pack4 PASS
tb_conv1d_engine_mc_pack4_lb PASS
tb_qhar_tiny_int8_top_mc PASS
```

`tb_mac4_int8` covers combinational and pipelined `mac4_int8`, signed positive
and negative lanes, lane masking/padding, all-padded lanes, signed INT8
extremes, and INT32 wraparound behavior.

`qhar_tiny_int8_top_mc` now exposes simulation-visible performance counters.
For the small integration vector, the observed counter split is:

| Counter | Observed cycles |
| --- | ---: |
| `total_cycle_count` | 2,464 |
| `conv1_cycle_count` | 776 |
| `conv2_cycle_count` | 1,448 |
| `gap_cycle_count` | 170 |
| `fc_cycle_count` | 70 |

The top-level test checks that all stage counters are nonzero and that
`total_cycle_count` equals the sum of the stage counters.

## Latency Estimate

The pre-refactor `PAR_MAC=4` arithmetic-only estimate was about 568k cycles,
but that design did not have area-feasible storage. The May 1 BRAM-port RTL
used a conservative issue/wait/consume schedule for synchronous memories and
was about 6.9M cycles per inference before configuration writes. The current
pipelined packed4/window-buffer run keeps the resource improvement and is
estimated at about 1.03M cycles:

| Stage | Approx. cycles |
| --- | ---: |
| Conv1 window-buffer fill plus pipelined packed4 MAC groups | about 597k |
| Conv1 requant/ReLU stream | overlapped, final drain only |
| Conv2 scalar BRAM-port MACs | about 432k |
| Conv2 requant/ReLU stream plus GAP accumulation | overlapped, final drain only |
| GAP sequential divide and writes | about 1.1k |
| FC BRAM-port MACs | about 700 |
| Total | about 1.03M |

At the routed 100 MHz target, the full-size compute estimate is roughly
10.3 ms per inference before configuration writes. The small integration
testbench cycle count is not the full-size latency; it exists to validate FSM
drain and counter behavior on a fast simulation vector.

## Difficulties Encountered

The first problem was observability. A top-level that does not expose the final
classification result lets synthesis remove most of the datapath. The fix was
to use a synthesis-only observable wrapper with `done`, `output_valid`,
`class_out`, and final logits or an implementation wrapper hash.

The second problem was memory inference. The full-size MC top made computation
multi-cycle, but it still represented large activation, weight, and
intermediate tensors as internal packed arrays. Vivado inferred very large
register and mux structures instead of compact BRAM/ROM storage.

The third problem was the first packed4 critical path. Removing the full
activation pack buffer was the right resource direction, but group/window
selection plus `mac4_int8` plus accumulation was too much logic for one routed
10 ns cycle. The current Conv1 engine fixes that with explicit issue, pack,
MAC, and accumulation stages.

The fourth problem was scalar-write address decode in `bram_sp_pack4_i8`.
After the Conv1 datapath path was fixed, generic divide/modulo lane mapping
became the next timing limiter. The current RTL stages the write side and uses
constant range/subtract mapping.

## Current Packed4 Refactor

The checked RTL now includes the storage fix, packed4 Conv1 throughput step,
and 100 MHz timing closure pipeline:

```text
rtl/bram_sp.v                    -> shared synchronous RAM inference template
rtl/bram_sp_pack4_i8.v           -> staged scalar-write, packed-read Conv1 weight memory
rtl/conv1d_engine_mc.v           -> external activation/weight/bias/output ports
rtl/conv1d_engine_mc_pack4_lb.v  -> pipelined Conv1 line/window-buffer packed4 engine
rtl/mac4_int8.v                  -> four-lane signed INT8 MAC with optional PIPELINE=1
rtl/gap_engine_mc.v              -> external activation/output ports
rtl/fc_engine_bram.v             -> external input/weight/bias/output ports
rtl/qhar_tiny_int8_top_mc.v      -> BRAM-backed buffers, stream fusion, cycle counters
rtl/qhar_tiny_int8_top_mc_impl.v -> serial config implementation wrapper and result hash
Conv/FC product wires            -> Vivado use_dsp hints
```

Weights remain runtime-loadable through `cfg_*`, so this implementation uses
loadable BRAM-style banks rather than fixed `$readmemh` ROMs.

## Next Hardware Step

First routed timing closure is now complete for the selected Artix-7 wrapper.
The next step is IP hardening and timing margin:

```text
1. Replace the serial implementation wrapper with a board-appropriate CSR or
   AXI-lite/stream control and load interface.
2. Expose the performance counters through that register map.
3. Add reset/control robustness tests and board-level I/O constraints.
4. Add Conv2 read/MAC staging or BRAM output registers if more timing margin is
   required beyond the current +0.780 ns routed WNS.
```
