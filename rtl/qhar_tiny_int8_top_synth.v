`timescale 1ns/1ps

// qhar_tiny_int8_top_synth
// ------------------------
// Synthesis-only wrapper for qhar_tiny_int8_top. The cfg_* ports provide a
// simple observable write path into the model memories, and the final logits
// and class are top-level outputs so Vivado must preserve the real datapath.

module qhar_tiny_int8_top_synth #(
    parameter C_IN        = 2,
    parameter T_IN        = 16,
    parameter C1          = 4,
    parameter K1          = 3,
    parameter C2          = 5,
    parameter K2          = 3,
    parameter NUM_CLASSES = 3,
    parameter DATA_WIDTH  = 8,
    parameter ACC_WIDTH   = 32,
    parameter REQUANT_FC  = 0,
    parameter REQUANT_ROUND = 0
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire cfg_we,
    input  wire [2:0] cfg_target,
    input  wire [7:0] cfg_addr,
    input  wire signed [ACC_WIDTH-1:0] cfg_wdata,
    output wire done,
    output wire output_valid,
    output wire [2:0] class_out,
    output wire signed [ACC_WIDTH-1:0] logit0_out,
    output wire signed [ACC_WIDTH-1:0] logit1_out,
    output wire signed [ACC_WIDTH-1:0] logit2_out
);

    qhar_tiny_int8_top #(
        .C_IN(C_IN),
        .T_IN(T_IN),
        .C1(C1),
        .K1(K1),
        .C2(C2),
        .K2(K2),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .REQUANT_FC(REQUANT_FC),
        .REQUANT_ROUND(REQUANT_ROUND)
    ) core (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_we),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out)
    );

endmodule
