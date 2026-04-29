# UT-HAR Model Comparison

| model | precision | split | accuracy | macro_f1 | params | estimated_macs | prediction_agreement | mean_abs_logit_error | max_abs_logit_error | notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| TinyCSIConvNet | FP32 | test | 0.5940 | 0.5078 | 9015 | 2184224 |  |  |  | available |
| TinyCSIConvNet | INT8 PTQ | test | 0.6040 | 0.5186 | 9015 | 2184224 | 0.9600 | 0.0377 | 0.3280 | available |
| HWTcnCSI | FP32 | test | 0.8800 | 0.8474 | 21111 | 5092448 |  |  |  | available |
| HWTcnCSI | INT8 PTQ | test | 0.8820 | 0.8519 | 21111 | 5092448 | 0.9820 | 0.3269 | 3.8619 | available |

Missing result files are reported as `MISSING`. Current HWTcnCSI rows are populated
from the completed UT-HAR FP32/INT8 comparison workflow.
