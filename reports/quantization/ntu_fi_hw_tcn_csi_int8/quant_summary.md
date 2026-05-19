# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\accuracy\ntu_fi_hw_tcn_csi_fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\quantization\ntu_fi_hw_tcn_csi_int8`

## Quantization

- Weights: symmetric signed INT8, per tensor.
- Activations: symmetric signed INT8, per tensor.
- Biases: INT32 using `bias / (input_scale * weight_scale)`.
- Accumulators: INT32.
- Zero point: fixed at 0.

## Activation Scales

| Activation | Min | Max | Scale |
| --- | ---: | ---: | ---: |
| `input` | -8.49763 | 2.98699 | 0.0669105 |
| `stem` | 0 | 78.3308 | 0.616778 |
| `block1_dw` | -84.8841 | 51.9236 | 0.668379 |
| `block1_pw` | -35.8232 | 39.671 | 0.31237 |
| `block1_residual` | -35.8232 | 92.2849 | 0.726652 |
| `block1_relu` | 0 | 92.2849 | 0.726652 |
| `block2_dw` | -71.203 | 144.572 | 1.13836 |
| `block2_pw` | -37.4319 | 51.1671 | 0.40289 |
| `block2_relu` | 0 | 51.1671 | 0.40289 |
| `block3_dw` | -57.5643 | 51.4784 | 0.453262 |
| `block3_pw` | -22.3034 | 27.5265 | 0.216744 |
| `block3_relu` | 0 | 27.5265 | 0.216744 |
| `gap` | 0 | 22.7037 | 0.178769 |
| `logits` | -23.7417 | 16.0837 | 0.186942 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.0011975 | [32, 342, 5] |
| `block1_dw` | 0.00498344 | [32, 1, 3] |
| `block1_pw` | 0.00180928 | [32, 32, 1] |
| `block2_dw` | 0.00493692 | [32, 1, 3] |
| `block2_pw` | 0.00199585 | [48, 32, 1] |
| `block3_dw` | 0.00483023 | [48, 1, 3] |
| `block3_pw` | 0.00172291 | [64, 48, 1] |
| `fc` | 0.00165723 | [6, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00012990908 | 139489 | 30 |
| `block1_dw_acc_to_block1_dw` | 0.0045986997 | 617227 | 27 |
| `block1_pw_acc_to_block1_pw` | 0.0038713113 | 4156789 | 30 |
| `block2_dw_acc_to_block2_dw` | 0.00315139 | 3383779 | 30 |
| `block2_pw_acc_to_block2_pw` | 0.0056392648 | 12110229 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.0042934363 | 2305021 | 29 |
| `block3_pw_acc_to_block3_pw` | 0.0036029966 | 241793 | 26 |
| `fc_acc_to_logits` | 0.001584776 | 3403281 | 31 |
| `block1_pw_to_block1_residual` | 0.4298759 | 923151457 | 31 |
| `stem_to_block1_residual` | 0.84879318 | 911384733 | 30 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1 | 1 | 0 |
| `block3_pw_to_block3_relu` | 1 | 1 | 0 |
| `gap_sum_to_gap` | 0.0024248464 | 2603659 | 30 |
