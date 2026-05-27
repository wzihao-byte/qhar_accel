# FAQ

## Is this production-ready?

No. RC1 is an INT8 RTL/IP evaluation package for self-service technical
assessment.

## Can the pretrained model run directly on a customer router?

Not as a guaranteed product claim. Customer hardware and rooms require
target-domain data collection, retraining or calibration, PTQ/QAT, vector
export, RTL regression, and system validation.

## What is the strongest current claim?

The strongest claim is the auditable hardware path: PyTorch HWTcnCSI,
INT8 golden model, exported vectors, Verilog RTL, AXI shell, Icarus
bit-exact regression, and 50 MHz routed-clean FPGA evidence.

## What timing can be claimed?

50 MHz COST profile is timing-clean on the committed Artix-7 35T and
Spartan-7 S25 Vivado reports. 100 MHz is not timing-clean in RC1.

## What does INT8 accuracy mean here?

UT-HAR HWTcnCSI INT8 PTQ reports 0.8820 accuracy and 0.8519 macro-F1 in the
current benchmark setup. These are benchmark numbers, not field performance
guarantees.

## Does it include a production SDK or driver?

No. It includes AXI integration documentation and PYNQ-Z2 reference firmware,
but not production DMA/driver/BSP support.

## Can it be used for fall detection, medical, eldercare, or security?

Not as a certified product. It can be evaluated as an activity-event signal
under a separate pilot, with independent false-positive/false-negative testing
and legal review.

## Who owns customer data?

RC1 does not include customer data. Any customer data, derived weights, reports,
and retention/deletion terms must be defined in a separate SOW or data
processing appendix.

## What should a customer provide for a pilot?

Target CSI samples, activity labels, no-activity/unknown cases, target hardware
constraints, clock/resource/power requirements, and privacy/security
requirements.

## Why use this instead of CPU or NPU inference?

If a customer's existing low-power NPU is available and easy to program, it may
be appropriate. Q-HAR-Accel is useful when the customer wants a small,
inspectable, CSI-specific RTL path with deterministic interfaces and PPA
evidence.
