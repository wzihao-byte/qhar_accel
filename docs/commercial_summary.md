# Q-HAR-Accel Commercial Summary

Q-HAR-Accel is a WiFi CSI human-activity-recognition accelerator package for
customers who already control CSI capture hardware and need a small,
verifiable INT8 inference path. The value is not a universal pretrained HAR
product; it is a CSI-specialized RTL IP, training flow, quantization flow, and
evidence package that a chip or device company can adapt to its own radio,
rooms, and activity set.

## Evaluation Snapshot

| Item | Current evidence |
| --- | --- |
| Model | HWTcnCSI, dilated depthwise-separable Conv1D for WiFi CSI |
| UT-HAR accuracy | FP32 0.8800, INT8 `hardware_round` 0.8820 |
| UT-HAR macro-F1 | FP32 0.8474, INT8 `hardware_round` 0.8519 |
| INT8 agreement | 0.9820 FP32/INT8 agreement on UT-HAR test split |
| Model cost | 21,111 parameters, 5,092,448 MACs per inference |
| RTL evidence | Icarus Verilog primitive/block/top/AXI regression flow |
| PPA evidence | COST profile timing-clean at 50 MHz on 35T and S25 parts |
| Interface | AXI4-Lite control/status plus AXI4-Stream input/weight loading |

## Target Customers

The best-fit early evaluators are companies that can collect CSI data and
own the final radio/edge platform:

- WiFi chipset and module vendors evaluating CSI sensing as a differentiator.
- Router, gateway, and smart-home OEMs that want non-camera occupancy/activity
  sensing.
- CSI sensing integrators that need lower-BOM, lower-power inference than a
  general edge-AI module.
- FPGA/SoC teams that want an RTL-first reference for a CSI-specific model
  rather than a software-only research prototype.

## Deliverables

The Phase 5 evaluation package contains:

- HWTcnCSI INT8 RTL core and AXI shell.
- PyTorch training pipeline for UT-HAR, UT-HAR unknown/no-activity, and NTU-Fi.
- PTQ and INT8 golden model with `hardware_round` requantization.
- Golden vector export and Icarus Verilog regression scripts.
- Vivado synthesis, implementation, power, lint, and CDC evidence.
- IP interface documentation and risk/limitation documentation.
- ESP32 CSI capture loader infrastructure for future Phase 6 retraining work.

It does not include a product SDK, universal pretrained weights, a DMA engine,
or production board support package.

## Competitive Position

| Option | Strength | Tradeoff vs Q-HAR-Accel |
| --- | --- | --- |
| General NPU IP | Flexible across many neural networks | More area and integration complexity for a fixed CSI-HAR workload |
| Edge-AI module | Fast demo path, mature software stack | Adds BOM and power; less transparent fixed-point/RTL evidence |
| MCU-only inference | Low BOM and simple board integration | Limited throughput headroom for CSI temporal models |
| Cloud inference | Easy to update and monitor | Privacy, latency, connectivity, and data-transfer concerns |
| Q-HAR-Accel | CSI-specialized, small model, bit-exact INT8/RTL trail | Requires customer target-hardware data collection and retraining |

Q-HAR-Accel is strongest when the customer wants CSI-specific silicon or FPGA
integration evidence, not a general AI accelerator.

## Evaluation Path

1. **One to two weeks: package evaluation.** Review accuracy/PPA/interface
   docs, run Python and Icarus flows, inspect AXI shell and golden vectors.
2. **One to two months: target integration.** Collect target CSI data, retrain
   or fine-tune, recalibrate INT8, regenerate vectors, integrate DMA/driver.
3. **Three to six months: product validation.** Test across rooms, people,
   device positions, days, false-positive budgets, and product UX policy.

The customer should judge Phase 5 by whether the IP is understandable,
reproducible, and technically plausible for adaptation. Production accuracy
must be judged on the customer's target hardware and environment.

## Current Boundaries

- The credible performance envelope is 50 MHz timing-clean COST operation.
- Cross-device zero-shot inference is not claimed.
- ESP32 capture support is infrastructure for retraining, not evidence of
  cross-device deployment closure.
- 100 MHz timing closure, reference-board bitstream, and product SDK work are
  deferred to later phases.
