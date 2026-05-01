# Multi-Cycle Tiny INT8 Top

This note summarizes the synthesis-friendlier Tiny INT8 RTL path added after
the expanded observable top showed real datapath preservation but excessive
one-cycle combinational work. The current version also includes the first
BRAM-port storage refactor: large tensors are accessed through explicit
addr/data ports rather than whole unpacked array ports.

## Module Responsibilities

`bram_sp.v` is the shared synchronous memory template used by the multi-cycle
top. It has a write port for configuration or stage outputs and a synchronous
read port for engines.

`conv1d_engine_mc.v` computes channel-major flattened Conv1D outputs through
external activation, weight, bias, and output addr/data ports. It preserves
these address formulas:
`act_mem[in_ch * T_LEN + t]`,
`weight_mem[(out_ch * C_IN + in_ch) * K + k]`, and
`out_acc_mem[out_ch * T_LEN + t]`.

`requantize_pipe.v` implements the existing quantization contract
`sat_int8((acc_int32 * M) >>> S)` as four registered stages: input latch,
signed multiply, arithmetic shift, and INT8 saturation. It uses
`in_valid/in_ready` and `out_valid/out_ready`.

`relu_vec.v` is a combinational packed-vector INT8 ReLU helper. The MC top uses
one lane after each requantized Conv1D output.

`gap_engine_mc.v` sums each channel over time and divides by `T_LEN` through
external activation and output addr/data ports. The top saturates the resulting
INT32 average to INT8 before FC.

`fc_engine_bram.v` computes the fully connected logits through external input,
weight, bias, and output addr/data ports.

`qhar_tiny_int8_top_mc.v` sequences Conv1, requant/ReLU, Conv2, requant/ReLU,
GAP, FC, and argmax with explicit BRAM-style buffers between stages. The cfg
write path loads inputs, weights, biases, and requantization constants without
AXI or board-specific interfaces.

`qhar_tiny_int8_top_mc_synth.v` is the synthesis wrapper. Its defaults match
the project TinyCSIConvNet shape: `90 -> 16` with `k=5`, `16 -> 32` with
`k=3`, GAP over `T=250`, and `FC(32 -> 7)`.

## FSM Overview

The MC top uses these states:

```text
S_IDLE -> S_CONV1_PREP -> S_CONV1_RUN -> S_CONV1_POST_*
       -> S_CONV2_PREP -> S_CONV2_RUN -> S_CONV2_POST_*
       -> S_GAP_PREP -> S_GAP_RUN -> S_GAP_POST_*
       -> S_FC_PREP -> S_FC_RUN -> S_ARG_* -> S_DONE
```

`S_CONV*_RUN` delegates accumulation to `conv1d_engine_mc`. `S_CONV*_POST_*`
streams each INT32 accumulator from BRAM through `requantize_pipe`, applies
ReLU, and writes INT8 activations to the next BRAM. `S_GAP_POST_*` converts
GAP averages to INT8, `S_FC_RUN` delegates logits to `fc_engine_bram`, and
`S_ARG_*` records final logits and `class_out`.

## Latency Expectations

For one Conv1D layer in the BRAM-port version, the main run latency is
approximately:

```text
C_OUT * T_LEN * (3 * C_IN * K + small FSM overhead)
```

Each Conv post-processing stage adds roughly:

```text
C_OUT * T_LEN + 4 pipeline cycles
```

GAP latency is approximately:

```text
3 * C_IN * T_LEN
```

FC latency is approximately:

```text
NUM_CLASSES * (3 * C2 + small FSM overhead)
```

The top-level latency is the sum of these stages plus a small number of FSM
transition cycles and configuration writes.

## Assumptions

The first MC top is correctness-first. It uses stage-local BRAM-style memories
and a simple cfg write port, not AXI, DDR, or board-specific control. `PAR_OUT`
and `PAR_MAC` remain as interface-stability parameters, but the current
BRAM-port engines conservatively process one tap per issue/wait/consume
sequence. Throughput can be recovered later with dual-port/banked memories and
scheduled multi-lane reads.

The GAP engine implements average-over-time (`sum / T_LEN`) and then the top
saturates the average to INT8 before FC. This differs from the earlier expanded
debug top, where GAP used a separate requantization constant after summing.
The new testbench computes its golden reference according to the MC GAP
semantics while preserving the Conv requantization contract exactly.

## Full-Size Synthesis Evidence

The full-size wrapper `qhar_tiny_int8_top_mc_synth` was synthesized before the
BRAM-port storage refactor far enough to complete `synth_design` in Vivado
2025.2 for `xc7a35tcpg236-1`. The run completed with `0 errors`, `0 critical
warnings`, and `72 warnings`; elapsed synthesis time was 2:20:57 and peak
memory was about 17.05 GB.

The key result is that the datapath is now observable and preserved, but the
current storage style is not area-feasible. The synthesis log reported:

| Item | Count |
| --- | ---: |
| Top-level cell area | 1,747,513 |
| LUT primitives | 711,248 |
| FF primitives | 723,646 |
| DSP48E1 | 17 |
| MUXF7 + MUXF8 | 310,730 |

Formal post-synthesis utilization and timing reports were not generated for
that run because Vivado spent a long time preparing the oversized netlist for
reporting after `synth_design` had already answered the main question. The
checked RTL now contains the first storage refactor that maps weights,
activations, and intermediate tensors to BRAM-style memories with explicit
read ports. The next step is rerunning Icarus simulation and Vivado synthesis
on the refactored RTL.
