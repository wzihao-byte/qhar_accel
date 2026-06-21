# Reproduce INT8 Evaluation

The active RC1 model is HWTcnCSI. The canonical UT-HAR config is:

```text
configs/ut_har_hw_tcn_csi.yaml
```

## Quick Evaluation

Use existing checkpoint and PTQ artifacts:

```powershell
.\scripts\run_int8_eval.ps1
```

Outputs:

```text
reports/quantization/ut_har_hw_tcn_csi_int8/int8_test_metrics.json
reports/quantization/ut_har_hw_tcn_csi_int8/fp32_vs_int8_summary.json
reports/quantization/ut_har_hw_tcn_csi_int8/int8_predictions.csv
```

## Full Regeneration

To retrain FP32, evaluate, quantize, and run INT8 golden evaluation:

```powershell
.\scripts\run_int8_eval.ps1 -FullPipeline
```

This calls `scripts/run_ut_har_hw_tcn_compare.ps1` and requires the UT-HAR
dataset path expected by the config.

## Reference Benchmark Numbers

| Dataset | Model | Precision | Accuracy | Macro-F1 | Notes |
| --- | --- | --- | ---: | ---: | --- |
| UT-HAR | HWTcnCSI | FP32 | 0.8800 | 0.8474 | Public benchmark split. |
| UT-HAR | HWTcnCSI | INT8 PTQ | 0.8820 | 0.8519 | `hardware_round` contract. |
| NTU-Fi | HWTcnCSI | INT8 PTQ | 0.9432 | 0.9418 | Cross-dataset pipeline evidence, not zero-shot deployment. |

UT-HAR and NTU-Fi metrics only represent the current benchmark settings. They
do not represent guaranteed performance on a customer's real devices, rooms,
antenna layouts, firmware, users, or long-term deployment environment.

## Metrics

The INT8 golden runner reports:

- test accuracy;
- macro-F1;
- FP32 vs INT8 prediction agreement;
- mean and max absolute logit error;
- optional layer dumps for vector/debug work.

For customer pilots, closed-set accuracy is insufficient. Add target-domain
unknown/no-activity data and event-level false-positive metrics.
