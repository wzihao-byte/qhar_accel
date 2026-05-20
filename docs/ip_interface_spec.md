# Q-HAR-Accel IP Interface Specification

This document describes the current HWTcnCSI AXI shell implemented by
`rtl/hw_tcn_csi_top_axi.v`. It is an integration-facing wrapper around the
sequenced HWTcnCSI core, not a board-specific reference design.

## Top-Level Interface

The AXI wrapper exposes:

- one clock and active-high reset: `clk`, `rst`
- one AXI4-Lite slave for control, status, class, logits, and interrupt state
- one AXI4-Stream slave for input activation samples
- one AXI4-Stream slave for static weights, biases, and requant parameters
- one level interrupt output: `irq`

The wrapper instantiates three interface blocks:

| Block | RTL | Purpose |
| --- | --- | --- |
| AXI4-Lite registers | `qhar_axi_lite_regs.v` | Start/reset, status, class/logit reads, IRQ enable/status |
| Input stream bridge | `qhar_axi_stream_in.v` | Loads one INT8 activation stream into cfg target 0 |
| Weight stream bridge | `qhar_axi_stream_weight.v` | Loads cfg targets selected by AXI stream `TID` |

`rst` resets the register block, stream bridges, and core. The AXI-Lite
`CTRL.soft_reset` bit resets only the stream bridges and core through
`core_rst = rst || soft_reset`; it does not reset the AXI-Lite register block.

## AXI4-Lite Register Map

The implemented AXI-Lite address width is 8 bits. Wider interconnect address
decoding should map the IP register aperture to these byte offsets.

All AXI-Lite responses are `OKAY` (`2'b00`). Reads from unmapped offsets return
zero. Writes to unmapped offsets are acknowledged and ignored. Writable
registers check `WSTRB[0]`; other byte lanes have no effect for current
control bits.

| Offset | Name | Access | Reset | Bits | Description |
| ---: | --- | --- | ---: | --- | --- |
| `0x00` | `CTRL` | RW/W1P | `0x00000000` | `[0] start` | Write `1` to pulse `start_pulse` for one `clk` cycle. Reads always return `0` for bit 0. Starting clears latched `STATUS` and `IRQ_STATUS`. |
| `0x00` | `CTRL` | RW | `0x00000000` | `[1] soft_reset` | Stored soft reset bit. When written as `1`, resets the stream bridges and core and clears latched `STATUS` and `IRQ_STATUS`. Write `0` to release the core. |
| `0x04` | `STATUS` | RO | `0x00000000` | `[0] done` | Latched from `core_done` when the core reports progress. Cleared by start or soft reset. |
| `0x04` | `STATUS` | RO | `0x00000000` | `[1] output_valid` | Latched from `core_output_valid`. Cleared by start or soft reset. |
| `0x08` | `CLASS_OUT` | RO | `0x00000000` | `[2:0] class` | Latched 3-bit class ID from the core. |
| `0x10` | `LOGIT0` | RO | `0x00000000` | `[31:0] logit0` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x14` | `LOGIT1` | RO | `0x00000000` | `[31:0] logit1` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x18` | `LOGIT2` | RO | `0x00000000` | `[31:0] logit2` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x1c` | `LOGIT3` | RO | `0x00000000` | `[31:0] logit3` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x20` | `LOGIT4` | RO | `0x00000000` | `[31:0] logit4` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x24` | `LOGIT5` | RO | `0x00000000` | `[31:0] logit5` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x28` | `LOGIT6` | RO | `0x00000000` | `[31:0] logit6` | Latched signed INT8 logit sign-extended to 32 bits. |
| `0x30` | `IRQ_EN` | RW | `0x00000000` | `[0] enable` | Enables level interrupt output when `IRQ_STATUS[0]` is set. |
| `0x34` | `IRQ_STATUS` | RW1C | `0x00000000` | `[0] pending` | Set when `core_output_valid` latches a result. Write `1` to clear. |

The interrupt output is:

```text
irq = IRQ_EN[0] && IRQ_STATUS[0]
```

## AXI4-Stream Input Channel

The input stream bridge writes one INT8 activation per accepted beat into
cfg target 0. In `hw_tcn_csi_top_axi.v`, this bridge is always ready.

| Signal | Width | Direction | Meaning |
| --- | ---: | --- | --- |
| `s_axis_input_tdata` | 32 | input | Only `tdata[7:0]` is used. It is sign-extended to `cfg_wdata[31:0]`. |
| `s_axis_input_tvalid` | 1 | input | Beat valid. |
| `s_axis_input_tready` | 1 | output | Always `1` in the current AXI wrapper. |
| `s_axis_input_tlast` | 1 | input | Resets the bridge address counter after the accepted beat. |

For each accepted beat:

```text
cfg_we     = 1
cfg_target = 0
cfg_addr   = current input stream address
cfg_wdata  = sign_extend(s_axis_input_tdata[7:0])
```

If `TLAST` is asserted, the next input packet starts at address 0. Otherwise
the address increments by one. The expected HWTcnCSI input packet is
`90 * 250 = 22500` signed INT8 values in channel/time memory order matching
the exported vector layout.

## AXI4-Stream Weight Channel

The weight stream bridge writes static model state and requant parameters. It
uses AXI stream `TID` as the existing `cfg_target` field. There is no `TUSER`
port in the current RTL.

