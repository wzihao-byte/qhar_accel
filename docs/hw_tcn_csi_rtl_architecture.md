# HWTcnCSI RTL Architecture Plan

This document defines the RTL architecture direction for turning HWTcnCSI into
a board-agnostic edge-AI IP proposal for WiFi CSI human activity recognition.
The goal is not to depend on a specific FPGA board or chip vendor subsystem.
The near-term evidence target is simulation correctness, reproducible
fixed-point behavior, and Vivado synthesis/performance reports.

## Product Boundary

The intended deliverable is an IP design package, not a finished chip:

- quantized HWTcnCSI model artifacts and layer metadata
- synthesizable RTL for INT8 inference
- deterministic testbenches and golden vectors
- Vivado batch synthesis reports for area, timing, and estimated throughput
- integration notes for future SoC/FPGA owners

The design should avoid AXI, DDR controllers, board clocks, pin assignments,
camera pipelines, WiFi radio capture hardware, and vendor board presets in the
core RTL. Those are integration-shell concerns for a customer or later FPGA
demo. The IP core boundary should be a generic clock/reset/start interface,
runtime configuration writes, optional external memory-style read ports, and
observable logits/class output.

## Model Target

The HWTcnCSI model shape used by the current UT-HAR workflow is:

```text
Input [1, 90, 250]
Stem Conv1D:        90 -> 32, kernel=5, dilation=1
Block1 depthwise:   32 -> 32, kernel=3, dilation=1, groups=32
Block1 pointwise:   32 -> 32, kernel=1
Block1 residual:    block1_pw + stem
Block2 depthwise:   32 -> 32, kernel=3, dilation=2, groups=32
Block2 pointwise:   32 -> 48, kernel=1
Block3 depthwise:   48 -> 48, kernel=3, dilation=4, groups=48
Block3 pointwise:   48 -> 64, kernel=1
GAP over time:      64 x 250 -> 64
FC:                 64 -> 7
Argmax:             7 logits -> class id
```

The measured software reference for this shape is:

| Item | Value |
| --- | ---: |
| Trainable parameters | 21,111 |
| Total MACs per inference | 5,092,448 |
| Stem MACs | 3,600,000 |
| Depthwise MACs total | 84,000 |
| Pointwise MACs total | 1,408,000 |
| FC MACs | 448 |
| UT-HAR FP32 test accuracy | 0.8800 |
| UT-HAR INT8 PTQ test accuracy | 0.8820 |
| FP32/INT8 prediction agreement | 0.9820 |

The stem is the dominant cost. The depthwise layers provide temporal context
at low MAC cost, and the pointwise layers perform most of the channel mixing.

## Fixed-Point Contract

The RTL contract is the same as the existing TinyCSIConvNet INT8 path:

```text
activation_int8 x weight_int8 -> product_int16
sum(product_int16) + bias_int32 -> accumulator_int32
accumulator_int32 -> multiplier/shift requantize -> activation_int8
ReLU clamps negative INT8 values to zero
```

The exported hardware formula is:

```text
y_int8 = sat_int8(((acc_int32 * M) + 2^(S-1)) >>> S)
```

HWTcnCSI adds one scale-aligned residual operation:

```text
y_int8 = sat_int8((((left_int8  * M_left)  + 2^(S_left-1))  >>> S_left) +
                  (((right_int8 * M_right) + 2^(S_right-1)) >>> S_right))
```

The new `residual_add_requant_int8` module implements this primitive. For the
current model it is used for `block1_pw + stem`, with constants exported as
`block1_pw_to_block1_residual` and `stem_to_block1_residual`.

The Python HWTcnCSI golden model supports three modes. The `float` mode
preserves the original PTQ reference used for the reported INT8 accuracy.
The `hardware` mode uses exported integer M/S fields for every HWTcnCSI layer
boundary with a plain arithmetic right shift, matching an unrounded RTL
contract. The `hardware_round` mode adds `2^(S-1)` before the arithmetic
right shift on every layer boundary and on each branch of
`residual_add_requant_int8`, matching the rounded RTL contract that the
current `hw_tcn_csi_top_mc` and `requantize_pipe` / `requantize` modules
implement when `ROUND != 0`.

