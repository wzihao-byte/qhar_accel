# INT8 PTQ Summary

Checkpoint: `C:\Users\Howie\Desktop\qhar_accel\reports\accuracy\ut_har_hw_tcn_csi_unknown_fp32\checkpoint_best.pt`
Output directory: `C:\Users\Howie\Desktop\qhar_accel\reports\quantization\ut_har_hw_tcn_csi_unknown_int8`

## Quantization

- Weights: symmetric signed INT8, per tensor.
- Activations: symmetric signed INT8, per tensor.
- Biases: INT32 using `bias / (input_scale * weight_scale)`.
- Accumulators: INT32.
- Zero point: fixed at 0.

## Activation Scales

| Activation | Min | Max | Scale |
| --- | ---: | ---: | ---: |
| `input` | -10.444 | 37.4298 | 0.294723 |
| `stem` | 0 | 177.02 | 1.39386 |
| `block1_dw` | -125.799 | 217.567 | 1.71312 |
| `block1_pw` | -69.5536 | 56.9512 | 0.547666 |
| `block1_residual` | -69.5536 | 212.217 | 1.671 |
| `block1_relu` | 0 | 212.217 | 1.671 |
| `block2_dw` | -207.202 | 142.472 | 1.63151 |
| `block2_pw` | -162.331 | 96.3487 | 1.27819 |
| `block2_relu` | 0 | 96.3487 | 0.758651 |
| `block3_dw` | -82.256 | 76.3785 | 0.647685 |
| `block3_pw` | -90.7439 | 44.9134 | 0.714519 |
| `block3_relu` | 0 | 44.9134 | 0.353649 |
| `gap` | 0 | 29.1798 | 0.229762 |
| `logits` | -95.9067 | 20.6844 | 0.755171 |

## Weight Scales

| Layer | Scale | Shape |
| --- | ---: | --- |
| `stem` | 0.00164883 | [32, 90, 5] |
| `block1_dw` | 0.00492237 | [32, 1, 3] |
| `block1_pw` | 0.00379513 | [32, 32, 1] |
| `block2_dw` | 0.00588085 | [32, 1, 3] |
| `block2_pw` | 0.00470458 | [48, 32, 1] |
| `block3_dw` | 0.00674521 | [48, 1, 3] |
| `block3_pw` | 0.00605646 | [64, 48, 1] |
| `fc` | 0.00504117 | [8, 64] |

## Requantization Multipliers

| Step | Real multiplier | Integer multiplier | Right shift |
| --- | ---: | ---: | ---: |
| `stem_acc_to_stem` | 0.00034863562 | 748689 | 31 |
| `block1_dw_acc_to_block1_dw` | 0.0040050133 | 2150175 | 29 |
| `block1_pw_acc_to_block1_pw` | 0.01187133 | 12746743 | 30 |
| `block2_dw_acc_to_block2_dw` | 0.0060232008 | 12934725 | 31 |
| `block2_pw_acc_to_block2_pw` | 0.0060050149 | 12895671 | 31 |
| `block3_dw_acc_to_block3_dw` | 0.0079008539 | 16966955 | 31 |
| `block3_pw_acc_to_block3_pw` | 0.0054899534 | 11789585 | 31 |
| `fc_acc_to_logits` | 0.0015337854 | 3293779 | 31 |
| `block1_pw_to_block1_residual` | 0.3277472 | 703831763 | 31 |
| `stem_to_block1_residual` | 0.83414365 | 55978433 | 26 |
| `block1_residual_to_block1_relu` | 1 | 1 | 0 |
| `block2_pw_to_block2_relu` | 1.6848246 | 1809066643 | 30 |
| `block3_pw_to_block3_relu` | 2.0204205 | 542352489 | 28 |
| `gap_sum_to_gap` | 0.0061567814 | 13221587 | 31 |
