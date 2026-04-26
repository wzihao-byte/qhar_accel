# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\accuracy\tiny_csi_cnn_fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\quantization\tiny_csi_cnn_int8`

## Quantization

- Weights: symmetric signed INT8, per tensor.
- Activations: symmetric signed INT8, per tensor.
- Biases: INT32 using `bias / (input_scale * weight_scale)`.
- Accumulators: INT32.
- Zero point: fixed at 0.

## Activation Scales

| Activation | Min | Max | Scale |
| --- | ---: | ---: | ---: |
| `input` | -1.33561 | 1.62548 | 0.012799 |
| `conv1_pre_relu` | -9.71269 | 11.3 | 0.0889763 |
| `conv1_post_relu` | 0 | 11.3 | 0.0889763 |
| `conv2_pre_relu` | -7.4631 | 10.5755 | 0.0832718 |
| `conv2_post_relu` | 0 | 10.5755 | 0.0832718 |
| `gap` | 0.000121161 | 4.56777 | 0.0359667 |
| `fc_output` | -4.83493 | 3.64272 | 0.0380703 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `conv1` | 0.000871933 | [16, 90, 5] |
| `conv2` | 0.00163762 | [32, 16, 3] |
| `fc` | 0.00187866 | [7, 32] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `conv1_acc_to_pre_relu` | 0.00012542556 | 269349 | 31 |
| `conv1_pre_relu_to_post_relu` | 1 | 1 | 0 |
| `conv2_acc_to_pre_relu` | 0.0017498053 | 1878839 | 30 |
| `conv2_pre_relu_to_post_relu` | 1 | 1 | 0 |
| `gap_sum_to_gap` | 0.0092609874 | 19887819 | 31 |
| `fc_acc_to_output` | 0.0017748508 | 3811463 | 31 |
