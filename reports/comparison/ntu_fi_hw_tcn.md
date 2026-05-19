# NTU-Fi HAR — HWTcnCSI Cross-Dataset Comparison

Stage 9 cross-dataset evidence for HWTcnCSI on the SenseFi NTU-Fi HAR split
(6 classes, 264 test samples, 44 per class). Runner:
[scripts/run_ntu_fi_hw_tcn_compare.ps1](../../scripts/run_ntu_fi_hw_tcn_compare.ps1).
Config: [configs/ntu_fi_hw_tcn_csi.yaml](../../configs/ntu_fi_hw_tcn_csi.yaml)
(`channels=342`, `time_steps=500`, seed=42).

| model | precision | split | accuracy | macro_f1 | params | estimated_macs | prediction_agreement | mean_abs_logit_error | max_abs_logit_error | notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| HWTcnCSI | FP32 | test | 0.9394 | 0.9383 | 61366 | 30344384 |  |  |  | seed=42 |
| HWTcnCSI | INT8 PTQ | test | 0.9432 | 0.9418 | 61366 | 30344384 | 0.9886 | 0.0921 | 0.3607 | seed=42 |

## Per-class breakdown (FP32 test)

Classes (sorted): `box, circle, clean, fall, run, walk`.

| idx | class | TP | FN | FP | FNR | FPR |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | box    | 44 |  0 |  0 | 0.0000 | 0.0000 |
| 1 | circle | 44 |  0 |  0 | 0.0000 | 0.0000 |
| 2 | clean  | 44 |  0 | 13 | 0.0000 | 0.0591 |
| 3 | fall   | 31 | 13 |  0 | 0.2955 | 0.0000 |
| 4 | run    | 41 |  3 |  0 | 0.0682 | 0.0000 |
| 5 | walk   | 44 |  0 |  3 | 0.0000 | 0.0136 |

Errors concentrate on `fall → clean` (13 of 13 `fall` misses land on `clean`)
and `run → walk` (3 of 3 `run` misses land on `walk`). The closed-set head
confuses low-motion endings of `fall` with the predominantly-static `clean`
template — expected given NTU-Fi's amplitude-only inputs and the lack of a
phase-derived motion cue.

## INT8 vs FP32 agreement

INT8 PTQ matches FP32 within +0.38pp accuracy / +0.35pp macro_f1, with 98.9%
prediction agreement and ≤0.36 max absolute logit error
([reports/quantization/ntu_fi_hw_tcn_csi_int8/fp32_vs_int8_summary.json](../quantization/ntu_fi_hw_tcn_csi_int8/fp32_vs_int8_summary.json)).
The two-class delta (INT8 slightly above FP32) is consistent with the
small-test-set quantization-noise regime previously seen on UT-HAR
([reports/comparison/ut_har_model_comparison.md](ut_har_model_comparison.md)).

## Artifacts

- FP32: [reports/accuracy/ntu_fi_hw_tcn_csi_fp32/](../accuracy/ntu_fi_hw_tcn_csi_fp32/)
  (`test_metrics.json`, `confusion_matrix.csv`, `predictions.csv`,
  `model_summary.txt`, `checkpoint_best.pt`, `training_log.csv`).
- INT8 PTQ: [reports/quantization/ntu_fi_hw_tcn_csi_int8/](../quantization/ntu_fi_hw_tcn_csi_int8/)
  (`int8_test_metrics.json`, `fp32_vs_int8_summary.json`, `quant_params.json`,
  `weights_int8.npz`, `biases_int32.npz`, `quant_summary.md`).
