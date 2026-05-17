# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_42\qat\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_42\qat_int8`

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
| `stem` | 0 | 235.611 | 1.8552 |
| `block1_dw` | -138.937 | 128.021 | 1.094 |
| `block1_pw` | -73.4353 | 59.7709 | 0.578231 |
| `block1_residual` | -73.4353 | 246.077 | 1.93762 |
| `block1_relu` | 0 | 246.077 | 1.93762 |
| `block2_dw` | -310.792 | 178.976 | 2.44718 |
| `block2_pw` | -309.187 | 211.657 | 2.43454 |
| `block2_relu` | 0 | 211.657 | 1.66659 |
| `block3_dw` | -91.7836 | 89.9647 | 0.722706 |
| `block3_pw` | -131.562 | 128.256 | 1.03592 |
| `block3_relu` | 0 | 128.256 | 1.00989 |
| `gap` | 0 | 41.0384 | 0.323137 |
| `logits` | -42.1419 | 18.4147 | 0.331826 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.0018708 | [32, 90, 5] |
| `block1_dw` | 0.00509266 | [32, 1, 3] |
| `block1_pw` | 0.00360766 | [32, 32, 1] |
| `block2_dw` | 0.00619543 | [32, 1, 3] |
| `block2_pw` | 0.00771458 | [48, 32, 1] |
| `block3_dw` | 0.00584035 | [48, 1, 3] |
| `block3_pw` | 0.0107991 | [64, 48, 1] |
| `fc` | 0.00785193 | [7, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.0002382341 | 127901 | 29 |
| `block1_dw_acc_to_block1_dw` | 0.0086361572 | 9273003 | 30 |
| `block1_pw_acc_to_block1_pw` | 0.006825587 | 14657837 | 31 |
| `block2_dw_acc_to_block2_dw` | 0.0049053816 | 10534227 | 31 |
| `block2_pw_acc_to_block2_pw` | 0.0077546252 | 16652931 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.013468117 | 28922561 | 31 |
| `block3_pw_acc_to_block3_pw` | 0.007533895 | 4044729 | 29 |
| `fc_acc_to_logits` | 0.0076463253 | 8210179 | 30 |
| `block1_pw_to_block1_residual` | 0.29842388 | 640860411 | 31 |
| `stem_to_block1_residual` | 0.9574661 | 32127231 | 25 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1.4607919 | 784256685 | 29 |
| `block3_pw_to_block3_relu` | 1.0257769 | 1101419523 | 30 |
| `gap_sum_to_gap` | 0.012501104 | 26845917 | 31 |
