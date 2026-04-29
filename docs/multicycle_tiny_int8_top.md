# Multi-Cycle Tiny INT8 Top

This note summarizes the synthesis-friendlier Tiny INT8 RTL path added after
the expanded observable top showed real datapath preservation but excessive
one-cycle combinational work.

## Module Responsibilities

`conv1d_engine_mc.v` computes channel-major flattened Conv1D outputs with a
small reusable set of MAC lanes. It preserves these address formulas:
`act_mem[in_ch * T_LEN + t]`,
`weight_mem[(out_ch * C_IN + in_ch) * K + k]`, and
`out_acc_mem[out_ch * T_LEN + t]`.

`requantize_pipe.v` implements the existing quantization contract
`sat_int8((acc_int32 * M) >>> S)` as four registered stages: input latch,
signed multiply, arithmetic shift, and INT8 saturation. It uses
`in_valid/in_ready` and `out_valid/out_ready`.

`relu_vec.v` is a combinational packed-vector INT8 ReLU helper. The MC top uses
one lane after each requantized Conv1D output.

`gap_engine_mc.v` sums each channel over time and divides by `T_LEN`, one
channel/time element per cycle. The top saturates the resulting INT32 average
to INT8 before FC.

`qhar_tiny_int8_top_mc.v` sequences Conv1, requant/ReLU, Conv2, requant/ReLU,
GAP, FC, and argmax with explicit buffers between stages. The cfg write path
loads inputs, weights, biases, and requantization constants without AXI or
board-specific interfaces.

`qhar_tiny_int8_top_mc_synth.v` is the synthesis wrapper. Its defaults match
the project TinyCSIConvNet shape: `90 -> 16` with `k=5`, `16 -> 32` with
`k=3`, GAP over `T=250`, and `FC(32 -> 7)`.

## FSM Overview

The MC top uses these states:

```text
S_IDLE -> S_LOAD_CFG -> S_CONV1_PREP -> S_CONV1_RUN -> S_CONV1_POST
       -> S_CONV2_PREP -> S_CONV2_RUN -> S_CONV2_POST
       -> S_GAP_PREP -> S_GAP_RUN -> S_FC_PREP -> S_FC_RUN
       -> S_ARGMAX -> S_DONE
```

`S_CONV*_RUN` delegates accumulation to `conv1d_engine_mc`. `S_CONV*_POST`
streams each INT32 accumulator through `requantize_pipe` and then `relu_vec`.
`S_FC_PREP` converts GAP averages to INT8, `S_FC_RUN` delegates logits to the
existing `fc_engine`, and `S_ARGMAX` records final logits and `class_out`.

## Latency Expectations

For one Conv1D layer, the main run latency is approximately:

```text
C_OUT * T_LEN * ceil((C_IN * K) / PAR_MAC)
```

Each Conv post-processing stage adds roughly:

```text
C_OUT * T_LEN + 4 pipeline cycles
```

GAP latency is approximately:

```text
C_IN * T_LEN
```

FC latency is approximately:

```text
NUM_CLASSES * C2
```

The top-level latency is the sum of these stages plus a small number of FSM
transition cycles and configuration writes.

## Assumptions

The first MC top is correctness-first. It uses static internal memories and a
simple cfg write port, not AXI, DDR, or board-specific control. `PAR_OUT` is
present for interface stability but this implementation processes one output
element at a time; `PAR_MAC` controls MAC reuse within that output element.

The GAP engine implements average-over-time (`sum / T_LEN`) and then the top
saturates the average to INT8 before FC. This differs from the earlier expanded
debug top, where GAP used a separate requantization constant after summing.
The new testbench computes its golden reference according to the MC GAP
semantics while preserving the Conv requantization contract exactly.

## Full-Size Synthesis Evidence

The full-size wrapper `qhar_tiny_int8_top_mc_synth` has been synthesized far
enough to complete `synth_design` in Vivado 2025.2 for
`xc7a35tcpg236-1`. The run completed with `0 errors`, `0 critical warnings`,
and `72 warnings`; elapsed synthesis time was 2:20:57 and peak memory was about
17.05 GB.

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
this run because Vivado spent a long time preparing the oversized netlist for
reporting after `synth_design` had already answered the main question. The
next step is not implementation; it is a storage refactor that maps weights,
activations, and intermediate tensors to BRAM/ROM-style memories with explicit
read ports.
