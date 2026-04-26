`ifndef QHAR_FIXED_POINT_PKG_VH
`define QHAR_FIXED_POINT_PKG_VH

// qhar_accel fixed-point conventions.
//
// DATA_WIDTH/INT8_WIDTH signals are signed two's-complement INT8 values.
// ACC_WIDTH/INT32_WIDTH signals are signed two's-complement INT32 values.
// Multiplication of two INT8 values produces a signed 16-bit product, which is
// sign-extended into the INT32 accumulator domain before addition.
//
// Version 1 MAC blocks do not saturate the INT32 accumulator. Saturation is
// expected at requantization boundaries when INT32 values are converted back
// to INT8. A future helper can clamp like:
//   if value >  127 ->  127
//   if value < -128 -> -128
//   else value[7:0]
//
// Placeholder saturation constants for future requantization RTL:
//   signed INT8 range used by Python quantization is [-128, 127].

`define INT8_WIDTH 8
`define INT32_WIDTH 32
`define INT8_SAT_MAX 8'sd127
`define INT8_SAT_MIN 8'sh80
`define INT8_ZERO 8'sd0

// Future macro/function hook:
//   sat_int8 = (value > INT8_SAT_MAX) ? INT8_SAT_MAX :
//              (value < INT8_SAT_MIN) ? INT8_SAT_MIN :
//              value[7:0];
//
// Requantization hook:
//   y_int8 = sat_int8((acc_int32 * M) >>> S);

`endif
