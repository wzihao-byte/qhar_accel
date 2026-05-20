# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_52\fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_52\int8`

## Quantization

- Weights: symmetric signed INT8, per tensor.
- Activations: symmetric signed INT8, per tensor.
- Biases: INT32 using `bias / (input_scale * weight_scale)`.
- Accumulators: INT32.
- Zero point: fixed at 0.

## Activation Scales

| Activation | Min | Max | Scale |
| --- | ---: | ---: | ---: |
| `input` | -10.666 | 29.929 | 0.235661 |
| `stem` | 0 | 179.548 | 1.41376 |
| `block1_dw` | -190.343 | 224.456 | 1.76737 |
| `block1_pw` | -126.498 | 72.9226 | 0.996044 |
| `block1_residual` | -126.498 | 224.839 | 1.77039 |
| `block1_relu` | 0 | 224.839 | 1.77039 |
| `block2_dw` | -98.6432 | 122.087 | 0.961313 |
| `block2_pw` | -133.849 | 70.7841 | 1.05393 |
| `block2_relu` | 0 | 70.7841 | 0.557355 |
| `block3_dw` | -67.6676 | 66.9134 | 0.532816 |
| `block3_pw` | -78.4839 | 41.7624 | 0.617984 |
| `block3_relu` | 0 | 41.7624 | 0.328838 |
| `gap` | 0 | 36.5791 | 0.288024 |
| `logits` | -69.1769 | 18.9948 | 0.5447 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.00216182 | [32, 90, 5] |
| `block1_dw` | 0.00526593 | [32, 1, 3] |
| `block1_pw` | 0.00433116 | [32, 32, 1] |
| `block2_dw` | 0.00697122 | [32, 1, 3] |
| `block2_pw` | 0.00545198 | [48, 32, 1] |
| `block3_dw` | 0.0059811 | [48, 1, 3] |
| `block3_pw` | 0.00506327 | [64, 48, 1] |
| `fc` | 0.0057093 | [7, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00036035594 | 386929 | 30 |
| `block1_dw_acc_to_block1_dw` | 0.0042123468 | 4522973 | 30 |
| `block1_pw_acc_to_block1_pw` | 0.0076851704 | 8251889 | 30 |
| `block2_dw_acc_to_block2_dw` | 0.012838441 | 27570343 | 31 |
| `block2_pw_acc_to_block2_pw` | 0.0049728746 | 10679167 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.0062565543 | 1679481 | 28 |
| `block3_pw_acc_to_block3_pw` | 0.0043654729 | 4687391 | 30 |
| `fc_acc_to_logits` | 0.0030189383 | 6483121 | 31 |
| `block1_pw_to_block1_residual` | 0.56261368 | 302050921 | 29 |
| `stem_to_block1_residual` | 0.7985623 | 1714899481 | 31 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1.8909501 | 1015196113 | 29 |
| `block3_pw_to_block3_relu` | 1.8792976 | 2017880439 | 30 |
| `gap_sum_to_gap` | 0.0045668061 | 9807141 | 31 |
