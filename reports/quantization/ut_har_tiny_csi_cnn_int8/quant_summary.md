# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\accuracy\ut_har_tiny_csi_cnn_fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\quantization\ut_har_tiny_csi_cnn_int8`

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
| `conv1_pre_relu` | -201.193 | 69.9923 | 1.5842 |
| `conv1_post_relu` | 0 | 69.9923 | 0.551121 |
| `conv2_pre_relu` | -47.8014 | 25.2196 | 0.376389 |
| `conv2_post_relu` | 0 | 25.2196 | 0.19858 |
| `gap` | 0 | 22.369 | 0.176134 |
| `fc_output` | -7.92567 | 7.34906 | 0.0624069 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `conv1` | 0.000926217 | [16, 90, 5] |
| `conv2` | 0.00229863 | [32, 16, 3] |
| `fc` | 0.00366284 | [7, 32] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `conv1_acc_to_pre_relu` | 0.00013812489 | 296621 | 31 |
| `conv1_pre_relu_to_post_relu` | 2.8745005 | 1543235679 | 29 |
| `conv2_acc_to_pre_relu` | 0.0033657208 | 3613915 | 30 |
| `conv2_pre_relu_to_post_relu` | 1.895408 | 127198679 | 26 |
| `gap_sum_to_gap` | 0.0045097484 | 9684611 | 31 |
| `fc_acc_to_output` | 0.010337784 | 11100111 | 30 |
