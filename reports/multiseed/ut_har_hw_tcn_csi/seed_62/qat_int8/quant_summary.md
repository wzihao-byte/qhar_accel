# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_62\qat\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\multiseed\ut_har_hw_tcn_csi\seed_62\qat_int8`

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
| `stem` | 0 | 185.498 | 1.46061 |
| `block1_dw` | -120.291 | 223.795 | 1.76217 |
| `block1_pw` | -45.682 | 64.4736 | 0.507666 |
| `block1_residual` | -45.682 | 188.019 | 1.48047 |
| `block1_relu` | 0 | 188.019 | 1.48047 |
| `block2_dw` | -177.273 | 115.081 | 1.39585 |
| `block2_pw` | -135.779 | 366.598 | 2.8866 |
| `block2_relu` | 0 | 366.598 | 2.8866 |
| `block3_dw` | -184.888 | 165.126 | 1.45581 |
| `block3_pw` | -269.704 | 240.531 | 2.12365 |
| `block3_relu` | 0 | 240.531 | 1.89395 |
| `gap` | 0 | 27.4587 | 0.21621 |
| `logits` | -33.5507 | 18.3281 | 0.264179 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.00169024 | [32, 90, 5] |
| `block1_dw` | 0.0052878 | [32, 1, 3] |
| `block1_pw` | 0.003336 | [32, 32, 1] |
| `block2_dw` | 0.00716857 | [32, 1, 3] |
| `block2_pw` | 0.0105905 | [48, 32, 1] |
| `block3_dw` | 0.00646618 | [48, 1, 3] |
| `block3_pw` | 0.0107908 | [64, 48, 1] |
| `fc` | 0.00539409 | [7, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00027338971 | 146775 | 29 |
| `block1_dw_acc_to_block1_dw` | 0.0043829067 | 2353055 | 29 |
| `block1_pw_acc_to_block1_pw` | 0.011579627 | 24867059 | 31 |
| `block2_dw_acc_to_block2_dw` | 0.0076031314 | 1020475 | 27 |
| `block2_pw_acc_to_block2_pw` | 0.0051211405 | 5498783 | 30 |
| `block3_dw_acc_to_block3_dw` | 0.01282124 | 27533403 | 31 |
| `block3_pw_acc_to_block3_pw` | 0.0073973065 | 15885595 | 31 |
| `fc_acc_to_logits` | 0.004414658 | 4740203 | 30 |
| `block1_pw_to_block1_residual` | 0.34290978 | 368196569 | 30 |
| `stem_to_block1_residual` | 0.98658889 | 264835439 | 28 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1 | 1 | 0 |
| `block3_pw_to_block3_relu` | 1.1212843 | 1203969825 | 30 |
| `gap_sum_to_gap` | 0.035038955 | 37622791 | 30 |