Current UT-HAR check (500-sample test split):

| Requant mode | Accuracy | Macro-F1 | FP32 agreement | Purpose |
| --- | ---: | ---: | ---: | --- |
| `float` | 0.8820 | 0.8519 | 0.9820 | Accuracy reference |
| `hardware` | 0.7980 | 0.7602 | 0.8900 | Unrounded right-shift contract (legacy) |
| `hardware_round` | 0.8820 | 0.8519 | 0.9820 | Rounded right-shift contract (current RTL) |

The rounded contract closes the 8.4 percentage point accuracy gap against
the float-mode PTQ reference. Sample-level predictions are identical to
`float` on all 500 test samples; one sample differs by a single INT8 logit
value, well inside the argmax margin. The HWTcnCSI evidence package should
quote `hardware_round` as the RTL accuracy reference, and `hardware` is
retained only for historical comparison.

## Proposed RTL Dataflow

The HWTcnCSI top should be a sequenced, multi-cycle datapath:

```text
cfg load
  -> input activation buffer
  -> stem Conv1D engine
  -> requantize_pipe + ReLU
  -> activation buffer A

  -> block1 depthwise dilated Conv1D engine
  -> requantize_pipe
  -> block1 pointwise Conv1D engine
  -> requantize_pipe
  -> residual_add_requant_int8 with stem buffer
  -> ReLU
  -> activation buffer B

  -> block2 depthwise dilated Conv1D engine
  -> requantize_pipe
  -> block2 pointwise Conv1D engine
  -> requantize_pipe + ReLU
  -> activation buffer A

  -> block3 depthwise dilated Conv1D engine
  -> requantize_pipe
  -> block3 pointwise Conv1D engine
  -> requantize_pipe + ReLU
  -> streaming GAP
  -> FC engine
  -> argmax/logits
```

The initial implementation should reuse existing concepts from
`qhar_tiny_int8_top_mc`: runtime-loadable memories, BRAM-style narrow ports,
shared `requantize_pipe`, activation ping-pong storage, and an observable
synthesis wrapper.

### Architecture diagrams

Three views of the IP, each answering a different question for an
evaluator:

**Figure A &mdash; module hierarchy and bus map.** Structural view of
`hw_tcn_csi_top_axi` (the synthesizable IP boundary) and its inner
`hw_tcn_csi_top_mc_seq`. The IP itself contains three AXI shell
submodules (`u_regs` = `qhar_axi_lite_regs`, `u_input_stream` =
`qhar_axi_stream_in`, `u_weight_stream` = `qhar_axi_stream_weight`) plus
`u_core` = `hw_tcn_csi_top_mc_seq`. The dashed `qhar_axis_tid_injector`
block is an **external** block-design helper used because plain AXI DMA
masters cannot drive AXIS `TID` per packet on their own; it lives in
`scripts/build_block_design.tcl`, not inside the IP. Inside `u_core`:
the FSM controller, eight engine instances (`u_stem` =
`conv1d_engine_mc`, three depthwise, three pointwise, `u_b1_res` =
`residual_add_requant_int8`, the inline `gap_state` FSM, and `u_fc` =
`fc_engine_bram`), nine `requantize` instances directly after each
compute output (`u_stem_req`, six block dw/pw, `u_gap_req`, `u_fc_req`),
plus three additional rescale-only `requantize` instances inside the
WALK FSM stages (`u_b1_relu_req`, `u_b2_relu_req`, `u_b3_relu_req`,
12 total), and the BRAM / register-file hierarchy. Data buses
are annotated with widths; FSM start/done handshakes are drawn as
dashed orange control wires.

![Module hierarchy and bus map](assets/qhar_chip_architecture.svg)

**Figure B &mdash; per-engine fixed-point datapath microarchitecture.**
Zooms into one compute engine and the `requantize` block that follows it.
Shows pipeline register boundaries (R0..R4), the INT8&times;INT8 signed
multiplier, the INT32 accumulator with bias add, the rounded
`((acc &middot; M) + 2^(S-1)) >>> S` requantization, ReLU clamp, and
write-back to the activation BRAM. The lower-right panel breaks out
`residual_add_requant_int8`, the dual-branch variant used for the block1
residual add (left = `block1_pw_to_block1_residual`, right =
`stem_to_block1_residual`).

