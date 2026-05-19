# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_42\fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_42\int8`

## Quantization

- Weights: symmetric signed INT8, per tensor.
- Activations: symmetric signed INT8, per tensor.
- Biases: INT32 using `bias / (input_scale * weight_scale)`.
- Accumulators: INT32.
- Zero point: fixed at 0.

## Activation Scales

| Activation | Min | Max | Scale |
| --- | ---: | ---: | ---: |
| `input` | -10.666 | 30.0035 | 0.236248 |
| `stem` | 0 | 229.525 | 1.80729 |
| `block1_dw` | -135.21 | 123.214 | 1.06464 |
| `block1_pw` | -70.6943 | 53.8052 | 0.556648 |
| `block1_residual` | -70.6943 | 239.147 | 1.88305 |
| `block1_relu` | 0 | 239.147 | 1.88305 |
| `block2_dw` | -291.866 | 173.262 | 2.29816 |
| `block2_pw` | -289.72 | 175.532 | 2.28126 |
| `block2_relu` | 0 | 175.532 | 1.38214 |
| `block3_dw` | -85.7066 | 74.0015 | 0.674855 |
| `block3_pw` | -106.097 | 106.383 | 0.837659 |
| `block3_relu` | 0 | 106.383 | 0.837659 |
| `gap` | 0 | 33.7926 | 0.266083 |
| `logits` | -34.7158 | 15.5279 | 0.273353 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.00181759 | [32, 90, 5] |
| `block1_dw` | 0.00503479 | [32, 1, 3] |
| `block1_pw` | 0.00359501 | [32, 32, 1] |
| `block2_dw` | 0.00613311 | [32, 1, 3] |
| `block2_pw` | 0.00772387 | [48, 32, 1] |
| `block3_dw` | 0.00579349 | [48, 1, 3] |
| `block3_pw` | 0.0106381 | [64, 48, 1] |
| `fc` | 0.00781845 | [7, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00023759458 | 255115 | 30 |
| `block1_dw_acc_to_block1_dw` | 0.0085468016 | 18354117 | 31 |
| `block1_pw_acc_to_block1_pw` | 0.0068758156 | 7382851 | 30 |
| `block2_dw_acc_to_block2_dw` | 0.0050253032 | 2697939 | 29 |
| `block2_pw_acc_to_block2_pw` | 0.0077810858 | 16709755 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.011865382 | 12740357 | 30 |
| `block3_pw_acc_to_block3_pw` | 0.0085705011 | 18405011 | 31 |
| `fc_acc_to_logits` | 0.0076105098 | 16343445 | 31 |
| `block1_pw_to_block1_residual` | 0.29561029 | 634818269 | 31 |
| `stem_to_block1_residual` | 0.95976731 | 2061084611 | 31 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1.650524 | 1772236597 | 30 |
| `block3_pw_to_block3_relu` | 1 | 1 | 0 |
| `gap_sum_to_gap` | 0.012592442 | 1690129 | 27 |
