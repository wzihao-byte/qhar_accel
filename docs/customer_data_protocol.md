<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Customer Data Protocol Skeleton

Last updated: 2026-05-27 JST

This protocol defines what a paid pilot should collect before Q-HAR-Accel can
make customer-domain claims. RC1 does not include customer data or customer
field-performance guarantees.

## Required Inputs

| Area | Required information |
| --- | --- |
| CSI source | Device/chipset, firmware, sampling rate, subcarrier format, antenna layout |
| Tensor mapping | Mapping from customer CSI to `[C, T]`, current reference `[90, 250]` |
| Labels | Activity taxonomy, no-activity/unknown labels, transition periods |
| Environment | Room type, distance, placement, wall/obstacle conditions |
| Subjects | Number of users, subject split, privacy constraints |
| Interference | WiFi traffic, other occupants, appliances, multipath changes |
| Hardware target | FPGA/SoC part, clock, memory, power, latency, interface constraints |

## Minimum Pilot Dataset Shape

- Capture-quality gate pass for every source device and setup.
- Positive activity windows for every target class
- No-activity windows
- Unknown/out-of-scope motion windows
- Transition windows between activities
- Different days or sessions for split validation
- Held-out room/user/session split where possible

## Required Metrics

- Accuracy and macro-F1
- Per-class recall and confusion matrix
- Unknown/no-activity false-positive rate
- FP/min and FP/hour
- Event-level debounce behavior
- Average detection latency
- Longest continuous false alarm segment

## Data Handling Boundary

Customer data, customer-derived weights, customer adapters, private golden
vectors, and customer reports must be governed by a separate SOW or data
processing appendix. Do not commit these materials to the public repository.

## Pilot Exit Criteria

A customer-domain claim should not be made until the pilot has:

- passed capture-quality checks for every CSI source
- documented train/validation/test splits
- reproduced INT8 export and golden-vector generation
- run RTL regression on representative vectors
- reported false-positive budget and failure modes
- recorded the applicable license, data, retention, deletion, and reporting
  terms
