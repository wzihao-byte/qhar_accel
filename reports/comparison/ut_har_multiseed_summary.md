# UT-HAR Multi-Seed Summary

Seeds requested: `42, 52, 62`.

Each metric is reported as the mean and sample standard deviation across
the available seeds. Cells marked `MISSING` mean no per-seed result file
was found yet; rerun the launcher with `-Force` to recompute.

| model | precision | seeds | accuracy_mean | accuracy_std | macro_f1_mean | macro_f1_std | prediction_agreement_mean | prediction_agreement_std | mean_abs_logit_error_mean | mean_abs_logit_error_std | max_abs_logit_error_mean | max_abs_logit_error_std | params | estimated_macs | notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| HWTcnCSI | FP32 | 42,52,62 | 0.8647 | 0.0136 | 0.8245 | 0.0199 |  |  |  |  |  |  | 21111 | 5092448 | available |
| HWTcnCSI | INT8 PTQ | 42,52,62 | 0.8493 | 0.0365 | 0.8060 | 0.0497 | 0.9333 | 0.0677 | 0.7233 | 0.7486 | 3.7838 | 2.3556 | 21111 | 5092448 | available |
