# INT8 Quantization

Q-HAR-Accel uses symmetric INT8 quantization with zero point fixed at 0. The
hardware contract is:

- INT8 activations;
- INT8 weights;
- INT32 biases;
- INT32 accumulators;
- signed multiplier-shift requantization back to INT8;
- signed saturation to `[-128, 127]`.

For HWTcnCSI, the active RTL-matching mode is `hardware_round`:

```text
sat_int8(((acc_int32 * M) + 2^(S-1)) >>> S)
```

The unrounded `hardware` mode is retained for historical comparison only. The
`float` mode is a software reference and is not the RTL arithmetic contract.

Primary implementation references:

- `python/quantize_ptq.py`
- `python/golden_int8.py`
- `rtl/requantize.v`
- `rtl/requantize_pipe.v`
- `rtl/residual_add_requant_int8.v`
- `docs/quantization.md`

The exported HWTcnCSI vectors and `cfg_target=17` requant constants are
described in `docs/GOLDEN_VECTOR_FORMAT.md` and `docs/AXIS_DATA_FORMAT.md`.
