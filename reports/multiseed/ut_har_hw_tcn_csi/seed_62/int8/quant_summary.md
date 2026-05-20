# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_62\fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_62\int8`

## Quantization

- Weights: symmetric signed INT8, per tensor.
- Activations: symmetric signed INT8, per tensor.
- Biases: INT32 using `bias / (input_scale * weight_scale)`.
- Accumulators: INT32.
- Zero point: fixed at 0.

## Activation Scales

| Activation | Min | Max | Scale |
| --- | ---: | ---: | ---: |
| `input` | -9.7514 | 29.9465 | 0.235799 |
| `stem` | 0 | 181.713 | 1.43081 |
| `block1_dw` | -118.021 | 215.848 | 1.69959 |
| `block1_pw` | -48.7839 | 62.736 | 0.493984 |
| `block1_residual` | -48.7839 | 184.829 | 1.45535 |
| `block1_relu` | 0 | 184.829 | 1.45535 |
| `block2_dw` | -189.766 | 115.166 | 1.49422 |
| `block2_pw` | -128.57 | 345.721 | 2.72222 |
| `block2_relu` | 0 | 345.721 | 2.72222 |
| `block3_dw` | -182.652 | 155.127 | 1.43821 |
| `block3_pw` | -267.44 | 225.689 | 2.10583 |
| `block3_relu` | 0 | 225.689 | 1.77708 |
| `gap` | 0 | 27.8345 | 0.219169 |
| `logits` | -28.0077 | 17.3504 | 0.220533 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.00168839 | [32, 90, 5] |
| `block1_dw` | 0.00525609 | [32, 1, 3] |
| `block1_pw` | 0.00332923 | [32, 32, 1] |
| `block2_dw` | 0.00716015 | [32, 1, 3] |
| `block2_pw` | 0.0105242 | [48, 32, 1] |
| `block3_dw` | 0.00639288 | [48, 1, 3] |
| `block3_pw` | 0.0107866 | [64, 48, 1] |
| `fc` | 0.00539176 | [7, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00027824817 | 597533 | 31 |
| `block1_dw_acc_to_block1_dw` | 0.0044248793 | 2375589 | 29 |
| `block1_pw_acc_to_block1_pw` | 0.011454471 | 24598289 | 31 |
| `block2_dw_acc_to_block2_dw` | 0.0069738748 | 7488141 | 30 |
| `block2_pw_acc_to_block2_pw` | 0.0057767112 | 12405393 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.012100338 | 25985279 | 31 |
| `block3_pw_acc_to_block3_pw` | 0.0073668731 | 15820239 | 31 |
| `fc_acc_to_logits` | 0.0053584071 | 2876773 | 29 |
| `block1_pw_to_block1_residual` | 0.33942764 | 728915307 | 31 |
| `stem_to_block1_residual` | 0.98314448 | 2111286689 | 31 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1 | 1 | 0 |
| `block3_pw_to_block3_relu` | 1.1849965 | 1272380329 | 30 |
| `gap_sum_to_gap` | 0.032432957 | 34824623 | 30 |
