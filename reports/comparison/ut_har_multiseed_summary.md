# UT-HAR Multi-Seed Summary

Seeds requested: `42, 52, 62`.

Each metric is reported as the mean and sample standard deviation across
the available seeds. Cells marked `MISSING` mean no per-seed result file
was found yet; rerun the launcher with `-Force` to recompute.

| model | precision | seeds | accuracy_mean | accuracy_std | macro_f1_mean | macro_f1_std | prediction_agreement_mean | prediction_agreement_std | mean_abs_logit_error_mean | mean_abs_logit_error_std | max_abs_logit_error_mean | max_abs_logit_error_std | params | estimated_macs | notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| TinyCSIConvNet | FP32 | MISSING |  |  |  |  |  |  |  |  |  |  | 9015 | 2184224 | missing seeds: 42,52,62; no available seeds |
| TinyCSIConvNet | INT8 PTQ | MISSING |  |  |  |  |  |  |  |  |  |  | 9015 | 2184224 | missing seeds: 42,52,62; missing summaries: 42,52,62; no available seeds |
| HWTcnCSI | FP32 | MISSING |  |  |  |  |  |  |  |  |  |  | 21111 | 5092448 | missing seeds: 42,52,62; no available seeds |
| HWTcnCSI | INT8 PTQ | MISSING |  |  |  |  |  |  |  |  |  |  | 21111 | 5092448 | missing seeds: 42,52,62; missing summaries: 42,52,62; no available seeds |
