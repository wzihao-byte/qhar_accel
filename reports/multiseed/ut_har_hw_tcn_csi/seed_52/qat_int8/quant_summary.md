# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_52\qat\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_52\qat_int8`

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
| `stem` | 0 | 185.27 | 1.45882 |
| `block1_dw` | -198.244 | 236.708 | 1.86384 |
| `block1_pw` | -139.452 | 77.2133 | 1.09805 |
| `block1_residual` | -136.549 | 230.023 | 1.8112 |
| `block1_relu` | 0 | 230.023 | 1.8112 |
| `block2_dw` | -106.596 | 120.55 | 0.94921 |
| `block2_pw` | -135.364 | 72.9619 | 1.06586 |
| `block2_relu` | 0 | 72.9619 | 0.574503 |
| `block3_dw` | -71.3082 | 72.5231 | 0.571048 |
| `block3_pw` | -86.8242 | 47.7045 | 0.683655 |
| `block3_relu` | 0 | 47.7045 | 0.375626 |
| `gap` | 0 | 39.5892 | 0.311726 |
| `logits` | -76.7881 | 22.8115 | 0.604631 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.00216499 | [32, 90, 5] |
| `block1_dw` | 0.00531647 | [32, 1, 3] |
| `block1_pw` | 0.00437024 | [32, 32, 1] |
| `block2_dw` | 0.00703775 | [32, 1, 3] |
| `block2_pw` | 0.00542154 | [48, 32, 1] |
| `block3_dw` | 0.00600324 | [48, 1, 3] |
| `block3_pw` | 0.00509435 | [64, 48, 1] |
| `fc` | 0.00594299 | [7, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00035060798 | 752925 | 31 |
| `block1_dw_acc_to_block1_dw` | 0.0041611907 | 8936089 | 31 |
| `block1_pw_acc_to_block1_pw` | 0.0074181121 | 15930275 | 31 |
| `block2_dw_acc_to_block2_dw` | 0.013428826 | 28838183 | 31 |
| `block2_pw_acc_to_block2_pw` | 0.0048281993 | 10368479 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.0060395643 | 6484933 | 30 |
| `block3_pw_acc_to_block3_pw` | 0.0042552478 | 9138075 | 31 |
| `fc_acc_to_logits` | 0.0030639927 | 3289937 | 30 |
| `block1_pw_to_block1_residual` | 0.60625287 | 1301918133 | 31 |
| `stem_to_block1_residual` | 0.80544412 | 864839037 | 30 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1.8552699 | 249010115 | 27 |
| `block3_pw_to_block3_relu` | 1.8200405 | 1954253557 | 30 |
| `gap_sum_to_gap` | 0.0048199507 | 10350765 | 31 |
