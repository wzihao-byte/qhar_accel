<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# False-Positive Budget Report

This report is generated from prediction CSV output and is intended as a
customer-domain evaluation template. Existing benchmark output may be used
as a dry run, but it does not establish field performance.

## Inputs

- Input CSV: `reports/accuracy/ut_har_hw_tcn_csi_unknown_fp32/predictions.csv`
- Negative / no-activity labels: `7`
- Window duration assumption: `1` seconds
- Debounce requirement: `3` consecutive false-positive windows

## Threshold Sweep

| Threshold | Total windows | Negative windows | FP windows | FP segments | FP/hour | Debounced FP windows | Debounced FP segments | Debounced FP/hour |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.000 | 550 | 50 | 0 | 0 | 0.000 | 0 | 0 | 0.000 |
| 0.500 | 550 | 50 | 0 | 0 | 0.000 | 0 | 0 | 0.000 |
| 0.700 | 550 | 50 | 0 | 0 | 0.000 | 0 | 0 | 0.000 |
| 0.900 | 550 | 50 | 0 | 0 | 0.000 | 0 | 0 | 0.000 |

## Interpretation Boundary

- This is a window-level budget unless the customer provides event IDs or
  timestamped activity intervals.
- FP/hour is computed only over windows whose true label is in the configured
  negative/no-activity label set.
- Detection latency is not reported here because benchmark prediction CSVs do
  not encode event start/stop times.
- Customer-domain claims require customer CSI collection, documented splits,
  unknown/no-activity cases, and a signed data/SOW boundary.

## Required Customer Pilot Additions

- timestamp or window start time
- event ID and event start/end annotations
- room/device/user/session split columns
- no-activity and unknown labels from the customer environment
- agreed FP/hour and debounce acceptance thresholds