| Signal | Width | Direction | Meaning |
| --- | ---: | --- | --- |
| `s_axis_weight_tdata` | 32 | input | Full 32-bit payload forwarded to `cfg_wdata`. INT8 memories consume the low byte; INT32 memories consume the full word. |
| `s_axis_weight_tid` | 5 | input | Direct cfg target selector. |
| `s_axis_weight_tvalid` | 1 | input | Beat valid. |
| `s_axis_weight_tready` | 1 | output | Deasserted whenever `s_axis_input_tvalid` is high. |
| `s_axis_weight_tlast` | 1 | input | Resets the bridge address counter after the accepted beat. |

For each accepted beat:

```text
cfg_we     = 1
cfg_target = s_axis_weight_tid
cfg_addr   = current weight stream address
cfg_wdata  = s_axis_weight_tdata
```

`TLAST` terminates the packet for the current target and resets the shared
weight address counter to zero. Send each cfg target as one contiguous packet.
Do not drive input and weight streams concurrently; the wrapper gives input
traffic priority.

## Configuration Target Map

The `cfg_target` map is defined in `rtl/hw_tcn_csi_top_mc_seq.v` and matched
by the AXI shell.

| Target | Payload | Element width | Nominal element count |
| ---: | --- | --- | ---: |
| 0 | Input activation sample | INT8 in low byte | 22500 |
| 1 | Stem weights | INT8 in low byte | 14400 |
| 2 | Stem biases | INT32 | 32 |
| 3 | Block1 depthwise weights | INT8 in low byte | 96 |
| 4 | Block1 depthwise biases | INT32 | 32 |
| 5 | Block1 pointwise weights | INT8 in low byte | 1024 |
| 6 | Block1 pointwise biases | INT32 | 32 |
| 7 | Block2 depthwise weights | INT8 in low byte | 96 |
| 8 | Block2 depthwise biases | INT32 | 32 |
| 9 | Block2 pointwise weights | INT8 in low byte | 1536 |
| 10 | Block2 pointwise biases | INT32 | 48 |
| 11 | Block3 depthwise weights | INT8 in low byte | 144 |
| 12 | Block3 depthwise biases | INT32 | 48 |
| 13 | Block3 pointwise weights | INT8 in low byte | 3072 |
| 14 | Block3 pointwise biases | INT32 | 64 |
| 15 | FC weights | INT8 in low byte | 448 |
| 16 | FC biases | INT32 | 7 |
| 17 | Requant and residual constants | INT32 `M`, 8-bit `S` in low byte | 28 writes |

For target 17, `cfg_addr[4:1]` selects one of 14 requant boundaries and
`cfg_addr[0]` selects the field:

```text
even cfg_addr: req_m[cfg_addr[4:1]] = cfg_wdata
odd  cfg_addr: req_s[cfg_addr[4:1]] = cfg_wdata[7:0]
```

The current boundary order is:

| Index | Boundary |
| ---: | --- |
| 0 | stem |
| 1 | block1 depthwise |
| 2 | block1 pointwise |
| 3 | block1 residual left branch |
| 4 | block1 residual right branch |
| 5 | block1 ReLU output |
| 6 | block2 depthwise |
| 7 | block2 pointwise |
| 8 | block2 ReLU output |
| 9 | block3 depthwise |
| 10 | block3 pointwise |
| 11 | block3 ReLU output |
| 12 | GAP |
| 13 | FC/logits |

## Typical Inference Sequence

```text
1. Assert external rst, then deassert rst.
2. Optionally write CTRL.soft_reset = 1, then CTRL.soft_reset = 0.
3. Load static targets 1..17 over the weight stream. Each target is one
   TLAST-terminated packet with TID set to the target number.
4. Load one input sample over the input stream. The last input beat asserts
   TLAST.
5. Write CTRL.start = 1.
6. Poll STATUS[0] or wait for irq when IRQ_EN[0] is set.
7. Read CLASS_OUT and LOGIT0..LOGIT6.
8. For the next sample, load target 0 again and write CTRL.start = 1.
```

The wrapper latches `CLASS_OUT`, logits, status, and IRQ pending until the next
start, soft reset, or external reset.

## Timing Sketches

AXI-Lite start and result latch:

```text
clk             __/--\__/--\__/--\__/--\__/--\__/--\__
AXI write CTRL       [ start bit accepted ]
start_pulse          ____/----\_________________________
core_output_valid    ______________________/----\_______
STATUS[1]            ______________________/------------ latched
IRQ_STATUS[0]        ______________________/------------ latched
irq                  asserted when IRQ_EN[0] is also 1
```

Stream packet address behavior:

```text
beat accepted     0     1     2     ...     N
cfg_addr          0     1     2     ...     N
TLAST             0     0     0     ...     1
next packet addr  0
```

## SoC Integration Notes

A typical SoC integration maps the AXI-Lite slave behind a processor AXI
master, for example at `0x4000_0000`, and connects DMA stream outputs to the
input and weight stream slaves. The IP does not include a DMA engine, DDR
controller, cache maintenance logic, or software driver.

Use the same clock for AXI-Lite, AXI-Stream bridges, and the core. The current
Phase 4 evidence package quotes timing-clean COST operation at 50 MHz; higher
clocks require a separate timing closure effort.
