`ifndef QHAR_COST_PROFILE_PKG_VH
`define QHAR_COST_PROFILE_PKG_VH

// qhar_accel cost-down profile selection
// --------------------------------------
//
// Compile-time selection of a resource/throughput operating point. Exactly one
// of the following macros may be predefined when compiling RTL; if none is
// defined, the package defaults to PERF, which matches the current Artix-7
// 35T baseline and preserves bit-exact behavior with previous regressions.
//
//   QHAR_PROFILE_PERF      (default)  PAR_MAC=4, resident input/Conv1 weights, 100 MHz target,  10 ms latency budget
//   QHAR_PROFILE_COST                 PAR_MAC=2, external input + cached Conv1 weights, 80 MHz target,  40 ms latency budget
//   QHAR_PROFILE_COST_MIN             PAR_MAC=1, external input + cached Conv1 weights, 60 MHz target, 100 ms latency budget
//
// Selection examples:
//   iverilog -g2012 -I rtl +define+QHAR_PROFILE_COST ...
//   vivado: set_property verilog_define QHAR_PROFILE_COST=1 [current_fileset]
//
// Downstream RTL should refer to the QHAR_DEFAULT_* macros below. Module
// parameters keep precedence so a wrapper can override per-instance, but the
// package-level defaults follow the active profile.
//
// This file is a compile-time package only. It does not introduce any logic.

// ----------------------------------------------------------------------------
// Reject conflicting profile selections
// ----------------------------------------------------------------------------
`ifdef QHAR_PROFILE_PERF
  `ifdef QHAR_PROFILE_COST
    `define QHAR_PROFILE_CONFLICT
  `endif
  `ifdef QHAR_PROFILE_COST_MIN
    `define QHAR_PROFILE_CONFLICT
  `endif
`endif

`ifdef QHAR_PROFILE_COST
  `ifdef QHAR_PROFILE_COST_MIN
    `define QHAR_PROFILE_CONFLICT
  `endif
`endif

`ifdef QHAR_PROFILE_CONFLICT
  `include "QHAR_PROFILE_SELECTION_ERROR_select_only_one_QHAR_PROFILE_macro.vh"
`endif

// ----------------------------------------------------------------------------
// Resolve to PERF when no profile macro is set
// ----------------------------------------------------------------------------
`ifdef QHAR_PROFILE_COST_MIN
  // selected externally
`elsif QHAR_PROFILE_COST
  // selected externally
`elsif QHAR_PROFILE_PERF
  // selected externally
`else
  `define QHAR_PROFILE_PERF
`endif

// ----------------------------------------------------------------------------
// Derived parameter defaults
// ----------------------------------------------------------------------------
`ifdef QHAR_PROFILE_COST_MIN
  `define QHAR_DEFAULT_PAR_MAC      1
  `define QHAR_DEFAULT_CONV1_PACK   1
  `define QHAR_DEFAULT_CONV1_ACC_WIDTH 25
  `define QHAR_DEFAULT_CONV2_ACC_WIDTH 22
  `define QHAR_DEFAULT_FC_ACC_WIDTH    22
  `define QHAR_DEFAULT_GAP_ACC_WIDTH   18
  `define QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE 0
  `define QHAR_DEFAULT_CONV1_WEIGHT_CACHE 1
  `define QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE 0
  `define QHAR_DEFAULT_CONV2_WEIGHT_STYLE "distributed"
  `define QHAR_DEFAULT_FMAX_MHZ     60
  `define QHAR_LATENCY_BUDGET_NS    100000000
  `define QHAR_PROFILE_NAME         "COST_MIN"
  `define QHAR_PROFILE_ID           2
`elsif QHAR_PROFILE_COST
  `define QHAR_DEFAULT_PAR_MAC      2
  `define QHAR_DEFAULT_CONV1_PACK   2
  `define QHAR_DEFAULT_CONV1_ACC_WIDTH 25
  `define QHAR_DEFAULT_CONV2_ACC_WIDTH 22
  `define QHAR_DEFAULT_FC_ACC_WIDTH    22
  `define QHAR_DEFAULT_GAP_ACC_WIDTH   18
  `define QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE 0
  `define QHAR_DEFAULT_CONV1_WEIGHT_CACHE 1
  `define QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE 0
  `define QHAR_DEFAULT_CONV2_WEIGHT_STYLE "distributed"
  `define QHAR_DEFAULT_FMAX_MHZ     80
  `define QHAR_LATENCY_BUDGET_NS    40000000
  `define QHAR_PROFILE_NAME         "COST"
  `define QHAR_PROFILE_ID           1
`else
  `define QHAR_DEFAULT_PAR_MAC      4
  `define QHAR_DEFAULT_CONV1_PACK   4
  `define QHAR_DEFAULT_CONV1_ACC_WIDTH 32
  `define QHAR_DEFAULT_CONV2_ACC_WIDTH 32
  `define QHAR_DEFAULT_FC_ACC_WIDTH    32
  `define QHAR_DEFAULT_GAP_ACC_WIDTH   32
  `define QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE 1
  `define QHAR_DEFAULT_CONV1_WEIGHT_CACHE 0
  `define QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE 1
  `define QHAR_DEFAULT_CONV2_WEIGHT_STYLE "block"
  `define QHAR_DEFAULT_FMAX_MHZ     100
  `define QHAR_LATENCY_BUDGET_NS    10000000
  `define QHAR_PROFILE_NAME         "PERF"
  `define QHAR_PROFILE_ID           0
`endif

// Sanity: PAR_MAC and CONV1_PACK are coupled in the current pipeline
// (the packed4 Conv1 engine assumes PAR_MAC == CONV1_PACK). This package
// always emits matching values; downstream consumers may still validate.

`endif