![Per-engine fixed-point datapath microarchitecture](assets/qhar_datapath.svg)

**Figure C &mdash; one-inference timing and handshake.** Waveform showing
the FSM state advancing through all 15 states, the per-engine
`start`/`done` one-cycle pulses, the `output_valid` / `core_done` latch at
the end, and the resulting AXI-Lite `STATUS` register transition. Stage
widths illustrate ordering only; engine cycle counts are accumulator-
length dependent and not drawn to literal scale. Orange bands mark the
`*_WALK` residual / ReLU reconciliation stages.

![One-inference FSM and handshake timing](assets/qhar_timing.svg)

## Module Plan

| Module | Status | Purpose |
| --- | --- | --- |
| `requantize_pipe` | exists | Shared layer-boundary INT32-to-INT8 pipeline |
| `relu_vec` / local ReLU | exists | Clamp signed INT8 activations |
| `residual_add_requant_int8` | exists | Scale-align and add HWTcnCSI residual branches |
| `conv1d_engine_mc_pack4_lb` | exists | Candidate stem engine with packed MAC lanes |
| `depthwise_conv1d` | exists, unit-test style | Correctness reference for dilated depthwise Conv1D |
| `pointwise_conv1d` | exists, unit-test style | Correctness reference for 1x1 Conv1D |
| `depthwise_conv1d_engine_mc` | exists | BRAM-port multi-cycle dilated depthwise engine |
| `pointwise_conv1d_engine_mc` | exists | BRAM-port multi-cycle 1x1 channel mixer |
| `hw_tcn_csi_top_mc` | functional first cut | Runtime-loadable full HWTcnCSI top for end-to-end golden-vector closure |
| `hw_tcn_csi_top_mc_seq` | exists | Sequenced BRAM-engine HWTcnCSI top used by current synthesis and AXI shell |
| `hw_tcn_csi_top_mc_seq_synth` / `impl` | exists | Observable synthesis/implementation entries for Vivado PPA runs |
| `hw_tcn_csi_top_axi` | exists | AXI4-Lite + AXI4-Stream integration shell around the sequenced top |

The unit-test-style `depthwise_conv1d` and `pointwise_conv1d` modules should
remain as arithmetic references. The synthesis path should use BRAM-port
engines so Vivado does not infer large unpacked array fabrics.

## Memory And Configuration

Keep the same generic configuration style as the Tiny INT8 top:

```text
cfg_we
cfg_target
cfg_addr
cfg_wdata
```

Recommended target map:

| Target | Payload |
| ---: | --- |
| 0 | input activation samples |
| 1 | stem weights |
| 2 | stem biases |
| 3 | block1 depthwise weights |
| 4 | block1 depthwise biases |
| 5 | block1 pointwise weights |
| 6 | block1 pointwise biases |
| 7 | block2 depthwise weights |
| 8 | block2 depthwise biases |
| 9 | block2 pointwise weights |
| 10 | block2 pointwise biases |
| 11 | block3 depthwise weights |
| 12 | block3 depthwise biases |
| 13 | block3 pointwise weights |
| 14 | block3 pointwise biases |
| 15 | FC weights |
| 16 | FC biases |
| 17 | requant/residual constants |

If the existing 3-bit `cfg_target` is too narrow, the HWTcnCSI top should
introduce a wider target field instead of overloading address ranges. That
keeps testbenches and future host drivers readable.

Activation storage:

- input/stem output must be retained until block1 residual completes
- one ping-pong buffer can alternate block outputs after block1
- GAP can be streamed from block3 ReLU output to avoid storing the final 64x250
  activation map twice

Weight storage:

- stem weights are the largest array: 32 x 90 x 5 = 14,400 INT8 values
- pointwise weights are next: 32x32, 48x32, and 64x48
- depthwise weights are tiny and can use distributed RAM or registers
- all weights should remain runtime-loadable for IP flexibility

## Performance Model

First-order throughput is bounded by total MAC count divided by parallel MAC
lanes. This ignores controller overhead and synchronous memory bubbles, so it
is an optimistic planning number:

