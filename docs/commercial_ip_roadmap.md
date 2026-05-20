# Commercial IP Roadmap

This roadmap tracks the work needed to move Q-HAR-Accel from the current
HWTcnCSI RTL research state toward a sellable edge-AI chip IP proposal for WiFi
CSI human activity recognition.

## Current Status

Current maturity estimate:

| Target | Maturity |
| --- | ---: |
| Technical demo / GitHub Pages / pitch material | 70% |
| Early company evaluation IP package | 40% |
| Integratable commercial RTL IP | 20% |
| Productized human activity recognition system | 10-15% |

Current measured references (500-sample UT-HAR test split):

| Item | Value |
| --- | ---: |
| HWTcnCSI FP32 UT-HAR test accuracy | 0.8800 |
| HWTcnCSI FP32 UT-HAR macro-F1 | 0.8474 |
| HWTcnCSI INT8 PTQ float-reference accuracy | 0.8820 |
| HWTcnCSI INT8 PTQ float-reference macro-F1 | 0.8519 |
| HWTcnCSI hardware M/S accuracy (unrounded, legacy) | 0.7980 |
| HWTcnCSI hardware M/S macro-F1 (unrounded, legacy) | 0.7602 |
| HWTcnCSI hardware_round accuracy (current RTL) | 0.8820 |
| HWTcnCSI hardware_round macro-F1 (current RTL) | 0.8519 |
| HWTcnCSI hardware_round FP32 agreement (current RTL) | 0.9820 |
| HWTcnCSI trainable parameters | 21,111 |
| HWTcnCSI estimated MACs per inference | 5,092,448 |

The accuracy gap between the floating-point-rounded PTQ reference and the
RTL-style right-shift hardware mode is closed under the `hardware_round`
contract: adding `2^(S-1)` before the arithmetic right shift on every layer
boundary, including both branches of `residual_add_requant_int8`, reproduces
the float-reference accuracy and macro-F1 exactly and gives 0.9820 FP32/INT8
prediction agreement. The commercial path should quote `hardware_round` as
the RTL accuracy reference; the legacy `hardware` (unrounded) numbers are
retained only as a record of the engineering signal that motivated the
rounded contract.

## Phase 1: Hardware Quantization Accuracy

Status: **done**.

Goal: bring the hardware-mode HWTcnCSI accuracy close to the original INT8 PTQ
reference.

Tasks:

- Add a rounded requantization option to RTL:
  `sat_int8(((acc * M) + 2^(S-1)) >>> S)`. Done in
  `rtl/requantize.v`, `rtl/requantize_pipe.v`, and
  `rtl/residual_add_requant_int8.v` under a `ROUND` parameter; the inline
  `requant_i8_round` function in `rtl/hw_tcn_csi_top_mc.v` applies the same
  formula at every HWTcnCSI layer boundary.
- Add matching Python golden mode `--requant_mode hardware_round`. Done in
  `python/golden_int8.py`.
- Regenerate HWTcnCSI RTL vectors under the rounded contract. Done:
  `tb/vectors/hw_tcn_csi/manifest.json` records
  `"requant_mode": "hardware_round"`.
- Compare `float`, `hardware`, and `hardware_round` on the 500-sample
  UT-HAR test split. Done; numbers are in the Current Status table above.
  `hardware_round` reproduces `float` accuracy and macro-F1 exactly.
- Hardware-aware calibration or QAT was not required.

Acceptance criteria (all met under `hardware_round`):

```text
hardware-mode accuracy >= 85%               actual: 0.8820
stretch target accuracy ~= 88%              actual: 0.8820
FP32/INT8 prediction agreement >= 95%       actual: 0.9820
all RTL primitive tests PASS                actual: PASS via scripts/run_iverilog.ps1
```

## Phase 2: HWTcnCSI Core RTL Engines

Target duration: 2-4 weeks.

Goal: implement synthesis-oriented HWTcnCSI depthwise and pointwise engines.

Status as of May 6, 2026: implemented and regression-tested at block level.
`tb_hw_tcn_csi_block.v` checks block1, block2, and block3 against the exported
`tb/vectors/hw_tcn_csi` layer boundaries for all four sample vectors.

Tasks:

- Implement `depthwise_conv1d_engine_mc`. Done.
  - BRAM-port interface.
  - Support dilation 1, 2, and 4.
  - Support same-length zero padding.
- Implement `pointwise_conv1d_engine_mc`. Done.
  - BRAM-port interface.
  - 1x1 channel mixing.
- Build block-level testbenches. Done:
  - block1 depthwise + pointwise + residual + ReLU.
  - block2 depthwise + pointwise + ReLU.
  - block3 depthwise + pointwise + ReLU.
- Compare against `tb/vectors/hw_tcn_csi` layer boundaries. Done for all four
  exported sample vectors.

Acceptance criteria:

```text
each HWTcnCSI block RTL vs Python hardware golden mismatch = 0: PASS
Icarus Verilog full regression PASS: PASS
```

