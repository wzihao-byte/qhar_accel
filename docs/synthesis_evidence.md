# Synthesis Evidence

This note records the latest Vivado evidence for the full-size multi-cycle
Tiny INT8 synthesis top. The numeric run below is the pre-BRAM-refactor
baseline; it diagnosed the FF/MUX storage explosion that the current RTL is
intended to fix.

## Run Summary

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

The synthesis report embedded in `reports/synthesis/vivado_synth.log` shows:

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

The current BRAM-port RTL uses a more conservative issue/wait/consume schedule
for synchronous memories. Its first-order full-size estimate is about 6.9 M
cycles per inference before configuration writes. That latency increase is
intentional for this step; the immediate goal is proving BRAM inference and
area feasibility before reintroducing wider scheduled read lanes.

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

## Current BRAM-Port Refactor

The checked RTL now includes the first storage fix:

```text
rtl/bram_sp.v               -> shared synchronous RAM inference template
rtl/conv1d_engine_mc.v      -> external activation/weight/bias/output ports
rtl/gap_engine_mc.v         -> external activation/output ports
rtl/fc_engine_bram.v        -> external input/weight/bias/output ports
rtl/qhar_tiny_int8_top_mc.v -> BRAM-backed stage buffers and cfg-write routing
Conv/FC product wires       -> Vivado use_dsp hints
```

Weights remain runtime-loadable through `cfg_*`, so this implementation uses
loadable BRAM-style banks rather than fixed `$readmemh` ROMs.

## Next Hardware Step

Validate the storage refactor:

```text
scripts/run_iverilog.ps1
synth_design
report_utilization
report_timing_summary
```

Only then should implementation (`opt_design`, `place_design`, `route_design`)
be considered. If the refactor brings utilization into range, the next
optimization should recover throughput with dual-port/banked memories,
ping-pong activation buffers, and scheduled multi-lane reads while auditing
that Vivado honors the existing DSP hints on the MAC products.