| Parallel MAC lanes | MAC cycles | Latency at 100 MHz | Inferences/s at 100 MHz |
| ---: | ---: | ---: | ---: |
| 4 | 1,273,112 | 12.73 ms | 78.5 |
| 8 | 636,556 | 6.37 ms | 157.1 |
| 16 | 318,278 | 3.18 ms | 314.2 |

The first Vivado architecture target should be correctness plus credible area
control, not peak throughput. A practical first synthesis goal is:

- no full activation/weight unpacked arrays across module boundaries
- BRAM or distributed RAM inferred for large memories
- observable output ports prevent datapath pruning
- synthesis completes for at least one generic Xilinx part
- timing report exists at a stated clock period even if WNS is negative

After that, improve throughput with lane packing, extra pipeline stages, and
banked reads.

## Verification Milestones

1. Primitive RTL checks
   - `sat_int8`, `requantize`, `requantize_pipe`
   - `residual_add_requant_int8`
   - depthwise and pointwise arithmetic references

2. Python export alignment
   - export HWTcnCSI weights, biases, M/S constants, and layer-boundary tensors
   - use HWTcnCSI `hardware` requant mode for bit-exact RTL comparison

3. Block integration checks
   - stem Conv1D + requant/ReLU against exported vectors
   - done: block1 depthwise + pointwise + residual/ReLU against exported vectors
   - done: block2/block3 depthwise-pointwise pairs against exported vectors
   - GAP + FC + argmax against exported vectors

4. Full top simulation
   - done: runtime-loadable functional `hw_tcn_csi_top_mc`
   - done: four UT-HAR sample vectors with exact INT8 logit/class match
   - done: sequenced BRAM-engine `hw_tcn_csi_top_mc_seq`
   - done: AXI shell `hw_tcn_csi_top_axi`

5. Vivado evidence
   - done: sequenced synthesis and implementation wrappers
   - done: COST and PERF profiles on 35T and S25 parts
   - done: routed COST timing-clean at 50 MHz on both measured parts
   - retained: PERF 100 MHz reports as non-timing-clean comparison data

## Commercial IP Evidence Package

For a company evaluating this as an edge AI chip IP proposal, the package
should answer four questions:

- Accuracy: UT-HAR FP32 and INT8 metrics, including confusion matrix and
  prediction agreement.
- Correctness: bit-exact or clearly bounded Python-vs-RTL layer comparisons.
- Cost: Vivado resource reports for named profiles and target clock periods.
- Integratability: clean RTL interfaces, no board-only assumptions, runtime
  loadable weights, and explicit limitations.

The strongest near-term sales story is not "finished chip." It is "verified
hardware-aware CSI-HAR inference IP with a reproducible RTL evidence trail."

## Current Status

The original HWTcnCSI RTL closure sequence has reached the Phase 4/5 evidence
stage:

1. Add HWTcnCSI-specific vector/weight export for all layers. Done:
   `scripts/run_export_hw_tcn_vectors.ps1` writes `tb/vectors/hw_tcn_csi`.
2. Add HWTcnCSI integer M/S mode. Done:
   `python.golden_int8 --requant_mode hardware_round`.
3. Implement BRAM-port `depthwise_conv1d_engine_mc`. Done.
4. Implement BRAM-port `pointwise_conv1d_engine_mc`. Done.
5. Build HWTcnCSI block-level tests for block1, block2, and block3. Done:
   `tb_hw_tcn_csi_block.v` reports zero mismatches for all four exported samples.
6. Assemble `hw_tcn_csi_top_mc`. First functional closure done:
   `tb_hw_tcn_csi_top_mc.v` passes four exported samples.
7. Assemble the sequenced synthesis-oriented top. Done:
   `hw_tcn_csi_top_mc_seq` is regression-tested and is the basis for current
   Vivado PPA evidence.
8. Add the AXI shell. Done:
   `hw_tcn_csi_top_axi` wraps AXI4-Lite control/status and AXI4-Stream input
   and weight loading.
9. Package Phase 5 documentation. In progress:
   `ip_interface_spec.md`, `risk_and_limitations.md`, and
   `commercial_summary.md` document the evaluation boundary.
