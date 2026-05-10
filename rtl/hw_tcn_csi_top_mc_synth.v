`timescale 1ns/1ps

// hw_tcn_csi_top_mc_synth
// -----------------------
// Synthesis entry wrapper for the first full HWTcnCSI top. The wrapped
// `hw_tcn_csi_top_mc` is the Phase-3 functional closure top: runtime-loadable
// and end-to-end bit-exact against exported vectors, but still awaiting the
// sequenced BRAM-engine controller cut for practical PPA.

module hw_tcn_csi_top_mc_synth #(
    parameter C_IN        = 90,
    parameter T_LEN       = 250,
    parameter STEM_C      = 32,
    parameter BLOCK1_C    = 32,
    parameter BLOCK2_C    = 48,
    parameter BLOCK3_C    = 64,
    parameter NUM_CLASSES = 7,
    parameter DATA_WIDTH  = 8,
    parameter ACC_WIDTH   = 32,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    input  wire                              cfg_we,
    input  wire [4:0]                        cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0]         cfg_addr,
    input  wire signed [ACC_WIDTH-1:0]       cfg_wdata,
    output wire                              done,
    output wire                              output_valid,
    output wire [2:0]                        class_out,
    output wire signed [DATA_WIDTH-1:0]      logit0_out,
    output wire signed [DATA_WIDTH-1:0]      logit1_out,
    output wire signed [DATA_WIDTH-1:0]      logit2_out,
    output wire signed [DATA_WIDTH-1:0]      logit3_out,
    output wire signed [DATA_WIDTH-1:0]      logit4_out,
    output wire signed [DATA_WIDTH-1:0]      logit5_out,
    output wire signed [DATA_WIDTH-1:0]      logit6_out
);

    hw_tcn_csi_top_mc #(
        .C_IN(C_IN),
        .T_LEN(T_LEN),
        .STEM_C(STEM_C),
        .BLOCK1_C(BLOCK1_C),
        .BLOCK2_C(BLOCK2_C),
        .BLOCK3_C(BLOCK3_C),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH)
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
        .logit2_out(logit2_out),
        .logit3_out(logit3_out),
        .logit4_out(logit4_out),
        .logit5_out(logit5_out),
        .logit6_out(logit6_out)
    );

endmodule
