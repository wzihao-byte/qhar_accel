# AXI4-Stream Data Format

The current AXI wrapper has two slave stream channels: input activation stream
and static weight/bias/requant stream.

## Input Stream

| Field | Value |
| --- | --- |
| Port prefix | `s_axis_input_*` |
| `TDATA` width | 32 bits |
| Payload per accepted beat | One signed INT8 in `TDATA[7:0]` |
| `TREADY` behavior | Always ready in current wrapper |
| `TLAST` behavior | Accepted `TLAST` resets the input address counter |
| Frame length | `90 * 250 = 22500` values |
| Flatten order | Channel-major: for `c`, then for `t` |
| Padding | None in the reference flow |

Input stream writes internal `cfg_target=0`. The bridge sign-extends
`TDATA[7:0]` to the internal 32-bit config write data.

## Weight Stream

| Field | Value |
| --- | --- |
| Port prefix | `s_axis_weight_*` |
| `TDATA` width | 32 bits |
| `TID` width | 5 bits |
| Payload per accepted beat | INT8 in low byte for INT8 arrays; full 32 bits for INT32 arrays |
| `TID` meaning | Direct `cfg_target` selector |
| `TREADY` behavior | Deasserted while `s_axis_input_tvalid` is high |
| `TLAST` behavior | Accepted `TLAST` resets the weight address counter |

Each cfg target should be sent as one contiguous packet with `TID` fixed to
that target value.

## cfg_target Map

| Target | Payload | Element width | Nominal count |
| ---: | --- | --- | ---: |
| 0 | Input activation sample | INT8 low byte | 22500 |
| 1 | Stem weights | INT8 low byte | 14400 |
| 2 | Stem biases | INT32 | 32 |
| 3 | Block1 depthwise weights | INT8 low byte | 96 |
| 4 | Block1 depthwise biases | INT32 | 32 |
| 5 | Block1 pointwise weights | INT8 low byte | 1024 |
| 6 | Block1 pointwise biases | INT32 | 32 |
| 7 | Block2 depthwise weights | INT8 low byte | 96 |
| 8 | Block2 depthwise biases | INT32 | 32 |
| 9 | Block2 pointwise weights | INT8 low byte | 1536 |
| 10 | Block2 pointwise biases | INT32 | 48 |
| 11 | Block3 depthwise weights | INT8 low byte | 144 |
| 12 | Block3 depthwise biases | INT32 | 48 |
| 13 | Block3 pointwise weights | INT8 low byte | 3072 |
| 14 | Block3 pointwise biases | INT32 | 64 |
| 15 | FC weights | INT8 low byte | 448 |
| 16 | FC biases | INT32 | 7 |
| 17 | Requant and residual constants | INT32 `M`, 8-bit `S` in low byte | 28 writes |

For target 17:

```text
even cfg_addr: req_m[cfg_addr[4:1]] = cfg_wdata
odd  cfg_addr: req_s[cfg_addr[4:1]] = cfg_wdata[7:0]
```

## Output

Outputs are read through AXI-Lite, not a master AXI stream in RC1. The register
block latches:

- `CLASS_OUT`: 3-bit predicted class;
- `LOGIT0..LOGIT6`: seven signed INT8 logits sign-extended to 32 bits.

## Error Handling

The current RC1 wrapper does not expose a dedicated input-length error bit. A
short, long, or misordered packet is an integration error and should be caught
by software-side packet accounting and verification tests.
