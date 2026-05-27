# AXI Register Map

The AXI-Lite register block is `rtl/qhar_axi_lite_regs.v`. Address width is
8 bits; SoC integration should map the IP aperture to these byte offsets.

All responses are OKAY. Reads from unmapped offsets return zero. Writes to
unmapped offsets are acknowledged and ignored.

| Address | Name | R/W | Reset | Description |
| ---: | --- | --- | ---: | --- |
| `0x00` | `CTRL[0] start` | W1P | `0x0` | Write `1` to pulse `start_pulse` for one clock. Reads as `0`. Clears latched status and IRQ pending. |
| `0x00` | `CTRL[1] soft_reset` | R/W | `0x0` | Stored soft reset for stream bridges and core. Write `1` to assert, `0` to release. |
| `0x04` | `STATUS[0] done` | R | `0x0` | Latched from `core_done`. Cleared by start or reset. |
| `0x04` | `STATUS[1] output_valid` | R | `0x0` | Latched from `core_output_valid`. Cleared by start or reset. |
| `0x08` | `CLASS_OUT[2:0]` | R | `0x0` | Predicted class index. |
| `0x10` | `LOGIT0` | R | `0x0` | Class 0 signed INT8 logit sign-extended to 32 bits. |
| `0x14` | `LOGIT1` | R | `0x0` | Class 1 signed INT8 logit sign-extended to 32 bits. |
| `0x18` | `LOGIT2` | R | `0x0` | Class 2 signed INT8 logit sign-extended to 32 bits. |
| `0x1c` | `LOGIT3` | R | `0x0` | Class 3 signed INT8 logit sign-extended to 32 bits. |
| `0x20` | `LOGIT4` | R | `0x0` | Class 4 signed INT8 logit sign-extended to 32 bits. |
| `0x24` | `LOGIT5` | R | `0x0` | Class 5 signed INT8 logit sign-extended to 32 bits. |
| `0x28` | `LOGIT6` | R | `0x0` | Class 6 signed INT8 logit sign-extended to 32 bits. |
| `0x30` | `IRQ_EN[0]` | R/W | `0x0` | Enables `irq` when IRQ pending is set. |
| `0x34` | `IRQ_STATUS[0]` | R/W1C | `0x0` | Set on output valid. Write `1` to clear. |

Typical software sequence:

```text
1. Reset.
2. Load cfg targets 1..17 over the weight stream.
3. Load target 0 input over the input stream.
4. Write CTRL.start = 1.
5. Poll STATUS[1] or wait for IRQ.
6. Read CLASS_OUT and LOGIT0..LOGIT6.
```
