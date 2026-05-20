# Competitive comparison

This is a qualitative positioning table for first-pass evaluator screening. It
is not a benchmark against vendor silicon or a claim that every alternative has
been measured in this repository.

| Option | Typical strength | Tradeoff vs Q-HAR-Accel | Best-fit evaluator question |
| --- | --- | --- | --- |
| General NPU IP or edge-AI module | Flexible acceleration for many model families and mature software stacks. | More general integration surface for a fixed CSI-HAR workload; less transparent bit-exact RTL evidence inside the package. | Is the customer buying a broad AI platform or a CSI-specific inference block? |
| MCU/DSP software inference | Low BOM, simple board integration, existing embedded toolchains. | Less throughput headroom for temporal CSI models and no reusable FPGA/SoC RTL datapath. | Is software-only latency and power acceptable after target CSI retraining? |
| CPU/MPU local inference | Highest flexibility and easiest model iteration. | Higher power and weaker deterministic latency story for always-on sensing. | Is the deployment an always-on edge device or a plugged-in gateway? |
| Cloud inference | Centralized updates, observability, and fleet management. | Privacy, latency, connectivity, and CSI data-transfer costs. | Can raw or feature-level CSI leave the premises? |
| Research WiFi-CSI HAR model only | Often stronger algorithm exploration and dataset-specific papers. | Usually lacks RTL integration, AXI shell, Vivado PPA trail, and firmware path. | Does the evaluator need a paper baseline or a hardware-adaptable package? |
| Q-HAR-Accel | CSI-specialized HWTcnCSI INT8 path with training, PTQ, golden vectors, RTL, AXI shell, and PPA evidence. | Requires customer target-hardware CSI collection, retraining/calibration, and product validation. | Does the evaluator need a small, inspectable RTL IP path for CSI HAR? |

The defensible pitch is narrow: Q-HAR-Accel is not a universal pretrained HAR
product and not a general AI accelerator. Its value is a compact CSI-specific
RTL/evidence package that a radio, router, smart-home, FPGA, or SoC team can
adapt to its own hardware and environment.
