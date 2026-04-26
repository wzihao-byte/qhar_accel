# UT-HAR Model Comparison

| model | precision | split | accuracy | macro_f1 | params | estimated_macs | prediction_agreement | mean_abs_logit_error | max_abs_logit_error | notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| TinyCSIConvNet | FP32 | test | 0.5940 | 0.5078 | 9015 | 2184224 |  |  |  | available |
| TinyCSIConvNet | INT8 PTQ | test | 0.6040 | 0.5186 | 9015 | 2184224 | 0.9600 | 0.0377 | 0.3280 | available |
| HWTcnCSI | FP32 | test | MISSING | MISSING | 21111 | 5092448 |  |  |  | MISSING: reports/accuracy/ut_har_hw_tcn_csi_fp32/test_metrics.json |
| HWTcnCSI | INT8 PTQ | test | MISSING | MISSING | 21111 | 5092448 |  |  |  | MISSING: reports/quantization/ut_har_hw_tcn_csi_int8/int8_test_metrics.json; MISSING: reports/quantization/ut_har_hw_tcn_csi_int8/fp32_vs_int8_summary.json |

Missing result files are reported as `MISSING`. HWTcnCSI rows should be interpreted
as placeholders until the comparison workflow has been run.
