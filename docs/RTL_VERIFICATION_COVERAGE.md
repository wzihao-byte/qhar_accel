# RTL Verification Coverage

This is a customer-readable summary of what RC1 covers. It is not a formal
coverage database.

| Area | Status | Evidence |
| --- | --- | --- |
| INT8 saturation primitive | Covered | `tb_sat_int8.v` via `scripts/run_iverilog.ps1`. |
| Signed requantization primitive | Covered | `tb_requantize.v`, `tb_requantize_pipe.v`. |
| Residual requant/add path | Covered | `tb_residual_add_requant_int8.v`. |
| Depthwise and pointwise engines | Covered | `tb_depthwise_conv1d_engine_mc.v`, `tb_pointwise_conv1d_engine_mc.v`. |
| HWTcnCSI block tests | Covered | `tb_hw_tcn_csi_block.v` for blocks 1/2/3. |
| HWTcnCSI sequenced core | Covered | `tb_hw_tcn_csi_top_mc_seq.v` against exported vectors. |
| AXI-Lite register BFM | Partial | `tb_axi_lite_bfm.v` exercises normal read/write paths. |
| AXI-Stream BFM | Partial | `tb_axi_stream_bfm.v` exercises normal stream load paths. |
| AXI shell integration | Partial | `tb_hw_tcn_csi_top_axi.v` covers normal load/start/read sequence. |
| Reset/soft reset | Partial | Covered in normal benches, not exhaustive randomized stress. |
| Backpressure/stall | Partial | Present BFMs exist; RC1 does not claim exhaustive randomized coverage. |
| Saturation boundary cases | Covered at primitive level | System-level exhaustive saturation is not claimed. |
| Short/long packet error handling | Not covered | Current wrapper has no dedicated error register. |
| CDC | Covered by separate Vivado CDC script for single-clock design | `scripts/run_cdc.ps1`. |
| Formal verification | Not covered | Not included in RC1. |

Follow-up for production-facing pilots: expand AXI randomized reset,
backpressure, stall, packet-length, soft-reset-mid-transfer, and bad config
order tests, then publish a coverage summary tied to a specific RTL commit.
