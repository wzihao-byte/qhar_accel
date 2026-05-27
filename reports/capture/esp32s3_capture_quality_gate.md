<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# ESP32-S3 Capture Quality Gate

Last updated: 2026-05-27 JST

## Current Field Observation

Zihao has previously tested ESP32-S3 CSI capture and observed poor activity
recognition behavior. This should be treated as a data-acquisition and
domain-shift risk, not as proof that the RTL/IP path is invalid.

The current product claim must therefore remain:

> Q-HAR-Accel has a reproducible benchmark-to-RTL evaluation path. Customer or
> ESP32-S3 live sensing requires capture-quality validation, target-domain
> data, retraining/calibration, false-positive budgeting, and a paid pilot
> boundary.

## Gate Before Model Work

Before using ESP32-S3 captures for training, false-positive reporting, or live
demo claims, run:

```powershell
python scripts/assess_esp32_capture_quality.py `
  --input data/captured/<capture>.csv `
  --markdown-out reports/capture/esp32s3_capture_quality.md `
  --json-out reports/capture/esp32s3_capture_quality.json
```

The gate checks:

- enough frames for at least one `[C, 250]` style window
- plausible frame rate
- timestamp continuity
- RSSI stability
- non-flat CSI amplitude dynamics

## If The Gate Fails

Do not retrain, quantize, or advertise live-demo performance from that capture.
Debug in this order:

1. Confirm RX/TX firmware roles and same-channel traffic.
2. Keep AP/channel/bandwidth fixed during one session.
3. Record empty-room, no-activity, and known-motion clips separately.
4. Keep subject distance/orientation notes.
5. Verify frame rate and timestamp gaps before labeling.
6. Re-run the capture-quality gate.

## Product Impact

- ESP32-S3 live demo remains reference infrastructure.
- Recorded replay remains the safe demo path.
- Customer-domain claims require customer or target-device CSI captures that
  pass this quality gate.
- Poor ESP32-S3 results should be reported as a known risk in V0.2 and V0.4
  gates until a repeatable capture protocol exists.
