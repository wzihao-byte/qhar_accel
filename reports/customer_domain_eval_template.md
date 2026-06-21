<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Customer-Domain Evaluation Template

Last updated: 2026-05-27 JST

This template defines the minimum report shape for a paid pilot using customer
CSI. It is not satisfied by UT-HAR or NTU-Fi benchmark results alone.

## Dataset Description

| Field | Required value |
| --- | --- |
| Customer / project | Private identifier, not public customer name |
| CSI source | Device, chipset, firmware, sampling rate, antenna/subcarrier format |
| Tensor mapping | Source CSI shape and adapter to `[C, T]` / `[90, 250]` |
| Activity classes | Positive classes and label definitions |
| Negative classes | no-activity, unknown, transition, out-of-scope motion |
| Environment | room, distance, placement, interference, number of people |
| Splits | train/validation/test by date, room, user, or session |
| Privacy boundary | retention, deletion, derived weights, report sharing |

## Required Metrics

| Metric | Required? | Notes |
| --- | --- | --- |
| Accuracy | Yes | Closed-set only; not sufficient by itself. |
| Macro-F1 | Yes | Required for class imbalance. |
| Per-class recall | Yes | Highlight weak classes. |
| Confusion matrix | Yes | Include unknown/no-activity rows. |
| FP/min and FP/hour | Yes | Computed on negative/no-activity windows. |
| False-positive segments | Yes | Consecutive false alarms count as one segment. |
| Event-level debounce | Yes | Report threshold and consecutive-window rule. |
| Average detection latency | Pilot-dependent | Requires event timestamps. |
| Longest continuous false alarm | Yes | Required for product-risk discussion. |

## Minimum Report Tables

### Closed-Set Metrics

| Split | Accuracy | Macro-F1 | Notes |
| --- | ---: | ---: | --- |
| validation | TBD | TBD |  |
| test | TBD | TBD |  |

### False-Positive Budget

| Threshold | FP/hour | FP segments/hour | Debounce rule | Longest false alarm | Notes |
| ---: | ---: | ---: | --- | --- | --- |
| TBD | TBD | TBD | TBD | TBD |  |

### Per-Class Recall

| Class | Recall | Support | Notes |
| --- | ---: | ---: | --- |
| no-activity | TBD | TBD | Required |
| unknown | TBD | TBD | Required |

## Required Artifacts

- customer data adapter description
- prediction CSV with `sample_index`, `label`, `prediction`, and logits or confidence
- false-positive budget report
- INT8 export summary
- golden-vector export manifest
- RTL regression PASS summary on representative customer-domain vectors
- known failure modes and examples

## Acceptance Boundary

A customer-domain claim is allowed only when this template is completed with
customer data under a signed SOW/DPA boundary. Until then, Q-HAR-Accel should
be described as an evaluation package with a customer-domain validation path.
