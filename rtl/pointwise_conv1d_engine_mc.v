`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// pointwise_conv1d_engine_mc
// --------------------------
// BRAM-port 1x1 channel-mixing engine. This is a named HWTcnCSI pointwise
// engine wrapper around the existing scalar multi-cycle Conv1D engine with
// K=1, PAD=0, and STRIDE=1.

module pointwise_conv1d_engine_mc #(
    parameter C_IN       = 32,
    parameter C_OUT      = 32,
    parameter T_LEN      = 250,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH,
    parameter ACT_DEPTH  = C_IN * T_LEN,
    parameter W_DEPTH    = C_OUT * C_IN,
    parameter B_DEPTH    = C_OUT,
    parameter OUT_DEPTH  = C_OUT * T_LEN,
    parameter ACT_ADDR_W = (ACT_DEPTH <= 1) ? 1 : $clog2(ACT_DEPTH),
    parameter W_ADDR_W   = (W_DEPTH   <= 1) ? 1 : $clog2(W_DEPTH),
    parameter B_ADDR_W   = (B_DEPTH   <= 1) ? 1 : $clog2(B_DEPTH),
    parameter OUT_ADDR_W = (OUT_DEPTH <= 1) ? 1 : $clog2(OUT_DEPTH)
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    output wire                              busy,
    output wire                              done,

    output wire [ACT_ADDR_W-1:0]             act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      act_rd_data,
    output wire [W_ADDR_W-1:0]               weight_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      weight_rd_data,
    output wire [B_ADDR_W-1:0]               bias_rd_addr,
    input  wire signed [ACC_WIDTH-1:0]       bias_rd_data,

    output wire                              out_wr_en,
    output wire [OUT_ADDR_W-1:0]             out_wr_addr,
    output wire signed [ACC_WIDTH-1:0]       out_wr_data
);

    conv1d_engine_mc #(
        .C_IN(C_IN),
        .C_OUT(C_OUT),
        .T_LEN(T_LEN),
        .K(1),
        .PAD(0),
        .STRIDE(1),
        .PAR_OUT(1),
        .PAR_MAC(1),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .ACT_DEPTH(ACT_DEPTH),
        .W_DEPTH(W_DEPTH),
        .B_DEPTH(B_DEPTH),
        .OUT_DEPTH(OUT_DEPTH),
        .ACT_ADDR_W(ACT_ADDR_W),
        .W_ADDR_W(W_ADDR_W),
        .B_ADDR_W(B_ADDR_W),
        .OUT_ADDR_W(OUT_ADDR_W)
    ) u_engine (
        .clk(clk),
        .rst(rst),
        .start(start),
        .busy(busy),
        .done(done),
        .act_rd_addr(act_rd_addr),
        .act_rd_data(act_rd_data),
        .weight_rd_addr(weight_rd_addr),
        .weight_rd_data(weight_rd_data),
        .bias_rd_addr(bias_rd_addr),
        .bias_rd_data(bias_rd_data),
        .out_wr_en(out_wr_en),
        .out_wr_addr(out_wr_addr),
        .out_wr_data(out_wr_data)
    );

endmodule
