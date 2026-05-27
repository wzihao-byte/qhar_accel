<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# V0.1 Customer Call Script

## Goal

Qualify whether the customer has a real CSI workload, enough data access, and
a target platform that justify a paid evaluation or pilot.

## Opening

Q-HAR-Accel is not a turnkey WiFi sensing product. It is an evaluation and
integration kit for converting a customer CSI activity workload into a
retrainable INT8 RTL/IP path with documented verification and FPGA evidence.

## Qualification Questions

- What device/chipset produces the CSI?
- What is the CSI tensor shape, sampling rate, and subcarrier/antenna layout?
- Which activities matter, and what is the no-activity/unknown definition?
- What false-positive rate would be acceptable?
- What target hardware, clock, memory, latency, and power constraints matter?
- Is the goal FPGA evaluation, SoC integration, production IP, or acquisition?
- Can the customer share a small pilot dataset under NDA/SOW terms?

## Close

If the data and platform fit, the next ask is a paid evaluation scope covering
customer CSI mapping, INT8 export, golden vectors, RTL regression, false
positive budget, and platform integration report.
