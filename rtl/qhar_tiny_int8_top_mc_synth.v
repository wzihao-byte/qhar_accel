`timescale 1ns/1ps
`include "cost_profile_pkg.vh"

// qhar_tiny_int8_top_mc_synth
// ---------------------------
// Synthesis-only wrapper for the multi-cycle TinyCSIConvNet INT8 datapath.
// The defaults match the project TinyCSIConvNet shape:
//
//   Conv1d(90->16, k=5, pad=2) -> ReLU
//   Conv1d(16->32, k=3, pad=1) -> ReLU
//   GAP over time -> FC(32->7)
//
// The cfg_* write port keeps resident model memories loadable. COST input
// activations and Conv1 weights are supplied through external read/cache
// interfaces.

module qhar_tiny_int8_top_mc_synth #(
    parameter C_IN           = 90,
    parameter T_IN           = 250,
    parameter C1             = 16,
    parameter K1             = 5,
    parameter C2             = 32,
    parameter K2             = 3,
    parameter NUM_CLASSES    = 7,
    parameter DATA_WIDTH     = 8,
    parameter ACC_WIDTH      = 32,
    parameter CONV1_ACC_WIDTH = `QHAR_DEFAULT_CONV1_ACC_WIDTH,
    parameter CONV2_ACC_WIDTH = `QHAR_DEFAULT_CONV2_ACC_WIDTH,
    parameter FC_ACC_WIDTH    = `QHAR_DEFAULT_FC_ACC_WIDTH,
    parameter GAP_ACC_WIDTH   = `QHAR_DEFAULT_GAP_ACC_WIDTH,
    parameter PAR_OUT        = 1,
    parameter PAR_MAC        = `QHAR_DEFAULT_PAR_MAC,
    parameter INPUT_ACT_LOCAL_SOURCE = `QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE,
    parameter CONV1_WEIGHT_CACHE = `QHAR_DEFAULT_CONV1_WEIGHT_CACHE,
    parameter CONV1_WEIGHT_LOCAL_SOURCE = `QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE,
    parameter CONV2_WEIGHT_STYLE = `QHAR_DEFAULT_CONV2_WEIGHT_STYLE,
    parameter CFG_ADDR_WIDTH = 16,
    parameter REQUANT_ROUND = 0
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire cfg_we,
    input  wire [2:0] cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0] cfg_addr,
    input  wire signed [ACC_WIDTH-1:0] cfg_wdata,
    output wire input_act_rd_valid,
    output wire [CFG_ADDR_WIDTH-1:0] input_act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0] input_act_rd_data,
    output wire conv1_w_stream_req_valid,
    output wire [CFG_ADDR_WIDTH-1:0] conv1_w_stream_req_addr,
    input  wire conv1_w_stream_req_ready,
    input  wire signed [DATA_WIDTH-1:0] conv1_w_stream_rsp_data,
    input  wire conv1_w_stream_rsp_valid,
    output wire done,
    output wire output_valid,
    output wire [2:0] class_out,
    output wire signed [ACC_WIDTH-1:0] logit0_out,
    output wire signed [ACC_WIDTH-1:0] logit1_out,
    output wire signed [ACC_WIDTH-1:0] logit2_out
);

    qhar_tiny_int8_top_mc #(
        .C_IN(C_IN),
        .T_IN(T_IN),
        .C1(C1),
        .K1(K1),
        .C2(C2),
        .K2(K2),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .CONV1_ACC_WIDTH(CONV1_ACC_WIDTH),
        .CONV2_ACC_WIDTH(CONV2_ACC_WIDTH),
        .FC_ACC_WIDTH(FC_ACC_WIDTH),
        .GAP_ACC_WIDTH(GAP_ACC_WIDTH),
        .PAR_OUT(PAR_OUT),
        .PAR_MAC(PAR_MAC),
        .INPUT_ACT_LOCAL_SOURCE(INPUT_ACT_LOCAL_SOURCE),
        .CONV1_WEIGHT_CACHE(CONV1_WEIGHT_CACHE),
        .CONV1_WEIGHT_LOCAL_SOURCE(CONV1_WEIGHT_LOCAL_SOURCE),
        .CONV2_WEIGHT_STYLE(CONV2_WEIGHT_STYLE),
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH),
        .REQUANT_ROUND(REQUANT_ROUND)
    ) core (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_we),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .input_act_rd_valid(input_act_rd_valid),
        .input_act_rd_addr(input_act_rd_addr),
        .input_act_rd_data(input_act_rd_data),
        .conv1_w_stream_req_valid(conv1_w_stream_req_valid),
        .conv1_w_stream_req_addr(conv1_w_stream_req_addr),
        .conv1_w_stream_req_ready(conv1_w_stream_req_ready),
        .conv1_w_stream_rsp_data(conv1_w_stream_rsp_data),
        .conv1_w_stream_rsp_valid(conv1_w_stream_rsp_valid),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out)
    );

endmodule
