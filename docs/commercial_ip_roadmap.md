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

Current measured references:

| Item | Value |
| --- | ---: |
| HWTcnCSI FP32 UT-HAR test accuracy | 0.8800 |
| HWTcnCSI FP32 UT-HAR macro-F1 | 0.8474 |
| HWTcnCSI INT8 PTQ float-reference accuracy | 0.8820 |
| HWTcnCSI INT8 PTQ float-reference macro-F1 | 0.8519 |
| HWTcnCSI hardware M/S accuracy | 0.7980 |
| HWTcnCSI hardware M/S macro-F1 | 0.7602 |
| HWTcnCSI trainable parameters | 21,111 |
| HWTcnCSI estimated MACs per inference | 5,092,448 |

The main technical risk is the accuracy gap between the floating-point-rounded
PTQ reference and the current RTL-style arithmetic-right-shift hardware mode.
The commercial path must not claim the float-reference INT8 result as hardware
accuracy until the RTL arithmetic policy is aligned.

## Phase 1: Hardware Quantization Accuracy

Target duration: 1-2 weeks.

Goal: bring the hardware-mode HWTcnCSI accuracy close to the original INT8 PTQ
reference.

Tasks:

- Add a rounded requantization option to RTL:
  `sat_int8(((acc * M) + rounding) >>> S)`.
- Add matching Python golden mode, for example `--requant_mode hardware_round`.
- Regenerate HWTcnCSI RTL vectors.
- Compare:
  - `float`
  - `hardware`
  - `hardware_round`
- If rounding is not enough, add hardware-aware calibration or QAT.

Acceptance criteria:

```text
hardware-mode accuracy >= 85%
stretch target accuracy ~= 88%
FP32/INT8 prediction agreement >= 95%
all RTL primitive tests PASS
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

1. Fix hardware-mode quantization accuracy.
2. Complete HWTcnCSI full RTL top.
3. Produce Vivado timing/PPA evidence.
4. Package the IP for company evaluation.
5. Expand data and system validation for productization.

## Immediate Next Action

The next engineering task is:

```text
Assemble hw_tcn_csi_top_mc from the verified HWTcnCSI block engines and add a
full sample-level top testbench.
```

Until the full top is complete, the RTL path should be described as
block-verified and reproducible, but not yet as a complete integratable
commercial RTL IP.
