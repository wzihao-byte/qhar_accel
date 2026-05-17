# Stage 13 Replay Demo

## Approach

`python.demo.replay_demo` runs the HWTcnCSI INT8 golden simulator
(`python.golden_int8.Int8HWTcnCSIGolden`) over a sliding window across a
single long CSI stream and renders the per-window class prediction as a
3-panel time-axis figure.

Stream source:

- `--csi_file` accepts a 2-D CSV (rows = time steps, columns = CSI
  channels). This is the path real ESP32 captures will use once Stage 12
  produces a file.
- Without `--csi_file` the demo concatenates randomly-selected test-set
  samples into one stream so the visualisation runs without real captures.

Sliding-window inference uses the same `quant_params.json` + INT8 weight /
bias NPZ files that Stage 11 produced for seed 42, with
`requant_mode='hardware_round'` so each window's prediction matches the
bit-exact RTL contract.

## New Files

- `python/demo/__init__.py` (new).
- `python/demo/replay_demo.py` (new) -- CLI tool.
- `scripts/run_replay_demo.ps1` (new) -- orchestration wrapper.
- `reports/demo/replay_qat_seed42.gif` (new, 611 KB) -- canonical demo GIF.
- `reports/demo/stage13_replay_demo.md` (this file).

## Run Settings

Defaults used to produce the committed GIF:

| Parameter | Value |
| --- | --- |
| config | `configs/ut_har_hw_tcn_csi.yaml` (7-class HWTcnCSI) |
| checkpoint | `reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat/checkpoint_best.pt` |
| quant_dir | `reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat_int8` |
| num_samples | 12 (test split, seed=42) |
| stream length | 3000 time steps (12 * 250) |
| stride | 50 time steps |
| windows | 56 |
| requant mode | `hardware_round` |
| animation frames | 40 (PillowWriter, 10 fps) |

The figure has three panels stacked vertically:

1. Top: ground-truth class colour band per time step.
2. Middle: per-channel mean |CSI| trace as a black line for visual context.
3. Bottom: INT8 golden predicted class colour band per window center.

## Result

Window-center agreement against the ground-truth class at each window's
center timestep: **44 / 56 = 78.6 %**.

This is consistent with the boundary-noise expectation: windows that
straddle two concatenated samples include features from two distinct
activities, so the prediction at the boundary can disagree with either of
the neighbouring true labels. Window centers that fall fully inside a
single sample's range agree with ground truth more reliably.

## Limitations

- The "stream" is synthetic -- it concatenates discrete UT-HAR test
  samples back-to-back, which produces step discontinuities every 250 time
  steps. A real CSI stream from ESP32 capture (Stage 12) will not have
  those step boundaries and is the next milestone for this demo.
- Single fixed window center; no temporal smoothing or majority voting
  applied. Both are obvious follow-ups if the demo is shown live.
- Class names are not labelled on the colour band yet; the panels use a
  `tab10` colormap with the class index implied by the colour. A legend
  can be added once UT-HAR class names are committed somewhere central.