## Phase 3: HWTcnCSI Full Top

Target duration: 3-5 weeks.

Goal: assemble a complete board-agnostic HWTcnCSI inference RTL top.

Status as of May 7, 2026: first functional full-top closure is implemented.
`hw_tcn_csi_top_mc` is runtime-loadable through `cfg_*` and
`tb_hw_tcn_csi_top_mc.v` matches all seven INT8 logits and `class_out` for the
four exported HWTcnCSI sample vectors. This is a functional verification top;
the synthesis-oriented controller that sequences the BRAM engines is still the
next implementation cut. A Vivado smoke probe on the functional top completed
synthesis optimization with no errors but expanded to an impractical netlist;
see `reports/synthesis/hw_tcn_csi_synth_probe.md`.

Tasks:

- Implement `hw_tcn_csi_top_mc`. First functional cut done.
- Implement `hw_tcn_csi_top_mc_synth`. First wrapper done for the functional
  top; practical synthesis/PPA still needs the sequenced BRAM-engine cut.
- Support runtime configuration loading for:
  - input activation samples
  - weights
  - biases
  - requantization constants
- Expose observable synthesis outputs:
  - `done`
  - `output_valid`
  - `class_out`
  - logits
- Add full HWTcnCSI sample testbench. Done for four exported samples.

Acceptance criteria:

```text
full HWTcnCSI RTL top bit-exact PASS on 4-16 samples: PASS for 4 samples
class/logit outputs match the Python hardware golden reference: PASS
no non-synthesizable syntax in synthesis top: smoke probe reached synthesis
optimization with 0 errors, but architecture is not PPA-usable
```

## Phase 4: Vivado PPA Evidence

Target duration: 2-3 weeks.

Goal: produce reproducible performance, power-proxy, and area evidence.

Tasks:

- Run at least two profiles:
  - `COST`
  - `PERF`
- Run at least two parts:
  - `xc7a35tcpg236-1`
  - `xc7s25csga225-1`
- Generate a PPA table with:
  - LUT
  - FF
  - DSP
  - BRAM
  - WNS/TNS
  - estimated Fmax
  - cycles per inference
  - ms per inference
  - inferences per second
- Pipeline timing-critical paths until at least one profile is timing-clean.

Acceptance criteria:

```text
at least one profile timing-clean
minimum target: 50 MHz clean
stretch target: 100 MHz clean
resource use below 70% on target part
PPA report can be reproduced by scripts
```

## Phase 5: Company Evaluation Package

Target duration: 1-2 weeks.

Goal: make the project understandable and evaluable by an outside company.

Deliverables:

- GitHub Pages overview.
- README commercial summary.
- `docs/hw_tcn_csi_rtl_architecture.md`.
- `docs/verification_plan.md`.
- Vivado PPA reports.
- RTL regression logs.
- Model accuracy reports.
- IP interface description.
- Risk and limitation list.

Acceptance criteria:

```text
an outside company can understand within 30 minutes:
model accuracy
RTL architecture
resource cost
performance ceiling
integration interface
known limitations
```

## Phase 6: Productization Validation

Target duration: 3-12 months.

Goal: move from IP prototype toward a deployable human activity recognition
product.

Tasks:

- Collect real WiFi CSI data.
- Test across:
  - people
  - rooms
  - devices
  - router positions
  - days
- Add unknown/no-activity classes.
- Measure false positives and false negatives.
- Document privacy and deployment constraints.
- Build SDK or reference integration.

Acceptance criteria:

```text
multi-scenario accuracy >= 85%
false positive rate acceptable for target use case
real-time inference demonstrated
external customer can reproduce the workflow
deployment interface is clear
```

## Priority Order

1. ~~Fix hardware-mode quantization accuracy.~~ Done; `hardware_round` matches
   float-reference accuracy and macro-F1.
2. Complete the synthesis-grade HWTcnCSI full RTL top. The functional
   `hw_tcn_csi_top_mc` passes four exported samples bit-exact, but the
   first synthesis probe expanded to an impractical netlist; the
   sequenced BRAM-engine cut is still required.
3. Produce Vivado timing/PPA evidence.
4. Package the IP for company evaluation.
5. Expand data and system validation for productization.

## Immediate Next Action

The next engineering task is:

```text
Replace the behavioral internals of hw_tcn_csi_top_mc with a sequenced
controller that drives depthwise_conv1d_engine_mc, pointwise_conv1d_engine_mc,
residual_add_requant_int8, and requantize_pipe over BRAM-port activation
ping-pong storage. Mirror the storage and FSM patterns from
qhar_tiny_int8_top_mc so that Vivado synthesis produces a practical netlist
rather than the current behavioral expansion documented in
reports/synthesis/hw_tcn_csi_synth_probe.md.
```

Until that cut lands, the RTL path is functionally bit-exact at the
`hardware_round` contract for four exported samples, but not yet
synthesis-grade.
