# PERF Baseline Freeze (`v_perf_baseline`)

This is the reference snapshot that all subsequent Track B (cost-down) work
must remain bit-exact against, until an intentional, documented change is
made. It captures the state of `qhar_tiny_int8_top_mc_impl` on the May 4,
2026 packed4/window-buffer Conv1 result.

## Source revision

```text
HEAD before B1:  3e0a1e0  Add packed4 Conv1 window buffer
top:             rtl/qhar_tiny_int8_top_mc.v       (PAR_MAC = 4 default)
impl wrapper:    rtl/qhar_tiny_int8_top_mc_impl.v  (serial cfg, 8-bit hash)
synth top:       rtl/qhar_tiny_int8_top_mc_synth.v
Conv1 engine:    rtl/conv1d_engine_mc_pack4_lb.v   (LANES=4)
Conv1 weights:   rtl/bram_sp_pack4_i8.v            (4 INT8 lanes per read)
```

## Vivado evidence (Artix-7 35T, `xc7a35tcpg236-1`, 10 ns)

| Metric | Synthesis | Routed |
| --- | ---: | ---: |
| LUT | 4,224 / 20,800 | 4,093 / 20,800 |
| FF | 6,461 / 41,600 | 6,495 / 41,600 |
| DSP48E1 | 15 / 90 | 15 / 90 |
| BRAM tile | 11.5 / 50 | 11.5 / 50 |
| WNS at 10 ns | -5.727 ns | -6.375 ns |
| Estimated Fmax | ~63.6 MHz | ~61 MHz |

Notes:

- Routed timing is not yet 100 MHz clean. The known long path is inside
  `core/u_conv1_engine`, from a packed group/window pipeline register into
  `acc_reg`. This is the open issue called out in [the synthesis log](../DEVELOPMENT.md#10-synthesis-status).
- BRAM tile dropped from 25.5 (pre-packed4) to 11.5 because full activation
  packs are no longer materialized. This is the resource property the
  cost-down work is expected to preserve.

## Software / RTL bit-exact references

`scripts\run_iverilog.ps1` runs all of the unit and integration testbenches
listed in [the RTL test results](../DEVELOPMENT.md#7-rtl-verification-results). Every row in that table is required to keep
reporting `mismatches=0 max_err=0` for any change advertised as
"bit-exact" in Track B.

The frozen golden vectors live at:

```text
tb/vectors/tiny_int8_top/
    input_int8.hex
    conv1_weight_int8.hex
    conv1_bias_int32.hex
    conv1_acc_int32_expected.hex
    conv1_requant_int8_expected.hex
    conv1_relu_int8_expected.hex
    conv2_weight_int8.hex
    conv2_bias_int32.hex
    conv2_acc_int32_expected.hex
    conv2_requant_int8_expected.hex
    conv2_relu_int8_expected.hex
    gap_sum_int32_expected.hex
    gap_int8_expected.hex
    fc_weight_int8.hex
    fc_bias_int32.hex
    fc_acc_int32_expected.hex
    logits_expected.hex
    requant_params.hex
    tiny_int8_top_manifest.json
```

These files are regenerated deterministically by:

```powershell
python -m python.export_test_vectors --tiny_int8_top --out_dir tb/vectors/tiny_int8_top
```

The B0 baseline corpus required by the cost-down plan lives at:

```text
tests/golden/perf_baseline/
    manifest.json
    labels.csv
    weights/
    tensors/
```

It contains 200 deterministic INT8 input samples, shared model weights,
layer-boundary intermediate tensors, logits, and final class outputs for the
same PERF regression shape. Regenerate it with:

```powershell
python -m python.export_test_vectors --baseline_golden --out_dir tests/golden/perf_baseline --num_samples 200
```

Validate the checked-in corpus and line counts with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_baseline_golden_check.ps1
```

## What "bit-exact" means in this freeze

A Track B change is bit-exact if, against the same input vectors:

1. Every layer-boundary readback (`conv1_acc_int32`, `conv1_requant_int8`,
   `conv1_relu_int8`, `conv2_acc_int32`, `conv2_requant_int8`,
   `conv2_relu_int8`, `gap_sum_int32`, `gap_int8`, `fc_acc_int32`, `logits`)
   matches the corresponding `*_expected.hex` file with
   `mismatches=0 max_err=0`.
2. `class_out` and the three exposed logits match the
   `expected_logits_int32.hex` and `logits_expected.hex` files exactly.

PAR_MAC, scheduling latency, and synthesis Fmax are explicitly **not** part
of bit-exact. Those are allowed to change in cost-down profiles.

## What is allowed to drift

| Property | Drift allowed? | Notes |
| --- | --- | --- |
| Layer-boundary INT8/INT32 values | No | Frozen against `tb/vectors/tiny_int8_top/*` |
| `class_out` / logits | No | Same |
| Inference latency in cycles | Yes | Lower-cost profiles may take more cycles |
| Synthesis LUT/FF/DSP/BRAM | Yes | Cost-down lowers these on smaller parts |
| Routed Fmax | Yes | Each profile has its own target |
| Iverilog runtime | Yes | TBs may take longer in COST/COST_MIN |

## Relationship to follow-up work

This freeze is the input to:

- `docs/cost_profile.md` and `rtl/cost_profile_pkg.vh` (B1 deliverable, this branch)
- B2 PAR_MAC 4 -> 2 serialization (next branch)
- B3 per-layer accumulator bitwidth (after B2)
- C2 progressive double-part synth (XC7A35 baseline + XC7S25 cost-down)

Any cost-down change that breaks one of the bit-exact rows above must be
gated on an explicit waiver in this document, with an updated
`tiny_int8_top_manifest.json` recording the new golden hash.
